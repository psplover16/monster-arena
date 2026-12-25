extends RefCounted
## Presentation/flow logic for Task 10-13 (SDD §11-§14): arena layout
## model, tutorial, town zones/facilities, top bar, sleep, end-to-end
## match orchestration and balance simulation. UI (main.gd) renders
## these models; all rules stay in the simulation scripts.
const Betting = preload("res://scripts/betting.gd")
const Battle = preload("res://scripts/battle.gd")
const Chest = preload("res://scripts/chest.gd")
const TeamGen = preload("res://scripts/team_gen.gd")
const Weather = preload("res://scripts/weather.gd")
const RngStreams = preload("res://scripts/rng_streams.gd")
const InfoBroker = preload("res://scripts/info_broker.gd")
const Identity = preload("res://scripts/identity.gd")
const Progression = preload("res://scripts/progression.gd")
const ActionPoints = preload("res://scripts/action_points.gd")
const Farm = preload("res://scripts/farm.gd")
const BankTemple = preload("res://scripts/bank_temple.gd")
const Shop = preload("res://scripts/shop.gd")

const VIEWPORT := Vector2i(1280, 720)
const ARENA_RECT := Rect2(40, 84, 1120, 452)
const TICKET_ROW_RECT := Rect2(40, 560, 1200, 140)
const MOMENTUM_RECT := Rect2(440, 50, 400, 26)
const CHEST_HIT_SIZE := Vector2i(64, 64)

const WEATHER_NAMES := {"sunny": "大晴天", "rain": "雨天", "fog": "霧天",
	"thunderstorm": "雷暴", "wind": "強風"}
const PERIOD_NAMES := {"dawn": "清晨", "morning": "早上", "noon": "中午",
	"afternoon": "下午", "dusk": "傍晚", "night": "夜晚", "midnight": "深夜"}
const FAMILY_NAMES := {"dragon": "龍族", "deepsea": "深海",
	"goblin": "哥布林", "undead": "亡靈", "vampire": "吸血鬼",
	"demon": "惡魔", "mech": "機械", "elf": "墮落精靈",
	"lava": "熔岩", "void": "虛空", "slime": "史萊姆"}
const FAMILY_ELEMENTS := {"dragon": "fire", "lava": "fire",
	"deepsea": "water", "void": "water", "goblin": "wood",
	"elf": "wood", "demon": "metal", "mech": "metal",
	"undead": "earth", "vampire": "earth", "slime": "neutral"}
## Balance pairings: every counter direction of the five-element
## ring (both families per element), goblin vs dragon (fire no
## longer counters wood), and neutral slime.
const BALANCE_PAIRINGS: Array = [
	["dragon", "demon"], ["lava", "mech"],
	["demon", "goblin"], ["mech", "elf"],
	["goblin", "undead"], ["elf", "vampire"],
	["undead", "deepsea"], ["vampire", "void"],
	["deepsea", "dragon"], ["void", "lava"],
	["goblin", "dragon"], ["slime", "goblin"]]
const ELEMENT_NAMES := {"fire": "火", "water": "水", "wood": "木",
	"metal": "金", "earth": "土", "neutral": "一般"}

# --- Task 10 arena UI model ---
static func momentum_text(momentum: float) -> String:
	# Direction/strength only, never a win-rate percentage (SDD §9.3).
	if momentum > 8.0:
		return "氣勢：左隊佔上風" + ("！" if momentum > 45.0 else "")
	if momentum < -8.0:
		return "氣勢：右隊佔上風" + ("！" if momentum < -45.0 else "")
	return "氣勢：勢均力敵"

static func element_chart_text() -> String:
	# Formal version: single five-element ring (user ruling
	# 2026-12-25 Batch D) - fire counters only metal, no fire>wood.
	return "相剋：木剋土・土剋水・水剋火・火剋金・金剋木（五行環）・相生：木生火・火生土・土生金・金生水・水生木"

static func ticket_row_model(tickets: Array, win_rate_a: float,
		params: Dictionary) -> Array:
	var out: Array = []
	for t in tickets:
		var wr := win_rate_a if int(t["side"]) == 0 else 1.0 - win_rate_a
		out.append({
			"id": int(t["id"]), "side": int(t["side"]),
			"stake": int(t["stake"]), "odds": float(t["odds"]),
			"cashout_amount": Betting.cashout_price(int(t["stake"]),
				float(t["odds"]), wr, params),
			"cashout_enabled": str(t.get("status", "active")) == "active",
		})
	return out

