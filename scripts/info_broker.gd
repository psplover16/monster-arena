extends RefCounted
## Info brokers (SDD §15.2, planning doc "情報販子"):
## - Pool of 6 named brokers with distinct looks; 1-3 show up per day.
## - Three honesty tiers, 2 brokers each: honest/expensive fake 5%,
##   middle 15%, cheap liar 35%. Price factors 1.0 / 0.7 / 0.4 put the
##   hidden-state price at 50 / 35 / 20, matching the suggested
##   20-50 range (SDD §17 item 35 alignment).
## - NO reputation record anywhere: nothing here stores or exposes a
##   broker's track record; the player must remember who lied.
## - Post-match the player character mutters who lied (reveal_lines).
## - Info kinds: hidden_state / skill_cd / weather_forecast /
##   npc_hand (Batch C: real NPC hands from npc_cards.gd) / counter.
## - Base prices: hidden 50, npc_hand 80, counter 30 (ruling),
##   skill_cd 120 and weather 80 (tops of the suggested 50-120 /
##   30-80 ranges, so honest brokers charge the range top).
##   Event-tier multiplier x1/3/10/30, in-match x1.5.
## - Brokers sit inside the arena: buying costs NO action points.
## - Weather forecast = today remaining periods + tomorrow all day,
##   bought once. One fake roll for the whole sheet; if fake, 1-2
##   periods are wrong and the rest are right. Buying from two brokers
##   keeps both sheets side by side, labelled, never overwritten.
##   A weather-mutation card (Batch C) never counts as lying.
## Defaults mirror config/balance.cfg [info_broker].

const HiddenState = preload("res://scripts/hidden_state.gd")
const Cards = preload("res://scripts/intervention_cards.gd")
const Power = preload("res://scripts/power.gd")
const Weather = preload("res://scripts/weather.gd")

const KINDS: Array = ["hidden_state", "skill_cd", "weather_forecast",
	"npc_hand", "counter"]
const KIND_NAMES := {
	"hidden_state": "隱藏狀態", "skill_cd": "技能冷卻",
	"weather_forecast": "天氣預報", "npc_hand": "NPC手牌",
	"counter": "相剋情報",
}
const KIND_BASE_PRICE := {
	"hidden_state": 50, "npc_hand": 80, "counter": 30,
	"skill_cd": 120, "weather_forecast": 80,
}
const TIER_FAKE_RATE := {"honest": 0.05, "middle": 0.15, "cheap": 0.35}
const TIER_PRICE_FACTOR := {"honest": 1.0, "middle": 0.7, "cheap": 0.4}
const TIER_MULTIPLIERS: Array = [1, 3, 10, 30]
const DEFAULT_IN_MATCH_MULT := 1.5
const WEATHER_NAMES := {"sunny": "大晴天", "rain": "雨天", "fog": "霧天",
	"thunderstorm": "雷暴", "wind": "強風"}
const PERIOD_NAMES := {"dawn": "清晨", "morning": "早上", "noon": "中午",
	"afternoon": "下午", "dusk": "傍晚", "night": "夜晚",
	"midnight": "深夜"}
## Real card names a lying broker may invent (Batch C: the 28-card
## pool; a fake report may even claim the dice card NPCs never hold).
const NPC_CARD_PLACEHOLDERS: Array = ["攻擊力卡（強短）", "防禦卡（中檔）",
	"暴率卡（弱長）", "移動速度卡（中檔）", "命中卡（強短）", "回血卡",
	"CD縮短卡", "天氣突變卡", "五色骰子卡"]

