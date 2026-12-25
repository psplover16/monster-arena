extends RefCounted
## NPC audience card play (SDD §15.4):
## - NPC count = event tier 1/2/3/4; from tier 2 both sides have at
##   least one NPC bettor (tier 1 has a single NPC).
## - Each NPC holds 1-4 cards, plays at most one per match.
## - Pool = the 27 non-dice cards; card strength follows event tier.
## - Timing is staggered so NPCs never play at the same moment, and
##   the AI avoids wasting a card on an attribute that is already
##   covered by an equal-or-stronger active effect on that side.
## - When behind, buff own side; when ahead, hurt the opponent.
## - Plays are public: the UI announces them and the cashout price
##   reflects the effect once the animation ends (intervention_cards).
## Defaults mirror config/balance.cfg [npc_cards].

const Cards = preload("res://scripts/intervention_cards.gd")

const NPC_NAMES: Array = [
	{"name": "老賭客阿土", "look": "草帽・煙斗"},
	{"name": "貴婦羅莎", "look": "蕾絲扇・珍珠項鍊"},
	{"name": "退役騎士巴頓", "look": "舊鎧甲・披風"},
	{"name": "小販阿珠", "look": "圍裙・算盤"},
	{"name": "吟遊詩人路卡", "look": "魯特琴・羽毛帽"},
	{"name": "礦工大牛", "look": "礦燈・大鬍子"},
	{"name": "占卜師梅拉", "look": "水晶球・紫頭巾"},
	{"name": "漁夫老海", "look": "斗笠・魚簍"},
	{"name": "藥劑師青囊", "look": "藥箱・圓眼鏡"},
	{"name": "馬戲團小丑波波", "look": "紅鼻子・彩衣"},
	{"name": "守衛隊長鐵面", "look": "鐵面具・長槍"},
	{"name": "神秘斗篷客", "look": "黑斗篷・看不清臉"},
]
## Card-tier weights [weak, mid, strong, special] per event tier:
## higher-tier matches draw stronger hands.
const TIER_CARD_WEIGHTS := {
	1: [0.75, 0.20, 0.00, 0.05],
	2: [0.40, 0.40, 0.05, 0.15],
	3: [0.10, 0.40, 0.30, 0.20],
	4: [0.00, 0.20, 0.50, 0.30],
}
const CARD_TIER_ORDER: Array = ["weak", "mid", "strong", "special"]
const DEFAULT_FIRST_DECISION := 7.0
const DEFAULT_DECISION_GAP := 8.0
const BEHIND_THRESHOLD := 0.45
const AHEAD_THRESHOLD := 0.55

static func npc_count(event_tier: int) -> int:
	return clampi(event_tier, 1, 4)

