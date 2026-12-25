extends RefCounted
## Intervention cards (SDD §15.3, planning ruling 2026-12-25): 28 cards.
## - 7 attributes x 3 tiers (weak-long 20s / mid 10s / strong-short 5s),
##   sign flips: a card can buff or debuff either side.
## - 6 special cards + 1 five-dice card (shop 10000, ultra rare).
## - Player: max 1 card per match; the match keeps running during the
##   play animation and the effect (and cashout price) only updates
##   after the animation ends. Dice animation is longer.
## - Stacking: same attribute + same side active at once takes the
##   strongest (largest magnitude); when the short strong card expires
##   the longer weaker card takes over again. Different attributes add.
## Percentage semantics: attack / defense / speed / crit_damage are
## relative multipliers (x(1+bonus), additive with synergy/counter/
## weather in combat); crit_rate / hit / tenacity are percentage
## points (tenacity still capped at 50% by combat.status_duration).
## Defaults mirror config/balance.cfg [intervention_cards].

const ATTRS: Array = ["attack", "crit_rate", "crit_damage", "speed",
	"hit", "defense", "tenacity"]
const ATTR_NAMES := {
	"attack": "攻擊力", "crit_rate": "暴率", "crit_damage": "暴傷",
	"speed": "移動速度", "hit": "命中", "defense": "防禦",
	"tenacity": "韌性",
}
const ATTR_SHORT := {
	"attack": "攻擊", "crit_rate": "暴率", "crit_damage": "暴傷",
	"speed": "移速", "hit": "命中", "defense": "防禦", "tenacity": "韌性",
}
## Tier order: weak-long / mid / strong-short.
const TIERS: Array = ["weak", "mid", "strong"]
const TIER_NAMES := {"weak": "弱長", "mid": "中檔", "strong": "強短"}
const TIER_DURATIONS := {"weak": 20.0, "mid": 10.0, "strong": 5.0}
const TIER_PRICES := {"weak": 300, "mid": 600, "strong": 1200}
const ATTR_VALUES := {
	"attack": [0.05, 0.10, 0.20],
	"crit_rate": [0.05, 0.10, 0.20],
	"crit_damage": [0.15, 0.30, 0.60],
	"speed": [0.08, 0.15, 0.30],
	"hit": [0.05, 0.10, 0.20],
	"defense": [0.05, 0.10, 0.20],
	"tenacity": [0.10, 0.20, 0.40],
}
## How much each attribute moves the live win-rate estimate (cashout
## reflection). Direction is what matters most; magnitudes are the
## expected-damage contribution of each attribute.
const ATTR_POWER_WEIGHT := {
	"attack": 1.0, "crit_rate": 0.5, "crit_damage": 0.2, "speed": 0.3,
	"hit": 0.8, "defense": 0.6, "tenacity": 0.2,
}
const SPECIALS: Array = [
	{"id": "special_heal", "special": "heal", "name": "回血卡",
		"price": 600, "desc": "目標邊存活小隊回復最大血量10%"},
	{"id": "special_cd_shorten", "special": "cd_shorten",
		"name": "CD縮短卡", "price": 500,
		"desc": "目標邊技能剩餘冷卻縮短30%"},
	{"id": "special_skill_delay", "special": "skill_delay",
		"name": "技能延遲卡", "price": 500,
		"desc": "目標邊技能延遲3秒"},
	{"id": "special_extra_chests", "special": "extra_chests",
		"name": "多掉寶箱卡", "price": 700, "desc": "場上多掉3個寶箱"},
	{"id": "special_weather_mutation", "special": "weather_mutation",
		"name": "天氣突變卡", "price": 800,
		"desc": "天氣立刻隨機突變（不算情報販子說謊）"},
	{"id": "special_cd_reset", "special": "cd_reset", "name": "CD重置卡",
		"price": 1000, "desc": "目標邊技能冷卻立刻重置就緒"},
]
const DICE_ID := "dice_card"
const DICE_PRICE := 10000
const DICE_VALUES: Array = [0.02, 0.05, 0.10, 0.15, 0.25, 0.40]
## Seconds die faces 1-6; -1 = until the match ends.
const DICE_DURATIONS: Array = [0.0, 5.0, 10.0, 15.0, 25.0, -1.0]
const DEFAULT_ANIM_SECONDS := 1.2
const DEFAULT_DICE_ANIM_SECONDS := 2.5
const WEATHERS: Array = ["sunny", "rain", "fog", "thunderstorm", "wind"]