static func ticket_row_scrollable(count: int) -> bool:
	return count > 3

const TUTORIAL_STEPS: Array = [
	{"title": "教學一：下注與即時收手",
		"line": "選邊下注，比賽中隨時可按收手拿回金額，不必等到最後。"},
	{"title": "教學二：搶寶箱",
		"line": "怪物倒下會掉寶箱，閃爍 5 秒內點它搶先收起來，賽後集中開箱。"},
	{"title": "教學三：相剋與賠率盲點",
		"line": "莊家只看總戰力，看不見屬性克制，你看得見就是你的優勢"},
]

static func tutorial_state(done: bool) -> Dictionary:
	if done:
		return {"step": 3, "done": true, "title": "", "line": ""}
	var s: Dictionary = TUTORIAL_STEPS[0]
	return {"step": 0, "done": false, "title": s["title"], "line": s["line"]}

static func tutorial_advance(tut: Dictionary) -> Dictionary:
	var step := int(tut.get("step", 0)) + 1
	if step >= TUTORIAL_STEPS.size():
		return {"step": step, "done": true, "title": "", "line": ""}
	var s: Dictionary = TUTORIAL_STEPS[step]
	return {"step": step, "done": false, "title": s["title"], "line": s["line"]}

static func tutorial_skip() -> Dictionary:
	return {"step": TUTORIAL_STEPS.size(), "done": true, "title": "", "line": ""}

static func help_cashout_example(params: Dictionary) -> int:
	return Betting.cashout_price(100, 1.9, 0.6, params)

# --- Task 11 town model ---
static func town_zones() -> Array:
	return ["賭博區", "生活區", "打工區"]

const FACILITIES := {
	"賭博區": [
		{"id": "arena", "name": "鬥獸場", "open": true},
		{"id": "banker_hall", "name": "莊家廳", "open": true},
	],
	"生活區": [
		{"id": "bank", "name": "銀行", "open": true},
		{"id": "temple", "name": "神殿", "open": true},
		{"id": "shop", "name": "商城", "open": true},
		{"id": "barracks", "name": "軍營派軍區", "open": true},
	],
	"打工區": [
		{"id": "farm", "name": "農場", "open": true},
		{"id": "fishing", "name": "漁港", "open": true},
		{"id": "mine", "name": "礦場", "open": true},
		{"id": "recruit", "name": "招募市場", "open": true},
	],
}

static func facilities_in(zone: String) -> Array:
	return FACILITIES.get(zone, []).duplicate(true)

static func facility_tap(facility_id: String) -> Dictionary:
	# Batch F: every town facility is connected.
	match facility_id:
		"arena":
			return {"action": "open_arena", "hint": ""}
		"banker_hall":
			return {"action": "open_banker", "hint": ""}
		"barracks":
			return {"action": "open_barracks", "hint": ""}
		"recruit":
			return {"action": "open_recruit", "hint": ""}
		"bank":
			return {"action": "open_bank", "hint": ""}
		"temple":
			return {"action": "open_temple", "hint": ""}
		"shop":
			return {"action": "open_shop", "hint": ""}
		"farm":
			return {"action": "open_farm", "hint": ""}
		"fishing":
			return {"action": "open_fishing", "hint": ""}
		"mine":
			return {"action": "open_mine", "hint": ""}
	return {"action": "locked", "hint": "未知設施"}

static func top_bar_model(state: Dictionary,
		by_id: Dictionary = {}, params: Dictionary = {}) -> Dictionary:
	var gold := int(state.get("gold", 0))
	# Batch E: total assets = gold + army + items; identity title is
	# the highest unlocked qualification (sticky).
	var assets := Identity.total_assets(state, by_id, params) \
		if not by_id.is_empty() else int(state.get("total_assets", gold))
	var title := Identity.title(state, by_id, params) \
		if not by_id.is_empty() else ("閒家" if gold >= 1000 else "乞丐")
	return {
		"gold": gold,
		"total_assets": assets,
		"action_points": ActionPoints.points(state),
		"day": int(state.get("day", 1)),
		"weather": str(state.get("weather", "sunny")),
		"weather_name": WEATHER_NAMES.get(str(state.get("weather", "sunny")), ""),
		"period_name": PERIOD_NAMES.get(str(state.get("period", "morning")), ""),
		"title": title,
		"icons": Identity.unlocked_icons(state, by_id, params),
		"free_ticket": Identity.free_ticket_available(state),
	}

