extends RefCounted
## Stars + loyalty + rations (SDD §16.2, Batch E).
## Stars 0-5, thresholds 3/8/15/25/40 wins, loss counts half,
## +5% all stats per star (additive with other bonuses), tiny
## surprise bonus on star-up only ever upward.
## Loyalty 0-100, recruit 50; food / victory / paid ration raise,
## arrears / defeat / death lower; <30 refuses battle, <10 may
## flee, >=80 all stats +5%. Ration = unit_cost x0.4 gold/day
## (portions weak/lesser 1, strong 2, boss 3 shown for alignment).

const FOODS := {
	"vegetable": {"name": "蔬菜", "loyalty": 2},
	"rice": {"name": "稻米", "loyalty": 3},
	"wheat": {"name": "小麥", "loyalty": 3},
	"fruit": {"name": "水果", "loyalty": 5},
	"dry_food": {"name": "乾糧", "loyalty": 1},
	"onigiri": {"name": "飯糰", "loyalty": 2},
	"candied": {"name": "蜜餞", "loyalty": 3},
}
const RNG_FIELDS: Array = ["hp", "atk", "def", "speed",
	"crit_rate_pct", "crit_damage_pct", "hit_pct", "dodge_pct",
	"tenacity_pct"]
const SCALED_FIELDS: Array = ["hp", "atk", "def", "speed"]

static func thresholds(params: Dictionary) -> Array:
	return params.get("star_thresholds", [3, 8, 15, 25, 40])

static func stars_for_progress(progress: float,
		params: Dictionary) -> int:
	var stars := 0
	for t in thresholds(params):
		if progress >= float(t):
			stars += 1
	return mini(stars, 5)

static func star_bonus(stars: int, params: Dictionary) -> float:
	return float(clampi(stars, 0, 5)) \
		* float(params.get("star_bonus_per_star", 0.05))

static func clamp_loyalty(v: float) -> int:
	return clampi(int(round(v)), 0, 100)

static func loyalty_bonus(loyalty: int, params: Dictionary) -> float:
	if loyalty >= int(params.get("loyalty_high_threshold", 80)):
		return float(params.get("loyalty_high_bonus", 0.05))
	return 0.0

static func refuses_battle(ind: Dictionary, params: Dictionary) -> bool:
	return int(ind.get("loyalty", 50)) \
		< int(params.get("loyalty_refuse_threshold", 30))

static func flee_probability(ind: Dictionary,
		params: Dictionary) -> float:
	var threshold := int(params.get("loyalty_flee_threshold", 10))
	var loyalty := int(ind.get("loyalty", 50))
	if loyalty >= threshold:
		return 0.0
	return float(threshold - loyalty) / float(threshold) \
		* float(params.get("flee_max_prob", 0.5))

## Daily flee check for loyalty <10; returns true if it fled.
static func check_flee(ind: Dictionary, params: Dictionary,
		rng: RandomNumberGenerator) -> bool:
	var p := flee_probability(ind, params)
	return p > 0.0 and rng.randf() < p

## Additive stat multiplier: star + high-loyalty + surprise.
static func stat_multiplier(ind: Dictionary,
		params: Dictionary) -> float:
	return 1.0 + star_bonus(int(ind.get("stars", 0)), params) \
		+ loyalty_bonus(int(ind.get("loyalty", 50)), params) \
		+ float(ind.get("surprise_bonus", 0.0))

## Individual copy of a species dict with quality RNG, star/loyalty
## scaling applied (battle-ready). Chest drop rate never scaled.
static func apply_to_monster(monster: Dictionary, ind: Dictionary,
		params: Dictionary) -> Dictionary:
	var m: Dictionary = monster.duplicate(true)
	var quality: Dictionary = ind.get("quality", {})
	for field in RNG_FIELDS:
		if quality.has(field):
			m[field] = float(m[field]) * float(quality[field])
			if field.ends_with("_pct"):
				m[field] = clampf(float(m[field]), 0.0, 100.0)
	var mult := stat_multiplier(ind, params)
	for field in SCALED_FIELDS:
		m[field] = float(m[field]) * mult
	return m

