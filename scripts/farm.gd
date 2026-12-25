extends RefCounted
## Farm work economy (SDD §16.5, Batch F). Start with a 3x3 tenant
## farm, expand to at most 5x5. Land price = base (buyout 300 /
## expansion 600) x 1.15^count (buyout and expansion counts are
## separate; buying out all 9 start plots totals ~5036) x time
## multiplier (+5% per 30 days, cap 2x). Tenant contract: 30 days,
## landlord asking share 70-90%; haggling reuses the negotiation
## module (reduction points off the asking share). Renegotiation
## asking: 40% flat / 40% +5 / 20% +10 (cap 90, floor 70); a plot
## vacant 7 days drops the asking 5 points and unlocks haggling
## again; a failed haggle is remembered (rent at asking or wait).
## Bought-out land keeps the whole harvest.
## Crops (calibrated): vegetable seed10 yield5 buyback4 in 2d,
## rice 15/5/6, wheat 15/6/5 in 3-4d, fruit tree 30, harvest 4 at
## buyback10, mature 7d then every 3d, 5 harvests then withers.
## Calibration: at 70% share the tenant always loses, 50% breaks
## even, 40% profits (vegetable/rice/wheat exact; fruit tree is a
## long-cycle exception, see calibration_report). Fertilizer +30%
## yield, pesticide clears pests at once, manual removal -10%,
## rain auto-waters, untreated pests cut yield. Buyback prices
## float +-20% daily with up/down arrows. In-facility actions are
## free; growth advances on sleep.
const Negotiation = preload("res://scripts/negotiation.gd")

const CROPS := {
	"vegetable": {"name": "蔬菜", "seed": 10, "yield_qty": 5,
		"buyback": 4, "days": 2, "food": "vegetable", "loyalty": 2},
	"rice": {"name": "稻米", "seed": 15, "yield_qty": 5,
		"buyback": 6, "days": 3, "food": "rice", "loyalty": 3},
	"wheat": {"name": "小麥", "seed": 15, "yield_qty": 6,
		"buyback": 5, "days": 4, "food": "wheat", "loyalty": 3},
	"fruit_tree": {"name": "果樹", "seed": 30, "yield_qty": 4,
		"buyback": 10, "days": 7, "food": "fruit", "loyalty": 5,
		"harvest_interval": 3, "max_harvests": 5},
}

static func ensure_farm(state: Dictionary,
		params: Dictionary = {}) -> Dictionary:
	var farm: Dictionary = state.get("farm", {})
	if typeof(farm.get("plots")) != TYPE_ARRAY \
			or (farm["plots"] as Array).is_empty():
		var plots: Array = []
		for i in int(params.get("farm_start_plots", 9)):
			plots.append(_new_plot(i, int(state.get("day", 1))))
		farm = {"plots": plots, "buyout_count": 0,
			"expansion_count": 0, "prices": {}, "price_day": -1}
		state["farm"] = farm
	return farm

static func _new_plot(plot_id: int, day: int) -> Dictionary:
	return {"id": plot_id, "owned": false,
		"contract": {"status": "vacant", "asking_pct": 70,
			"share_pct": 0, "start_day": 0, "end_day": 0,
			"vacant_since": day, "haggle_locked_until": 0,
			"dropped_this_vacancy": false},
		"crop": {}}

static func plot_by_id(state: Dictionary, plot_id: int) -> Dictionary:
	var farm := ensure_farm(state)
	for plot in farm["plots"]:
		if int(plot["id"]) == plot_id:
			return plot
	return {}

# ---------- land prices ----------
static func time_mult(day: int, params: Dictionary) -> float:
	var steps := int(floor(float(maxi(0, day - 1))
		/ float(params.get("land_time_step_days", 30))))
	return minf(1.0 + float(params.get("land_time_step", 0.05))
		* float(steps), float(params.get("land_time_cap", 2.0)))

static func land_price(kind: String, count_done: int, day: int,
		params: Dictionary) -> int:
	var base := float(params.get("land_buyout_base", 300)) \
		if kind == "buyout" \
		else float(params.get("land_expansion_base", 600))
	var mult := pow(1.0 + float(params.get("land_count_step", 0.15)),
		float(count_done)) * time_mult(day, params)
	return int(round(base * mult))

static func buyout_price(state: Dictionary,
		params: Dictionary) -> int:
	var farm := ensure_farm(state, params)
	return land_price("buyout", int(farm["buyout_count"]),
		int(state.get("day", 1)), params)

static func expansion_price(state: Dictionary,
		params: Dictionary) -> int:
	var farm := ensure_farm(state, params)
	return land_price("expansion", int(farm["expansion_count"]),
		int(state.get("day", 1)), params)

