extends RefCounted
## Task 7: team generation, weather, day/night (SDD §8).

const MonsterData = preload("res://scripts/monster_data.gd")
const Balance = preload("res://scripts/balance.gd")
const RngStreams = preload("res://scripts/rng_streams.gd")
const TeamGen = preload("res://scripts/team_gen.gd")
const Weather = preload("res://scripts/weather.gd")
const Power = preload("res://scripts/power.gd")

func _params() -> Dictionary:
	return Balance.load_from("res://config/balance.cfg")["params"]

func run(h) -> void:
	var monsters: Array = MonsterData.load_from("res://data/monsters.json")["monsters"]
	var params := _params()

	# --- 8.1 generation invariants over 1000 matches, all event tiers ---
	var ratio_ok := true
	var count_ok := true
	var boss_ok := true
	var family_ok := true
	var cell_ok := true
	for i in 1000:
		var tier := i % 4 + 1
		var streams = RngStreams.new(10000 + i)
		var m: Dictionary = TeamGen.generate_match(monsters, params, streams, tier)
		var pa := float(m["power_a"])
		var pb := float(m["power_b"])
		var ratio := pa / pb
		if ratio < 0.8 or ratio > 1.25:
			ratio_ok = false
		for team in [m["team_a"], m["team_b"]]:
			if team.size() < 3 or team.size() > 10:
				count_ok = false
			var bosses := 0
			var used := {}
			for entry in team:
				var mon: Dictionary = entry["monster"]
				if mon["tier"] == "boss":
					bosses += 1
				if not ["dragon", "deepsea", "goblin", "undead", "vampire",
						"demon", "mech", "elf", "lava", "void",
						"slime"].has(mon["family"]):
					family_ok = false
				var cells: Array = [entry["cell"]]
				if mon["tier"] == "boss":
					cells.append(entry["cell"] + Vector2i(1, 0))
				for c in cells:
					if c.x < 0 or c.x > 3 or c.y < 0 or c.y > 3 or used.has(c):
						cell_ok = false
					used[c] = true
			if bosses > 1:
				boss_ok = false
			if tier == 4 and bosses != 1:
				boss_ok = false
			if tier == 1:
				for entry in team:
					if entry["monster"]["tier"] != "weak":
						boss_ok = false
	h.check(ratio_ok, "T7 1000 matches power ratio within 0.8-1.25")
	h.check(count_ok, "T7 squad counts within 3-10")
	h.check(boss_ok, "T7 boss at most 1 per side, tier4 boss battle, tier1 weak only")
	h.check(family_ok, "T7 all 11 families generate (Batch D)")
	h.check(cell_ok, "T7 cells inside 4x4, no overlap, boss 2 cells")

	# --- determinism: same seed regenerates identical match ---
	var m1: Dictionary = TeamGen.generate_match(monsters, params, RngStreams.new(42), 3)
	var m2: Dictionary = TeamGen.generate_match(monsters, params, RngStreams.new(42), 3)
	h.eq(JSON.stringify(m1["team_a"]), JSON.stringify(m2["team_a"]),
		"T7 same seed same team_a")
	h.eq(m1["weather"], m2["weather"], "T7 same seed same weather")

	# --- individual RNG +-10%, chest drop rate untouched ---
	var rng_ok := true
	var base_by_id := {}
	for mon in monsters:
		base_by_id[mon["id"]] = mon
	for i in 50:
		var mm: Dictionary = TeamGen.generate_match(monsters, params,
			RngStreams.new(500 + i), 2)
		for team in [mm["team_a"], mm["team_b"]]:
			for entry in team:
				var mon: Dictionary = entry["monster"]
				var base: Dictionary = base_by_id[mon["id"]]
				for field in ["hp", "atk", "speed"]:
					var v := float(mon[field]) / float(base[field])
					if v < 0.899 or v > 1.101:
						rng_ok = false
				if float(mon["chest_drop_rate"]) != float(base["chest_drop_rate"]):
					rng_ok = false
	h.check(rng_ok, "T7 individual RNG within +-10%, chest rate not RNG'd")

	# --- 8.2 weather distribution 10000 rolls, each 20% +-1% ---
	var streams = RngStreams.new(777)
	var counts := {}
	for i in 10000:
		var w := Weather.roll(streams.rng("weather"))
		counts[w] = int(counts.get(w, 0)) + 1
	h.eq(counts.size(), 5, "T7 five weather types")
	for w in Weather.WEATHERS:
		h.approx(float(counts.get(w, 0)) / 10000.0, 0.20, 0.01,
			"T7 weather %s ~20%%" % w)

	# --- weather damage modifiers ---
	h.approx(1.0 + Power.weather_bonus("fire", "sunny"), 1.05, 0.0001,
		"T7 sunny fire x1.05")
	h.approx(1.0 + Power.weather_bonus("water", "sunny"), 0.95, 0.0001,
		"T7 sunny water x0.95")
	h.approx(1.0 + Power.weather_bonus("fire", "fog"), 1.0, 0.0001,
		"T7 fog no effect on Demo fire")
	h.approx(1.0 + Power.weather_bonus("wood", "fog"), 1.0, 0.0001,
		"T7 fog no effect on Demo wood")
	h.approx(1.0 + Power.weather_bonus("wood", "thunderstorm"), 0.95, 0.0001,
		"T7 thunderstorm wood x0.95")

	# --- day/night: 7 periods, Demo families no bonus ---
	h.eq(Weather.PERIODS.size(), 7, "T7 seven periods")
	h.check(Weather.is_night("dusk") and Weather.is_night("night")
		and Weather.is_night("midnight") and not Weather.is_night("morning"),
		"T7 dusk onward counts as night")
	for family in ["dragon", "deepsea", "goblin"]:
		for period in Weather.PERIODS:
			if Weather.day_night_bonus(family, period) != 0.0:
				h.check(false, "T7 Demo day/night bonus zero")
				return
	h.check(true, "T7 Demo day/night bonus zero all periods")
