extends RefCounted
## Movement, role targeting, hit/crit, additive damage, status (SDD 4).
## Simulation only: units are plain Dictionaries, no rendering dependency.
## Fixed tick concept: 20 tick/s, dt = 0.05s (see sim_clock.gd).
## Damage: atk * skill_mult * (1 + synergy + counter + weather + other)
##         * crit_mult, then * 100/(100+defense), floor 1.

const TICK_RATE := 20
const TICK_DT := 0.05
const BACKLINE_ROLES: Array = ["healer", "mage", "ranged", "sniper", "turret"]

static func cells_per_second(speed: float) -> float:
	return speed / 100.0

static func move_towards(pos: Vector2, target: Vector2, dt: float,
		speed: float, factor: float = 1.0) -> Vector2:
	var dist := pos.distance_to(target)
	if dist <= 0.0001:
		return pos
	var step := cells_per_second(speed) * factor * dt
	if step >= dist:
		return target
	return pos + (target - pos) / dist * step

static func _alive_enemies(unit: Dictionary, units: Array) -> Array:
	var out: Array = []
	for u in units:
		# Void rift / undead rebirth animation: cannot be attacked.
		if u["alive"] and int(u["side"]) != int(unit["side"]) \
				and not bool(u.get("untargetable", false)):
			out.append(u)
	return out

static func _by_distance_then_id(unit: Dictionary, candidates: Array) -> Array:
	var sorted := candidates.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var da := (unit["pos"] as Vector2).distance_to(a["pos"])
		var db := (unit["pos"] as Vector2).distance_to(b["pos"])
		if absf(da - db) > 0.0001:
			return da < db
		return int(a["id"]) < int(b["id"]))
	return sorted

## Returns {"target_id": int, "kind": "attack"|"heal"|"none"}.
## Deterministic: ties broken by unit id.
static func pick_target(unit: Dictionary, units: Array) -> Dictionary:
	var role: String = str(unit["role"])
	if role == "healer":
		var heal_target: Dictionary = {}
		var best_ratio := 1.0
		for u in units:
			if not u["alive"] or int(u["side"]) != int(unit["side"]):
				continue
			if int(u["id"]) == int(unit["id"]):
				continue
			var ratio := float(u["hp"]) / maxf(1.0, float(u["max_hp"]))
			if ratio < 1.0 and (heal_target.is_empty() or ratio < best_ratio - 0.0001
					or (absf(ratio - best_ratio) <= 0.0001
						and int(u["id"]) < int(heal_target["id"]))):
				heal_target = u
				best_ratio = ratio
		if not heal_target.is_empty():
			return {"target_id": int(heal_target["id"]), "kind": "heal"}
	var enemies := _alive_enemies(unit, units)
	if enemies.is_empty():
		return {"target_id": -1, "kind": "none"}
	if role == "assassin":
		var priority := {"healer": 0, "mage": 1, "ranged": 2, "sniper": 2, "turret": 3}
		var sorted := enemies.duplicate()
		sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			var pa := int(priority.get(str(a["role"]), 3))
			var pb := int(priority.get(str(b["role"]), 3))
			if pa != pb:
				return pa < pb
			var da := (unit["pos"] as Vector2).distance_to(a["pos"])
			var db := (unit["pos"] as Vector2).distance_to(b["pos"])
			if absf(da - db) > 0.0001:
				return da < db
			return int(a["id"]) < int(b["id"]))
		return {"target_id": int(sorted[0]["id"]), "kind": "attack"}
	if role == "tank":
		# Intercept enemies threatening allied backline (radius 1.5 cells).
		var threats: Array = []
		for e in enemies:
			for u in units:
				if u["alive"] and int(u["side"]) == int(unit["side"]) \
						and BACKLINE_ROLES.has(str(u["role"])) \
						and (e["pos"] as Vector2).distance_to(u["pos"]) <= 1.5:
					threats.append(e)
					break
		if not threats.is_empty():
			return {"target_id": int(_by_distance_then_id(unit, threats)[0]["id"]),
				"kind": "attack"}
	var nearest := _by_distance_then_id(unit, enemies)
	return {"target_id": int(nearest[0]["id"]), "kind": "attack"}

static func find_unit(units: Array, id: int) -> Dictionary:
	for u in units:
		if int(u["id"]) == id:
			return u
	return {}