static func buy_expansion(state: Dictionary,
		params: Dictionary) -> Dictionary:
	var farm := ensure_farm(state, params)
	if (farm["plots"] as Array).size() \
			>= int(params.get("farm_max_plots", 25)):
		return {"ok": false, "error": "已達5x5上限"}
	var price := expansion_price(state, params)
	if int(state.get("gold", 0)) < price:
		return {"ok": false, "error": "金幣不足", "price": price}
	state["gold"] = int(state["gold"]) - price
	farm["expansion_count"] = int(farm["expansion_count"]) + 1
	var plot := _new_plot((farm["plots"] as Array).size(),
		int(state.get("day", 1)))
	(farm["plots"] as Array).append(plot)
	return {"ok": true, "price": price, "plot_id": int(plot["id"]),
		"plots": (farm["plots"] as Array).size()}

static func buyout_plot(state: Dictionary, plot_id: int,
		params: Dictionary) -> Dictionary:
	var farm := ensure_farm(state, params)
	var plot := plot_by_id(state, plot_id)
	if plot.is_empty():
		return {"ok": false, "error": "no plot"}
	if bool(plot["owned"]):
		return {"ok": false, "error": "已買斷"}
	var price := buyout_price(state, params)
	if int(state.get("gold", 0)) < price:
		return {"ok": false, "error": "金幣不足", "price": price}
	state["gold"] = int(state["gold"]) - price
	farm["buyout_count"] = int(farm["buyout_count"]) + 1
	plot["owned"] = true
	plot["contract"] = {"status": "owned", "asking_pct": 0,
		"share_pct": 0, "start_day": 0, "end_day": 0,
		"vacant_since": 0, "haggle_locked_until": 0,
		"dropped_this_vacancy": false}
	return {"ok": true, "price": price, "plot_id": plot_id}

# ---------- tenant contract ----------
static func asking_pct(plot: Dictionary) -> int:
	return int(plot.get("contract", {}).get("asking_pct", 70))

static func share_pct(plot: Dictionary) -> int:
	if bool(plot.get("owned", false)):
		return 0
	return int(plot.get("contract", {}).get("share_pct", 0))

static func can_haggle(state: Dictionary, plot: Dictionary) -> bool:
	if bool(plot.get("owned", false)):
		return false
	var contract: Dictionary = plot.get("contract", {})
	if str(contract.get("status", "")) == "active":
		return false
	return int(state.get("day", 1)) \
		>= int(contract.get("haggle_locked_until", 0))

## Start haggling the landlord share down from the asking price.
## Reuses the negotiation module: reduction points = share points.
static func start_negotiation(state: Dictionary, plot_id: int,
		params: Dictionary, rng: RandomNumberGenerator):
	var plot := plot_by_id(state, plot_id)
	if plot.is_empty() or not can_haggle(state, plot):
		return null
	return Negotiation.new("tenant", 100, params, rng)

static func sign_contract(state: Dictionary, plot_id: int,
		deal_share_pct: int, params: Dictionary) -> Dictionary:
	var plot := plot_by_id(state, plot_id)
	if plot.is_empty() or bool(plot["owned"]):
		return {"ok": false, "error": "no tenant plot"}
	var contract: Dictionary = plot["contract"]
	if str(contract["status"]) == "active":
		return {"ok": false, "error": "合約進行中"}
	var day := int(state.get("day", 1))
	contract["status"] = "active"
	contract["share_pct"] = clampi(deal_share_pct, 0, 100)
	contract["start_day"] = day
	contract["end_day"] = day + int(params.get("contract_days", 30))
	contract["haggle_locked_until"] = 0
	return {"ok": true, "share_pct": int(contract["share_pct"]),
		"end_day": int(contract["end_day"])}

static func rent_at_asking(state: Dictionary, plot_id: int,
		params: Dictionary) -> Dictionary:
	var plot := plot_by_id(state, plot_id)
	if plot.is_empty():
		return {"ok": false, "error": "no plot"}
	return sign_contract(state, plot_id, asking_pct(plot), params)

## Failed haggle: the asking price is remembered; haggling locks
## until the plot has sat vacant 7 days (then asking drops 5).
static func negotiation_failed(state: Dictionary, plot_id: int,
		params: Dictionary) -> Dictionary:
	var plot := plot_by_id(state, plot_id)
	if plot.is_empty():
		return {"ok": false, "error": "no plot"}
	var day := int(state.get("day", 1))
	var contract: Dictionary = plot["contract"]
	contract["status"] = "vacant"
	contract["vacant_since"] = day
	contract["haggle_locked_until"] = day \
		+ int(params.get("vacant_drop_days", 7))
	contract["dropped_this_vacancy"] = false
	return {"ok": true, "asking_pct": asking_pct(plot),
		"locked_until": int(contract["haggle_locked_until"])}

