extends RefCounted
## Batch D: 11 families / 112 species, formal five-element counter
## ring (fire counters only metal), all racial skills, event tiers
## 1-4, balance simulation (SDD §16.7).
const FamilySkills = preload("res://scripts/family_skills.gd")
const MonsterData = preload("res://scripts/monster_data.gd")
const Balance = preload("res://scripts/balance.gd")
const Power = preload("res://scripts/power.gd")
const Battle = preload("res://scripts/battle.gd")
const Skills = preload("res://scripts/skills.gd")
const Combat = preload("res://scripts/combat.gd")
const TeamGen = preload("res://scripts/team_gen.gd")
const RngStreams = preload("res://scripts/rng_streams.gd")
const NpcCards = preload("res://scripts/npc_cards.gd")
const Flow = preload("res://scripts/game_flow.gd")

func _unit(id: int, side: int, family: String, pos: Vector2,
		opts: Dictionary = {}, is_night: bool = false) -> Dictionary:
	var u := {
		"id": id, "side": side, "role": "melee", "family": family,
		"monster_id": "", "element": "earth", "pos": pos,
		"hp": 100.0, "max_hp": 100.0, "atk": 20.0, "def": 0.0,
		"speed": 100.0, "tenacity_pct": 0.0, "range": 1.0,
		"alive": true, "statuses": {}, "is_reinforcement": false,
		"count": 1, "full_count": 1,
	}
	for k in opts:
		u[k] = opts[k]
	FamilySkills.init_state(u, 0.0, is_night)
	return u

func _entry(m: Dictionary, cell: Vector2i,
		overrides: Dictionary = {}) -> Dictionary:
	var mon := m.duplicate(true)
	for k in overrides:
		mon[k] = overrides[k]
	return {"monster": mon, "cell": cell}

func _has_event(result: Dictionary, type: String) -> bool:
	for ev in result["events"]:
		if str(ev.get("type", "")) == type:
			return true
	return false

