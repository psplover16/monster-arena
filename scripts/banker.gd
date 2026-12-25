extends RefCounted
## Banker hall (SDD §16.4, Batch E): openable matches, suggested
## odds from the blind bookmaker model (cannot see counter /
## hidden states - hint shown in UI), player tunes rake + single
## bet cap, risk preview, NPC bettors settle after the real
## battle simulation, history P/L. Own match: player cannot bet
## or grab chests (identity.gd).

const Balance = preload("res://scripts/balance.gd")
const Betting = preload("res://scripts/betting.gd")
const Battle = preload("res://scripts/battle.gd")
const TeamGen = preload("res://scripts/team_gen.gd")
const RngStreams = preload("res://scripts/rng_streams.gd")
const Identity = preload("res://scripts/identity.gd")
const Power = preload("res://scripts/power.gd")

const BLIND_SPOT_HINT := "莊家賠率盲點：你開盤的賠率看不見屬性克制與隱藏狀態，只看總戰力與天氣——懂克制的 NPC 可能找到期望值翻正的一邊。"

static func openable_matches(monsters: Array, state: Dictionary,
		params: Dictionary, count: int = 4) -> Array:
	var out: Array = []
	var base_seed := int(state.get("day_seed", 1)) * 7919 \
		+ int(state.get("day", 1)) * 104729
	for i in count:
		var tier := i % 4 + 1
		var seed_value := base_seed + i * 31337
		var streams = RngStreams.new(seed_value)
		var match_data := TeamGen.generate_match(monsters, params,
			streams, tier)
		var odds := Betting.match_odds(match_data["team_a"],
			match_data["team_b"], str(match_data["weather"]),
			tier, params)
		out.append({
			"id": "banker_%d_%d" % [int(state.get("day", 1)), i],
			"tier": tier, "seed": seed_value,
			"match_data": match_data,
			"weather": str(match_data["weather"]),
			"period": str(match_data.get("period", "morning")),
			"suggested_odds_a": float(odds["odds_a"]),
			"suggested_odds_b": float(odds["odds_b"]),
			"bookmaker_win_rate_a": float(odds["win_rate_a"]),
			"default_rake": float((params.get("rake",
				[0.10, 0.08, 0.05, 0.03]) as Array)[tier - 1]),
			"owner": "player",
		})
	return out

## Odds under a player-tuned rake (blind model win rate).
static func tuned_odds(match_entry: Dictionary, rake: float,
		params: Dictionary) -> Dictionary:
	var wr := float(match_entry["bookmaker_win_rate_a"])
	var clamped_rake := clampf(rake,
		float(params.get("banker_rake_min", 0.0)),
		float(params.get("banker_rake_max", 0.20)))
	return {"odds_a": Balance.odds(wr, clamped_rake, params),
		"odds_b": Balance.odds(1.0 - wr, clamped_rake, params),
		"rake": clamped_rake}

static func npc_count(tier: int, params: Dictionary) -> int:
	var counts: Array = params.get("banker_npc_counts", [4, 6, 8, 10])
	return int(counts[clampi(tier - 1, 0, counts.size() - 1)])

## Risk preview before opening: expected stakes, worst payout,
## expected rake income, exposure vs current gold.
static func risk_preview(state: Dictionary, match_entry: Dictionary,
		rake: float, single_cap: int, by_id: Dictionary,
		params: Dictionary) -> Dictionary:
	var odds := tuned_odds(match_entry, rake, params)
	var npcs := npc_count(int(match_entry["tier"]), params)
	var avg_stake := float(single_cap) * 0.5
	var expected_stakes := int(round(avg_stake * float(npcs)))
	var max_odds := maxf(float(odds["odds_a"]), float(odds["odds_b"]))
	var worst_payout := int(ceil(float(npcs * single_cap) * max_odds))
	var worst_loss := worst_payout - npcs * single_cap
	return {
		"odds_a": float(odds["odds_a"]),
		"odds_b": float(odds["odds_b"]),
		"rake": float(odds["rake"]),
		"npc_count": npcs,
		"single_cap": single_cap,
		"cap_limit": Identity.banker_bet_cap(state,
			int(match_entry["tier"]), by_id, params),
		"expected_stakes": expected_stakes,
		"expected_rake_income": int(round(
			float(expected_stakes) * float(odds["rake"]))),
		"worst_payout": worst_payout,
		"worst_loss": worst_loss,
		"gold": int(state.get("gold", 0)),
		"affordable": worst_loss <= int(state.get("gold", 0)),
		"blind_spot_hint": BLIND_SPOT_HINT,
	}

