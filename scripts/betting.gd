extends RefCounted
## Betting, odds, momentum, instant cashout, settlement (SDD §9).
## Rake by event tier 10/8/5/3% (user ruling 2026-12-25).
## Bookmaker odds are blind to counter/hidden states, reflect weather.
## Settlement order: bets first, then chests. Poor-player chest doubling
## was REMOVED by user ruling - chest gold is paid as-is.

const Balance = preload("res://scripts/balance.gd")
const Power = preload("res://scripts/power.gd")

var balance: int
var event_tier: int
var params: Dictionary
var demo_mode: bool
var betting_open: bool = true
var settled: bool = false
var _tickets: Array = []
var _next_id: int = 1

func _init(p_balance: int, p_event_tier: int, p_params: Dictionary,
		p_demo_mode: bool) -> void:
	balance = p_balance
	event_tier = p_event_tier
	params = p_params
	demo_mode = p_demo_mode

## Bookmaker odds for both sides. Team entries are monster dicts
## (optional "count" weights squad size).
static func match_odds(team_a: Array, team_b: Array, weather: String,
		tier: int, p_params: Dictionary) -> Dictionary:
	var monsters_a := _monsters_of(team_a)
	var monsters_b := _monsters_of(team_b)
	var wr_a := Power.estimate_win_rate(monsters_a, monsters_b, weather, true)
	return {
		"win_rate_a": wr_a,
		"odds_a": Balance.odds_for_tier(wr_a, tier, p_params),
		"odds_b": Balance.odds_for_tier(1.0 - wr_a, tier, p_params),
	}

static func _monsters_of(team: Array) -> Array:
	var out: Array = []
	for entry in team:
		if entry.has("monster"):
			var m: Dictionary = entry["monster"].duplicate()
			m["count"] = int(entry.get("count", 1))
			out.append(m)
		else:
			out.append(entry)
	return out

func place_bet(side: int, amount: int, odds: float) -> Dictionary:
	if settled or not betting_open:
		return {"ok": false, "error": "betting closed"}
	if side != 0 and side != 1:
		return {"ok": false, "error": "invalid side"}
	if amount < int(params.get("min_bet", 10)):
		return {"ok": false, "error": "below min bet"}
	var caps: Array = params.get("bet_caps", [100, 500, 2000, 10000])
	if amount > int(caps[clampi(event_tier - 1, 0, caps.size() - 1)]):
		return {"ok": false, "error": "above tier cap"}
	if amount > balance:
		return {"ok": false, "error": "insufficient balance"}
	if demo_mode and active_tickets().size() >= 1:
		return {"ok": false, "error": "demo single ticket only"}
	balance -= amount
	var ticket := {
		"id": _next_id, "side": side, "stake": amount,
		"odds": odds, "status": "active", "cashout_amount": 0,
	}
	_next_id += 1
	_tickets.append(ticket)
	return {"ok": true, "ticket": ticket}

## Daily free ticket bet (SDD 16.1): stake paid by the ticket,
## winnings/cashout paid as normal. One ticket per day is enforced
## by identity.gd; here it is just a zero-cost ticket.
func place_free_bet(side: int, amount: int, odds: float) -> Dictionary:
	if settled or not betting_open:
		return {"ok": false, "error": "betting closed"}
	if side != 0 and side != 1:
		return {"ok": false, "error": "invalid side"}
	if amount <= 0:
		return {"ok": false, "error": "invalid amount"}
	var ticket := {
		"id": _next_id, "side": side, "stake": amount,
		"odds": odds, "status": "active", "cashout_amount": 0,
		"free": true,
	}
	_next_id += 1
	_tickets.append(ticket)
	return {"ok": true, "ticket": ticket}

func active_tickets() -> Array:
	var out: Array = []
	for t in _tickets:
		if t["status"] == "active":
			out.append(t)
	return out

func close_betting() -> void:
	betting_open = false

## Cashout price = stake x ticket odds x current win rate x (1 - fee),
## floored to integer gold (provisional rounding, SDD §17).
static func cashout_price(stake: int, odds: float, win_rate: float,
		p_params: Dictionary) -> int:
	var fee := float(p_params.get("cashout_fee", 0.05))
	return int(floor(float(stake) * odds * clampf(win_rate, 0.0, 1.0)
		* (1.0 - fee)))