static func sleep(state: Dictionary, by_id: Dictionary = {},
		params: Dictionary = {},
		rng: RandomNumberGenerator = null) -> Dictionary:
	var out := state.duplicate(true)
	out["day"] = int(out.get("day", 1)) + 1
	out["day_seed"] = int(out.get("day_seed", 1)) + 1
	# Tomorrow dawn weather comes from the forecast truth sheet
	# (info_broker.make_weather_schedule), so an honest bought
	# forecast really comes true (SDD 15.2).
	var schedule := InfoBroker.make_weather_schedule(
		int(state.get("day_seed", 1)), str(state.get("period", "morning")),
		str(state.get("weather", "sunny")))
	out["weather"] = str(schedule["tomorrow"][0]["weather"])
	out["period"] = "dawn"
	ActionPoints.refill(out, params)
	# Batch E sleep settlement: rations (arrears hurt loyalty, may
	# flee), free ticket refreshes (yesterday's expires), recruit
	# refusals/pressure are day-scoped, identity re-evaluated.
	out["recruit_refused"] = []
	out["recruit_pressure"] = {}
	Identity.ensure_free_ticket(out)
	if not by_id.is_empty() and not (out.get("army", []) as Array).is_empty():
		var settle_rng := rng
		if settle_rng == null:
			settle_rng = RandomNumberGenerator.new()
			settle_rng.seed = int(hash("%d:sleep_ration"
				% int(out.get("day_seed", 1))))
		out["last_ration"] = Progression.settle_rations(
			out, by_id, params, settle_rng)
	# Batch F sleep settlement: farm contracts/crops/prices, bank
	# interest/collection/liquidation, temple countdown expiry,
	# shop revive listings refresh (rolled on next visit).
	var batch_f_rng := rng
	if batch_f_rng == null:
		batch_f_rng = RandomNumberGenerator.new()
		batch_f_rng.seed = int(hash("%d:sleep_batch_f"
			% int(out.get("day_seed", 1))))
	var farm_result := Farm.daily_update(out, params, batch_f_rng)
	var bank_result := BankTemple.daily_update(out, by_id, params)
	var temple_result := BankTemple.temple_daily_update(out)
	Shop.ensure_shop(out)["listing_day"] = -1
	Shop.revive_listings(out, params)
	var sleep_events: Array = []
	sleep_events.append_array(farm_result.get("events", []))
	sleep_events.append_array(bank_result.get("events", []))
	if not (temple_result.get("expired_uids", []) as Array).is_empty():
		sleep_events.append("神殿有%d隻怪物消失了"
			% (temple_result["expired_uids"] as Array).size())
	out["last_sleep_events"] = sleep_events
	out["last_bank"] = bank_result
	if not by_id.is_empty():
		Identity.evaluate(out, by_id, params)
	return out

static func particle_kind(weather: String) -> String:
	match weather:
		"rain": return "rain"
		"fog": return "fog"
		"thunderstorm": return "lightning"
		"wind": return "leaves"
		_: return "dust"

# --- Task 13 end-to-end match ---
static func _monster_by_id(monsters: Array, mid: String) -> Dictionary:
	for m in monsters:
		if str(m["id"]) == mid:
			return m
	return {}

static func _goblin_blade(monsters: Array) -> Dictionary:
	return _monster_by_id(monsters, "goblin_blade")