## The pool. "look" is the at-a-glance visual difference for the UI;
## tier is internal - the UI shows name/look/prices, never the tier.
const POOL: Array = [
	{"id": "broker_old_chen", "name": "老陳", "tier": "honest",
		"look": "白鬍子・圓框眼鏡", "color": Color(0.92, 0.88, 0.75)},
	{"id": "broker_madam_lan", "name": "蘭夫人", "tier": "honest",
		"look": "紫色禮帽・羽毛扇", "color": Color(0.72, 0.5, 0.95)},
	{"id": "broker_one_eye", "name": "獨眼阿海", "tier": "middle",
		"look": "眼罩・藍頭巾", "color": Color(0.35, 0.6, 0.95)},
	{"id": "broker_twins_sister", "name": "雙胞胎阿珍", "tier": "middle",
		"look": "紅蝴蝶結・雀斑", "color": Color(0.95, 0.5, 0.55)},
	{"id": "broker_skinny_monkey", "name": "瘦猴子", "tier": "cheap",
		"look": "尖下巴・破斗篷", "color": Color(0.55, 0.8, 0.45)},
	{"id": "broker_gold_tooth", "name": "金牙阿福", "tier": "cheap",
		"look": "金牙・花襯衫", "color": Color(0.98, 0.8, 0.3)},
]

var params: Dictionary
var rng := RandomNumberGenerator.new()
var purchases: Array = []  # this session's buys, for reveal

func _init(p_params: Dictionary = {}, seed_value: int = 1) -> void:
	params = p_params
	rng.seed = int(hash("%d:info_broker" % seed_value))

# ---------- pool / daily roster ----------
static func pool() -> Array:
	return POOL.duplicate(true)

static func broker_by_id(broker_id: String) -> Dictionary:
	for b in POOL:
		if str(b["id"]) == broker_id:
			return b.duplicate(true)
	return {}

## 1-3 distinct brokers for a day, deterministic from the day seed.
static func brokers_for_day(day_seed: int, day: int) -> Array:
	var day_rng := RandomNumberGenerator.new()
	day_rng.seed = int(hash("%d:%d:brokers" % [day_seed, day]))
	return daily_brokers(day_rng)

static func daily_brokers(day_rng: RandomNumberGenerator) -> Array:
	var count := day_rng.randi_range(1, 3)
	var order: Array = []
	for i in POOL.size():
		order.append(i)
	for i in range(order.size() - 1, 0, -1):
		var j := day_rng.randi_range(0, i)
		var tmp = order[i]
		order[i] = order[j]
		order[j] = tmp
	var out: Array = []
	for n in count:
		out.append(POOL[int(order[n])].duplicate(true))
	return out

static func fake_rate(broker: Dictionary, p_params: Dictionary = {}) -> float:
	var key := "info_fake_rate_" + str(broker["tier"])
	return float(p_params.get(key, TIER_FAKE_RATE[broker["tier"]]))

static func roll_is_fake(broker: Dictionary, roll_rng: RandomNumberGenerator,
		p_params: Dictionary = {}) -> bool:
	return roll_rng.randf() < fake_rate(broker, p_params)

# ---------- pricing ----------
## price = round(base x broker factor x tier multiplier x in-match 1.5)
static func price_for(broker: Dictionary, kind: String, event_tier: int,
		in_match: bool, p_params: Dictionary = {}) -> int:
	var base := float(p_params.get("info_base_" + kind,
		KIND_BASE_PRICE.get(kind, 50)))
	var factor := float(p_params.get(
		"info_price_factor_" + str(broker["tier"]),
		TIER_PRICE_FACTOR[broker["tier"]]))
	var tier_mult := float(TIER_MULTIPLIERS[clampi(event_tier - 1, 0, 3)])
	var match_mult := float(p_params.get("info_in_match_mult",
		DEFAULT_IN_MATCH_MULT)) if in_match else 1.0
	return int(round(base * factor * tier_mult * match_mult))

