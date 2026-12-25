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
const Cards = preload("res://scripts/intervention_cards.gd")
const NpcCards = preload("res://scripts/npc_cards.gd")
const Identity = preload("res://scripts/identity.gd")
const Army = preload("res://scripts/army.gd")
const Recruit = preload("res://scripts/recruit.gd")
const Negotiation = preload("res://scripts/negotiation.gd")
const Banker = preload("res://scripts/banker.gd")
const Progression = preload("res://scripts/progression.gd")

const FAMILY_COLORS := {"dragon": Color(0.95, 0.45, 0.25),
	"deepsea": Color(0.25, 0.6, 0.95), "goblin": Color(0.45, 0.85, 0.4),
	"undead": Color(0.75, 0.8, 0.7), "vampire": Color(0.75, 0.2, 0.3),
	"demon": Color(0.85, 0.3, 0.55), "mech": Color(0.65, 0.7, 0.8),
	"elf": Color(0.55, 0.4, 0.9), "lava": Color(1.0, 0.55, 0.15),
	"void": Color(0.45, 0.3, 0.95), "slime": Color(0.45, 0.85, 0.35)}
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
var event_tier := 1  # Batch D: event tiers 1-4 selectable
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
# Intervention cards + NPC audience (Batch C): card_match holds the
# scheduled effects; playing a card re-simulates the battle with the
# same seed plus the new effect, so everything before its effective
# time is identical and the future really changes.
var npcs: Array = []
var card_match = null
var selected_card_id := ""
var hand_page := 0
var card_banner := ""
var card_banner_until := -1.0
var current_weather := ""
var weather_mutated_today := false
var effect_announced: Dictionary = {}
var broker_session = null
var brokers_today: Array = []
var broker_day := -1
var show_brokers := false
var info_reports: Array = []  # recent "【name・kind】text" strings

var by_id: Dictionary = {}
# Batch E screens: recruit / barracks / banker
var market: Dictionary = {}
var market_day := -1
var cart: Dictionary = {}
var recruit_tab := "normal"
var recruit_filter: Dictionary = {}
var army_filter: Dictionary = {}
var army_page := 0
var selected_uids: Dictionary = {}
var selected_uid := -1
var formation_draft: Array = []
var show_negotiation := false
var neg = null
var neg_context: Dictionary = {}
var neg_result: Dictionary = {}
var neg_input: LineEdit = null
var banker_matches: Array = []
var banker_day := -1
var banker_idx := 0
var banker_rake := 0.08
var banker_cap := 100
var banker_result_text := ""
var sell_confirm_uids: Array = []

var ui_layer: Control

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	rng.randomize()
	var loaded := SaveGame.load_from(SaveGame.DEFAULT_PATH)
	state = loaded["state"]
	var monster_data := MonsterData.load_from("res://data/monsters.json")
	monsters = monster_data["monsters"]
	by_id = monster_data["by_id"]
	params = Balance.load_from("res://config/balance.cfg")["params"]
	tutorial = Flow.tutorial_state(bool(state.get("tutorial_done", false)))
	broker_session = InfoBroker.new(params, int(state.get("day_seed", 1)))
	Identity.evaluate(state, by_id, params)
	Identity.ensure_free_ticket(state)
	formation_draft = (state.get("formation", []) as Array).duplicate(true)
	card_match = Cards.CardMatch.new(params)
	# Segment-1 card items had no card_id; make the collection usable.
	var inv: Array = state.get("inventory", [])
	if Cards.migrate_inventory(inv, rng) > 0:
		state["inventory"] = inv
		SaveGame.save_to(SaveGame.DEFAULT_PATH, state)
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
		elif a.begins_with("--autoshot-cards="):
			_autoshot_cards(a.trim_prefix("--autoshot-cards="))
		elif a.begins_with("--autoshot-tier4="):
			_autoshot_tier4(a.trim_prefix("--autoshot-tier4="))
		elif a.begins_with("--autoshot-recruit="):
			_autoshot_batch_e(a.trim_prefix("--autoshot-recruit="), "recruit")
		elif a.begins_with("--autoshot-barracks="):
			_autoshot_batch_e(a.trim_prefix("--autoshot-barracks="), "barracks")
		elif a.begins_with("--autoshot-banker="):
			_autoshot_batch_e(a.trim_prefix("--autoshot-banker="), "banker")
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

func _autoshot_tier4(path: String) -> void:
	# Verification screenshot: tier-4 boss battle, all families.
	event_tier = 4
	enter_arena()
	place_bet_and_start(0)
	play_time = 12.0
	await get_tree().create_timer(0.6).timeout
	get_viewport().get_texture().get_image().save_png(path)
	print("AUTOSHOT saved ", path)
	get_tree().quit()

func _autoshot_cards(path: String) -> void:
	# Verification screenshot: card hand + player/NPC play banner.
	var inv: Array = state.get("inventory", [])
	for cid in ["attack_strong", "defense_mid", "special_heal",
			"crit_rate_weak", "dice_card"]:
		Cards.add_to_inventory(inv, cid, "special")
	state["inventory"] = inv
	enter_arena()
	place_bet_and_start(0)
	play_time = 6.0
	selected_card_id = "attack_strong"
	_rebuild_ui()
	await get_tree().create_timer(0.8).timeout
	get_viewport().get_texture().get_image().save_png(path)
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

func _autoshot_batch_e(path: String, which: String) -> void:
	# Verification screenshot with a rich in-memory state (no save).
	state["gold"] = 30000
	Identity.evaluate(state, by_id, params)
	if (state.get("army", []) as Array).is_empty():
		var demo_cart := {}
		_refresh_market()
		if not market["normal"].is_empty():
			Recruit.cart_add(demo_cart, market,
				str(market["normal"][0]["monster_id"]), 10)
			Recruit.checkout_cart(state, demo_cart, 0, by_id, params, rng)
		Army.bulk_enlist(state,
			[str(state["army"][0]["monster_id"])] if not state["army"].is_empty() else [],
			by_id, params)
		formation_draft = (state.get("formation", []) as Array).duplicate(true)
	enter_facility(which)
	if which == "recruit" and not market["normal"].is_empty():
		Recruit.cart_add(cart, market,
			str(market["normal"][0]["monster_id"]), 5)
		_start_negotiation("cart", {})
		neg.offer(35)
		neg_result = neg.offer(30)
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
	neg_input = null
	if show_negotiation:
		# Negotiation panel replaces the facility UI underneath so
		# market buttons never draw over the seller's face/lines.
		_build_top_bar()
		_build_negotiation_panel()
	elif screen == "arena":
		_build_arena_ui()
	elif screen in ["recruit", "barracks", "banker"]:
		_build_facility_ui()
	else:
		_build_town_ui()
	if show_help:
		_build_help()
	if not tutorial.get("done", true) and screen in ["town", "zone"]:
		_build_tutorial()
	queue_redraw()

func _top_bar_text() -> String:
	var bar := Flow.top_bar_model(state, by_id, params)
	var gold := int(bar["gold"])
	var assets := int(bar["total_assets"])
	if screen == "arena" and phase == "fight" and betting != null:
		assets += betting.balance - gold
		gold = betting.balance  # live balance incl. instant cashout
	var ticket := "　免費券1張" if bar["free_ticket"] else ""
	return "金幣 %d　總資產 %d　行動點 %d　第%d天 %s %s　身分：%s（%s）%s" % [
		gold, assets, bar["action_points"], bar["day"],
		bar["period_name"], bar["weather_name"], bar["title"],
		"/".join(bar["icons"]), ticket]

