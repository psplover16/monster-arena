extends RefCounted
## Batch F: farm / fishing / mining / shop / bank-temple-insurance /
## action points + full-prototype end-to-end integration
## (SDD §16.5, §16.6, §16.8).
const MonsterData = preload("res://scripts/monster_data.gd")
const Balance = preload("res://scripts/balance.gd")
const Farm = preload("res://scripts/farm.gd")
const Fishing = preload("res://scripts/fishing.gd")
const Mining = preload("res://scripts/mining.gd")
const Shop = preload("res://scripts/shop.gd")
const BankTemple = preload("res://scripts/bank_temple.gd")
const ActionPoints = preload("res://scripts/action_points.gd")
const Negotiation = preload("res://scripts/negotiation.gd")
const Cards = preload("res://scripts/intervention_cards.gd")
const Army = preload("res://scripts/army.gd")
const Recruit = preload("res://scripts/recruit.gd")
const Progression = preload("res://scripts/progression.gd")
const Identity = preload("res://scripts/identity.gd")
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

	# ---------- Farm: land prices ----------
	var farm_state := _state(100000)
	Farm.ensure_farm(farm_state, params)
	h.eq((farm_state["farm"]["plots"] as Array).size(), 9,
		"F farm starts 3x3")
	h.eq(Farm.buyout_price(farm_state, params), 300,
		"F buyout base 300")
	h.eq(Farm.expansion_price(farm_state, params), 600,
		"F expansion base 600")
	var buyout_total := 0
	for i in 9:
		buyout_total += Farm.land_price("buyout", i, 1, params)
	h.check(absi(buyout_total - 5036) <= 2,
		"F buyout 9 plots ~5036 (actual %d)" % buyout_total)
	h.check(absi(Farm.land_price("expansion", 15, 1, params)
		- 4882) <= 2, "F expansion 16th plot ~4882")
	h.approx(Farm.time_mult(1, params), 1.0, 0.001,
		"F land time mult day1")
	h.approx(Farm.time_mult(31, params), 1.05, 0.001,
		"F land time mult +5% per 30d")
	h.approx(Farm.time_mult(9999, params), 2.0, 0.001,
		"F land time mult cap 2x")
	# Counts are separate: buyout does not raise expansion price.
	var bought := Farm.buyout_plot(farm_state, 0, params)
	h.check(bought["ok"], "F buyout plot ok")
	h.eq(Farm.expansion_price(farm_state, params), 600,
		"F buyout count separate from expansion")
	h.check(Farm.buyout_price(farm_state, params) > 300,
		"F next buyout +15%")
	var expanded := Farm.buy_expansion(farm_state, params)
	h.check(expanded["ok"], "F expansion ok")
	h.eq((farm_state["farm"]["plots"] as Array).size(), 10,
		"F expansion adds plot")
	for i in 15:
		Farm.buy_expansion(farm_state, params)
	h.eq((farm_state["farm"]["plots"] as Array).size(), 25,
		"F farm max 5x5")
	h.check(not Farm.buy_expansion(farm_state, params)["ok"],
		"F expansion beyond 5x5 refused")

	# ---------- Farm: calibration (no haggle 70% must lose) ----------
	var calib := Farm.calibration_report()
	for crop_id in ["vegetable", "rice", "wheat"]:
		h.check(float(calib[crop_id]["at_70"]) < 0.0,
			"F %s at 70%% share loses" % crop_id)
		h.approx(float(calib[crop_id]["at_50"]), 0.0, 0.001,
			"F %s at 50%% breaks even" % crop_id)
		h.check(float(calib[crop_id]["at_40"]) > 0.0,
			"F %s at 40%% profits" % crop_id)
	h.eq(int(Farm.CROPS["vegetable"]["seed"]), 10, "F veg seed 10")
	h.eq(int(Farm.CROPS["fruit_tree"]["max_harvests"]), 5,
		"F fruit tree 5 harvests")

	# ---------- Farm: tenant contract + haggle reuse ----------
	var tenant := _state(10000)
	Farm.ensure_farm(tenant, params)
	var plot1 := Farm.plot_by_id(tenant, 1)
	h.eq(Farm.asking_pct(plot1), 70, "F first asking 70")
	h.check(not Farm.can_plant(plot1), "F cannot plant before contract")
	var neg = Farm.start_negotiation(tenant, 1, params, _rng(7))
	h.check(neg != null, "F tenant negotiation starts")
	var offer: Dictionary = neg.offer(20)
	h.eq(str(offer["status"]), "accepted",
		"F tenant ask 20 accepted (module reuse)")
	var signed := Farm.sign_contract(tenant, 1,
		70 - int(offer["discount_points"]), params)
	h.check(signed["ok"], "F contract signed")
	h.eq(int(signed["share_pct"]), 50, "F haggled share 70->50")
	h.eq(int(signed["end_day"]), 31, "F contract 30 days")
	h.check(Farm.can_plant(Farm.plot_by_id(tenant, 1)),
		"F can plant under contract")
	# Failed haggle: asking remembered, locked 7 vacant days, -5.
	var tenant2 := _state(10000)
	Farm.ensure_farm(tenant2, params)
	tenant2["farm"]["plots"][2]["contract"]["asking_pct"] = 85
	Farm.negotiation_failed(tenant2, 2, params)
	h.check(not Farm.can_haggle(tenant2,
		Farm.plot_by_id(tenant2, 2)), "F failed haggle locks haggling")
	h.eq(Farm.asking_pct(Farm.plot_by_id(tenant2, 2)), 85,
		"F asking remembered after failure")
	tenant2["day"] = 8
	Farm.daily_update(tenant2, params, _rng(3))
	h.eq(Farm.asking_pct(Farm.plot_by_id(tenant2, 2)), 80,
		"F vacant 7 days asking -5")
	h.check(Farm.can_haggle(tenant2, Farm.plot_by_id(tenant2, 2)),
		"F haggling unlocks after vacant drop")
	# Renegotiation distribution 40/40/20, clamped 70-90.
	var flat := 0
	var up5 := 0
	var up10 := 0
	var dist_rng := _rng(99)
	for i in 10000:
		var asking := Farm.renegotiate_asking(75, params, dist_rng)
		if asking == 75: flat += 1
		elif asking == 80: up5 += 1
		elif asking == 85: up10 += 1
	h.check(absf(float(flat) / 10000.0 - 0.40) < 0.02,
		"F renegotiate flat 40%")
	h.check(absf(float(up5) / 10000.0 - 0.40) < 0.02,
		"F renegotiate +5 40%")
	h.check(absf(float(up10) / 10000.0 - 0.20) < 0.02,
		"F renegotiate +10 20%")
	h.check(Farm.renegotiate_asking(90, params, _rng(1)) <= 90,
		"F asking cap 90")
	# Contract expiry rolls a new asking.
	var tenant3 := _state(10000)
	Farm.ensure_farm(tenant3, params)
	Farm.rent_at_asking(tenant3, 0, params)
	tenant3["day"] = 31
	Farm.daily_update(tenant3, params, _rng(5))
	h.eq(str(Farm.plot_by_id(tenant3, 0)["contract"]["status"]),
		"vacant", "F contract expires after 30 days")
	h.check(Farm.asking_pct(Farm.plot_by_id(tenant3, 0)) >= 70,
		"F renegotiated asking >= 70")

	# ---------- Farm: crops, fertilizer, pests, rain, prices ----------
	var grower := _state(10000)
	Farm.ensure_farm(grower, params)
	Farm.buyout_plot(grower, 0, params)
	h.check(Farm.plant(grower, 0, "vegetable", params)["ok"],
		"F plant vegetable on owned land")
	h.check(not Farm.harvest(grower, 0, true, params)["ok"],
		"F harvest before mature refused")
	grower["weather"] = "rain"
	Farm.daily_update(grower, params, _rng(11))
	h.check(bool(Farm.plot_by_id(grower, 0)["crop"]["watered"]),
		"F rain auto-waters")
	grower["day"] = 2
	Farm.daily_update(grower, params, _rng(12))
	var harvested := Farm.harvest(grower, 0, false, params)
	h.check(harvested["ok"], "F vegetable ready in 2 days")
	h.eq(int(harvested["food_gained"]), 5,
		"F owned land keeps whole harvest")
	# Fertilizer +30%, pesticide, manual removal -10%.
	Farm.plant(grower, 0, "wheat", params)
	Farm.apply_fertilizer(grower, 0, params)
	h.eq(Farm.gross_yield(Farm.plot_by_id(grower, 0), params), 7,
		"F fertilizer +30% yield (6->7 floor)")
	grower["farm"]["plots"][0]["crop"]["pest"] = true
	h.check(Farm.gross_yield(Farm.plot_by_id(grower, 0), params) < 7,
		"F untreated pests cut yield")
	Farm.manual_remove_pest(grower, 0)
	h.eq(Farm.gross_yield(Farm.plot_by_id(grower, 0), params), 7,
		"F manual removal -10% (6*1.2=7.2 floor 7)")
	grower["farm"]["plots"][0]["crop"]["pest"] = true
	var gold_before := int(grower["gold"])
	Farm.apply_pesticide(grower, 0, params)
	h.eq(gold_before - int(grower["gold"]), 15,
		"F pesticide NPC price 15")
	h.check(not bool(Farm.plot_by_id(grower, 0)["crop"]["pest"]),
		"F pesticide clears pests at once")
	# Fruit tree: 7d mature, every 3d, 5 harvests then withers.
	var orchard := _state(10000)
	Farm.ensure_farm(orchard, params)
	Farm.buyout_plot(orchard, 0, params)
	Farm.plant(orchard, 0, "fruit_tree", params)
	orchard["weather"] = "rain"
	for d in 7:
		orchard["day"] = int(orchard["day"]) + 1
		Farm.daily_update(orchard, params, _rng(100 + d))
	h.check(Farm.crop_ready(Farm.plot_by_id(orchard, 0)),
		"F fruit tree matures in 7 days")
	var fruit_harvests := 0
	for round_no in 5:
		var fr := Farm.harvest(orchard, 0, true, params)
		if fr["ok"]:
			fruit_harvests += 1
		for d in 3:
			orchard["day"] = int(orchard["day"]) + 1
			Farm.daily_update(orchard, params, _rng(200 + round_no * 3 + d))
	h.eq(fruit_harvests, 5, "F fruit tree 5 harvests")
	h.check((Farm.plot_by_id(orchard, 0)["crop"] as Dictionary)
		.is_empty(), "F fruit tree withers after 5")
	# Buyback price float +-20% with arrows.
	var sheet := Farm.price_sheet(grower, params)
	for crop_id in Farm.CROPS:
		var base := float(Farm.CROPS[crop_id]["buyback"])
		var price := float(sheet[crop_id]["price"])
		h.check(price >= floor(base * 0.8) - 1.0
			and price <= ceil(base * 1.2) + 1.0,
			"F %s buyback within +-20%%" % crop_id)
		h.check(["↑", "↓", "→"].has(str(sheet[crop_id]["arrow"])),
			"F %s price arrow shown" % crop_id)

	# ---------- Fishing ----------
	h.eq(Fishing.COMMON_FISH.size(), 6, "F 6 common fish")
	h.eq(Fishing.RARE_FISH.size(), 4, "F 4 rare fish")
	var fisher := _state(10000)
	h.check(not Fishing.cast(fisher, "morning", false, params,
		rng)["ok"], "F cast without rod refused")
	Fishing.buy_rod(fisher, "basic")
	h.approx(Fishing.rare_rate(fisher, "morning", false, params),
		0.05, 0.001, "F basic rod rare 5%")
	h.approx(Fishing.rare_rate(fisher, "morning", true, params),
		0.10, 0.001, "F bait rare +5%")
	h.check(Fishing.rare_rate(fisher, "night", false, params)
		> Fishing.rare_rate(fisher, "morning", false, params),
		"F night fishing rare up")
	Fishing.buy_bait(fisher, 3, params)
	h.eq(Fishing.bait_count(fisher), 3, "F bait bought")
	var cast_result := Fishing.cast(fisher, "morning", true,
		params, _rng(42))
	h.check(cast_result["ok"], "F cast ok")
	h.eq(Fishing.bait_count(fisher), 2, "F bait consumed")
	h.eq(int(cast_result["uses_left"]), 49, "F rod use consumed")
	var missed := Fishing.resolve_tug(fisher, cast_result, -1.0)
	h.check(not bool(missed["caught"]), "F tug outside zone escapes")
	var cast2 := Fishing.cast(fisher, "morning", false, params,
		_rng(43))
	var caught := Fishing.resolve_tug(fisher, cast2,
		float(cast2["zone_center"]))
	h.check(bool(caught["caught"]), "F tug in zone catches")
	h.check(float(params["tug_zone_rare"])
		< float(params["tug_zone_common"]),
		"F rarer fish smaller tug zone")
	# Rod tiers + breakage.
	for rod_id in ["basic", "mid", "advanced"]:
		var s := _state(10000)
		Fishing.buy_rod(s, rod_id)
		h.eq(int(Fishing.rod(s)["uses_left"]),
			int(Fishing.RODS[rod_id]["uses"]),
			"F rod %s uses" % rod_id)
	var breaker := _state(10000)
	Fishing.buy_rod(breaker, "basic")
	breaker["fishing"]["rod"]["uses_left"] = 1
	var last_cast := Fishing.cast(breaker, "morning", false,
		params, _rng(1))
	h.check(bool(last_cast["rod_broke"]), "F rod breaks at 0 uses")
	h.check(Fishing.rod(breaker).is_empty(), "F broken rod gone")
	# Rare dismantle + common sell (common cannot feed loyalty).
	var dismantler := _state(0)
	dismantler["inventory"] = [
		{"type": "fish", "fish_id": "dragon_fish", "rare": true,
			"value": 150},
		{"type": "fish", "fish_id": "carp", "rare": false,
			"value": 10}]
	var dis := Fishing.dismantle(dismantler, "dragon_fish")
	h.check(dis["ok"], "F rare fish dismantles")
	h.eq(Fishing.material_count(dismantler), 1,
		"F fish material gained")
	h.check(not Fishing.dismantle(dismantler, "carp")["ok"],
		"F common fish cannot dismantle")
	var sold_fish := Fishing.sell_all_common(dismantler)
	h.eq(int(sold_fish["gold_gained"]), 10, "F common fish sells")

	# ---------- Mining ----------
	h.eq(Mining.MINERALS.size(), 7, "F 7 minerals")
	for mineral_id in Mining.MINERALS:
		h.check(Cards.ATTRS.has(str(
			Mining.MINERALS[mineral_id]["attr"])),
			"F mineral %s maps to card attr" % mineral_id)
	var miner := _state(100000)
	Mining.buy_pick(miner, "basic")
	Mining.buy_slab(miner, "normal", 3)
	h.eq(Mining.slab_count(miner), 3, "F slabs bought")
	var started := Mining.start_slab(miner, "normal", "morning",
		params, _rng(21))
	h.check(started["ok"], "F slab knocking starts")
	h.check(not Mining.start_slab(miner, "normal", "morning",
		params, _rng(22))["ok"], "F one slab at a time (one sitting)")
	var hit_result := {}
	for i in 5:
		hit_result = Mining.hit_slab(miner, params, _rng(30 + i))
		if bool(hit_result.get("done", false)):
			break
	h.check(bool(hit_result.get("done", false)),
		"F slab finished in one sitting")
	h.check(Mining.mineral_count(miner,
		str(hit_result["mineral_id"]),
		str(hit_result["quality"])) >= 1, "F mineral collected")
	# Crack downgrades, never destroys.
	h.eq(Mining.downgrade("special"), "high", "F crack special->high")
	h.eq(Mining.downgrade("low"), "low", "F crack low stays low")
	var cracker := _state(100000)
	Mining.buy_pick(cracker, "advanced")
	Mining.buy_slab(cracker, "special", 1)
	Mining.start_slab(cracker, "special", "morning", params, _rng(8))
	cracker["mining"]["session"]["quality"] = "special"
	var crack_params := params.duplicate(true)
	crack_params["slab_crack_chance"] = [1.0, 1.0, 1.0, 1.0]
	Mining.hit_slab(cracker, crack_params, _rng(9))
	var cracked := Mining.hit_slab(cracker, crack_params, _rng(10))
	h.check(bool(cracked["cracked"]), "F inner layer cracks")
	h.eq(str(cracked["quality"]), "high",
		"F cracked mineral downgrades one step")
	# Abandon forfeits.
	var quitter := _state(100000)
	Mining.buy_pick(quitter, "basic")
	Mining.buy_slab(quitter, "normal", 1)
	Mining.start_slab(quitter, "normal", "morning", params, _rng(4))
	h.check(bool(Mining.abandon_session(quitter)["forfeited"]),
		"F leaving mid-slab forfeits")
	# Synthesis: 3 same -> card tier by quality.
	var smith := _state(0)
	for i in 3:
		smith["inventory"].append({"type": "mineral",
			"mineral_id": "ruby", "quality": "high", "value": 120})
	var synth := Mining.synthesize_card(smith, "ruby", "high", params)
	h.check(synth["ok"], "F 3 minerals synthesize")
	h.eq(str(synth["card_id"]), "attack_strong",
		"F high ruby -> strong attack card")
	h.check(not Mining.synthesize_card(smith, "ruby", "high",
		params)["ok"], "F synthesis consumes minerals")
	# Special card: special mineral + rare fish material.
	smith["inventory"].append({"type": "mineral",
		"mineral_id": "diamond", "quality": "special", "value": 300})
	smith["inventory"].append({"type": "fish_material",
		"material_id": "fish_material_goldfish_king", "value": 80})
	var special := Mining.synthesize_special(smith, "diamond",
		"fish_material_goldfish_king", "", params)
	h.check(special["ok"], "F special card synthesis")
	h.eq(str(special["card_id"]), "special_heal",
		"F fish material decides special kind")
	# Dice card: 5 distinct special minerals + 3 fish materials.
	var dice_state := _state(0)
	for mineral_id in ["ruby", "citrine", "diamond", "emerald",
			"sapphire"]:
		dice_state["inventory"].append({"type": "mineral",
			"mineral_id": mineral_id, "quality": "special",
			"value": 300})
	for i in 3:
		dice_state["inventory"].append({"type": "fish_material",
			"material_id": "fish_material_dragon_fish",
			"value": 150})
	var dice := Mining.synthesize_dice(dice_state,
		["ruby", "citrine", "diamond", "emerald", "sapphire"],
		["fish_material_dragon_fish", "fish_material_dragon_fish",
			"fish_material_dragon_fish"], params)
	h.check(dice["ok"], "F dice card NPC synthesis")
	h.eq(Cards.count_owned(dice_state["inventory"], "dice_card"), 1,
		"F dice card in inventory")
	h.check(not Mining.synthesize_dice(dice_state,
		["ruby", "ruby", "ruby", "ruby", "ruby"],
		["", "", ""], params)["ok"],
		"F dice needs 5 distinct minerals")

	# ---------- Shop ----------
	var shopper := _state(100000)
	h.eq(Shop.CATEGORIES.size(), 4, "F shop 4 category tabs")
	h.eq(Shop.catalog(shopper, params, "cards").size(), 28,
		"F shop sells all 28 cards")
	var food_catalog := Shop.catalog(shopper, params, "food")
	var food_prices := {}
	for entry in food_catalog:
		food_prices[str(entry["key"])] = int(entry["price"])
	h.eq(int(food_prices["food:dry_food"]), 15, "F dry food 15")
	h.eq(int(food_prices["food:onigiri"]), 25, "F onigiri 25")
	h.eq(int(food_prices["food:candied"]), 40, "F candied 40")
	h.eq(int(food_prices["ration"]), 5, "F ration 5")
	h.eq(int(food_prices["fertilizer"]), 10, "F fertilizer 10")
	h.eq(int(food_prices["pesticide"]), 10, "F pesticide 10")
	h.eq(int(food_prices["bait"]), 5, "F bait 5 in shop")
	h.check(Shop.catalog(shopper, params, "materials").size() >= 28,
		"F materials tab stocked")
	# Haggle: success discount, failure refuses this action point.
	var haggled := Shop.buy(shopper, "food:candied", 1, 20, params)
	h.eq(int(haggled["paid"]), 32, "F shop haggle 20% off")
	Shop.mark_haggle_failed(shopper)
	h.check(not Shop.can_trade(shopper),
		"F haggle failure refuses trade this point")
	h.check(not Shop.buy(shopper, "ration", 1, 0, params)["ok"],
		"F refused shop cannot buy")
	shopper["period"] = "noon"
	h.check(Shop.can_trade(shopper),
		"F next action point can trade again")
	h.eq(Negotiation.discount_cap("shop", params), 30,
		"F shop haggle cap 30")
	# Revive listings: rates over many days, qty 1, today only.
	var listing_counts := {"normal": 0, "elite": 0, "boss": 0,
		"hourglass": 0}
	for day in range(1, 4001):
		var s := _state(0)
		s["day"] = day
		s["day_seed"] = 777
		for listing in Shop.revive_listings(s, params):
			if str(listing["kind"]) == "hourglass":
				listing_counts["hourglass"] += 1
			else:
				listing_counts[str(listing["tier"])] += 1
			if day == 1:
				h.eq(int(listing["qty"]), 1,
					"F revive listing qty 1")
	h.check(absf(float(listing_counts["normal"]) / 4000.0 - 0.10)
		< 0.02, "F revive normal listing 10%")
	h.check(absf(float(listing_counts["elite"]) / 4000.0 - 0.05)
		< 0.015, "F revive elite listing 5%")
	h.check(absf(float(listing_counts["boss"]) / 4000.0 - 0.02)
		< 0.01, "F revive boss listing 2%")
	# Inventory rows: category/sort/filter/frequent/trash.
	var inv_state := _state(0)
	inv_state["inventory"] = [
		{"type": "food", "food": "dry_food", "value": 15},
		{"type": "food", "food": "dry_food", "value": 15},
		{"type": "card", "card_id": "attack_weak", "value": 300},
		{"type": "mineral", "mineral_id": "ruby",
			"quality": "low", "value": 20},
		{"type": "hourglass", "value": 180, "trash": true}]
	var rows := Shop.inventory_rows(inv_state, params)
	h.eq(rows.size(), 3, "F inventory groups, trash hidden")
	h.eq(str(rows[0]["category"]), "cards",
		"F inventory sorted by category first")
	var food_rows := Shop.inventory_rows(inv_state, params,
		{"category": "food"})
	h.eq(food_rows.size(), 1, "F inventory category filter")
	h.eq(int(food_rows[0]["count"]), 2, "F inventory counts stack")
	Shop.set_item_flag(inv_state, str(food_rows[0]["key"]),
		"frequent", true)
	h.eq(Shop.inventory_rows(inv_state, params,
		{"zone": "frequent"}).size(), 1, "F frequent zone")
	h.eq(Shop.inventory_rows(inv_state, params,
		{"zone": "infrequent"}).size(), 2, "F infrequent zone")
	h.eq(Shop.inventory_rows(inv_state, params,
		{"trash": "only"}).size(), 1, "F inventory trash zone")
	var by_value := Shop.inventory_rows(inv_state, params, {},
		["value"])
	h.check(int(by_value[0]["value"]) >= int(by_value[1]["value"]),
		"F inventory sort by value")
	# Food loyalty through shop items.
	var feeder := _state(1000)
	var ind := Progression.new_individual(by_id["small_slime"], 1,
		params, rng, {"revealed": true})
	feeder["army"] = [ind]
	Shop.buy(feeder, "food:candied", 1, 0, params)
	var fed := Shop.use_food(feeder, 1, "candied")
	h.eq(int(fed["gain"]), 3, "F candied loyalty +3")
	# Ration stock eaten on sleep instead of gold.
	var ration_state := _state(0)
	ration_state["army"] = [Progression.new_individual(
		by_id["small_slime"], 2, params, rng)]
	ration_state["inventory"] = [{"type": "ration", "value": 5}]
	var ration_result := Progression.settle_rations(ration_state,
		by_id, params, rng)
	h.eq(int(ration_result["rations_used"]), 1,
		"F stocked ration eaten on sleep")
	h.eq(int(ration_result["paid"]), 0, "F ration stock saves gold")

	# ---------- Bank ----------
	var borrower := _state(10000)
	h.eq(BankTemple.loan_limit(borrower, by_id, params), 5000,
		"F loan limit 50% assets")
	h.check(not BankTemple.borrow(borrower, 5001, by_id,
		params)["ok"], "F borrow over limit refused")
	var loan_result := BankTemple.borrow(borrower, 5000, by_id, params)
	h.check(loan_result["ok"], "F borrow ok")
	h.eq(int(borrower["gold"]), 15000, "F loan into gold")
	h.check(not BankTemple.borrow(borrower, 100, by_id,
		params)["ok"], "F second loan refused")
	borrower["day"] = 2
	var interest := BankTemple.daily_update(borrower, by_id, params)
	h.eq(int(interest["interest"]), 50, "F loan interest 1%/day")
	var repaid := BankTemple.repay(borrower, 5050)
	h.check(bool(repaid["cleared"]), "F repay clears loan")
	# Collection: 2%/day, badge, no new loans, liquidation order.
	var debtor := _state(10000)
	BankTemple.borrow(debtor, 5000, by_id, params)
	debtor["day"] = 9  # age 8: collection
	var status := BankTemple.loan_status(debtor, params)
	h.eq(str(status["phase"]), "collection", "F collection after 7d")
	h.approx(float(status["rate"]), 0.02, 0.001,
		"F collection rate 2%")
	var badge := BankTemple.collection_badge(debtor, params)
	h.check(bool(badge["show"])
		and str(badge["text"]).contains("催收"),
		"F collection badge shows")
	debtor["day"] = 11
	h.check(bool(BankTemple.collection_badge(debtor,
		params)["flashing"]), "F badge flashes last day")
	# Liquidation order preview.
	var liquid := _state(0)
	liquid["inventory"] = [{"type": "card",
		"card_id": "attack_weak", "value": 300}]
	var weak_ind := Progression.new_individual(
		by_id["small_slime"], 10, params, rng)
	var boss_ind := Progression.new_individual(
		by_id["ancient_dragon"], 11, params, rng)
	var elite_ind := Progression.new_individual(
		by_id["dragon_knight"], 12, params, rng)
	liquid["army"] = [boss_ind, elite_ind, weak_ind]
	liquid["formation"] = [
		{"monster_id": "ancient_dragon", "cell": [0, 0],
			"uids": [11]},
		{"monster_id": "dragon_knight", "cell": [2, 0],
			"uids": [12]}]
	var preview := BankTemple.liquidation_preview(liquid, by_id,
		params)
	h.eq(str(preview[0]["kind"]), "item",
		"F liquidation sells items first")
	h.eq(int(preview[1]["uid"]), 10,
		"F liquidation unformed before formed")
	h.eq(int(preview[preview.size() - 1]["uid"]), 11,
		"F liquidation boss last")
	# Liquidation only sells enough; bankruptcy keeps unlocks.
	var short := _state(0)
	short["unlocked"] = {"army": true, "banker": true}
	short["bank"] = {"loan": {"principal": 999999,
		"balance": 999999, "borrow_day": 1}, "bankrupt_count": 0}
	short["army"] = [Progression.new_individual(
		by_id["small_slime"], 20, params, rng)]
	var bankrupt := BankTemple.liquidate(short, by_id, params)
	h.check(bool(bankrupt["bankrupt"]), "F bankruptcy when short")
	h.eq(int(short["gold"]), 0, "F bankruptcy gold zero")
	h.check(bool(short["unlocked"]["banker"]),
		"F bankruptcy keeps unlocks")
	h.eq(Identity.total_assets(short, by_id, params), 0,
		"F bankruptcy assets zero (beggar level, unlocks kept)")

	# ---------- Temple + insurance ----------
	var temple_state := _state(100000)
	var hero := Progression.new_individual(by_id["dragon_knight"],
		30, params, rng, {"revealed": true, "stars": 3})
	hero["loyalty"] = 77
	temple_state["army"] = [hero]
	var insurance := BankTemple.buy_insurance(temple_state, 30,
		"full", 1.0, by_id, params)
	h.check(insurance["ok"], "F full insurance bought")
	var hero_value := Army.individual_value(hero,
		by_id["dragon_knight"], params)
	h.eq(int(insurance["premium"]),
		int(round(float(hero_value) * 0.15)),
		"F full premium 15% value")
	var partial_premium := BankTemple.premium(hero,
		by_id["dragon_knight"], "partial", 1.0, params)
	h.eq(partial_premium, int(round(float(hero_value) * 0.08)),
		"F partial premium 8% value")
	h.check(BankTemple.premium(hero, by_id["dragon_knight"],
		"full", 1.5, params) > int(insurance["premium"]),
		"F stronger opponent higher premium")
	temple_state["army"] = []
	var death := BankTemple.register_death(temple_state, hero,
		by_id["dragon_knight"], params)
	h.eq(int(death["insurance_payout"]), hero_value,
		"F full insurance pays 100%")
	var dead_entry := BankTemple.find_dead(temple_state, 30)
	h.check(not dead_entry.is_empty(), "F dead enters temple")
	h.eq(BankTemple.dead_list(temple_state, "trash").size(), 1,
		"F temple trash zone default")
	BankTemple.toggle_important(temple_state, 30)
	h.eq(BankTemple.dead_list(temple_state, "important").size(), 1,
		"F temple important zone")
	var fee := BankTemple.revive_fee(dead_entry, params)
	h.eq(fee, int(round(float(int(dead_entry["recruit_price"]))
		* 1.10)), "F revive fee 3 stars = 110% recruit price")
	var delay_cap := BankTemple.delay_fee_cumulative(dead_entry, 7,
		params)
	h.eq(delay_cap, int(round(float(fee) * 0.50)),
		"F delay fee cap 50% at 7 days")
	h.check(BankTemple.delay_fee_cumulative(dead_entry, 3, params)
		< BankTemple.delay_fee_cumulative(dead_entry, 5, params),
		"F delay fee grows daily")
	temple_state["day"] = 4
	var cost := BankTemple.revive_cost(temple_state, dead_entry,
		params)
	h.check(int(cost["delay_fee"]) > 0, "F delay fee accrues")
	var revived := BankTemple.revive(temple_state, 30, params)
	h.check(revived["ok"], "F revive ok")
	h.eq(int(revived["stars"]), 3, "F revive keeps stars")
	h.eq(int(revived["loyalty"]), 77, "F revive keeps loyalty")
	# Hourglass + expiry + important prompt.
	var ghost_state := _state(10000)
	var ghost := Progression.new_individual(by_id["small_slime"],
		40, params, rng)
	BankTemple.register_death(ghost_state, ghost,
		by_id["small_slime"], params)
	ghost_state["inventory"] = [{"type": "hourglass", "value": 180}]
	var before_expiry := int(BankTemple.find_dead(
		ghost_state, 40)["expires_day"])
	BankTemple.use_hourglass(ghost_state, 40, params)
	h.eq(int(BankTemple.find_dead(ghost_state, 40)["expires_day"]),
		before_expiry + 3, "F hourglass +3 days")
	BankTemple.toggle_important(ghost_state, 40)
	ghost_state["day"] = before_expiry + 2
	h.eq(BankTemple.expiring_important(ghost_state).size(), 1,
		"F important expiring prompts")
	ghost_state["day"] = before_expiry + 4
	var expired := BankTemple.temple_daily_update(ghost_state)
	h.eq((expired["expired_uids"] as Array).size(), 1,
		"F temple countdown expiry removes")

	# ---------- Action points ----------
	var actor := _state(1000)
	ActionPoints.ensure(actor, params)
	h.eq(ActionPoints.points(actor), 7, "F 7 action points")
	h.eq(ActionPoints.period(actor), "dawn", "F day starts dawn")
	var periods_seen: Array = []
	for facility in ["farm", "shop", "bank", "recruit",
			"barracks", "temple", "arena"]:
		var spent := ActionPoints.spend(actor, facility, params)
		h.check(spent["ok"], "F spend point %s" % facility)
		periods_seen.append(str(spent["period"]))
	h.eq(ActionPoints.points(actor), 0, "F points spent")
	h.eq(ActionPoints.period(actor), "midnight",
		"F 7 spends reach midnight")
	h.check(not ActionPoints.spend(actor, "arena", params)["ok"],
		"F no points cannot act")
	h.check(bool(ActionPoints.sleep_status(actor)["exhausted"]),
		"F sleep lit when exhausted")
	ActionPoints.refill(actor, params)
	h.eq(ActionPoints.points(actor), 7, "F sleep refills points")
	h.check(bool(ActionPoints.sleep_status(actor)["needs_confirm"]),
		"F early sleep needs confirm")
	# Opening hours: farm/recruit/shop/bank closed at night.
	for facility in ["farm", "recruit", "shop", "bank"]:
		h.check(not ActionPoints.is_open(facility, "night"),
			"F %s closed at night" % facility)
		h.check(ActionPoints.is_open(facility, "dusk"),
			"F %s open at dusk" % facility)
	for facility in ["arena", "temple", "barracks", "fishing",
			"mine"]:
		h.check(ActionPoints.is_open(facility, "midnight"),
			"F %s open all day" % facility)
	var night_actor := _state(1000)
	night_actor["period"] = "night"
	night_actor["action_points"] = 1
	h.check(not ActionPoints.can_enter(night_actor, "farm",
		params)["ok"], "F farm entry refused at night")
	h.check(ActionPoints.can_enter(night_actor, "fishing",
		params)["ok"], "F night fishing allowed")

	# ---------- Town integration ----------
	for facility in ["arena", "banker_hall", "bank", "temple",
			"shop", "barracks", "farm", "fishing", "mine",
			"recruit"]:
		h.check(str(Flow.facility_tap(facility)["action"])
			.begins_with("open_"),
			"F facility connected %s" % facility)
	for zone in Flow.town_zones():
		for fac in Flow.facilities_in(zone):
			h.check(bool(fac["open"]),
				"F town facility open %s" % str(fac["id"]))

	# ---------- End-to-end: new game -> bet -> recruit -> army ->
	# work -> shop -> bank -> sleep several days ----------
	var game := _state(1000)
	ActionPoints.ensure(game, params)
	# Bet one match (arena costs 1 point).
	h.check(ActionPoints.spend(game, "arena", params)["ok"],
		"F e2e arena point")
	var match_result := Flow.run_match(game, monsters, params,
		424242, "normal", 1)
	h.check(match_result["ok"], "F e2e bet match settles")
	game = match_result["state"]
	game["gold"] = maxi(int(game["gold"]), 20000)
	Identity.evaluate(game, by_id, params)
	# Recruit + form an army.
	h.check(ActionPoints.spend(game, "recruit", params)["ok"],
		"F e2e recruit point")
	var market := Recruit.market_for_day(monsters, game, params)
	var cart := {}
	Recruit.cart_add(cart, market,
		str(market["normal"][0]["monster_id"]), 10)
	var checkout := Recruit.checkout_cart(game, cart, 20, by_id,
		params, rng)
	h.check(checkout["ok"], "F e2e recruit checkout")
	h.check(ActionPoints.spend(game, "barracks", params)["ok"],
		"F e2e barracks point")
	var enlisted := Army.bulk_enlist(game,
		[str(game["army"][0]["monster_id"])], by_id, params)
	h.check((enlisted.get("added", []) as Array).size() >= 1,
		"F e2e army enlist runs")
	# Work: farm contract + plant, fishing, mining.
	h.check(ActionPoints.spend(game, "farm", params)["ok"],
		"F e2e farm point")
	Farm.ensure_farm(game, params)
	var farm_neg = Farm.start_negotiation(game, 0, params, _rng(6))
	var farm_offer: Dictionary = farm_neg.offer(20)
	Farm.sign_contract(game, 0,
		70 - int(farm_offer["discount_points"]), params)
	h.check(Farm.plant(game, 0, "vegetable", params)["ok"],
		"F e2e plant under haggled contract")
	h.check(ActionPoints.spend(game, "fishing", params)["ok"],
		"F e2e fishing point")
	Fishing.buy_rod(game, "basic")
	Fishing.buy_bait(game, 5, params)
	var fish_result := Fishing.auto_fish(game,
		ActionPoints.period(game), true, params, _rng(77))
	h.check(bool(fish_result.get("caught", false)),
		"F e2e fish caught")
	h.check(ActionPoints.spend(game, "mine", params)["ok"],
		"F e2e mine point")
	Mining.buy_pick(game, "basic")
	Mining.buy_slab(game, "normal", 2)
	Mining.start_slab(game, "normal", ActionPoints.period(game),
		params, _rng(78))
	for i in 5:
		var hit := Mining.hit_slab(game, params, _rng(80 + i))
		if bool(hit.get("done", false)):
			break
	h.check((game["inventory"] as Array).any(
		func(item): return str(item.get("type", "")) == "mineral"),
		"F e2e mineral mined")
	# Shop + bank on later days (points refill on sleep).
	game = Flow.sleep(game, by_id, params, rng)
	h.eq(ActionPoints.points(game), 7, "F e2e sleep refills")
	h.check(ActionPoints.spend(game, "shop", params)["ok"],
		"F e2e shop point")
	h.check(Shop.buy(game, "ration", 10, 0, params)["ok"],
		"F e2e shop ration")
	h.check(Shop.buy(game, "food:onigiri", 2, 10, params)["ok"],
		"F e2e shop food haggled")
	h.check(ActionPoints.spend(game, "bank", params)["ok"],
		"F e2e bank point")
	var e2e_loan := BankTemple.borrow(game, 1000, by_id, params)
	h.check(e2e_loan["ok"], "F e2e bank loan")
	# Sleep several days: crop matures, interest accrues, no crash,
	# gold never negative, save roundtrip keeps everything.
	for d in 5:
		game = Flow.sleep(game, by_id, params, rng)
		h.check(int(game["gold"]) >= 0,
			"F e2e gold non-negative day %d" % int(game["day"]))
	h.check(Farm.crop_ready(Farm.plot_by_id(game, 0)),
		"F e2e crop matured over sleeps")
	var e2e_harvest := Farm.harvest(game, 0, true, params)
	h.check(e2e_harvest["ok"], "F e2e harvest sells")
	h.check(not BankTemple.loan(game).is_empty(),
		"F e2e loan survives sleeps with interest")
	var save_path := "user://test_save_batch_f.json"
	SaveGame.save_to(save_path, game)
	var loaded := SaveGame.load_from(save_path)
	h.check(loaded["ok"], "F e2e save loads")
	var loaded_state: Dictionary = loaded["state"]
	h.eq((loaded_state["farm"]["plots"] as Array).size(), 9,
		"F save keeps farm")
	h.check(not (loaded_state["bank"]["loan"] as Dictionary)
		.is_empty(), "F save keeps loan")
	h.check((loaded_state["army"] as Array).size() > 0,
		"F save keeps army")
	h.eq(int(loaded_state["action_points"]),
		int(game["action_points"]), "F save keeps action points")
	DirAccess.remove_absolute(save_path)
	# Old save migration: missing Batch F fields load cleanly.
	var old_state := {"version": 1, "gold": 500, "day": 3,
		"inventory": [], "army": []}
	SaveGame.save_to(save_path, old_state)
	var migrated := SaveGame.load_from(save_path)
	h.check(migrated["ok"], "F old save migrates")
	Farm.ensure_farm(migrated["state"], params)
	BankTemple.ensure(migrated["state"])
	h.eq((migrated["state"]["farm"]["plots"] as Array).size(), 9,
		"F migrated farm initialised")
	DirAccess.remove_absolute(save_path)
