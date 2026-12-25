extends RefCounted
## Shop + inventory (SDD §16.5, Batch F). Category tabs:
## intervention cards / loyalty food / materials / revive items.
## Haggling reuses the negotiation module (cap 30%); a failed
## haggle refuses trade for the rest of this action point, one
## haggle per purchase. Food: dry food 15 (+1 loyalty), onigiri
## 25 (+2), candied 40 (+3) - discounted farm produce. Ration 5,
## fertilizer 10, pesticide 10, bait 5. Revive items are limited
## daily listings: revive tickets normal 10% / elite 5% / boss 2%,
## delay hourglass (+3 temple days) low rate, quantity 1, today
## only, 90% of temple price. Inventory is unlimited with strong
## category / sort / filter and frequent vs infrequent zones.
const Cards = preload("res://scripts/intervention_cards.gd")
const Progression = preload("res://scripts/progression.gd")
const Mining = preload("res://scripts/mining.gd")
const Fishing = preload("res://scripts/fishing.gd")

const CATEGORIES: Array = ["cards", "food", "materials", "revive"]
const CATEGORY_NAMES := {"cards": "干預卡", "food": "犒賞食物",
	"materials": "素材", "revive": "復活道具"}
const FOODS := {
	"dry_food": {"name": "乾糧", "price": 15, "loyalty": 1},
	"onigiri": {"name": "飯糰", "price": 25, "loyalty": 2},
	"candied": {"name": "蜜餞", "price": 40, "loyalty": 3},
}

static func ensure_shop(state: Dictionary) -> Dictionary:
	var shop: Dictionary = state.get("shop", {})
	if typeof(shop) != TYPE_DICTIONARY:
		shop = {}
	if not shop.has("refused_key"):
		shop["refused_key"] = ""
	if not shop.has("listings"):
		shop["listings"] = []
	if not shop.has("listing_day"):
		shop["listing_day"] = -1
	state["shop"] = shop
	return shop

## Current action-point slot key: haggle refusal lasts this slot.
static func slot_key(state: Dictionary) -> String:
	return "%d:%s" % [int(state.get("day", 1)),
		str(state.get("period", "dawn"))]

static func can_trade(state: Dictionary) -> bool:
	return str(ensure_shop(state).get("refused_key", "")) \
		!= slot_key(state)

static func mark_haggle_failed(state: Dictionary) -> void:
	ensure_shop(state)["refused_key"] = slot_key(state)

# ---------- daily revive listings ----------
static func revive_listings(state: Dictionary,
		params: Dictionary) -> Array:
	var shop := ensure_shop(state)
	var day := int(state.get("day", 1))
	if int(shop["listing_day"]) == day:
		return shop["listings"]
	var rng := RandomNumberGenerator.new()
	rng.seed = int(hash("%d:shop_revive:%d"
		% [int(state.get("day_seed", 1)), day]))
	var listings: Array = []
	for tier in ["normal", "elite", "boss"]:
		var rate := float(params.get(
			"revive_listing_rate_" + tier, 0.10))
		if rng.randf() < rate:
			listings.append({"key": "revive_ticket_" + tier,
				"kind": "revive_ticket", "tier": tier,
				"name": "復活券（%s）" % {"normal": "普通",
					"elite": "菁英", "boss": "Boss"}[tier],
				"price": int(params.get(
					"revive_ticket_price_" + tier, 90)),
				"qty": 1, "sold": false})
	if rng.randf() < float(params.get("hourglass_listing_rate", 0.05)):
		listings.append({"key": "hourglass", "kind": "hourglass",
			"tier": "", "name": "延時沙漏（神殿倒數+3天）",
			"price": int(params.get("hourglass_price", 180)),
			"qty": 1, "sold": false})
	shop["listings"] = listings
	shop["listing_day"] = day
	return listings

