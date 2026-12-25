extends RefCounted
## Task 6: Demo three families data + family skills (SDD §7).
## Dragon scale/roar, deepsea bubble shield, goblin horn, boss transform.

const FamilySkills = preload("res://scripts/family_skills.gd")
const Board = preload("res://scripts/board.gd")
const Summon = preload("res://scripts/summon.gd")
const MonsterData = preload("res://scripts/monster_data.gd")
const Combat = preload("res://scripts/combat.gd")

func _unit(id: int, side: int, family: String, pos: Vector2,
		opts: Dictionary = {}) -> Dictionary:
	var u := {
		"id": id, "side": side, "role": "melee", "family": family,
		"monster_id": "", "element": "fire", "pos": pos,
		"hp": 100.0, "max_hp": 100.0, "atk": 20.0, "def": 0.0,
		"speed": 100.0, "tenacity_pct": 0.0, "range": 1.0,
		"alive": true, "statuses": {}, "is_reinforcement": false,
	}
	for k in opts:
		u[k] = opts[k]
	FamilySkills.init_state(u, 0.0)
	return u

func run(h) -> void:
	var data: Dictionary = MonsterData.load_from("res://data/monsters.json")
	var by_id: Dictionary = data["by_id"]
	var monsters: Array = data["monsters"]

	# --- 7.1 data: 33 species, 11 per family, tier split 4/4/2/1 ---
	h.eq(monsters.size(), 112, "T6 data has 112 species (Batch D)")
	for family in ["dragon", "deepsea", "goblin"]:
		var counts := {"weak": 0, "lesser": 0, "strong": 0, "boss": 0}
		var total := 0
		for m in monsters:
			if m["family"] == family:
				total += 1
				counts[m["tier"]] += 1
		h.eq(total, 11, "T6 family %s has 11 species" % family)
		h.check(counts["weak"] == 4 and counts["lesser"] == 4
			and counts["strong"] == 2 and counts["boss"] == 1,
			"T6 family %s tier split 4/4/2/1" % family)
	h.eq(by_id["young_dragon"]["element"], "fire", "T6 dragon element fire")
	h.eq(by_id["murloc"]["element"], "water", "T6 deepsea element water")
	h.eq(by_id["goblin_blade"]["element"], "wood", "T6 goblin element wood")
	h.approx(float(by_id["dragon_knight"]["speed"]), 120.0, 0.001,
		"T6 dragon knight speed 120 (balance ruling)")

	# --- 7.2 dragon scale: HP 71% -> -5%, 69% -> -10%, 39% -> -15% ---
	var dragon := _unit(1, 0, "dragon", Vector2.ZERO, {"hp": 71.0})
	h.approx(FamilySkills.apply_incoming(dragon, 100.0, 0.0), 95.0, 0.001,
		"T6 dragon scale HP71% takes 95 of 100")
	dragon["hp"] = 69.0
	h.approx(FamilySkills.apply_incoming(dragon, 100.0, 0.0), 90.0, 0.001,
		"T6 dragon scale HP69% takes 90 of 100")
	dragon["hp"] = 39.0
	h.approx(FamilySkills.apply_incoming(dragon, 100.0, 0.0), 85.0, 0.001,
		"T6 dragon scale HP39% takes 85 of 100")
	h.approx(FamilySkills.dragon_scale_alpha(0.71), 0.45, 0.001,
		"T6 dragon scale alpha weak tier 0.45")
	h.approx(FamilySkills.dragon_scale_alpha(0.5), 0.72, 0.001,
		"T6 dragon scale alpha mid tier 0.72")
	h.approx(FamilySkills.dragon_scale_alpha(0.39), 1.0, 0.001,
		"T6 dragon scale alpha strong tier 1.0")

	# --- 7.2 dragon roar: HP<50% once, radius 2 stun 1s, tenacity shortens ---
	var roarer := _unit(1, 0, "dragon", Vector2.ZERO, {"hp": 49.0})
	var near_e := _unit(2, 1, "deepsea", Vector2(1.5, 0), {"tenacity_pct": 20.0})
	var far_e := _unit(3, 1, "deepsea", Vector2(2.5, 0))
	h.check(FamilySkills.roar_if_needed(roarer, [roarer, near_e, far_e], 10.0),
		"T6 dragon roar triggers below 50% HP")
	h.check(Combat.has_status(near_e, "stun", 10.7),
		"T6 roar stuns enemy in radius 2 (tenacity 20% -> 0.8s)")
	h.check(not Combat.has_status(near_e, "stun", 10.9),
		"T6 roar stun expires at 0.8s vs tenacity 20%")
	h.check(not Combat.has_status(far_e, "stun", 10.1),
		"T6 roar does not reach enemy outside radius 2")
	roarer["hp"] = 90.0
	roarer["hp"] = 40.0
	h.check(not FamilySkills.roar_if_needed(roarer, [roarer, near_e], 20.0),
		"T6 dragon roar only once per battle")

	# --- 7.2 bubble shield: blocks 3 hits, 4th lands, regen after 25s ---
	var fish := _unit(1, 1, "deepsea", Vector2.ZERO)
	h.approx(FamilySkills.apply_incoming(fish, 50.0, 0.0), 0.0, 0.001,
		"T6 bubble shield blocks hit 1")
	h.approx(FamilySkills.apply_incoming(fish, 50.0, 1.0), 0.0, 0.001,
		"T6 bubble shield blocks hit 2")
	h.approx(FamilySkills.apply_incoming(fish, 50.0, 2.0), 0.0, 0.001,
		"T6 bubble shield blocks hit 3")
	h.approx(FamilySkills.apply_incoming(fish, 50.0, 3.0), 50.0, 0.001,
		"T6 bubble shield broken: hit 4 lands")
	FamilySkills.update(fish, 26.9)
	h.approx(FamilySkills.apply_incoming(fish, 50.0, 26.9), 50.0, 0.001,
		"T6 bubble shield not back at 24.9s after break")
	FamilySkills.update(fish, 27.0)
	h.approx(FamilySkills.apply_incoming(fish, 50.0, 27.0), 0.0, 0.001,
		"T6 bubble shield regenerated 3 layers at 25.0s after break")

	# --- 7.2 goblin horn count: cost 5.8 caller -> 2 blades ---
	h.eq(FamilySkills.horn_blade_count(5.8, 5.8, 6), 2,
		"T6 horn: caller cost 5.8 -> 2 blade reinforcements")
	h.check(FamilySkills.horn_blade_count(1.8, 5.8, 6) >= 1,
		"T6 horn: weak caller still summons at least 1")

	# --- 7.2 horn trigger + reinforcement cannot horn + no team cap ---
	var board = Board.new()
	var blade: Dictionary = by_id["goblin_blade"]
	var horn_units: Array = []
	var cells: Array = []
	for x in 4:
		for y in 4:
			cells.append(Vector2i(x, y))
	# 10 goblin squads on board, each blows horn -> 10 reinforcements,
	# total cells never exceeds 16 (merge when full).
	var placed_ids: Array = []
	for i in 10:
		var p: Dictionary = board.place(blade, cells[i],
			{"bypass_squad_cap": true})
		placed_ids.append(int(p["id"]))
	var summoned := 0
	for pid in placed_ids:
		var u := _unit(pid, 0, "goblin", Vector2.ZERO,
			{"hp": 40.0, "monster_id": "goblin_blade"})
		if FamilySkills.horn_if_needed(u, board, pid, blade, 5.0, Vector2i(1, 0)):
			summoned += 1
		horn_units.append(u)
	h.eq(summoned, 10, "T6 all 10 goblin squads blow horn (no team cap)")
	var occupied := 0
	for c in cells:
		if board.squad_at(c) != -1:
			occupied += 1
	h.check(occupied <= 16, "T6 field never exceeds 16 cells (occupied=%d)" % occupied)
	var reinf := _unit(99, 0, "goblin", Vector2.ZERO,
		{"hp": 40.0, "is_reinforcement": true, "monster_id": "goblin_blade"})
	h.check(not FamilySkills.horn_if_needed(reinf, board, 99, blade, 6.0,
		Vector2i(1, 0)), "T6 reinforcement squad does not blow horn")

	# --- 7.3 boss transform: ancient dragon HP<50%, 2s invuln, HP kept ---
	var ancient := _unit(1, 0, "dragon", Vector2.ZERO,
		{"monster_id": "ancient_dragon", "hp": 980.0, "max_hp": 2000.0,
		"atk": 165.0, "range": 1.0})
	h.check(FamilySkills.transform_if_needed(ancient, 10.0),
		"T6 ancient dragon transforms below 50% HP")
	h.approx(FamilySkills.apply_incoming(ancient, 500.0, 11.0), 0.0, 0.001,
		"T6 transform invulnerable during 2s animation")
	h.approx(float(ancient["hp"]), 980.0, 0.001,
		"T6 transform keeps HP, no heal")
	FamilySkills.update(ancient, 12.0)
	h.check(FamilySkills.apply_incoming(ancient, 100.0, 12.1) > 0.0,
		"T6 transform invuln ends after 2s")
	h.approx(float(ancient["range"]), 3.5, 0.001,
		"T6 ancient dragon form keeps distance (range 3.5)")
	h.check(not FamilySkills.transform_if_needed(ancient, 20.0),
		"T6 transform only once per battle")
	var warlord := _unit(2, 1, "goblin", Vector2(5, 0),
		{"monster_id": "goblin_warlord", "hp": 40.0})
	h.check(not FamilySkills.transform_if_needed(warlord, 10.0),
		"T6 goblin warlord has no transform")