func _save() -> void:
	Identity.evaluate(state, by_id, params)
	SaveGame.save_to(SaveGame.DEFAULT_PATH, state)

func _announce_unlocks(newly: Array) -> void:
	for identity_id in newly:
		message = "解鎖新身分：%s！" % Identity.TITLES[identity_id]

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
				elif str(r["action"]).begins_with("open_"):
					enter_facility(str(r["action"]).trim_prefix("open_"))
				else:
					message = str(f["name"]) + "：" + str(r["hint"])
					_rebuild_ui(), 28)
		_button("回城鎮", Rect2(24, 640, 160, 52), func():
			screen = "town"
			_rebuild_ui())
	_button("睡覺", Rect2(1120, 640, 136, 52), func():
		state = Flow.sleep(state, by_id, params, rng)
		broker_day = -1  # new day, new broker roster
		var weather_line := ""
		if broker_session != null:
			weather_line = broker_session.check_weather_reveal(
				"tomorrow", "dawn", str(state["weather"]),
				weather_mutated_today)
		weather_mutated_today = false
		SaveGame.save_to(SaveGame.DEFAULT_PATH, state)
		_init_particles()
		message = "睡了一覺，第 %d 天，天氣 %s" % [int(state["day"]),
			Flow.WEATHER_NAMES.get(str(state["weather"]), "")]
		var ration: Dictionary = state.get("last_ration", {})
		if not ration.is_empty():
			message += "　口糧支出 %d" % int(ration.get("paid", 0))
			if not (ration.get("unpaid_uids", []) as Array).is_empty():
				message += "，%d隻拖欠口糧忠誠下降" % \
					(ration["unpaid_uids"] as Array).size()
			if not (ration.get("fled_uids", []) as Array).is_empty():
				message += "，%d隻逃跑了！" % \
					(ration["fled_uids"] as Array).size()
		market_day = -1
		banker_day = -1
		if weather_line != "":
			message += "\n" + weather_line
		_rebuild_ui())

func _build_help() -> void:
	var ex := Flow.help_cashout_example(params)
	_label("玩法說明\n下注選邊看比賽，或不下注單純搶寶箱。\n比賽中每張彩票可單獨即時收手；寶箱閃爍 5 秒，點到先搶先贏，賽後集中開箱。\n%s\n收手範例：注金 100、賠率 1.9、目前勝率約六成時，收手可拿 %d 金幣。\n莊家只看總戰力，看不見屬性克制，你看得見就是你的優勢。\n干預卡每場限貼1張（右側手牌，寶箱可開出），動畫結束才生效、收手價隨即反映；NPC觀眾也會公開貼卡。" % [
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
	match_data = TeamGen.generate_match(monsters, params, streams,
		event_tier)
	odds = Betting.match_odds(match_data["team_a"], match_data["team_b"],
		str(match_data["weather"]), event_tier, params)
	betting = Betting.new(int(state["gold"]), event_tier, params, false)
	var npc_rng := RandomNumberGenerator.new()
	npc_rng.seed = int(hash("%d:npc_cards" % match_seed))
	npcs = NpcCards.generate_npcs(event_tier, npc_rng, params)
	if card_match == null:
		card_match = Cards.CardMatch.new(params)
	card_match.reset()
	selected_card_id = ""
	hand_page = 0
	card_banner = ""
	card_banner_until = -1.0
	effect_announced = {}
	current_weather = str(match_data["weather"])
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
		current_weather if current_weather != "" else
		str(match_data.get("weather", "sunny")), "")
	_label("左隊 %s" % _team_summary(match_data["team_a"]), Vector2(40, 50), 18)
	_label("%s %s　右隊 %s" % [weather_name,
		Flow.PERIOD_NAMES.get(str(match_data.get("period", "morning")), ""),
		_team_summary(match_data["team_b"])], Vector2(880, 50), 18)
	if phase != "settle" and not npcs.is_empty():
		_label(NpcCards.describe_npcs(npcs), Vector2(40, 74), 15,
			Color(0.85, 0.8, 0.95))
	if phase == "bet":
		_label("下注區　%s" % Flow.element_chart_text(),
			Vector2(40, 556), 19, Color(0.8, 0.9, 1))
		var caps: Array = params.get("bet_caps",
			[100, 500, 2000, 10000])
		var cap := int(caps[clampi(event_tier - 1, 0, caps.size() - 1)])
		var step := maxi(10, cap / 10)
		_label("賽事階級%d　注金 %d（上限 %d）" % [event_tier, stake, cap],
			Vector2(40, 596), 22)
		_button("注金-%d" % step, Rect2(280, 590, 120, 48), func():
			stake = maxi(10, stake - step)
			_rebuild_ui())
		_button("注金+%d" % step, Rect2(412, 590, 120, 48), func():
			stake = mini(cap, stake + step)
			_rebuild_ui())
		_button("押左隊 賠率 %.2f" % float(odds["odds_a"]),
			Rect2(560, 590, 230, 56), func(): place_bet_and_start(0), 22)
		_button("押右隊 賠率 %.2f" % float(odds["odds_b"]),
			Rect2(806, 590, 230, 56), func(): place_bet_and_start(1), 22)
		_button("不下注・只搶寶箱", Rect2(1052, 590, 208, 56),
			func(): place_bet_and_start(-1), 20)
		if Identity.free_ticket_available(state):
			var ticket_value := int(params.get("free_ticket_value", 50))
			_button("免費券押左 %d" % ticket_value,
				Rect2(560, 540, 230, 42), func():
				_place_free_bet(0), 19)
			_button("免費券押右 %d" % ticket_value,
				Rect2(806, 540, 230, 42), func():
				_place_free_bet(1), 19)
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
		for t in range(1, 5):
			var tier_no := t
			_button("%s階級%d" % ["▶" if tier_no == event_tier else "",
				tier_no], Rect2(568 + (t - 1) * 118, 650, 110, 48),
				func():
				event_tier = tier_no
				var tcaps: Array = params.get("bet_caps",
					[100, 500, 2000, 10000])
				stake = mini(stake, int(tcaps[tier_no - 1]))
				new_match()
				_rebuild_ui(), 20)
	elif phase == "fight":
		_build_ticket_row()
		_build_card_hand()
		if selected_card_id != "":
			_build_card_target_popup()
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
			var price := InfoBroker.price_for(broker, kind, event_tier, in_match,
				params)
			var label_text := "%s\n%d金幣" % [
				InfoBroker.KIND_NAMES[kind], price]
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
		"npc_available": not npcs.is_empty(),
		"npc_hands": NpcCards.hands_for_broker(npcs, params),
	}
	var r: Dictionary = broker_session.buy(broker, kind, event_tier,
		phase == "fight", betting.balance, context)
	if r["ok"]:
		betting.balance -= int(r["price"])
		if phase == "bet":
			state["gold"] = betting.balance
			_save()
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
	var base_wr := Betting.current_win_rate(
		{"power": float(match_data["power_a"]),
			"hp_frac": hp[0] / maxf(1.0, max_hp[0]),
			"alive_frac": float(alive[0]) / maxf(1.0, float(total[0]))},
		{"power": float(match_data["power_b"]),
			"hp_frac": hp[1] / maxf(1.0, max_hp[1]),
			"alive_frac": float(alive[1]) / maxf(1.0, float(total[1]))})
	# Active card effects move the cashout price immediately; pending
	# (still animating) effects do not.
	if card_match != null:
		return Cards.adjusted_win_rate(base_wr, card_match.effects,
			play_time)
	return base_wr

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