# ---------- card catalogue ----------
static func all_cards(params: Dictionary = {}) -> Array:
	var out: Array = []
	for attr in ATTRS:
		for ti in TIERS.size():
			var tier: String = TIERS[ti]
			var value := float(ATTR_VALUES[attr][ti])
			var duration := float(params.get(
				"card_duration_" + tier, TIER_DURATIONS[tier]))
			out.append({
				"id": "%s_%s" % [attr, tier], "kind": "attr",
				"attr": attr, "tier": tier,
				"name": "%s卡（%s）" % [ATTR_NAMES[attr], TIER_NAMES[tier]],
				"short_name": "%s・%s" % [ATTR_SHORT[attr],
					TIER_NAMES[tier].substr(0, 1)],
				"value": value, "duration": duration,
				"price": int(params.get("card_price_" + tier,
					TIER_PRICES[tier])),
				"desc": "目標邊%s %+d%%，持續%d秒（可正負翻轉）" % [
					ATTR_NAMES[attr], int(round(value * 100.0)),
					int(duration)],
			})
	for s in SPECIALS:
		var card: Dictionary = s.duplicate(true)
		card["kind"] = "special"
		card["attr"] = ""
		card["tier"] = "special"
		card["value"] = 0.0
		card["duration"] = 0.0
		card["short_name"] = str(s["name"]).trim_suffix("卡")
		card["price"] = int(params.get(
			"card_price_" + str(s["special"]), int(s["price"])))
		out.append(card)
	out.append({
		"id": DICE_ID, "kind": "dice", "attr": "", "tier": "dice",
		"name": "五色骰子卡", "short_name": "骰子卡", "value": 0.0,
		"duration": 0.0,
		"price": int(params.get("card_price_dice", DICE_PRICE)),
		"desc": "五顆骰子定屬性／給誰／數值／正負／秒數，終極翻盤",
	})
	return out

static func card_by_id(card_id: String, params: Dictionary = {}) -> Dictionary:
	for c in all_cards(params):
		if str(c["id"]) == card_id:
			return c
	return {}

static func is_valid_card(card_id: String) -> bool:
	return not card_by_id(card_id).is_empty()

## NPC pool: the same 28 cards minus the dice card (SDD §15.4).
static func npc_pool(params: Dictionary = {}) -> Array:
	var out: Array = []
	for c in all_cards(params):
		if str(c["id"]) != DICE_ID:
			out.append(c)
	return out

static func cards_of_tier(tier: String, params: Dictionary = {}) -> Array:
	var out: Array = []
	for c in all_cards(params):
		if str(c["tier"]) == tier:
			out.append(c)
	return out

# ---------- chest drops / collection ----------
## Which card a chest gives (SDD §10.3 rates decide IF a card drops;
## this decides WHICH): mid chest = weak-long, high = mid/special,
## special = strong/special and the dice card at ultra-low rate.
static func roll_chest_card(grade: String, rng: RandomNumberGenerator,
		params: Dictionary = {}) -> String:
	var pool: Array = []
	match grade:
		"mid":
			pool = cards_of_tier("weak", params)
		"high":
			pool = cards_of_tier("mid", params) if rng.randf() < 0.7 \
				else cards_of_tier("special", params)
		"special":
			var roll := rng.randf()
			var dice_rate := float(params.get("card_dice_chest_rate", 0.02))
			if roll < dice_rate:
				return DICE_ID
			pool = cards_of_tier("strong", params) \
				if roll < dice_rate + 0.55 \
				else cards_of_tier("special", params)
		_:
			pool = cards_of_tier("weak", params)
	return str(pool[rng.randi_range(0, pool.size() - 1)]["id"])