## One full match: generate -> bet -> battle -> chest grab/open -> settle.
## mode: normal / chest_only / hedge / demo_single. Player auto-grabs
## chests 0.05s after spawn in this headless flow (UI does real clicks).
static func run_match(state: Dictionary, monsters: Array,
		params: Dictionary, seed_value: int, mode: String,
		event_tier: int) -> Dictionary:
	var streams = RngStreams.new(seed_value)
	var match_data := TeamGen.generate_match(monsters, params, streams, event_tier)
	var odds := Betting.match_odds(match_data["team_a"], match_data["team_b"],
		str(match_data["weather"]), event_tier, params)
	var demo := mode == "demo_single"
	var betting = Betting.new(int(state["gold"]), event_tier, params, demo)
	var placed := 0
	if mode == "hedge":
		if betting.place_bet(0, 50, float(odds["odds_a"]))["ok"]: placed += 1
		if betting.place_bet(1, 50, float(odds["odds_b"]))["ok"]: placed += 1
	elif mode != "chest_only":
		if betting.place_bet(0, 50, float(odds["odds_a"]))["ok"]: placed += 1
	betting.close_betting()
	var battle := Battle.run_battle(match_data["team_a"], match_data["team_b"], {
		"seed": seed_value, "weather": str(match_data["weather"]),
		"period": str(match_data.get("period", "morning")),
		"goblin_blade": _goblin_blade(monsters),
		"small_slime": _monster_by_id(monsters, "small_slime")})
	var field = Chest.GrabField.new(params, streams)
	for ev in battle["events"]:
		if str(ev.get("type", "")) != "death":
			continue
		var grade := Chest.roll_drop(str(ev["tier"]), params,
			streams.rng("chest_drop"))
		if grade == "":
			continue
		var cid := field.spawn(grade, float(ev["at"]))
		field.player_grab(cid, float(ev["at"]) + 0.05)
	var opened := Chest.open_all(field.collected, event_tier, params,
		streams.rng("chest_content"))
	var settled := betting.settle_match(int(battle["winner"]),
		int(opened["gold"]))
	var out_state := state.duplicate(true)
	out_state["gold"] = betting.balance
	out_state["total_assets"] = betting.balance
	var inv: Array = out_state.get("inventory", [])
	inv.append_array(opened["items"])
	out_state["inventory"] = inv
	var total_delta: int = betting.balance - int(state["gold"])
	return {
		"ok": bool(settled["ok"]), "state": out_state,
		"tickets": placed, "winner": int(battle["winner"]),
		"duration": float(battle["duration"]),
		"chest_gold": int(opened["gold"]),
		"chests": field.collected.size(),
		"ticket_delta": total_delta - int(opened["gold"]),
	}

## Family-vs-family balance simulation (SDD §14.2, Batch D): pure-
## family teams, same composition both sides (2 weak / 3 lesser /
## 1 strong; slime fields 6 small-slime squads, its only non-boss
## species), weather none, period alternating morning/night so
## day/night family traits are both represented. Returns win rates
## and average duration; red-flag judgement is the report's job.
static func balance_sim(monsters: Array, _params: Dictionary,
		per_pair: int, seed_base: int) -> Dictionary:
	var pools := {}
	for fam in FAMILY_NAMES:
		pools[fam] = {"weak": [], "lesser": [], "strong": []}
		for m in monsters:
			if str(m["family"]) == fam and pools[fam].has(str(m["tier"])):
				pools[fam][str(m["tier"])].append(m)
	var pairings: Array = BALANCE_PAIRINGS
	var pairs := {}
	var total_duration := 0.0
	var total := 0
	var blade := _goblin_blade(monsters)
	var slime := _monster_by_id(monsters, "small_slime")
	for pi in pairings.size():
		var fa: String = pairings[pi][0]
		var fb: String = pairings[pi][1]
		var wins_a := 0.0
		for i in per_pair:
			var seed_value := seed_base + pi * 100000 + i * 131
			var streams = RngStreams.new(seed_value)
			var gen: RandomNumberGenerator = streams.rng("team_gen")
			var teams: Array = []
			for fam in [fa, fb]:
				var cells: Array = []
				for x in 4:
					for y in 4:
						cells.append(Vector2i(x, y))
				for j in range(cells.size() - 1, 0, -1):
					var k := gen.randi_range(0, j)
					var tmp = cells[j]
					cells[j] = cells[k]
					cells[k] = tmp
				var team: Array = []
				var comp := ["weak", "weak", "lesser", "lesser", "lesser", "strong"]
				if fam == "slime":
					comp = ["weak", "weak", "weak", "weak", "weak", "weak"]
				for ci in comp.size():
					var pool: Array = pools[fam][comp[ci]]
					team.append({"monster": pool[gen.randi_range(0, pool.size() - 1)],
						"cell": cells[ci]})
				teams.append(team)
			var r := Battle.run_battle(teams[0], teams[1], {
				"seed": seed_value, "weather": "none",
				"period": "morning" if i % 2 == 0 else "night",
				"goblin_blade": blade, "small_slime": slime})
			if int(r["winner"]) == 0:
				wins_a += 1.0
			elif int(r["winner"]) == -1:
				wins_a += 0.5
			total_duration += float(r["duration"])
			total += 1
		pairs[fa + "_vs_" + fb] = {
			"win_rate_a": wins_a / float(maxi(1, per_pair)),
			"matches": per_pair}
	return {"pairs": pairs, "matches": total,
		"avg_duration": total_duration / float(maxi(1, total))}
