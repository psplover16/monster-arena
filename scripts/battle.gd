extends RefCounted
## Full auto-battle simulation (SDD §5.4): integrates movement/targeting
## (combat.gd), skills/AI/AOE (skills.gd), summons (summon.gd) and Demo
## family skills (family_skills.gd). Fixed tick 20/s, seeded RNG stream,
## simulation only - no rendering dependency, same seed replays same fight.
##
## Squad model: HP pool = unit HP x count; damage output = unit atk x
## alive-count ratio (output falls as members die, SDD §3.1).
## Death emits a chest-roll event (tier) for Task 9 to consume.

const Combat = preload("res://scripts/combat.gd")
const Skills = preload("res://scripts/skills.gd")
const Summon = preload("res://scripts/summon.gd")
const FamilySkills = preload("res://scripts/family_skills.gd")
const Board = preload("res://scripts/board.gd")
const Power = preload("res://scripts/power.gd")
const RngStreams = preload("res://scripts/rng_streams.gd")
const HiddenState = preload("res://scripts/hidden_state.gd")
const Cards = preload("res://scripts/intervention_cards.gd")

const DT := 0.05
const TIMEOUT := 180.0
const CENTER_GAP := 2.0
const SELF_SHIELD_REDUCTION := 0.30  # provisional (SDD §17)
const SELF_SHIELD_SECONDS := 4.0
const TEAM_BUFF_ATK := 0.10  # provisional (SDD §17)
const TEAM_BUFF_SECONDS := 5.0
const HEAL_MULT := 1.4  # calibrated, see balance.cfg [skills]
## Playtest fix: living squads keep at least this grid distance so
## representative icons / cells never overlap on screen (melee range
## is 1.0, so 0.55 separation never pushes attackers out of range).
const MIN_UNIT_DIST := 0.55
const ARENA_MIN := Vector2(0.0, 0.0)
const ARENA_MAX := Vector2(8.0, 3.0)

## Push living units apart to MIN_UNIT_DIST (deterministic pairwise
## relaxation, clamped to the arena grid). Dead units are ignored.
static func separate_positions(units: Array) -> void:
	for _iter in 24:
		var moved := false
		for i in units.size():
			if not units[i].get("alive", true):
				continue
			for j in range(i + 1, units.size()):
				if not units[j].get("alive", true):
					continue
				var a: Vector2 = units[i]["pos"]
				var b: Vector2 = units[j]["pos"]
				var delta := b - a
				var dist := delta.length()
				if dist >= MIN_UNIT_DIST:
					continue
				var dir: Vector2
				if dist > 0.0001:
					dir = delta / dist
				else:
					# Coincident: deterministic spread by pair index.
					var ang := float(i * 7 + j * 13) * 2.399963
					dir = Vector2(cos(ang), sin(ang))
				var push := (MIN_UNIT_DIST - dist) * 0.5 + 0.0005
				units[i]["pos"] = (a - dir * push).clamp(ARENA_MIN, ARENA_MAX)
				units[j]["pos"] = (b + dir * push).clamp(ARENA_MIN, ARENA_MAX)
				moved = true
		if not moved:
			break

static func check_outcome(units: Array, now: float,
		timeout: float) -> Dictionary:
	var alive := [0, 0]
	var hp := [0.0, 0.0]
	var max_hp := [0.0, 0.0]
	for u in units:
		var side := int(u["side"])
		max_hp[side] += float(u["max_hp"])
		if u["alive"]:
			alive[side] += 1
			hp[side] += float(u["hp"])
	if alive[0] == 0 and alive[1] == 0:
		return {"finished": true, "winner": -1, "reason": "draw"}
	if alive[0] == 0:
		return {"finished": true, "winner": 1, "reason": "wipe"}
	if alive[1] == 0:
		return {"finished": true, "winner": 0, "reason": "wipe"}
	if now >= timeout:
		var r0: float = hp[0] / maxf(1.0, max_hp[0])
		var r1: float = hp[1] / maxf(1.0, max_hp[1])
		if absf(r0 - r1) <= 0.0001:
			return {"finished": true, "winner": -1, "reason": "timeout_draw"}
		return {"finished": true, "winner": 0 if r0 > r1 else 1,
			"reason": "timeout"}
	return {"finished": false, "winner": -1, "reason": ""}