# ---------- weather schedule (forecast truth) ----------
## Truth sheet: today from the current period to midnight, then
## tomorrow all 7 periods. First slot is anchored to the actual
## current weather; the rest roll deterministically from the day seed.
## game_flow.sleep() takes tomorrow dawn from this same sheet, so an
## honest forecast really comes true.
static func make_weather_schedule(day_seed: int, current_period: String,
		current_weather: String) -> Dictionary:
	var sched_rng := RandomNumberGenerator.new()
	sched_rng.seed = int(hash("%d:weather_schedule" % day_seed))
	var start := Weather.PERIODS.find(current_period)
	if start < 0:
		start = 0
	var today: Array = []
	for i in range(start, Weather.PERIODS.size()):
		today.append({"period": Weather.PERIODS[i],
			"weather": current_weather if i == start \
				else Weather.roll(sched_rng)})
	var tomorrow: Array = []
	for i in Weather.PERIODS.size():
		tomorrow.append({"period": Weather.PERIODS[i],
			"weather": Weather.roll(sched_rng)})
	return {"today": today, "tomorrow": tomorrow}

static func describe_schedule(schedule: Dictionary) -> String:
	var today_parts: Array = []
	for slot in schedule["today"]:
		today_parts.append("%s%s" % [PERIOD_NAMES[slot["period"]],
			WEATHER_NAMES[slot["weather"]]])
	var tomorrow_parts: Array = []
	for slot in schedule["tomorrow"]:
		tomorrow_parts.append("%s%s" % [PERIOD_NAMES[slot["period"]],
			WEATHER_NAMES[slot["weather"]]])
	return "今天剩餘：%s\n明天全天：%s" % ["・".join(today_parts),
		"・".join(tomorrow_parts)]

## Fake sheet: exactly 1-2 slots changed to a different weather,
## every other slot identical to the truth.
static func falsify_schedule(schedule: Dictionary,
		fake_rng: RandomNumberGenerator) -> Dictionary:
	var out: Dictionary = schedule.duplicate(true)
	var slots: Array = []
	for slot in out["today"]:
		slots.append(slot)
	for slot in out["tomorrow"]:
		slots.append(slot)
	var wrong := mini(fake_rng.randi_range(1, 2), slots.size())
	var order: Array = []
	for i in slots.size():
		order.append(i)
	for i in range(order.size() - 1, 0, -1):
		var j := fake_rng.randi_range(0, i)
		var tmp = order[i]
		order[i] = order[j]
		order[j] = tmp
	for n in wrong:
		var slot: Dictionary = slots[int(order[n])]
		var options: Array = Weather.WEATHERS.duplicate()
		options.erase(str(slot["weather"]))
		slot["weather"] = options[fake_rng.randi_range(0, options.size() - 1)]
	return out

static func schedule_diff_count(a: Dictionary, b: Dictionary) -> int:
	var diff := 0
	for day_key in ["today", "tomorrow"]:
		var slots_a: Array = a[day_key]
		var slots_b: Array = b[day_key]
		for i in mini(slots_a.size(), slots_b.size()):
			if str(slots_a[i]["weather"]) != str(slots_b[i]["weather"]):
				diff += 1
	return diff

