extends Control
## Monster Arena segment-1 UI (SDD §11-§12): town (3 zones, top bar,
## weather particles, sleep) + arena (momentum bar, central battlefield
## snapshot playback, ticket row with cashout, clickable chests) +
## tutorial/help. All rules live in simulation scripts; this renders.
const Flow = preload("res://scripts/game_flow.gd")
const SaveGame = preload("res://scripts/save_game.gd")
const Betting = preload("res://scripts/betting.gd")
const Battle = preload("res://scripts/battle.gd")
const Chest = preload("res://scripts/chest.gd")
const TeamGen = preload("res://scripts/team_gen.gd")
const MonsterData = preload("res://scripts/monster_data.gd")
const Balance = preload("res://scripts/balance.gd")
const RngStreams = preload("res://scripts/rng_streams.gd")
const SpriteView = preload("res://scripts/sprite_view.gd")
const InfoBroker = preload("res://scripts/info_broker.gd")

const FAMILY_COLORS := {"dragon": Color(0.95, 0.45, 0.25),
	"deepsea": Color(0.25, 0.6, 0.95), "goblin": Color(0.45, 0.85, 0.4)}
const GRADE_NAMES := {"small": "小寶箱", "mid": "中寶箱",
	"high": "高級寶箱", "special": "特級寶箱"}

var state: Dictionary
var monsters: Array = []
var params: Dictionary = {}
var screen := "town"  # town / zone / arena
var current_zone := ""
var message := ""
var tutorial: Dictionary = {}
var show_help := false
var particles: Array = []
var rng := RandomNumberGenerator.new()

# Arena match state
var match_data: Dictionary = {}
var odds: Dictionary = {}
var betting = null
var stake := 50
var phase := ""  # bet / fight / settle
var battle_result: Dictionary = {}
var snapshots: Array = []
var play_time := 0.0
var play_speed := 2.0
var chest_field = null
var chest_buttons: Dictionary = {}  # chest id -> Button
var ticket_labels: Dictionary = {}  # ticket id -> Label
var ticket_buttons: Dictionary = {}  # ticket id -> Button
var top_bar_label: Label = null
var speed_button: Button = null
var chest_spawns: Array = []  # {at, grade, pos}
var chest_spawn_idx := 0
var settle_text := ""
var streams = null
var match_seed := 1
# Info brokers (Batch B): session holds purchases for post-match /
# period-switch reveal; roster refreshes daily. No reputation kept.
var broker_session = null
var brokers_today: Array = []
var broker_day := -1
var show_brokers := false
var info_reports: Array = []  # recent "【name・kind】text" strings

var ui_layer: Control

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	rng.randomize()
	var loaded := SaveGame.load_from(SaveGame.DEFAULT_PATH)
	state = loaded["state"]
	monsters = MonsterData.load_from("res://data/monsters.json")["monsters"]
	params = Balance.load_from("res://config/balance.cfg")["params"]
	tutorial = Flow.tutorial_state(bool(state.get("tutorial_done", false)))
	broker_session = InfoBroker.new(params, int(state.get("day_seed", 1)))
	ui_layer = Control.new()
	ui_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(ui_layer)
	_init_particles()
	_rebuild_ui()
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a.begins_with("--autoshot-town="):
			_autoshot_town(a.trim_prefix("--autoshot-town="))
		elif a.begins_with("--autoshot-brokers="):
			_autoshot_brokers(a.trim_prefix("--autoshot-brokers="))
		elif a.begins_with("--autoshot="):
			_autoshot(a.trim_prefix("--autoshot="))

func _autoshot(path: String) -> void:
	# Verification screenshot: jump into a demo fight, capture frame.
	enter_arena()
	place_bet_and_start(0)
	play_time = 12.0
	await get_tree().create_timer(0.6).timeout
	var img := get_viewport().get_texture().get_image()
	img.save_png(path)
	print("AUTOSHOT saved ", path)
	get_tree().quit()

func _autoshot_brokers(path: String) -> void:
	# Verification screenshot: arena broker panel with one report.
	enter_arena()
	show_brokers = true
	if not brokers_today.is_empty():
		_buy_info(brokers_today[0], "hidden_state")
	_rebuild_ui()
	await get_tree().create_timer(0.6).timeout
	get_viewport().get_texture().get_image().save_png(path)
	print("AUTOSHOT saved ", path)
	get_tree().quit()