# ---------- catalogue ----------
## [{key, category, name, price, desc, qty(-1=unlimited)}]
static func catalog(state: Dictionary, params: Dictionary,
		category: String) -> Array:
	var out: Array = []
	match category:
		"cards":
			for card in Cards.all_cards(params):
				out.append({"key": "card:" + str(card["id"]),
					"category": "cards", "name": str(card["name"]),
					"price": int(card["price"]),
					"desc": str(card["desc"]), "qty": -1})
		"food":
			for food_id in FOODS:
				out.append({"key": "food:" + food_id,
					"category": "food",
					"name": str(FOODS[food_id]["name"]),
					"price": int(FOODS[food_id]["price"]),
					"desc": "犒賞忠誠+%d" % int(
						FOODS[food_id]["loyalty"]), "qty": -1})
			out.append({"key": "ration", "category": "food",
				"name": "口糧", "price": int(params.get(
					"shop_ration_price", 5)),
				"desc": "軍隊每日口糧，睡覺自動扣", "qty": -1})
			out.append({"key": "fertilizer", "category": "food",
				"name": "肥料", "price": int(params.get(
					"shop_fertilizer_price", 10)),
				"desc": "農場收成+30%", "qty": -1})
			out.append({"key": "pesticide", "category": "food",
				"name": "除蟲劑", "price": int(params.get(
					"shop_pesticide_price", 10)),
				"desc": "立刻清除蟲害", "qty": -1})
			out.append({"key": "bait", "category": "food",
				"name": "誘餌", "price": int(params.get(
					"shop_bait_price", 5)),
				"desc": "釣魚稀有率+5%", "qty": -1})
		"materials":
			# Work output is buyable here, but expensive.
			for mineral_id in Mining.MINERALS:
				for quality in Mining.QUALITIES:
					out.append({
						"key": "mineral:%s:%s" % [mineral_id, quality],
						"category": "materials",
						"name": "%s%s" % [
							Mining.QUALITY_NAMES[quality],
							str(Mining.MINERALS[mineral_id]["name"])],
						"price": int(params.get(
							"shop_mineral_price_" + quality, 60)),
						"desc": "合成%s卡素材" % str(Cards.ATTR_NAMES[
							str(Mining.MINERALS[mineral_id]["attr"])]),
						"qty": -1})
			for fish_id in Fishing.RARE_FISH:
				out.append({
					"key": "fish_material:" + str(
						Fishing.RARE_FISH[fish_id]["material"]),
					"category": "materials",
					"name": "%s素材" % str(
						Fishing.RARE_FISH[fish_id]["name"]),
					"price": int(params.get(
						"shop_fish_material_price", 200)),
					"desc": "特殊卡／骰子卡合成素材", "qty": -1})
		"revive":
			for listing in revive_listings(state, params):
				if not bool(listing["sold"]):
					out.append({"key": str(listing["key"]),
						"category": "revive",
						"name": str(listing["name"]),
						"price": int(listing["price"]),
						"desc": "限時上架・只賣今天・數量1",
						"qty": 1})
	return out

static func find_listing(state: Dictionary, params: Dictionary,
		key: String) -> Dictionary:
	for category in CATEGORIES:
		for entry in catalog(state, params, category):
			if str(entry["key"]) == key:
				return entry
	return {}

## Buy qty of a catalogue key, optionally after a successful
## haggle (discount_points). Refused slots cannot trade at all.
static func buy(state: Dictionary, key: String, qty: int,
		discount_points: int, params: Dictionary) -> Dictionary:
	if not can_trade(state):
		return {"ok": false,
			"error": "殺價失敗，本行動點拒絕交易"}
	var entry := find_listing(state, params, key)
	if entry.is_empty() or qty <= 0:
		return {"ok": false, "error": "商品不存在或已售完"}
	if int(entry["qty"]) >= 0 and qty > int(entry["qty"]):
		return {"ok": false, "error": "限量商品數量不足"}
	var unit := int(entry["price"])
	var total := int(round(float(unit * qty)
		* (1.0 - float(clampi(discount_points, 0, 30)) / 100.0)))
	total = maxi(1, total)
	if int(state.get("gold", 0)) < total:
		return {"ok": false, "error": "金幣不足", "price": total}
	state["gold"] = int(state["gold"]) - total
	var inv: Array = state.get("inventory", [])
	for i in qty:
		inv.append(_make_item(key, unit))
	state["inventory"] = inv
	if str(entry["category"]) == "revive":
		for listing in ensure_shop(state)["listings"]:
			if str(listing["key"]) == key:
				listing["sold"] = true
	return {"ok": true, "key": key, "qty": qty, "paid": total,
		"name": str(entry["name"])}

static func _make_item(key: String, unit_price: int) -> Dictionary:
	var parts := key.split(":")
	match parts[0]:
		"card":
			return {"type": "card", "card_id": parts[1],
				"grade": "shop", "value": unit_price}
		"food":
			return {"type": "food", "food": parts[1],
				"value": unit_price}
		"mineral":
			return {"type": "mineral", "mineral_id": parts[1],
				"quality": parts[2], "value": unit_price}
		"fish_material":
			return {"type": "fish_material", "material_id": parts[1],
				"value": unit_price}
		"revive_ticket_normal", "revive_ticket_elite", \
				"revive_ticket_boss":
			return {"type": "revive_ticket",
				"tier": key.trim_prefix("revive_ticket_"),
				"value": unit_price}
		"hourglass":
			return {"type": "hourglass", "value": unit_price}
		_:
			return {"type": parts[0], "value": unit_price}

# ---------- inventory organisation ----------
static func item_category(item: Dictionary) -> String:
	match str(item.get("type", "")):
		"card": return "cards"
		"food", "ration", "fertilizer", "pesticide", "bait":
			return "food"
		"mineral", "fish_material", "fish", "slab", "material":
			return "materials"
		"revive_ticket", "hourglass": return "revive"
	return "materials"