## Generate the audience for a match. Deterministic from rng.
## npc = {id, name, look, side, hand:[card_id], played, decision_at,
##        retries}
static func generate_npcs(event_tier: int, rng: RandomNumberGenerator,
		params: Dictionary = {}) -> Array:
	var tier := clampi(event_tier, 1, 4)
	var count := npc_count(tier)
	var sides: Array = []
	if count == 1:
		sides = [rng.randi_range(0, 1)]
	else:
		# At least one bettor per side, rest random.
		var first := rng.randi_range(0, 1)
		sides = [first, 1 - first]
		for i in range(2, count):
			sides.append(rng.randi_range(0, 1))
	var order: Array = []
	for i in NPC_NAMES.size():
		order.append(i)
	for i in range(order.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = order[i]
		order[i] = order[j]
		order[j] = tmp
	var first_at := float(params.get("npc_first_decision_seconds",
		DEFAULT_FIRST_DECISION))
	var gap := float(params.get("npc_decision_gap_seconds",
		DEFAULT_DECISION_GAP))
	var npcs: Array = []
	for i in count:
		var who: Dictionary = NPC_NAMES[int(order[i])]
		npcs.append({
			"id": "npc_%d" % i, "name": str(who["name"]),
			"look": str(who["look"]), "side": int(sides[i]),
			"hand": roll_hand(tier, rng, params),
			"played": false, "played_card": "",
			# Staggered decision times: never two NPCs at once.
			"decision_at": first_at + float(i) * gap
				+ rng.randf_range(0.0, gap * 0.4),
			"retries": 0,
		})
	return npcs

static func roll_hand(event_tier: int, rng: RandomNumberGenerator,
		params: Dictionary = {}) -> Array:
	var size := rng.randi_range(1, 4)
	var hand: Array = []
	for i in size:
		hand.append(roll_npc_card(event_tier, rng, params))
	return hand

static func roll_npc_card(event_tier: int, rng: RandomNumberGenerator,
		params: Dictionary = {}) -> String:
	var weights: Array = TIER_CARD_WEIGHTS[clampi(event_tier, 1, 4)]
	var roll := rng.randf()
	var acc := 0.0
	var tier := "weak"
	for i in weights.size():
		acc += float(weights[i])
		if roll < acc:
			tier = CARD_TIER_ORDER[i]
			break
	var pool := Cards.cards_of_tier(tier, params)
	return str(pool[rng.randi_range(0, pool.size() - 1)]["id"])

## Strength score of a card for AI choice / tier checks.
static func card_strength(card: Dictionary) -> float:
	match str(card["kind"]):
		"attr":
			return float(card["value"]) * sqrt(float(card["duration"])) \
				* float(Cards.ATTR_POWER_WEIGHT[card["attr"]])
		"special":
			return 0.35
	return 0.0

## Decide a play. context: {win_rate_a, effects, now, hp_frac:[a,b]}.
## Returns {} to hold (every option would be wasted right now), else
## {card_id, side, sign, reason}. Pure: does not mutate the npc.
static func decide(npc: Dictionary, context: Dictionary,
		params: Dictionary = {}) -> Dictionary:
	if bool(npc.get("played", false)):
		return {}
	var own_side := int(npc["side"])
	var opp_side := 1 - own_side
	var wr_a := float(context.get("win_rate_a", 0.5))
	var own_wr := wr_a if own_side == 0 else 1.0 - wr_a
	var effects: Array = context.get("effects", [])
	var now := float(context.get("now", 0.0))
	var hp_frac: Array = context.get("hp_frac", [1.0, 1.0])
	var mode := "buff_own"
	if own_wr > AHEAD_THRESHOLD:
		mode = "hurt_opp"
	var best: Dictionary = {}
	var best_score := -1.0
	for card_id in npc["hand"]:
		var card := Cards.card_by_id(str(card_id), params)
		if card.is_empty() or str(card_id) == Cards.DICE_ID:
			continue
		var option := _option_for(card, mode, own_side, opp_side,
			float(hp_frac[own_side]))
		if option.is_empty():
			continue
		# Avoid same-attribute waste: never play into an active effect
		# of equal or greater magnitude on the target side.
		if str(card["kind"]) == "attr":
			var signed := float(card["value"]) * float(option["sign"])
			var current := Cards.active_bonus(effects,
				int(option["side"]), str(card["attr"]), now)
			if absf(current) >= absf(signed) - 0.0001 \
					and signf(current) == signf(signed):
				continue
			# Also skip if another NPC already scheduled the same
			# attribute on that side (animation not finished yet).
			var scheduled := false
			for e in effects:
				if int(e.get("side", -1)) == int(option["side"]) \
						and str(e.get("attr", "")) == str(card["attr"]) \
						and float(e["starts_at"]) > now \
						and absf(float(e["value"])) >= absf(signed) - 0.0001:
					scheduled = true
					break
			if scheduled:
				continue
		var score := card_strength(card) * float(option["fit"])
		if score > best_score:
			best_score = score
			best = {"card_id": str(card_id), "side": int(option["side"]),
				"sign": int(option["sign"]), "reason": mode}
	return best

## Map a card to (target side, sign, fit) for the current mode.
## fit < 1 deprioritises situational specials.
static func _option_for(card: Dictionary, mode: String, own_side: int,
		opp_side: int, own_hp_frac: float) -> Dictionary:
	if str(card["kind"]) == "attr":
		if mode == "hurt_opp":
			return {"side": opp_side, "sign": -1, "fit": 1.0}
		return {"side": own_side, "sign": 1, "fit": 1.0}
	match str(card.get("special", "")):
		"heal":
			if own_hp_frac > 0.92:
				return {"side": own_side, "sign": 1, "fit": 0.25}
			return {"side": own_side, "sign": 1,
				"fit": 1.2 if mode == "buff_own" else 0.7}
		"cd_shorten", "cd_reset":
			return {"side": own_side, "sign": 1,
				"fit": 1.0 if mode == "buff_own" else 0.6}
		"skill_delay":
			return {"side": opp_side, "sign": -1,
				"fit": 1.1 if mode == "hurt_opp" else 0.8}
		"extra_chests", "weather_mutation":
			# Neutral chaos cards: last resort filler.
			return {"side": own_side, "sign": 1, "fit": 0.3}
	return {}

## Mark an NPC as having played (one card per match, hard limit).
static func mark_played(npc: Dictionary, card_id: String) -> bool:
	if bool(npc.get("played", false)):
		return false
	npc["played"] = true
	npc["played_card"] = card_id
	var hand: Array = npc["hand"]
	hand.erase(card_id)
	npc["hand"] = hand
	return true

## Broker interface shape (Batch B): [{name, side, cards:[names]}].
static func hands_for_broker(npcs: Array,
		params: Dictionary = {}) -> Array:
	var out: Array = []
	for npc in npcs:
		var names: Array = []
		for card_id in npc["hand"]:
			var card := Cards.card_by_id(str(card_id), params)
			if not card.is_empty():
				names.append(str(card["name"]))
		out.append({"name": str(npc["name"]), "side": int(npc["side"]),
			"cards": names})
	return out

static func describe_npcs(npcs: Array) -> String:
	var parts: Array = []
	for npc in npcs:
		parts.append("%s（押%s%s）" % [npc["name"],
			"左隊" if int(npc["side"]) == 0 else "右隊",
			"・已貼卡" if bool(npc["played"]) else ""])
	return "NPC觀眾：" + "、".join(parts)

## Headless full-match NPC simulation for invariant checks: random
## win-rate walk, staggered decisions, retries when holding.
## Returns {npcs, plays:[{npc_id, card_id, side, sign, at, reason}],
##          effects} using a real CardMatch so stacking rules apply.
static func simulate_match(event_tier: int, rng: RandomNumberGenerator,
		params: Dictionary = {}, duration: float = 90.0) -> Dictionary:
	var npcs := generate_npcs(event_tier, rng, params)
	var card_match = Cards.CardMatch.new(params)
	var plays: Array = []
	var wr_a := rng.randf_range(0.35, 0.65)
	var now := 0.0
	while now < duration:
		now += 1.0
		wr_a = clampf(wr_a + rng.randf_range(-0.06, 0.06), 0.05, 0.95)
		for npc in npcs:
			if bool(npc["played"]) or now < float(npc["decision_at"]):
				continue
			var hp := [clampf(1.0 - now / duration
				+ rng.randf_range(-0.1, 0.1), 0.1, 1.0),
				clampf(1.0 - now / duration
				+ rng.randf_range(-0.1, 0.1), 0.1, 1.0)]
			var decision := decide(npc, {"win_rate_a": wr_a,
				"effects": card_match.effects, "now": now,
				"hp_frac": hp}, params)
			if decision.is_empty():
				npc["retries"] = int(npc["retries"]) + 1
				npc["decision_at"] = now + 5.0  # hold, retry later
				continue
			var r: Dictionary = card_match.play_npc(
				str(decision["card_id"]), int(decision["side"]),
				int(decision["sign"]), now, rng, str(npc["name"]),
				"sunny")
			if r["ok"] and mark_played(npc, str(decision["card_id"])):
				plays.append({"npc_id": str(npc["id"]),
					"npc_name": str(npc["name"]),
					"card_id": str(decision["card_id"]),
					"side": int(decision["side"]),
					"sign": int(decision["sign"]), "at": now,
					"reason": str(decision["reason"]),
					"own_side": int(npc["side"])})
	return {"npcs": npcs, "plays": plays, "effects": card_match.effects,
		"card_match": card_match}
