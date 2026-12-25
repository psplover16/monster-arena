extends RefCounted
## Task 8: betting, odds, momentum, instant cashout (SDD §9).
## Rake 10/8/5/3% (user ruling). No poor-player doubling anywhere.

const Balance = preload("res://scripts/balance.gd")
const Betting = preload("res://scripts/betting.gd")
const Power = preload("res://scripts/power.gd")

func _params() -> Dictionary:
	return Balance.load_from("res://config/balance.cfg")["params"]

func _mon(element: String) -> Dictionary:
	return {"id": "x", "family": "dragon", "element": element, "tier": "lesser",
		"hp": 250.0, "atk": 25.0, "def": 5.0, "speed": 100.0,
		"crit_rate_pct": 5.0, "crit_damage_pct": 150.0, "hit_pct": 90.0,
		"dodge_pct": 5.0, "count": 6}

func run(h) -> void:
	var params := _params()

	# --- 9.1 odds formula + rake tiers ---
	h.approx(Balance.odds_for_tier(0.5, 1, params), 1.80, 0.0001,
		"T8 odds wr0.5 tier1 rake10% = 1.80")
	h.approx(Balance.odds_for_tier(0.5, 4, params), 1.94, 0.0001,
		"T8 odds wr0.5 tier4 rake3% = 1.94")
	h.approx(Balance.odds_for_tier(0.5, 2, params), 1.84, 0.0001,
		"T8 odds wr0.5 tier2 rake8% = 1.84")
	h.approx(Balance.odds_for_tier(0.5, 3, params), 1.90, 0.0001,
		"T8 odds wr0.5 tier3 rake5% = 1.90")
	h.approx(Balance.odds_for_tier(0.8, 1, params), 1.125, 0.0001,
		"T8 odds wr0.8 rake10% = 1.125")
	h.approx(Balance.odds_for_tier(0.99, 1, params), 1.05, 0.0001,
		"T8 odds clamped to min 1.05")
	h.approx(Balance.odds_for_tier(0.01, 1, params), 20.0, 0.0001,
		"T8 odds clamped to max 20")

	# --- bookmaker blind spot: counter invisible, weather visible ---
	var fire := [_mon("fire")]
	var wood := [_mon("wood")]
	var o_fw: Dictionary = Betting.match_odds(fire, wood, "none", 1, params)
	var o_wf: Dictionary = Betting.match_odds(wood, fire, "none", 1, params)
	h.approx(float(o_fw["odds_a"]), float(o_wf["odds_b"]), 0.0001,
		"T8 bookmaker blind to counter (fire odds same either side)")
	h.approx(float(o_fw["odds_a"]), float(o_fw["odds_b"]), 0.0001,
		"T8 equal stats neutral weather equal odds")
	var o_sunny: Dictionary = Betting.match_odds(fire, wood, "sunny", 1, params)
	h.check(float(o_sunny["odds_a"]) < float(o_fw["odds_a"]),
		"T8 sunny lowers fire odds (weather reflected)")

	# --- 9.2 bet validation ---
	var b = Betting.new(1000, 1, params, false)
	h.check(not b.place_bet(0, 9, 1.8)["ok"], "T8 bet 9 rejected (min 10)")
	h.check(b.place_bet(0, 10, 1.8)["ok"], "T8 bet 10 accepted")
	h.eq(b.balance, 990, "T8 stake deducted immediately")
	h.check(not b.place_bet(0, 101, 1.8)["ok"], "T8 tier1 bet 101 rejected (cap 100)")
	var poor = Betting.new(50, 1, params, false)
	h.check(not poor.place_bet(0, 100, 1.8)["ok"], "T8 insufficient balance rejected")
	h.eq(poor.balance, 50, "T8 balance unchanged after rejection")
	# hedge: both sides at once (full feature)
	var hedge = Betting.new(1000, 1, params, false)
	h.check(hedge.place_bet(0, 100, 1.8)["ok"] and hedge.place_bet(1, 100, 1.8)["ok"],
		"T8 hedge both sides allowed")
	h.eq(hedge.active_tickets().size(), 2, "T8 two active tickets")
	# no new bets after start
	hedge.close_betting()
	h.check(not hedge.place_bet(0, 10, 1.8)["ok"], "T8 no bets after match start")

	# --- 9.6 demo single-ticket flag ---
	var demo = Betting.new(1000, 1, params, true)
	h.check(demo.place_bet(0, 100, 1.8)["ok"], "T8 demo first ticket ok")
	h.check(not demo.place_bet(1, 100, 1.8)["ok"], "T8 demo second ticket rejected")

	# --- 9.4 cashout formula ---
	h.eq(Betting.cashout_price(100, 1.80, 0.5, params), 85,
		"T8 cashout 100x1.8x0.5x0.95 = 85 (floor)")
	h.eq(Betting.cashout_price(100, 1.80, 1.0, params), 171,
		"T8 cashout at winrate 1.0 = 171 < 180 settlement")
	var c = Betting.new(1000, 1, params, false)
	var t: Dictionary = c.place_bet(0, 100, 1.8)["ticket"]
	var res: Dictionary = c.cashout(int(t["id"]), 0.5)
	h.check(res["ok"] and int(res["amount"]) == 85, "T8 cashout pays 85")
	h.eq(c.balance, 985, "T8 balance after cashout 1000-100+85")
	h.check(not c.cashout(int(t["id"]), 0.5)["ok"], "T8 no double cashout")

	# --- settlement: win pays stake x odds, lose 0, draw refund ---
	var s = Betting.new(1000, 1, params, false)
	s.place_bet(0, 100, 1.8)
	s.place_bet(1, 100, 2.0)
	var settled: Dictionary = s.settle(0)
	h.eq(int(settled["payout"]), 180, "T8 winning ticket pays 180, loser 0")
	h.eq(s.balance, 980, "T8 balance 1000-200+180")
	h.check(not s.cashout(1, 0.5)["ok"], "T8 no cashout after settlement")
	var d = Betting.new(1000, 1, params, false)
	d.place_bet(0, 100, 1.8)
	h.eq(int(d.settle(-1)["payout"]), 100, "T8 draw refunds stake")

	# --- 9.5 settlement order: bets first, then chests, no doubling ---
	var o = Betting.new(600, 1, params, false)
	o.place_bet(0, 100, 1.8)
	var order: Dictionary = o.settle_match(0, 300)
	h.eq(order["steps"], ["bets", "chests"], "T8 settle order bets then chests")
	h.eq(int(order["chest_gold"]), 300, "T8 chest gold as-is, NO poor doubling")
	h.eq(o.balance, 600 - 100 + 180 + 300, "T8 ledger conserved")

	# --- 9.3 momentum: direction only, -100..100 ---
	h.approx(Betting.momentum(0.5), 0.0, 0.0001, "T8 momentum even = 0")
	h.check(Betting.momentum(0.9) > 0.0 and Betting.momentum(0.1) < 0.0,
		"T8 momentum direction follows win rate")
	h.approx(Betting.momentum(1.0), 100.0, 0.0001, "T8 momentum max 100")
	h.approx(Betting.momentum(0.0), -100.0, 0.0001, "T8 momentum min -100")
	# current win rate from remaining state
	var even := {"power": 1000.0, "hp_frac": 1.0, "alive_frac": 1.0}
	h.approx(Betting.current_win_rate(even, even), 0.5, 0.001,
		"T8 current win rate even state = 0.5")
	var dead := {"power": 1000.0, "hp_frac": 0.0, "alive_frac": 0.0}
	h.check(Betting.current_win_rate(even, dead) > 0.98,
		"T8 current win rate vs wiped side near 1")
	h.check(Betting.current_win_rate(dead, even) < 0.02,
		"T8 current win rate wiped side near 0")
