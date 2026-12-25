extends RefCounted
## Task 4: skill CD / skill AI / AOE shapes+telegraph / death-win (SDD §5).

const Skills = preload("res://scripts/skills.gd")
const Battle = preload("res://scripts/battle.gd")
const MonsterData = preload("res://scripts/monster_data.gd")

func _unit(id: int, side: int, role: String, pos: Vector2, skill: Dictionary,
		opts: Dictionary = {}) -> Dictionary:
	var u := {
		"id": id, "side": side, "role": role, "family": "dragon",
		"element": "fire", "pos": pos, "hp": 100.0, "max_hp": 100.0,
		"atk": 20.0, "def": 0.0, "speed": 100.0, "crit_rate_pct": 0.0,
		"crit_damage_pct": 150.0, "hit_pct": 100.0, "dodge_pct": 0.0,
		"tenacity_pct": 0.0, "range": 3.5 if role in ["ranged", "mage", "healer"] else 1.0,
		"synergy_bonus": 0.0, "alive": true, "statuses": {},
		"skill_state": Skills.make_state(skill),
	}
	for k in opts:
		u[k] = opts[k]
	return u

func run(h) -> void:
	var data: Dictionary = MonsterData.load_from("res://data/monsters.json")
	var by_id: Dictionary = data["by_id"]

	# --- 5.1 CD: cast at t=0, not ready 9.9, ready 10.0 ---
	var st: Dictionary = Skills.make_state({"name": "x", "cd": 10, "shape": "single", "status": "none"})
	h.check(Skills.can_cast(st, 0.0), "T4 skill ready at battle start")
	Skills.start_cast(st, 0.0, 2, Vector2(3, 0), Vector2.RIGHT)
	h.check(not Skills.can_cast(st, 9.9), "T4 CD10 not ready at t=9.9")
	h.check(Skills.can_cast(st, 10.0), "T4 CD10 ready at t=10.0")

	# --- 5.1 stun interrupts cast, CD not refunded ---
	var st2: Dictionary = Skills.make_state({"name": "x", "cd": 10, "shape": "circle_medium", "status": "none"})
	Skills.start_cast(st2, 0.0, 2, Vector2(3, 0), Vector2.RIGHT)
	h.check(Skills.is_casting(st2, 0.4), "T4 AOE casting during telegraph")
	h.check(Skills.interrupt(st2, 0.4), "T4 stun interrupts cast")
	h.check(not Skills.is_casting(st2, 0.4), "T4 interrupted cast no longer pending")
	h.check(not Skills.can_cast(st2, 5.0), "T4 interrupted skill still on CD (no refund)")
	h.check(Skills.can_cast(st2, 10.0), "T4 interrupted skill ready after full CD")

	# --- 5.2 AOE AI: wyvern fan vs single enemy -> basic; vs 2 clustered -> skill ---
	var wyvern_skill: Dictionary = by_id["wyvern"]["skill"]
	var wyv := _unit(1, 0, "ranged", Vector2(0, 0), wyvern_skill)
	var lone := _unit(2, 1, "melee", Vector2(1.2, 0), by_id["murloc"]["skill"])
	var d1: Dictionary = Skills.decide(wyv, [wyv, lone], 0.0)
	h.eq(d1.get("action", ""), "attack", "T4 wyvern vs single enemy: no fan, basic attack")
	var second := _unit(3, 1, "melee", Vector2(1.3, 0.4), by_id["murloc"]["skill"])
	var d2: Dictionary = Skills.decide(wyv, [wyv, lone, second], 0.0)
	h.eq(d2.get("action", ""), "skill", "T4 wyvern vs 2 clustered enemies: casts fan")

	# --- 5.2 charge AI: dive targets backline low-HP healer, not front tank ---
	var bat_skill: Dictionary = by_id["wyvern_bat"]["skill"]
	var bat := _unit(1, 0, "charger", Vector2(0, 0), bat_skill)
	var tank := _unit(2, 1, "tank", Vector2(1.5, 0), by_id["hermit_crab"]["skill"])
	var healer := _unit(3, 1, "healer", Vector2(3.5, 0), by_id["sea_witch"]["skill"],
		{"hp": 20.0})
	var d3: Dictionary = Skills.decide(bat, [bat, tank, healer], 0.0)
	h.check(d3.get("action", "") == "skill" and int(d3.get("target_id", -1)) == 3,
		"T4 charger dives backline low-HP healer, not tank")
	var d4: Dictionary = Skills.decide(bat, [bat, tank], 0.0)
	h.eq(d4.get("action", ""), "attack", "T4 charger with only front tank: no dive, basic attack")

	# --- 5.2 skill on CD -> basic attacks continue ---
	var cd_unit := _unit(1, 0, "melee", Vector2(0, 0),
		{"name": "x", "cd": 10, "shape": "single", "status": "none"})
	Skills.start_cast(cd_unit["skill_state"], 0.0, 2, Vector2(1, 0), Vector2.RIGHT)
	var foe := _unit(2, 1, "melee", Vector2(1, 0), by_id["murloc"]["skill"])
	var d5: Dictionary = Skills.decide(cd_unit, [cd_unit, foe], 5.0)
	h.eq(d5.get("action", ""), "attack", "T4 skill on CD: basic attack, no waiting")

	# --- 5.2 heal threshold / self shield threshold ---
	var witch := _unit(1, 0, "healer", Vector2(0, 0), by_id["sea_witch"]["skill"])
	var hurt := _unit(2, 0, "melee", Vector2(1, 0), by_id["murloc"]["skill"], {"hp": 60.0})
	var foe2 := _unit(3, 1, "melee", Vector2(3, 0), by_id["murloc"]["skill"])
	var d6: Dictionary = Skills.decide(witch, [witch, hurt, foe2], 0.0)
	h.check(d6.get("action", "") == "skill" and int(d6.get("target_id", -1)) == 2,
		"T4 healer casts heal when ally below 70%")
	hurt["hp"] = 80.0
	var d7: Dictionary = Skills.decide(witch, [witch, hurt, foe2], 0.0)
	h.eq(d7.get("action", ""), "attack", "T4 healer does not waste heal above 70%")
	var guard := _unit(1, 0, "tank", Vector2(0, 0), by_id["dragon_guard"]["skill"],
		{"hp": 95.0})
	var d8: Dictionary = Skills.decide(guard, [guard, foe], 0.0)
	h.eq(d8.get("action", ""), "attack", "T4 self shield not cast at 95% HP")
	guard["hp"] = 85.0
	var d9: Dictionary = Skills.decide(guard, [guard, foe], 0.0)
	h.eq(d9.get("action", ""), "skill", "T4 self shield cast below 90% HP")

	# --- 5.3 circle medium radius 1.5 boundary ---
	var center := Vector2(5, 0)
	var inside := _unit(2, 1, "melee", Vector2(6.4, 0), by_id["murloc"]["skill"])
	var outside := _unit(3, 1, "melee", Vector2(6.6, 0), by_id["murloc"]["skill"])
	var hits: Array = Skills.aoe_targets("circle_medium", Vector2.ZERO, Vector2.RIGHT,
		center, [inside, outside], 0)
	h.eq(hits.size(), 1, "T4 circle_medium hits 1.4 cells, misses 1.6 cells")
	h.eq(int(hits[0]["id"]), 2, "T4 circle_medium hit is the inside unit")

	# --- 5.3 fan 60 degrees / line width 1 length 4 ---
	var fan_in := _unit(2, 1, "melee", Vector2(1.2, 0.3), by_id["murloc"]["skill"])
	var fan_out := _unit(3, 1, "melee", Vector2(0.2, 1.2), by_id["murloc"]["skill"])
	var fan_hits: Array = Skills.aoe_targets("fan", Vector2.ZERO, Vector2.RIGHT,
		Vector2.ZERO, [fan_in, fan_out], 0)
	h.eq(fan_hits.size(), 1, "T4 fan 60deg hits in-cone, misses out-of-cone")
	var line_in := _unit(2, 1, "melee", Vector2(3.5, 0.4), by_id["murloc"]["skill"])
	var line_out := _unit(3, 1, "melee", Vector2(3.5, 0.8), by_id["murloc"]["skill"])
	var line_far := _unit(4, 1, "melee", Vector2(4.5, 0.0), by_id["murloc"]["skill"])
	var line_hits: Array = Skills.aoe_targets("line", Vector2.ZERO, Vector2.RIGHT,
		Vector2.ZERO, [line_in, line_out, line_far], 0)
	h.eq(line_hits.size(), 1, "T4 line width1 length4 hits only in-strip unit")

	# --- 5.3 telegraph dodge: speed 100 escapes, speed 76 does not ---
	var tele: Dictionary = Skills.make_telegraph("circle_medium", Vector2.ZERO,
		Vector2.RIGHT, Vector2(5, 0), 0, 0.0)
	var fast := _unit(2, 1, "melee", Vector2(5.8, 0), by_id["murloc"]["skill"],
		{"speed": 100.0})
	for i in 16:  # 0.8s at 20 tick/s
		Skills.dodge_step(fast, tele, 0.05, float(i) * 0.05)
	h.check(not Skills.in_area("circle_medium", Vector2.ZERO, Vector2.RIGHT,
		Vector2(5, 0), fast["pos"]), "T4 speed100 walks out of telegraph in 0.8s")
	var slow_u := _unit(3, 1, "melee", Vector2(5.8, 0), by_id["murloc"]["skill"],
		{"speed": 76.0})
	for i in 16:
		Skills.dodge_step(slow_u, tele, 0.05, float(i) * 0.05)
	h.check(Skills.in_area("circle_medium", Vector2.ZERO, Vector2.RIGHT,
		Vector2(5, 0), slow_u["pos"]), "T4 speed76 cannot escape telegraph (speed value)")

	# --- 5.3 AOE hits 3 squads once each ---
	var trio: Array = []
	for i in 3:
		trio.append(_unit(10 + i, 1, "melee", Vector2(5.0 + float(i) * 0.3, 0),
			by_id["murloc"]["skill"]))
	var trio_hits: Array = Skills.aoe_targets("circle_medium", Vector2.ZERO,
		Vector2.RIGHT, Vector2(5, 0), trio, 0)
	h.eq(trio_hits.size(), 3, "T4 AOE hits 3 squads, each exactly once")

	# --- 5.4 outcome: wipe / draw / timeout by HP ratio ---
	var a1 := _unit(1, 0, "melee", Vector2.ZERO, by_id["murloc"]["skill"])
	var b1 := _unit(2, 1, "melee", Vector2(3, 0), by_id["murloc"]["skill"],
		{"alive": false, "hp": 0.0})
	var out1: Dictionary = Battle.check_outcome([a1, b1], 30.0, 180.0)
	h.check(out1.get("finished", false) and int(out1.get("winner", -9)) == 0,
		"T4 side wipe -> other side wins")
	a1["alive"] = false
	a1["hp"] = 0.0
	var out2: Dictionary = Battle.check_outcome([a1, b1], 30.0, 180.0)
	h.check(out2.get("finished", false) and int(out2.get("winner", -9)) == -1,
		"T4 simultaneous wipe -> draw")
	var a2 := _unit(1, 0, "melee", Vector2.ZERO, by_id["murloc"]["skill"],
		{"hp": 80.0})
	var b2 := _unit(2, 1, "melee", Vector2(3, 0), by_id["murloc"]["skill"],
		{"hp": 40.0})
	var out3: Dictionary = Battle.check_outcome([a2, b2], 180.0, 180.0)
	h.check(out3.get("finished", false) and int(out3.get("winner", -9)) == 0,
		"T4 timeout 180s -> higher remaining HP ratio wins")
	var out4: Dictionary = Battle.check_outcome([a2, b2], 60.0, 180.0)
	h.check(not out4.get("finished", true), "T4 battle not finished mid-fight")

	# --- 5.4 full auto battles: 100 fixed-seed Demo battles, avg 60-90s ---
	var durations: Array = []
	var deadlocks := 0
	var over_timeout := 0
	for battle_i in 100:
		var result: Dictionary = Battle.run_demo_battle(20261225 + battle_i, by_id)
		durations.append(float(result["duration"]))
		if not result.get("finished", false):
			deadlocks += 1
		if float(result["duration"]) > 180.0:
			over_timeout += 1
	var total := 0.0
	var mn := 9999.0
	var mx := 0.0
	for d in durations:
		total += d
		mn = minf(mn, d)
		mx = maxf(mx, d)
	var avg := total / float(durations.size())
	print("T4 battle durations avg=%.1f min=%.1f max=%.1f" % [avg, mn, mx])
	h.check(avg >= 60.0 and avg <= 90.0,
		"T4 100 battles avg duration 60-90s (avg=%.1f)" % avg)
	h.eq(over_timeout, 0, "T4 no battle over 180s")
	h.eq(deadlocks, 0, "T4 no deadlock battles")