# ---------- buying ----------
## Buy one piece of info. context keys by kind:
##   match_data (hidden_state / skill_cd / counter)
##   schedule   (weather_forecast truth sheet)
##   npc_hands + npc_available (npc_hand; Batch C fills these)
## opts: force_fake (test hook). Returns {ok, error, price,
## action_points_cost (always 0), report_text, data, purchase}.
## is_fake stays inside the purchase record for the reveal; the UI
## must never show it before the reveal.
func buy(broker: Dictionary, kind: String, event_tier: int,
		in_match: bool, balance: int, context: Dictionary,
		opts: Dictionary = {}) -> Dictionary:
	if not KINDS.has(kind):
		return {"ok": false, "error": "unknown info kind"}
	if kind == "npc_hand" and not bool(context.get("npc_available", false)):
		return {"ok": false, "error": "npc_not_available", "price": 0,
			"hint": "這場場邊沒有 NPC 觀眾，沒有手牌情報可賣"}
	var price := price_for(broker, kind, event_tier, in_match, params)
	if price > balance:
		return {"ok": false, "error": "insufficient balance", "price": price}
	var is_fake := bool(opts["force_fake"]) if opts.has("force_fake") \
		else roll_is_fake(broker, rng, params)
	var truth := _truth_for(kind, context)
	var shown: Dictionary = truth
	if is_fake:
		shown = _falsify(kind, truth, context)
	var purchase := {
		"broker_id": str(broker["id"]), "broker_name": str(broker["name"]),
		"kind": kind, "price": price, "in_match": in_match,
		"is_fake": is_fake, "revealed": false,
		"truth_text": str(truth["text"]), "report_text": str(shown["text"]),
		"data": shown["data"], "truth_data": truth["data"],
	}
	purchases.append(purchase)
	return {"ok": true, "price": price, "action_points_cost": 0,
		"report_text": str(shown["text"]), "data": shown["data"],
		"purchase": purchase}

func _truth_for(kind: String, context: Dictionary) -> Dictionary:
	match kind:
		"hidden_state":
			var md: Dictionary = context["match_data"]
			return {"text": HiddenState.describe_match(md),
				"data": {"team_a": HiddenState.assignments_of(md["team_a"]),
					"team_b": HiddenState.assignments_of(md["team_b"])}}
		"skill_cd":
			return _skill_cd_truth(context["match_data"])
		"counter":
			return _counter_truth(context["match_data"])
		"weather_forecast":
			var schedule: Dictionary = context["schedule"]
			return {"text": describe_schedule(schedule),
				"data": schedule.duplicate(true)}
		"npc_hand":
			return _npc_hand_truth(context.get("npc_hands", []))
	return {"text": "", "data": {}}

func _skill_cd_truth(match_data: Dictionary) -> Dictionary:
	var lines: Array = []
	var data: Array = []
	for side in 2:
		var team: Array = match_data["team_a"] if side == 0 \
			else match_data["team_b"]
		var label := "左隊" if side == 0 else "右隊"
		for entry in team:
			var m: Dictionary = entry["monster"]
			var skill: Dictionary = m["skill"]
			lines.append("%s %s：%s CD %s秒" % [label, m["name"],
				skill["name"], str(skill["cd"])])
			data.append({"side": side, "name": str(m["name"]),
				"skill": str(skill["name"]), "cd": float(skill["cd"])})
	return {"text": "\n".join(lines), "data": data}

func _counter_truth(match_data: Dictionary) -> Dictionary:
	var adv := _counter_advantage(match_data)
	var text: String
	if adv > 0.005:
		text = "相剋上左隊佔便宜（莊家賠率看不見這一點）"
	elif adv < -0.005:
		text = "相剋上右隊佔便宜（莊家賠率看不見這一點）"
	else:
		text = "相剋上雙方互不佔便宜"
	return {"text": text, "data": {"advantage_a": adv}}

## Weighted counter edge of team A over team B (real model, no weather).
static func _counter_advantage(match_data: Dictionary) -> float:
	var total := 0.0
	var weight := 0.0
	for entry_a in match_data["team_a"]:
		var ma: Dictionary = entry_a["monster"]
		var wa := Power.effective_power(ma) * float(entry_a.get("count", 1))
		for entry_b in match_data["team_b"]:
			var mb: Dictionary = entry_b["monster"]
			var wb := Power.effective_power(mb) \
				* float(entry_b.get("count", 1))
			total += Power.counter_bonus(str(ma["element"]),
				str(mb["element"])) * wa * wb
			weight += wa * wb
	return total / weight if weight > 0.0 else 0.0