## Advance one unit by dt seconds. Mutates unit["pos"].
## Returns {"action": attack|heal|move|stunned|idle, "target_id", "moved"}.
static func step_unit(unit: Dictionary, units: Array, dt: float, now: float) -> Dictionary:
	if not unit["alive"]:
		return {"action": "idle", "target_id": -1, "moved": 0.0}
	if has_status(unit, "stun", now):
		return {"action": "stunned", "target_id": -1, "moved": 0.0}
	var pick := pick_target(unit, units)
	if int(pick["target_id"]) == -1:
		return {"action": "idle", "target_id": -1, "moved": 0.0}
	var target := find_unit(units, int(pick["target_id"]))
	var pos: Vector2 = unit["pos"]
	var dist := pos.distance_to(target["pos"])
	var reach := float(unit["range"])
	if dist <= reach + 0.0001:
		return {"action": str(pick["kind"]), "target_id": int(pick["target_id"]),
			"moved": 0.0}
	var factor := speed_factor(unit, now)
	var max_step := cells_per_second(float(unit["speed"])) * factor * dt
	var step := minf(max_step, dist - reach)
	var dir: Vector2 = ((target["pos"] as Vector2) - pos) / dist
	unit["pos"] = pos + dir * step
	return {"action": "move", "target_id": int(pick["target_id"]), "moved": step}

static func effective_hit_pct(hit_pct: float, dodge_pct: float) -> float:
	return clampf(hit_pct - dodge_pct, 5.0, 100.0)

static func roll_attack(rng: RandomNumberGenerator, attacker: Dictionary,
		defender: Dictionary) -> Dictionary:
	var hit_chance := effective_hit_pct(float(attacker["hit_pct"]),
		float(defender["dodge_pct"])) / 100.0
	if rng.randf() >= hit_chance:
		return {"hit": false, "crit": false}
	var crit := rng.randf() < float(attacker["crit_rate_pct"]) / 100.0
	return {"hit": true, "crit": crit}

static func compute_damage(opts: Dictionary) -> float:
	var base := float(opts.get("atk", 0.0)) * float(opts.get("skill_mult", 1.0))
	if base <= 0.0:
		return 0.0
	var bonus_sum := float(opts.get("synergy_bonus", 0.0)) \
		+ float(opts.get("counter_bonus", 0.0)) \
		+ float(opts.get("weather_bonus", 0.0)) \
		+ float(opts.get("other_bonus", 0.0))
	var dmg := base * (1.0 + bonus_sum)
	if bool(opts.get("crit", false)):
		dmg *= float(opts.get("crit_damage_pct", 150.0)) / 100.0
	dmg *= 100.0 / (100.0 + maxf(0.0, float(opts.get("defense", 0.0))))
	return maxf(dmg, 1.0)

static func status_duration(base_seconds: float, tenacity_pct: float,
		cap: float = 0.5) -> float:
	return base_seconds * (1.0 - minf(tenacity_pct / 100.0, cap))

## Apply status; same status does not stack, keeps the longer remaining time.
static func apply_status(unit: Dictionary, status: String, base_seconds: float,
		now: float) -> void:
	var duration := status_duration(base_seconds, float(unit.get("tenacity_pct", 0.0)))
	var statuses: Dictionary = unit["statuses"]
	var new_expiry := now + duration
	if statuses.has(status):
		new_expiry = maxf(new_expiry, float(statuses[status]))
	statuses[status] = new_expiry
	unit["statuses"] = statuses

static func has_status(unit: Dictionary, status: String, now: float) -> bool:
	var statuses: Dictionary = unit.get("statuses", {})
	return statuses.has(status) and now < float(statuses[status])

static func speed_factor(unit: Dictionary, now: float) -> float:
	return 0.7 if has_status(unit, "slow", now) else 1.0

# ---------- intervention-card adjustments (SDD §15.3) ----------
## Card bonuses ADD with synergy/counter/weather (attack goes into
## other_bonus in battle). crit_rate/hit/tenacity are percentage
## points; attack/defense/speed/crit_damage are relative multipliers.
static func card_adjusted_crit_rate_pct(base_pct: float,
		bonus: float) -> float:
	return clampf(base_pct + bonus * 100.0, 0.0, 100.0)

static func card_adjusted_hit_pct(base_pct: float, bonus: float) -> float:
	return clampf(base_pct + bonus * 100.0, 0.0, 100.0)

static func card_adjusted_defense(base_def: float, bonus: float) -> float:
	return maxf(0.0, base_def * (1.0 + bonus))

static func card_adjusted_crit_damage_pct(base_pct: float,
		bonus: float) -> float:
	return maxf(100.0, base_pct * (1.0 + bonus))

static func card_adjusted_speed(base_speed: float, bonus: float) -> float:
	return maxf(10.0, base_speed * (1.0 + bonus))

static func card_adjusted_tenacity_pct(base_pct: float,
		bonus: float) -> float:
	return clampf(base_pct + bonus * 100.0, 0.0, 100.0)