func cashout(ticket_id: int, win_rate: float) -> Dictionary:
	if settled:
		return {"ok": false, "error": "already settled"}
	for t in _tickets:
		if int(t["id"]) == ticket_id:
			if t["status"] != "active":
				return {"ok": false, "error": "ticket not active"}
			var amount := cashout_price(int(t["stake"]), float(t["odds"]),
				win_rate, params)
			t["status"] = "cashed_out"
			t["cashout_amount"] = amount
			balance += amount
			return {"ok": true, "amount": amount}
	return {"ok": false, "error": "ticket not found"}

## Exit the match mid-fight (playtest ruling): every still-active
## ticket cashes out immediately at the current cashout price (same
## formula as instant cashout, side-adjusted); already-cashed tickets
## are not paid again. Collected chest gold is added as-is. The match
## is settled afterwards - no further cashout/settle/exit.
func exit_match(win_rate_a: float, chest_gold: int = 0) -> Dictionary:
	if settled:
		return {"ok": false, "error": "already settled", "payout": 0,
			"tickets_cashed": 0, "chest_gold": 0, "balance": balance}
	settled = true
	betting_open = false
	var payout := 0
	var cashed := 0
	for t in _tickets:
		if t["status"] != "active":
			continue
		var wr := win_rate_a if int(t["side"]) == 0 else 1.0 - win_rate_a
		var amount := cashout_price(int(t["stake"]), float(t["odds"]),
			wr, params)
		t["status"] = "exited"
		t["cashout_amount"] = amount
		payout += amount
		cashed += 1
	balance += payout + chest_gold
	return {"ok": true, "payout": payout, "tickets_cashed": cashed,
		"chest_gold": chest_gold, "balance": balance,
		"steps": ["tickets_at_cashout_price", "chests"]}

## winner: 0 / 1, or -1 draw (stake refunded). Win pays stake x odds.
func settle(winner: int) -> Dictionary:
	if settled:
		return {"ok": false, "error": "already settled", "payout": 0}
	settled = true
	betting_open = false
	var payout := 0
	for t in _tickets:
		if t["status"] != "active":
			continue
		t["status"] = "settled"
		if winner == -1:
			payout += int(t["stake"])
		elif int(t["side"]) == winner:
			payout += int(floor(float(t["stake"]) * float(t["odds"])))
	balance += payout
	return {"ok": true, "payout": payout}

## Full post-match settlement: bets first, then chests (SDD 9.5).
## Chest gold paid as-is; no poor-player doubling (removed by ruling).
func settle_match(winner: int, chest_gold: int) -> Dictionary:
	var bet_result := settle(winner)
	balance += chest_gold
	return {
		"ok": bet_result["ok"], "steps": ["bets", "chests"],
		"bet_payout": int(bet_result["payout"]),
		"chest_gold": chest_gold, "balance": balance,
	}

## Momentum bar value -100..100, direction/strength only, never a
## win-rate percentage (SDD 9.3).
static func momentum(win_rate: float) -> float:
	return clampf((win_rate - 0.5) * 200.0, -100.0, 100.0)

## Live win-rate re-estimate from remaining state (SDD 9.4):
## state = {power (initial), hp_frac, alive_frac}.
static func current_win_rate(state_a: Dictionary,
		state_b: Dictionary) -> float:
	var pa := _remaining_power(state_a)
	var pb := _remaining_power(state_b)
	if pa <= 0.0 and pb <= 0.0:
		return 0.5
	if pa <= 0.0:
		return 0.01
	if pb <= 0.0:
		return 0.99
	return Power.win_rate_from_power(pa, pb)

static func _remaining_power(state: Dictionary) -> float:
	var frac := 0.65 * clampf(float(state.get("hp_frac", 0.0)), 0.0, 1.0) \
		+ 0.35 * clampf(float(state.get("alive_frac", 0.0)), 0.0, 1.0)
	return float(state.get("power", 0.0)) * frac