func _place_free_bet(side: int) -> void:
	var used := Identity.use_free_ticket(state, params)
	if not used["ok"]:
		message = str(used["error"])
		_rebuild_ui()
		return
	var o := float(odds["odds_a"]) if side == 0 else float(odds["odds_b"])
	var r: Dictionary = betting.place_free_bet(side,
		int(used["value"]), o)
	if not r["ok"]:
		message = "免費券下注失敗：" + str(r["error"])
		_rebuild_ui()
		return
	_save()
	betting.close_betting()
	play_time = 0.0
	chest_field = Chest.GrabField.new(params, streams)
	chest_spawns = []
	chest_spawn_idx = 0
	_run_battle()
	phase = "fight"
	_rebuild_ui()

func place_bet_and_start(side: int) -> void:
	if side >= 0:
		var o := float(odds["odds_a"]) if side == 0 else float(odds["odds_b"])
		var r: Dictionary = betting.place_bet(side, stake, o)
		if not r["ok"]:
			message = "下注失敗：" + str(r["error"])
			_rebuild_ui()
			return
	betting.close_betting()
	play_time = 0.0
	chest_field = Chest.GrabField.new(params, streams)
	chest_spawns = []
	chest_spawn_idx = 0
	_run_battle()
	phase = "fight"
	_rebuild_ui()

func _monster_by_id(mid: String) -> Dictionary:
	for m in monsters:
		if str(m["id"]) == mid:
			return m
	return {}

func _blade_monster() -> Dictionary:
	return _monster_by_id("goblin_blade")

## (Re-)simulate the battle with the same seed and every scheduled
## card effect. Effects only start at their effective time, so the
## already-watched past is bit-identical and the future changes.
func _run_battle() -> void:
	battle_result = Battle.run_battle(match_data["team_a"],
		match_data["team_b"], {"seed": match_seed,
			"weather": str(match_data["weather"]),
			"period": str(match_data.get("period", "morning")),
			"goblin_blade": _blade_monster(),
			"small_slime": _monster_by_id("small_slime"),
			"record_snapshots": true,
			"card_effects": card_match.effects if card_match != null
				else []})
	snapshots = battle_result["snapshots"]
	_rebuild_future_chest_spawns()

## Chest spawns derive deterministically from battle events, so a
## card re-simulation keeps already-spawned/collected chests and
## only replaces future drops (incl. extra-chests card drops).
func _rebuild_future_chest_spawns() -> void:
	var kept: Array = []
	for sp in chest_spawns:
		if float(sp["at"]) <= play_time:
			kept.append(sp)
	var future: Array = []
	for ev in battle_result["events"]:
		var at := float(ev.get("at", 0.0))
		if at <= play_time:
			continue
		if str(ev.get("type", "")) == "death":
			var drop_rng := RandomNumberGenerator.new()
			drop_rng.seed = int(hash("%d:chest:%d:%.2f" % [
				match_seed, int(ev["unit_id"]), at]))
			var grade := Chest.roll_drop(str(ev["tier"]), params, drop_rng)
			if grade != "":
				future.append({"at": at, "grade": grade,
					"pos": Vector2(drop_rng.randf_range(220, 1060),
						drop_rng.randf_range(150, 470))})
		elif str(ev.get("type", "")) == "extra_chests":
			for i in int(ev.get("count", 3)):
				var extra_rng := RandomNumberGenerator.new()
				extra_rng.seed = int(hash("%d:extra_chest:%.2f:%d" % [
					match_seed, at, i]))
				var roll := extra_rng.randf()
				var grade := "small" if roll < 0.4 else \
					("mid" if roll < 0.9 else "high")
				future.append({"at": at + 0.4 * float(i),
					"grade": grade,
					"pos": Vector2(extra_rng.randf_range(220, 1060),
						extra_rng.randf_range(150, 470))})
	future.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["at"]) < float(b["at"]))
	chest_spawns = kept + future
	chest_spawn_idx = kept.size()

## Right-side intervention-card hand (SDD §11/§15.3): owned cards from
## the collection; one play per match, then the hand locks.
func _build_card_hand() -> void:
	_label("干預卡", Vector2(1168, 84), 17, Color(1, 0.92, 0.6))
	if card_match != null and card_match.player_played:
		_label("本場\n已貼卡", Vector2(1168, 116), 16,
			Color(0.75, 0.8, 0.85))
		return
	var owned := Cards.owned_summary(state.get("inventory", []), params)
	if owned.is_empty():
		_label("無干預卡\n寶箱可開出", Vector2(1168, 116), 15,
			Color(0.75, 0.8, 0.85))
		return
	var page_size := 5
	var pages := int(ceil(float(owned.size()) / float(page_size)))
	hand_page = clampi(hand_page, 0, pages - 1)
	for i in page_size:
		var idx := hand_page * page_size + i
		if idx >= owned.size():
			break
		var entry: Dictionary = owned[idx]
		var cid := str(entry["card_id"])
		var card: Dictionary = entry["card"]
		var prefix := "▶" if cid == selected_card_id else ""
		_button("%s%s\n×%d" % [prefix, card["short_name"],
			int(entry["count"])],
			Rect2(1166, 112 + i * 52, 108, 48), func():
			selected_card_id = "" if selected_card_id == cid else cid
			_rebuild_ui(), 16)
	if pages > 1:
		_button("換頁 %d/%d" % [hand_page + 1, pages],
			Rect2(1166, 376, 108, 40), func():
			hand_page = (hand_page + 1) % pages
			_rebuild_ui(), 15)

## Target-side chooser for the selected card (sign flip included).
func _build_card_target_popup() -> void:
	var card := Cards.card_by_id(selected_card_id, params)
	if card.is_empty():
		return
	_label("貼出%s：%s" % [card["name"], card["desc"]],
		Vector2(300, 440), 19, Color(1, 0.92, 0.6))
	var options: Array = []  # [text, side, sign]
	match str(card["kind"]):
		"attr":
			options = [["增益左隊", 0, 1], ["削弱左隊", 0, -1],
				["增益右隊", 1, 1], ["削弱右隊", 1, -1]]
		"dice":
			options = [["確認擲骰", 0, 1]]
		"special":
			match str(card["special"]):
				"skill_delay":
					options = [["延遲左隊", 0, -1], ["延遲右隊", 1, -1]]
				"extra_chests", "weather_mutation":
					options = [["確認貼出", 0, 1]]
				_:
					options = [["貼左隊", 0, 1], ["貼右隊", 1, 1]]
	for i in options.size():
		var opt: Array = options[i]
		var side := int(opt[1])
		var sign := int(opt[2])
		_button(str(opt[0]), Rect2(300 + i * 168, 476, 158, 50), func():
			_play_player_card(side, sign), 20)
	_button("取消", Rect2(300 + options.size() * 168, 476, 110, 50),
		func():
		selected_card_id = ""
		_rebuild_ui(), 20)

