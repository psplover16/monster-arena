extends RefCounted
## Fishing work economy (SDD §16.5, Batch F). Six common fish sell
## for gold and cannot be used as loyalty treats; four rare fish
## dismantle into materials (special/dice card synthesis). Rods:
## basic 50 gold / 50 uses / 5% rare, mid 150 / 80 / 10%, advanced
## 400 / 120 / 18%; bait 5 gold, rare +5%; each cast consumes one
## rod use, a spent rod breaks. Cast, wait for the bite, then the
## tug-of-war judgement: rarer fish have a smaller success zone.
## Night fishing raises the rare rate (amount undecided,
## provisional +5%). Rods/bait are sold by the fishing NPC.
const ActionPoints = preload("res://scripts/action_points.gd")

const COMMON_FISH := {
	"crucian": {"name": "鯽魚", "price": 8},
	"carp": {"name": "鯉魚", "price": 10},
	"perch": {"name": "鱸魚", "price": 14},
	"eel": {"name": "鰻魚", "price": 18},
	"crab": {"name": "螃蟹", "price": 16},
	"shrimp": {"name": "蝦", "price": 12},
}
const RARE_FISH := {
	"goldfish_king": {"name": "金魚王", "price": 80,
		"material": "fish_material_goldfish_king"},
	"lantern_fish": {"name": "深海燈籠魚", "price": 100,
		"material": "fish_material_lantern_fish"},
	"electric_eel_fish": {"name": "電鰻魚", "price": 120,
		"material": "fish_material_electric_eel_fish"},
	"dragon_fish": {"name": "龍魚", "price": 150,
		"material": "fish_material_dragon_fish"},
}
const RODS := {
	"basic": {"name": "初級釣竿", "price": 50, "uses": 50,
		"rare_rate": 0.05},
	"mid": {"name": "中級釣竿", "price": 150, "uses": 80,
		"rare_rate": 0.10},
	"advanced": {"name": "高級釣竿", "price": 400, "uses": 120,
		"rare_rate": 0.18},
}

static func ensure_fishing(state: Dictionary) -> Dictionary:
	var fishing: Dictionary = state.get("fishing", {})
	if typeof(fishing) != TYPE_DICTIONARY:
		fishing = {}
	if not fishing.has("rod"):
		fishing["rod"] = {}
	state["fishing"] = fishing
	return fishing

static func rod(state: Dictionary) -> Dictionary:
	return ensure_fishing(state).get("rod", {})

static func bait_count(state: Dictionary) -> int:
	var n := 0
	for item in state.get("inventory", []):
		if str(item.get("type", "")) == "bait":
			n += 1
	return n

static func buy_rod(state: Dictionary, rod_id: String) -> Dictionary:
	if not RODS.has(rod_id):
		return {"ok": false, "error": "unknown rod"}
	var price := int(RODS[rod_id]["price"])
	if int(state.get("gold", 0)) < price:
		return {"ok": false, "error": "金幣不足", "price": price}
	state["gold"] = int(state["gold"]) - price
	var fishing := ensure_fishing(state)
	fishing["rod"] = {"rod_id": rod_id,
		"uses_left": int(RODS[rod_id]["uses"])}
	return {"ok": true, "price": price, "rod_id": rod_id,
		"uses": int(RODS[rod_id]["uses"])}

static func buy_bait(state: Dictionary, qty: int,
		params: Dictionary) -> Dictionary:
	var price := int(params.get("bait_price", 5)) * maxi(0, qty)
	if qty <= 0 or int(state.get("gold", 0)) < price:
		return {"ok": false, "error": "金幣不足或數量錯誤"}
	state["gold"] = int(state["gold"]) - price
	var inv: Array = state.get("inventory", [])
	for i in qty:
		inv.append({"type": "bait", "value":
			int(params.get("bait_price", 5))})
	state["inventory"] = inv
	return {"ok": true, "price": price, "bait": bait_count(state)}

static func rare_rate(state: Dictionary, period: String,
		use_bait: bool, params: Dictionary) -> float:
	var current := rod(state)
	if current.is_empty():
		return 0.0
	var rate := float(RODS[str(current["rod_id"])]["rare_rate"])
	if use_bait:
		rate += float(params.get("bait_rare_bonus", 0.05))
	if ActionPoints.is_night_period(period):
		rate += float(params.get("night_rare_bonus", 0.05))
	return clampf(rate, 0.0, 0.95)