func _npc_hand_truth(hands: Array) -> Dictionary:
	if hands.is_empty():
		return {"text": "NPC 觀眾手上沒有干預卡", "data": []}
	var lines: Array = []
	for npc in hands:
		lines.append("%s（押%s）：%s" % [npc.get("name", "NPC"),
			"左隊" if int(npc.get("side", 0)) == 0 else "右隊",
			"、".join(npc.get("cards", []))])
	return {"text": "\n".join(lines), "data": hands.duplicate(true)}

# ---------- falsification (fake info must actually differ) ----------
func _falsify(kind: String, truth: Dictionary,
		context: Dictionary) -> Dictionary:
	match kind:
		"hidden_state":
			return _falsify_hidden(truth, context["match_data"])
		"skill_cd":
			var data: Array = truth["data"].duplicate(true)
			if not data.is_empty():
				var i := rng.randi_range(0, data.size() - 1)
				data[i]["cd"] = float(data[i]["cd"]) \
					+ float(rng.randi_range(2, 6)) \
					* (1.0 if rng.randf() < 0.5 else -1.0)
				data[i]["cd"] = maxf(1.0, float(data[i]["cd"]))
				if float(data[i]["cd"]) == float(truth["data"][i]["cd"]):
					data[i]["cd"] = float(data[i]["cd"]) + 3.0
			var lines: Array = []
			for d in data:
				lines.append("%s %s：%s CD %s秒" % [
					"左隊" if int(d["side"]) == 0 else "右隊",
					d["name"], d["skill"], str(d["cd"])])
			return {"text": "\n".join(lines), "data": data}
		"counter":
			var adv := float(truth["data"]["advantage_a"])
			var fake_adv := -adv if absf(adv) > 0.005 else 0.08
			var text := "相剋上左隊佔便宜（莊家賠率看不見這一點）" \
				if fake_adv > 0.0 else \
				"相剋上右隊佔便宜（莊家賠率看不見這一點）"
			return {"text": text, "data": {"advantage_a": fake_adv}}
		"weather_forecast":
			var fake_sheet := falsify_schedule(truth["data"], rng)
			return {"text": describe_schedule(fake_sheet),
				"data": fake_sheet}
		"npc_hand":
			return _falsify_npc_hand(truth)
	return truth

func _falsify_hidden(truth: Dictionary, match_data: Dictionary) -> Dictionary:
	# Copy the truth, then change one thing: flip a state, drop an
	# assignment, or invent one on a healthy squad.
	var fake_md := {"team_a": _copy_team(match_data["team_a"]),
		"team_b": _copy_team(match_data["team_b"])}
	var affected: Array = []  # [side, index]
	var healthy: Array = []
	for side in 2:
		var team: Array = fake_md["team_a"] if side == 0 else fake_md["team_b"]
		for i in team.size():
			if str(team[i].get("hidden_state", "")) != "":
				affected.append([side, i])
			else:
				healthy.append([side, i])
	var mode := rng.randi_range(0, 2)
	if mode == 0 and not affected.is_empty():
		var pick: Array = affected[rng.randi_range(0, affected.size() - 1)]
		var team: Array = fake_md["team_a"] if int(pick[0]) == 0 \
			else fake_md["team_b"]
		var others: Array = HiddenState.STATES.duplicate()
		others.erase(str(team[int(pick[1])]["hidden_state"]))
		team[int(pick[1])]["hidden_state"] = \
			others[rng.randi_range(0, others.size() - 1)]
	elif mode == 1 and not affected.is_empty():
		var pick: Array = affected[rng.randi_range(0, affected.size() - 1)]
		var team: Array = fake_md["team_a"] if int(pick[0]) == 0 \
			else fake_md["team_b"]
		team[int(pick[1])].erase("hidden_state")
	elif not healthy.is_empty():
		var pick: Array = healthy[rng.randi_range(0, healthy.size() - 1)]
		var team: Array = fake_md["team_a"] if int(pick[0]) == 0 \
			else fake_md["team_b"]
		team[int(pick[1])]["hidden_state"] = HiddenState.STATES[
			rng.randi_range(0, HiddenState.STATES.size() - 1)]
	elif not affected.is_empty():
		var pick: Array = affected[0]
		var team: Array = fake_md["team_a"] if int(pick[0]) == 0 \
			else fake_md["team_b"]
		team[int(pick[1])].erase("hidden_state")
	return {"text": HiddenState.describe_match(fake_md),
		"data": {"team_a": HiddenState.assignments_of(fake_md["team_a"]),
			"team_b": HiddenState.assignments_of(fake_md["team_b"])}}