## Renegotiation asking roll: 40% flat / 40% +5 / 20% +10,
## clamped to the 70-90 band. Base = previous asking price.
static func renegotiate_asking(prev_asking: int,
		params: Dictionary, rng: RandomNumberGenerator) -> int:
	var roll := rng.randf()
	var delta := 0
	if roll >= float(params.get("renegotiate_up5_rate", 0.80)):
		delta = 10
	elif roll >= float(params.get("renegotiate_flat_rate", 0.40)):
		delta = 5
	return clampi(prev_asking + delta,
		int(params.get("asking_min_pct", 70)),
		int(params.get("asking_max_pct", 90)))

# ---------- crops ----------
static func can_plant(plot: Dictionary) -> bool:
	if not (plot.get("crop", {}) as Dictionary).is_empty():
		return false
	if bool(plot.get("owned", false)):
		return true
	return str(plot.get("contract", {}).get("status", "")) == "active"

static func plant(state: Dictionary, plot_id: int, crop_id: String,
		params: Dictionary) -> Dictionary:
	var plot := plot_by_id(state, plot_id)
	if plot.is_empty() or not CROPS.has(crop_id):
		return {"ok": false, "error": "unknown crop/plot"}
	if not can_plant(plot):
		return {"ok": false,
			"error": "先談好佃農合約（或買斷）才能種"}
	var seed_cost := int(CROPS[crop_id]["seed"])
	if int(state.get("gold", 0)) < seed_cost:
		return {"ok": false, "error": "種子錢不足"}
	state["gold"] = int(state["gold"]) - seed_cost
	plot["crop"] = {"crop_id": crop_id, "age": 0,
		"fertilized": false, "pest": false, "manual_pest": false,
		"watered": true, "harvests_done": 0,
		"next_harvest_age": int(CROPS[crop_id]["days"])}
	return {"ok": true, "crop_id": crop_id, "seed_cost": seed_cost}

static func _consume_item(state: Dictionary, item_type: String) -> bool:
	var inv: Array = state.get("inventory", [])
	for i in inv.size():
		if str(inv[i].get("type", "")) == item_type:
			inv.remove_at(i)
			state["inventory"] = inv
			return true
	return false

static func count_item(state: Dictionary, item_type: String) -> int:
	var n := 0
	for item in state.get("inventory", []):
		if str(item.get("type", "")) == item_type:
			n += 1
	return n

## Fertilizer: inventory item first, else farm NPC price per plot.
static func apply_fertilizer(state: Dictionary, plot_id: int,
		params: Dictionary) -> Dictionary:
	var plot := plot_by_id(state, plot_id)
	if plot.is_empty() or (plot["crop"] as Dictionary).is_empty():
		return {"ok": false, "error": "沒有作物"}
	if bool(plot["crop"].get("fertilized", false)):
		return {"ok": false, "error": "已施肥"}
	var paid := 0
	if not _consume_item(state, "fertilizer"):
		paid = int(params.get("fertilizer_npc_price", 20))
		if int(state.get("gold", 0)) < paid:
			return {"ok": false, "error": "金幣不足"}
		state["gold"] = int(state["gold"]) - paid
	plot["crop"]["fertilized"] = true
	return {"ok": true, "paid": paid}

static func apply_pesticide(state: Dictionary, plot_id: int,
		params: Dictionary) -> Dictionary:
	var plot := plot_by_id(state, plot_id)
	if plot.is_empty() or (plot["crop"] as Dictionary).is_empty():
		return {"ok": false, "error": "沒有作物"}
	if not bool(plot["crop"].get("pest", false)):
		return {"ok": false, "error": "沒有蟲害"}
	var paid := 0
	if not _consume_item(state, "pesticide"):
		paid = int(params.get("pesticide_npc_price", 15))
		if int(state.get("gold", 0)) < paid:
			return {"ok": false, "error": "金幣不足"}
		state["gold"] = int(state["gold"]) - paid
	plot["crop"]["pest"] = false
	return {"ok": true, "paid": paid}

## Free manual pest removal: clears pests, yield still -10%.
static func manual_remove_pest(state: Dictionary,
		plot_id: int) -> Dictionary:
	var plot := plot_by_id(state, plot_id)
	if plot.is_empty() or (plot["crop"] as Dictionary).is_empty() \
			or not bool(plot["crop"].get("pest", false)):
		return {"ok": false, "error": "沒有蟲害"}
	plot["crop"]["pest"] = false
	plot["crop"]["manual_pest"] = true
	return {"ok": true}

