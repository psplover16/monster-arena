extends RefCounted
## Mine work economy (SDD §16.5, Batch F). Seven minerals map to
## the seven intervention-card attributes; quality low/mid/high/
## special decides the card tier (weak-long/mid/strong-short/
## special material). Three same mineral+quality synthesize a
## card; a special card takes a special mineral + rare fish
## material; the dice card takes five distinct special minerals
## + three fish materials, synthesized by the mine NPC. Stone
## slabs have two layers: knock through them in one sitting
## (leaving early forfeits the unopened part); cracking the inner
## layer downgrades the mineral one quality step, never destroys
## it. One action point covers any number of slabs. Picks:
## basic 50/50 uses, mid 150/80, advanced 400/120. Night shift
## efficiency is lower (amount undecided, provisional downgrade
## chance). Slab prices 50/150/400/1000 (the 10/30/80/200 set is
## unresolved, SDD §17-37).
const Cards = preload("res://scripts/intervention_cards.gd")
const ActionPoints = preload("res://scripts/action_points.gd")

const MINERALS := {
	"ruby": {"name": "紅寶石", "attr": "attack"},
	"citrine": {"name": "黃水晶", "attr": "crit_rate"},
	"diamond": {"name": "鑽石", "attr": "crit_damage"},
	"emerald": {"name": "翡翠", "attr": "speed"},
	"sapphire": {"name": "藍寶石", "attr": "hit"},
	"obsidian": {"name": "黑曜石", "attr": "defense"},
	"amethyst": {"name": "紫水晶", "attr": "tenacity"},
}
const QUALITIES: Array = ["low", "mid", "high", "special"]
const QUALITY_NAMES := {"low": "低級", "mid": "中級",
	"high": "高級", "special": "特級"}
const QUALITY_CARD_TIER := {"low": "weak", "mid": "mid",
	"high": "strong", "special": "special"}
const QUALITY_VALUES := {"low": 20, "mid": 50, "high": 120,
	"special": 300}
const PICKS := {
	"basic": {"name": "初級礦鎬", "price": 50, "uses": 50,
		"quality_bonus": 0.0},
	"mid": {"name": "中級礦鎬", "price": 150, "uses": 80,
		"quality_bonus": 0.02},
	"advanced": {"name": "高級礦鎬", "price": 400, "uses": 120,
		"quality_bonus": 0.05},
}
## Slab tier -> price + quality weights [low, mid, high, special]
## (weights provisional, calibrated by playtest).
const SLABS := {
	"normal": {"name": "普通石板", "price": 50,
		"weights": [0.70, 0.25, 0.04, 0.01]},
	"good": {"name": "良好石板", "price": 150,
		"weights": [0.45, 0.40, 0.13, 0.02]},
	"premium": {"name": "優質石板", "price": 400,
		"weights": [0.20, 0.45, 0.30, 0.05]},
	"special": {"name": "特級石板", "price": 1000,
		"weights": [0.05, 0.25, 0.50, 0.20]},
}
## Rare fish material -> default special card (the fish decides
## the kind; the NPC can also craft the other specials, since
## four fish cannot cover six specials - provisional).
const FISH_SPECIAL := {
	"fish_material_goldfish_king": "special_heal",
	"fish_material_lantern_fish": "special_cd_reset",
	"fish_material_electric_eel_fish": "special_skill_delay",
	"fish_material_dragon_fish": "special_weather_mutation",
}

static func ensure_mining(state: Dictionary) -> Dictionary:
	var mining: Dictionary = state.get("mining", {})
	if typeof(mining) != TYPE_DICTIONARY:
		mining = {}
	if not mining.has("pick"):
		mining["pick"] = {}
	if not mining.has("session"):
		mining["session"] = {}
	state["mining"] = mining
	return mining

static func buy_pick(state: Dictionary, pick_id: String) -> Dictionary:
	if not PICKS.has(pick_id):
		return {"ok": false, "error": "unknown pick"}
	var price := int(PICKS[pick_id]["price"])
	if int(state.get("gold", 0)) < price:
		return {"ok": false, "error": "金幣不足", "price": price}
	state["gold"] = int(state["gold"]) - price
	ensure_mining(state)["pick"] = {"pick_id": pick_id,
		"uses_left": int(PICKS[pick_id]["uses"])}
	return {"ok": true, "price": price, "pick_id": pick_id,
		"uses": int(PICKS[pick_id]["uses"])}

