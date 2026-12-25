extends RefCounted
## Recruit market (SDD §16.3, Batch E): mixed system.
## - Normal (weak/lesser): blind box, 6-8 species rotate daily,
##   cap 50 each, shopping cart, whole-cart negotiation; quality
##   revealed only when the individual enters the barracks.
## - Elite (strong): 3-6 individuals/day, semi-public (stars shown,
##   fine stats hidden), negotiated one by one.
## - Boss: 1 every 3-5 days, fully public, top banner in UI.
## Daily base price floats +-20%; buying pushes that species'
## price up, resets next day. Recruit price = cost x20/25/30.

const Army = preload("res://scripts/army.gd")
const Progression = preload("res://scripts/progression.gd")
const Negotiation = preload("res://scripts/negotiation.gd")

static func _day_rng(day_seed: int, day: int,
		salt: String) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(hash("%d:%d:recruit:%s" % [day_seed, day, salt]))
	return rng

static func price_factor(day_seed: int, day: int, monster_id: String,
		params: Dictionary) -> float:
	var rng := _day_rng(day_seed, day, "price:" + monster_id)
	var float_pct := float(params.get("daily_price_float", 0.20))
	return rng.randf_range(1.0 - float_pct, 1.0 + float_pct)

static func unit_price(monster: Dictionary, day_seed: int, day: int,
		params: Dictionary, pressure_mult: float = 1.0) -> int:
	return maxi(1, int(round(
		float(Army.recruit_base_price(monster, params))
		* price_factor(day_seed, day, str(monster["id"]), params)
		* pressure_mult)))

## Price pressure after buying qty of a species (resets next day).
static func pressure_mult_for(state: Dictionary, monster_id: String,
		params: Dictionary) -> float:
	var pressure: Dictionary = state.get("recruit_pressure", {})
	if int(pressure.get("day", -1)) != int(state.get("day", 1)):
		return 1.0
	return float(pressure.get("mults", {}).get(monster_id, 1.0))

static func _apply_pressure(state: Dictionary, monster_id: String,
		qty: int, params: Dictionary) -> void:
	var day := int(state.get("day", 1))
	var pressure: Dictionary = state.get("recruit_pressure", {})
	if int(pressure.get("day", -1)) != day:
		pressure = {"day": day, "mults": {}}
	var mults: Dictionary = pressure.get("mults", {})
	var current := float(mults.get(monster_id, 1.0))
	var rise := 1.0 + minf(float(params.get("pressure_cap", 0.50)),
		float(qty) * float(params.get("pressure_per_unit", 0.01)))
	mults[monster_id] = current * rise
	pressure["mults"] = mults
	state["recruit_pressure"] = pressure