static func quality_score(ind: Dictionary) -> float:
	var quality: Dictionary = ind.get("quality", {})
	if quality.is_empty():
		return 1.0
	var total := 0.0
	for field in quality:
		total += float(quality[field])
	return total / float(quality.size())

static func is_premium(ind: Dictionary, params: Dictionary) -> bool:
	return quality_score(ind) \
		>= float(params.get("premium_quality", 1.08))

## New recruited individual. Blind-box normal monsters start
## unrevealed; entering the barracks reveals quality (army.gd).
static func new_individual(monster: Dictionary, uid: int,
		params: Dictionary, rng: RandomNumberGenerator,
		opts: Dictionary = {}) -> Dictionary:
	var pct := float(params.get("individual_rng_pct", 0.10))
	var quality := {}
	for field in RNG_FIELDS:
		quality[field] = rng.randf_range(1.0 - pct, 1.0 + pct)
	var stars := int(opts.get("stars", 0))
	var th := thresholds(params)
	var progress := 0.0
	if stars > 0:
		progress = float(th[mini(stars, th.size()) - 1])
	var ind := {
		"uid": uid,
		"monster_id": str(monster["id"]),
		"stars": stars,
		"wins_progress": progress,
		"loyalty": int(params.get("loyalty_start", 50)),
		"quality": quality,
		"locked": false,
		"trash": false,
		"alive": true,
		"revealed": bool(opts.get("revealed", false)),
		"stamina": 100,
		"surprise_bonus": 0.0,
		"paid_price": int(opts.get("paid_price", 0)),
		"ration_discount_pct": float(opts.get("ration_discount_pct", 0.0)),
		"recruited_day": int(opts.get("day", 1)),
		"arrears_days": 0,
		"battles": 0,
		"wins": 0,
	}
	ind["premium"] = is_premium(ind, params)
	return ind

## Record one battle result for an individual: progress (win 1 /
## loss half), star-up (+ tiny surprise chance, upward only),
## loyalty (victory up, defeat down, own death extra down),
## stamina drain. Returns change summary.
static func record_result(ind: Dictionary, won: bool,
		params: Dictionary, rng: RandomNumberGenerator = null,
		died: bool = false) -> Dictionary:
	var before_stars := int(ind.get("stars", 0))
	ind["battles"] = int(ind.get("battles", 0)) + 1
	if won:
		ind["wins"] = int(ind.get("wins", 0)) + 1
		ind["wins_progress"] = float(ind.get("wins_progress", 0.0)) + 1.0
		ind["loyalty"] = clamp_loyalty(float(ind.get("loyalty", 50))
			+ float(params.get("loyalty_win", 3)))
	else:
		ind["wins_progress"] = float(ind.get("wins_progress", 0.0)) \
			+ float(params.get("loss_progress", 0.5))
		ind["loyalty"] = clamp_loyalty(float(ind.get("loyalty", 50))
			+ float(params.get("loyalty_loss", -2)))
	if died:
		ind["alive"] = false
		ind["loyalty"] = clamp_loyalty(float(ind.get("loyalty", 50))
			+ float(params.get("loyalty_death", -5)))
	ind["stamina"] = clampi(int(ind.get("stamina", 100)) - 20, 0, 100)
	var after_stars := stars_for_progress(
		float(ind["wins_progress"]), params)
	ind["stars"] = after_stars
	var surprise := 0.0
	if after_stars > before_stars and rng != null:
		if rng.randf() < float(params.get("surprise_chance", 0.03)):
			surprise = rng.randf_range(
				float(params.get("surprise_bonus_min", 0.01)),
				float(params.get("surprise_bonus_max", 0.03)))
			ind["surprise_bonus"] = float(ind.get("surprise_bonus", 0.0)) \
				+ surprise
	return {"stars_before": before_stars, "stars_after": after_stars,
		"starred_up": after_stars > before_stars,
		"surprise_bonus": surprise, "loyalty": int(ind["loyalty"])}

