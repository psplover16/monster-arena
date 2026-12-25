extends RefCounted
## Task 5: summon system (SDD §6). Adjacent empty cell first (front
## priority); board full -> merge into same-type squad in 8-neighborhood
## (fewest count); no same type -> summon does not trigger, no CD spent.

const Board = preload("res://scripts/board.gd")
const Summon = preload("res://scripts/summon.gd")
const MonsterData = preload("res://scripts/monster_data.gd")

func run(h) -> void:
	var data: Dictionary = MonsterData.load_from("res://data/monsters.json")
	var by_id: Dictionary = data["by_id"]
	var blade: Dictionary = by_id["goblin_blade"]
	var spear: Dictionary = by_id["goblin_spearman"]

	# --- adjacent empty: reinforcement appears in front-priority cell ---
	var board = Board.new()
	var placed: Dictionary = board.place(blade, Vector2i(1, 1))
	var summoner_id := int(placed["id"])
	var res: Dictionary = Summon.try_summon(board, summoner_id, blade, 2, 10.0,
		Vector2i(1, 0))
	h.check(res.get("ok", false) and res.get("triggered", false),
		"T5 summon triggers with adjacent empty cell")
	h.eq(res.get("mode", ""), "new_squad", "T5 summon creates new squad in empty cell")
	h.eq(res.get("cell", Vector2i(-9, -9)), Vector2i(2, 1),
		"T5 reinforcement takes front-priority adjacent cell")
	var squad: Dictionary = board.get_squad(int(res["squad_id"]))
	h.eq(int(squad["count"]), 2, "T5 reinforcement squad count = summoned count")
	h.approx(float(squad["hp"]), 225.0 * 2.0, 0.001,
		"T5 reinforcement HP = count x unit HP")
	h.check(bool(squad["is_reinforcement"]), "T5 reinforcement flagged for synergy delay")

	# --- full board, same type in 8-neighborhood: merge, fewest count ---
	var full = Board.new()
	var center_id := -1
	var merge_target_id := -1
	for x in 4:
		for y in 4:
			var mon: Dictionary = spear
			if x == 1 and y == 1:
				mon = blade  # summoner
			if x == 2 and y == 1:
				mon = blade  # same-type neighbor, will be damaged to fewest
			var p: Dictionary = full.place(mon, Vector2i(x, y),
				{"bypass_squad_cap": true})
			if x == 1 and y == 1:
				center_id = int(p["id"])
			if x == 2 and y == 1:
				merge_target_id = int(p["id"])
	# damage merge target to 3 alive of 6
	full.damage_squad(merge_target_id, 225.0 * 3.0)
	var hp_before := float(full.get_squad(merge_target_id)["hp"])
	var res2: Dictionary = Summon.try_summon(full, center_id, blade, 2, 10.0,
		Vector2i(1, 0))
	h.check(res2.get("triggered", false), "T5 full board summon still triggers via merge")
	h.eq(res2.get("mode", ""), "merge", "T5 full board merges into same-type squad")
	h.eq(int(res2.get("squad_id", -1)), merge_target_id,
		"T5 merge picks same-type neighbor squad")
	h.approx(float(full.get_squad(merge_target_id)["hp"]) - hp_before,
		225.0 * 2.0, 0.001, "T5 merged HP increases by new units full HP")
	h.eq(full.squad_count(), 16, "T5 merge occupies no new cell (still 16 squads)")

	# --- full board, no same type in 8-neighborhood: no trigger ---
	var full2 = Board.new()
	var center2 := -1
	for x in 4:
		for y in 4:
			var mon2: Dictionary = spear
			if x == 1 and y == 1:
				mon2 = blade
			var p2: Dictionary = full2.place(mon2, Vector2i(x, y),
				{"bypass_squad_cap": true})
			if x == 1 and y == 1:
				center2 = int(p2["id"])
	var res3: Dictionary = Summon.try_summon(full2, center2, blade, 2, 10.0,
		Vector2i(1, 0))
	h.check(not res3.get("triggered", true),
		"T5 full board no same-type neighbor: summon does not trigger")
	h.eq(res3.get("mode", ""), "none", "T5 no-trigger mode reported (caller keeps CD)")

	# --- merge count cap: tier full count x2 ---
	var cap_board = Board.new()
	var c_id := -1
	var t_id := -1
	for x in 4:
		for y in 4:
			var mon3: Dictionary = spear
			if x == 1 and y == 1 or x == 2 and y == 1:
				mon3 = blade
			var p3: Dictionary = cap_board.place(mon3, Vector2i(x, y),
				{"bypass_squad_cap": true})
			if x == 1 and y == 1:
				c_id = int(p3["id"])
			if x == 2 and y == 1:
				t_id = int(p3["id"])
	# blade lesser full = 6, cap = 12; summon 20 -> clamped to +6
	var res4: Dictionary = Summon.try_summon(cap_board, c_id, blade, 20, 10.0,
		Vector2i(1, 0))
	h.eq(int(res4.get("added", -1)), 6, "T5 merge clamped at tier full count x2 cap")
	h.eq(int(cap_board.get_squad(t_id)["count"]), 12,
		"T5 merged count at cap 12")

	# --- reinforcement cannot chain-summon (flag check used by family skill) ---
	h.check(Summon.can_summon({"is_reinforcement": false}),
		"T5 normal squad may summon")
	h.check(not Summon.can_summon({"is_reinforcement": true}),
		"T5 reinforcement squad may not chain-summon")