static func water(state: Dictionary, plot_id: int) -> Dictionary:
	var plot := plot_by_id(state, plot_id)
	if plot.is_empty() or (plot["crop"] as Dictionary).is_empty():
		return {"ok": false, "error": "沒有作物"}
	plot["crop"]["watered"] = true
	return {"ok": true}

static func crop_ready(plot: Dictionary) -> bool:
	var crop: Dictionary = plot.get("crop", {})
	if crop.is_empty():
		return false
	return int(crop["age"]) >= int(crop["next_harvest_age"])

static func gross_yield(plot: Dictionary, params: Dictionary) -> int:
	var crop: Dictionary = plot.get("crop", {})
	if crop.is_empty():
		return 0
	var base := float(CROPS[str(crop["crop_id"])]["yield_qty"])
	var mult := 1.0
	if bool(crop.get("fertilized", false)):
		mult += float(params.get("fertilizer_yield_bonus", 0.30))
	if bool(crop.get("pest", false)):
		mult -= float(params.get("pest_yield_penalty", 0.30))
	if bool(crop.get("manual_pest", false)):
		mult -= float(params.get("manual_pest_yield_penalty", 0.10))
	return maxi(0, int(floor(base * maxf(0.0, mult))))

## Harvest: sell to the farm NPC at today's buyback price (landlord
## share split from the gold) or keep the player's share as food.
static func harvest(state: Dictionary, plot_id: int, sell: bool,
		params: Dictionary) -> Dictionary:
	var plot := plot_by_id(state, plot_id)
	if plot.is_empty() or not crop_ready(plot):
		return {"ok": false, "error": "還沒成熟"}
	var crop: Dictionary = plot["crop"]
	var crop_id := str(crop["crop_id"])
	var qty := gross_yield(plot, params)
	var share := share_pct(plot)
	var result := {"ok": true, "crop_id": crop_id, "gross_qty": qty,
		"share_pct": share, "gold_gained": 0, "food_gained": 0}
	if sell:
		var price := buyback_price(state, crop_id, params)
		var gained := int(floor(float(qty * price)
			* (1.0 - float(share) / 100.0)))
		state["gold"] = int(state.get("gold", 0)) + gained
		result["gold_gained"] = gained
		result["unit_price"] = price
	else:
		var kept := int(round(float(qty)
			* (1.0 - float(share) / 100.0)))
		var inv: Array = state.get("inventory", [])
		for i in kept:
			inv.append({"type": "food",
				"food": str(CROPS[crop_id]["food"]),
				"value": int(CROPS[crop_id]["buyback"])})
		state["inventory"] = inv
		result["food_gained"] = kept
	# Fruit trees keep producing; annual crops clear the plot.
	if crop_id == "fruit_tree":
		crop["harvests_done"] = int(crop["harvests_done"]) + 1
		crop["fertilized"] = false
		crop["manual_pest"] = false
		if int(crop["harvests_done"]) \
				>= int(CROPS[crop_id]["max_harvests"]):
			plot["crop"] = {}
			result["withered"] = true
		else:
			crop["next_harvest_age"] = int(crop["age"]) \
				+ int(CROPS[crop_id]["harvest_interval"])
	else:
		plot["crop"] = {}
	return result

# ---------- buyback prices ----------
static func _price_factor(state: Dictionary, crop_id: String,
		day: int, params: Dictionary) -> float:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(hash("%d:farm_price:%s:%d"
		% [int(state.get("day_seed", 1)), crop_id, day]))
	var float_amt := float(params.get("buyback_float", 0.20))
	return 1.0 + rng.randf_range(-float_amt, float_amt)

static func buyback_price(state: Dictionary, crop_id: String,
		params: Dictionary, day: int = -1) -> int:
	var d := int(state.get("day", 1)) if day < 0 else day
	var base := float(CROPS[crop_id]["buyback"])
	return maxi(1, int(round(base
		* _price_factor(state, crop_id, d, params))))

## Today's price sheet with arrows vs yesterday (sleep refreshes).
static func price_sheet(state: Dictionary,
		params: Dictionary) -> Dictionary:
	var day := int(state.get("day", 1))
	var sheet := {}
	for crop_id in CROPS:
		var today := buyback_price(state, crop_id, params, day)
		var yesterday := buyback_price(state, crop_id, params, day - 1)
		sheet[crop_id] = {"price": today, "prev": yesterday,
			"arrow": "↑" if today > yesterday
				else ("↓" if today < yesterday else "→")}
	var farm := ensure_farm(state, params)
	farm["prices"] = sheet
	farm["price_day"] = day
	return sheet

