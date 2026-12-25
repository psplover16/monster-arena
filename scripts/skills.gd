extends RefCounted
## Skill CD, skill AI decisions, AOE shapes + telegraph (SDD §5).
## Shapes: circle (r 1/1.5/2), fan (60 deg), line (width 1, length 4),
## locked single. No cross / 3x3 shapes exist.
## Provisional values (SDD §17), calibrated by simulation 2026-12-25:
## telegraph 0.8s, windup 0.3s, single skill 225% atk, AOE 150% atk,
## heal atk x1.4 (battle.gd), fan radius 1.5. Mirrors config/balance.cfg.

const Combat = preload("res://scripts/combat.gd")

const TELEGRAPH_SECONDS := 0.8
const WINDUP_SECONDS := 0.3
const FAN_ANGLE_DEG := 60.0
const LINE_LENGTH := 4.0
const LINE_WIDTH := 1.0
const SHAPE_RADIUS := {
	"circle_small": 1.0, "circle_medium": 1.5, "circle_large": 2.0,
	"circle_medium_ally": 1.5, "fan": 1.5, "fan_large": 2.0,
}
const AOE_SHAPES: Array = [
	"circle_small", "circle_medium", "circle_large", "circle_medium_ally",
	"fan", "fan_large", "line",
]
const HEAL_THRESHOLD := 0.70
const SHIELD_THRESHOLD := 0.90
const LOW_HP_THRESHOLD := 0.30

static func is_aoe(shape: String) -> bool:
	return AOE_SHAPES.has(shape)

static func is_heal(shape: String) -> bool:
	return shape == "single_ally" or shape == "circle_medium_ally"

static func skill_mult(shape: String) -> float:
	# Single-target skills hit harder; AOE/line at 100% per target.
	return 2.25 if shape == "single" else 1.5

static func make_state(skill: Dictionary) -> Dictionary:
	return {
		"name": str(skill.get("name", "")),
		"cd": float(skill.get("cd", 0.0)),
		"shape": str(skill.get("shape", "single")),
		"status": str(skill.get("status", "none")),
		"ready_at": 0.0,  # battle start: all skills ready (SDD 5.1)
		"casting_until": -1.0,
		"target_id": -1,
		"center": Vector2.ZERO,
		"dir": Vector2.RIGHT,
	}

static func can_cast(state: Dictionary, now: float) -> bool:
	return now >= float(state["ready_at"]) - 0.0001 \
		and not is_casting(state, now)

static func is_casting(state: Dictionary, now: float) -> bool:
	return float(state["casting_until"]) > now

## Begin casting. CD starts immediately; AOE resolves after telegraph,
## other skills after windup. Returns resolve time.
static func start_cast(state: Dictionary, now: float, target_id: int,
		center: Vector2, dir: Vector2) -> float:
	var delay := TELEGRAPH_SECONDS if is_aoe(str(state["shape"])) \
		else WINDUP_SECONDS
	state["ready_at"] = now + float(state["cd"])
	state["casting_until"] = now + delay
	state["target_id"] = target_id
	state["center"] = center
	state["dir"] = dir
	return now + delay

## Stun interrupts a pending cast; CD is not refunded (SDD 5.1).
static func interrupt(state: Dictionary, now: float) -> bool:
	if not is_casting(state, now):
		return false
	state["casting_until"] = -1.0
	return true

static func _enemies(unit: Dictionary, units: Array) -> Array:
	var out: Array = []
	for u in units:
		if u["alive"] and int(u["side"]) != int(unit["side"]) \
				and not bool(u.get("untargetable", false)):
			out.append(u)
	return out

static func _allies(unit: Dictionary, units: Array) -> Array:
	var out: Array = []
	for u in units:
		if u["alive"] and int(u["side"]) == int(unit["side"]):
			out.append(u)
	return out

static func _hp_ratio(u: Dictionary) -> float:
	return float(u["hp"]) / maxf(1.0, float(u["max_hp"]))

static func _basic(unit: Dictionary, units: Array) -> Dictionary:
	var pick: Dictionary = Combat.pick_target(unit, units)
	if int(pick["target_id"]) == -1:
		return {"action": "none", "target_id": -1}
	# Healer basic action is an attack; healing goes through the skill.
	return {"action": "attack", "target_id": int(pick["target_id"])}