func _play_player_card(side: int, sign: int) -> void:
	if phase != "fight" or selected_card_id == "":
		return
	var inv: Array = state.get("inventory", [])
	if Cards.count_owned(inv, selected_card_id) <= 0:
		message = "手牌裡沒有這張卡"
		selected_card_id = ""
		_rebuild_ui()
		return
	var card := Cards.card_by_id(selected_card_id, params)
	var r: Dictionary = card_match.play_player(selected_card_id, side,
		sign, play_time, rng, current_weather)
	if not r["ok"]:
		message = "貼卡失敗：" + str(r["error"])
		selected_card_id = ""
		_rebuild_ui()
		return
	Cards.consume_one(inv, selected_card_id)
	state["inventory"] = inv  # persisted at settle/exit save
	if str(card.get("special", "")) == "weather_mutation":
		weather_mutated_today = true
	card_banner = "玩家貼出%s！\n%s（動畫結束才生效）" % [
		card["name"], r["text"]]
	card_banner_until = float(r["effective_at"])
	message = card_banner.replace("\n", " ")
	selected_card_id = ""
	_run_battle()
	_rebuild_ui()
	_refresh_ticket_row()

func _hp_fracs() -> Array:
	var snap := _current_snapshot()
	var hp := [0.0, 0.0]
	var max_hp := [0.0, 0.0]
	if not snap.is_empty():
		for u in snap["units"]:
			var side := int(u["side"])
			max_hp[side] += float(u["max_hp"])
			if u["alive"]:
				hp[side] += float(u["hp"])
	return [hp[0] / maxf(1.0, max_hp[0]), hp[1] / maxf(1.0, max_hp[1])]

## NPC audience plays publicly at staggered times; the banner and
## message announce it and the cashout price reflects the effect
## after the animation (SDD §15.4).
func _npc_take_turns() -> void:
	for npc in npcs:
		if bool(npc["played"]) or play_time < float(npc["decision_at"]):
			continue
		var decision := NpcCards.decide(npc, {
			"win_rate_a": _live_win_rate(),
			"effects": card_match.effects, "now": play_time,
			"hp_frac": _hp_fracs()}, params)
		if decision.is_empty():
			npc["retries"] = int(npc["retries"]) + 1
			npc["decision_at"] = play_time + 5.0
			continue
		var card := Cards.card_by_id(str(decision["card_id"]), params)
		var r: Dictionary = card_match.play_npc(
			str(decision["card_id"]), int(decision["side"]),
			int(decision["sign"]), play_time, rng, str(npc["name"]),
			current_weather)
		if not r["ok"]:
			npc["decision_at"] = play_time + 5.0
			continue
		NpcCards.mark_played(npc, str(decision["card_id"]))
		if str(card.get("special", "")) == "weather_mutation":
			weather_mutated_today = true
		card_banner = "%s（押%s）公開貼出%s！\n%s" % [npc["name"],
			"左隊" if int(npc["side"]) == 0 else "右隊",
			card["name"], r["text"]]
		card_banner_until = float(r["effective_at"])
		message = card_banner.replace("\n", " ")
		_run_battle()
		_rebuild_ui()
		_refresh_ticket_row()
		return  # one NPC per frame; times are staggered anyway

func _announce_due_effects() -> void:
	if card_match == null:
		return
	for i in card_match.plays.size():
		var play: Dictionary = card_match.plays[i]
		if effect_announced.has(i) \
				or play_time < float(play["effective_at"]):
			continue
		effect_announced[i] = true
		message = "卡片生效：%s（收手價已反映）" % play["text"]
		var snap := _current_snapshot()
		if not snap.is_empty() and str(snap.get("weather", "")) != "":
			current_weather = str(snap["weather"])
		_refresh_ticket_row()

func _update_fight() -> void:
	_npc_take_turns()
	_announce_due_effects()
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
	var opened := Chest.open_all(chest_field.collected, event_tier, params,
		streams.rng("chest_content"))
	var exited: Dictionary = betting.exit_match(_live_win_rate(),
		int(opened["gold"]))
	state["gold"] = betting.balance
	Identity.evaluate(state, by_id, params)
	var inv: Array = state.get("inventory", [])
	inv.append_array(opened["items"])
	state["inventory"] = inv
	SaveGame.save_to(SaveGame.DEFAULT_PATH, state)
	settle_text = "已退出比賽：未收手彩票照當下收手價結算 +%d，寶箱 %d 個開出 %d 金幣%s，目前金幣 %d" % [
		int(exited["payout"]), chest_field.collected.size(),
		int(opened["gold"]),
		"＋道具%d件" % opened["items"].size() if opened["items"].size() > 0 else "",
		betting.balance]
	settle_text += "\n" + card_match.summary_text() + _reveal_suffix()
	message = ""
	_rebuild_ui()

func _finish_match() -> void:
	phase = "settle"
	for cid in chest_buttons.keys():
		chest_buttons[cid].queue_free()
	chest_buttons.clear()
	var opened := Chest.open_all(chest_field.collected, event_tier, params,
		streams.rng("chest_content"))
	var winner := int(battle_result["winner"])
	var settled: Dictionary = betting.settle_match(winner, int(opened["gold"]))
	state["gold"] = betting.balance
	Identity.evaluate(state, by_id, params)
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
	settle_text += "\n" + card_match.summary_text() + _reveal_suffix()
	_rebuild_ui()

# ---------- Batch E facilities (recruit / barracks / banker) ----------
func enter_facility(which: String) -> void:
	screen = which
	message = ""
	if which == "recruit":
		_refresh_market()
	elif which == "banker":
		_refresh_banker()
	elif which == "barracks":
		Army.reveal_all(state.get("army", []))
		formation_draft = (state.get("formation", []) as Array).duplicate(true)
	_rebuild_ui()

func _refresh_market() -> void:
	if market_day != int(state.get("day", 1)):
		market_day = int(state.get("day", 1))
		market = Recruit.market_for_day(monsters, state, params)

func _refresh_banker() -> void:
	if banker_day != int(state.get("day", 1)):
		banker_day = int(state.get("day", 1))
		banker_matches = Banker.openable_matches(monsters, state, params)
		banker_idx = 0
		_sync_banker_settings()

func _sync_banker_settings() -> void:
	if banker_matches.is_empty():
		return
	var entry: Dictionary = banker_matches[banker_idx]
	banker_rake = float(entry["default_rake"])
	banker_cap = Identity.banker_bet_cap(state, int(entry["tier"]),
		by_id, params)

func _build_facility_ui() -> void:
	_build_top_bar()
	var titles := {"recruit": "招募市場", "barracks": "軍營派軍區",
		"banker": "莊家廳"}
	_label(titles[screen], Vector2(24, 52), 30)
	if message != "":
		var msg := _label(message, Vector2(300, 56), 19,
			Color(1, 0.85, 0.55))
		msg.size = Vector2(950, 30)
	_button("回城鎮", Rect2(24, 652, 150, 48), func():
		screen = "town"
		_rebuild_ui(), 22)
	match screen:
		"recruit": _build_recruit_ui()
		"barracks": _build_barracks_ui()
		"banker": _build_banker_ui()

const FILTER_FAMILIES: Array = ["", "dragon", "deepsea", "goblin",
	"undead", "vampire", "demon", "mech", "elf", "lava", "void", "slime"]
const FILTER_ELEMENTS: Array = ["", "metal", "wood", "water",
	"fire", "earth", "neutral"]