static func sell_food(state: Dictionary, food_id: String, qty: int,
		params: Dictionary) -> Dictionary:
	var crop_id := ""
	for cid in CROPS:
		if str(CROPS[cid]["food"]) == food_id:
			crop_id = cid
	if crop_id == "":
		return {"ok": false, "error": "unknown food"}
	var inv: Array = state.get("inventory", [])
	var available := 0
	for item in inv:
		if str(item.get("type", "")) == "food" \
				and str(item.get("food", "")) == food_id:
			available += 1
	var sell_qty := mini(qty, available)
	if sell_qty <= 0:
		return {"ok": false, "error": "沒有可賣的作物"}
	var kept: Array = []
	var removed := 0
	for item in inv:
		if removed < sell_qty and str(item.get("type", "")) == "food" \
				and str(item.get("food", "")) == food_id:
			removed += 1
			continue
		kept.append(item)
	state["inventory"] = kept
	var gained := sell_qty * buyback_price(state, crop_id, params)
	state["gold"] = int(state.get("gold", 0)) + gained
	return {"ok": true, "sold": sell_qty, "gold_gained": gained}

# ---------- calibration ----------
## Tenant profit per planting at a landlord share (base buyback
## price, no fertilizer/pests): revenue x (1-share) - seed.
static func profit_at_share(crop_id: String, share: float) -> float:
	var crop: Dictionary = CROPS[crop_id]
	var harvests := int(crop.get("max_harvests", 1))
	var revenue := float(int(crop["yield_qty"])
		* int(crop["buyback"]) * harvests)
	return revenue * (1.0 - share / 100.0) - float(int(crop["seed"]))

static func calibration_report() -> Dictionary:
	var report := {}
	for crop_id in CROPS:
		report[crop_id] = {
			"at_70": profit_at_share(crop_id, 70.0),
			"at_50": profit_at_share(crop_id, 50.0),
			"at_40": profit_at_share(crop_id, 40.0)}
	return report

# ---------- daily update (sleep) ----------
## Contract expiry + renegotiation asking, vacant drop, crop
## growth (rain auto-waters; unwatered crops stall, provisional),
## pest rolls, price refresh. Returns event summary lines.
static func daily_update(state: Dictionary, params: Dictionary,
		rng: RandomNumberGenerator) -> Dictionary:
	var farm := ensure_farm(state, params)
	var day := int(state.get("day", 1))
	var weather := str(state.get("weather", "sunny"))
	var events: Array = []
	for plot in farm["plots"]:
		var contract: Dictionary = plot["contract"]
		if str(contract.get("status", "")) == "active" \
				and day >= int(contract["end_day"]):
			contract["status"] = "vacant"
			contract["asking_pct"] = renegotiate_asking(
				int(contract["asking_pct"]), params, rng)
			contract["share_pct"] = 0
			contract["vacant_since"] = day
			contract["dropped_this_vacancy"] = false
			events.append("地塊%d合約到期，新開價抽%d%%"
				% [int(plot["id"]), int(contract["asking_pct"])])
		elif str(contract.get("status", "")) == "vacant" \
				and not bool(plot["owned"]):
			var vacant_days := day - int(contract["vacant_since"])
			if vacant_days >= int(params.get("vacant_drop_days", 7)):
				var before := int(contract["asking_pct"])
				contract["asking_pct"] = maxi(
					int(params.get("asking_min_pct", 70)),
					before - int(params.get("vacant_drop_points", 5)))
				contract["vacant_since"] = day
				contract["haggle_locked_until"] = 0
				if int(contract["asking_pct"]) < before:
					events.append("地塊%d空置7天，開價降為抽%d%%"
						% [int(plot["id"]),
							int(contract["asking_pct"])])
		var crop: Dictionary = plot.get("crop", {})
		if not crop.is_empty():
			if weather == "rain":
				crop["watered"] = true
			if bool(crop.get("watered", true)):
				crop["age"] = int(crop["age"]) + 1
			crop["watered"] = weather == "rain"
			if not bool(crop.get("pest", false)) and rng.randf() \
					< float(params.get("pest_daily_chance", 0.15)):
				crop["pest"] = true
				events.append("地塊%d%s發生蟲害！"
					% [int(plot["id"]),
						str(CROPS[str(crop["crop_id"])]["name"])])
	price_sheet(state, params)
	return {"events": events}
