extends RefCounted
## Task 2: 4x4 placement, squad HP pool, strict one-way synergy, speed (SDD §3).
## Latest ruling: synergy is ONE-WAY - only the generator element (生我者)
## counts as a synergy teammate; the receiver benefits.
## Figure notation: 「火自自」 = fire receiver + two own generator teammates
## (wood, 木生火); 「自火自」 double diagonal = wood-fire-wood on both diagonals.

const Board = preload("res://scripts/board.gd")
const Combat = preload("res://scripts/combat.gd")

func _mon(element: String, tier: String = "weak", hp: int = 100, role: String = "melee") -> Dictionary:
	return {"id": "m_" + element + "_" + tier, "name": element, "family": "test",
		"element": element, "role": role, "tier": tier, "hp": hp, "atk": 10}

func run(h) -> void:
	# --- 3.1 placement ---
	var board = Board.new()
	var placed := 0
	for i in 10:
		var r: Dictionary = board.place(_mon("fire"), Vector2i(i % 4, i / 4))
		if r.get("ok", false):
			placed += 1
	h.eq(placed, 10, "T2 place 10 squads ok")
	var r11: Dictionary = board.place(_mon("fire"), Vector2i(2, 2))
	h.check(not r11.get("ok", true), "T2 11th squad rejected")
	var board2 = Board.new()
	board2.place(_mon("fire"), Vector2i(0, 0))
	var dup: Dictionary = board2.place(_mon("water"), Vector2i(0, 0))
	h.check(not dup.get("ok", true), "T2 same cell second squad rejected")
	h.check(not board2.place(_mon("fire"), Vector2i(4, 0)).get("ok", true), "T2 out of 4x4 rejected")

	var board3 = Board.new()
	var boss_r: Dictionary = board3.place(_mon("fire", "boss", 2000, "boss"), Vector2i(1, 1))
	h.check(boss_r.get("ok", false), "T2 boss placed")
	h.check(board3.squad_at(Vector2i(1, 1)) != -1 and board3.squad_at(Vector2i(2, 1)) != -1,
		"T2 boss occupies 2 horizontal cells")
	h.check(not board3.place(_mon("water", "boss", 2000, "boss"), Vector2i(0, 3)).get("ok", true),
		"T2 second boss on same side rejected (1 per side)")
	var board4 = Board.new()
	h.check(not board4.place(_mon("fire", "boss", 2000, "boss"), Vector2i(3, 0)).get("ok", true),
		"T2 boss at right edge (needs 2 cells) rejected")

	# --- 3.1 squad HP pool / count decay ---
	var board5 = Board.new()
	var sq_r: Dictionary = board5.place(_mon("fire", "weak", 100), Vector2i(0, 0))
	var sq_id: int = sq_r["id"]
	var sq: Dictionary = board5.get_squad(sq_id)
	h.eq(int(sq["count"]), 10, "T2 weak squad count 10")
	h.approx(float(sq["max_hp"]), 1000.0, 0.01, "T2 squad HP pool = unit hp x count")
	board5.damage_squad(sq_id, 500.0)
	h.eq(board5.alive_count(sq_id), 5, "T2 50% HP -> alive count 5")
	h.approx(board5.output_ratio(sq_id), 0.5, 0.1, "T2 50% HP -> output 50%")
	board5.damage_squad(sq_id, 9999.0)
	h.check(not board5.get_squad(sq_id).get("alive", true), "T2 HP zero -> squad dead")
	h.eq(board5.squad_at(Vector2i(0, 0)), -1, "T2 dead squad frees its cell")
	h.check(board5.place(_mon("water"), Vector2i(0, 0)).get("ok", false),
		"T2 freed cell reusable (summon/split)")

	# --- 3.2 synergy strict one-way ---
	# 「火自自」: fire receiver at end + two wood generators (木生火) -> 1 line +5%
	var b = Board.new()
	b.place(_mon("wood"), Vector2i(0, 0))
	b.place(_mon("wood"), Vector2i(1, 0))
	var fire_id: int = b.place(_mon("fire"), Vector2i(2, 0))["id"]
	h.eq(b.synergy_lines(fire_id, 0.0), 1, "T2 figure fire+two generators at end -> 1 line")
	h.approx(b.synergy_bonus(fire_id, 0.0), 0.05, 0.0001, "T2 1 line = +5%")
	# receiver in the middle: wood-fire-wood
	var b_mid = Board.new()
	b_mid.place(_mon("wood"), Vector2i(0, 1))
	var mid_id: int = b_mid.place(_mon("fire"), Vector2i(1, 1))["id"]
	b_mid.place(_mon("wood"), Vector2i(2, 1))
	h.eq(b_mid.synergy_lines(mid_id, 0.0), 1, "T2 receiver in middle -> 1 line")
	# 「自火自」 double diagonal: fire centre, wood on 4 corners -> 2 lines +10%
	var b_diag = Board.new()
	for c in [Vector2i(0, 0), Vector2i(2, 0), Vector2i(0, 2), Vector2i(2, 2)]:
		b_diag.place(_mon("wood"), c)
	var diag_id: int = b_diag.place(_mon("fire"), Vector2i(1, 1))["id"]
	h.eq(b_diag.synergy_lines(diag_id, 0.0), 2, "T2 figure double diagonal -> 2 lines")
	h.approx(b_diag.synergy_bonus(diag_id, 0.0), 0.10, 0.0001, "T2 2 lines = +10%")
	# 「火水自」: fire receiver, water breaks the line -> no trigger
	var b_no = Board.new()
	var no_id: int = b_no.place(_mon("fire"), Vector2i(0, 0))["id"]
	b_no.place(_mon("water"), Vector2i(1, 0))
	b_no.place(_mon("wood"), Vector2i(2, 0))
	h.eq(b_no.synergy_lines(no_id, 0.0), 0, "T2 figure fire-water-wood -> no trigger")
	# gap: wood, empty, fire -> no trigger (隔空不觸發)
	var b_gap = Board.new()
	b_gap.place(_mon("wood"), Vector2i(0, 0))
	var gap_id: int = b_gap.place(_mon("fire"), Vector2i(2, 0))["id"]
	h.eq(b_gap.synergy_lines(gap_id, 0.0), 0, "T2 gap in line -> no trigger")
	# one-way: wood receiver with fire neighbours does NOT trigger
	# (wood generates fire, fire does not generate wood)
	var b_one = Board.new()
	b_one.place(_mon("fire"), Vector2i(0, 0))
	var wood_id: int = b_one.place(_mon("wood"), Vector2i(1, 0))["id"]
	b_one.place(_mon("fire"), Vector2i(2, 0))
	h.eq(b_one.synergy_lines(wood_id, 0.0), 0, "T2 one-way: generated element does not feed back")
	# water generates wood: water-wood-water triggers for wood
	var b_w = Board.new()
	b_w.place(_mon("water"), Vector2i(0, 0))
	var wood2_id: int = b_w.place(_mon("wood"), Vector2i(1, 0))["id"]
	b_w.place(_mon("water"), Vector2i(2, 0))
	h.eq(b_w.synergy_lines(wood2_id, 0.0), 1, "T2 water generates wood -> wood receiver triggers")
	# neutral never participates
	var b_neu = Board.new()
	b_neu.place(_mon("wood"), Vector2i(0, 0))
	var neu_id: int = b_neu.place(_mon("neutral"), Vector2i(1, 0))["id"]
	b_neu.place(_mon("wood"), Vector2i(2, 0))
	h.eq(b_neu.synergy_lines(neu_id, 0.0), 0, "T2 neutral element no synergy")
	# four lines cap +20%: fire centre, wood on all 8 neighbours
	var b4 = Board.new()
	for dx in [-1, 0, 1]:
		for dy in [-1, 0, 1]:
			if dx != 0 or dy != 0:
				b4.place(_mon("wood"), Vector2i(1 + dx, 1 + dy))
	var centre_id: int = b4.place(_mon("fire"), Vector2i(1, 1))["id"]
	h.eq(b4.synergy_lines(centre_id, 0.0), 4, "T2 four lines all trigger")
	h.approx(b4.synergy_bonus(centre_id, 0.0), 0.20, 0.0001, "T2 synergy capped +20%")
	# teammate death disconnects that line, others remain
	var b_death = Board.new()
	var left_id: int = b_death.place(_mon("wood"), Vector2i(0, 1))["id"]
	b_death.place(_mon("wood"), Vector2i(2, 1))
	b_death.place(_mon("wood"), Vector2i(1, 0))
	b_death.place(_mon("wood"), Vector2i(1, 2))
	var recv_id: int = b_death.place(_mon("fire"), Vector2i(1, 1))["id"]
	h.eq(b_death.synergy_lines(recv_id, 0.0), 2, "T2 cross formation 2 lines before death")
	b_death.damage_squad(left_id, 99999.0)
	h.eq(b_death.synergy_lines(recv_id, 0.0), 1, "T2 generator death disconnects its line only")
	# reinforcement joins synergy after 3 seconds
	var b_re = Board.new()
	b_re.place(_mon("wood"), Vector2i(0, 0))
	var re_recv: int = b_re.place(_mon("fire"), Vector2i(1, 0))["id"]
	b_re.place(_mon("wood"), Vector2i(2, 0), {"is_reinforcement": true, "joined_at": 0.0})
	h.eq(b_re.synergy_lines(re_recv, 2.9), 0, "T2 reinforcement at 2.9s not yet in synergy")
	h.eq(b_re.synergy_lines(re_recv, 3.0), 1, "T2 reinforcement at 3.0s joins synergy")

	# --- 3.3 speed conversion ---
	h.approx(Combat.cells_per_second(100.0), 1.0, 0.0001, "T2 speed 100 = 1.0 cell/s")
	h.approx(Combat.cells_per_second(140.0), 1.4, 0.0001, "T2 speed 140 = 1.4 cell/s")
	var pos := Vector2.ZERO
	for i in 200:  # 10 seconds at 20 tick/s
		pos = Combat.move_towards(pos, Vector2(100, 0), 0.05, 100.0)
	h.approx(pos.x, 10.0, 0.1, "T2 speed 100 moves 10 cells in 10s")
	var fast := Vector2.ZERO
	var slow := Vector2.ZERO
	for i in 200:
		fast = Combat.move_towards(fast, Vector2(100, 0), 0.05, 154.0)
		slow = Combat.move_towards(slow, Vector2(100, 0), 0.05, 76.0)
	h.approx(fast.x / slow.x, 154.0 / 76.0, 0.01, "T2 speed 154 vs 76 displacement proportional")