static func _pick_distinct(pool: Array, count: int,
		rng: RandomNumberGenerator) -> Array:
	var copy := pool.duplicate()
	for i in range(copy.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = copy[i]
		copy[i] = copy[j]
		copy[j] = tmp
	return copy.slice(0, mini(count, copy.size()))

static func _roll_stars(rng: RandomNumberGenerator,
		is_boss: bool) -> int:
	var roll := rng.randf()
	if is_boss:
		return 0 if roll < 0.4 else (1 if roll < 0.7
			else (2 if roll < 0.9 else 3))
	return 0 if roll < 0.6 else (1 if roll < 0.9 else 2)

## Boss schedule: first boss 3-5 days in, then every 3-5 days.
static func boss_days(day_seed: int, up_to_day: int,
		params: Dictionary) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(hash("%d:recruit:boss_schedule" % day_seed))
	var days: Array = []
	var day := rng.randi_range(int(params.get("boss_interval_min", 3)),
		int(params.get("boss_interval_max", 5)))
	while day <= up_to_day:
		days.append(day)
		day += rng.randi_range(int(params.get("boss_interval_min", 3)),
			int(params.get("boss_interval_max", 5)))
	return days

static func is_boss_day(day_seed: int, day: int,
		params: Dictionary) -> bool:
	return boss_days(day_seed, day, params).has(day)

static func next_boss_day(day_seed: int, day: int,
		params: Dictionary) -> int:
	var days := boss_days(day_seed,
		day + int(params.get("boss_interval_max", 5)) + 1, params)
	for d in days:
		if int(d) >= day:
			return int(d)
	return day + int(params.get("boss_interval_max", 5))

## Today's market. Deterministic per (day_seed, day).
static func market_for_day(monsters: Array, state: Dictionary,
		params: Dictionary) -> Dictionary:
	var day := int(state.get("day", 1))
	var day_seed := int(state.get("day_seed", 1))
	var rng := _day_rng(day_seed, day, "market")
	var normal_pool: Array = []
	var elite_pool: Array = []
	var boss_pool: Array = []
	for m in monsters:
		match str(m["tier"]):
			"weak", "lesser": normal_pool.append(m)
			"strong": elite_pool.append(m)
			"boss": boss_pool.append(m)
	var normal_count := rng.randi_range(
		int(params.get("normal_species_min", 6)),
		int(params.get("normal_species_max", 8)))
	var normal: Array = []
	for m in _pick_distinct(normal_pool, normal_count, rng):
		normal.append({
			"monster_id": str(m["id"]), "name": str(m["name"]),
			"family": str(m["family"]), "element": str(m["element"]),
			"role": str(m["role"]), "tier": str(m["tier"]),
			"stock_cap": int(params.get("normal_stock_cap", 50)),
			"unit_price": unit_price(m, day_seed, day, params,
				pressure_mult_for(state, str(m["id"]), params)),
			"blind_box": true,
		})
	var elite_count := rng.randi_range(
		int(params.get("elite_min", 3)),
		int(params.get("elite_max", 6)))
	var elite: Array = []
	var refused: Array = state.get("recruit_refused", [])
	for i in elite_count:
		var m: Dictionary = elite_pool[
			rng.randi_range(0, elite_pool.size() - 1)]
		var offer_id := "elite_%d_%d" % [day, i]
		elite.append({
			"offer_id": offer_id, "monster_id": str(m["id"]),
			"name": str(m["name"]), "family": str(m["family"]),
			"element": str(m["element"]), "role": str(m["role"]),
			"tier": "strong", "stars": _roll_stars(rng, false),
			"price": unit_price(m, day_seed, day, params),
			"semi_public": true,
			"refused": refused.has(offer_id),
		})
	var boss: Dictionary = {}
	if is_boss_day(day_seed, day, params):
		var bm: Dictionary = boss_pool[
			rng.randi_range(0, boss_pool.size() - 1)]
		var offer_id := "boss_%d" % day
		boss = {
			"offer_id": offer_id, "monster_id": str(bm["id"]),
			"name": str(bm["name"]), "family": str(bm["family"]),
			"element": str(bm["element"]), "role": str(bm["role"]),
			"tier": "boss", "stars": _roll_stars(rng, true),
			"price": unit_price(bm, day_seed, day, params),
			"fully_public": true,
			"refused": refused.has(offer_id),
		}
	return {"day": day, "normal": normal, "elite": elite,
		"boss": boss,
		"next_boss_day": next_boss_day(day_seed, day, params)}

# --- Shopping cart (normal monsters, whole-cart negotiation) ---
static func cart_add(cart: Dictionary, market: Dictionary,
		monster_id: String, qty: int) -> Dictionary:
	var entry: Dictionary = {}
	for e in market.get("normal", []):
		if str(e["monster_id"]) == monster_id:
			entry = e
	if entry.is_empty():
		return {"ok": false, "error": "今日未上架"}
	var current := int(cart.get(monster_id, {}).get("qty", 0))
	var next_qty := clampi(current + qty, 0,
		int(entry["stock_cap"]))
	if next_qty <= 0:
		cart.erase(monster_id)
	else:
		cart[monster_id] = {"qty": next_qty,
			"unit_price": int(entry["unit_price"])}
	return {"ok": true, "qty": next_qty,
		"capped": current + qty > int(entry["stock_cap"])}

static func cart_total(cart: Dictionary) -> int:
	var total := 0
	for mid in cart:
		total += int(cart[mid]["qty"]) * int(cart[mid]["unit_price"])
	return total

static func cart_count(cart: Dictionary) -> int:
	var total := 0
	for mid in cart:
		total += int(cart[mid]["qty"])
	return total

static func _next_uid(state: Dictionary) -> int:
	var uid := int(state.get("next_uid", 1))
	state["next_uid"] = uid + 1
	return uid

## Checkout whole cart at a negotiated discount (0 if negotiation
## failed for normal monsters: no discount, still buyable).
static func checkout_cart(state: Dictionary, cart: Dictionary,
		discount_points: int, by_id: Dictionary,
		params: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	if cart.is_empty():
		return {"ok": false, "error": "購物車是空的"}
	var total := Negotiation.final_price(cart_total(cart),
		clampi(discount_points, 0,
			Negotiation.discount_cap("normal", params)))
	if int(state.get("gold", 0)) < total:
		return {"ok": false, "error": "金幣不足", "total": total}
	state["gold"] = int(state["gold"]) - total
	var army: Array = state.get("army", [])
	var added: Array = []
	for mid in cart:
		var m: Dictionary = by_id[str(mid)]
		var qty := int(cart[mid]["qty"])
		var per_unit := Negotiation.final_price(
			int(cart[mid]["unit_price"]), discount_points)
		for i in qty:
			var ind := Progression.new_individual(m, _next_uid(state),
				params, rng, {"revealed": false,
					"paid_price": per_unit,
					"ration_discount_pct": float(discount_points),
					"day": int(state.get("day", 1))})
			army.append(ind)
			added.append(int(ind["uid"]))
		_apply_pressure(state, str(mid), qty, params)
	state["army"] = army
	# Blind box reveals on entering the barracks.
	var revealed := Army.reveal_all(state["army"])
	cart.clear()
	return {"ok": true, "total_paid": total, "added_uids": added,
		"revealed_uids": revealed}

## Buy one elite/boss offer at negotiated discount. On negotiation
## failure the caller marks refused (elite/boss refuse recruit).
static func buy_offer(state: Dictionary, offer: Dictionary,
		discount_points: int, by_id: Dictionary,
		params: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	if bool(offer.get("refused", false)):
		return {"ok": false, "error": "對方已拒絕招募"}
	var category := "boss" if str(offer["tier"]) == "boss" else "elite"
	var price := Negotiation.final_price(int(offer["price"]),
		clampi(discount_points, 0,
			Negotiation.discount_cap(category, params)))
	if int(state.get("gold", 0)) < price:
		return {"ok": false, "error": "金幣不足", "total": price}
	state["gold"] = int(state["gold"]) - price
	var m: Dictionary = by_id[str(offer["monster_id"])]
	var ind := Progression.new_individual(m, _next_uid(state),
		params, rng, {"revealed": category == "boss",
			"stars": int(offer.get("stars", 0)),
			"paid_price": price,
			"ration_discount_pct": float(discount_points),
			"day": int(state.get("day", 1))})
	var army: Array = state.get("army", [])
	army.append(ind)
	state["army"] = army
	Army.reveal_all(state["army"])
	return {"ok": true, "total_paid": price,
		"added_uids": [int(ind["uid"])]}

static func mark_refused(state: Dictionary, offer_id: String) -> void:
	var refused: Array = state.get("recruit_refused", [])
	if not refused.has(offer_id):
		refused.append(offer_id)
	state["recruit_refused"] = refused