## Cast: consumes one rod use (breaks at 0) and optional bait,
## rolls the fish, returns the pending tug-of-war judgement.
static func cast(state: Dictionary, period: String, use_bait: bool,
		params: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var fishing := ensure_fishing(state)
	var current: Dictionary = fishing.get("rod", {})
	if current.is_empty() or int(current.get("uses_left", 0)) <= 0:
		return {"ok": false, "error": "沒有釣竿，先向漁港NPC買"}
	if use_bait and bait_count(state) <= 0:
		return {"ok": false, "error": "沒有誘餌"}
	var rate := rare_rate(state, period, use_bait, params)
	current["uses_left"] = int(current["uses_left"]) - 1
	var broke := int(current["uses_left"]) <= 0
	if broke:
		fishing["rod"] = {}
	if use_bait:
		var inv: Array = state.get("inventory", [])
		for i in inv.size():
			if str(inv[i].get("type", "")) == "bait":
				inv.remove_at(i)
				break
		state["inventory"] = inv
	var rare := rng.randf() < rate
	var pool: Dictionary = RARE_FISH if rare else COMMON_FISH
	var ids := pool.keys()
	var fish_id := str(ids[rng.randi_range(0, ids.size() - 1)])
	var zone_width := float(params.get("tug_zone_rare", 0.18)) \
		if rare else float(params.get("tug_zone_common", 0.35))
	return {"ok": true, "fish_id": fish_id, "rare": rare,
		"fish_name": str(pool[fish_id]["name"]),
		"rare_rate": rate, "rod_broke": broke,
		"uses_left": 0 if broke else int(current["uses_left"]),
		"zone_center": rng.randf_range(zone_width / 2.0,
			1.0 - zone_width / 2.0),
		"zone_width": zone_width}

## Tug-of-war judgement: the marker position (0..1) must land in
## the zone; rarer fish have the smaller zone.
static func resolve_tug(state: Dictionary, pending: Dictionary,
		position: float) -> Dictionary:
	if not bool(pending.get("ok", false)):
		return {"ok": false, "error": "沒有待判定的魚"}
	var center := float(pending["zone_center"])
	var half := float(pending["zone_width"]) / 2.0
	if position < center - half or position > center + half:
		return {"ok": true, "caught": false,
			"fish_id": str(pending["fish_id"]),
			"fish_name": str(pending["fish_name"]),
			"rare": bool(pending["rare"])}
	var fish_id := str(pending["fish_id"])
	var rare := bool(pending["rare"])
	var pool: Dictionary = RARE_FISH if rare else COMMON_FISH
	var inv: Array = state.get("inventory", [])
	inv.append({"type": "fish", "fish_id": fish_id, "rare": rare,
		"value": int(pool[fish_id]["price"])})
	state["inventory"] = inv
	return {"ok": true, "caught": true, "fish_id": fish_id,
		"fish_name": str(pool[fish_id]["name"]), "rare": rare}

## Headless convenience: cast and land the marker dead centre.
static func auto_fish(state: Dictionary, period: String,
		use_bait: bool, params: Dictionary,
		rng: RandomNumberGenerator) -> Dictionary:
	var pending := cast(state, period, use_bait, params, rng)
	if not pending["ok"]:
		return pending
	var result := resolve_tug(state, pending,
		float(pending["zone_center"]))
	result["rod_broke"] = bool(pending["rod_broke"])
	result["uses_left"] = int(pending["uses_left"])
	return result

static func fish_counts(state: Dictionary) -> Dictionary:
	var counts := {}
	for item in state.get("inventory", []):
		if str(item.get("type", "")) == "fish":
			var fid := str(item["fish_id"])
			counts[fid] = int(counts.get(fid, 0)) + 1
	return counts

static func sell_fish(state: Dictionary, fish_id: String,
		qty: int) -> Dictionary:
	var pool: Dictionary = RARE_FISH if RARE_FISH.has(fish_id) \
		else COMMON_FISH
	if not pool.has(fish_id):
		return {"ok": false, "error": "unknown fish"}
	var inv: Array = state.get("inventory", [])
	var kept: Array = []
	var sold := 0
	for item in inv:
		if sold < qty and str(item.get("type", "")) == "fish" \
				and str(item.get("fish_id", "")) == fish_id:
			sold += 1
			continue
		kept.append(item)
	if sold <= 0:
		return {"ok": false, "error": "沒有這種魚"}
	state["inventory"] = kept
	var gained := sold * int(pool[fish_id]["price"])
	state["gold"] = int(state.get("gold", 0)) + gained
	return {"ok": true, "sold": sold, "gold_gained": gained}

static func sell_all_common(state: Dictionary) -> Dictionary:
	var total := 0
	var sold := 0
	for fish_id in COMMON_FISH:
		var r := sell_fish(state, fish_id, 999999)
		if r["ok"]:
			total += int(r["gold_gained"])
			sold += int(r["sold"])
	return {"ok": true, "sold": sold, "gold_gained": total}

## Rare fish dismantle into synthesis materials at the fishing NPC.
static func dismantle(state: Dictionary, fish_id: String) -> Dictionary:
	if not RARE_FISH.has(fish_id):
		return {"ok": false, "error": "只有稀有魚能拆素材"}
	var inv: Array = state.get("inventory", [])
	for i in inv.size():
		if str(inv[i].get("type", "")) == "fish" \
				and str(inv[i].get("fish_id", "")) == fish_id:
			inv.remove_at(i)
			var material := str(RARE_FISH[fish_id]["material"])
			inv.append({"type": "fish_material",
				"material_id": material, "fish_id": fish_id,
				"value": int(RARE_FISH[fish_id]["price"])})
			state["inventory"] = inv
			return {"ok": true, "material_id": material}
	return {"ok": false, "error": "沒有這隻稀有魚"}

static func material_count(state: Dictionary,
		material_id: String = "") -> int:
	var n := 0
	for item in state.get("inventory", []):
		if str(item.get("type", "")) == "fish_material" \
				and (material_id == "" or str(item.get(
					"material_id", "")) == material_id):
			n += 1
	return n
