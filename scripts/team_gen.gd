extends RefCounted
## System team generation (SDD 8.1): squad count 3-10, total power gap
## within +-20%, event tier decides monster strength (tier1 weak,
## tier2 lesser mix, tier3 strong-heavy, tier4 boss battle).
## All 11 families (Batch D); may be same-family or cross-family.
## Slime has only weak/boss species: a lesser/strong slot rolled for a
## slime-primary team falls back to another family with that tier.
## Individual
## RNG +-10% on attributes, never on chest drop rate / loyalty.
## Entries are {monster, cell, count, power} ready for battle.run_battle.

const Power = preload("res://scripts/power.gd")
const Weather = preload("res://scripts/weather.gd")
const HiddenState = preload("res://scripts/hidden_state.gd")

const FAMILIES: Array = ["dragon", "deepsea", "goblin", "undead",
	"vampire", "demon", "mech", "elf", "lava", "void", "slime"]
const TIERS: Array = ["weak", "lesser", "strong", "boss"]
const SQUAD_COUNT := {"weak": 10, "lesser": 6, "strong": 3, "boss": 1}
const RNG_FIELDS: Array = ["hp", "atk", "def", "speed", "crit_rate_pct",
	"crit_damage_pct", "hit_pct", "dodge_pct", "tenacity_pct"]

static func generate_match(monsters: Array, params: Dictionary, streams,
		event_tier: int) -> Dictionary:
	var gen: RandomNumberGenerator = streams.rng("team_gen")
	var weather := Weather.roll(streams.rng("weather"))
	var period := Weather.roll_period(gen)
	var squad_total := gen.randi_range(int(params.get("squad_count_min", 3)),
		int(params.get("squad_count_max", 10)))
	var team_a := _gen_team(monsters, params, gen, event_tier, squad_total)
	var power_a := _team_power(team_a)
	var ratio_min := float(params.get("gen_power_ratio_min", 0.85))
	var ratio_max := float(params.get("gen_power_ratio_max", 1.18))
	var best: Array = []
	var best_gap := INF
	var attempts := int(params.get("gen_max_attempts", 200))
	for attempt in attempts:
		var candidate := _gen_team(monsters, params, gen, event_tier, squad_total)
		var ratio := power_a / _team_power(candidate)
		if ratio >= ratio_min and ratio <= ratio_max:
			best = candidate
			break
		var gap := absf(log(ratio))
		if gap < best_gap:
			best_gap = gap
			best = candidate
	var match_data := {
		"team_a": team_a, "team_b": best,
		"power_a": power_a, "power_b": _team_power(best),
		"weather": weather, "period": period,
		"event_tier": event_tier, "squad_count": squad_total,
	}
	# Hidden states (SDD 15.1): 0-2 squads per team, on entries only,
	# so bookmaker odds stay blind. Derived RNG, no stream shift.
	HiddenState.roll_for_match(match_data, streams.master_seed, params)
	return match_data

static func _team_power(team: Array) -> float:
	var total := 0.0
	for entry in team:
		total += float(entry["power"])
	return total

static func _gen_team(monsters: Array, params: Dictionary,
		gen: RandomNumberGenerator, event_tier: int,
		squad_total: int) -> Array:
	var weights: Array = params.get("gen_weights_tier%d" % event_tier,
		[1.0, 0.0, 0.0, 0.0])
	var primary: String = FAMILIES[gen.randi_range(0, FAMILIES.size() - 1)]
	var primary_share := float(params.get("gen_primary_family_share", 0.7))
	# Composition: tier4 guarantees exactly one boss squad.
	var composition: Array = []
	if event_tier == 4:
		composition.append("boss")
	while composition.size() < squad_total:
		composition.append(_pick_tier(weights, gen))
	# Cells: shuffled 4x4; boss placed first on a cell with room for 2.
	var cells: Array = []
	for x in 4:
		for y in 4:
			cells.append(Vector2i(x, y))
	for i in range(cells.size() - 1, 0, -1):
		var j := gen.randi_range(0, i)
		var tmp = cells[i]
		cells[i] = cells[j]
		cells[j] = tmp
	var used := {}
	var team: Array = []
	for tier in composition:
		var family := primary
		if tier != "boss" and gen.randf() > primary_share:
			var others: Array = FAMILIES.duplicate()
			others.erase(primary)
			family = others[gen.randi_range(0, others.size() - 1)]
		var pool: Array = _pool(monsters, family, tier)
		if pool.is_empty():
			# e.g. slime lesser/strong: reroll family among those
			# that actually have this tier.
			var capable: Array = []
			for fam in FAMILIES:
				if not _pool(monsters, fam, tier).is_empty():
					capable.append(fam)
			family = capable[gen.randi_range(0, capable.size() - 1)]
			pool = _pool(monsters, family, tier)
		var base: Dictionary = pool[gen.randi_range(0, pool.size() - 1)]
		var individual := _apply_individual_rng(base, params, gen)
		var cell := Vector2i(-1, -1)
		for c in cells:
			if used.has(c):
				continue
			if tier == "boss" and (c.x > 2 or used.has(c + Vector2i(1, 0))):
				continue
			cell = c
			break
		used[cell] = true
		if tier == "boss":
			used[cell + Vector2i(1, 0)] = true
		var count := int(SQUAD_COUNT[tier])
		team.append({
			"monster": individual, "cell": cell, "count": count,
			"power": Power.effective_power(individual) * float(count),
		})
	return team

static func _pick_tier(weights: Array, gen: RandomNumberGenerator) -> String:
	var roll := gen.randf()
	var acc := 0.0
	for i in weights.size():
		acc += float(weights[i])
		if roll < acc:
			return TIERS[i]
	return TIERS[weights.size() - 1]

static func _apply_individual_rng(base: Dictionary, params: Dictionary,
		gen: RandomNumberGenerator) -> Dictionary:
	var pct := float(params.get("individual_rng_pct", 0.10))
	var m: Dictionary = base.duplicate(true)
	for field in RNG_FIELDS:
		var factor := gen.randf_range(1.0 - pct, 1.0 + pct)
		var v := float(m[field]) * factor
		if field.ends_with("_pct"):
			v = clampf(v, 0.0, 100.0)
		m[field] = v
	return m

static func _pool(monsters: Array, family: String, tier: String) -> Array:
	var pool: Array = []
	for m in monsters:
		if m["family"] == family and m["tier"] == tier:
			pool.append(m)
	return pool
