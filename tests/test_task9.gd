extends RefCounted
## Task 9: two-layer chest drops, grab vs beggar, contents (SDD §10).
## Poor-player doubling REMOVED by user ruling - must not exist.

const Balance = preload("res://scripts/balance.gd")
const RngStreams = preload("res://scripts/rng_streams.gd")
const Chest = preload("res://scripts/chest.gd")

func _params() -> Dictionary:
	return Balance.load_from("res://config/balance.cfg")["params"]

func run(h) -> void:
	var params := _params()

	# --- 10.1 two-layer probabilities, 10000 rolls per tier ---
	var expect_drop := {"weak": 0.20, "lesser": 0.35, "strong": 0.60, "boss": 0.90}
	var expect_grade := {
		"weak": {"small": 0.80, "mid": 0.20},
		"lesser": {"small": 0.40, "mid": 0.50, "high": 0.10},
		"strong": {"mid": 0.40, "high": 0.50, "special": 0.10},
		"boss": {"mid": 0.20, "high": 0.50, "special": 0.30},
	}
	for tier in expect_drop:
		var streams = RngStreams.new(31337)
		var drops := 0
		var grades := {}
		for i in 10000:
			var g := Chest.roll_drop(tier, params, streams.rng("chest_drop"))
			if g != "":
				drops += 1
				grades[g] = int(grades.get(g, 0)) + 1
		h.approx(float(drops) / 10000.0, float(expect_drop[tier]), 0.015,
			"T9 %s drop rate" % tier)
		for grade in expect_grade[tier]:
			h.approx(float(grades.get(grade, 0)) / float(maxi(1, drops)),
				float(expect_grade[tier][grade]), 0.015,
				"T9 %s grade %s share" % [tier, grade])
	# boss can drop mid chest: ~18% of all boss deaths
	var streams2 = RngStreams.new(999)
	var boss_mid := 0
	for i in 10000:
		if Chest.roll_drop("boss", params, streams2.rng("chest_drop")) == "mid":
			boss_mid += 1
	h.approx(float(boss_mid) / 10000.0, 0.18, 0.015,
		"T9 boss drops mid chest ~18% of deaths")

	# --- 10.2 grab window 5s, beggar dynamic delay ---
	var grab = Chest.GrabField.new(params, RngStreams.new(7))
	grab.beggar_enabled = false  # isolate the 5s window; beggar race tested below
	var id1: int = grab.spawn("mid", 0.0)
	h.check(grab.player_grab(id1, 4.9)["ok"], "T9 grab at 4.9s succeeds")
	var id2: int = grab.spawn("mid", 10.0)
	# force beggar far away by checking expiry path on a fresh field
	var grab2 = Chest.GrabField.new(params, RngStreams.new(8))
	grab2.beggar_enabled = false
	var id3: int = grab2.spawn("small", 0.0)
	grab2.update(5.0)
	h.check(not grab2.player_grab(id3, 5.0)["ok"], "T9 chest gone at 5.0s")
	h.eq(grab2.collected.size(), 0, "T9 expired chest not collected")

	# beggar grabs if player idle; delay shrinks per player grab, floor 0.2
	var grab3 = Chest.GrabField.new(params, RngStreams.new(11))
	var idb: int = grab3.spawn("high", 0.0)
	grab3.update(1.0)
	h.check(grab3.beggar_taken == 1 and not grab3.player_grab(idb, 1.0)["ok"],
		"T9 beggar takes idle chest, no double award")
	var grab4 = Chest.GrabField.new(params, RngStreams.new(12))
	var base_delay := grab4.current_delay()
	for i in 10:
		var cid: int = grab4.spawn("small", float(i * 10))
		grab4.player_grab(cid, float(i * 10))
	h.approx(grab4.current_delay(), maxf(0.2, base_delay - 0.5), 0.0001,
		"T9 beggar delay shrinks 0.05 per player grab, floor 0.2")
	grab4.reset_match()
	h.approx(grab4.current_delay(), base_delay, 0.0001,
		"T9 beggar delay resets each match")
	h.eq(grab4.collected.size(), 10, "T9 no per-match grab cap")

	# --- 10.3 contents: gold ranges, card rates, tier scale ---
	var ranges := {"small": [5, 20], "mid": [20, 60],
		"high": [60, 150], "special": [150, 400]}
	for grade in ranges:
		var st = RngStreams.new(4242)
		var in_range := true
		for i in 2000:
			var c: Dictionary = Chest.roll_content(grade, 1, params,
				st.rng("chest_content"))
			if c["type"] == "gold":
				if int(c["gold"]) < ranges[grade][0] or int(c["gold"]) > ranges[grade][1]:
					in_range = false
		h.check(in_range, "T9 %s gold within range" % grade)
	var card_expect := {"mid": 0.10, "high": 0.25, "special": 0.60}
	for grade in card_expect:
		var st = RngStreams.new(5151)
		var cards := 0
		for i in 10000:
			var c: Dictionary = Chest.roll_content(grade, 1, params,
				st.rng("chest_content"))
			if c["type"] == "card":
				cards += 1
		h.approx(float(cards) / 10000.0, float(card_expect[grade]), 0.01,
			"T9 %s card rate" % grade)
	# tier scale x8 at tier 4 (gold only check via small chest)
	var st4 = RngStreams.new(6161)
	var scaled_ok := true
	for i in 500:
		var c: Dictionary = Chest.roll_content("small", 4, params,
			st4.rng("chest_content"))
		if int(c["gold"]) < 40 or int(c["gold"]) > 160:
			scaled_ok = false
	h.check(scaled_ok, "T9 tier4 chest gold scaled x8")

	# --- open all: sum as-is, NO poor doubling regardless of balance ---
	var opened: Dictionary = Chest.open_all(["mid", "high"], 1, params,
		RngStreams.new(21).rng("chest_content"))
	var manual := 0
	for c in opened["contents"]:
		manual += int(c.get("gold", 0))
	h.eq(int(opened["gold"]), manual, "T9 open_all gold = sum, no doubling")
	h.eq(opened["contents"].size(), 2, "T9 open_all opens every chest")
