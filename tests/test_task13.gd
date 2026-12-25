extends RefCounted
## Task 13 integration (SDD §14): 10 end-to-end matches (2 chest-only,
## 2 hedge, 2 demo-single, 4 normal), asset conservation, no negative,
## balance sim duration + family win rates recorded.
const Flow = preload("res://scripts/game_flow.gd")
const SaveGame = preload("res://scripts/save_game.gd")
const MonsterData = preload("res://scripts/monster_data.gd")
const Balance = preload("res://scripts/balance.gd")

func run(h) -> void:
	var monsters: Array = MonsterData.load_from("res://data/monsters.json")["monsters"]
	var params := Balance.load_from("res://config/balance.cfg")
	var modes := ["normal","normal","normal","normal","chest_only","chest_only",
		"hedge","hedge","demo_single","demo_single"]
	for i in modes.size():
		var state := SaveGame.default_state()
		state["gold"] = 5000
		var before := int(state["gold"])
		var r := Flow.run_match(state, monsters, params, 1000 + i * 17, modes[i], 1)
		h.check(r["ok"], "T13 match %d %s ok" % [i, modes[i]])
		h.check(int(r["state"]["gold"]) >= 0, "T13 match %d no negative gold" % i)
		var delta := int(r["state"]["gold"]) - before
		h.eq(delta, int(r["ticket_delta"]) + int(r["chest_gold"]),
			"T13 match %d asset conservation" % i)
		h.check(r["duration"] > 0.0 and r["duration"] <= 180.0,
			"T13 match %d duration bounded" % i)
		if modes[i] == "chest_only":
			h.eq(int(r["tickets"]), 0, "T13 chest-only no tickets")
		if modes[i] == "hedge":
			h.eq(int(r["tickets"]), 2, "T13 hedge two tickets")
		if modes[i] == "demo_single":
			h.eq(int(r["tickets"]), 1, "T13 demo single ticket")
	# Balance sim: family pairings, duration target 60-90 avg
	var sim := Flow.balance_sim(monsters, params, 24, 4242)
	h.check(sim["matches"] >= 72, "T13 balance sim matches run")
	h.check(sim["avg_duration"] >= 40.0 and sim["avg_duration"] <= 120.0,
		"T13 avg duration sane (actual=%.1f)" % sim["avg_duration"])
	for pair in sim["pairs"]:
		var wr := float(sim["pairs"][pair]["win_rate_a"])
		h.check(wr >= 0.0 and wr <= 1.0, "T13 pair %s win rate recorded %.3f" % [pair, wr])
	print("T13 BALANCE avg_duration=%.1f pairs=%s" % [sim["avg_duration"], str(sim["pairs"])])
