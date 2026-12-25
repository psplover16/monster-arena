extends RefCounted
## 4x4 formation board, squad HP pool, strict one-way synergy (SDD 3).
## One side's board: max 10 squads, boss occupies 2 horizontal cells,
## max 1 boss per side. Synergy: receiver benefits only from generator
## teammates (生我者); a line = 3 consecutive cells on one of 4 axes
## containing the receiver plus two living generator squads.
## Each axis counts at most once; 4 axes max -> +20% cap.
## Reinforcement squads join synergy 3 seconds after entering.

const Power = preload("res://scripts/power.gd")

const SIZE := 4
const MAX_SQUADS := 10
const SQUAD_COUNT := {"weak": 10, "lesser": 6, "strong": 3, "boss": 1}
const AXES: Array = [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(1, -1)]

var _cells: Dictionary = {}  # Vector2i -> squad id
var _squads: Dictionary = {}  # id -> squad Dictionary
var _next_id := 1

func place(monster: Dictionary, cell: Vector2i, opts: Dictionary = {}) -> Dictionary:
	var alive_squads := 0
	for s in _squads.values():
		if s["alive"]:
			alive_squads += 1
	# Summons bypass the 10-squad placement cap; the 16-cell grid is
	# their limit (SDD 7.2: 10 goblin squads may each summon).
	if alive_squads >= MAX_SQUADS and not bool(opts.get("bypass_squad_cap", false)):
		return {"ok": false, "error": "board already has 10 squads"}
	var tier: String = str(monster.get("tier", "weak"))
	var occupied: Array = [cell]
	if tier == "boss":
		for s in _squads.values():
			if s["tier"] == "boss" and s["alive"]:
				return {"ok": false, "error": "boss limit 1 per side"}
		occupied.append(cell + Vector2i(1, 0))
	for c in occupied:
		if c.x < 0 or c.x >= SIZE or c.y < 0 or c.y >= SIZE:
			return {"ok": false, "error": "cell out of 4x4 board: %s" % str(c)}
		if _cells.has(c):
			return {"ok": false, "error": "cell occupied: %s" % str(c)}
	var count := int(opts.get("count", int(SQUAD_COUNT.get(tier, 1))))
	var unit_hp := float(monster.get("hp", 1))
	var id := _next_id
	_next_id += 1
	var squad := {
		"id": id,
		"monster_id": str(monster.get("id", "")),
		"element": str(monster.get("element", "neutral")),
		"tier": tier,
		"role": str(monster.get("role", "melee")),
		"cell": cell,
		"cells": occupied.duplicate(),
		"count": count,
		"max_count": count,
		"full_count": int(SQUAD_COUNT.get(tier, 1)),
		"unit_hp": unit_hp,
		"hp": unit_hp * float(count),
		"max_hp": unit_hp * float(count),
		"alive": true,
		"is_reinforcement": bool(opts.get("is_reinforcement", false)),
		"joined_at": float(opts.get("joined_at", 0.0)),
	}
	_squads[id] = squad
	for c in occupied:
		_cells[c] = id
	return {"ok": true, "id": id}

func squad_at(cell: Vector2i) -> int:
	return int(_cells.get(cell, -1))

func get_squad(id: int) -> Dictionary:
	return _squads.get(id, {})

func squad_count() -> int:
	return _squads.size()

func damage_squad(id: int, amount: float) -> void:
	if not _squads.has(id):
		return
	var squad: Dictionary = _squads[id]
	squad["hp"] = maxf(0.0, float(squad["hp"]) - amount)
	if float(squad["hp"]) <= 0.0 and squad["alive"]:
		squad["alive"] = false
		for c in squad["cells"]:
			_cells.erase(c)

func alive_count(id: int) -> int:
	var squad: Dictionary = _squads.get(id, {})
	if squad.is_empty() or not squad["alive"]:
		return 0
	return clampi(int(ceil(float(squad["hp"]) / float(squad["unit_hp"]))),
		0, int(squad["max_count"]))

func output_ratio(id: int) -> float:
	var squad: Dictionary = _squads.get(id, {})
	if squad.is_empty() or int(squad["max_count"]) == 0:
		return 0.0
	return float(alive_count(id)) / float(squad.get("full_count", squad["max_count"]))

func _in_synergy(squad: Dictionary, now: float) -> bool:
	if not squad["alive"]:
		return false
	if squad["is_reinforcement"] and now - float(squad["joined_at"]) < 3.0:
		return false
	return true

func synergy_lines(id: int, now: float) -> int:
	var squad: Dictionary = _squads.get(id, {})
	if squad.is_empty() or not _in_synergy(squad, now):
		return 0
	var generator := Power.generator_of(str(squad["element"]))
	if generator == "":
		return 0
	var origin: Vector2i = squad["cell"]
	var lines := 0
	for axis in AXES:
		var dir: Vector2i = axis
		var axis_ok := false
		for start_offset in [-2, -1, 0]:
			var seen_ids := {}
			var window_ok := true
			for step in 3:
				var c: Vector2i = origin + dir * (start_offset + step)
				if c == origin:
					continue
				var other_id := squad_at(c)
				if other_id == -1 or other_id == id or seen_ids.has(other_id):
					window_ok = false
					break
				seen_ids[other_id] = true
				var other: Dictionary = _squads[other_id]
				if str(other["element"]) != generator or not _in_synergy(other, now):
					window_ok = false
					break
			if window_ok and seen_ids.size() == 2:
				axis_ok = true
				break
		if axis_ok:
			lines += 1
	return mini(lines, 4)

func synergy_bonus(id: int, now: float) -> float:
	return float(synergy_lines(id, now)) * 0.05


func all_squads() -> Array:
	return _squads.values()

## Merge summoned units into an existing squad (SDD 6.1): new units join
## at full HP; count capped at tier full count x2. Returns units added.
func add_to_squad(id: int, add_count: int) -> int:
	if not _squads.has(id) or add_count <= 0:
		return 0
	var squad: Dictionary = _squads[id]
	if not squad["alive"]:
		return 0
	var cap := int(squad.get("full_count", squad["max_count"])) * 2
	var added := mini(add_count, cap - int(squad["count"]))
	if added <= 0:
		return 0
	squad["count"] = int(squad["count"]) + added
	squad["max_count"] = maxi(int(squad["max_count"]), int(squad["count"]))
	squad["hp"] = float(squad["hp"]) + float(added) * float(squad["unit_hp"])
	squad["max_hp"] = float(squad["max_hp"]) + float(added) * float(squad["unit_hp"])
	return added