const FILTER_ROLES: Array = ["", "melee", "ranged", "tank",
	"assassin", "healer", "mage", "charger", "bomber", "brute",
	"boss", "ghost", "elite", "sniper", "turret"]
const FILTER_TIERS: Array = ["", "weak", "lesser", "strong", "boss"]

func _filter_buttons(filters: Dictionary, y: float) -> void:
	var specs := [
		["family", FILTER_FAMILIES, "家族"],
		["element", FILTER_ELEMENTS, "屬性"],
		["role", FILTER_ROLES, "role"],
		["tier", FILTER_TIERS, "tier"],
	]
	for i in specs.size():
		var key: String = specs[i][0]
		var options: Array = specs[i][1]
		var current := str(filters.get(key, ""))
		var shown := current
		if key == "family" and current != "":
			shown = Flow.FAMILY_NAMES.get(current, current)
		elif key == "element" and current != "":
			shown = Flow.ELEMENT_NAMES.get(current, current)
		elif key == "tier" and current != "":
			shown = Army.TIER_NAMES.get(current, current)
		_button("%s：%s" % [specs[i][2],
			shown if shown != "" else "全部"],
			Rect2(24 + i * 210, y, 200, 40), func():
			var idx := options.find(str(filters.get(key, "")))
			filters[key] = options[(idx + 1) % options.size()]
			army_page = 0
			_rebuild_ui(), 18)

func _species_matches(entry: Dictionary, filters: Dictionary) -> bool:
	for key in ["family", "element", "role", "tier"]:
		var want := str(filters.get(key, ""))
		if want != "" and str(entry.get(key, "")) != want:
			return false
	return true

# --- Recruit market UI ---
func _build_recruit_ui() -> void:
	_refresh_market()
	# Boss banner on top (red dot only for boss appearance).
	var boss: Dictionary = market.get("boss", {})
	if boss.is_empty():
		_label("【Boss橫幅】今日無Boss刷新（下次約第%d天）" % \
			int(market.get("next_boss_day", 0)),
			Vector2(24, 96), 20, Color(0.65, 0.68, 0.75))
	else:
		_label("【Boss出現！】%s %s %d星 全公開 價格 %d %s" % [
			boss["name"], Flow.FAMILY_NAMES.get(str(boss["family"]), ""),
			int(boss["stars"]), int(boss["price"]),
			"（已拒絕招募）" if boss["refused"] else ""],
			Vector2(24, 96), 22, Color(1, 0.55, 0.45))
		if not boss["refused"]:
			_button("談Boss殺價（上限10%）", Rect2(880, 90, 180, 44),
				func(): _start_negotiation("boss", boss), 18)
			_button("原價招募Boss", Rect2(1070, 90, 180, 44), func():
				_buy_offer_now(boss, 0), 18)
	_button("普通怪（盲盒）", Rect2(24, 140, 200, 44), func():
		recruit_tab = "normal"
		_rebuild_ui(), 20)
	_button("菁英（逐隻談）", Rect2(236, 140, 200, 44), func():
		recruit_tab = "elite"
		_rebuild_ui(), 20)
	_filter_buttons(recruit_filter, 192)
	if recruit_tab == "normal":
		var rows: Array = []
		for entry in market["normal"]:
			if _species_matches(entry, recruit_filter):
				rows.append(entry)
		for i in mini(rows.size(), 8):
			var entry: Dictionary = rows[i]
			var mid := str(entry["monster_id"])
			var y := 244 + i * 48
			var in_cart := int(cart.get(mid, {}).get("qty", 0))
			_label("%s（%s/%s/%s）盲盒 單價%d 上限%d 購物車%d" % [
				entry["name"],
				Flow.FAMILY_NAMES.get(str(entry["family"]), ""),
				Flow.ELEMENT_NAMES.get(str(entry["element"]), ""),
				Army.TIER_NAMES.get(str(entry["tier"]), ""),
				int(entry["unit_price"]), int(entry["stock_cap"]),
				in_cart], Vector2(24, y + 8), 19)
			for delta in [-10, -1, 1, 10]:
				var d: int = delta
				_button("%+d" % d,
					Rect2(760 + ([-10, -1, 1, 10].find(d)) * 76, y, 68, 42),
					func():
					Recruit.cart_add(cart, market, mid, d)
					_rebuild_ui(), 18)
		_label("購物車 %d 隻 總價 %d 金幣（整車殺價上限30%%，失敗沒折扣）" % [
			Recruit.cart_count(cart), Recruit.cart_total(cart)],
			Vector2(24, 632), 20, Color(1, 0.92, 0.6))
		_button("整車殺價", Rect2(700, 624, 170, 48), func():
			if cart.is_empty():
				message = "購物車是空的"
				_rebuild_ui()
			else:
				_start_negotiation("cart", {}), 20)
		_button("原價結帳", Rect2(882, 624, 170, 48), func():
			_checkout_now(0), 20)
		_button("清空", Rect2(1064, 624, 110, 48), func():
			cart.clear()
			_rebuild_ui(), 20)
	else:
		var rows2: Array = []
		for entry in market["elite"]:
			if _species_matches(entry, recruit_filter):
				rows2.append(entry)
		for i in mini(rows2.size(), 6):
			var entry: Dictionary = rows2[i]
			var y := 244 + i * 62
			_label("%s（%s/%s）菁英 %d星 半公開 價格%d %s" % [
				entry["name"],
				Flow.FAMILY_NAMES.get(str(entry["family"]), ""),
				Flow.ELEMENT_NAMES.get(str(entry["element"]), ""),
				int(entry["stars"]), int(entry["price"]),
				"（已拒絕招募）" if entry["refused"] else ""],
				Vector2(24, y + 10), 20)
			if not entry["refused"]:
				_button("逐隻殺價（上限20%）", Rect2(760, y, 210, 48),
					func(): _start_negotiation("elite", entry), 18)
				_button("原價招募", Rect2(982, y, 150, 48), func():
					_buy_offer_now(entry, 0), 18)

func _checkout_now(discount_points: int) -> void:
	var r := Recruit.checkout_cart(state, cart, discount_points,
		by_id, params, rng)
	if r["ok"]:
		message = "招募完成：%d隻進軍營揭曉，付 %d 金幣" % [
			(r["added_uids"] as Array).size(), int(r["total_paid"])]
		_announce_unlocks(Identity.evaluate(state, by_id, params))
		_save()
		market_day = -1
		_refresh_market()
	else:
		message = "結帳失敗：" + str(r["error"])
	_rebuild_ui()

func _buy_offer_now(offer: Dictionary, discount_points: int) -> void:
	var r := Recruit.buy_offer(state, offer, discount_points,
		by_id, params, rng)
	if r["ok"]:
		message = "招募 %s 成功，付 %d 金幣" % [offer["name"],
			int(r["total_paid"])]
		_announce_unlocks(Identity.evaluate(state, by_id, params))
		_save()
	else:
		message = "招募失敗：" + str(r["error"])
	_rebuild_ui()

# --- Negotiation panel (face layers + lines, no anger % shown) ---
func _start_negotiation(kind: String, offer: Dictionary) -> void:
	var category := "normal" if kind == "cart" else kind
	var base := Recruit.cart_total(cart) if kind == "cart" \
		else int(offer.get("price", 0))
	neg = Negotiation.new(category, base, params, rng)
	neg_context = {"kind": kind, "offer": offer, "base": base}
	neg_result = {}
	show_negotiation = true
	_rebuild_ui()