func run(h) -> void:
	var data: Dictionary = MonsterData.load_from(
		"res://data/monsters.json")
	var monsters: Array = data["monsters"]
	var by_id: Dictionary = data["by_id"]
	var params: Dictionary = Balance.load_from("res://config/balance.cfg")["params"]

	# --- 112 species, 11 families, elements, costs ---
	h.eq(monsters.size(), 112, "BatchD 112 species")
	var fam_count := {}
	var elem_ok := true
	var cost_ok := true
	var recruit_ok := true
	for m in monsters:
		fam_count[m["family"]] = int(fam_count.get(m["family"], 0)) + 1
		if Flow.FAMILY_ELEMENTS.get(m["family"], "?") != m["element"]:
			elem_ok = false
		if m["tier"] == "lesser" and (float(m["unit_cost"]) < 4.0
				or float(m["unit_cost"]) > 7.0):
			cost_ok = false
		if m["tier"] == "boss" and (float(m["unit_cost"]) < 45.0
				or float(m["unit_cost"]) > 60.0):
			cost_ok = false
		var mult := 20.0
		if m["tier"] == "strong":
			mult = 25.0
		elif m["tier"] == "boss":
			mult = 30.0
		if absf(float(m["recruit_price"])
				- float(m["unit_cost"]) * mult) > 0.01:
			recruit_ok = false
	h.eq(fam_count.size(), 11, "BatchD 11 families")
	h.eq(fam_count.get("slime", 0), 2, "BatchD slime 2 species")
	for fam in fam_count:
		if fam != "slime":
			h.eq(fam_count[fam], 11, "BatchD %s 11 species" % fam)
	h.check(elem_ok, "BatchD family elements (metal demon/mech, wood goblin/elf, water deepsea/void, fire lava/dragon, earth undead/vampire, neutral slime)")
	h.check(cost_ok, "BatchD lesser cost 4-7, boss cost 45-60")
	h.check(recruit_ok, "BatchD recruit price = cost x20/25/30")
	for bid in ["ancient_dragon", "demon_king", "lava_overlord",
			"void_sovereign"]:
		h.eq(float(by_id[bid]["unit_cost"]), 60.0,
			"BatchD strongest boss %s cost 60" % bid)
	h.eq(by_id["small_slime"]["hp"], 60, "BatchD small slime HP60")
	h.eq(by_id["small_slime"]["atk"], 6, "BatchD small slime atk6")
	h.eq(float(by_id["small_slime"]["unit_cost"]), 1.0,
		"BatchD small slime cost1")
	h.eq(by_id["heavy_knight"]["speed"], 120,
		"BatchD heavy knight speed 140->120")
	h.eq(by_id["dark_star_knight"]["speed"], 126,
		"BatchD dark star knight speed one tier down")
	h.eq(by_id["nightmare_knight"]["speed"], 150,
		"BatchD nightmare knight speed one tier down")
	h.eq(by_id["void_walker"]["speed"], 117,
		"BatchD void walker speed one tier down")
	h.eq(by_id["lich"]["skill"]["shape"], "ally_rebirth",
		"BatchD lich skill grants rebirth")
	h.eq(by_id["vampire_king"]["skill"]["shape"], "team_blood",
		"BatchD vampire king skill blood domain")

	# --- five-element counter ring, fire only counters metal ---
	var ring := [["wood", "earth"], ["earth", "water"],
		["water", "fire"], ["fire", "metal"], ["metal", "wood"]]
	for pair in ring:
		h.approx(Power.counter_bonus(pair[0], pair[1]), 0.15, 0.0001,
			"BatchD counter %s>%s +15%%" % [pair[0], pair[1]])
		h.approx(Power.counter_bonus(pair[1], pair[0]), -0.05, 0.0001,
			"BatchD counter %s into %s -5%%" % [pair[1], pair[0]])
	h.approx(Power.counter_bonus("fire", "wood"), 0.0, 0.0001,
		"BatchD fire does NOT counter wood (Demo extra removed)")
	h.approx(Power.counter_bonus("neutral", "fire"), 0.0, 0.0001,
		"BatchD neutral never counters")
	h.approx(Power.counter_bonus("fire", "neutral"), 0.0, 0.0001,
		"BatchD neutral never countered")

	# --- undead rebirth night 50 / day 25, once, lich grant ---
	var ud_night := _unit(1, 0, "undead", Vector2.ZERO,
		{"hp": 0.0}, true)
	h.check(FamilySkills.try_rebirth(ud_night, 10.0, true),
		"BatchD undead rebirth triggers at night")
	h.approx(float(ud_night["hp"]), 50.0, 0.001,
		"BatchD night rebirth restores 50% HP")
	h.check(bool(ud_night["untargetable"])
		and FamilySkills.cannot_act(ud_night, 11.0)
		and not FamilySkills.cannot_act(ud_night, 11.6),
		"BatchD rebirth 1.5s animation untargetable/cannot act")
	h.approx(FamilySkills.apply_incoming(ud_night, 100.0, 11.0), 0.0,
		0.001, "BatchD rebirth animation invulnerable")
	var ud_day := _unit(2, 0, "undead", Vector2.ZERO, {"hp": 0.0})
	FamilySkills.try_rebirth(ud_day, 0.0, false)
	h.approx(float(ud_day["hp"]), 25.0, 0.001,
		"BatchD day rebirth restores 25% HP (half effect)")
	h.check(not FamilySkills.try_rebirth(ud_day, 5.0, false),
		"BatchD rebirth only once without lich")
	h.check(FamilySkills.grant_rebirth(ud_day),
		"BatchD lich can grant to undead that spent rebirth")
	h.check(not FamilySkills.grant_rebirth(ud_day),
		"BatchD cannot grant to holder of rebirth (no three lives)")
	var ud_fresh := _unit(3, 0, "undead", Vector2.ZERO)
	h.check(not FamilySkills.grant_rebirth(ud_fresh),
		"BatchD cannot grant to undead with own rebirth intact")
	ud_day["hp"] = 0.0
	h.check(FamilySkills.try_rebirth(ud_day, 20.0, true),
		"BatchD granted rebirth triggers second revival")
	# Lich skill AI waits for a valid target.
	var lich := _unit(4, 0, "undead", Vector2.ZERO,
		{"monster_id": "lich", "range": 3.5})
	lich["skill_state"] = Skills.make_state(by_id["lich"]["skill"])
	lich["hidden_sealed"] = false
	var foe := _unit(5, 1, "goblin", Vector2(3, 0))
	var dec1: Dictionary = Skills.decide(lich,
		[lich, ud_fresh, foe], 0.0)
	h.check(str(dec1["action"]) != "skill",
		"BatchD lich waits when no grant target")
	var spent := _unit(6, 0, "undead", Vector2(1, 0), {"hp": 30.0})
	spent["rebirth_available"] = false
	spent["rebirth_used"] = true
	var dec2: Dictionary = Skills.decide(lich, [lich, spent, foe], 0.0)
	h.check(str(dec2["action"]) == "skill"
		and int(dec2["target_id"]) == 6,
		"BatchD lich grants rebirth to spent undead ally")

	# --- vampire lifesteal / daylight drain / blood domain ---
	var vamp := _unit(1, 0, "vampire", Vector2.ZERO)
	h.approx(FamilySkills.lifesteal_rate(vamp, 0.0), 0.20, 0.0001,
		"BatchD vampire lifesteal 20%")
	vamp["blood_domain_until"] = 10.0
	h.approx(FamilySkills.lifesteal_rate(vamp, 5.0), 0.40, 0.0001,
		"BatchD blood domain doubles lifesteal")
	h.approx(FamilySkills.lifesteal_rate(vamp, 11.0), 0.20, 0.0001,
		"BatchD blood domain expires")
	h.approx(FamilySkills.daylight_drain_per_sec(vamp, false), 0.5,
		0.0001, "BatchD vampire daylight drain 0.5% max HP/s")
	h.approx(FamilySkills.daylight_drain_per_sec(vamp, true), 0.0,
		0.0001, "BatchD vampire no drain at night/dusk")
	var king_battle := Battle.run_battle(
		[_entry(by_id["vampire_king"], Vector2i(2, 1))],
		[_entry(by_id["goblin_blade"], Vector2i(0, 1),
			{"hp": 2000, "atk": 1})],
		{"seed": 7, "weather": "none", "period": "night"})
	h.check(_has_event(king_battle, "blood_domain"),
		"BatchD vampire king casts blood domain in battle")

	# --- demon hellfire ground ---
	var grounds: Array = []
	FamilySkills.hellfire_upsert(grounds, Vector2(2, 1), 0, 10.0, 0.0)
	FamilySkills.hellfire_upsert(grounds, Vector2(2.2, 1), 0, 4.0, 1.0)
	h.eq(grounds.size(), 1, "BatchD hellfire same spot does not stack")
	h.approx(float(grounds[0]["dps"]), 10.0, 0.001,
		"BatchD hellfire keeps highest dps")
	h.approx(float(grounds[0]["expires_at"]), 4.0, 0.001,
		"BatchD hellfire refreshes to 3s")
	var victim := _unit(9, 1, "goblin", Vector2(2.5, 1))
	h.approx(FamilySkills.hellfire_dps_at(grounds, victim, 2.0), 10.0,
		0.001, "BatchD hellfire burns enemy standing in radius 70px")
	h.approx(FamilySkills.hellfire_dps_at(grounds, victim, 5.0), 0.0,
		0.001, "BatchD hellfire expires after 3s")
	for i in 20:
		FamilySkills.hellfire_upsert(grounds,
			Vector2(float(i) * 2.0, 5), 0, 1.0, 10.0 + float(i))
	h.eq(grounds.size(), FamilySkills.HELLFIRE_MAX_GROUNDS,
		"BatchD hellfire capped at 12 grounds")

	# --- mech overload +40% 6s once ---
	var mech := _unit(1, 0, "mech", Vector2.ZERO, {"hp": 60.0})
	h.check(not FamilySkills.overload_if_needed(mech, 0.0),
		"BatchD overload not above 50% HP")
	mech["hp"] = 49.0
	h.check(FamilySkills.overload_if_needed(mech, 1.0),
		"BatchD overload triggers below 50% HP")
	h.check(FamilySkills.overload_active(mech, 6.9)
		and not FamilySkills.overload_active(mech, 7.1),
		"BatchD overload lasts 6s")
	h.check(not FamilySkills.overload_if_needed(mech, 8.0),
		"BatchD overload once per battle")

	# --- elf moon shield day 20 / night 30, thorn exception ---
	var elf_day := _unit(1, 0, "elf", Vector2.ZERO,
		{"monster_id": "elf_scout"})
	h.approx(float(elf_day["moon_shield"]), 20.0, 0.001,
		"BatchD moon shield 20% max HP by day")
	var elf_night := _unit(2, 0, "elf", Vector2.ZERO,
		{"monster_id": "elf_scout"}, true)
	h.approx(float(elf_night["moon_shield"]), 30.0, 0.001,
		"BatchD moon shield 30% max HP at night")
	h.approx(FamilySkills.apply_incoming(elf_day, 15.0, 0.0), 0.0,
		0.001, "BatchD moon shield absorbs damage")
	h.approx(FamilySkills.apply_incoming(elf_day, 15.0, 0.0), 10.0,
		0.001, "BatchD moon shield pool depletes then damage passes")
	var thorn := _unit(3, 0, "elf", Vector2.ZERO,
		{"monster_id": "thorn_guard"})
	h.approx(float(thorn["moon_shield"]), 0.0, 0.001,
		"BatchD thorn guard has no moon shield (exception)")
	var melee_atk := _unit(4, 1, "goblin", Vector2(1, 0),
		{"range": 1.0})
	var ranged_atk := _unit(5, 1, "goblin", Vector2(3, 0),
		{"range": 3.5})
	h.check(FamilySkills.reflect_amount(thorn, 50.0, melee_atk) > 0.0,
		"BatchD thorn guard reflects melee damage")
	h.approx(FamilySkills.reflect_amount(thorn, 50.0, ranged_atk),
		0.0, 0.001, "BatchD thorn reflect melee only")

	# --- void rift + star mark ---
	var void1 := _unit(1, 0, "void", Vector2.ZERO, {"hp": 29.0})
	h.check(FamilySkills.rift_if_needed(void1, [void1], 0.0),
		"BatchD rift triggers below 30% HP")
	h.check(bool(void1["untargetable"])
		and FamilySkills.cannot_act(void1, 1.0),
		"BatchD rift invulnerable/untargetable/cannot act")
	h.approx(FamilySkills.apply_incoming(void1, 100.0, 1.0), 0.0,
		0.001, "BatchD rift blocks damage")
	FamilySkills.update(void1, 3.1)
	h.approx(float(void1["hp"]), 49.0, 0.001,
		"BatchD rift exit heals 20% max HP")
	h.check(not bool(void1["untargetable"]),
		"BatchD rift exit targetable again")
	var va := _unit(2, 0, "void", Vector2.ZERO, {"hp": 20.0})
	var vb := _unit(3, 0, "void", Vector2.ZERO, {"hp": 20.0})
	var vc := _unit(4, 0, "void", Vector2.ZERO, {"hp": 20.0})
	FamilySkills.rift_if_needed(va, [va, vb, vc], 0.0)
	FamilySkills.rift_if_needed(vb, [va, vb, vc], 0.0)
	h.check(not FamilySkills.rift_if_needed(vc, [va, vb, vc], 0.0),
		"BatchD rift at most 2 simultaneous per team")
	h.check(FamilySkills.rift_if_needed(vc, [va, vb, vc], 3.1),
		"BatchD third rift waits for a free slot")
	var marked := _unit(9, 1, "goblin", Vector2.ZERO)
	var exploded := false
	for i in 5:
		exploded = FamilySkills.add_star_mark(marked, 50.0,
			float(i))
	h.check(exploded and int(marked["star_marks"]) == 0,
		"BatchD star mark 5th stack explodes and clears")
	FamilySkills.add_star_mark(marked, 50.0, 10.0)
	FamilySkills.update(marked, 18.1)
	h.eq(int(marked["star_marks"]), 0,
		"BatchD star marks expire after 8s")

	# --- lava armor / reflect / aura ---
	var lava := _unit(1, 0, "lava", Vector2.ZERO, {"atk": 100.0})
	h.approx(FamilySkills.apply_incoming(lava, 100.0, 0.0), 85.0,
		0.001, "BatchD lava armor -15% damage")
	h.approx(FamilySkills.reflect_amount(lava, 85.0, melee_atk), 17.0,
		0.001, "BatchD lava melee reflect 20% of damage taken")
	h.approx(FamilySkills.reflect_amount(lava, 85.0, ranged_atk), 0.0,
		0.001, "BatchD lava reflect melee only")
	h.approx(FamilySkills.lava_aura_dps(lava), 15.0, 0.001,
		"BatchD lava aura 15% atk/s")

	# --- slime split + king summon in battle ---
	var split_battle := Battle.run_battle(
		[_entry(by_id["small_slime"], Vector2i(3, 1),
			{"hp": 400, "atk": 10})],
		[_entry(by_id["goblin_blade"], Vector2i(0, 1),
			{"hp": 2000, "atk": 20})],
		{"seed": 11, "weather": "none", "period": "morning",
			"small_slime": by_id["small_slime"]})
	h.check(_has_event(split_battle, "split"),
		"BatchD small slime splits below 50% HP in battle")
	var copies := 0
	var copy_can_split := false
	for u in split_battle["units"]:
		if str(u["monster_id"]) == "small_slime" \
				and bool(u["is_reinforcement"]):
			copies += 1
			if bool(u["can_split"]):
				copy_can_split = true
	h.check(copies >= 1 and not copy_can_split,
		"BatchD split copy occupies a cell and cannot split again")
	var slime_king_battle := Battle.run_battle(
		[_entry(by_id["slime_king"], Vector2i(2, 1),
			{"hp": 5000, "atk": 5})],
		[_entry(by_id["goblin_shield"], Vector2i(0, 1),
			{"hp": 5000, "atk": 1})],
		{"seed": 13, "weather": "none", "period": "morning",
			"small_slime": by_id["small_slime"]})
	h.check(_has_event(slime_king_battle, "king_summon"),
		"BatchD slime king summons every 15s spending HP")
	var king_slimes_can_split := false
	for u in slime_king_battle["units"]:
		if str(u["monster_id"]) == "small_slime" \
				and bool(u["can_split"]):
			king_slimes_can_split = true
	h.check(king_slimes_can_split,
		"BatchD king-summoned slimes can split")

	# --- transform bosses: six, queen excluded ---
	for bid in ["ancient_dragon", "abyss_lord", "lava_overlord",
			"mech_colossus", "demon_king", "void_sovereign"]:
		var boss := _unit(1, 0, str(by_id[bid]["family"]),
			Vector2.ZERO, {"monster_id": bid, "hp": 49.0})
		h.check(FamilySkills.transform_if_needed(boss, 0.0),
			"BatchD transform boss: " + bid)
	var queen := _unit(1, 0, "elf", Vector2.ZERO,
		{"monster_id": "elf_queen", "hp": 49.0})
	h.check(not FamilySkills.transform_if_needed(queen, 0.0),
		"BatchD elf queen does not transform")

	# --- team generation: all families appear, tier4 boss battle ---
	var seen_families := {}
	var boss_ok := true
	for i in 300:
		var tier := i % 4 + 1
		var m: Dictionary = TeamGen.generate_match(monsters, params,
			RngStreams.new(77000 + i), tier)
		for team in [m["team_a"], m["team_b"]]:
			var bosses := 0
			for e in team:
				seen_families[e["monster"]["family"]] = true
				if e["monster"]["tier"] == "boss":
					bosses += 1
			if bosses > 1 or (tier == 4 and bosses != 1):
				boss_ok = false
	h.eq(seen_families.size(), 11,
		"BatchD team generation covers all 11 families")
	h.check(boss_ok, "BatchD boss limit 1, tier4 boss battle")
	# NPC count follows event tier 1-4.
	for t in range(1, 5):
		h.eq(NpcCards.npc_count(t), t,
			"BatchD NPC count = event tier %d" % t)

	# --- balance simulation runs across the ring ---
	var sim := Flow.balance_sim(monsters, params, 2, 4242)
	h.eq(sim["pairs"].size(), 12, "BatchD balance sim 12 pairings")
	h.check(float(sim["avg_duration"]) > 10.0
		and float(sim["avg_duration"]) <= 180.0,
		"BatchD balance sim avg duration sane (%.1f)"
			% float(sim["avg_duration"]))
	print("BatchD BALANCE avg=%.1f pairs=%s" % [
		float(sim["avg_duration"]), str(sim["pairs"])])
