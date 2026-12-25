extends RefCounted
## Batch C: intervention cards 28 + NPC card play (SDD §15.3-§15.4).
## Per-card values/durations/prices, stacking (strongest wins, longer
## resumes), dice distribution, player 1-per-match + animation delay +
## cashout reflection, battle application, NPC invariants over 1000
## simulated matches (no dice, no second play, no same-attr waste),
## chest card collection + save persistence, broker npc_hand hookup.

const Cards = preload("res://scripts/intervention_cards.gd")
const NpcCards = preload("res://scripts/npc_cards.gd")
const Battle = preload("res://scripts/battle.gd")
const Betting = preload("res://scripts/betting.gd")
const Chest = preload("res://scripts/chest.gd")
const Combat = preload("res://scripts/combat.gd")
const InfoBroker = preload("res://scripts/info_broker.gd")
const MonsterData = preload("res://scripts/monster_data.gd")
const Balance = preload("res://scripts/balance.gd")
const SaveGame = preload("res://scripts/save_game.gd")
const TeamGen = preload("res://scripts/team_gen.gd")
const RngStreams = preload("res://scripts/rng_streams.gd")

func _team(monsters: Array, ids: Array) -> Array:
	var by_id := {}
	for m in monsters:
		by_id[str(m["id"])] = m
	var team: Array = []
	for i in ids.size():
		team.append({"monster": by_id[ids[i]],
			"cell": Vector2i(i % 4, i / 4), "count": 6})
	return team

func _hp_sum(result: Dictionary, side: int) -> float:
	var total := 0.0
	for u in result["units"]:
		if int(u["side"]) == side:
			total += float(u["hp"])
	return total

func _snapshot_hp(result: Dictionary, side: int, at: float) -> float:
	var total := 0.0
	var chosen: Dictionary = {}
	for snap in result["snapshots"]:
		if float(snap["at"]) <= at:
			chosen = snap
	for u in chosen.get("units", []):
		if int(u["side"]) == side and u["alive"]:
			total += float(u["hp"])
	return total