## Skill AI decision (SDD 5.2). Returns
## {action: skill|attack|none, target_id, center, dir}.
static func decide(unit: Dictionary, units: Array, now: float) -> Dictionary:
	# Skill sealed (hidden state, SDD 15.1): basic attacks only.
	if bool(unit.get("hidden_sealed", false)):
		return _basic(unit, units)
	var state: Dictionary = unit["skill_state"]
	var shape := str(state["shape"])
	var pos: Vector2 = unit["pos"]
	if not can_cast(state, now) or float(state["cd"]) <= 0.0:
		return _basic(unit, units)
	var enemies := _enemies(unit, units)
	if enemies.is_empty():
		return {"action": "none", "target_id": -1}

	if is_heal(shape):
		var worst: Dictionary = {}
		var worst_ratio := HEAL_THRESHOLD
		for a in _allies(unit, units):
			var r := _hp_ratio(a)
			if r < worst_ratio:
				worst = a
				worst_ratio = r
		if worst.is_empty():
			return _basic(unit, units)
		return {"action": "skill", "target_id": int(worst["id"]),
			"center": worst["pos"], "dir": Vector2.RIGHT}

	if shape == "self":
		if _hp_ratio(unit) < SHIELD_THRESHOLD:
			return {"action": "skill", "target_id": int(unit["id"]),
				"center": pos, "dir": Vector2.RIGHT}
		return _basic(unit, units)

	if shape == "team" or shape == "team_blood":
		return {"action": "skill", "target_id": int(unit["id"]),
			"center": pos, "dir": Vector2.RIGHT}

	if shape == "ally_rebirth":
		# Lich grant: only an undead ally that already spent its own
		# rebirth and does not currently hold a granted one (no
		# three lives). Waits (basic attacks) until a target exists.
		var best: Dictionary = {}
		var best_ratio := 2.0
		for a in _allies(unit, units):
			if str(a.get("family", "")) != "undead":
				continue
			if int(a["id"]) == int(unit["id"]):
				continue
			if not bool(a.get("rebirth_used", false)):
				continue
			if bool(a.get("rebirth_granted", false)):
				continue
			var r := _hp_ratio(a)
			if r < best_ratio:
				best = a
				best_ratio = r
		if best.is_empty():
			return _basic(unit, units)
		return {"action": "skill", "target_id": int(best["id"]),
			"center": best["pos"], "dir": Vector2.RIGHT}

	if shape == "line":
		# Charge only for backline or low-HP targets at distance;
		# never brainlessly dive the front tank.
		var best: Dictionary = {}
		var best_score := -1.0
		for e in enemies:
			var dist := pos.distance_to(e["pos"])
			if dist > LINE_LENGTH or dist < 1.5:
				continue
			var backline: bool = str(e["role"]) in Combat.BACKLINE_ROLES
			var low: bool = _hp_ratio(e) < LOW_HP_THRESHOLD
			if not backline and not low:
				continue
			var score := (2.0 if low else 0.0) + (1.0 if backline else 0.0) \
				- dist * 0.01
			if score > best_score:
				best = e
				best_score = score
		if best.is_empty():
			return _basic(unit, units)
		var dir: Vector2 = ((best["pos"] as Vector2) - pos).normalized()
		return {"action": "skill", "target_id": int(best["id"]),
			"center": best["pos"], "dir": dir}

	if shape.begins_with("circle"):
		# Cast at the enemy position covering the most enemies; need >= 2.
		var cast_range := 3.5
		var best_center := Vector2.ZERO
		var best_count := 0
		var best_target := -1
		for e in enemies:
			if pos.distance_to(e["pos"]) > cast_range:
				continue
			var covered := aoe_targets(shape, pos, Vector2.RIGHT,
				e["pos"], units, int(unit["side"])).size()
			if covered > best_count:
				best_count = covered
				best_center = e["pos"]
				best_target = int(e["id"])
		if best_count >= 2:
			return {"action": "skill", "target_id": best_target,
				"center": best_center, "dir": Vector2.RIGHT}
		return _basic(unit, units)

	if shape.begins_with("fan"):
		var radius := float(SHAPE_RADIUS[shape])
		var nearest: Dictionary = {}
		var nearest_dist := 9999.0
		for e in enemies:
			var d := pos.distance_to(e["pos"])
			if d < nearest_dist:
				nearest = e
				nearest_dist = d
		if nearest.is_empty() or nearest_dist > radius + 0.5:
			return _basic(unit, units)
		var dir: Vector2 = ((nearest["pos"] as Vector2) - pos).normalized()
		var covered := aoe_targets(shape, pos, dir, pos, units,
			int(unit["side"])).size()
		if covered >= 2:
			return {"action": "skill", "target_id": int(nearest["id"]),
				"center": pos, "dir": dir}
		return _basic(unit, units)

	# Locked single target: cast when target inside skill range
	# (unit attack range); ranged units do not charge in.
	var pick: Dictionary = Combat.pick_target(unit, units)
	if int(pick["target_id"]) == -1:
		return {"action": "none", "target_id": -1}
	var target := Combat.find_unit(units, int(pick["target_id"]))
	if int(target["side"]) == int(unit["side"]):
		return _basic(unit, units)
	if pos.distance_to(target["pos"]) <= float(unit["range"]) + 0.0001:
		var dir: Vector2 = ((target["pos"] as Vector2) - pos).normalized()
		return {"action": "skill", "target_id": int(target["id"]),
			"center": target["pos"], "dir": dir}
	return _basic(unit, units)

