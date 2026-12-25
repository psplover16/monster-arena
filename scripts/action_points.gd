extends RefCounted
## Action points + periods (SDD §16.8, Batch F). One day = 7 action
## points mapped to 7 periods: dawn/morning/noon/afternoon are day,
## dusk is the transition (night traits on, vampires take no drain),
## night/midnight are night. Activities cost 1 point: recruit
## market, shop, bank, temple, barracks, farm, fishing, mine,
## arena (banker hall charged the same, provisional). Info brokers
## inside the arena cost nothing extra. Opening hours: farm /
## recruit / shop / bank open dawn-to-dusk and close at night;
## arena / temple / barracks all day; fishing port night fishing
## raises rare rate; mine night shift lowers efficiency. Sleep
## refills points, settles the day and refreshes markets.

const PERIODS: Array = ["dawn", "morning", "noon", "afternoon",
	"dusk", "night", "midnight"]
const PERIOD_NAMES := {"dawn": "清晨", "morning": "早上",
	"noon": "中午", "afternoon": "下午", "dusk": "傍晚",
	"night": "夜晚", "midnight": "深夜"}
## facility id -> {name, cost, closes_at_night}
const ACTIVITIES := {
	"arena": {"name": "鬥獸場", "cost": 1, "closes_at_night": false},
	"banker_hall": {"name": "莊家廳", "cost": 1,
		"closes_at_night": false},
	"recruit": {"name": "招募市場", "cost": 1,
		"closes_at_night": true},
	"shop": {"name": "商城", "cost": 1, "closes_at_night": true},
	"bank": {"name": "銀行", "cost": 1, "closes_at_night": true},
	"temple": {"name": "神殿", "cost": 1, "closes_at_night": false},
	"barracks": {"name": "軍營派軍區", "cost": 1,
		"closes_at_night": false},
	"farm": {"name": "農場", "cost": 1, "closes_at_night": true},
	"fishing": {"name": "漁港", "cost": 1, "closes_at_night": false},
	"mine": {"name": "礦場", "cost": 1, "closes_at_night": false},
}
const NIGHT_PERIODS: Array = ["night", "midnight"]

static func points_per_day(params: Dictionary) -> int:
	return int(params.get("action_points_per_day", 7))

## Normalise state: fresh/migrated saves keep their period; a new
## day (action_day behind state day) refills to dawn.
static func ensure(state: Dictionary, params: Dictionary = {}) -> void:
	var day := int(state.get("day", 1))
	if not state.has("action_day"):
		state["action_day"] = day
		if not state.has("action_points"):
			state["action_points"] = points_per_day(params)
		if not PERIODS.has(str(state.get("period", ""))):
			state["period"] = "dawn"
		return
	if int(state["action_day"]) != day:
		refill(state, params)

static func refill(state: Dictionary, params: Dictionary = {}) -> void:
	state["action_day"] = int(state.get("day", 1))
	state["action_points"] = points_per_day(params)
	state["period"] = "dawn"

static func points(state: Dictionary) -> int:
	return int(state.get("action_points", 7))

static func period(state: Dictionary) -> String:
	var p := str(state.get("period", "dawn"))
	return p if PERIODS.has(p) else "dawn"

static func period_index(state: Dictionary) -> int:
	return PERIODS.find(period(state))

static func is_night_period(p: String) -> bool:
	return NIGHT_PERIODS.has(p)

static func is_open(facility_id: String, p: String) -> bool:
	var act: Dictionary = ACTIVITIES.get(facility_id, {})
	if act.is_empty():
		return false
	if bool(act["closes_at_night"]) and is_night_period(p):
		return false
	return true

static func cost_of(facility_id: String) -> int:
	var act: Dictionary = ACTIVITIES.get(facility_id, {})
	return int(act.get("cost", 1)) if not act.is_empty() else 0

## Can the player start this activity now? Never charges.
static func can_enter(state: Dictionary, facility_id: String,
		params: Dictionary = {}) -> Dictionary:
	ensure(state, params)
	var act: Dictionary = ACTIVITIES.get(facility_id, {})
	if act.is_empty():
		return {"ok": false, "error": "unknown facility",
			"hint": "未知設施"}
	if not is_open(facility_id, period(state)):
		return {"ok": false, "error": "closed",
			"hint": "%s晚上關門（清晨到傍晚開放），明天再來"
				% str(act["name"])}
	if points(state) < int(act["cost"]):
		return {"ok": false, "error": "no action points",
			"hint": "行動點用完了，睡覺補滿再來"}
	return {"ok": true, "cost": int(act["cost"]),
		"period": period(state)}

## Spend 1 point and advance the period clock. Period is derived
## from remaining points so the two can never drift apart:
## 7 points = dawn ... 1 point = night, 0 = midnight (sleep time).
static func spend(state: Dictionary, facility_id: String,
		params: Dictionary = {}) -> Dictionary:
	var check := can_enter(state, facility_id, params)
	if not check["ok"]:
		return check
	var left := points(state) - int(check["cost"])
	state["action_points"] = left
	var idx := clampi(points_per_day(params) - left, 0,
		PERIODS.size() - 1)
	state["period"] = PERIODS[idx]
	return {"ok": true, "cost": int(check["cost"]),
		"points_left": left, "period": str(state["period"]),
		"period_name": PERIOD_NAMES[str(state["period"])]}

## Sleep button state: lit when points are spent; sleeping early
## (points left) needs a confirmation.
static func sleep_status(state: Dictionary) -> Dictionary:
	var left := points(state)
	return {"points_left": left, "exhausted": left <= 0,
		"needs_confirm": left > 0,
		"label": "睡覺（行動點用完）" if left <= 0 else "睡覺"}

## Town facility button suffix: closed / no points / night bonus.
static func facility_suffix(state: Dictionary,
		facility_id: String) -> String:
	if not is_open(facility_id, period(state)):
		return "（晚上關門）"
	if points(state) < cost_of(facility_id):
		return "（行動點不足）"
	if facility_id == "fishing" and is_night_period(period(state)):
		return "（夜釣稀有率提高）"
	if facility_id == "mine" and is_night_period(period(state)):
		return "（夜班效率低）"
	return ""
