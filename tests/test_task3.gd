extends RefCounted
## Task 3: role targeting, movement, hit/crit, additive damage, tenacity (SDD §4).
## Latest ruling: ALL percentage bonuses ADD (synergy+counter+weather),
## then multiply base. 100 atk, +10 synergy, fire counters wood +15,
## sunny fire +5, def 0 -> 130 (not multiplicative 132.8).

const Combat = preload("res://scripts/combat.gd")
const Power = preload("res://scripts/power.gd")
const RngStreams = preload("res://scripts/rng_streams.gd")

func _unit(id: int, side: int, role: String, pos: Vector2, opts: Dictionary = {}) -> Dictionary:
	var u := {
		"id": id, "side": side, "role": role, "element": "fire", "pos": pos,
		"hp": 100.0, "max_hp": 100.0, "atk": 10.0, "def": 0.0, "speed": 100.0,
		"crit_rate_pct": 0.0, "crit_damage_pct": 150.0, "hit_pct": 100.0,
		"dodge_pct": 0.0, "tenacity_pct": 0.0,
		"range": 3.5 if role in ["ranged", "mage", "healer"] else 1.0,
		"synergy_bonus": 0.0, "alive": true, "statuses": {},
	}
	for k in opts:
		u[k] = opts[k]
	return u