static func _cell_pos(side: int, cell: Vector2i) -> Vector2:
	# Left side columns 0-3 (front = 3), right side mirrored after gap.
	if side == 0:
		return Vector2(float(cell.x), float(cell.y))
	return Vector2(3.0 + CENTER_GAP + float(3 - cell.x), float(cell.y))

static func _make_unit(monster: Dictionary, side: int, squad_id: int,
		cell: Vector2i, board, hidden_state: String = "") -> Dictionary:
	var squad: Dictionary = board.get_squad(squad_id)
	var role := str(monster["role"])
	var unit := {
		"id": side * 1000 + squad_id,
		"squad_id": squad_id,
		"side": side,
		"monster_id": str(monster["id"]),
		"name": str(monster.get("name", monster["id"])),
		"family": str(monster["family"]),
		"element": str(monster["element"]),
		"role": role,
		"tier": str(monster["tier"]),
		"cell": cell,
		"pos": _cell_pos(side, cell),
		"hp": float(squad["hp"]),
		"max_hp": float(squad["max_hp"]),
		"unit_hp": float(monster["hp"]),
		"count": int(squad["count"]),
		"full_count": int(squad["full_count"]),
		"atk": float(monster["atk"]),
		"def": float(monster["def"]),
		"speed": float(monster["speed"]),
		"crit_rate_pct": float(monster["crit_rate_pct"]),
		"crit_damage_pct": float(monster["crit_damage_pct"]),
		"hit_pct": float(monster["hit_pct"]),
		"dodge_pct": float(monster["dodge_pct"]),
		"tenacity_pct": float(monster["tenacity_pct"]),
		"base_speed": float(monster["speed"]),
		"base_tenacity_pct": float(monster["tenacity_pct"]),
		"range": float(monster["attack_range"]),
		"attack_interval": float(monster["attack_interval"]),
		"unit_cost": float(monster["unit_cost"]),
		"synergy_bonus": 0.0,
		"alive": true,
		"statuses": {},
		"skill_state": Skills.make_state(monster["skill"]),
		"attack_ready_at": 0.0,
		"is_reinforcement": bool(squad["is_reinforcement"]),
		"joined_at": float(squad["joined_at"]),
	}
	FamilySkills.init_state(unit, 0.0)
	# Hidden state applies for real in battle (SDD 15.1) even though
	# the bookmaker odds never saw it.
	HiddenState.apply_to_unit(unit, hidden_state)
	return unit

static func _output_ratio(unit: Dictionary) -> float:
	if not unit["alive"]:
		return 0.0
	var alive_members := clampi(
		int(ceil(float(unit["hp"]) / maxf(1.0, float(unit["unit_hp"])))),
		0, int(unit["count"]))
	return float(alive_members) / float(maxi(1, int(unit["full_count"])))

static func _atk_bonus(unit: Dictionary, now: float) -> float:
	var bonus := 0.0
	if now < float(unit.get("atk_buff_until", -1.0)):
		bonus += float(unit.get("atk_buff", 0.0))
	return bonus

static func _snapshot(units: Array, now: float, weather: String = "") -> Dictionary:
	var us: Array = []
	for u in units:
		us.append({"id": int(u["id"]), "side": int(u["side"]),
			"monster_id": str(u["monster_id"]), "name": str(u.get("name", "")),
			"family": str(u["family"]), "element": str(u["element"]),
			"tier": str(u["tier"]), "count": int(u["count"]),
			"pos": u["pos"], "hp": float(u["hp"]),
			"max_hp": float(u["max_hp"]), "alive": bool(u["alive"]),
			"synergy_bonus": float(u.get("synergy_bonus", 0.0)),
			"hidden_state": str(u.get("hidden_state", ""))})
	return {"at": now, "units": us, "weather": weather}