static func feed(ind: Dictionary, food_id: String) -> Dictionary:
	if not FOODS.has(food_id):
		return {"ok": false, "error": "unknown food"}
	var gain := int(FOODS[food_id]["loyalty"])
	ind["loyalty"] = clamp_loyalty(float(ind.get("loyalty", 50)) + gain)
	return {"ok": true, "gain": gain, "loyalty": int(ind["loyalty"])}

static func ration_portions(tier: String) -> int:
	match tier:
		"strong": return 2
		"boss": return 3
		_: return 1

## Daily ration gold for one individual (negotiated discount applies).
static func ration_cost(monster: Dictionary, ind: Dictionary,
		params: Dictionary) -> float:
	var base := float(monster["unit_cost"]) \
		* float(params.get("ration_cost_mult", 0.4))
	var discount := clampf(
		float(ind.get("ration_discount_pct", 0.0)), 0.0, 90.0)
	return base * (1.0 - discount / 100.0)

static func daily_ration_total(army: Array, by_id: Dictionary,
		params: Dictionary) -> int:
	var total := 0.0
	for ind in army:
		if not bool(ind.get("alive", true)):
			continue
		var m: Dictionary = by_id.get(str(ind["monster_id"]), {})
		if not m.is_empty():
			total += ration_cost(m, ind, params)
	return int(ceil(total))

## Sleep settlement: pay rations in army order while gold lasts;
## paid monsters gain loyalty, unpaid (arrears) lose loyalty and
## may flee when loyalty <10. Returns summary; gold never negative.
static func settle_rations(state: Dictionary, by_id: Dictionary,
		params: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var gold := int(state.get("gold", 0))
	var paid := 0
	var paid_count := 0
	var rations_used := 0
	var unpaid: Array = []
	var fled: Array = []
	var army: Array = state.get("army", [])
	for ind in army:
		if not bool(ind.get("alive", true)):
			continue
		var m: Dictionary = by_id.get(str(ind["monster_id"]), {})
		if m.is_empty():
			continue
		var cost := int(ceil(ration_cost(m, ind, params)))
		# Stocked ration items (shop, 5 gold) are eaten first:
		# portions weak/lesser 1, strong 2, boss 3 per day.
		var portions := ration_portions(str(m["tier"]))
		var inv: Array = state.get("inventory", [])
		var stocked := 0
		for item in inv:
			if str(item.get("type", "")) == "ration":
				stocked += 1
		if stocked >= portions:
			var kept_inv: Array = []
			var eaten := 0
			for item in inv:
				if eaten < portions \
						and str(item.get("type", "")) == "ration":
					eaten += 1
					continue
				kept_inv.append(item)
			state["inventory"] = kept_inv
			rations_used += eaten
			paid_count += 1
			ind["loyalty"] = clamp_loyalty(
				float(ind.get("loyalty", 50))
				+ float(params.get("loyalty_ration_paid", 2)))
			ind["arrears_days"] = 0
		elif gold >= cost:
			gold -= cost
			paid += cost
			paid_count += 1
			ind["loyalty"] = clamp_loyalty(
				float(ind.get("loyalty", 50))
				+ float(params.get("loyalty_ration_paid", 2)))
			ind["arrears_days"] = 0
		else:
			unpaid.append(int(ind["uid"]))
			ind["arrears_days"] = int(ind.get("arrears_days", 0)) + 1
			ind["loyalty"] = clamp_loyalty(
				float(ind.get("loyalty", 50))
				+ float(params.get("loyalty_arrears", -6)))
			if check_flee(ind, params, rng):
				fled.append(int(ind["uid"]))
	if not fled.is_empty():
		var kept: Array = []
		for ind in army:
			if not fled.has(int(ind["uid"])):
				kept.append(ind)
		state["army"] = kept
	state["gold"] = gold
	return {"paid": paid, "paid_count": paid_count,
		"rations_used": rations_used,
		"unpaid_uids": unpaid, "fled_uids": fled, "gold_left": gold}