func _build_negotiation_panel() -> void:
	var offer: Dictionary = neg_context.get("offer", {})
	var target := "整車 %d 隻" % Recruit.cart_count(cart) \
		if neg_context.get("kind") == "cart" \
		else str(offer.get("name", ""))
	_label("殺價談判：%s　原價 %d　折扣上限 %d%%" % [target,
		int(neg_context.get("base", 0)), neg.cap_points],
		Vector2(240, 130), 24, Color(1, 0.92, 0.6))
	var stage := int(neg_result.get("expression_stage", 1))
	var face: Dictionary = neg_result.get("face",
		Negotiation.FACES[1])
	var face_text := "眉 %s\n眼 %s%s\n嘴 %s%s\n（%s・%s）" % [
		face["brows"], face["eyes"], " 💧" if face["sweat"] else "",
		face["mouth"], " 💢" if face["vein"] else "",
		neg_result.get("expression_name", "平常臉"), face["action"]]
	_label(face_text, Vector2(280, 190), 30)
	var line := str(neg_result.get("line", "想減多少？你開口吧。"))
	var line_label := _label("「%s」" % line, Vector2(560, 200), 24,
		Color(0.85, 0.95, 1))
	line_label.size = Vector2(520, 80)
	line_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label("對方目前讓步：減 %d 點（成交價 %d）　已出價 %d 次" % [
		neg.counter_points,
		Negotiation.final_price(int(neg_context["base"]),
			neg.counter_points), neg.offers],
		Vector2(560, 290), 20)
	if neg.finished:
		var outcome := Negotiation.failure_outcome(neg.category)
		if neg.failed:
			_label(str(outcome["text"]), Vector2(560, 330), 20,
				Color(1, 0.6, 0.5))
			if bool(outcome["can_buy"]):
				_button("照原價結帳", Rect2(560, 380, 200, 52), func():
					show_negotiation = false
					_checkout_now(0), 20)
		_button("關閉", Rect2(780, 380, 160, 52), func():
			show_negotiation = false
			_rebuild_ui(), 20)
		return
	_label("想減點數（自由輸入）：", Vector2(560, 340), 20)
	neg_input = LineEdit.new()
	neg_input.position = Vector2(760, 334)
	neg_input.size = Vector2(120, 44)
	neg_input.text = "25"
	neg_input.add_theme_font_size_override("font_size", 22)
	ui_layer.add_child(neg_input)
	_button("出價", Rect2(892, 334, 120, 48), func():
		var ask := int(neg_input.text) if neg_input != null else 0
		neg_result = neg.offer(ask)
		if str(neg_result["status"]) == "accepted":
			_finish_negotiation(int(neg_result["discount_points"]))
		elif str(neg_result["status"]) == "angry":
			_negotiation_failed()
		_rebuild_ui(), 20)
	_button("接受對方讓步（減%d）" % neg.counter_points,
		Rect2(560, 400, 260, 52), func():
		neg_result = neg.accept_counter()
		_finish_negotiation(int(neg_result["discount_points"])), 20)
	_button("放棄談判", Rect2(832, 400, 160, 52), func():
		neg.walk_away()
		show_negotiation = false
		message = "放棄談判"
		_rebuild_ui(), 20)
	_label("提示：減20點內直接接受；21–49點對方還價；開口減50點以上直接不談。讀表情與還價幅度判斷。",
		Vector2(240, 500), 17, Color(0.75, 0.8, 0.9))

func _finish_negotiation(discount_points: int) -> void:
	show_negotiation = false
	message = "談判成交：減 %d 點！" % discount_points
	if neg_context.get("kind") == "cart":
		_checkout_now(discount_points)
	else:
		_buy_offer_now(neg_context["offer"], discount_points)

func _negotiation_failed() -> void:
	var kind := str(neg_context.get("kind", ""))
	if kind in ["elite", "boss"]:
		Recruit.mark_refused(state,
			str(neg_context["offer"].get("offer_id", "")))
		_save()
		market_day = -1
		_refresh_market()
	message = "對方生氣翻桌！"