func run(h) -> void:
	# --- 4.1 assassin targets backline healer (10 seeds, deterministic) ---
	var assassin_ok := true
	for _seed_i in 10:
		var units := [
			_unit(1, 0, "assassin", Vector2(0, 0)),
			_unit(2, 1, "tank", Vector2(1, 0)),
			_unit(3, 1, "healer", Vector2(5, 0)),
			_unit(4, 1, "ranged", Vector2(4, 0)),
		]
		var pick: Dictionary = Combat.pick_target(units[0], units)
		if int(pick.get("target_id", -1)) != 3:
			assassin_ok = false
	h.check(assassin_ok, "T3 assassin first target is healer (10 seeds)")

	# --- 4.1 healer heals lowest HP ally; full HP -> attacks ---
	var healer := _unit(1, 0, "healer", Vector2(0, 0))
	var allies := [
		healer,
		_unit(2, 0, "melee", Vector2(1, 0), {"hp": 80.0}),
		_unit(3, 0, "melee", Vector2(2, 0), {"hp": 50.0}),
		_unit(4, 0, "melee", Vector2(3, 0), {"hp": 30.0}),
		_unit(5, 1, "melee", Vector2(6, 0)),
	]
	var heal_pick: Dictionary = Combat.pick_target(healer, allies)
	h.check(int(heal_pick.get("target_id", -1)) == 4 and heal_pick.get("kind", "") == "heal",
		"T3 healer heals lowest-HP ally (30%)")
	var full := [
		healer,
		_unit(2, 0, "melee", Vector2(1, 0)),
		_unit(5, 1, "melee", Vector2(6, 0)),
	]
	var atk_pick: Dictionary = Combat.pick_target(healer, full)
	h.check(int(atk_pick.get("target_id", -1)) == 5 and atk_pick.get("kind", "") == "attack",
		"T3 healer with all allies full HP attacks enemy")

	# --- 4.1 ranged stays in range, approaches when out of range ---
	var ranged := _unit(1, 0, "ranged", Vector2(0, 0))
	var enemy_close := _unit(2, 1, "melee", Vector2(3, 0))
	var step1: Dictionary = Combat.step_unit(ranged, [ranged, enemy_close], 0.05, 0.0)
	h.approx(float(step1.get("moved", -1.0)), 0.0, 0.0001, "T3 ranged in range does not move")
	h.eq(step1.get("action", ""), "attack", "T3 ranged in range attacks")
	var ranged2 := _unit(1, 0, "ranged", Vector2(0, 0))
	var enemy_far := _unit(2, 1, "melee", Vector2(10, 0))
	for i in 400:
		Combat.step_unit(ranged2, [ranged2, enemy_far], 0.05, float(i) * 0.05)
	h.approx((ranged2["pos"] as Vector2).distance_to(enemy_far["pos"]), 3.5, 0.01,
		"T3 ranged approaches and stops at range edge 3.5")

	# --- 4.1 target death -> retarget next tick, never attack corpse ---
	var melee := _unit(1, 0, "melee", Vector2(0, 0))
	var near_e := _unit(2, 1, "melee", Vector2(1, 0))
	var far_e := _unit(3, 1, "melee", Vector2(5, 0))
	h.eq(int(Combat.pick_target(melee, [melee, near_e, far_e]).get("target_id", -1)), 2,
		"T3 melee targets nearest enemy")
	near_e["alive"] = false
	near_e["hp"] = 0.0
	h.eq(int(Combat.pick_target(melee, [melee, near_e, far_e]).get("target_id", -1)), 3,
		"T3 target death -> retargets living enemy")

	# --- 4.2 hit / crit statistics (fixed seed, N=10000) ---
	h.approx(Combat.effective_hit_pct(90.0, 5.0), 85.0, 0.001, "T3 hit90 dodge5 -> 85%")
	h.approx(Combat.effective_hit_pct(50.0, 80.0), 5.0, 0.001, "T3 hit clamped at 5% floor")
	h.approx(Combat.effective_hit_pct(100.0, 0.0), 100.0, 0.001, "T3 hit clamped at 100%")
	var rngs = RngStreams.new(20261225)
	var rng: RandomNumberGenerator = rngs.rng("battle")
	var atk_u := _unit(1, 0, "melee", Vector2.ZERO, {"hit_pct": 90.0})
	var def_u := _unit(2, 1, "melee", Vector2(1, 0), {"dodge_pct": 5.0})
	var hits := 0
	for i in 10000:
		if Combat.roll_attack(rng, atk_u, def_u).get("hit", false):
			hits += 1
	h.approx(float(hits) / 100.0, 85.0, 1.0, "T3 hit rate 85%% +/-1%% over 10000 (got %.2f%%)" % (float(hits) / 100.0))
	var crit_u := _unit(1, 0, "melee", Vector2.ZERO, {"crit_rate_pct": 25.0})
	var plain_u := _unit(2, 1, "melee", Vector2(1, 0))
	var crits := 0
	for i in 10000:
		var r: Dictionary = Combat.roll_attack(rng, crit_u, plain_u)
		if r.get("hit", false) and r.get("crit", false):
			crits += 1
	h.approx(float(crits) / 100.0, 25.0, 1.0, "T3 crit rate 25%% +/-1%% over 10000 (got %.2f%%)" % (float(crits) / 100.0))

	# --- 4.3 additive damage formula ---
	h.approx(Power.counter_bonus("fire", "metal"), 0.15, 0.0001, "T3 fire counters metal +15% (five-element ring)")
	h.approx(Power.counter_bonus("metal", "fire"), -0.05, 0.0001, "T3 metal into fire -5%")
	h.approx(Power.counter_bonus("fire", "wood"), 0.0, 0.0001, "T3 fire does NOT counter wood (Demo extra removed, Batch D)")
	h.approx(Power.counter_bonus("wood", "fire"), 0.0, 0.0001, "T3 wood into fire 0 (generation, not counter)")
	h.approx(Power.counter_bonus("neutral", "fire"), 0.0, 0.0001, "T3 neutral counter always 0")
	h.approx(Power.counter_bonus("fire", "neutral"), 0.0, 0.0001, "T3 vs neutral counter always 0")
	h.approx(Power.weather_bonus("fire", "sunny"), 0.05, 0.0001, "T3 sunny fire +5%")
	h.approx(Power.weather_bonus("water", "sunny"), -0.05, 0.0001, "T3 sunny water -5%")
	h.approx(Power.weather_bonus("neutral", "sunny"), 0.0, 0.0001, "T3 neutral weather 0")
	var dmg: float = Combat.compute_damage({
		"atk": 100.0, "skill_mult": 1.0, "synergy_bonus": 0.10,
		"counter_bonus": Power.counter_bonus("fire", "metal"),
		"weather_bonus": Power.weather_bonus("fire", "sunny"),
		"crit": false, "crit_damage_pct": 150.0, "defense": 0.0})
	h.approx(dmg, 130.0, 0.001, "T3 additive: 100*(1+10+15+5)% = 130")
	var dmg_rev: float = Combat.compute_damage({
		"atk": 100.0, "skill_mult": 1.0, "synergy_bonus": 0.0,
		"counter_bonus": Power.counter_bonus("fire", "water"),
		"weather_bonus": Power.weather_bonus("fire", "rain"),
		"crit": false, "crit_damage_pct": 150.0, "defense": 0.0})
	h.approx(dmg_rev, 90.0, 0.001, "T3 additive reverse: 100*(1-5-5)% = 90")
	var dmg_def: float = Combat.compute_damage({
		"atk": 100.0, "skill_mult": 1.0, "synergy_bonus": 0.0,
		"counter_bonus": 0.0, "weather_bonus": 0.0,
		"crit": false, "crit_damage_pct": 150.0, "defense": 45.0})
	h.approx(dmg_def, 69.0, 1.0, "T3 defense 45: 100*100/145 ~ 69")
	var dmg_floor: float = Combat.compute_damage({
		"atk": 100.0, "skill_mult": 1.0, "synergy_bonus": 0.0,
		"counter_bonus": 0.0, "weather_bonus": 0.0,
		"crit": false, "crit_damage_pct": 150.0, "defense": 999.0})
	h.check(dmg_floor >= 1.0, "T3 defense 999: damage floor >= 1 (got %.3f)" % dmg_floor)
	var dmg_crit: float = Combat.compute_damage({
		"atk": 100.0, "skill_mult": 1.0, "synergy_bonus": 0.0,
		"counter_bonus": 0.0, "weather_bonus": 0.0,
		"crit": true, "crit_damage_pct": 150.0, "defense": 0.0})
	h.approx(dmg_crit, 150.0, 0.001, "T3 crit damage = normal x1.5")

	# --- 4.4 status / tenacity ---
	h.approx(Combat.status_duration(1.0, 0.0), 1.0, 0.001, "T3 stun 1s vs tenacity 0% = 1.0s")
	h.approx(Combat.status_duration(1.0, 20.0), 0.8, 0.001, "T3 stun 1s vs tenacity 20% = 0.8s")
	h.approx(Combat.status_duration(1.0, 50.0), 0.5, 0.001, "T3 stun 1s vs tenacity 50% = 0.5s")
	h.approx(Combat.status_duration(1.0, 80.0), 0.5, 0.001, "T3 tenacity capped at 50%")
	var slowed := _unit(1, 0, "melee", Vector2(0, 0))
	var target := _unit(2, 1, "melee", Vector2(10, 0))
	Combat.apply_status(slowed, "slow", 2.0, 0.0)
	h.approx(Combat.speed_factor(slowed, 1.0), 0.7, 0.001, "T3 slow -> speed x0.7")
	h.approx(Combat.speed_factor(slowed, 2.5), 1.0, 0.001, "T3 slow expires -> speed restored")
	var step_slow: Dictionary = Combat.step_unit(slowed, [slowed, target], 1.0, 0.0)
	h.approx(float(step_slow.get("moved", 0.0)), 0.7, 0.001, "T3 slowed unit moves 0.7 cell in 1s")
	var stunned := _unit(1, 0, "melee", Vector2(0, 0))
	Combat.apply_status(stunned, "stun", 1.0, 0.0)
	var step_stun: Dictionary = Combat.step_unit(stunned, [stunned, target], 0.05, 0.5)
	h.eq(step_stun.get("action", ""), "stunned", "T3 stunned unit cannot move/attack")
	h.approx(float(step_stun.get("moved", -1.0)), 0.0, 0.0001, "T3 stunned unit displacement 0")
	# refresh keeps the longer remaining duration
	var refr := _unit(1, 0, "melee", Vector2.ZERO)
	Combat.apply_status(refr, "stun", 2.0, 0.0)
	Combat.apply_status(refr, "stun", 0.5, 0.5)
	h.check(Combat.has_status(refr, "stun", 1.9), "T3 status refresh keeps longer duration")
