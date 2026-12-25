extends RefCounted
## Task 10 arena UI logic (SDD §11): layout constants, momentum text
## never shows win-rate %, chest touch target >=48px, ticket row,
## tutorial flow, help cashout example matches §9.4 formula.
const Flow = preload("res://scripts/game_flow.gd")
const Betting = preload("res://scripts/betting.gd")
const Balance = preload("res://scripts/balance.gd")

func run(h) -> void:
	h.eq(Flow.VIEWPORT, Vector2i(1280, 720), "T10 viewport 1280x720 landscape")
	h.check(Flow.CHEST_HIT_SIZE.x >= 48 and Flow.CHEST_HIT_SIZE.y >= 48,
		"T10 chest hit area >=48x48")
	h.check(Flow.ARENA_RECT.position.y >= 70 and Flow.ARENA_RECT.end.y <= 560,
		"T10 central battlefield between momentum bar and ticket row")
	h.check(Flow.TICKET_ROW_RECT.position.y >= 560, "T10 ticket row at bottom")
	var txt := Flow.momentum_text(42.0)
	h.check(not txt.contains("%"), "T10 momentum text has no win-rate %")
	h.check(txt.contains("左"), "T10 momentum text shows direction")
	h.check(Flow.momentum_text(-42.0).contains("右"), "T10 momentum right direction")
	h.check(Flow.momentum_text(0.0).contains("勢均力敵"), "T10 momentum even")
	# Ticket row model: 5 tickets scrollable, each cashout-able
	var tickets: Array = []
	for i in 5:
		tickets.append({"id": i + 1, "side": i % 2, "stake": 50,
			"odds": 1.9, "status": "active"})
	var row := Flow.ticket_row_model(tickets, 0.6, Balance.load_from("res://config/balance.cfg"))
	h.eq(row.size(), 5, "T10 ticket row 5 tickets")
	h.check(row.all(func(t): return t["cashout_enabled"]), "T10 every ticket cashout enabled")
	h.check(Flow.ticket_row_scrollable(5), "T10 5 tickets scrollable")
	# Tutorial: 3 guided matches, skippable, not forced after done
	var tut := Flow.tutorial_state(false)
	h.eq(tut["step"], 0, "T10 tutorial starts step0")
	h.check(str(tut["title"]).contains("下注"), "T10 tutorial1 betting/cashout")
	tut = Flow.tutorial_advance(tut)
	h.check(str(tut["title"]).contains("寶箱"), "T10 tutorial2 chest")
	tut = Flow.tutorial_advance(tut)
	h.check(str(tut["title"]).contains("相剋"), "T10 tutorial3 counter/blind spot")
	h.check(str(tut["line"]).contains("莊家只看總戰力"), "T10 tutorial blind-spot line")
	tut = Flow.tutorial_advance(tut)
	h.check(tut["done"], "T10 tutorial done after 3")
	h.check(Flow.tutorial_state(true)["done"], "T10 done flag not forced again")
	h.check(Flow.tutorial_skip()["done"], "T10 tutorial skippable")
	# Help example cashout = §9.4 formula
	var params := Balance.load_from("res://config/balance.cfg")
	h.eq(Flow.help_cashout_example(params),
		Betting.cashout_price(100, 1.9, 0.6, params),
		"T10 help cashout example matches formula")
	# Element chart: formal five-element ring, fire>metal only
	h.check(Flow.element_chart_text().contains("水剋火"), "T10 element chart water>fire")
	h.check(Flow.element_chart_text().contains("火剋金")
		and not Flow.element_chart_text().contains("火剋木"),
		"T10 element chart five-element ring fire>metal, no fire>wood")
	# Regression (2026-12-25 chest bug): main.gd must unwrap ["params"]
	# from Balance.load_from, else every params.get falls back to
	# defaults and chest_drop_* defaults to 0.0 = no chests in UI.
	var main_src := FileAccess.get_file_as_string("res://scripts/main.gd")
	h.check(main_src.contains(
		"Balance.load_from(\"res://config/balance.cfg\")[\"params\"]"),
		"T10 main.gd unwraps balance params (chest drop regression)")