func _autoshot_town(path: String) -> void:
	tutorial = Flow.tutorial_skip()
	_rebuild_ui()
	await get_tree().create_timer(0.6).timeout
	get_viewport().get_texture().get_image().save_png(path)
	print("AUTOSHOT saved ", path)
	get_tree().quit()

func _init_particles() -> void:
	particles.clear()
	for i in 90:
		particles.append({"pos": Vector2(rng.randf_range(0, 1280),
			rng.randf_range(0, 720)), "v": rng.randf_range(20, 90),
			"s": rng.randf_range(1.5, 4.0)})

func _process(delta: float) -> void:
	var kind := Flow.particle_kind(str(state.get("weather", "sunny")))
	for p in particles:
		var pos: Vector2 = p["pos"]
		match kind:
			"rain", "lightning": pos += Vector2(-30, 320) * delta
			"leaves": pos += Vector2(90, 26) * delta
			"fog": pos += Vector2(14, 0) * delta
			_: pos += Vector2(6, -10) * delta
		if pos.y > 730: pos.y = -10
		if pos.x > 1290: pos.x = -10
		if pos.x < -20: pos.x = 1280
		p["pos"] = pos
	if screen == "arena" and phase == "fight":
		play_time += delta * play_speed
		_update_fight()
	queue_redraw()

# ---------- UI construction ----------
func _clear_ui() -> void:
	ticket_labels.clear()
	ticket_buttons.clear()
	top_bar_label = null
	speed_button = null
	for c in ui_layer.get_children():
		if c.has_meta("keep_chest"):
			continue
		c.queue_free()