static func _copy_team(team: Array) -> Array:
	var out: Array = []
	for entry in team:
		out.append(entry.duplicate(true))
	return out

func _falsify_npc_hand(truth: Dictionary) -> Dictionary:
	var data: Array = truth["data"].duplicate(true)
	if data.is_empty():
		data.append({"name": "場邊觀眾", "side": rng.randi_range(0, 1),
			"cards": [NPC_CARD_PLACEHOLDERS[
				rng.randi_range(0, NPC_CARD_PLACEHOLDERS.size() - 1)]]})
	else:
		var i := rng.randi_range(0, data.size() - 1)
		var cards: Array = data[i].get("cards", []).duplicate()
		var pool := Cards.all_cards()
		var fake_card := str(pool[rng.randi_range(0,
			pool.size() - 1)]["name"])
		if cards.is_empty():
			cards.append(fake_card)
		else:
			var j := rng.randi_range(0, cards.size() - 1)
			var guard := 0
			while str(cards[j]) == fake_card and guard < 10:
				fake_card = str(pool[rng.randi_range(0,
					pool.size() - 1)]["name"])
				guard += 1
			if str(cards[j]) == fake_card:
				fake_card = "五色骰子卡"
			cards[j] = fake_card
		data[i]["cards"] = cards
	return _npc_hand_truth(data)

# ---------- reveal ----------
## Post-match soliloquy lines for match-scoped info (weather excluded:
## its truth is only known when each period arrives). Marks purchases
## revealed so they are never announced twice. No reputation is kept -
## the lines are for the player's own memory.
func reveal_lines() -> Array:
	var lines: Array = []
	for p in purchases:
		if p["revealed"] or str(p["kind"]) == "weather_forecast":
			continue
		p["revealed"] = true
		if p["is_fake"]:
			lines.append("（自言自語）%s那傢伙說謊了，%s情報是假的。真的情況是：%s"
				% [p["broker_name"], KIND_NAMES[p["kind"]],
					str(p["truth_text"]).replace("\n", "；")])
		else:
			lines.append("（自言自語）%s的%s情報倒是真的。"
				% [p["broker_name"], KIND_NAMES[p["kind"]]])
	return lines

## Weather reveal at a period switch: if a bought forecast named a
## different weather for the period that just arrived, call the broker
## out by name. weather_mutated=true (intervention card changed the
## weather) never counts as lying. Returns "" when nothing to say.
func check_weather_reveal(day_key: String, period: String,
		actual_weather: String, weather_mutated: bool = false) -> String:
	if weather_mutated:
		return ""
	for p in purchases:
		if str(p["kind"]) != "weather_forecast" or p["revealed"]:
			continue
		var sheet: Dictionary = p["data"]
		for slot in sheet.get(day_key, []):
			if str(slot["period"]) == period \
					and str(slot["weather"]) != actual_weather:
				p["revealed"] = true
				return ("（自言自語）天氣根本不是%s說的那樣，%s這傢伙的預報不準！"
					% [p["broker_name"], p["broker_name"]])
	return ""

## Bought forecast sheets side by side, labelled by broker - buying a
## second sheet never overwrites the first.
func forecast_sheets() -> Array:
	var out: Array = []
	for p in purchases:
		if str(p["kind"]) == "weather_forecast":
			out.append({"broker_name": p["broker_name"],
				"text": p["report_text"], "data": p["data"]})
	return out