static func buy_slab(state: Dictionary, slab_tier: String,
		qty: int = 1) -> Dictionary:
	if not SLABS.has(slab_tier) or qty <= 0:
		return {"ok": false, "error": "unknown slab"}
	var price := int(SLABS[slab_tier]["price"]) * qty
	if int(state.get("gold", 0)) < price:
		return {"ok": false, "error": "金幣不足", "price": price}
	state["gold"] = int(state["gold"]) - price
	var inv: Array = state.get("inventory", [])
	for i in qty:
		inv.append({"type": "slab", "slab_tier": slab_tier,
			"value": int(SLABS[slab_tier]["price"])})
	state["inventory"] = inv
	return {"ok": true, "price": price, "slabs": slab_count(state)}

static func slab_count(state: Dictionary,
		slab_tier: String = "") -> int:
	var n := 0
	for item in state.get("inventory", []):
		if str(item.get("type", "")) == "slab" \
				and (slab_tier == "" or str(item.get(
					"slab_tier", "")) == slab_tier):
			n += 1
	return n

static func mineral_count(state: Dictionary, mineral_id: String,
		quality: String) -> int:
	var n := 0
	for item in state.get("inventory", []):
		if str(item.get("type", "")) == "mineral" \
				and str(item.get("mineral_id", "")) == mineral_id \
				and str(item.get("quality", "")) == quality:
			n += 1
	return n

static func _roll_quality(slab_tier: String, pick_bonus: float,
		rng: RandomNumberGenerator) -> String:
	var weights: Array = SLABS[slab_tier]["weights"].duplicate()
	# Better picks shift weight from low towards special.
	var shift := minf(pick_bonus, float(weights[0]))
	weights[0] = float(weights[0]) - shift
	weights[3] = float(weights[3]) + shift
	var roll := rng.randf()
	var acc := 0.0
	for i in QUALITIES.size():
		acc += float(weights[i])
		if roll < acc:
			return QUALITIES[i]
	return "low"

static func downgrade(quality: String) -> String:
	var idx := QUALITIES.find(quality)
	return QUALITIES[maxi(0, idx - 1)]

## Start knocking a slab: consumes the slab and one pick use,
## rolls the hidden mineral. Finish it in one sitting - leaving
## (abandon_session) forfeits the unopened mineral.
static func start_slab(state: Dictionary, slab_tier: String,
		period: String, params: Dictionary,
		rng: RandomNumberGenerator) -> Dictionary:
	var mining := ensure_mining(state)
	if not (mining["session"] as Dictionary).is_empty():
		return {"ok": false, "error": "先把手上的石板敲完（一氣呵成）"}
	var pick: Dictionary = mining.get("pick", {})
	if pick.is_empty() or int(pick.get("uses_left", 0)) <= 0:
		return {"ok": false, "error": "沒有礦鎬，先向礦場NPC買"}
	if slab_count(state, slab_tier) <= 0:
		return {"ok": false, "error": "沒有這種石板"}
	var inv: Array = state.get("inventory", [])
	for i in inv.size():
		if str(inv[i].get("type", "")) == "slab" \
				and str(inv[i].get("slab_tier", "")) == slab_tier:
			inv.remove_at(i)
			break
	state["inventory"] = inv
	pick["uses_left"] = int(pick["uses_left"]) - 1
	var pick_broke := int(pick["uses_left"]) <= 0
	var bonus := float(PICKS[str(pick["pick_id"])]["quality_bonus"])
	if pick_broke:
		mining["pick"] = {}
	var ids := MINERALS.keys()
	var mineral_id := str(ids[rng.randi_range(0, ids.size() - 1)])
	var quality := _roll_quality(slab_tier, bonus, rng)
	var night_downgraded := false
	if ActionPoints.is_night_period(period) and rng.randf() < float(
			params.get("mining_night_downgrade_chance", 0.30)):
		quality = downgrade(quality)
		night_downgraded = true
	mining["session"] = {"slab_tier": slab_tier,
		"mineral_id": mineral_id, "quality": quality,
		"hits_done": 0,
		"hits_needed": int(params.get("slab_hits_needed", 3)),
		"cracked": false}
	return {"ok": true, "slab_tier": slab_tier,
		"pick_broke": pick_broke,
		"night_downgraded": night_downgraded,
		"hint": "外層顏色透出%s的光澤" % str(MINERALS[mineral_id]["name"])}