## Is a point inside the shape area? origin = caster pos (fan/line),
## center = circle center.
static func in_area(shape: String, origin: Vector2, dir: Vector2,
		center: Vector2, point: Vector2) -> bool:
	if shape.begins_with("circle"):
		return point.distance_to(center) <= float(SHAPE_RADIUS[shape]) + 0.0001
	if shape.begins_with("fan"):
		var rel := point - origin
		if rel.length() > float(SHAPE_RADIUS[shape]) + 0.0001:
			return false
		if rel.length() <= 0.0001:
			return true
		var angle := rad_to_deg(absf(dir.angle_to(rel.normalized())))
		return angle <= FAN_ANGLE_DEG / 2.0 + 0.0001
	if shape == "line":
		var rel := point - origin
		var along := rel.dot(dir)
		if along < 0.0 or along > LINE_LENGTH:
			return false
		var perp := absf(rel.dot(Vector2(-dir.y, dir.x)))
		return perp <= LINE_WIDTH / 2.0 + 0.0001
	return false

## Units hit by an AOE at resolve time (instant position check).
## ally=true targets the caster's side (healing totem).
static func aoe_targets(shape: String, origin: Vector2, dir: Vector2,
		center: Vector2, units: Array, caster_side: int,
		ally: bool = false) -> Array:
	var out: Array = []
	for u in units:
		if not u["alive"] or bool(u.get("untargetable", false)):
			continue
		var same_side: bool = int(u["side"]) == caster_side
		if same_side != ally:
			continue
		if in_area(shape, origin, dir, center, u["pos"]):
			out.append(u)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["id"]) < int(b["id"]))
	return out

static func make_telegraph(shape: String, origin: Vector2, dir: Vector2,
		center: Vector2, caster_side: int, now: float) -> Dictionary:
	return {"shape": shape, "origin": origin, "dir": dir, "center": center,
		"caster_side": caster_side, "resolve_at": now + TELEGRAPH_SECONDS}

## AI tries to walk out of a telegraph area (SDD 5.3).
## Mutates unit["pos"]; returns distance moved.
static func dodge_step(unit: Dictionary, telegraph: Dictionary, dt: float,
		now: float) -> float:
	var shape := str(telegraph["shape"])
	var origin: Vector2 = telegraph["origin"]
	var dir: Vector2 = telegraph["dir"]
	var center: Vector2 = telegraph["center"]
	var pos: Vector2 = unit["pos"]
	if not in_area(shape, origin, dir, center, pos):
		return 0.0
	var away: Vector2
	if shape.begins_with("circle"):
		away = pos - center
	elif shape == "line":
		var rel := pos - origin
		var side_sign := signf(rel.dot(Vector2(-dir.y, dir.x)))
		if side_sign == 0.0:
			side_sign = 1.0
		away = Vector2(-dir.y, dir.x) * side_sign
	else:  # fan: run away from caster, out of radius
		away = pos - origin
	if away.length() <= 0.0001:
		away = Vector2.RIGHT
	away = away.normalized()
	var step := Combat.cells_per_second(float(unit["speed"])) \
		* Combat.speed_factor(unit, now) * dt
	unit["pos"] = pos + away * step
	return step