func _label(text: String, pos: Vector2, size_px: int = 20,
		color: Color = Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.position = pos
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_layer.add_child(l)
	return l

func _button(text: String, rect: Rect2, callable: Callable,
		size_px: int = 20) -> Button:
	var b := Button.new()
	b.text = text
	b.position = rect.position
	b.size = rect.size
	b.add_theme_font_size_override("font_size", size_px)
	# Fire on press-down, not release: instant response (playtest fix).
	b.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	b.pressed.connect(callable)
	ui_layer.add_child(b)
	return b

func _rebuild_ui() -> void:
	_clear_ui()
	if screen == "arena":
		_build_arena_ui()
	else:
		_build_town_ui()
	if show_help:
		_build_help()
	if not tutorial.get("done", true) and screen != "arena":
		_build_tutorial()
	queue_redraw()

func _top_bar_text() -> String:
	var bar := Flow.top_bar_model(state)
	var gold := int(bar["gold"])
	if screen == "arena" and phase == "fight" and betting != null:
		gold = betting.balance  # live balance incl. instant cashout
	return "金幣 %d　總資產 %d　行動點 %d　第%d天 %s %s　身分：%s" % [
		gold, gold, bar["action_points"], bar["day"],
		bar["period_name"], bar["weather_name"], bar["title"]]

func _build_top_bar() -> void:
	top_bar_label = _label(_top_bar_text(),
		Vector2(24, 14), 20, Color(1, 0.92, 0.6))
	_button("說明", Rect2(1150, 8, 110, 40), func():
		show_help = true
		_rebuild_ui())

func _build_town_ui() -> void:
	_build_top_bar()
	_label("怪物鬥獸場・城鎮", Vector2(24, 56), 32)
	if message != "":
		_label(message, Vector2(24, 104), 20, Color(1, 0.8, 0.5))
	if screen == "town":
		var zones := Flow.town_zones()
		for i in zones.size():
			var zone: String = zones[i]
			_button(zone, Rect2(90 + i * 400, 240, 320, 180), func():
				screen = "zone"
				current_zone = zone
				message = ""
				_rebuild_ui(), 36)
		_button("鬥獸場（快捷）", Rect2(490, 470, 300, 64),
			func(): enter_arena(), 26)
	else:
		_label(current_zone, Vector2(24, 150), 28)
		var facs := Flow.facilities_in(current_zone)
		for i in facs.size():
			var f: Dictionary = facs[i]
			var label_text := str(f["name"]) + ("" if f["open"] else "（未開放）")
			_button(label_text, Rect2(90 + (i % 2) * 560, 220 + (i / 2) * 120,
				480, 90), func():
				var r := Flow.facility_tap(str(f["id"]))
				if r["action"] == "open_arena":
					enter_arena()
				else:
					message = str(f["name"]) + "：" + str(r["hint"])
					_rebuild_ui(), 28)
		_button("回城鎮", Rect2(24, 640, 160, 52), func():
			screen = "town"
			_rebuild_ui())
	_button("睡覺", Rect2(1120, 640, 136, 52), func():
		state = Flow.sleep(state)
		broker_day = -1  # new day, new broker roster
		var weather_line := ""
		if broker_session != null:
			weather_line = broker_session.check_weather_reveal(
				"tomorrow", "dawn", str(state["weather"]))
		SaveGame.save_to(SaveGame.DEFAULT_PATH, state)
		_init_particles()
		message = "睡了一覺，第 %d 天，天氣 %s" % [int(state["day"]),
			Flow.WEATHER_NAMES.get(str(state["weather"]), "")]
		if weather_line != "":
			message += "\n" + weather_line
		_rebuild_ui())

func _build_help() -> void:
	var ex := Flow.help_cashout_example(params)
	_label("玩法說明\n下注選邊看比賽，或不下注單純搶寶箱。\n比賽中每張彩票可單獨即時收手；寶箱閃爍 5 秒，點到先搶先贏，賽後集中開箱。\n%s\n收手範例：注金 100、賠率 1.9、目前勝率約六成時，收手可拿 %d 金幣。\n莊家只看總戰力，看不見屬性克制，你看得見就是你的優勢" % [
		Flow.element_chart_text(), ex], Vector2(240, 150), 22)
	_button("關閉說明", Rect2(540, 560, 200, 52), func():
		show_help = false
		_rebuild_ui())

func _build_tutorial() -> void:
	_label(str(tutorial["title"]) + "\n" + str(tutorial["line"]),
		Vector2(240, 600), 20, Color(0.75, 0.95, 1))
	_button("下一步", Rect2(900, 620, 140, 48), func():
		tutorial = Flow.tutorial_advance(tutorial)
		if tutorial["done"]:
			state["tutorial_done"] = true
			SaveGame.save_to(SaveGame.DEFAULT_PATH, state)
		_rebuild_ui())
	_button("跳過教學", Rect2(1060, 620, 160, 48), func():
		tutorial = Flow.tutorial_skip()
		state["tutorial_done"] = true
		SaveGame.save_to(SaveGame.DEFAULT_PATH, state)
		_rebuild_ui())

# ---------- Arena ----------
func enter_arena() -> void:
	screen = "arena"
	message = ""
	new_match()
	_rebuild_ui()

func _refresh_brokers() -> void:
	if broker_day != int(state.get("day", 1)):
		broker_day = int(state.get("day", 1))
		brokers_today = InfoBroker.brokers_for_day(
			int(state.get("day_seed", 1)), broker_day)

func new_match() -> void:
	_refresh_brokers()
	show_brokers = false
	info_reports = []
	match_seed = int(state.get("day_seed", 1)) * 100003 + rng.randi_range(1, 99999)
	streams = RngStreams.new(match_seed)
	match_data = TeamGen.generate_match(monsters, params, streams, 1)
	odds = Betting.match_odds(match_data["team_a"], match_data["team_b"],
		str(match_data["weather"]), 1, params)
	betting = Betting.new(int(state["gold"]), 1, params, true)
	phase = "bet"
	play_time = 0.0
	snapshots = []
	chest_spawns = []
	settle_text = ""

func _team_summary(team: Array) -> String:
	var counts := {}
	for e in team:
		var fam := str(e["monster"]["family"])
		counts[fam] = int(counts.get(fam, 0)) + 1
	var parts: Array = []
	for fam in counts:
		parts.append("%s×%d隊" % [Flow.FAMILY_NAMES.get(fam, fam), counts[fam]])
	return "、".join(parts)

func _build_arena_ui() -> void:
	_build_top_bar()
	var weather_name: String = Flow.WEATHER_NAMES.get(
		str(match_data.get("weather", "sunny")), "")
	_label("左隊 %s" % _team_summary(match_data["team_a"]), Vector2(40, 50), 18)
	_label("%s %s　右隊 %s" % [weather_name,
		Flow.PERIOD_NAMES.get(str(match_data.get("period", "morning")), ""),
		_team_summary(match_data["team_b"])], Vector2(880, 50), 18)
	if phase == "bet":
		_label("下注區　%s" % Flow.element_chart_text(),
			Vector2(40, 556), 19, Color(0.8, 0.9, 1))
		_label("注金 %d（上限 100）" % stake, Vector2(40, 596), 22)
		_button("注金-10", Rect2(280, 590, 120, 48), func():
			stake = maxi(10, stake - 10)
			_rebuild_ui())
		_button("注金+10", Rect2(412, 590, 120, 48), func():
			stake = mini(100, stake + 10)
			_rebuild_ui())
		_button("押左隊 賠率 %.2f" % float(odds["odds_a"]),
			Rect2(560, 590, 230, 56), func(): place_bet_and_start(0), 22)
		_button("押右隊 賠率 %.2f" % float(odds["odds_b"]),
			Rect2(806, 590, 230, 56), func(): place_bet_and_start(1), 22)
		_button("不下注・只搶寶箱", Rect2(1052, 590, 208, 56),
			func(): place_bet_and_start(-1), 20)
		_button("換一場", Rect2(40, 650, 140, 48), func():
			new_match()
			_rebuild_ui())
		_button("回城鎮", Rect2(196, 650, 140, 48), func():
			screen = "town"
			_rebuild_ui())
		_button("情報販子（%d位）" % brokers_today.size(),
			Rect2(352, 650, 200, 48), func():
			show_brokers = true
			_rebuild_ui(), 22)
	elif phase == "fight":
		_build_ticket_row()
		speed_button = _button("速度 x%.0f" % play_speed,
			Rect2(1140, 500, 120, 44), func():
			play_speed = 1.0 if play_speed >= 4.0 else play_speed * 2.0
			if speed_button != null:
				speed_button.text = "速度 x%.0f" % play_speed)
		_button("情報販子", Rect2(1140, 444, 120, 44), func():
			show_brokers = true
			_rebuild_ui(), 20)
		_button("退出比賽", Rect2(1140, 556, 120, 52), func():
			_exit_match(), 22)
	else:  # settle
		var settle_label := _label(settle_text, Vector2(90, 548), 20,
			Color(1, 0.95, 0.7))
		settle_label.size = Vector2(1100, 96)
		settle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_button("下一場", Rect2(420, 650, 200, 52), func():
			new_match()
			_rebuild_ui(), 24)
		_button("回城鎮", Rect2(650, 650, 200, 52), func():
			screen = "town"
			_rebuild_ui(), 24)
	if show_brokers and phase != "settle":
		_build_broker_panel()

## Broker panel inside the arena (SDD 15.2): today's 1-3 brokers with
## looks + per-kind prices; buying costs gold, never action points.
## Prices rise x1.5 in-match. Bought forecasts stay side by side,
## labelled by broker name.
func _build_broker_panel() -> void:
	var in_match := phase == "fight"
	_label("情報販子（鬥獸場內買情報不耗行動點%s）" % \
		("・賽中加價1.5倍" if in_match else ""),
		Vector2(84, 100), 24, Color(1, 0.92, 0.6))
	_button("關閉", Rect2(1090, 96, 110, 44), func():
		show_brokers = false
		_rebuild_ui(), 22)
	for i in brokers_today.size():
		var broker: Dictionary = brokers_today[i]
		var y := 152 + i * 62
		_label("%s\n%s" % [broker["name"], broker["look"]],
			Vector2(84, y), 19, broker["color"])
		for k in InfoBroker.KINDS.size():
			var kind: String = InfoBroker.KINDS[k]
			var price := InfoBroker.price_for(broker, kind, 1, in_match,
				params)
			var label_text := "%s\n%d金幣" % [
				InfoBroker.KIND_NAMES[kind], price]
			if kind == "npc_hand":
				label_text = "NPC手牌\n未開放"
			_button(label_text, Rect2(330 + k * 176, y, 166, 54), func():
				_buy_info(broker, kind), 18)
	var report_y := 152 + brokers_today.size() * 62 + 12
	var sheets: Array = broker_session.forecast_sheets()
	if sheets.size() >= 2:
		# Two bought forecasts side by side, labelled, never overwritten.
		for si in mini(2, sheets.size()):
			var sheet_label := _label("【%s的天氣預報】\n%s" % [
				sheets[si]["broker_name"], sheets[si]["text"]],
				Vector2(84 + si * 580, report_y), 16,
				Color(0.8, 0.92, 1))
			sheet_label.size = Vector2(560, 110)
			sheet_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	elif not info_reports.is_empty():
		var report_label := _label(info_reports[info_reports.size() - 1],
			Vector2(84, report_y), 17, Color(0.85, 0.95, 0.85))
		report_label.size = Vector2(1110, 120)
		report_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

func _buy_info(broker: Dictionary, kind: String) -> void:
	var context := {
		"match_data": match_data,
		"schedule": InfoBroker.make_weather_schedule(
			int(state.get("day_seed", 1)),
			str(state.get("period", "morning")),
			str(state.get("weather", "sunny"))),
		"npc_available": false, "npc_hands": [],
	}
	var r: Dictionary = broker_session.buy(broker, kind, 1,
		phase == "fight", betting.balance, context)
	if r["ok"]:
		betting.balance -= int(r["price"])
		if phase == "bet":
			state["gold"] = betting.balance
			state["total_assets"] = betting.balance
			SaveGame.save_to(SaveGame.DEFAULT_PATH, state)
		info_reports.append("【%s・%s】%s" % [broker["name"],
			InfoBroker.KIND_NAMES[kind], r["report_text"]])
		message = "向%s買了%s情報，花了 %d 金幣" % [broker["name"],
			InfoBroker.KIND_NAMES[kind], int(r["price"])]
	else:
		message = str(r.get("hint", "買情報失敗：" + str(r["error"])))
	_rebuild_ui()

func _reveal_suffix() -> String:
	var lines: Array = broker_session.reveal_lines()
	if lines.is_empty():
		return ""
	return "\n" + "\n".join(lines)

func _current_snapshot() -> Dictionary:
	if snapshots.is_empty():
		return {}
	var cur: Dictionary = snapshots[0]
	for s in snapshots:
		if float(s["at"]) <= play_time:
			cur = s
		else:
			break
	return cur

func _live_win_rate() -> float:
	var snap := _current_snapshot()
	if snap.is_empty():
		return float(odds.get("win_rate_a", 0.5))
	var hp := [0.0, 0.0]
	var max_hp := [0.0, 0.0]
	var alive := [0, 0]
	var total := [0, 0]
	for u in snap["units"]:
		var side := int(u["side"])
		max_hp[side] += float(u["max_hp"])
		total[side] += 1
		if u["alive"]:
			hp[side] += float(u["hp"])
			alive[side] += 1
	return Betting.current_win_rate(
		{"power": float(match_data["power_a"]),
			"hp_frac": hp[0] / maxf(1.0, max_hp[0]),
			"alive_frac": float(alive[0]) / maxf(1.0, float(total[0]))},
		{"power": float(match_data["power_b"]),
			"hp_frac": hp[1] / maxf(1.0, max_hp[1]),
			"alive_frac": float(alive[1]) / maxf(1.0, float(total[1]))})

func _ticket_label_text(t: Dictionary) -> String:
	return "彩票 #%d 押%s 注金%d 賠率%.2f\n收手可拿 %d" % [t["id"],
		"左隊" if t["side"] == 0 else "右隊", t["stake"], t["odds"],
		t["cashout_amount"]]

func _build_ticket_row() -> void:
	var tickets: Array = betting.active_tickets()
	if tickets.is_empty():
		_label("彩票列：無下注（搶寶箱中）", Vector2(40, 580), 22)
		return
	var wr := _live_win_rate()
	var row := Flow.ticket_row_model(tickets, wr, params)
	for i in row.size():
		var t: Dictionary = row[i]
		var x := 40 + i * 300
		var tid := int(t["id"])
		var tside := int(t["side"])
		ticket_labels[tid] = _label(_ticket_label_text(t),
			Vector2(x, 566), 20)
		ticket_buttons[tid] = _button("收手", Rect2(x, 636, 160, 48), func():
			_cashout_now(tid, tside), 22)

## Instant cashout: settle synchronously on press and update the
## button / message / gold display in the same frame - no rebuild.
func _cashout_now(tid: int, tside: int) -> void:
	if phase != "fight":
		return
	var btn := ticket_buttons.get(tid, null) as Button
	if btn != null:
		if btn.disabled:
			return
		btn.disabled = true
		btn.text = "收手中…"
	var wr_now := _live_win_rate()
	var r: Dictionary = betting.cashout(tid,
		wr_now if tside == 0 else 1.0 - wr_now)
	if r["ok"]:
		message = "收手拿到 %d 金幣" % int(r["amount"])
		if btn != null:
			btn.text = "已收手 +%d" % int(r["amount"])
	else:
		message = "收手失敗：" + str(r.get("error", ""))
		if btn != null:
			btn.disabled = false
			btn.text = "收手"
	if top_bar_label != null:
		top_bar_label.text = _top_bar_text()
	queue_redraw()

## Refresh cashout amounts in place (controls are never recreated
## mid-fight, so presses cannot be swallowed by a rebuild).
func _refresh_ticket_row() -> void:
	if betting == null:
		return
	var row := Flow.ticket_row_model(betting.active_tickets(),
		_live_win_rate(), params)
	for t in row:
		var lbl := ticket_labels.get(int(t["id"]), null) as Label
		if lbl != null:
			lbl.text = _ticket_label_text(t)
	if top_bar_label != null:
		top_bar_label.text = _top_bar_text()

func place_bet_and_start(side: int) -> void:
	if side >= 0:
		var o := float(odds["odds_a"]) if side == 0 else float(odds["odds_b"])
		var r: Dictionary = betting.place_bet(side, stake, o)
		if not r["ok"]:
			message = "下注失敗：" + str(r["error"])
			_rebuild_ui()
			return
	betting.close_betting()
	var blade := {}
	for m in monsters:
		if str(m["id"]) == "goblin_blade":
			blade = m
	battle_result = Battle.run_battle(match_data["team_a"],
		match_data["team_b"], {"seed": match_seed,
			"weather": str(match_data["weather"]), "goblin_blade": blade,
			"record_snapshots": true})
	snapshots = battle_result["snapshots"]
	# Pre-roll chest drops from death events (same streams as headless).
	chest_field = Chest.GrabField.new(params, streams)
	chest_spawns = []
	for ev in battle_result["events"]:
		if str(ev.get("type", "")) != "death":
			continue
		var grade := Chest.roll_drop(str(ev["tier"]), params,
			streams.rng("chest_drop"))
		if grade != "":
			chest_spawns.append({"at": float(ev["at"]), "grade": grade,
				"pos": Vector2(rng.randf_range(220, 1060),
					rng.randf_range(150, 470))})
	chest_spawn_idx = 0
	play_time = 0.0
	phase = "fight"
	_rebuild_ui()

func _update_fight() -> void:
	# Spawn due chests as clickable 64x64 buttons (blink 5s of sim time).
	while chest_spawn_idx < chest_spawns.size() and \
			float(chest_spawns[chest_spawn_idx]["at"]) <= play_time:
		var sp: Dictionary = chest_spawns[chest_spawn_idx]
		var cid: int = chest_field.spawn(str(sp["grade"]), float(sp["at"]))
		var pos: Vector2 = sp["pos"]
		var b := _button("寶箱\n" + str(GRADE_NAMES.get(sp["grade"], "")),
			Rect2(pos - Vector2(32, 32), Vector2(64, 64)), func():
			var r: Dictionary = chest_field.player_grab(cid, play_time)
			if r["ok"]:
				message = "搶到" + str(GRADE_NAMES.get(r["grade"], "寶箱")) + "！"
			if chest_buttons.has(cid):
				chest_buttons[cid].queue_free()
				chest_buttons.erase(cid)
			_refresh_message(), 15)
		b.set_meta("keep_chest", true)
		b.set_meta("spawn_at", float(sp["at"]))
		chest_buttons[cid] = b
		chest_spawn_idx += 1
	chest_field.update(play_time)
	# Expire chest buttons after 5s sim time.
	for cid in chest_buttons.keys().duplicate():
		var b: Button = chest_buttons[cid]
		if b.has_meta("spawn_at") and play_time >= float(b.get_meta("spawn_at")) + 5.0:
			b.queue_free()
			chest_buttons.erase(cid)
	if play_time >= float(battle_result["duration"]):
		_finish_match()
	elif int(play_time * 2.0) != int((play_time - 0.016 * play_speed) * 2.0):
		# Refresh cashout amounts twice per sim-second IN PLACE.
		# Rebuilding here used to replace buttons under the player's
		# finger and swallow/delay presses (playtest fix).
		_refresh_ticket_row()

func _refresh_message() -> void:
	queue_redraw()

## Exit mid-fight: unsettled tickets cash out at the current cashout
## price, already-collected chests open as usual (Betting.exit_match).
func _exit_match() -> void:
	if phase != "fight":
		return
	phase = "settle"
	for cid in chest_buttons.keys():
		chest_buttons[cid].queue_free()
	chest_buttons.clear()
	var opened := Chest.open_all(chest_field.collected, 1, params,
		streams.rng("chest_content"))
	var exited: Dictionary = betting.exit_match(_live_win_rate(),
		int(opened["gold"]))
	state["gold"] = betting.balance
	state["total_assets"] = betting.balance
	var inv: Array = state.get("inventory", [])
	inv.append_array(opened["items"])
	state["inventory"] = inv
	SaveGame.save_to(SaveGame.DEFAULT_PATH, state)
	settle_text = "已退出比賽：未收手彩票照當下收手價結算 +%d，寶箱 %d 個開出 %d 金幣%s，目前金幣 %d" % [
		int(exited["payout"]), chest_field.collected.size(),
		int(opened["gold"]),
		"＋道具%d件" % opened["items"].size() if opened["items"].size() > 0 else "",
		betting.balance]
	settle_text += _reveal_suffix()
	message = ""
	_rebuild_ui()

func _finish_match() -> void:
	phase = "settle"
	for cid in chest_buttons.keys():
		chest_buttons[cid].queue_free()
	chest_buttons.clear()
	var opened := Chest.open_all(chest_field.collected, 1, params,
		streams.rng("chest_content"))
	var winner := int(battle_result["winner"])
	var settled: Dictionary = betting.settle_match(winner, int(opened["gold"]))
	state["gold"] = betting.balance
	state["total_assets"] = betting.balance
	var inv: Array = state.get("inventory", [])
	inv.append_array(opened["items"])
	state["inventory"] = inv
	SaveGame.save_to(SaveGame.DEFAULT_PATH, state)
	var win_text := "和局退注" if winner == -1 else \
		("左隊獲勝" if winner == 0 else "右隊獲勝")
	settle_text = "%s！注金結算 %+d，寶箱 %d 個開出 %d 金幣%s，目前金幣 %d" % [
		win_text, int(settled["bet_payout"]), chest_field.collected.size(),
		int(opened["gold"]),
		"＋道具%d件" % opened["items"].size() if opened["items"].size() > 0 else "",
		betting.balance]
	settle_text += _reveal_suffix()
	_rebuild_ui()

# ---------- Drawing ----------
func _draw() -> void:
	var night := str(state.get("period", "morning")) in ["dusk", "night", "midnight"]
	draw_rect(Rect2(0, 0, 1280, 720),
		Color(0.07, 0.09, 0.16) if night else Color(0.1, 0.14, 0.2))
	# Weather particles above background.
	var kind := Flow.particle_kind(str(state.get("weather", "sunny")))
	var pcolor := Color(0.7, 0.85, 1, 0.7)
	if kind == "leaves": pcolor = Color(0.6, 0.9, 0.5, 0.8)
	elif kind == "dust": pcolor = Color(1, 0.95, 0.7, 0.55)
	elif kind == "fog": pcolor = Color(0.85, 0.88, 0.92, 0.35)
	elif kind == "lightning": pcolor = Color(0.85, 0.9, 1, 0.9)
	for p in particles:
		draw_circle(p["pos"], float(p["s"]), pcolor)
	if screen == "arena":
		_draw_arena()
		if show_brokers and phase != "settle":
			draw_rect(Rect2(60, 88, 1160, 462), Color(0.08, 0.1, 0.16, 0.96))
			draw_rect(Rect2(60, 88, 1160, 462), Color(0.85, 0.7, 0.35),
				false, 2)
	if message != "" and screen == "arena":
		draw_string(get_theme_default_font(), Vector2(40, 545), message,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(1, 0.85, 0.55))

func _draw_arena() -> void:
	# Momentum bar (direction only).
	var wr := _live_win_rate() if phase == "fight" else float(odds.get("win_rate_a", 0.5))
	var mom := Betting.momentum(wr)
	var bar := Flow.MOMENTUM_RECT
	draw_rect(bar, Color(0.16, 0.18, 0.24))
	var mid := bar.position.x + bar.size.x / 2.0
	var fill_w := mom / 100.0 * bar.size.x / 2.0
	if fill_w >= 0:
		draw_rect(Rect2(mid, bar.position.y, fill_w, bar.size.y),
			Color(0.95, 0.55, 0.3))
	else:
		draw_rect(Rect2(mid + fill_w, bar.position.y, -fill_w, bar.size.y),
			Color(0.35, 0.65, 0.95))
	draw_line(Vector2(mid, bar.position.y), Vector2(mid, bar.end.y),
		Color.WHITE, 2)
	var font := get_theme_default_font()
	draw_string(font, Vector2(bar.position.x + 110, bar.position.y + 20),
		Flow.momentum_text(mom), HORIZONTAL_ALIGNMENT_LEFT, -1, 17,
		Color(1, 0.92, 0.6))
	# Battlefield frame + centre line.
	var arena := Flow.ARENA_RECT
	draw_rect(arena, Color(0.13, 0.17, 0.15))
	draw_rect(arena, Color(0.45, 0.5, 0.45), false, 2)
	draw_line(Vector2(640, arena.position.y), Vector2(640, arena.end.y),
		Color(1, 1, 1, 0.25), 2)
	# 4x4 placement grids, one per side (cells never overlap).
	for gx in [0.0, 1.0, 2.0, 3.0, 5.0, 6.0, 7.0, 8.0]:
		for gy in 4:
			var cx: float = arena.position.x + 70.0 + float(gx) / 8.0 * (arena.size.x - 140.0)
			var cy: float = arena.position.y + 60.0 + float(gy) / 3.0 * (arena.size.y - 120.0)
			draw_rect(Rect2(cx - 56, cy - 50, 112, 100),
				Color(1, 1, 1, 0.07), false, 1)
	# Units from snapshot (bet phase: initial placement).
	var units: Array = []
	if phase == "bet":
		for side in 2:
			var team: Array = match_data["team_a"] if side == 0 else match_data["team_b"]
			for e in team:
				var cell: Vector2i = e["cell"]
				var pos := Vector2(float(cell.x), float(cell.y)) if side == 0 \
					else Vector2(5.0 + float(3 - cell.x), float(cell.y))
				units.append({"side": side, "name": str(e["monster"]["name"]),
					"monster_id": str(e["monster"]["id"]),
					"tier": str(e["monster"].get("tier", "")),
					"family": str(e["monster"]["family"]),
					"count": int(e.get("count", 1)), "pos": pos,
					"hp": 1.0, "max_hp": 1.0, "alive": true})
	else:
		var snap := _current_snapshot()
		if not snap.is_empty():
			units = snap["units"]
	var anim_time := Time.get_ticks_msec() / 1000.0
	var labels: Array = []  # drawn after sprites so names stay readable
	for ui in units.size():
		var u: Dictionary = units[ui]
		if not u["alive"]:
			continue
		var gp: Vector2 = u["pos"]  # grid coords x 0..8, y 0..3
		var px := arena.position.x + 70.0 + gp.x / 8.0 * (arena.size.x - 140.0)
		var py := arena.position.y + 60.0 + gp.y / 3.0 * (arena.size.y - 120.0)
		# Representative sprite (idle strip, right team flipped);
		# missing art falls back to the family colour circle.
		var tex := SpriteView.texture_for(str(u.get("monster_id", "")))
		if tex != null:
			var tier := str(u.get("tier", ""))
			# <=64px: inside the 0.55-grid separation (~67px on
			# screen) so sprites never overlap (playtest fix).
			var size_px := 64.0 if tier == "boss" else \
				(58.0 if tier == "strong" else 52.0)
			var src := SpriteView.frame_rect(tex, anim_time,
				ui * 3 + int(u["side"]) * 5)
			var dest := Rect2(px - size_px / 2.0, py - size_px / 2.0 - 2.0,
				size_px, size_px)
			if int(u["side"]) == 1:
				draw_set_transform(Vector2(px, 0), 0, Vector2(-1, 1))
				draw_texture_rect_region(tex,
					Rect2(-size_px / 2.0, dest.position.y, size_px, size_px),
					src)
				draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
			else:
				draw_texture_rect_region(tex, dest, src)
		else:
			var col: Color = FAMILY_COLORS.get(str(u["family"]), Color.GRAY)
			draw_circle(Vector2(px, py), 22, col)
			draw_arc(Vector2(px, py), 22, 0, TAU, 32, Color.WHITE, 2)
		labels.append({"px": px, "py": py,
			"text": "%s×%d" % [str(u["name"]), int(u["count"])],
			"frac": clampf(float(u["hp"]) / maxf(1.0, float(u["max_hp"])),
				0, 1)})
	# Name x count above, hp bar below; fixed offsets keep rows
	# (110px apart) from overlapping each other.
	for lb in labels:
		var px: float = lb["px"]
		var py: float = lb["py"]
		draw_string_outline(font, Vector2(px - 50, py - 38), lb["text"],
			HORIZONTAL_ALIGNMENT_CENTER, 100, 14, 4, Color(0, 0, 0, 0.85))
		draw_string(font, Vector2(px - 50, py - 38), lb["text"],
			HORIZONTAL_ALIGNMENT_CENTER, 100, 14, Color.WHITE)
		var frac: float = lb["frac"]
		draw_rect(Rect2(px - 26, py + 34, 52, 7), Color(0.2, 0.2, 0.2))
		draw_rect(Rect2(px - 26, py + 34, 52 * frac, 7),
			Color(0.4, 0.9, 0.4) if frac > 0.35 else Color(0.95, 0.4, 0.35))
