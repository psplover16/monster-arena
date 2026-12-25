extends RefCounted
## Task 1: monster data, balance.cfg, RNG streams, power/win-rate (SDD §2).

const MonsterData = preload("res://scripts/monster_data.gd")
const Balance = preload("res://scripts/balance.gd")
const RngStreams = preload("res://scripts/rng_streams.gd")
const Power = preload("res://scripts/power.gd")

func _base_monster() -> Dictionary:
	return {
		"id": "test_mon", "name": "測試怪", "family": "dragon", "element": "fire",
		"role": "melee", "tier": "weak", "hp": 100, "atk": 10, "def": 0,
		"speed": 100, "crit_rate_pct": 0, "crit_damage_pct": 150,
		"hit_pct": 100, "dodge_pct": 0, "tenacity_pct": 0,
		"attack_range": 1.0, "attack_interval": 1.0, "chest_drop_rate": 0.2,
		"unit_cost": 2.0, "recruit_price": 40,
		"skill": {"name": "測試技", "cd": 6, "shape": "single", "status": "none"},
	}

func run(h) -> void:
	# --- 2.1 monster data loading ---
	var res: Dictionary = MonsterData.load_from("res://data/monsters.json")
	h.check(res.get("ok", false), "T1 monsters.json loads ok, errors=%s" % str(res.get("errors", [])))
	var monsters: Array = res.get("monsters", [])
	h.eq(monsters.size(), 112, "T1 11 families 112 monsters (Batch D)")
	var fam_count := {}
	var tier_count := {}
	var elem_ok := true
	var cost_ok := true
	for m in monsters:
		fam_count[m["family"]] = int(fam_count.get(m["family"], 0)) + 1
		var key := "%s/%s" % [m["family"], m["tier"]]
		tier_count[key] = int(tier_count.get(key, 0)) + 1
		var want: String = {"dragon": "fire", "lava": "fire",
			"deepsea": "water", "void": "water", "goblin": "wood",
			"elf": "wood", "demon": "metal", "mech": "metal",
			"undead": "earth", "vampire": "earth",
			"slime": "neutral"}.get(m["family"], "?")
		if m["element"] != want:
			elem_ok = false
		if m["tier"] == "lesser" and (float(m["unit_cost"]) < 4.0 or float(m["unit_cost"]) > 7.0):
			cost_ok = false
		if m["tier"] == "boss" and (float(m["unit_cost"]) < 45.0 or float(m["unit_cost"]) > 60.0):
			cost_ok = false
	for fam in ["dragon", "deepsea", "goblin", "undead", "vampire",
			"demon", "mech", "elf", "lava", "void"]:
		h.eq(fam_count.get(fam, 0), 11, "T1 %s 11 species" % fam)
	h.eq(fam_count.get("slime", 0), 2, "T1 slime 2 species")
	for fam in ["dragon", "deepsea", "goblin", "undead", "vampire",
			"demon", "mech", "elf", "lava", "void"]:
		h.eq(tier_count.get(fam + "/weak", 0), 4, "T1 %s weak x4" % fam)
		h.eq(tier_count.get(fam + "/lesser", 0), 4, "T1 %s lesser x4" % fam)
		h.eq(tier_count.get(fam + "/strong", 0), 2, "T1 %s strong x2" % fam)
		h.eq(tier_count.get(fam + "/boss", 0), 1, "T1 %s boss x1" % fam)
	h.check(elem_ok, "T1 family elements per SDD 16.7 (metal demon/mech, wood goblin/elf, water deepsea/void, fire lava/dragon, earth undead/vampire, neutral slime)")
	h.check(cost_ok, "T1 lesser cost in 4-7, boss cost in 45-60")
	var by_id: Dictionary = res.get("by_id", {})
	var young: Dictionary = by_id.get("young_dragon", {})
	h.eq(young.get("hp", 0), 80, "T1 young_dragon hp 80")
	h.eq(young.get("atk", 0), 13, "T1 young_dragon atk 13")
	h.eq(by_id.get("dragon_knight", {}).get("speed", 0), 120, "T1 dragon_knight speed 120 (balance adj 2)")
	h.eq(by_id.get("goblin_wolf_rider", {}).get("speed", 0), 154, "T1 wolf rider speed 154")
	h.eq(by_id.get("hermit_crab", {}).get("speed", 0), 76, "T1 hermit crab speed 76")
	h.eq(MonsterData.validate_monsters(monsters).size(), 0, "T1 shipped data passes validation")

	# --- 2.1 bad data must error naming species + field ---
	var missing := _base_monster()
	missing.erase("hp")
	var errs1: Array = MonsterData.validate_monsters([missing])
	h.check(errs1.size() > 0 and str(errs1).contains("test_mon") and str(errs1).contains("hp"),
		"T1 missing hp reported with species+field: %s" % str(errs1))
	var neg := _base_monster()
	neg["hp"] = -5
	var errs2: Array = MonsterData.validate_monsters([neg])
	h.check(errs2.size() > 0 and str(errs2).contains("hp"), "T1 negative hp reported: %s" % str(errs2))
	var crit := _base_monster()
	crit["crit_rate_pct"] = 101
	var errs3: Array = MonsterData.validate_monsters([crit])
	h.check(errs3.size() > 0 and str(errs3).contains("crit_rate_pct"),
		"T1 crit_rate>100 reported: %s" % str(errs3))
	var bad_elem := _base_monster()
	bad_elem["element"] = "plasma"
	h.check(MonsterData.validate_monsters([bad_elem]).size() > 0, "T1 unknown element reported")

	# --- 2.2 balance.cfg ---
	var bal: Dictionary = Balance.load_from("res://config/balance.cfg")
	h.check(bal.get("ok", false), "T1 balance.cfg loads ok, errors=%s" % str(bal.get("errors", [])))
	var params: Dictionary = bal.get("params", {})
	h.eq(int(params.get("starting_gold", 0)), 1000, "T1 starting_gold 1000")
	h.eq(int(params.get("tick_rate", 0)), 20, "T1 tick_rate 20/s")
	h.approx(Balance.odds(0.5, 0.10, params), 1.80, 0.001, "T1 odds win0.5 rake10% = 1.80")
	h.approx(Balance.odds(0.5, 0.03, params), 1.94, 0.001, "T1 odds win0.5 rake3% = 1.94")
	h.approx(Balance.odds_for_tier(0.5, 1, params), 1.80, 0.001, "T1 tier1 rake 10% odds 1.80")
	h.approx(Balance.odds_for_tier(0.5, 4, params), 1.94, 0.001, "T1 tier4 rake 3% odds 1.94")
	# changing the parameter changes the result (no hard-coding)
	var params2 := params.duplicate(true)
	params2["rake"] = [0.03, 0.08, 0.05, 0.03]
	h.approx(Balance.odds_for_tier(0.5, 1, params2), 1.94, 0.001,
		"T1 editing rake param changes odds")
	h.approx(Balance.odds(0.99, 0.10, params), 1.05, 0.001, "T1 odds clamped to min 1.05")
	h.approx(Balance.odds(0.01, 0.10, params), 20.0, 0.001, "T1 odds clamped to max 20")
	var bad_params := params.duplicate(true)
	bad_params["rake"] = [0.9, 0.08, 0.05, 0.03]
	h.check(Balance.validate(bad_params).size() > 0, "T1 rake >0.5 rejected")
	var bad_caps := params.duplicate(true)
	bad_caps["bet_caps"] = [100, 50, 2000, 10000]
	h.check(Balance.validate(bad_caps).size() > 0, "T1 non-increasing bet caps rejected")
	var bad_prob := params.duplicate(true)
	bad_prob["chest_drop_weak"] = 1.5
	h.check(Balance.validate(bad_prob).size() > 0, "T1 probability >1 rejected")

	# --- 2.3 RNG streams ---
	h.eq(RngStreams.STREAM_NAMES.size(), 6, "T1 six RNG streams")
	for n in ["team_gen", "battle", "chest_drop", "chest_content", "beggar", "weather"]:
		h.check(RngStreams.STREAM_NAMES.has(n), "T1 stream exists: " + n)
	var a = RngStreams.new(20261225)
	var b = RngStreams.new(20261225)
	var same := true
	for n in RngStreams.STREAM_NAMES:
		for i in 100:
			if a.randf(n) != b.randf(n):
				same = false
	h.check(same, "T1 same master seed -> all 6 streams identical (100 each)")
	var c = RngStreams.new(20261225)
	for i in 50:
		c.randf("chest_drop")
	var battle_untouched := true
	var d = RngStreams.new(20261225)
	for i in 100:
		if c.randf("battle") != d.randf("battle"):
			battle_untouched = false
	h.check(battle_untouched, "T1 consuming chest_drop does not affect battle stream")
	var e = RngStreams.new(999)
	var differs := false
	var f = RngStreams.new(20261225)
	for i in 20:
		if e.randf("battle") != f.randf("battle"):
			differs = true
	h.check(differs, "T1 different master seed -> different sequence")

	# --- 2.4 power / win-rate ---
	h.approx(Power.base_power(young), 35.1, 0.2, "T1 young dragon base power ~35.1")
	h.approx(Power.effective_power(young), 38.7, 0.3, "T1 young dragon effective power ~38.7")
	h.approx(Power.win_rate_from_power(100.0, 100.0), 0.5, 0.001, "T1 power 1:1 win 0.50")
	h.approx(Power.win_rate_from_power(200.0, 100.0), 0.80, 0.01, "T1 power 2:1 win ~0.80")
	var wr10: float = Power.win_rate_from_power(1000.0, 100.0)
	h.check(wr10 > 0.95 and wr10 <= 0.99, "T1 power 10:1 win in (0.95,0.99], actual=%.4f" % wr10)
	h.approx(Power.win_rate_from_power(0.0, 100.0), 0.0, 0.0001, "T1 zero power -> win 0, no NaN")
	h.approx(Power.win_rate_from_power(100.0, 0.0), 1.0, 0.0001, "T1 opponent zero -> win 1, no NaN")

	# bookmaker blind spot: identical stats, only counter direction swapped
	var fire_mon := _base_monster()
	var wood_mon := _base_monster()
	wood_mon["element"] = "metal"
	var book_fw: float = Power.estimate_win_rate([fire_mon], [wood_mon], "none", true)
	var book_wf: float = Power.estimate_win_rate([wood_mon], [fire_mon], "none", true)
	h.approx(book_fw, book_wf, 0.0001, "T1 bookmaker blind to counter (fire>metal == metal>fire)")
	h.approx(book_fw, 0.5, 0.001, "T1 bookmaker sees equal teams as 0.5")
	var real_fw: float = Power.estimate_win_rate([fire_mon], [wood_mon], "none", false)
	var real_wf: float = Power.estimate_win_rate([wood_mon], [fire_mon], "none", false)
	h.check(real_fw > 0.5 and real_wf < 0.5 and absf(real_fw - real_wf) > 0.01,
		"T1 real estimate reflects counter (fw=%.4f wf=%.4f)" % [real_fw, real_wf])
	var book_sunny: float = Power.estimate_win_rate([fire_mon], [wood_mon], "sunny", true)
	h.check(book_sunny > book_fw, "T1 bookmaker does reflect weather (sunny boosts fire)")