## team entries: [{monster, cell}] per side. opts: seed, weather,
## card_effects (intervention_cards effects; each takes effect at its
## starts_at - the play animation already elapsed before that).
static func run_battle(team_a: Array, team_b: Array,
		opts: Dictionary = {}) -> Dictionary:
	var seed_value := int(opts.get("seed", 1))
	var weather := str(opts.get("weather", "none"))
	# Provisional calibration knob (SDD §17: attack interval undecided).
	var interval_mult := float(opts.get("attack_interval_mult", 1.0))
	var rngs = RngStreams.new(seed_value)
	var rng: RandomNumberGenerator = rngs.rng("battle")
	var boards: Array = [Board.new(), Board.new()]
	var units: Array = []
	var by_id: Dictionary = {}
	var blade: Dictionary = opts.get("goblin_blade", {})
	for side in 2:
		var team: Array = team_a if side == 0 else team_b
		for entry in team:
			var monster: Dictionary = entry["monster"]
			var cell: Vector2i = entry["cell"]
			var placed: Dictionary = boards[side].place(monster, cell)
			if not placed.get("ok", false):
				continue
			var unit := _make_unit(monster, side, int(placed["id"]), cell,
				boards[side], str(entry.get("hidden_state", "")))
			unit["attack_interval"] = float(unit["attack_interval"]) * interval_mult
			unit["skill_damage_mult"] = float(opts.get("skill_damage_mult", 1.0))
			unit["heal_mult_scale"] = float(opts.get("heal_mult_scale", 1.0))
			units.append(unit)
			by_id[int(unit["id"])] = unit
	_recompute_synergy(units, boards, 0.0)

	var events: Array = []
	var snapshots: Array = []
	var record := bool(opts.get("record_snapshots", false))
	var next_snapshot := 0.0
	var pending: Array = []  # {resolve_at, caster_id, shape, target_id, center, dir}
	# Intervention cards: scheduled effects + mutable weather.
	var card_ctx := {"effects": (opts.get("card_effects", []) as Array).duplicate(true),
		"weather": weather, "applied_specials": {}}
	weather = str(card_ctx["weather"])
	var synergy_dirty_at := -1.0
	var now := 0.0
	var outcome := {"finished": false, "winner": -1, "reason": ""}
	while now <= TIMEOUT:
		separate_positions(units)
		if record and now >= next_snapshot:
			snapshots.append(_snapshot(units, now, str(card_ctx["weather"])))
			next_snapshot = now + 0.5
		outcome = check_outcome(units, now, TIMEOUT)
		if outcome["finished"]:
			break
		_apply_due_card_effects(units, pending, card_ctx, now, events)
		weather = str(card_ctx["weather"])
		_refresh_card_unit_stats(units, card_ctx, now)
		# Family timers + triggers (roar / transform / horn).
		for unit in units:
			if not unit["alive"]:
				continue
			FamilySkills.update(unit, now)
			if FamilySkills.roar_if_needed(unit, units, now):
				events.append({"type": "roar", "unit_id": unit["id"], "at": now})
				_interrupt_casts(unit, pending, now)
			if FamilySkills.transform_if_needed(unit, now):
				events.append({"type": "transform", "unit_id": unit["id"],
					"at": now})
			if not blade.is_empty() and FamilySkills.horn_if_needed(unit,
					boards[int(unit["side"])], int(unit["squad_id"]), blade,
					now, Vector2i(1, 0) if int(unit["side"]) == 0 else Vector2i(-1, 0)):
				events.append({"type": "horn", "unit_id": unit["id"], "at": now})
				_apply_horn_result(unit, blade, boards, units, by_id, now)
				synergy_dirty_at = now + 3.0
		if synergy_dirty_at >= 0.0 and now >= synergy_dirty_at:
			_recompute_synergy(units, boards, now)
			synergy_dirty_at = -1.0
		# Resolve pending skills whose telegraph/windup finished.
		var still_pending: Array = []
		for cast in pending:
			if now >= float(cast["resolve_at"]):
				_resolve_cast(cast, units, by_id, rng, weather, now, events,
					boards, card_ctx)
				if _synergy_dirty(events):
					synergy_dirty_at = now
			else:
				still_pending.append(cast)
		pending = still_pending
		# Unit actions in id order (deterministic).
		var ordered := units.duplicate()
		ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return int(a["id"]) < int(b["id"]))
		for unit in ordered:
			if not unit["alive"]:
				continue
			_unit_act(unit, units, by_id, pending, rng, weather, now, events,
				boards, card_ctx)
		separate_positions(units)
		now += DT
	outcome = check_outcome(units, minf(now, TIMEOUT), TIMEOUT)
	return {
		"finished": bool(outcome["finished"]),
		"winner": int(outcome["winner"]),
		"reason": str(outcome["reason"]),
		"duration": minf(now, TIMEOUT),
		"events": events,
		"final_weather": str(card_ctx["weather"]),
		"units": units,
		"snapshots": snapshots,
	}

