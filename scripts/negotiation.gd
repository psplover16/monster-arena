extends RefCounted
## Negotiation / haggling module (SDD §16.3, tenant rules reused
## for recruit + shop). Player freely inputs reduction points
## (= discount %). Rules:
## - ask <= 20 points: accepted directly (hard discount cap applies)
## - ask 21-49: seller counters ask-5, capped at 25 (and category cap)
## - opening ask >= 50: seller walks away, no negotiation
## - concession exchange with diminishing steps: seller only moves
##   when the player concedes, each seller step <= previous step
## - first 2 offers never anger; from 3rd, anger 30/55/80/95%,
##   sincere concession halves it, insistent doubles it
## - hidden bottom line per session caps seller concessions
## - five expression stages + lines + face layers; anger probability
##   is never shown in UI (logic exposes it only for tests)
## Discount caps: normal 30 / elite 20 / boss 10 / shop 30.
## Failure: normal = no discount but can buy; elite/boss = refused;
## shop = refused for this action point.

const STAGE_NAMES: Array = ["笑臉點頭", "平常臉", "猶豫擦汗",
	"皺眉青筋", "拍桌給最後價"]
const STAGE_LINES := {
	0: ["好說好說，這價錢我接受！", "成交！就照你說的。",
		"爽快，這個折扣給你。", "沒問題，合作愉快！"],
	1: ["嗯……這個價，我想想。", "這樣吧，我讓一點。",
		"別太狠，我也要吃飯的。", "這個數字還可以談。"],
	2: ["這……有點為難啊。", "汗都出來了，再讓我就虧了。",
		"你這刀砍得有點深……", "我退一步，你也退一步？"],
	3: ["喂喂，差不多一點！", "青筋都要爆了，這價不行！",
		"再這樣我不賣了！", "你這是來砸場的嗎？"],
	4: ["最後價！要就拿走！", "拍桌了，這是底線！",
		"再喊我就走人！", "就這個數，沒得再談！"],
}
const ANGRY_LINES: Array = ["不談了！翻桌走人！",
	"哼，這生意我不做了！", "紅著臉轉身離開……"]
## Face layers per stage: brows / eyes / mouth glyphs + sweat/vein.
const FACES := {
	0: {"brows": "＾ ＾", "eyes": "◡ ◡", "mouth": "▽",
		"sweat": false, "vein": false, "action": "點頭"},
	1: {"brows": "— —", "eyes": "● ●", "mouth": "—",
		"sweat": false, "vein": false, "action": "平常"},
	2: {"brows": "／ ＼", "eyes": "◔ ◔", "mouth": "〜",
		"sweat": true, "vein": false, "action": "擦汗"},
	3: {"brows": "＼ ／", "eyes": "＞ ＜", "mouth": "皿",
		"sweat": true, "vein": true, "action": "搖頭"},
	4: {"brows": "＼／", "eyes": "◉ ◉", "mouth": "口",
		"sweat": false, "vein": true, "action": "拍桌"},
	5: {"brows": "＼／", "eyes": "✕ ✕", "mouth": "皿",
		"sweat": false, "vein": true, "action": "翻桌離開"},
}

var category: String
var base_price: int
var params: Dictionary
var rng: RandomNumberGenerator
var cap_points: int
var bottom_points: int  # hidden seller bottom line (discount %)
var offers: int = 0
var counter_points: int = 0  # seller's current offered discount
var player_last_ask: int = -1
var last_seller_step: int = -1
var finished: bool = false
var deal_points: int = -1
var failed: bool = false
var fail_reason: String = ""

func _init(p_category: String, p_base_price: int,
		p_params: Dictionary, p_rng: RandomNumberGenerator,
		p_bottom_points: int = -1) -> void:
	category = p_category
	base_price = p_base_price
	params = p_params
	rng = p_rng
	cap_points = discount_cap(category, params)
	if p_bottom_points >= 0:
		bottom_points = clampi(p_bottom_points, 0, cap_points)
	else:
		# Hidden bottom line differs each session: 60%-100% of cap.
		var lo := int(ceil(float(cap_points) * 0.6))
		bottom_points = rng.randi_range(lo, cap_points)

static func discount_cap(p_category: String,
		p_params: Dictionary) -> int:
	match p_category:
		"normal": return int(p_params.get("discount_cap_normal", 30))
		"elite": return int(p_params.get("discount_cap_elite", 20))
		"boss": return int(p_params.get("discount_cap_boss", 10))
		"shop": return int(p_params.get("discount_cap_shop", 30))
		"tenant": return int(p_params.get("discount_cap_tenant", 30))
	return 30

## Anger probability for the n-th offer (1-based). Offers 1-2 are
## guaranteed safe; then 30/55/80/95, sincere half, insistent double.
static func anger_probability(offer_no: int, attitude: String,
		p_params: Dictionary) -> float:
	if offer_no <= 2:
		return 0.0
	var rates: Array = p_params.get("anger_rates",
		[0.30, 0.55, 0.80, 0.95])
	var p := float(rates[mini(offer_no - 3, rates.size() - 1)])
	if attitude == "sincere":
		p *= 0.5
	elif attitude == "insistent":
		p *= 2.0
	return clampf(p, 0.0, 1.0)