## Inventory items are {type:"card", card_id, grade}; usable in match.
static func add_to_inventory(inventory: Array, card_id: String,
		grade: String = "") -> void:
	inventory.append({"type": "card", "card_id": card_id, "grade": grade})

static func count_owned(inventory: Array, card_id: String) -> int:
	var n := 0
	for item in inventory:
		if typeof(item) == TYPE_DICTIONARY \
				and str(item.get("type", "")) == "card" \
				and str(item.get("card_id", "")) == card_id:
			n += 1
	return n

static func consume_one(inventory: Array, card_id: String) -> bool:
	for i in inventory.size():
		var item = inventory[i]
		if typeof(item) == TYPE_DICTIONARY \
				and str(item.get("type", "")) == "card" \
				and str(item.get("card_id", "")) == card_id:
			inventory.remove_at(i)
			return true
	return false

## [{card_id, count, card}] for the hand UI, catalogue order.
static func owned_summary(inventory: Array,
		params: Dictionary = {}) -> Array:
	var out: Array = []
	for c in all_cards(params):
		var n := count_owned(inventory, str(c["id"]))
		if n > 0:
			out.append({"card_id": str(c["id"]), "count": n, "card": c})
	return out

## Segment-1 saves hold card items without card_id (collected, unusable
## then). Assign each a real card by its chest grade so the collection
## becomes usable now; returns how many were migrated.
static func migrate_inventory(inventory: Array,
		rng: RandomNumberGenerator) -> int:
	var changed := 0
	for item in inventory:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		if str(item.get("type", "")) != "card":
			continue
		if is_valid_card(str(item.get("card_id", ""))):
			continue
		item["card_id"] = roll_chest_card(
			str(item.get("grade", "mid")), rng)
		changed += 1
	return changed

# ---------- dice card ----------
## Five dice revealed in order: attribute / who (50-50) / value die
## 1-6 -> +2/5/10/15/25/40% / sign / seconds die 0/5/10/15/25/end.
static func roll_dice(rng: RandomNumberGenerator) -> Dictionary:
	var attr_idx := rng.randi_range(0, ATTRS.size() - 1)
	var side := rng.randi_range(0, 1)
	var value_face := rng.randi_range(1, 6)
	var sign := 1 if rng.randf() < 0.5 else -1
	var duration_face := rng.randi_range(1, 6)
	return {
		"attr": ATTRS[attr_idx], "side": side,
		"value": float(DICE_VALUES[value_face - 1]), "sign": sign,
		"duration": float(DICE_DURATIONS[duration_face - 1]),
		"faces": [attr_idx + 1, side + 1, value_face,
			1 if sign > 0 else 2, duration_face],
	}

static func describe_dice(dice: Dictionary) -> String:
	var dur := float(dice["duration"])
	var dur_text := "到比賽結束" if dur < 0.0 else "%d秒" % int(dur)
	return "骰子卡：%s%s %+d%%，持續%s" % [
		"左隊" if int(dice["side"]) == 0 else "右隊",
		ATTR_NAMES[dice["attr"]],
		int(dice["sign"]) * int(round(float(dice["value"]) * 100.0)),
		dur_text]

static func animation_seconds(card: Dictionary,
		params: Dictionary = {}) -> float:
	if str(card.get("kind", "")) == "dice":
		return float(params.get("card_dice_anim_seconds",
			DEFAULT_DICE_ANIM_SECONDS))
	return float(params.get("card_anim_seconds", DEFAULT_ANIM_SECONDS))