static func _synergy_dirty(events: Array) -> bool:
	return not events.is_empty() and events[-1].get("type", "") == "death"

static func _recompute_synergy(units: Array, boards: Array, now: float) -> void:
	for unit in units:
		if unit["alive"]:
			unit["synergy_bonus"] = boards[int(unit["side"])].synergy_bonus(
				int(unit["squad_id"]), now)

static func _interrupt_casts(roarer: Dictionary, pending: Array,
		now: float) -> void:
	# Units stunned by the roar lose their pending cast (CD kept).
	for cast in pending:
		if int(cast["caster_side"]) != int(roarer["side"]):
			cast["interrupted"] = true

static func _apply_horn_result(caller: Dictionary, blade: Dictionary,
		boards: Array, units: Array, by_id: Dictionary, now: float) -> void:
	var res: Dictionary = caller.get("horn_result", {})
	var side := int(caller["side"])
	var board = boards[side]
	if res.get("mode", "") == "new_squad":
		var unit := _make_unit(blade, side, int(res["squad_id"]),
			res["cell"], board)
		unit["joined_at"] = now
		unit["attack_interval"] = float(caller["attack_interval"])
		unit["skill_damage_mult"] = float(caller.get("skill_damage_mult", 1.0))
		unit["heal_mult_scale"] = float(caller.get("heal_mult_scale", 1.0))
		units.append(unit)
		by_id[int(unit["id"])] = unit
	elif res.get("mode", "") == "merge":
		var target_id := side * 1000 + int(res["squad_id"])
		var target: Dictionary = by_id.get(target_id, {})
		if not target.is_empty() and target["alive"]:
			var added := int(res["added"])
			target["count"] = int(target["count"]) + added
			target["hp"] = float(target["hp"]) + float(added) * float(target["unit_hp"])
			target["max_hp"] = float(target["max_hp"]) + float(added) * float(target["unit_hp"])

static func _unit_act(unit: Dictionary, units: Array, by_id: Dictionary,
		pending: Array, rng: RandomNumberGenerator, weather: String,
		now: float, events: Array, boards: Array,
		card_ctx: Dictionary = {}) -> void:
	if Combat.has_status(unit, "stun", now):
		# Stun interrupts own pending cast.
		var state: Dictionary = unit["skill_state"]
		if Skills.interrupt(state, now):
			for cast in pending:
				if int(cast["caster_id"]) == int(unit["id"]):
					cast["interrupted"] = true
		return
	if Skills.is_casting(unit["skill_state"], now):
		return  # standing still during telegraph/windup
	if now < float(unit.get("transform_until", -1.0)):
		return  # transform animation: cannot act
	# Dodge enemy telegraphs first.
	for cast in pending:
		if int(cast["caster_side"]) != int(unit["side"]) \
				and not cast.get("interrupted", false) \
				and Skills.is_aoe(str(cast["shape"])) \
				and str(cast["shape"]) != "circle_medium_ally":
			var tele := {"shape": cast["shape"], "origin": cast["origin"],
				"dir": cast["dir"], "center": cast["center"]}
			if Skills.dodge_step(unit, tele, DT, now) > 0.0:
				return
	var decision: Dictionary = Skills.decide(unit, units, now)
	var action := str(decision.get("action", "none"))
	if action == "skill":
		var state: Dictionary = unit["skill_state"]
		var center: Vector2 = decision.get("center", unit["pos"])
		var dir: Vector2 = decision.get("dir", Vector2.RIGHT)
		var resolve_at := Skills.start_cast(state, now,
			int(decision.get("target_id", -1)), center, dir)
		pending.append({
			"resolve_at": resolve_at, "caster_id": int(unit["id"]),
			"caster_side": int(unit["side"]), "shape": str(state["shape"]),
			"status": str(state["status"]),
			"target_id": int(decision.get("target_id", -1)),
			"center": center, "dir": dir, "origin": unit["pos"],
			"interrupted": false})
		return
	if action != "attack":
		return
	var target: Dictionary = by_id.get(int(decision.get("target_id", -1)), {})
	if target.is_empty() or not target["alive"]:
		return
	var dist := (unit["pos"] as Vector2).distance_to(target["pos"])
	if dist > float(unit["range"]) + 0.0001:
		# Move toward target, stop at range edge.
		var step := minf(Combat.cells_per_second(float(unit["speed"]))
			* Combat.speed_factor(unit, now) * DT, dist - float(unit["range"]))
		unit["pos"] = (unit["pos"] as Vector2) \
			+ ((target["pos"] as Vector2) - (unit["pos"] as Vector2)) / dist * step
		return
	if now < float(unit["attack_ready_at"]):
		return
	unit["attack_ready_at"] = now + float(unit["attack_interval"])
	_deal_damage(unit, target, 1.0, rng, weather, now, events, boards, units, card_ctx)