# --- Barracks / deployment UI ---
func _build_barracks_ui() -> void:
	if not Identity.is_unlocked(state, "army"):
		_label("尚未解鎖組軍身分。%s\n先下注、搶寶箱累積總資產。" % \
			Identity.unlock_hint(state, by_id, params),
			Vector2(24, 140), 24, Color(1, 0.8, 0.5))
		return
	_filter_buttons(army_filter, 96)
	var army: Array = state.get("army", [])
	var trash_mode := str(army_filter.get("trash", "hide"))
	_button("垃圾桶頁籤：%s" % ("顯示中" if trash_mode == "only"
		else "隱藏"), Rect2(880, 96, 220, 40), func():
		army_filter["trash"] = "hide" if trash_mode == "only" else "only"
		army_page = 0
		_rebuild_ui(), 18)
	var filtered := Army.filter_individuals(army, by_id, army_filter)
	filtered = Army.sort_individuals(filtered, by_id, params, "stars")
	_label("軍隊 %d 隻（篩選後 %d）　每日口糧約 %d 金幣　已選 %d" % [
		army.size(), filtered.size(),
		Progression.daily_ration_total(army, by_id, params),
		selected_uids.size()], Vector2(24, 142), 19)
	var page_size := 8
	var pages := maxi(1, int(ceil(float(filtered.size())
		/ float(page_size))))
	army_page = clampi(army_page, 0, pages - 1)
	for i in page_size:
		var idx := army_page * page_size + i
		if idx >= filtered.size():
			break
		var ind: Dictionary = filtered[idx]
		var uid := int(ind["uid"])
		var m: Dictionary = by_id[str(ind["monster_id"])]
		var y := 176 + i * 46
		var mark := "☑" if selected_uids.has(uid) else "☐"
		_button("%s %s %d星 忠誠%d%s%s" % [mark, m["name"],
			int(ind["stars"]), int(ind["loyalty"]),
			" 極品" if ind.get("premium", false) else "",
			" 🔒" if ind.get("locked", false) else ""],
			Rect2(24, y, 340, 42), func():
			selected_uid = uid
			if selected_uids.has(uid):
				selected_uids.erase(uid)
			else:
				selected_uids[uid] = true
			_rebuild_ui(), 18)
	if pages > 1:
		_button("上一頁", Rect2(24, 548, 100, 40), func():
			army_page = maxi(0, army_page - 1)
			_rebuild_ui(), 18)
		_button("下一頁 %d/%d" % [army_page + 1, pages],
			Rect2(132, 548, 140, 40), func():
			army_page = mini(pages - 1, army_page + 1)
			_rebuild_ui(), 18)
	# Bulk operations on the selection (locked auto-skipped).
	var bulk_y := 596
	_button("批量賣回", Rect2(24, bulk_y, 130, 44), func():
		var preview := Army.sell_preview(state,
			selected_uids.keys(), by_id, params)
		sell_confirm_uids = preview["sellable_uids"]
		message = "預估回收 %d 金幣（%d隻，鎖定跳過%d隻）按確認賣回" % [
			int(preview["total"]), sell_confirm_uids.size(),
			(preview["skipped_locked"] as Array).size()]
		_rebuild_ui(), 18)
	_button("確認賣回", Rect2(162, bulk_y, 130, 44), func():
		if sell_confirm_uids.is_empty():
			message = "先選怪物並按批量賣回看預估"
		else:
			var r := Army.sell(state, sell_confirm_uids, by_id, params)
			message = "賣回 %d 隻，得 %d 金幣" % [
				(r["sold_uids"] as Array).size(),
				int(r["gold_gained"])]
			selected_uids.clear()
			sell_confirm_uids = []
			formation_draft = (state.get("formation", []) as Array).duplicate(true)
			_save()
		_rebuild_ui(), 18)
	_button("批量餵口糧", Rect2(300, bulk_y, 150, 44), func():
		var r := Army.bulk_feed_ration(state, selected_uids.keys(),
			by_id, params)
		message = "餵了 %d 隻，花 %d 金幣，忠誠上升" % [
			(r["fed_uids"] as Array).size(), int(r["spent"])]
		_save()
		_rebuild_ui(), 18)
	_button("丟垃圾桶/取出", Rect2(458, bulk_y, 170, 44), func():
		var n := Army.set_trash(state.get("army", []),
			selected_uids.keys(), trash_mode != "only")
		message = "已處理 %d 隻（鎖定跳過）" % n
		_save()
		_rebuild_ui(), 18)
	# Detail panel
	var detail_ind := Army.find_individual(army, selected_uid)
	if not detail_ind.is_empty():
		var d := Army.detail(detail_ind,
			by_id[str(detail_ind["monster_id"])], params)
		_label("%s %d星\nHP%.0f 攻%.0f 防%.0f 速%.0f\n技能 %s CD%.0f\n忠誠%d 體力%d 品質%.2f%s\n賣回%d 口糧%.1f/天%s" % [
			d["name"], int(d["stars"]), float(d["hp"]),
			float(d["atk"]), float(d["def"]), float(d["speed"]),
			d["skill_name"], float(d["skill_cd"]),
			int(d["loyalty"]), int(d["stamina"]),
			float(d["quality"]),
			" 極品" if d["premium"] else "",
			int(d["sellback"]), float(d["ration_per_day"]),
			"\n忠誠過低拒戰！" if d["refuses"] else ""],
			Vector2(660, 176), 19)
		_button("極品鎖定切換", Rect2(660, 330, 180, 44), func():
			var r := Army.toggle_lock(state.get("army", []), selected_uid)
			message = "已鎖定（批量操作跳過）" if r.get("locked", false) \
				else "已解鎖"
			_save()
			_rebuild_ui(), 18)
		_button("編入陣型（選格子）", Rect2(660, 382, 220, 44), func():
			message = "點右側4x4格子，把%s整隊編入" % \
				by_id[str(detail_ind["monster_id"])]["name"]
			_rebuild_ui(), 18)
	# Formation grid 4x4 with live synergy
	_label("派軍區 4x4（最多10隊）", Vector2(930, 142), 20)
	var cell_owner := {}
	for ei in formation_draft.size():
		var entry: Dictionary = formation_draft[ei]
		var cell: Array = entry["cell"]
		cell_owner[Vector2i(int(cell[0]), int(cell[1]))] = ei
		var em: Dictionary = by_id.get(str(entry["monster_id"]), {})
		if not em.is_empty() and str(em["tier"]) == "boss":
			cell_owner[Vector2i(int(cell[0]) + 1, int(cell[1]))] = ei
	for gy in 4:
		for gx in 4:
			var cell := Vector2i(gx, gy)
			var text := "＋"
			if cell_owner.has(cell):
				var entry2: Dictionary = formation_draft[
					int(cell_owner[cell])]
				var em2: Dictionary = by_id[str(entry2["monster_id"])]
				text = "%s\n×%d" % [em2["name"],
					(entry2["uids"] as Array).size()]
			_button(text, Rect2(930 + gx * 82, 176 + gy * 82, 78, 78),
				func(): _formation_cell_tap(cell), 15)
	var preview := Army.synergy_preview(formation_draft, by_id)
	var validation := Army.validate_formation(state,
		formation_draft, by_id, params)
	_label("總成本 %.0f　%s\n%s" % [
		Army.formation_cost(formation_draft, by_id),
		preview["bonus_text"],
		"陣型可出戰" if validation["ok"]
			else "；".join(validation["errors"])],
		Vector2(660, 440), 18, Color(0.85, 0.95, 0.85))
	_button("保存陣型", Rect2(660, 520, 150, 48), func():
		var r := Army.save_formation(state, formation_draft,
			by_id, params)
		message = "陣型已保存，總成本 %.0f" % float(r.get("cost", 0)) \
			if r["ok"] else "保存失敗：" + "；".join(r["errors"])
		if r["ok"]:
			_save()
		_rebuild_ui(), 19)
	_button("出戰（對系統隊）", Rect2(822, 520, 200, 48), func():
		_deploy_battle(), 19)
	_button("清空陣型", Rect2(1034, 520, 150, 48), func():
		formation_draft = []
		_rebuild_ui(), 19)

func _formation_cell_tap(cell: Vector2i) -> void:
	for ei in formation_draft.size():
		var entry: Dictionary = formation_draft[ei]
		var ec: Array = entry["cell"]
		var em: Dictionary = by_id.get(str(entry["monster_id"]), {})
		var cells := [Vector2i(int(ec[0]), int(ec[1]))]
		if not em.is_empty() and str(em["tier"]) == "boss":
			cells.append(Vector2i(int(ec[0]) + 1, int(ec[1])))
		if cells.has(cell):
			formation_draft.remove_at(ei)
			message = "已移除該隊"
			_rebuild_ui()
			return
	var ind := Army.find_individual(state.get("army", []), selected_uid)
	if ind.is_empty():
		message = "先在左側選一隻怪物，再點格子編入整隊"
		_rebuild_ui()
		return
	if formation_draft.size() >= 10:
		message = "最多10隊"
		_rebuild_ui()
		return
	var mid := str(ind["monster_id"])
	for entry in formation_draft:
		if str(entry["monster_id"]) == mid:
			message = "該種類已在陣型中"
			_rebuild_ui()
			return
	var m: Dictionary = by_id[mid]
	var uids := Army.pick_squad_uids(state, mid, params)
	uids = uids.slice(0, mini(int(Army.SQUAD_COUNT[str(m["tier"])]),
		uids.size()))
	if uids.is_empty():
		message = "沒有可出戰個體（忠誠過低拒戰）"
		_rebuild_ui()
		return
	formation_draft.append({"monster_id": mid,
		"cell": [cell.x, cell.y], "uids": uids})
	_rebuild_ui()

func _deploy_battle() -> void:
	var saved := Army.save_formation(state, formation_draft,
		by_id, params)
	if not saved["ok"]:
		message = "不能出戰：" + "；".join(saved["errors"])
		_rebuild_ui()
		return
	var team := Army.formation_to_team(state, by_id, params)
	var streams2 = RngStreams.new(rng.randi_range(1, 999999999))
	var enemy := TeamGen.generate_match(monsters, params, streams2, 2)
	var result := Battle.run_battle(team, enemy["team_b"], {
		"seed": rng.randi_range(1, 999999999),
		"weather": str(state.get("weather", "sunny")),
		"period": str(state.get("period", "morning")),
		"goblin_blade": _blade_monster(),
		"small_slime": _monster_by_id("small_slime")})
	var won := int(result["winner"]) == 0
	var summaries := Army.apply_battle_result(state, won, params, rng)
	var starred := 0
	for summary in summaries:
		if summary["starred_up"]:
			starred += 1
	message = "出戰%s！（%.0f秒）%d隻累積經驗，%d隻升星，忠誠%s" % [
		"勝利" if won else "敗北", float(result["duration"]),
		summaries.size(), starred, "上升" if won else "下降"]
	_save()
	_rebuild_ui()