# ---------- effects & stacking ----------
## Build the scheduled effect for a played card. effective_at is when
## the animation ends; nothing applies before that. sign flips attr
## cards; specials carry their own semantics (side = target side).
static func make_effect(card: Dictionary, side: int, sign: int,
		effective_at: float, source: String, dice: Dictionary = {},
		new_weather: String = "") -> Dictionary:
	var effect := {
		"card_id": str(card["id"]), "card_name": str(card["name"]),
		"kind": str(card["kind"]), "source": source,
		"side": side, "sign": sign, "starts_at": effective_at,
		"ends_at": effective_at, "attr": "", "value": 0.0,
		"special": "", "new_weather": new_weather, "dice": dice,
	}
	match str(card["kind"]):
		"attr":
			effect["attr"] = str(card["attr"])
			effect["value"] = float(card["value"]) * float(sign)
			effect["ends_at"] = effective_at + float(card["duration"])
		"special":
			effect["special"] = str(card["special"])
		"dice":
			effect["side"] = int(dice["side"])
			effect["sign"] = int(dice["sign"])
			effect["attr"] = str(dice["attr"])
			effect["value"] = float(dice["value"]) * float(dice["sign"])
			var dur := float(dice["duration"])
			effect["ends_at"] = -1.0 if dur < 0.0 else effective_at + dur
	return effect

static func effect_active(effect: Dictionary, now: float) -> bool:
	if now < float(effect["starts_at"]) - 0.0001:
		return false
	var ends := float(effect["ends_at"])
	return ends < 0.0 or now < ends - 0.0001

## Stacking rule: same side + same attribute -> strongest magnitude
## wins; weaker longer cards resume after the strong one expires.
static func active_bonus(effects: Array, side: int, attr: String,
		now: float) -> float:
	var best := 0.0
	for e in effects:
		if int(e.get("side", -1)) != side:
			continue
		if str(e.get("attr", "")) != attr:
			continue
		if not effect_active(e, now):
			continue
		if absf(float(e["value"])) > absf(best):
			best = float(e["value"])
	return best

static func active_effects(effects: Array, now: float) -> Array:
	var out: Array = []
	for e in effects:
		if str(e.get("attr", "")) != "" and effect_active(e, now) \
				and absf(active_bonus(effects, int(e["side"]),
					str(e["attr"]), now) - float(e["value"])) < 0.0001:
			out.append(e)
	return out

## Live power multiplier of a side from active card effects; used to
## reflect cards in the cashout price the moment they take effect.
static func power_factor(effects: Array, side: int, now: float) -> float:
	var total := 0.0
	for attr in ATTRS:
		total += active_bonus(effects, side, attr, now) \
			* float(ATTR_POWER_WEIGHT[attr])
	return clampf(1.0 + total, 0.5, 1.8)

static func adjusted_win_rate(base_wr_a: float, effects: Array,
		now: float) -> float:
	var pa := clampf(base_wr_a, 0.001, 0.999) \
		* power_factor(effects, 0, now)
	var pb := (1.0 - clampf(base_wr_a, 0.001, 0.999)) \
		* power_factor(effects, 1, now)
	if pa + pb <= 0.0:
		return 0.5
	return clampf(pa / (pa + pb), 0.01, 0.99)

static func describe_effect(effect: Dictionary) -> String:
	if str(effect.get("kind", "")) == "dice" \
			and not (effect.get("dice", {}) as Dictionary).is_empty():
		return describe_dice(effect["dice"])
	var side_text := "左隊" if int(effect["side"]) == 0 else "右隊"
	if str(effect.get("attr", "")) != "":
		return "%s%s %+d%%" % [side_text, ATTR_NAMES[effect["attr"]],
			int(round(float(effect["value"]) * 100.0))]
	match str(effect.get("special", "")):
		"heal": return "%s回血10%%" % side_text
		"cd_shorten": return "%s技能CD縮短30%%" % side_text
		"skill_delay": return "%s技能延遲3秒" % side_text
		"extra_chests": return "多掉3個寶箱"
		"weather_mutation": return "天氣突變"
		"cd_reset": return "%s技能CD重置" % side_text
	return str(effect.get("card_name", ""))