static func _card_bonus(card_ctx: Dictionary, side: int, attr: String,
		now: float) -> float:
	if card_ctx.is_empty():
		return 0.0
	return Cards.active_bonus(card_ctx.get("effects", []), side, attr, now)

## Speed/tenacity cards rewrite the live unit stats from base values
## every tick (expiry therefore restores the base automatically).
static func _refresh_card_unit_stats(units: Array, card_ctx: Dictionary,
		now: float) -> void:
	for unit in units:
		var side := int(unit["side"])
		unit["speed"] = Combat.card_adjusted_speed(
			float(unit.get("base_speed", unit["speed"])),
			_card_bonus(card_ctx, side, "speed", now))
		unit["tenacity_pct"] = Combat.card_adjusted_tenacity_pct(
			float(unit.get("base_tenacity_pct", unit["tenacity_pct"])),
			_card_bonus(card_ctx, side, "tenacity", now))

## One-shot special cards fire once when their animation ends.
static func _apply_due_card_effects(units: Array, pending: Array,
		card_ctx: Dictionary, now: float, events: Array) -> void:
	var effects: Array = card_ctx.get("effects", [])
	var applied: Dictionary = card_ctx.get("applied_specials", {})
	for i in effects.size():
		var e: Dictionary = effects[i]
		if now < float(e["starts_at"]) - 0.0001 or applied.has(i):
			continue
		applied[i] = true
		events.append({"type": "card_effective", "card_id": e["card_id"],
			"side": int(e["side"]), "source": str(e.get("source", "")),
			"at": float(e["starts_at"])})
		if str(e.get("kind", "")) != "special":
			continue
		var side := int(e["side"])
		match str(e.get("special", "")):
			"heal":
				for u in units:
					if u["alive"] and int(u["side"]) == side:
						u["hp"] = minf(float(u["max_hp"]),
							float(u["hp"]) + float(u["max_hp"]) * 0.10)
			"cd_shorten":
				for u in units:
					if u["alive"] and int(u["side"]) == side:
						var st: Dictionary = u["skill_state"]
						if float(st["ready_at"]) > now:
							st["ready_at"] = now + (float(st["ready_at"])
								- now) * 0.7
			"cd_reset":
				for u in units:
					if u["alive"] and int(u["side"]) == side:
						var st: Dictionary = u["skill_state"]
						st["ready_at"] = minf(float(st["ready_at"]), now)
			"skill_delay":
				for u in units:
					if u["alive"] and int(u["side"]) == side:
						var st: Dictionary = u["skill_state"]
						st["ready_at"] = maxf(float(st["ready_at"]),
							now) + 3.0
						if float(st["casting_until"]) > now:
							st["casting_until"] = float(
								st["casting_until"]) + 3.0
				for cast in pending:
					if int(cast["caster_side"]) == side \
							and not cast.get("interrupted", false):
						cast["resolve_at"] = float(cast["resolve_at"]) + 3.0
			"extra_chests":
				events.append({"type": "extra_chests", "count": 3,
					"side": side, "at": float(e["starts_at"])})
			"weather_mutation":
				var new_weather := str(e.get("new_weather", ""))
				if new_weather != "":
					card_ctx["weather"] = new_weather
					events.append({"type": "weather_mutation",
						"weather": new_weather,
						"at": float(e["starts_at"])})
	card_ctx["applied_specials"] = applied