func run(h) -> void:
	var monsters: Array = MonsterData.load_from(
		"res://data/monsters.json")["monsters"]
	var params: Dictionary = Balance.load_from(
		"res://config/balance.cfg")["params"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261225

	# --- catalogue: exactly 28, unique ids, composition ---
	var all := Cards.all_cards(params)
	h.eq(all.size(), 28, "BC catalogue has 28 cards")
	var ids := {}
	var kinds := {"attr": 0, "special": 0, "dice": 0}
	for c in all:
		ids[str(c["id"])] = true
		kinds[str(c["kind"])] = int(kinds[str(c["kind"])]) + 1
	h.eq(ids.size(), 28, "BC card ids unique")
	h.eq(int(kinds["attr"]), 21, "BC 21 attribute cards (7x3)")
	h.eq(int(kinds["special"]), 6, "BC 6 special cards")
	h.eq(int(kinds["dice"]), 1, "BC 1 dice card")
	h.eq(Cards.npc_pool(params).size(), 27, "BC npc pool 27 (no dice)")

	# --- per-card values / durations / prices (SDD 15.3) ---
	var expect_values := {
		"attack": [0.05, 0.10, 0.20], "crit_rate": [0.05, 0.10, 0.20],
		"crit_damage": [0.15, 0.30, 0.60], "speed": [0.08, 0.15, 0.30],
		"hit": [0.05, 0.10, 0.20], "defense": [0.05, 0.10, 0.20],
		"tenacity": [0.10, 0.20, 0.40],
	}
	var expect_dur := {"weak": 20.0, "mid": 10.0, "strong": 5.0}
	var expect_price := {"weak": 300, "mid": 600, "strong": 1200}
	for attr in Cards.ATTRS:
		for ti in Cards.TIERS.size():
			var tier: String = Cards.TIERS[ti]
			var card := Cards.card_by_id("%s_%s" % [attr, tier], params)
			h.approx(float(card["value"]),
				float(expect_values[attr][ti]), 0.0001,
				"BC %s %s value" % [attr, tier])
			h.approx(float(card["duration"]), float(expect_dur[tier]),
				0.0001, "BC %s %s duration" % [attr, tier])
			h.eq(int(card["price"]), int(expect_price[tier]),
				"BC %s %s shop price" % [attr, tier])
	var special_ids: Array = []
	for c in Cards.cards_of_tier("special", params):
		special_ids.append(str(c["special"]))
		h.check(int(c["price"]) >= 500 and int(c["price"]) <= 1000,
			"BC special %s price 500-1000 (%d)" % [c["special"],
				int(c["price"])])
	for sp in ["heal", "cd_shorten", "skill_delay", "extra_chests",
			"weather_mutation", "cd_reset"]:
		h.check(special_ids.has(sp), "BC special exists: " + sp)
	h.eq(int(Cards.card_by_id(Cards.DICE_ID, params)["price"]), 10000,
		"BC dice shop price 10000")

	# --- stacking: strongest wins, longer resumes after expiry ---
	var strong := Cards.make_effect(Cards.card_by_id("attack_strong"),
		0, 1, 10.0, "test")  # +20% 10..15
	var weak := Cards.make_effect(Cards.card_by_id("attack_weak"),
		0, 1, 10.0, "test")  # +5% 10..30
	var fx: Array = [weak, strong]
	h.approx(Cards.active_bonus(fx, 0, "attack", 9.9), 0.0, 0.0001,
		"BC no bonus before effective time (animation)")
	h.approx(Cards.active_bonus(fx, 0, "attack", 12.0), 0.20, 0.0001,
		"BC stacking takes strongest +20 over +5")
	h.approx(Cards.active_bonus(fx, 0, "attack", 16.0), 0.05, 0.0001,
		"BC short card expires, long card resumes +5")
	h.approx(Cards.active_bonus(fx, 0, "attack", 31.0), 0.0, 0.0001,
		"BC both expired -> 0")
	h.approx(Cards.active_bonus(fx, 1, "attack", 12.0), 0.0, 0.0001,
		"BC bonus is side-scoped")
	# SDD example shape: +30 short over +20 long.
	var e30 := {"side": 1, "attr": "speed", "value": 0.30,
		"starts_at": 0.0, "ends_at": 5.0}
	var e20 := {"side": 1, "attr": "speed", "value": 0.20,
		"starts_at": 0.0, "ends_at": 20.0}
	h.approx(Cards.active_bonus([e20, e30], 1, "speed", 2.0), 0.30,
		0.0001, "BC +30 short + +20 long -> 30")
	h.approx(Cards.active_bonus([e20, e30], 1, "speed", 6.0), 0.20,
		0.0001, "BC after short expires -> 20")
	# Opposite signs: strongest magnitude wins; sign flip works.
	var neg := Cards.make_effect(Cards.card_by_id("hit_strong"),
		1, -1, 0.0, "test")
	h.approx(Cards.active_bonus([neg], 1, "hit", 1.0), -0.20, 0.0001,
		"BC sign flip debuff -20")
	var pos_mid := Cards.make_effect(Cards.card_by_id("hit_mid"),
		1, 1, 0.0, "test")
	h.approx(Cards.active_bonus([pos_mid, neg], 1, "hit", 1.0), -0.20,
		0.0001, "BC opposing signs: strongest magnitude wins")
	# Different attributes add up in power factor.
	var two: Array = [Cards.make_effect(Cards.card_by_id("attack_mid"),
		0, 1, 0.0, "t"), Cards.make_effect(
		Cards.card_by_id("defense_mid"), 0, 1, 0.0, "t")]
	h.check(Cards.power_factor(two, 0, 1.0) > 1.1,
		"BC different attributes stack in power factor")

	# --- dice distribution (N=60000) ---
	var dice_rng := RandomNumberGenerator.new()
	dice_rng.seed = 777001
	var n := 60000
	var attr_counts := {}
	var value_counts := {}
	var dur_counts := {}
	var side0 := 0
	var sign_pos := 0
	for i in n:
		var d := Cards.roll_dice(dice_rng)
		attr_counts[d["attr"]] = int(attr_counts.get(d["attr"], 0)) + 1
		value_counts[str(d["value"])] = int(
			value_counts.get(str(d["value"]), 0)) + 1
		dur_counts[str(d["duration"])] = int(
			dur_counts.get(str(d["duration"]), 0)) + 1
		if int(d["side"]) == 0:
			side0 += 1
		if int(d["sign"]) > 0:
			sign_pos += 1
	for attr in Cards.ATTRS:
		h.approx(float(attr_counts.get(attr, 0)) / n, 1.0 / 7.0, 0.01,
			"BC dice attr %s ~1/7" % attr)
	for v in Cards.DICE_VALUES:
		h.approx(float(value_counts.get(str(v), 0)) / n, 1.0 / 6.0, 0.01,
			"BC dice value %s ~1/6" % str(v))
	for dur in Cards.DICE_DURATIONS:
		h.approx(float(dur_counts.get(str(dur), 0)) / n, 1.0 / 6.0, 0.01,
			"BC dice duration %s ~1/6" % str(dur))
	h.approx(float(side0) / n, 0.5, 0.01, "BC dice who 50/50")
	h.approx(float(sign_pos) / n, 0.5, 0.01, "BC dice sign 50/50")
	# Dice effect: duration 0 = never active; -1 = until match end.
	var d0 := Cards.make_effect(Cards.card_by_id(Cards.DICE_ID), 0, 1,
		10.0, "t", {"attr": "attack", "side": 1, "value": 0.40,
			"sign": -1, "duration": 0.0})
	h.approx(Cards.active_bonus([d0], 1, "attack", 10.0), 0.0, 0.0001,
		"BC dice 0 seconds never applies")
	var d_end := Cards.make_effect(Cards.card_by_id(Cards.DICE_ID), 0, 1,
		10.0, "t", {"attr": "attack", "side": 1, "value": 0.40,
			"sign": -1, "duration": -1.0})
	h.approx(Cards.active_bonus([d_end], 1, "attack", 179.0), -0.40,
		0.0001, "BC dice until-end still active at 179s")

	# --- player: 1 per match, animation delay, cashout reflection ---
	var cm = Cards.CardMatch.new(params)
	var play: Dictionary = cm.play_player("attack_strong", 0, 1, 10.0, rng)
	h.check(bool(play["ok"]), "BC player play ok")
	h.approx(float(play["effective_at"]), 10.0
		+ float(params["card_anim_seconds"]), 0.0001,
		"BC effect starts after animation")
	var second: Dictionary = cm.play_player("defense_mid", 0, 1, 12.0, rng)
	h.check(not bool(second["ok"]), "BC player second card rejected")
	var dice_cm = Cards.CardMatch.new(params)
	var dice_play: Dictionary = dice_cm.play_player(Cards.DICE_ID, 0, 1,
		0.0, rng)
	h.check(float(dice_play["anim_seconds"])
		> float(params["card_anim_seconds"]),
		"BC dice animation longer than normal card")
	# Cashout: unchanged during animation, rises after buffing own side.
	var wr_before := Cards.adjusted_win_rate(0.5, cm.effects, 10.5)
	var wr_after := Cards.adjusted_win_rate(0.5, cm.effects,
		float(play["effective_at"]) + 0.1)
	h.approx(wr_before, 0.5, 0.0001,
		"BC win rate unchanged during card animation")
	h.check(wr_after > 0.5, "BC win rate rises after own buff lands")
	var cash_before := Betting.cashout_price(100, 1.9, wr_before, params)
	var cash_after := Betting.cashout_price(100, 1.9, wr_after, params)
	h.check(cash_after > cash_before,
		"BC cashout price reflects card after animation (%d->%d)"
		% [cash_before, cash_after])
	# Debuffing the opponent also helps; buffing opponent hurts.
	var cm2 = Cards.CardMatch.new(params)
	cm2.play_player("attack_strong", 1, -1, 0.0, rng)
	h.check(Cards.adjusted_win_rate(0.5, cm2.effects, 2.0) > 0.5,
		"BC debuff opponent raises own win rate")
	var cm3 = Cards.CardMatch.new(params)
	cm3.play_player("attack_strong", 1, 1, 0.0, rng)
	h.check(Cards.adjusted_win_rate(0.5, cm3.effects, 2.0) < 0.5,
		"BC buff opponent lowers own win rate")

	# --- combat adjustment semantics ---
	h.approx(Combat.card_adjusted_crit_rate_pct(10.0, 0.20), 30.0,
		0.0001, "BC crit rate +20 points")
	h.approx(Combat.card_adjusted_hit_pct(90.0, -0.20), 70.0, 0.0001,
		"BC hit -20 points")
	h.approx(Combat.card_adjusted_defense(10.0, 0.20), 12.0, 0.0001,
		"BC defense +20% relative")
	h.approx(Combat.card_adjusted_crit_damage_pct(150.0, 0.60), 240.0,
		0.0001, "BC crit damage +60% relative")
	h.approx(Combat.card_adjusted_speed(100.0, 0.30), 130.0, 0.0001,
		"BC speed +30% relative")
	h.approx(Combat.card_adjusted_tenacity_pct(20.0, 0.40), 60.0,
		0.0001, "BC tenacity +40 points (status cap still 50%)")
	h.approx(Combat.status_duration(2.0, 60.0), 1.0, 0.0001,
		"BC tenacity effect capped at 50%")

	# --- battle application (same seed, with vs without cards) ---
	var team_a := _team(monsters,
		["young_dragon", "dragon_scout", "wyvern", "dragon_lancer"])
	var team_b := _team(monsters,
		["goblin_spearman", "goblin_thief", "goblin_shaman",
			"goblin_shield"])
	var base := Battle.run_battle(team_a, team_b,
		{"seed": 4242, "weather": "sunny", "record_snapshots": true})
	var atk_fx := [{"card_id": "attack_strong", "kind": "attr",
		"attr": "attack", "side": 0, "value": 1.0, "starts_at": 1.0,
		"ends_at": 60.0, "special": "", "source": "test"}]
	var buffed := Battle.run_battle(team_a, team_b,
		{"seed": 4242, "weather": "sunny", "card_effects": atk_fx,
			"record_snapshots": true})
	# Compare enemy hp mid-battle (both may wipe by the end).
	var base_mid := _snapshot_hp(base, 1, 25.0)
	var buffed_mid := _snapshot_hp(buffed, 1, 25.0)
	h.check(buffed_mid < base_mid,
		"BC attack card in battle: enemy hp lower at 25s (%.0f<%.0f)"
		% [buffed_mid, base_mid])
	var has_effective := false
	for ev in buffed["events"]:
		if str(ev.get("type", "")) == "card_effective":
			has_effective = true
	h.check(has_effective, "BC battle emits card_effective event")
	# Heal special: side healed at effective time survives with more hp.
	var heal_fx := [{"card_id": "special_heal", "kind": "special",
		"attr": "", "side": 0, "value": 0.0, "starts_at": 20.0,
		"ends_at": 20.0, "special": "heal", "source": "test"}]
	var healed := Battle.run_battle(team_a, team_b,
		{"seed": 4242, "weather": "sunny", "card_effects": heal_fx})
	h.check(_hp_sum(healed, 0) >= _hp_sum(base, 0),
		"BC heal card: own hp not lower (%.0f>=%.0f)"
		% [_hp_sum(healed, 0), _hp_sum(base, 0)])
	# Extra chests + weather mutation events.
	var special_fx := [
		{"card_id": "special_extra_chests", "kind": "special", "attr": "",
			"side": 0, "value": 0.0, "starts_at": 5.0, "ends_at": 5.0,
			"special": "extra_chests", "source": "test"},
		{"card_id": "special_weather_mutation", "kind": "special",
			"attr": "", "side": 0, "value": 0.0, "starts_at": 6.0,
			"ends_at": 6.0, "special": "weather_mutation",
			"new_weather": "rain", "source": "test"},
		{"card_id": "special_skill_delay", "kind": "special", "attr": "",
			"side": 1, "value": 0.0, "starts_at": 3.0, "ends_at": 3.0,
			"special": "skill_delay", "source": "test"},
		{"card_id": "special_cd_reset", "kind": "special", "attr": "",
			"side": 0, "value": 0.0, "starts_at": 8.0, "ends_at": 8.0,
			"special": "cd_reset", "source": "test"},
		{"card_id": "special_cd_shorten", "kind": "special", "attr": "",
			"side": 0, "value": 0.0, "starts_at": 9.0, "ends_at": 9.0,
			"special": "cd_shorten", "source": "test"},
	]
	var special_run := Battle.run_battle(team_a, team_b,
		{"seed": 4242, "weather": "sunny", "card_effects": special_fx})
	var extra_count := 0
	var mutated := ""
	for ev in special_run["events"]:
		if str(ev.get("type", "")) == "extra_chests":
			extra_count += int(ev["count"])
		if str(ev.get("type", "")) == "weather_mutation":
			mutated = str(ev["weather"])
	h.eq(extra_count, 3, "BC extra-chests card drops 3 chests")
	h.eq(mutated, "rain", "BC weather mutation switches battle weather")
	h.eq(str(special_run["final_weather"]), "rain",
		"BC battle final_weather reflects mutation")

	# --- chest cards -> collection -> save persistence ---
	var chest_rng := RandomNumberGenerator.new()
	chest_rng.seed = 13579
	var mid_tiers_ok := true
	var dice_from_mid_high := 0
	var dice_from_special := 0
	var special_cards := 0
	for i in 20000:
		var cid := Cards.roll_chest_card("mid", chest_rng, params)
		if str(Cards.card_by_id(cid)["tier"]) != "weak":
			mid_tiers_ok = false
		if Cards.roll_chest_card("high", chest_rng, params) == Cards.DICE_ID:
			dice_from_mid_high += 1
		var sc := Cards.roll_chest_card("special", chest_rng, params)
		special_cards += 1
		if sc == Cards.DICE_ID:
			dice_from_special += 1
	h.check(mid_tiers_ok, "BC mid chest card is weak-long tier")
	h.eq(dice_from_mid_high, 0, "BC dice never from high chest")
	h.approx(float(dice_from_special) / special_cards, 0.02, 0.01,
		"BC dice ultra-rare from special chest (~2% of cards)")
	# roll_content carries a usable card_id.
	var found_card := {}
	for i in 500:
		var c := Chest.roll_content("special", 1, params, chest_rng)
		if str(c["type"]) == "card":
			found_card = c
			break
	h.check(not found_card.is_empty()
		and Cards.is_valid_card(str(found_card.get("card_id", ""))),
		"BC chest content card has valid card_id")
	var inventory: Array = [{"type": "material", "grade": "mid"}]
	Cards.add_to_inventory(inventory, "attack_strong", "special")
	Cards.add_to_inventory(inventory, "attack_strong", "special")
	Cards.add_to_inventory(inventory, Cards.DICE_ID, "special")
	h.eq(Cards.count_owned(inventory, "attack_strong"), 2,
		"BC collection counts owned cards")
	h.eq(Cards.owned_summary(inventory, params).size(), 2,
		"BC owned summary groups by card")
	h.check(Cards.consume_one(inventory, "attack_strong"),
		"BC consume one card from collection")
	h.eq(Cards.count_owned(inventory, "attack_strong"), 1,
		"BC consume removes exactly one")
	# Save roundtrip keeps card_id.
	var state := SaveGame.default_state()
	state["inventory"] = inventory
	var save_path := "user://test_batch_c_save.json"
	SaveGame.save_to(save_path, state)
	var loaded := SaveGame.load_from(save_path)
	h.eq(Cards.count_owned(loaded["state"]["inventory"], Cards.DICE_ID), 1,
		"BC card collection survives save/load")
	DirAccess.remove_absolute(save_path)
	# Legacy segment-1 items migrate to usable cards.
	var legacy: Array = [{"type": "card", "grade": "high"},
		{"type": "card", "grade": "special"},
		{"type": "material", "grade": "mid"}]
	var migrated := Cards.migrate_inventory(legacy, chest_rng)
	h.eq(migrated, 2, "BC legacy card items migrated")
	h.check(Cards.is_valid_card(str(legacy[0]["card_id"]))
		and Cards.is_valid_card(str(legacy[1]["card_id"])),
		"BC migrated legacy cards are usable")

	# --- NPC generation: counts, sides, hands, strength by tier ---
	for tier in [1, 2, 3, 4]:
		var counts_ok := true
		var sides_ok := true
		var hands_ok := true
		var no_dice := true
		for m300 in 300:
			var npcs := NpcCards.generate_npcs(tier, rng, params)
			if npcs.size() != tier:
				counts_ok = false
			if tier >= 2:
				var per_side := [0, 0]
				for npc in npcs:
					per_side[int(npc["side"])] += 1
				if per_side[0] < 1 or per_side[1] < 1:
					sides_ok = false
			for npc in npcs:
				if npc["hand"].size() < 1 or npc["hand"].size() > 4:
					hands_ok = false
				for cid in npc["hand"]:
					if str(cid) == Cards.DICE_ID \
							or not Cards.is_valid_card(str(cid)):
						no_dice = false
		h.check(counts_ok, "BC tier %d npc count = %d" % [tier, tier])
		h.check(sides_ok, "BC tier %d both sides have an NPC" % tier)
		h.check(hands_ok, "BC tier %d hands hold 1-4 cards" % tier)
		h.check(no_dice, "BC tier %d npc hands never contain dice" % tier)
	# Staggered decision times.
	var stagger_ok := true
	for m200 in 200:
		var npcs := NpcCards.generate_npcs(4, rng, params)
		var times: Array = []
		for npc in npcs:
			times.append(float(npc["decision_at"]))
		times.sort()
		for i in range(1, times.size()):
			if float(times[i]) - float(times[i - 1]) < 4.0:
				stagger_ok = false
	h.check(stagger_ok, "BC npc decision times staggered >=4s apart")
	# Strength follows event tier.
	var strength := {1: 0.0, 4: 0.0}
	var strength_n := {1: 0, 4: 0}
	for tier in [1, 4]:
		for m2000 in 2000:
			var cid := NpcCards.roll_npc_card(tier, rng, params)
			strength[tier] = float(strength[tier]) \
				+ NpcCards.card_strength(Cards.card_by_id(cid))
			strength_n[tier] = int(strength_n[tier]) + 1
	h.check(float(strength[4]) / strength_n[4]
		> float(strength[1]) / strength_n[1] * 1.5,
		"BC tier4 npc cards much stronger than tier1 (%.3f vs %.3f)"
		% [float(strength[4]) / strength_n[4],
			float(strength[1]) / strength_n[1]])

	# --- NPC decision logic: behind buffs own, ahead hurts opponent ---
	var npc_behind := {"id": "x", "name": "測試NPC", "side": 0,
		"hand": ["attack_mid"], "played": false}
	var d_behind := NpcCards.decide(npc_behind,
		{"win_rate_a": 0.30, "effects": [], "now": 10.0,
			"hp_frac": [0.6, 0.9]}, params)
	h.eq(int(d_behind["side"]), 0, "BC npc behind: targets own side")
	h.eq(int(d_behind["sign"]), 1, "BC npc behind: buffs (+)")
	h.eq(str(d_behind["reason"]), "buff_own", "BC npc behind reason")
	var d_ahead := NpcCards.decide(npc_behind,
		{"win_rate_a": 0.75, "effects": [], "now": 10.0,
			"hp_frac": [0.9, 0.6]}, params)
	h.eq(int(d_ahead["side"]), 1, "BC npc ahead: targets opponent")
	h.eq(int(d_ahead["sign"]), -1, "BC npc ahead: debuffs (-)")
	h.eq(str(d_ahead["reason"]), "hurt_opp", "BC npc ahead reason")
	# Waste avoidance: same attr already covered stronger -> hold/swap.
	var covered := [{"side": 0, "attr": "attack", "value": 0.20,
		"starts_at": 0.0, "ends_at": 30.0}]
	var d_waste := NpcCards.decide(npc_behind,
		{"win_rate_a": 0.30, "effects": covered, "now": 10.0,
			"hp_frac": [0.6, 0.9]}, params)
	h.check(d_waste.is_empty(),
		"BC npc holds rather than waste same-attr weaker card")
	var npc_two := {"id": "y", "name": "測試NPC2", "side": 0,
		"hand": ["attack_weak", "defense_mid"], "played": false}
	var d_swap := NpcCards.decide(npc_two,
		{"win_rate_a": 0.30, "effects": covered, "now": 10.0,
			"hp_frac": [0.6, 0.9]}, params)
	h.eq(str(d_swap.get("card_id", "")), "defense_mid",
		"BC npc swaps to uncovered attribute instead of wasting")
	# Already played -> never again; dice in hand never chosen.
	var npc_done := {"id": "z", "name": "測試NPC3", "side": 1,
		"hand": ["attack_strong"], "played": true}
	h.check(NpcCards.decide(npc_done, {"win_rate_a": 0.5,
		"effects": [], "now": 10.0, "hp_frac": [0.5, 0.5]},
		params).is_empty(), "BC npc never plays a second card")
	var npc_dice := {"id": "w", "name": "測試NPC4", "side": 1,
		"hand": [Cards.DICE_ID], "played": false}
	h.check(NpcCards.decide(npc_dice, {"win_rate_a": 0.5,
		"effects": [], "now": 10.0, "hp_frac": [0.5, 0.5]},
		params).is_empty(), "BC npc never plays dice card")

	# --- 1000 simulated matches: global invariants ---
	var sim_rng := RandomNumberGenerator.new()
	sim_rng.seed = 998877
	var violations := 0
	var total_plays := 0
	var waste_plays := 0
	for match_i in 1000:
		var tier := match_i % 4 + 1
		var sim := NpcCards.simulate_match(tier, sim_rng, params)
		var seen_npc := {}
		for sim_play in sim["plays"]:
			total_plays += 1
			if str(sim_play["card_id"]) == Cards.DICE_ID:
				violations += 1
			if seen_npc.has(sim_play["npc_id"]):
				violations += 1  # second play by same NPC
			seen_npc[sim_play["npc_id"]] = true
			# Reason/side/sign consistency.
			if str(sim_play["reason"]) == "buff_own" \
					and not (int(sim_play["side"]) == int(sim_play["own_side"])
						or Cards.card_by_id(str(sim_play["card_id"]))
							["kind"] == "special"):
				violations += 1
		# No wasted overlap: two attr effects on same side+attr where
		# the later, weaker-or-equal one starts while the earlier is
		# still active (the AI must have held or swapped instead).
		var fx_list: Array = sim["effects"]
		for i in fx_list.size():
			for j in fx_list.size():
				if i == j:
					continue
				var a: Dictionary = fx_list[i]
				var b: Dictionary = fx_list[j]
				if str(a.get("attr", "")) == "" \
						or str(a["attr"]) != str(b.get("attr", "")) \
						or int(a["side"]) != int(b["side"]):
					continue
				var later_weaker: bool = float(b["starts_at"]) \
					> float(a["starts_at"]) \
					and absf(float(b["value"])) \
						<= absf(float(a["value"])) + 0.0001 \
					and signf(float(b["value"])) \
						== signf(float(a["value"]))
				if later_weaker and Cards.effect_active(a,
						float(b["starts_at"])):
					waste_plays += 1
	h.eq(violations, 0,
		"BC 1000 matches: no dice / no repeat / reason consistent")
	h.eq(waste_plays, 0,
		"BC 1000 matches: no same-side same-attr waste plays")
	h.check(total_plays > 1500,
		"BC 1000 matches: NPCs actually play (%d plays)" % total_plays)

	# --- broker npc_hand hookup with real hands ---
	var match_data := TeamGen.generate_match(monsters, params,
		RngStreams.new(31337), 1)
	var npcs := NpcCards.generate_npcs(2, rng, params)
	var broker: Dictionary = InfoBroker.pool()[0]
	var session = InfoBroker.new(params, 555)
	var context := {"match_data": match_data,
		"schedule": InfoBroker.make_weather_schedule(1, "morning",
			"sunny"),
		"npc_available": true,
		"npc_hands": NpcCards.hands_for_broker(npcs, params)}
	var bought: Dictionary = session.buy(broker, "npc_hand", 1, false,
		1000, context, {"force_fake": false})
	h.check(bool(bought["ok"]), "BC broker sells real npc hand info")
	h.check(str(bought["report_text"]).contains(str(npcs[0]["name"])),
		"BC npc hand report names the NPC")
	var any_card_name := false
	for npc in npcs:
		for cid in npc["hand"]:
			if str(bought["report_text"]).contains(
					str(Cards.card_by_id(str(cid))["name"])):
				any_card_name = true
	h.check(any_card_name, "BC npc hand report lists real card names")
	var bought_fake: Dictionary = session.buy(broker, "npc_hand", 1,
		false, 1000, context, {"force_fake": true})
	h.check(str(bought_fake["report_text"])
		!= str(bought["report_text"]),
		"BC fake npc hand differs from truth")

	# --- UI wiring present in main.gd ---
	var main_src := FileAccess.get_file_as_string("res://scripts/main.gd")
	for needle in ["_build_card_hand", "_build_card_target_popup",
			"_play_player_card", "_npc_take_turns", "hands_for_broker",
			"card_effects", "公開貼出"]:
		h.check(main_src.contains(needle),
			"BC main.gd wires " + needle)
	h.check(not main_src.contains("NPC手牌\\n未開放"),
		"BC broker panel no longer marks npc hand unopened")