## NPC bettors: side choice leans on the TRUE win rate (they can
## see counter), stakes random up to the single cap.
static func npc_bets(match_entry: Dictionary, rake: float,
		single_cap: int, params: Dictionary,
		rng: RandomNumberGenerator) -> Array:
	var odds := tuned_odds(match_entry, rake, params)
	var match_data: Dictionary = match_entry["match_data"]
	var monsters_a := Betting._monsters_of(match_data["team_a"])
	var monsters_b := Betting._monsters_of(match_data["team_b"])
	var true_wr := Power.estimate_win_rate(monsters_a, monsters_b,
		str(match_entry["weather"]), false)
	var bets: Array = []
	for i in npc_count(int(match_entry["tier"]), params):
		# Blend true rate with noise: NPCs are not perfect.
		var pick_a_prob := clampf(0.5 + (true_wr - 0.5) * 1.2, 0.05, 0.95)
		var side := 0 if rng.randf() < pick_a_prob else 1
		var stake := rng.randi_range(
			int(params.get("min_bet", 10)), maxi(
				int(params.get("min_bet", 10)), single_cap))
		bets.append({"npc": i, "side": side, "stake": stake,
			"odds": float(odds["odds_a"]) if side == 0
				else float(odds["odds_b"])})
	return bets

## Settle NPC bets against the real winner (-1 draw refunds).
static func settle(state: Dictionary, match_entry: Dictionary,
		rake: float, single_cap: int, winner: int, bets: Array,
		params: Dictionary) -> Dictionary:
	var stakes := 0
	var payout := 0
	for bet in bets:
		stakes += int(bet["stake"])
		if winner == -1:
			payout += int(bet["stake"])
		elif int(bet["side"]) == winner:
			payout += int(floor(float(bet["stake"])
				* float(bet["odds"])))
	var profit := stakes - payout
	state["gold"] = int(state.get("gold", 0)) + profit
	var history: Array = state.get("banker_history", [])
	var record := {"day": int(state.get("day", 1)),
		"tier": int(match_entry["tier"]), "stakes": stakes,
		"payout": payout, "profit": profit, "winner": winner,
		"rake": rake, "single_cap": single_cap,
		"npc_bets": bets.size()}
	history.append(record)
	state["banker_history"] = history
	return {"ok": true, "stakes": stakes, "payout": payout,
		"profit": profit, "winner": winner, "record": record}

static func history_totals(state: Dictionary) -> Dictionary:
	var profit := 0
	var stakes := 0
	var payout := 0
	for record in state.get("banker_history", []):
		profit += int(record.get("profit", 0))
		stakes += int(record.get("stakes", 0))
		payout += int(record.get("payout", 0))
	return {"matches": (state.get("banker_history", []) as Array).size(),
		"stakes": stakes, "payout": payout, "profit": profit}

## Open a match: validate banker qualification + cap, NPCs bet,
## real battle simulation decides, settle into gold + history.
static func open_and_run(state: Dictionary, match_entry: Dictionary,
		rake: float, single_cap: int, by_id: Dictionary,
		params: Dictionary, rng: RandomNumberGenerator,
		battle_opts: Dictionary = {}) -> Dictionary:
	if not Identity.is_unlocked(state, "banker"):
		return {"ok": false, "error": "尚未解鎖莊家身分"}
	var cap_limit := Identity.banker_bet_cap(state,
		int(match_entry["tier"]), by_id, params)
	if single_cap > cap_limit:
		return {"ok": false,
			"error": "單注上限超過資產上限 %d" % cap_limit}
	if single_cap < int(params.get("min_bet", 10)):
		return {"ok": false, "error": "單注上限低於最低注"}
	var preview := risk_preview(state, match_entry, rake, single_cap,
		by_id, params)
	if not bool(preview["affordable"]):
		return {"ok": false, "error": "最壞賠付超過持有金幣，風險過高",
			"preview": preview}
	state["own_match_id"] = str(match_entry["id"])
	var bets := npc_bets(match_entry, rake, single_cap, params, rng)
	var match_data: Dictionary = match_entry["match_data"]
	var opts := {"seed": int(match_entry["seed"]),
		"weather": str(match_entry["weather"]),
		"period": str(match_entry["period"])}
	for k in battle_opts:
		opts[k] = battle_opts[k]
	var battle := Battle.run_battle(match_data["team_a"],
		match_data["team_b"], opts)
	var settled := settle(state, match_entry, rake, single_cap,
		int(battle["winner"]), bets, params)
	state["own_match_id"] = ""
	settled["bets"] = bets
	settled["duration"] = float(battle["duration"])
	settled["preview"] = preview
	return settled