static func _deal_damage(attacker: Dictionary, defender: Dictionary,
		skill_mult: float, rng: RandomNumberGenerator, weather: String,
		now: float, events: Array, boards: Array, units: Array,
		card_ctx: Dictionary = {}) -> void:
	if not defender["alive"]:
		return
	# Card-adjusted hit/crit for the roll (percentage points).
	var atk_side := int(attacker["side"])
	var eff_attacker := attacker.duplicate()
	eff_attacker["crit_rate_pct"] = Combat.card_adjusted_crit_rate_pct(
		float(attacker["crit_rate_pct"]),
		_card_bonus(card_ctx, atk_side, "crit_rate", now))
	eff_attacker["hit_pct"] = Combat.card_adjusted_hit_pct(
		float(attacker["hit_pct"]),
		_card_bonus(card_ctx, atk_side, "hit", now))
	var roll: Dictionary = Combat.roll_attack(rng, eff_attacker, defender)
	if not roll.get("hit", false):
		return
	var raw: float = Combat.compute_damage({
		"atk": float(attacker["atk"]) * _output_ratio(attacker)
			* float(attacker.get("atk_mult", 1.0)),
		"skill_mult": skill_mult,
		"synergy_bonus": float(attacker["synergy_bonus"]),
		"counter_bonus": Power.counter_bonus(str(attacker["element"]),
			str(defender["element"])),
		"weather_bonus": Power.weather_bonus(str(attacker["element"]), weather),
		# Attack card adds with synergy/counter/weather (additive).
		"other_bonus": _atk_bonus(attacker, now)
			+ HiddenState.damage_bonus(attacker)
			+ _card_bonus(card_ctx, atk_side, "attack", now),
		"crit": bool(roll.get("crit", false)),
		"crit_damage_pct": Combat.card_adjusted_crit_damage_pct(
			float(attacker["crit_damage_pct"]),
			_card_bonus(card_ctx, atk_side, "crit_damage", now)),
		"defense": Combat.card_adjusted_defense(float(defender["def"]),
			_card_bonus(card_ctx, int(defender["side"]), "defense",
				now))})
	var actual := FamilySkills.apply_incoming(defender, raw, now)
	_apply_hp_loss(defender, actual, now, events, boards, units, rng, weather)

static func _apply_hp_loss(unit: Dictionary, amount: float, now: float,
		events: Array, boards: Array, units: Array,
		rng: RandomNumberGenerator, weather: String) -> void:
	if amount <= 0.0 or not unit["alive"]:
		return
	unit["hp"] = maxf(0.0, float(unit["hp"]) - amount)
	if float(unit["hp"]) > 0.0:
		return
	unit["alive"] = false
	boards[int(unit["side"])].damage_squad(int(unit["squad_id"]), 999999.0)
	events.append({"type": "death", "unit_id": unit["id"],
		"monster_id": unit["monster_id"], "tier": unit["tier"],
		"side": unit["side"], "at": now, "chest_roll": true})
	_recompute_synergy(units, boards, now)
	# Bomber self-destruct on death: circle small, atk x2 flat.
	if str(unit["role"]) == "bomber":
		events.append({"type": "self_destruct", "unit_id": unit["id"], "at": now})
		var victims := Skills.aoe_targets("circle_small", unit["pos"],
			Vector2.RIGHT, unit["pos"], units, int(unit["side"]))
		for v in victims:
			var raw: float = Combat.compute_damage({
				"atk": float(unit["atk"]) * 2.0, "skill_mult": 1.0,
				"synergy_bonus": 0.0,
				"counter_bonus": Power.counter_bonus(str(unit["element"]),
					str(v["element"])),
				"weather_bonus": Power.weather_bonus(str(unit["element"]), weather),
				"other_bonus": HiddenState.damage_bonus(unit), "crit": false,
				"crit_damage_pct": 150.0, "defense": float(v["def"])})
			var actual := FamilySkills.apply_incoming(v, raw, now)
			_apply_hp_loss(v, actual, now, events, boards, units, rng, weather)