static func item_name(item: Dictionary,
		params: Dictionary = {}) -> String:
	match str(item.get("type", "")):
		"card":
			var card := Cards.card_by_id(
				str(item.get("card_id", "")), params)
			return str(card.get("name", "干預卡"))
		"food":
			var food_id := str(item.get("food", ""))
			if FOODS.has(food_id):
				return str(FOODS[food_id]["name"])
			return str(Progression.FOODS.get(food_id, {}).get(
				"name", food_id))
		"ration": return "口糧"
		"fertilizer": return "肥料"
		"pesticide": return "除蟲劑"
		"bait": return "誘餌"
		"mineral":
			return "%s%s" % [Mining.QUALITY_NAMES.get(
				str(item.get("quality", "low")), ""),
				str(Mining.MINERALS.get(str(item.get(
					"mineral_id", "")), {}).get("name", "礦物"))]
		"fish_material": return "稀有魚素材"
		"fish":
			var fid := str(item.get("fish_id", ""))
			var pool: Dictionary = Fishing.RARE_FISH \
				if Fishing.RARE_FISH.has(fid) else Fishing.COMMON_FISH
			return str(pool.get(fid, {}).get("name", "魚"))
		"slab":
			return str(Mining.SLABS.get(str(item.get(
				"slab_tier", "normal")), {}).get("name", "石板"))
		"revive_ticket":
			return "復活券（%s）" % {"normal": "普通",
				"elite": "菁英", "boss": "Boss"}.get(
				str(item.get("tier", "normal")), "普通")
		"hourglass": return "延時沙漏"
		"material": return "素材"
	return str(item.get("type", "道具"))

static func _item_key(item: Dictionary) -> String:
	return "%s|%s|%s|%s|%s|%s" % [str(item.get("type", "")),
		str(item.get("card_id", "")), str(item.get("food", "")),
		str(item.get("mineral_id", "")),
		str(item.get("quality", "")),
		str(item.get("material_id", "")) + str(item.get("fish_id", ""))
			+ str(item.get("slab_tier", ""))
			+ str(item.get("tier", ""))]

## Grouped inventory rows with category / search / frequent /
## trash filters and multi-key sorting (name/value/count/category).
static func inventory_rows(state: Dictionary,
		params: Dictionary, filters: Dictionary = {},
		sort_keys: Array = ["category", "name"]) -> Array:
	var groups := {}
	for item in state.get("inventory", []):
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var key := _item_key(item)
		if not groups.has(key):
			groups[key] = {"key": key,
				"category": item_category(item),
				"name": item_name(item, params), "count": 0,
				"value": int(item.get("value", 0)),
				"frequent": bool(item.get("frequent", false)),
				"trash": bool(item.get("trash", false)),
				"type": str(item.get("type", ""))}
		groups[key]["count"] = int(groups[key]["count"]) + 1
	var rows: Array = []
	for key in groups:
		var row: Dictionary = groups[key]
		var want_cat := str(filters.get("category", ""))
		if want_cat != "" and str(row["category"]) != want_cat:
			continue
		var search := str(filters.get("search", ""))
		if search != "" and not str(row["name"]).contains(search):
			continue
		var zone := str(filters.get("zone", "all"))
		if zone == "frequent" and not bool(row["frequent"]):
			continue
		if zone == "infrequent" and bool(row["frequent"]):
			continue
		var trash_mode := str(filters.get("trash", "hide"))
		if trash_mode == "only" and not bool(row["trash"]):
			continue
		if trash_mode == "hide" and bool(row["trash"]):
			continue
		rows.append(row)
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		for sort_key in sort_keys:
			var cmp := 0
			match str(sort_key):
				"name":
					cmp = -1 if str(a["name"]) < str(b["name"]) \
						else (1 if str(a["name"]) > str(b["name"])
							else 0)
				"value":
					cmp = -1 if int(a["value"]) > int(b["value"]) \
						else (1 if int(a["value"]) < int(b["value"])
							else 0)
				"count":
					cmp = -1 if int(a["count"]) > int(b["count"]) \
						else (1 if int(a["count"]) < int(b["count"])
							else 0)
				"category":
					cmp = -1 if str(a["category"]) \
							< str(b["category"]) \
						else (1 if str(a["category"]) \
							> str(b["category"]) else 0)
			if cmp != 0:
				return cmp < 0
		return str(a["key"]) < str(b["key"]))
	return rows

static func set_item_flag(state: Dictionary, row_key: String,
		flag: String, value: bool) -> int:
	var changed := 0
	for item in state.get("inventory", []):
		if typeof(item) == TYPE_DICTIONARY \
				and _item_key(item) == row_key:
			item[flag] = value
			changed += 1
	return changed

## Feed one loyalty food item to an army individual.
static func use_food(state: Dictionary, uid: int,
		food_id: String) -> Dictionary:
	var ind := {}
	for candidate in state.get("army", []):
		if int(candidate.get("uid", -1)) == uid:
			ind = candidate
			break
	if ind.is_empty():
		return {"ok": false, "error": "找不到怪物"}
	var inv: Array = state.get("inventory", [])
	for i in inv.size():
		if str(inv[i].get("type", "")) == "food" \
				and str(inv[i].get("food", "")) == food_id:
			inv.remove_at(i)
			state["inventory"] = inv
			var fed := Progression.feed(ind, food_id)
			return {"ok": bool(fed["ok"]),
				"gain": int(fed.get("gain", 0)),
				"loyalty": int(ind.get("loyalty", 50))}
	return {"ok": false, "error": "沒有這種食物"}