# --- Banker hall UI ---
func _build_banker_ui() -> void:
	if not Identity.is_unlocked(state, "banker"):
		_label("尚未解鎖莊家身分。%s\n解鎖後保留資格，資產跌回也能開盤（單注上限隨資產縮小）。" % \
			Identity.unlock_hint(state, by_id, params),
			Vector2(24, 140), 24, Color(1, 0.8, 0.5))
		return
	_refresh_banker()
	_label("可開盤場次（自己開盤不能下注、不能搶寶箱）",
		Vector2(24, 96), 20)
	for i in banker_matches.size():
		var entry: Dictionary = banker_matches[i]
		var idx := i
		_button("%s階級%d %s 左%.2f/右%.2f" % [
			"▶" if i == banker_idx else "", int(entry["tier"]),
			Flow.WEATHER_NAMES.get(str(entry["weather"]), ""),
			float(entry["suggested_odds_a"]),
			float(entry["suggested_odds_b"])],
			Rect2(24, 132 + i * 62, 380, 54), func():
			banker_idx = idx
			_sync_banker_settings()
			_rebuild_ui(), 19)
	var entry2: Dictionary = banker_matches[banker_idx]
	var preview := Banker.risk_preview(state, entry2, banker_rake,
		banker_cap, by_id, params)
	var hint := _label(Banker.BLIND_SPOT_HINT, Vector2(440, 132), 18,
		Color(1, 0.85, 0.55))
	hint.size = Vector2(800, 56)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label("建議賠率 左%.2f/右%.2f　微調後 左%.2f/右%.2f\n抽水 %.0f%%　單注上限 %d（資產上限 %d）\n風險預覽：NPC %d人 預估下注總額 %d 預估抽水收入 %d\n最壞賠付 %d 最壞虧損 %d 持有金幣 %d %s" % [
		float(entry2["suggested_odds_a"]),
		float(entry2["suggested_odds_b"]),
		float(preview["odds_a"]), float(preview["odds_b"]),
		banker_rake * 100.0, banker_cap, int(preview["cap_limit"]),
		int(preview["npc_count"]), int(preview["expected_stakes"]),
		int(preview["expected_rake_income"]),
		int(preview["worst_payout"]), int(preview["worst_loss"]),
		int(preview["gold"]),
		"（風險可承受）" if preview["affordable"]
			else "（最壞賠付超過金幣，不能開盤）"],
		Vector2(440, 200), 20)
	_button("抽水-1%", Rect2(440, 330, 130, 48), func():
		banker_rake = clampf(banker_rake - 0.01, 0.0, 0.20)
		_rebuild_ui(), 19)
	_button("抽水+1%", Rect2(582, 330, 130, 48), func():
		banker_rake = clampf(banker_rake + 0.01, 0.0, 0.20)
		_rebuild_ui(), 19)
	_button("單注上限-10", Rect2(724, 330, 160, 48), func():
		banker_cap = maxi(10, banker_cap - 10)
		_rebuild_ui(), 19)
	_button("單注上限+10", Rect2(896, 330, 160, 48), func():
		banker_cap = mini(int(preview["cap_limit"]), banker_cap + 10)
		_rebuild_ui(), 19)
	_button("確認開盤（NPC下注→比賽→結算）", Rect2(440, 396, 420, 56),
		func():
		var r := Banker.open_and_run(state, entry2, banker_rake,
			banker_cap, by_id, params, rng, {
				"goblin_blade": _blade_monster(),
				"small_slime": _monster_by_id("small_slime")})
		if r["ok"]:
			banker_result_text = "開盤結算：%s獲勝，NPC下注 %d，賠付 %d，莊家盈虧 %+d" % [
				"和局" if int(r["winner"]) == -1 else
					("左隊" if int(r["winner"]) == 0 else "右隊"),
				int(r["stakes"]), int(r["payout"]), int(r["profit"])]
			_save()
		else:
			banker_result_text = "開盤失敗：" + str(r["error"])
		_rebuild_ui(), 20)
	if banker_result_text != "":
		_label(banker_result_text, Vector2(440, 466), 20,
			Color(0.85, 0.95, 0.85))
	var totals := Banker.history_totals(state)
	_label("歷史盈虧：開盤 %d 場 總下注 %d 總賠付 %d 淨盈虧 %+d" % [
		int(totals["matches"]), int(totals["stakes"]),
		int(totals["payout"]), int(totals["profit"])],
		Vector2(24, 420), 20, Color(1, 0.92, 0.6))
	var history: Array = state.get("banker_history", [])
	var lines: Array = []
	for i in range(maxi(0, history.size() - 5), history.size()):
		var record: Dictionary = history[i]
		lines.append("第%d天 階級%d 下注%d 賠付%d 盈虧%+d" % [
			int(record["day"]), int(record["tier"]),
			int(record["stakes"]), int(record["payout"]),
			int(record["profit"])])
	_label("\n".join(lines), Vector2(24, 452), 18)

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
	if screen == "arena" and phase == "fight":
		draw_rect(Rect2(1162, 80, 114, 352), Color(0.08, 0.1, 0.16, 0.88))
		draw_rect(Rect2(1162, 80, 114, 352), Color(0.85, 0.7, 0.35),
			false, 2)
		if selected_card_id != "":
			draw_rect(Rect2(288, 432, 760, 104),
				Color(0.08, 0.1, 0.16, 0.94))
			draw_rect(Rect2(288, 432, 760, 104), Color(0.85, 0.7, 0.35),
				false, 2)
		if card_match != null:
			var active := Cards.active_effects(card_match.effects,
				play_time)
			if not active.is_empty():
				var parts: Array = []
				for e in active:
					parts.append(Cards.describe_effect(e))
				var font2 := get_theme_default_font()
				var fx_text := "生效中：" + "；".join(parts)
				draw_rect(Rect2(44, 502, 560, 26),
					Color(0.05, 0.07, 0.12, 0.75))
				draw_string(font2, Vector2(50, 521), fx_text,
					HORIZONTAL_ALIGNMENT_LEFT, 550, 16,
					Color(0.75, 0.95, 1))
		if card_banner != "" and play_time < card_banner_until:
			var font3 := get_theme_default_font()
			draw_rect(Rect2(270, 150, 740, 92),
				Color(0.1, 0.08, 0.16, 0.92))
			draw_rect(Rect2(270, 150, 740, 92), Color(1, 0.85, 0.4),
				false, 3)
			var lines := card_banner.split("\n")
			for li in lines.size():
				draw_string(font3, Vector2(290, 188 + li * 34),
					lines[li], HORIZONTAL_ALIGNMENT_CENTER, 700, 25,
					Color(1, 0.92, 0.6))
	if show_negotiation:
		draw_rect(Rect2(220, 110, 840, 440),
			Color(0.08, 0.1, 0.16, 0.97))
		draw_rect(Rect2(220, 110, 840, 440), Color(0.85, 0.7, 0.35),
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