static func _resolve_cast(cast: Dictionary, units: Array, by_id: Dictionary,
		rng: RandomNumberGenerator, weather: String, now: float,
		events: Array, boards: Array,
		card_ctx: Dictionary = {}) -> void:
	if cast.get("interrupted", false):
		return
	var caster: Dictionary = by_id.get(int(cast["caster_id"]), {})
	if caster.is_empty() or not caster["alive"]:
		return
	var shape := str(cast["shape"])
	events.append({"type": "skill", "unit_id": caster["id"], "shape": shape,
		"at": now})
	if shape == "self":
		caster["shield_reduction"] = SELF_SHIELD_REDUCTION
		caster["shield_reduction_until"] = now + SELF_SHIELD_SECONDS
		return
	if shape == "team":
		for u in units:
			if u["alive"] and int(u["side"]) == int(caster["side"]):
				u["atk_buff"] = TEAM_BUFF_ATK
				u["atk_buff_until"] = now + TEAM_BUFF_SECONDS
		return
	if Skills.is_heal(shape):
		var heal_amount := float(caster["atk"]) * HEAL_MULT \
			* _output_ratio(caster) * (1.0 + _card_bonus(card_ctx,
				int(caster["side"]), "attack", now))
		var targets: Array = []
		if shape == "circle_medium_ally":
			targets = Skills.aoe_targets(shape, caster["pos"], Vector2.RIGHT,
				cast["center"], units, int(caster["side"]), true)
		else:
			var t: Dictionary = by_id.get(int(cast["target_id"]), {})
			if not t.is_empty() and t["alive"]:
				targets = [t]
		for t in targets:
			t["hp"] = minf(float(t["max_hp"]), float(t["hp"]) + heal_amount)
		return
	var victims: Array = []
	if Skills.is_aoe(shape):
		victims = Skills.aoe_targets(shape, cast["origin"], cast["dir"],
			cast["center"], units, int(caster["side"]))
	else:
		var t: Dictionary = by_id.get(int(cast["target_id"]), {})
		if not t.is_empty() and t["alive"]:
			victims = [t]
	for v in victims:
		_deal_damage(caster, v, Skills.skill_mult(shape)
			* float(caster.get("skill_damage_mult", 1.0)), rng, weather, now,
			events, boards, units, card_ctx)
		if v["alive"] and str(cast["status"]) != "none":
			var seconds := 2.0 if str(cast["status"]) == "slow" else 1.0
			Combat.apply_status(v, str(cast["status"]), seconds, now)
	if shape == "line":
		# Charger dashes to the target's side.
		var t: Dictionary = by_id.get(int(cast["target_id"]), {})
		if not t.is_empty():
			caster["pos"] = (t["pos"] as Vector2) - (cast["dir"] as Vector2) * 0.9

## Representative Demo battle for duration verification (SDD 5.4):
## 6 squads per side (2 weak / 3 lesser / 1 strong), random families
## and cells from the battle RNG stream seed.
static func run_demo_battle(seed_value: int, by_id: Dictionary,
		opts: Dictionary = {}) -> Dictionary:
	var rngs = RngStreams.new(seed_value)
	var gen: RandomNumberGenerator = rngs.rng("team_gen")
	var pools := {"weak": [], "lesser": [], "strong": []}
	for m in by_id.values():
		if pools.has(str(m["tier"])):
			pools[str(m["tier"])].append(m)
	var teams: Array = []
	for side in 2:
		var cells: Array = []
		for x in 4:
			for y in 4:
				cells.append(Vector2i(x, y))
		# Fisher-Yates with the seeded stream (deterministic).
		for i in range(cells.size() - 1, 0, -1):
			var j := gen.randi_range(0, i)
			var tmp = cells[i]
			cells[i] = cells[j]
			cells[j] = tmp
		var team: Array = []
		var composition := ["weak", "weak", "lesser", "lesser", "lesser", "strong"]
		for i in composition.size():
			var pool: Array = pools[composition[i]]
			var monster: Dictionary = pool[gen.randi_range(0, pool.size() - 1)]
			team.append({"monster": monster, "cell": cells[i]})
		teams.append(team)
	var battle_opts := {"seed": seed_value, "weather": "none",
		"goblin_blade": by_id.get("goblin_blade", {})}
	for k in opts:
		battle_opts[k] = opts[k]
	return run_battle(teams[0], teams[1], battle_opts)