static func roll_mutated_weather(current: String,
		rng: RandomNumberGenerator) -> String:
	var options: Array = WEATHERS.duplicate()
	options.erase(current)
	return str(options[rng.randi_range(0, options.size() - 1)])


## Per-match card state: scheduled effects + play log. The player may
## play at most one card per match (SDD §15.3); NPC limits live in
## npc_cards.gd. Effects are plain dicts the battle sim consumes.
class CardMatch:
	var params: Dictionary
	var effects: Array = []
	var plays: Array = []  # {source, card_id, card_name, at, effective_at, text}
	var player_played: bool = false

	func _init(p_params: Dictionary = {}) -> void:
		params = p_params

	func reset() -> void:
		effects = []
		plays = []
		player_played = false

	## Player plays a card at match time `now`; it takes effect after
	## the animation. Dice outcome is rolled now (revealed during the
	## longer animation) so the battle re-simulation stays seeded.
	func play_player(card_id: String, side: int, sign: int, now: float,
			rng: RandomNumberGenerator,
			current_weather: String = "") -> Dictionary:
		if player_played:
			return {"ok": false, "error": "player already played a card"}
		var card := InterventionCardsRef.card_by_id(card_id, params)
		if card.is_empty():
			return {"ok": false, "error": "unknown card"}
		var r := _schedule(card, side, sign, now, "player", rng,
			current_weather)
		if r["ok"]:
			player_played = true
		return r

	func play_npc(card_id: String, side: int, sign: int, now: float,
			rng: RandomNumberGenerator, npc_name: String = "",
			current_weather: String = "") -> Dictionary:
		var card := InterventionCardsRef.card_by_id(card_id, params)
		if card.is_empty():
			return {"ok": false, "error": "unknown card"}
		if card_id == InterventionCardsRef.DICE_ID:
			return {"ok": false, "error": "npc cannot play dice card"}
		return _schedule(card, side, sign, now, "npc:" + npc_name, rng,
			current_weather)

	func _schedule(card: Dictionary, side: int, sign: int, now: float,
			source: String, rng: RandomNumberGenerator,
			current_weather: String) -> Dictionary:
		var anim := InterventionCardsRef.animation_seconds(card, params)
		var effective_at := now + anim
		var dice: Dictionary = {}
		if str(card["kind"]) == "dice":
			dice = InterventionCardsRef.roll_dice(rng)
		var new_weather := ""
		if str(card.get("special", "")) == "weather_mutation":
			new_weather = InterventionCardsRef.roll_mutated_weather(
				current_weather, rng)
		var effect := InterventionCardsRef.make_effect(card, side, sign,
			effective_at, source, dice, new_weather)
		effects.append(effect)
		var text := InterventionCardsRef.describe_effect(effect)
		plays.append({"source": source, "card_id": str(card["id"]),
			"card_name": str(card["name"]), "at": now,
			"effective_at": effective_at, "text": text})
		return {"ok": true, "effect": effect, "effective_at": effective_at,
			"anim_seconds": anim, "text": text, "dice": dice}

	func bonus(side: int, attr: String, now: float) -> float:
		return InterventionCardsRef.active_bonus(effects, side, attr, now)

	func summary_text() -> String:
		if plays.is_empty():
			return "本場無人貼卡"
		var parts: Array = []
		for p in plays:
			var who := "玩家" if str(p["source"]) == "player" \
				else str(p["source"]).trim_prefix("npc:")
			parts.append("%s貼%s（%s）" % [who, p["card_name"], p["text"]])
		return "本場貼卡：" + "；".join(parts)


## Self-reference for the inner class (GDScript inner classes cannot
## call the outer script's statics unqualified in all contexts).
const InterventionCardsRef = preload("res://scripts/intervention_cards.gd")