## One knock. The inner layer is fragile: cracking downgrades the
## mineral one quality step (never destroys it) and ends the slab.
## Completing all hits collects the mineral at full quality.
static func hit_slab(state: Dictionary, params: Dictionary,
		rng: RandomNumberGenerator) -> Dictionary:
	var mining := ensure_mining(state)
	var session: Dictionary = mining.get("session", {})
	if session.is_empty():
		return {"ok": false, "error": "沒有正在敲的石板"}
	session["hits_done"] = int(session["hits_done"]) + 1
	var quality := str(session["quality"])
	var crack_chances: Array = params.get("slab_crack_chance",
		[0.10, 0.15, 0.20, 0.25])
	var crack_p := float(crack_chances[QUALITIES.find(quality)])
	# The first (outer-layer) knock cannot crack the mineral.
	var cracked := int(session["hits_done"]) > 1 \
		and rng.randf() < crack_p
	if cracked:
		session["quality"] = downgrade(quality)
		session["cracked"] = true
		return _collect(state, mining, session, true)
	if int(session["hits_done"]) >= int(session["hits_needed"]):
		return _collect(state, mining, session, false)
	return {"ok": true, "done": false, "cracked": false,
		"hits_done": int(session["hits_done"]),
		"hits_needed": int(session["hits_needed"])}

static func _collect(state: Dictionary, mining: Dictionary,
		session: Dictionary, cracked: bool) -> Dictionary:
	var mineral_id := str(session["mineral_id"])
	var quality := str(session["quality"])
	var inv: Array = state.get("inventory", [])
	inv.append({"type": "mineral", "mineral_id": mineral_id,
		"quality": quality, "value": int(QUALITY_VALUES[quality])})
	state["inventory"] = inv
	mining["session"] = {}
	return {"ok": true, "done": true, "cracked": cracked,
		"mineral_id": mineral_id, "quality": quality,
		"mineral_name": "%s%s" % [QUALITY_NAMES[quality],
			str(MINERALS[mineral_id]["name"])]}

## Leaving mid-slab forfeits the unopened part.
static func abandon_session(state: Dictionary) -> Dictionary:
	var mining := ensure_mining(state)
	var had := not (mining["session"] as Dictionary).is_empty()
	mining["session"] = {}
	return {"ok": true, "forfeited": had}

static func sell_mineral(state: Dictionary, mineral_id: String,
		quality: String, qty: int) -> Dictionary:
	if not MINERALS.has(mineral_id) or not QUALITIES.has(quality):
		return {"ok": false, "error": "unknown mineral"}
	var inv: Array = state.get("inventory", [])
	var kept: Array = []
	var sold := 0
	for item in inv:
		if sold < qty and str(item.get("type", "")) == "mineral" \
				and str(item.get("mineral_id", "")) == mineral_id \
				and str(item.get("quality", "")) == quality:
			sold += 1
			continue
		kept.append(item)
	if sold <= 0:
		return {"ok": false, "error": "沒有這種礦物"}
	state["inventory"] = kept
	var gained := sold * int(QUALITY_VALUES[quality])
	state["gold"] = int(state.get("gold", 0)) + gained
	return {"ok": true, "sold": sold, "gold_gained": gained}

static func _consume_minerals(state: Dictionary, mineral_id: String,
		quality: String, qty: int) -> bool:
	if mineral_count(state, mineral_id, quality) < qty:
		return false
	var inv: Array = state.get("inventory", [])
	var kept: Array = []
	var removed := 0
	for item in inv:
		if removed < qty and str(item.get("type", "")) == "mineral" \
				and str(item.get("mineral_id", "")) == mineral_id \
				and str(item.get("quality", "")) == quality:
			removed += 1
			continue
		kept.append(item)
	state["inventory"] = kept
	return true

