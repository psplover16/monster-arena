extends RefCounted
## Batch B: hidden states + info brokers (SDD §15.1-§15.2).
## Fake-rate statistics N=10000 per tier, bookmaker blind spot,
## in-match price x1.5, forecast wrong in exactly 1-2 periods.

const HiddenState = preload("res://scripts/hidden_state.gd")
const InfoBroker = preload("res://scripts/info_broker.gd")
const Betting = preload("res://scripts/betting.gd")
const Battle = preload("res://scripts/battle.gd")
const TeamGen = preload("res://scripts/team_gen.gd")
const MonsterData = preload("res://scripts/monster_data.gd")
const Balance = preload("res://scripts/balance.gd")
const RngStreams = preload("res://scripts/rng_streams.gd")
const Flow = preload("res://scripts/game_flow.gd")

func _team(monsters: Array, ids: Array) -> Array:
	var by_id := {}
	for m in monsters:
		by_id[str(m["id"])] = m
	var team: Array = []
	for i in ids.size():
		team.append({"monster": by_id[ids[i]],
			"cell": Vector2i(i % 4, i / 4), "count": 6})
	return team

func run(h) -> void:
	var monsters: Array = MonsterData.load_from(
		"res://data/monsters.json")["monsters"]
	var params: Dictionary = Balance.load_from(
		"res://config/balance.cfg")["params"]

	# --- 15.1 roll: 0-2 per team, distinct squads, valid states ---
	var rng := RandomNumberGenerator.new()
	rng.seed = 424242
	var counts := {0: 0, 1: 0, 2: 0}
	var all_valid := true
	for n in 3000:
		var team := _team(monsters, ["young_dragon", "dragon_scout",
			"wyvern", "dragon_lancer", "dragon_mage", "dragon_guard"])
		var assigns := HiddenState.roll_for_team(team, rng, params)
		counts[assigns.size()] = int(counts.get(assigns.size(), 0)) + 1
		var seen := {}
		for a in assigns:
			if seen.has(a["index"]) \
					or not HiddenState.STATES.has(a["state"]):
				all_valid = false
			seen[a["index"]] = true
		if HiddenState.assignments_of(team).size() != assigns.size():
			all_valid = false
	h.check(all_valid, "BB hidden roll distinct squads + valid states")
	for c in [0, 1, 2]:
		h.check(int(counts[c]) > 700,
			"BB hidden count %d occurs ~1/3 (n=%d/3000)" % [c, counts[c]])
	# Small team clamps; re-roll clears previous assignment.
	var tiny := _team(monsters, ["young_dragon"])
	tiny[0]["hidden_state"] = "sealed"
	var tiny_assigns := HiddenState.roll_for_team(tiny, rng, params)
	h.check(tiny_assigns.size() <= 1, "BB hidden roll clamps to team size")

	# --- 15.1 generate_match carries hidden, odds blind to it ---
	var match_data := TeamGen.generate_match(monsters, params,
		RngStreams.new(777), 1)
	h.check(match_data.has("hidden_a") and match_data.has("hidden_b"),
		"BB generate_match rolls hidden states")
	h.check(match_data["hidden_a"].size() <= 2
		and match_data["hidden_b"].size() <= 2,
		"BB generate_match hidden <=2 per team")
	var team_a := _team(monsters, ["young_dragon", "wyvern", "dragon_mage"])
	var team_b := _team(monsters, ["goblin_spearman", "goblin_thief",
		"goblin_shaman"])
	var odds_clean := Betting.match_odds(team_a, team_b, "sunny", 1, params)
	team_a[0]["hidden_state"] = "wounded"
	team_a[1]["hidden_state"] = "poor_form"
	team_b[0]["hidden_state"] = "sealed"
	var odds_hidden := Betting.match_odds(team_a, team_b, "sunny", 1, params)
	h.approx(float(odds_hidden["odds_a"]), float(odds_clean["odds_a"]),
		0.000001, "BB blind spot: odds_a unchanged by hidden states")
	h.approx(float(odds_hidden["odds_b"]), float(odds_clean["odds_b"]),
		0.000001, "BB blind spot: odds_b unchanged by hidden states")
	var real_wr := HiddenState.real_win_rate(team_a, team_b, "sunny", params)
	team_a[0].erase("hidden_state")
	team_a[1].erase("hidden_state")
	team_b[0].erase("hidden_state")
	var real_clean := HiddenState.real_win_rate(team_a, team_b, "sunny",
		params)
	h.check(absf(real_wr - real_clean) > 0.001,
		"BB real win rate DOES move with hidden states")

	# --- 15.1 battle applies wounded / poor form / sealed ---
	var blade := {}
	for m in monsters:
		if str(m["id"]) == "goblin_blade":
			blade = m
	var mk := func(id: String, cell: Vector2i, hidden: String) -> Dictionary:
		var entry := {"monster": {}, "cell": cell}
		for m in monsters:
			if str(m["id"]) == id:
				entry["monster"] = m
		if hidden != "":
			entry["hidden_state"] = hidden
		return entry
	# Wounded: HP pool exactly -20% at battle start (snapshot t=0).
	var wounded_battle := Battle.run_battle(
		[mk.call("adult_dragon", Vector2i(3, 1), "wounded")],
		[mk.call("goblin_warlord", Vector2i(3, 1), "")],
		{"seed": 5, "weather": "none", "goblin_blade": blade,
			"record_snapshots": true})
	var snap0: Dictionary = wounded_battle["snapshots"][0]
	var wounded_unit: Dictionary = {}
	var healthy_unit: Dictionary = {}
	for u in snap0["units"]:
		if int(u["side"]) == 0:
			wounded_unit = u
		else:
			healthy_unit = u
	var adult_hp := 0.0
	for m in monsters:
		if str(m["id"]) == "adult_dragon":
			adult_hp = float(m["hp"])
	h.approx(float(wounded_unit["max_hp"]), adult_hp * 3.0 * 0.8, 0.01,
		"BB wounded squad HP pool -20% in battle")
	h.eq(str(wounded_unit["hidden_state"]), "wounded",
		"BB snapshot carries hidden_state")
	# Sealed: never casts, still fights (battle finishes / deals damage).
	var sealed_battle := Battle.run_battle(
		[mk.call("adult_dragon", Vector2i(3, 1), "sealed"),
			mk.call("young_dragon", Vector2i(2, 1), "")],
		[mk.call("kraken_young", Vector2i(3, 1), ""),
			mk.call("murloc", Vector2i(2, 1), "")],
		{"seed": 9, "weather": "none", "goblin_blade": blade})
	var sealed_casts := 0
	var other_casts := 0
	for ev in sealed_battle["events"]:
		if str(ev.get("type", "")) == "skill":
			if int(ev["unit_id"]) == 0:
				sealed_casts += 1
			else:
				other_casts += 1
	h.eq(sealed_casts, 0, "BB sealed unit never casts skill")
	h.check(other_casts > 0, "BB unsealed units still cast skills")
	h.check(bool(sealed_battle["finished"]),
		"BB sealed battle still finishes (basic attacks work)")
	# Poor form: damage bonus -0.15 on the unit.
	var unit := {"hp": 100.0, "max_hp": 100.0, "unit_hp": 10.0}
	HiddenState.apply_to_unit(unit, "poor_form", params)
	h.approx(HiddenState.damage_bonus(unit), -0.15, 0.0001,
		"BB poor form damage bonus -15%")
	var unit2 := {"hp": 100.0, "max_hp": 100.0, "unit_hp": 10.0}
	HiddenState.apply_to_unit(unit2, "wounded", params)
	h.approx(float(unit2["hp"]), 80.0, 0.001, "BB wounded hp x0.8")
	h.approx(float(unit2["unit_hp"]), 8.0, 0.001,
		"BB wounded unit_hp scales with pool (no double penalty)")

	# --- 15.2 pool: 6 brokers, 2 per tier, no reputation field ---
	var pool := InfoBroker.pool()
	h.eq(pool.size(), 6, "BB broker pool has 6 people")
	var tier_counts := {}
	var names := {}
	var looks := {}
	for b in pool:
		tier_counts[b["tier"]] = int(tier_counts.get(b["tier"], 0)) + 1
		names[b["name"]] = true
		looks[b["look"]] = true
		h.check(not b.has("reputation") and not b.has("trust")
			and not b.has("history"),
			"BB broker %s has NO reputation record" % b["name"])
	h.eq(int(tier_counts.get("honest", 0)), 2, "BB honest tier has 2")
	h.eq(int(tier_counts.get("middle", 0)), 2, "BB middle tier has 2")
	h.eq(int(tier_counts.get("cheap", 0)), 2, "BB cheap tier has 2")
	h.eq(names.size(), 6, "BB broker names unique")
	h.eq(looks.size(), 6, "BB broker looks unique (visually distinct)")

	# Daily roster: 1-3 distinct, deterministic per day.
	var roster_ok := true
	var roster_sizes := {}
	for day in range(1, 61):
		var roster := InfoBroker.brokers_for_day(20261225, day)
		roster_sizes[roster.size()] = true
		if roster.size() < 1 or roster.size() > 3:
			roster_ok = false
		var ids := {}
		for b in roster:
			if ids.has(b["id"]):
				roster_ok = false
			ids[b["id"]] = true
	h.check(roster_ok, "BB daily roster 1-3 distinct brokers")
	h.check(roster_sizes.size() >= 2, "BB daily roster size varies")
	var r1 := InfoBroker.brokers_for_day(20261225, 3)
	var r2 := InfoBroker.brokers_for_day(20261225, 3)
	h.eq(str(r1[0]["id"]), str(r2[0]["id"]),
		"BB daily roster deterministic for same day")

	# --- 15.2 fake-rate statistics, N=10000 per tier ---
	for tier in ["honest", "middle", "cheap"]:
		var broker := {}
		for b in pool:
			if str(b["tier"]) == tier:
				broker = b
		var stat_rng := RandomNumberGenerator.new()
		stat_rng.seed = 1000 + tier.length()
		var fakes := 0
		for n in 10000:
			if InfoBroker.roll_is_fake(broker, stat_rng, params):
				fakes += 1
		var expected: float = InfoBroker.TIER_FAKE_RATE[tier]
		h.approx(float(fakes) / 10000.0, expected, 0.015,
			"BB fake rate %s ~%d%% (actual %.3f)" % [tier,
				int(expected * 100), float(fakes) / 10000.0])

	# --- 15.2 pricing: base, broker factor, tier mult, in-match x1.5 ---
	var honest: Dictionary = pool[0]
	var middle: Dictionary = pool[2]
	var cheap: Dictionary = pool[4]
	h.eq(InfoBroker.price_for(honest, "hidden_state", 1, false, params), 50,
		"BB hidden info honest tier1 = 50")
	h.eq(InfoBroker.price_for(middle, "hidden_state", 1, false, params), 35,
		"BB hidden info middle = 35 (range 20-50)")
	h.eq(InfoBroker.price_for(cheap, "hidden_state", 1, false, params), 20,
		"BB hidden info cheap liar = 20")
	h.eq(InfoBroker.price_for(honest, "npc_hand", 1, false, params), 80,
		"BB npc hand base 80")
	h.eq(InfoBroker.price_for(honest, "counter", 1, false, params), 30,
		"BB counter base 30")
	h.eq(InfoBroker.price_for(honest, "hidden_state", 2, false, params), 150,
		"BB tier2 multiplier x3")
	h.eq(InfoBroker.price_for(honest, "hidden_state", 3, false, params), 500,
		"BB tier3 multiplier x10")
	h.eq(InfoBroker.price_for(honest, "hidden_state", 4, false, params), 1500,
		"BB tier4 multiplier x30")
	h.eq(InfoBroker.price_for(honest, "hidden_state", 1, true, params), 75,
		"BB in-match price = pre-match x1.5 (50->75)")
	h.eq(InfoBroker.price_for(cheap, "hidden_state", 1, true, params), 30,
		"BB in-match cheap 20->30")
	h.approx(float(InfoBroker.price_for(honest, "counter", 2, true, params)),
		float(InfoBroker.price_for(honest, "counter", 2, false, params)) * 1.5,
		0.51, "BB in-match x1.5 holds at tier2")

	# --- buying: truth, fake differs, no action points, balance guard ---
	var md := TeamGen.generate_match(monsters, params,
		RngStreams.new(31337), 1)
	# Force a known truth: left squad 0 wounded, right side clean.
	for entry in md["team_a"]:
		entry.erase("hidden_state")
	for entry in md["team_b"]:
		entry.erase("hidden_state")
	md["team_a"][0]["hidden_state"] = "wounded"
	var schedule := InfoBroker.make_weather_schedule(20261225, "morning",
		"sunny")
	var context := {"match_data": md, "schedule": schedule,
		"npc_available": false, "npc_hands": []}
	var session = InfoBroker.new(params, 99)
	var buy_honest: Dictionary = session.buy(honest, "hidden_state", 1,
		false, 1000, context, {"force_fake": false})
	h.check(bool(buy_honest["ok"]), "BB buy hidden info ok")
	h.eq(int(buy_honest["action_points_cost"]), 0,
		"BB buying in arena costs no action points")
	h.check(str(buy_honest["report_text"]).contains("帶傷"),
		"BB honest hidden report shows the wounded squad")
	var buy_fake: Dictionary = session.buy(cheap, "hidden_state", 1,
		false, 1000, context, {"force_fake": true})
	h.check(str(buy_fake["report_text"]) != str(buy_honest["report_text"]),
		"BB fake hidden report differs from truth")
	var buy_poor: Dictionary = session.buy(honest, "hidden_state", 1,
		false, 10, context, {"force_fake": false})
	h.check(not bool(buy_poor["ok"]), "BB insufficient balance rejected")
	var buy_npc: Dictionary = session.buy(honest, "npc_hand", 1, false,
		1000, context, {"force_fake": false})
	h.check(not bool(buy_npc["ok"])
		and str(buy_npc["error"]) == "npc_not_available",
		"BB npc hand interface: not available before Batch C, no charge")
	# npc_hand interface works when hands are supplied (Batch C shape).
	var npc_context := {"match_data": md, "schedule": schedule,
		"npc_available": true,
		"npc_hands": [{"name": "觀眾甲", "side": 0,
			"cards": ["攻擊力卡", "回血卡"]}]}
	var buy_npc2: Dictionary = session.buy(honest, "npc_hand", 1, false,
		1000, npc_context, {"force_fake": false})
	h.check(bool(buy_npc2["ok"])
		and str(buy_npc2["report_text"]).contains("攻擊力卡"),
		"BB npc hand interface reports supplied hands")
	var buy_npc_fake: Dictionary = session.buy(cheap, "npc_hand", 1, false,
		1000, npc_context, {"force_fake": true})
	h.check(str(buy_npc_fake["report_text"])
		!= str(buy_npc2["report_text"]),
		"BB fake npc hand differs from truth")
	# skill_cd + counter kinds.
	var buy_cd: Dictionary = session.buy(honest, "skill_cd", 1, true, 1000,
		context, {"force_fake": false})
	h.check(bool(buy_cd["ok"]) and str(buy_cd["report_text"]).contains("CD"),
		"BB skill CD info reports cooldowns")
	h.eq(int(buy_cd["price"]),
		InfoBroker.price_for(honest, "skill_cd", 1, true, params),
		"BB skill CD in-match price charged")
	var buy_cd_fake: Dictionary = session.buy(cheap, "skill_cd", 1, false,
		1000, context, {"force_fake": true})
	h.check(str(buy_cd_fake["report_text"]) != str(buy_cd["report_text"]),
		"BB fake skill CD differs from truth")
	var buy_counter: Dictionary = session.buy(honest, "counter", 1, false,
		1000, context, {"force_fake": false})
	var buy_counter_fake: Dictionary = session.buy(cheap, "counter", 1,
		false, 1000, context, {"force_fake": true})
	h.check(str(buy_counter_fake["report_text"])
		!= str(buy_counter["report_text"]),
		"BB fake counter info flips the claim")

	# --- post-match reveal: liar named, honest confirmed, once only ---
	var lines: Array = session.reveal_lines()
	var joined := "\n".join(lines)
	h.check(joined.contains("說謊") and joined.contains(str(cheap["name"])),
		"BB reveal names the lying broker (soliloquy)")
	h.check(joined.contains(str(honest["name"])),
		"BB reveal also confirms honest broker")
	h.eq(session.reveal_lines().size(), 0,
		"BB reveal announced once only")

	# --- weather forecast: today remaining + tomorrow, fake 1-2 slots ---
	h.eq(schedule["today"].size(), 6,
		"BB forecast today = remaining periods from morning")
	h.eq(schedule["tomorrow"].size(), 7,
		"BB forecast tomorrow = all 7 periods")
	h.eq(str(schedule["today"][0]["weather"]), "sunny",
		"BB forecast anchored to current weather")
	var forecast_session = InfoBroker.new(params, 7)
	var buy_fc: Dictionary = forecast_session.buy(honest,
		"weather_forecast", 1, false, 1000, context,
		{"force_fake": false})
	h.check(bool(buy_fc["ok"])
		and InfoBroker.schedule_diff_count(buy_fc["data"], schedule) == 0,
		"BB honest forecast equals truth sheet")
	var fake_diffs_ok := true
	for n in 200:
		var s2 = InfoBroker.new(params, 500 + n)
		var bf: Dictionary = s2.buy(cheap, "weather_forecast", 1, false,
			1000, context, {"force_fake": true})
		var diff := InfoBroker.schedule_diff_count(bf["data"], schedule)
		if diff < 1 or diff > 2:
			fake_diffs_ok = false
	h.check(fake_diffs_ok,
		"BB fake forecast wrong in exactly 1-2 periods (200 samples)")
	# Two brokers' sheets side by side, labelled, not overwritten.
	var buy_fc2: Dictionary = forecast_session.buy(cheap,
		"weather_forecast", 1, false, 1000, context,
		{"force_fake": true})
	var sheets: Array = forecast_session.forecast_sheets()
	h.eq(sheets.size(), 2, "BB two forecast sheets kept side by side")
	h.check(str(sheets[0]["broker_name"]) == str(honest["name"])
		and str(sheets[1]["broker_name"]) == str(cheap["name"]),
		"BB forecast sheets labelled by broker name")
	# Period-switch reveal: wrong slot names the broker; mutation exempt.
	var fake_sheet: Dictionary = buy_fc2["data"]
	var wrong_period := ""
	var actual_weather := ""
	for day_key in ["today", "tomorrow"]:
		for i in fake_sheet[day_key].size():
			if str(fake_sheet[day_key][i]["weather"]) \
					!= str(schedule[day_key][i]["weather"]):
				wrong_period = str(fake_sheet[day_key][i]["period"])
				actual_weather = str(schedule[day_key][i]["weather"])
				var line := forecast_session.check_weather_reveal(
					day_key, wrong_period, actual_weather, true)
				h.eq(line, "",
					"BB weather mutation card never counts as lying")
				line = forecast_session.check_weather_reveal(
					day_key, wrong_period, actual_weather, false)
				h.check(line.contains(str(cheap["name"])),
					"BB period-switch reveal names lying forecaster")
				break
		if wrong_period != "":
			break
	h.check(wrong_period != "", "BB fake forecast has a wrong period")
	# Sleep weather = forecast truth tomorrow dawn.
	var state := {"gold": 1000, "day": 1, "day_seed": 20261225,
		"weather": "sunny", "period": "morning", "action_points": 7}
	var slept := Flow.sleep(state)
	h.eq(str(slept["weather"]), str(schedule["tomorrow"][0]["weather"]),
		"BB sleep weather matches honest forecast tomorrow dawn")

	# --- UI wiring present in main.gd (broker entry + reveal) ---
	var main_src := FileAccess.get_file_as_string("res://scripts/main.gd")
	h.check(main_src.contains("情報販子") and main_src.contains("_buy_info")
		and main_src.contains("_build_broker_panel"),
		"BB arena UI has broker entry + panel")
	h.check(main_src.contains("_reveal_suffix")
		and main_src.contains("check_weather_reveal"),
		"BB UI shows post-match + weather reveal")
