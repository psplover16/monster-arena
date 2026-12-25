extends RefCounted
## Batch E: identity / army+deployment / recruit+negotiation /
## banker hall / stars+loyalty (SDD §16.1-§16.4).
const MonsterData = preload("res://scripts/monster_data.gd")
const Balance = preload("res://scripts/balance.gd")
const Identity = preload("res://scripts/identity.gd")
const Army = preload("res://scripts/army.gd")
const Recruit = preload("res://scripts/recruit.gd")
const Negotiation = preload("res://scripts/negotiation.gd")
const Banker = preload("res://scripts/banker.gd")
const Progression = preload("res://scripts/progression.gd")
const Betting = preload("res://scripts/betting.gd")
const Flow = preload("res://scripts/game_flow.gd")
const SaveGame = preload("res://scripts/save_game.gd")

func _rng(seed_value: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng

func _state(gold: int) -> Dictionary:
	var state := SaveGame.default_state()
	state["gold"] = gold
	return state

func run(h) -> void:
	var data: Dictionary = MonsterData.load_from(
		"res://data/monsters.json")
	var monsters: Array = data["monsters"]
	var by_id: Dictionary = data["by_id"]
	var params: Dictionary = Balance.load_from(
		"res://config/balance.cfg")["params"]
	var rng := _rng(20261225)

	# ---------- Progression: stars / loyalty / ration ----------
	h.eq(Progression.stars_for_progress(0.0, params), 0, "E star 0")
	h.eq(Progression.stars_for_progress(3.0, params), 1, "E star1 at 3 wins")
	h.eq(Progression.stars_for_progress(8.0, params), 2, "E star2 at 8")
	h.eq(Progression.stars_for_progress(15.0, params), 3, "E star3 at 15")
	h.eq(Progression.stars_for_progress(25.0, params), 4, "E star4 at 25")
	h.eq(Progression.stars_for_progress(40.0, params), 5, "E star5 at 40")
	h.eq(Progression.stars_for_progress(999.0, params), 5, "E star cap 5")
	h.approx(Progression.star_bonus(5, params), 0.25, 0.0001,
		"E 5 stars +25%")
	var ind := Progression.new_individual(by_id["young_dragon"], 1,
		params, rng, {"revealed": true})
	h.eq(ind["loyalty"], 50, "E recruit loyalty 50")
	h.eq(ind["stars"], 0, "E recruit 0 stars")
	for i in 3:
		Progression.record_result(ind, true, params, rng)
	h.eq(ind["stars"], 1, "E 3 wins star up")
	h.eq(ind["loyalty"], 59, "E victory loyalty +3 each")
	var loser := Progression.new_individual(by_id["young_dragon"], 2,
		params, rng)
	for i in 6:
		Progression.record_result(loser, false, params, rng)
	h.approx(float(loser["wins_progress"]), 3.0, 0.0001,
		"E loss progress half")
	h.eq(loser["stars"], 1, "E 6 losses = 1 star (half)")
	h.eq(loser["loyalty"], 38, "E defeat loyalty -2 each")
	var dead := Progression.new_individual(by_id["young_dragon"], 3,
		params, rng)
	Progression.record_result(dead, false, params, rng, true)
	h.check(not dead["alive"], "E death recorded")
	h.eq(dead["loyalty"], 43, "E death loyalty extra -5")
	# Food loyalty values
	var eater := Progression.new_individual(by_id["young_dragon"], 4,
		params, rng)
	Progression.feed(eater, "vegetable")
	h.eq(eater["loyalty"], 52, "E vegetable +2")
	Progression.feed(eater, "rice")
	h.eq(eater["loyalty"], 55, "E rice +3")
	Progression.feed(eater, "fruit")
	h.eq(eater["loyalty"], 60, "E fruit +5")
	h.check(not Progression.feed(eater, "junk")["ok"],
		"E unknown food rejected")
	# Loyalty thresholds
	eater["loyalty"] = 80
	h.approx(Progression.loyalty_bonus(80, params), 0.05, 0.0001,
		"E loyalty>=80 +5%")
	h.approx(Progression.loyalty_bonus(79, params), 0.0, 0.0001,
		"E loyalty 79 no bonus")
	eater["loyalty"] = 29
	h.check(Progression.refuses_battle(eater, params),
		"E loyalty<30 refuses")
	eater["loyalty"] = 30
	h.check(not Progression.refuses_battle(eater, params),
		"E loyalty 30 fights")
	eater["loyalty"] = 9
	h.check(Progression.flee_probability(eater, params) > 0.0,
		"E loyalty<10 may flee")
	eater["loyalty"] = 10
	h.approx(Progression.flee_probability(eater, params), 0.0, 0.0001,
		"E loyalty 10 no flee")
	# Stat multiplier additive: 2 stars + high loyalty
	eater["stars"] = 2
	eater["loyalty"] = 85
	h.approx(Progression.stat_multiplier(eater, params), 1.15, 0.0001,
		"E star+loyalty additive multiplier")
	var scaled := Progression.apply_to_monster(
		by_id["young_dragon"], eater, params)
	h.check(float(scaled["atk"]) > float(by_id["young_dragon"]["atk"]),
		"E scaled atk up")
	h.approx(float(scaled["chest_drop_rate"]),
		float(by_id["young_dragon"]["chest_drop_rate"]), 0.0001,
		"E chest drop never scaled")
	# Ration cost = unit_cost x0.4, portions by tier
	h.approx(Progression.ration_cost(by_id["young_dragon"],
		{"ration_discount_pct": 0.0}, params),
		float(by_id["young_dragon"]["unit_cost"]) * 0.4, 0.0001,
		"E ration cost x0.4")
	h.eq(Progression.ration_portions("weak"), 1, "E ration weak 1")
	h.eq(Progression.ration_portions("strong"), 2, "E ration elite 2")
	h.eq(Progression.ration_portions("boss"), 3, "E ration boss 3")
	# Ration settlement paid / arrears
	var ration_state := _state(100000)
	ration_state["army"] = [Progression.new_individual(
		by_id["ancient_dragon"], 10, params, rng)]
	var before_loyalty := int(ration_state["army"][0]["loyalty"])
	var settled := Progression.settle_rations(ration_state, by_id,
		params, rng)
	h.check(int(settled["paid"]) > 0, "E ration paid from gold")
	h.eq(int(ration_state["army"][0]["loyalty"]), before_loyalty + 2,
		"E paid ration loyalty up")
	var broke_state := _state(0)
	broke_state["army"] = [Progression.new_individual(
		by_id["ancient_dragon"], 11, params, rng)]
	var arrears := Progression.settle_rations(broke_state, by_id,
		params, rng)
	h.eq((arrears["unpaid_uids"] as Array).size(), 1,
		"E arrears unpaid tracked")
	h.eq(int(broke_state["army"][0]["loyalty"]), 44,
		"E arrears loyalty -6")
	h.eq(int(broke_state["gold"]), 0, "E gold never negative")

	# ---------- Identity ----------
	var poor := _state(500)
	Identity.evaluate(poor, by_id, params)
	h.eq(Identity.title(poor, by_id, params), "乞丐", "E beggar title")
	h.check(not Identity.is_unlocked(poor, "army"), "E army locked poor")
	var idle := _state(1000)
	h.eq(Identity.title(idle, by_id, params), "閒家", "E idle title")
	var rich := _state(4999)
	Identity.evaluate(rich, by_id, params)
	h.check(not Identity.is_unlocked(rich, "army"),
		"E army needs 5x starting")
	rich["gold"] = 5000
	var newly := Identity.evaluate(rich, by_id, params)
	h.check(newly.has("army"), "E army unlock at 5000")
	h.eq(Identity.title(rich, by_id, params), "組軍", "E army title")
	rich["gold"] = 20000
	newly = Identity.evaluate(rich, by_id, params)
	h.check(newly.has("banker"), "E banker unlock at 20000 (20x)")
	h.eq(Identity.title(rich, by_id, params), "莊家", "E banker title")
	h.eq(Identity.unlocked_icons(rich, by_id, params).size(), 4,
		"E icons stack all identities")
	rich["gold"] = 100
	Identity.evaluate(rich, by_id, params)
	h.check(Identity.is_unlocked(rich, "banker"),
		"E banker qualification sticky after drop")
	h.check(Identity.is_unlocked(rich, "army"),
		"E army qualification sticky")
	# Total assets = gold + army + items
	var asset_state := _state(1000)
	asset_state["army"] = [Progression.new_individual(
		by_id["young_dragon"], 20, params, rng)]
	asset_state["inventory"] = [{"type": "item", "value": 77}]
	var expected_assets := 1000 \
		+ Army.army_value(asset_state["army"], by_id, params) + 77
	h.eq(Identity.total_assets(asset_state, by_id, params),
		expected_assets, "E total assets gold+army+items")
	# Own match restrictions
	h.check(not Identity.can_bet("player"), "E own match cannot bet")
	h.check(not Identity.can_grab_chest("player"),
		"E own match cannot grab chest")
	h.check(Identity.can_bet("system"), "E system match can bet")
	h.check(Identity.can_grab_chest("system"),
		"E system match can grab")
	# Banker cap shrinks with assets
	var cap_rich := Identity.banker_bet_cap(_state(1000000), 4,
		by_id, params)
	var cap_poor := Identity.banker_bet_cap(_state(20000), 4,
		by_id, params)
	h.check(cap_poor < cap_rich, "E banker cap shrinks with assets")
	h.eq(cap_rich, 10000, "E banker cap tier cap ceiling")
	# Daily free ticket
	var ticket_state := _state(1000)
	h.check(Identity.free_ticket_available(ticket_state),
		"E free ticket daily 1")
	var used := Identity.use_free_ticket(ticket_state, params)
	h.check(used["ok"] and int(used["value"]) > 0, "E free ticket use")
	h.check(not Identity.free_ticket_available(ticket_state),
		"E free ticket once per day")
	ticket_state["day"] = int(ticket_state["day"]) + 1
	h.check(Identity.free_ticket_available(ticket_state),
		"E free ticket refreshes next day")
	Identity.use_free_ticket(ticket_state, params)
	ticket_state["day"] = int(ticket_state["day"]) + 2
	h.check(Identity.free_ticket_available(ticket_state),
		"E expired ticket does not stack (still 1)")
	var betting = Betting.new(100, 1, params, false)
	var free_bet := betting.place_free_bet(0, 50, 2.0)
	h.check(free_bet["ok"], "E free bet placed")
	h.eq(betting.balance, 100, "E free bet costs no gold")
	betting.settle(0)
	h.eq(betting.balance, 200, "E free bet winnings paid")

	# ---------- Negotiation rules ----------
	var neg = Negotiation.new("normal", 1000, params, _rng(1), 30)
	var r := neg.offer(20)
	h.eq(r["status"], "accepted", "E ask20 direct accept")
	h.eq(r["discount_points"], 20, "E ask20 discount 20")
	h.eq(r["final_price"], 800, "E final price after discount")
	neg = Negotiation.new("boss", 1000, params, _rng(2), 10)
	r = neg.offer(20)
	h.eq(r["discount_points"], 10, "E boss cap 10 hard")
	neg = Negotiation.new("elite", 1000, params, _rng(3), 20)
	r = neg.offer(15)
	h.eq(r["discount_points"], 15, "E elite ask15 accept")
	neg = Negotiation.new("normal", 1000, params, _rng(4), 30)
	r = neg.offer(30)
	h.eq(r["status"], "counter", "E ask30 counter")
	h.eq(r["counter_points"], 25, "E counter ask-5 capped 25")
	neg = Negotiation.new("normal", 1000, params, _rng(5), 30)
	r = neg.offer(49)
	h.eq(r["counter_points"], 25, "E ask49 counter cap 25")
	neg = Negotiation.new("normal", 1000, params, _rng(6), 30)
	r = neg.offer(50)
	h.eq(r["status"], "angry", "E opening ask50 walk away")
	h.check(neg.failed, "E opening ask50 failed")
	neg = Negotiation.new("normal", 1000, params, _rng(7), 30)
	r = neg.offer(21)
	h.eq(r["counter_points"], 16, "E ask21 counter 16")
	# Accept counter
	r = neg.accept_counter()
	h.eq(r["status"], "accepted", "E accept counter deals")
	h.eq(r["discount_points"], 16, "E accept counter points")
	# Concession exchange diminishing: seller steps shrink
	neg = Negotiation.new("normal", 1000, params, _rng(8), 30)
	neg.counter_points = 0
	neg.last_seller_step = 10
	neg.player_last_ask = 45
	neg.offers = 1  # next offer is 2nd, guaranteed safe
	r = neg.offer(35, "sincere")
	h.check(int(r["counter_points"]) <= 5,
		"E seller step diminishes (<=half of 10)")
	var first_step := int(r["counter_points"])
	neg.offers = 1
	r = neg.offer(28, "sincere")
	h.check(int(r["counter_points"]) - first_step <= 3,
		"E seller step keeps diminishing")
	# No concession, seller does not move
	neg = Negotiation.new("normal", 1000, params, _rng(9), 30)
	neg.offer(40)
	var counter_before: int = neg.counter_points
	neg.offers = 1
	r = neg.offer(40, "insistent")
	h.eq(int(r["counter_points"]), counter_before,
		"E insistent seller does not move")
	# First 2 offers never anger (statistical, insistent asks)
	var anger_early := 0
	for i in 1000:
		var n2 = Negotiation.new("normal", 1000, params, _rng(i), 30)
		if n2.offer(49, "insistent")["status"] == "angry":
			anger_early += 1
		if n2.offer(49, "insistent")["status"] == "angry":
			anger_early += 1
	h.eq(anger_early, 0, "E first 2 offers never anger x1000")
	# Anger probability table + attitude modifiers
	h.approx(Negotiation.anger_probability(3, "normal", params),
		0.30, 0.0001, "E anger offer3 30%")
	h.approx(Negotiation.anger_probability(4, "normal", params),
		0.55, 0.0001, "E anger offer4 55%")
	h.approx(Negotiation.anger_probability(5, "normal", params),
		0.80, 0.0001, "E anger offer5 80%")
	h.approx(Negotiation.anger_probability(6, "normal", params),
		0.95, 0.0001, "E anger offer6 95%")
	h.approx(Negotiation.anger_probability(9, "normal", params),
		0.95, 0.0001, "E anger offer9 stays 95%")
	h.approx(Negotiation.anger_probability(4, "sincere", params),
		0.275, 0.0001, "E sincere halves anger")
	h.approx(Negotiation.anger_probability(3, "insistent", params),
		0.60, 0.0001, "E insistent doubles anger")
	h.approx(Negotiation.anger_probability(6, "insistent", params),
		1.0, 0.0001, "E insistent anger capped 100%")
	# Statistical anger rates
	for offer_no in [3, 4, 5, 6]:
		for attitude in ["normal", "sincere"]:
			var trials := 4000
			var angry := 0
			var stat_rng := _rng(offer_no * 1000
				+ (1 if attitude == "sincere" else 0))
			for i in trials:
				var n3 = Negotiation.new("normal", 1000, params,
					stat_rng, 30)
				n3.offers = offer_no - 1
				if n3.offer(35, attitude)["status"] == "angry":
					angry += 1
			var expected := Negotiation.anger_probability(
				offer_no, attitude, params)
			h.approx(float(angry) / float(trials), expected, 0.035,
				"E anger stats offer%d %s" % [offer_no, attitude])
	# Expression stages, faces, lines (no probability in result UI)
	h.eq(Negotiation.STAGE_NAMES.size(), 5, "E five expression stages")
	for stage in 5:
		h.check((Negotiation.STAGE_LINES[stage] as Array).size() >= 3,
			"E stage%d lines 3-5" % stage)
		h.check(Negotiation.FACES[stage].has("brows")
			and Negotiation.FACES[stage].has("sweat")
			and Negotiation.FACES[stage].has("vein"),
			"E stage%d face layers" % stage)
	neg = Negotiation.new("normal", 1000, params, _rng(11), 30)
	r = neg.offer(35)
	h.check(not r.has("anger_probability"),
		"E result does not expose anger probability")
	h.check(str(r["line"]) != "", "E negotiation line shown")
	# Failure outcomes by category
	h.check(Negotiation.failure_outcome("normal")["can_buy"],
		"E normal failure still buyable no discount")
	h.check(not Negotiation.failure_outcome("elite")["can_buy"],
		"E elite failure refused")
	h.check(not Negotiation.failure_outcome("boss")["can_buy"],
		"E boss failure refused")
	h.check(not Negotiation.failure_outcome("shop")["can_buy"],
		"E shop failure refused this action point")
	h.eq(Negotiation.discount_cap("normal", params), 30, "E cap normal 30")
	h.eq(Negotiation.discount_cap("elite", params), 20, "E cap elite 20")
	h.eq(Negotiation.discount_cap("boss", params), 10, "E cap boss 10")

	# ---------- Recruit market ----------
	var market_state := _state(100000)
	var normal_counts_ok := true
	var elite_counts_ok := true
	var price_float_ok := true
	for day in range(1, 61):
		market_state["day"] = day
		var market := Recruit.market_for_day(monsters, market_state,
			params)
		if market["normal"].size() < 6 or market["normal"].size() > 8:
			normal_counts_ok = false
		if market["elite"].size() < 3 or market["elite"].size() > 6:
			elite_counts_ok = false
		for entry in market["normal"]:
			if int(entry["stock_cap"]) != 50:
				normal_counts_ok = false
			var m: Dictionary = by_id[str(entry["monster_id"])]
			if str(m["tier"]) not in ["weak", "lesser"]:
				normal_counts_ok = false
			var base := Army.recruit_base_price(m, params)
			var ratio := float(entry["unit_price"]) / float(base)
			if ratio < 0.79 or ratio > 1.21:
				price_float_ok = false
		for entry in market["elite"]:
			if str(entry["tier"]) != "strong" \
					or not entry.has("stars"):
				elite_counts_ok = false
	h.check(normal_counts_ok, "E normal 6-8 species cap50 weak/lesser")
	h.check(elite_counts_ok, "E elite 3-6 strong with stars shown")
	h.check(price_float_ok, "E daily price float within +-20%")
	# Recruit price multipliers
	for tier in ["weak", "lesser", "strong", "boss"]:
		var sample: Dictionary = {}
		for m in monsters:
			if str(m["tier"]) == tier:
				sample = m
				break
		var mult := 20.0
		if tier == "strong":
			mult = 25.0
		elif tier == "boss":
			mult = 30.0
		h.eq(Army.recruit_base_price(sample, params),
			int(round(float(sample["unit_cost"]) * mult)),
			"E recruit price %s x%d" % [tier, int(mult)])
	# Boss every 3-5 days
	var boss_days := Recruit.boss_days(20261225, 200, params)
	var gaps_ok := boss_days.size() > 30
	var prev := 0
	for d in boss_days:
		if int(d) - prev < 3 or int(d) - prev > 5:
			gaps_ok = false
		prev = int(d)
	h.check(gaps_ok, "E boss every 3-5 days")
	market_state["day"] = int(boss_days[0])
	var boss_market := Recruit.market_for_day(monsters, market_state,
		params)
	h.check(not (boss_market["boss"] as Dictionary).is_empty(),
		"E boss appears on boss day")
	h.check(bool(boss_market["boss"]["fully_public"]),
		"E boss fully public")
	market_state["day"] = int(boss_days[0]) + 1
	if not Recruit.is_boss_day(20261225, market_state["day"], params):
		h.check((Recruit.market_for_day(monsters, market_state,
			params)["boss"] as Dictionary).is_empty(),
			"E no boss on off day")
	# Cart cap + checkout + blind reveal + pressure
	var cart_state := _state(100000)
	cart_state["day"] = 1
	var market1 := Recruit.market_for_day(monsters, cart_state, params)
	var first: Dictionary = market1["normal"][0]
	var cart := {}
	var add := Recruit.cart_add(cart, market1,
		str(first["monster_id"]), 999)
	h.eq(int(add["qty"]), 50, "E cart capped at 50 per species")
	h.check(bool(add["capped"]), "E cart cap flagged")
	Recruit.cart_add(cart, market1, str(first["monster_id"]), -40)
	h.eq(Recruit.cart_count(cart), 10, "E cart adjust qty")
	var total_before := Recruit.cart_total(cart)
	var checkout := Recruit.checkout_cart(cart_state, cart, 20,
		by_id, params, rng)
	h.check(checkout["ok"], "E cart checkout ok")
	h.eq(int(checkout["total_paid"]),
		Negotiation.final_price(total_before, 20),
		"E whole cart discount applied")
	h.eq((cart_state["army"] as Array).size(), 10,
		"E blind box individuals enter army")
	h.check(bool(cart_state["army"][0]["revealed"]),
		"E blind box revealed in barracks")
	h.eq(int(cart_state["army"][0]["loyalty"]), 50,
		"E recruited loyalty 50")
	h.check(cart.is_empty(), "E cart cleared after checkout")
	h.check(Recruit.pressure_mult_for(cart_state,
		str(first["monster_id"]), params) > 1.0,
		"E price pressure after purchase")
	cart_state["day"] = 2
	h.approx(Recruit.pressure_mult_for(cart_state,
		str(first["monster_id"]), params), 1.0, 0.0001,
		"E price pressure resets next day")
	var poor_cart := {str(first["monster_id"]):
		{"qty": 50, "unit_price": 99999}}
	h.check(not Recruit.checkout_cart(_state(10), poor_cart, 0,
		by_id, params, rng)["ok"], "E checkout insufficient gold")
	# Elite / boss purchase + refusal
	var elite_offer: Dictionary = market1["elite"][0]
	var buy_state := _state(100000)
	var bought := Recruit.buy_offer(buy_state, elite_offer, 20,
		by_id, params, rng)
	h.check(bought["ok"], "E elite buy ok")
	h.eq(int(buy_state["army"][0]["stars"]),
		int(elite_offer["stars"]), "E elite stars kept")
	Recruit.mark_refused(buy_state, str(elite_offer["offer_id"]))
	elite_offer["refused"] = true
	h.check(not Recruit.buy_offer(buy_state, elite_offer, 0,
		by_id, params, rng)["ok"], "E refused elite cannot buy")

	# ---------- Army / formation ----------
	var army_state := _state(100000)
	army_state["unlocked"] = {"army": true, "banker": true}
	var uid_counter := 100
	for species in ["young_dragon", "goblin_blade", "goblin_spearman"]:
		for i in 10:
			uid_counter += 1
			army_state["army"].append(Progression.new_individual(
				by_id[species], uid_counter, params, rng,
				{"revealed": true}))
	# Common filter
	var dragons := Army.filter_individuals(army_state["army"], by_id,
		{"family": "dragon"})
	h.eq(dragons.size(), 10, "E filter family")
	var fire_melee := Army.filter_individuals(army_state["army"],
		by_id, {"element": "fire", "role": "ranged"})
	h.eq(fire_melee.size(), 10, "E filter element+role")
	var weak_only := Army.filter_species(monsters, {"tier": "weak"})
	h.check(weak_only.size() > 0
		and weak_only.all(func(m): return m["tier"] == "weak"),
		"E filter species tier")
	# Sellback 30% +10%/star, locked skipped
	var sell_ind: Dictionary = army_state["army"][0]
	var base_price := Army.recruit_base_price(
		by_id["young_dragon"], params)
	h.eq(Army.sellback_value(sell_ind, by_id["young_dragon"], params),
		int(floor(float(base_price) * 0.30)), "E sellback 30%")
	sell_ind["stars"] = 5
	h.eq(Army.sellback_value(sell_ind, by_id["young_dragon"], params),
		int(floor(float(base_price) * 0.30 * 1.5)),
		"E sellback +10% per star")
	sell_ind["stars"] = 0
	Army.toggle_lock(army_state["army"], int(sell_ind["uid"]))
	var preview := Army.sell_preview(army_state,
		[int(sell_ind["uid"]),
			int(army_state["army"][1]["uid"])], by_id, params)
	h.eq((preview["skipped_locked"] as Array).size(), 1,
		"E locked skipped in bulk sell")
	h.eq((preview["sellable_uids"] as Array).size(), 1,
		"E sell preview sellable")
	var gold_before := int(army_state["gold"])
	var sold := Army.sell(army_state, preview["sellable_uids"],
		by_id, params)
	h.eq(int(army_state["gold"]), gold_before + int(sold["gold_gained"]),
		"E sell gold gained")
	Army.toggle_lock(army_state["army"], int(sell_ind["uid"]))
	# Bulk feed from inventory + ration
	army_state["inventory"] = [
		{"type": "food", "food": "fruit"},
		{"type": "food", "food": "fruit"}]
	var feed_uids := [int(army_state["army"][0]["uid"]),
		int(army_state["army"][1]["uid"]),
		int(army_state["army"][2]["uid"])]
	var fed := Army.bulk_feed(army_state, feed_uids, "fruit")
	h.eq((fed["fed_uids"] as Array).size(), 2,
		"E bulk feed limited by food stock")
	h.eq(int(army_state["army"][0]["loyalty"]), 55,
		"E bulk feed loyalty up")
	var ration_fed := Army.bulk_feed_ration(army_state,
		[feed_uids[2]], by_id, params)
	h.check(ration_fed["ok"], "E bulk feed ration paid")
	# Trash tab
	Army.set_trash(army_state["army"], [feed_uids[0]], true)
	h.eq(Army.filter_individuals(army_state["army"], by_id,
		{"trash": "only"}).size(), 1, "E trash tab filter")
	h.check(Army.filter_individuals(army_state["army"], by_id,
		{}).size() == (army_state["army"] as Array).size() - 1,
		"E trash hidden by default")
	Army.set_trash(army_state["army"], [feed_uids[0]], false)
	# Formation: synergy line wood,wood -> fire receiver
	var formation := [
		{"monster_id": "young_dragon", "cell": [0, 0],
			"uids": Army.pick_squad_uids(army_state,
				"young_dragon", params).slice(0, 10)},
		{"monster_id": "goblin_blade", "cell": [1, 0],
			"uids": Army.pick_squad_uids(army_state,
				"goblin_blade", params).slice(0, 6)},
		{"monster_id": "goblin_spearman", "cell": [2, 0],
			"uids": Army.pick_squad_uids(army_state,
				"goblin_spearman", params).slice(0,
				int(Army.SQUAD_COUNT[str(by_id["goblin_spearman"]["tier"])]))},
	]
	var validation := Army.validate_formation(army_state, formation,
		by_id, params)
	h.check(validation["ok"], "E formation valid: "
		+ str(validation["errors"]))
	var synergy := Army.synergy_preview(formation, by_id)
	h.check(int(synergy["total_lines"]) >= 1,
		"E synergy line wood feeds fire")
	h.check(Army.formation_cost(formation, by_id) > 0.0,
		"E formation total cost")
	var saved_formation := Army.save_formation(army_state, formation,
		by_id, params)
	h.check(saved_formation["ok"], "E formation saved")
	var team := Army.formation_to_team(army_state, by_id, params)
	h.eq(team.size(), 3, "E formation to battle team")
	h.eq(int(team[0]["count"]), 9, "E squad count from individuals (1 sold)")
	# Formation errors: overlap, too many, missing, refuse
	var overlap := formation.duplicate(true)
	overlap[1]["cell"] = [0, 0]
	h.check(not Army.validate_formation(army_state, overlap,
		by_id, params)["ok"], "E formation overlap rejected")
	var missing := [{"monster_id": "young_dragon", "cell": [0, 0],
		"uids": [999999]}]
	h.check(not Army.validate_formation(army_state, missing,
		by_id, params)["ok"], "E missing individual cannot deploy")
	var refuser: Dictionary = army_state["army"][0]
	var old_loyalty := int(refuser["loyalty"])
	refuser["loyalty"] = 10
	h.check(not Army.validate_formation(army_state, formation,
		by_id, params)["ok"], "E low loyalty refuses deployment")
	refuser["loyalty"] = old_loyalty
	var too_many: Array = []
	for i in 11:
		too_many.append({"monster_id": "young_dragon",
			"cell": [i % 4, i / 4], "uids": [100 + i]})
	h.check(not Army.validate_formation(army_state, too_many,
		by_id, params)["ok"], "E formation max 10 squads")
	# Bulk enlist
	army_state["formation"] = []
	var enlisted := Army.bulk_enlist(army_state,
		["young_dragon", "goblin_blade"], by_id, params)
	h.check(enlisted["ok"] and (enlisted["added"] as Array).size() == 2,
		"E bulk enlist")
	# Battle result application
	var summaries := Army.apply_battle_result(army_state, true,
		params, rng)
	h.check(summaries.size() > 0, "E battle result applied to army")
	# Detail
	var detail := Army.detail(army_state["army"][0],
		by_id[str(army_state["army"][0]["monster_id"])], params)
	h.check(detail.has("skill_name") and detail.has("loyalty")
		and detail.has("stamina"), "E monster detail fields")

	# ---------- Banker hall ----------
	var banker_state := _state(100000)
	var matches := Banker.openable_matches(monsters, banker_state,
		params)
	h.eq(matches.size(), 4, "E banker openable matches")
	h.check(float(matches[0]["suggested_odds_a"]) > 1.0,
		"E banker suggested odds")
	var locked_run := Banker.open_and_run(banker_state, matches[0],
		0.10, 50, by_id, params, rng)
	h.check(not locked_run["ok"], "E banker locked without identity")
	Identity.evaluate(banker_state, by_id, params)
	h.check(Identity.is_unlocked(banker_state, "banker"),
		"E banker unlocked at 100k assets")
	var entry: Dictionary = matches[0]
	var risk := Banker.risk_preview(banker_state, entry, 0.10, 50,
		by_id, params)
	h.check(int(risk["expected_stakes"]) > 0, "E risk preview stakes")
	h.check(int(risk["worst_payout"]) >= int(risk["expected_stakes"]),
		"E risk preview worst payout")
	h.check(str(risk["blind_spot_hint"]).contains("看不見"),
		"E blind spot hint shown")
	var tuned := Banker.tuned_odds(entry, 0.0, params)
	var tuned_high := Banker.tuned_odds(entry, 0.20, params)
	h.check(float(tuned["odds_a"]) > float(tuned_high["odds_a"]),
		"E rake tuning moves odds")
	var bets := Banker.npc_bets(entry, 0.10, 50, params, rng)
	h.eq(bets.size(), Banker.npc_count(int(entry["tier"]), params),
		"E NPC bettors by tier")
	h.check(bets.all(func(b): return int(b["stake"]) <= 50),
		"E NPC stakes within single cap")
	# Manual settlement math
	var settle_state := _state(1000)
	var manual_bets := [
		{"npc": 0, "side": 0, "stake": 100, "odds": 2.0},
		{"npc": 1, "side": 1, "stake": 100, "odds": 2.0},
	]
	var manual := Banker.settle(settle_state, entry, 0.10, 100, 0,
		manual_bets, params)
	h.eq(int(manual["stakes"]), 200, "E banker stakes collected")
	h.eq(int(manual["payout"]), 200, "E banker payout winners")
	h.eq(int(manual["profit"]), 0, "E banker profit stakes-payout")
	h.eq(int(settle_state["gold"]), 1000, "E banker gold settled")
	var draw := Banker.settle(settle_state, entry, 0.10, 100, -1,
		manual_bets, params)
	h.eq(int(draw["payout"]), 200, "E banker draw refunds")
	# Full open: NPC bet + real battle + history
	var gold_pre := int(banker_state["gold"])
	var run_result := Banker.open_and_run(banker_state, entry, 0.10,
		50, by_id, params, rng, {
			"goblin_blade": by_id["goblin_blade"],
			"small_slime": by_id["small_slime"]})
	h.check(run_result["ok"], "E banker open and run: "
		+ str(run_result.get("error", "")))
	h.eq(int(banker_state["gold"]),
		gold_pre + int(run_result["profit"]),
		"E banker profit into gold")
	h.eq((banker_state["banker_history"] as Array).size(), 1,
		"E banker history recorded")
	h.eq(int(Banker.history_totals(banker_state)["profit"]),
		int(run_result["profit"]), "E banker history totals")
	h.eq(str(banker_state["own_match_id"]), "",
		"E own match cleared after settle")
	var over_cap := Banker.open_and_run(banker_state, matches[3],
		0.03, 999999, by_id, params, rng)
	h.check(not over_cap["ok"], "E banker cap enforced")

	# ---------- Town integration / save / sleep ----------
	h.eq(Flow.facility_tap("recruit")["action"], "open_recruit",
		"E recruit facility opens")
	h.eq(Flow.facility_tap("barracks")["action"], "open_barracks",
		"E barracks facility opens")
	h.eq(Flow.facility_tap("banker_hall")["action"], "open_banker",
		"E banker facility opens")
	h.eq(Flow.facility_tap("farm")["action"], "locked",
		"E farm still locked (Batch F)")
	var bar := Flow.top_bar_model(banker_state, by_id, params)
	h.eq(str(bar["title"]), "莊家", "E top bar banker title")
	h.check(int(bar["total_assets"]) >= int(bar["gold"]),
		"E top bar total assets")
	# Save roundtrip army/stars/loyalty/identity
	var save_path := "user://test_save_batch_e.json"
	army_state["army"][0]["stars"] = 3
	army_state["army"][0]["loyalty"] = 88
	Identity.evaluate(army_state, by_id, params)
	SaveGame.save_to(save_path, army_state)
	var loaded := SaveGame.load_from(save_path)
	h.check(loaded["ok"], "E save loads")
	h.eq((loaded["state"]["army"] as Array).size(),
		(army_state["army"] as Array).size(), "E save army kept")
	h.eq(int(loaded["state"]["army"][0]["stars"]), 3,
		"E save stars kept")
	h.eq(int(loaded["state"]["army"][0]["loyalty"]), 88,
		"E save loyalty kept")
	h.check(bool(loaded["state"]["unlocked"].get("banker", false)),
		"E save identity kept")
	h.check(int(loaded["state"]["total_assets"]) > int(loaded["state"]["gold"]),
		"E save total assets includes army")
	DirAccess.remove_absolute(save_path)
	# Sleep: ration settlement + ticket refresh
	var sleep_state := _state(100000)
	sleep_state["army"] = [Progression.new_individual(
		by_id["ancient_dragon"], 500, params, rng)]
	Identity.use_free_ticket(sleep_state, params)
	var slept := Flow.sleep(sleep_state, by_id, params, rng)
	h.check(slept.has("last_ration"), "E sleep ration settled")
	h.check(int(slept["gold"]) < 100000, "E sleep ration deducted")
	h.check(Identity.free_ticket_available(slept),
		"E sleep free ticket refreshed")
	h.eq(int(slept["day"]), int(sleep_state["day"]) + 1,
		"E sleep day advances")