static func _consume_fish_materials(state: Dictionary,
		material_ids: Array) -> bool:
	var inv: Array = state.get("inventory", []).duplicate(true)
	for material_id in material_ids:
		var found := -1
		for i in inv.size():
			if str(inv[i].get("type", "")) == "fish_material" \
					and (str(material_id) == "" or str(inv[i].get(
						"material_id", "")) == str(material_id)):
				found = i
				break
		if found < 0:
			return false
		inv.remove_at(found)
	state["inventory"] = inv
	return true

## 3 same mineral+quality -> attribute card of that tier.
## Special quality does not use this path (special/dice instead).
static func synthesize_card(state: Dictionary, mineral_id: String,
		quality: String, params: Dictionary) -> Dictionary:
	if not MINERALS.has(mineral_id) or not QUALITIES.has(quality):
		return {"ok": false, "error": "unknown mineral"}
	if quality == "special":
		return {"ok": false,
			"error": "特級礦物用於特殊卡／骰子卡合成"}
	if not _consume_minerals(state, mineral_id, quality, 3):
		return {"ok": false, "error": "需要3個同種同品質礦物"}
	var card_id := "%s_%s" % [str(MINERALS[mineral_id]["attr"]),
		str(QUALITY_CARD_TIER[quality])]
	var inv: Array = state.get("inventory", [])
	Cards.add_to_inventory(inv, card_id, "synthesis")
	state["inventory"] = inv
	return {"ok": true, "card_id": card_id,
		"card_name": str(Cards.card_by_id(card_id, params)["name"])}

## Special card = 1 special mineral + 1 rare fish material.
## special_id "" = the fish decides the kind.
static func synthesize_special(state: Dictionary, mineral_id: String,
		material_id: String, special_id: String,
		params: Dictionary) -> Dictionary:
	if not MINERALS.has(mineral_id):
		return {"ok": false, "error": "unknown mineral"}
	var card_id := special_id
	if card_id == "":
		card_id = str(FISH_SPECIAL.get(material_id, ""))
	if not Cards.is_valid_card(card_id) \
			or not card_id.begins_with("special_"):
		return {"ok": false, "error": "unknown special card"}
	if mineral_count(state, mineral_id, "special") < 1:
		return {"ok": false, "error": "需要1個特級礦物"}
	# Consume fish material first; roll back is unnecessary since
	# the mineral check already passed.
	if not _consume_fish_materials(state, [material_id]):
		return {"ok": false, "error": "需要1個稀有魚素材"}
	_consume_minerals(state, mineral_id, "special", 1)
	var inv: Array = state.get("inventory", [])
	Cards.add_to_inventory(inv, card_id, "synthesis")
	state["inventory"] = inv
	return {"ok": true, "card_id": card_id,
		"card_name": str(Cards.card_by_id(card_id, params)["name"])}

## Dice card = 5 distinct special minerals + 3 fish materials,
## synthesized by the mine NPC.
static func synthesize_dice(state: Dictionary, mineral_ids: Array,
		material_ids: Array, params: Dictionary) -> Dictionary:
	var distinct := {}
	for mineral_id in mineral_ids:
		if not MINERALS.has(str(mineral_id)):
			return {"ok": false, "error": "unknown mineral"}
		distinct[str(mineral_id)] = true
	if distinct.size() < 5:
		return {"ok": false, "error": "需要五種不同特級礦物各1"}
	if material_ids.size() < 3:
		return {"ok": false, "error": "需要稀有魚素材3個"}
	for mineral_id in distinct:
		if mineral_count(state, mineral_id, "special") < 1:
			return {"ok": false,
				"error": "缺少特級%s" % str(MINERALS[mineral_id]["name"])}
	if not _consume_fish_materials(state,
			material_ids.slice(0, 3)):
		return {"ok": false, "error": "稀有魚素材不足"}
	for mineral_id in distinct.keys().slice(0, 5):
		_consume_minerals(state, mineral_id, "special", 1)
	var inv: Array = state.get("inventory", [])
	Cards.add_to_inventory(inv, Cards.DICE_ID, "synthesis")
	state["inventory"] = inv
	return {"ok": true, "card_id": Cards.DICE_ID,
		"card_name": "五色骰子卡"}