static func final_price(p_base_price: int, discount_points: int) -> int:
	return maxi(1, int(round(float(p_base_price)
		* (1.0 - float(discount_points) / 100.0))))

## What failure means per category (SDD §16.3).
static func failure_outcome(p_category: String) -> Dictionary:
	match p_category:
		"normal":
			return {"can_buy": true, "discount_points": 0,
				"text": "殺價失敗，沒折扣照原價買"}
		"elite", "boss":
			return {"can_buy": false, "discount_points": 0,
				"text": "殺價失敗，對方拒絕招募"}
		"shop":
			return {"can_buy": false, "discount_points": 0,
				"text": "殺價失敗，本行動點拒絕交易"}
		"tenant":
			return {"can_buy": true, "discount_points": 0,
				"text": "殺價失敗，開價被記住：照開價租或空置7天降5點再談"}
	return {"can_buy": false, "discount_points": 0, "text": "談判失敗"}

func _stage_for(ask: int) -> int:
	if failed:
		return 5
	if offers >= 5:
		return 4
	if offers >= 4 or ask >= 40:
		return 3
	if offers >= 3 or ask >= 30:
		return 2
	if offers >= 2 or ask > 20:
		return 1
	return 0

func _result(status: String, ask: int) -> Dictionary:
	var stage := _stage_for(ask)
	var lines: Array = ANGRY_LINES if stage == 5 \
		else STAGE_LINES[mini(stage, 4)]
	return {
		"status": status,  # accepted / counter / angry / refused
		"discount_points": deal_points if deal_points >= 0
			else counter_points,
		"counter_points": counter_points,
		"final_price": final_price(base_price,
			deal_points if deal_points >= 0 else counter_points),
		"offers": offers,
		"expression_stage": stage,
		"expression_name": "翻桌" if stage == 5 else STAGE_NAMES[stage],
		"face": FACES[stage].duplicate(),
		"line": str(lines[rng.randi_range(0, lines.size() - 1)]),
		"failed": failed,
		"fail_reason": fail_reason,
	}

## Player offers: wants ask_points reduction. attitude:
## "" auto (conceded >=5 sincere, no concession insistent),
## or explicit "sincere" / "insistent" / "normal".
func offer(ask_points: int, attitude: String = "") -> Dictionary:
	if finished:
		return _result("refused", ask_points)
	offers += 1
	# Opening ask >=50: direct walk-away, no negotiation.
	if ask_points >= 50:
		finished = true
		failed = true
		fail_reason = "開口減50點以上，直接不談"
		return _result("angry", ask_points)
	var player_concession := 0
	if player_last_ask >= 0:
		player_concession = player_last_ask - ask_points
	var eff_attitude := attitude
	if eff_attitude == "":
		if player_last_ask >= 0 and player_concession >= 5:
			eff_attitude = "sincere"
		elif player_last_ask >= 0 and player_concession <= 0 \
				and ask_points > counter_points:
			eff_attitude = "insistent"
		else:
			eff_attitude = "normal"
	# Anger roll (offers 1-2 guaranteed safe).
	var p := anger_probability(offers, eff_attitude, params)
	if p > 0.0 and rng.randf() < p:
		finished = true
		failed = true
		fail_reason = "對方生氣翻桌"
		player_last_ask = ask_points
		return _result("angry", ask_points)
	player_last_ask = ask_points
	# Ask at or below seller counter: deal at the counter.
	if ask_points <= counter_points:
		return _accept(counter_points, ask_points)
	# Ask <=20: accepted directly (category cap still hard).
	if ask_points <= 20:
		return _accept(mini(ask_points, cap_points), ask_points)
	# Ask 21-49: counter ask-5 capped 25, category cap, bottom line.
	var desired := mini(mini(ask_points - 5, 25),
		mini(cap_points, bottom_points))
	if counter_points == 0 and last_seller_step < 0:
		var step := maxi(0, desired - counter_points)
		counter_points = desired
		last_seller_step = step
	elif player_concession > 0:
		# Concession exchange, diminishing seller steps.
		var step := int(ceil(float(player_concession) * 0.5))
		if last_seller_step >= 0:
			step = mini(step, maxi(1, int(floor(
				float(last_seller_step) / 2.0))) \
				if last_seller_step > 1 else 1)
		step = maxi(1, step)
		var target := mini(desired, counter_points + step)
		last_seller_step = maxi(0, target - counter_points)
		counter_points = target
	# No player concession: seller does not move.
	if ask_points <= counter_points:
		return _accept(counter_points, ask_points)
	return _result("counter", ask_points)

func _accept(points: int, ask: int) -> Dictionary:
	finished = true
	deal_points = clampi(points, 0, cap_points)
	counter_points = deal_points
	var r := _result("accepted", ask)
	r["expression_stage"] = 0
	r["expression_name"] = STAGE_NAMES[0]
	r["face"] = FACES[0].duplicate()
	var lines: Array = STAGE_LINES[0]
	r["line"] = str(lines[rng.randi_range(0, lines.size() - 1)])
	return r

## Accept seller's current counter offer.
func accept_counter() -> Dictionary:
	if finished:
		return _result("refused", player_last_ask)
	return _accept(counter_points, maxi(0, player_last_ask))

func walk_away() -> Dictionary:
	finished = true
	failed = true
	fail_reason = "玩家放棄談判"
	return _result("refused", maxi(0, player_last_ask))
