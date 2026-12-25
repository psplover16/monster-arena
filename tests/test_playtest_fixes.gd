extends RefCounted
## Playtest fixes 2026-12-25: (1) units/cells must not overlap,
## (2) buttons respond on press, cashout settles immediately without
## the fight UI being rebuilt under the player's finger,
## (3) exit-match button during fight; unsettled tickets cash out at
## the current cashout price, collected chests still open.
const Battle = preload("res://scripts/battle.gd")
const Betting = preload("res://scripts/betting.gd")
const Balance = preload("res://scripts/balance.gd")
const MonsterData = preload("res://scripts/monster_data.gd")

func _min_pair_dist(units: Array) -> float:
	var best := 999.0
	for i in units.size():
		if not units[i].get("alive", true):
			continue
		for j in range(i + 1, units.size()):
			if not units[j].get("alive", true):
				continue
			best = minf(best, (units[i]["pos"] as Vector2).distance_to(
				units[j]["pos"]))
	return best

func run(h) -> void:
	# --- 1. separation: coincident / clustered units pushed apart ---
	var clustered: Array = []
	for i in 8:
		clustered.append({"id": i, "side": i % 2, "alive": true,
			"pos": Vector2(4.0, 1.5)})
	Battle.separate_positions(clustered)
	h.check(_min_pair_dist(clustered) >= Battle.MIN_UNIT_DIST - 0.001,
		"PF1 coincident units separated to min dist (actual=%.3f)"
		% _min_pair_dist(clustered))
	var in_bounds := true
	for u in clustered:
		var p: Vector2 = u["pos"]
		if p.x < 0.0 or p.x > 8.0 or p.y < 0.0 or p.y > 3.0:
			in_bounds = false
	h.check(in_bounds, "PF1 separation keeps units inside arena grid")
	# Dead units neither move nor push others.
	var with_dead: Array = [
		{"id": 1, "side": 0, "alive": true, "pos": Vector2(4, 1)},
		{"id": 2, "side": 1, "alive": false, "pos": Vector2(4, 1)}]
	Battle.separate_positions(with_dead)
	h.eq(with_dead[0]["pos"], Vector2(4, 1),
		"PF1 dead unit does not push living unit")
	# Full battle snapshots: no two living squads overlap on screen.
	var by_id: Dictionary = MonsterData.load_from(
		"res://data/monsters.json")["by_id"]
	var worst := 999.0
	for s in 3:
		var r: Dictionary = Battle.run_demo_battle(777000 + s * 131, by_id,
			{"record_snapshots": true})
		for snap in r["snapshots"]:
			worst = minf(worst, _min_pair_dist(snap["units"]))
	h.check(worst >= Battle.MIN_UNIT_DIST - 0.001,
		"PF1 battle snapshots never overlap (worst=%.3f)" % worst)

	# --- 2. immediate button response wiring ---
	var main_src := FileAccess.get_file_as_string("res://scripts/main.gd")
	h.check(main_src.contains("ACTION_MODE_BUTTON_PRESS"),
		"PF2 buttons fire on press, not release")
	var fight_fn := main_src.get_slice("func _update_fight()", 1) \
		.get_slice("\nfunc ", 0)
	h.check(not fight_fn.contains("_rebuild_ui()"),
		"PF2 fight tick refreshes in place, never rebuilds buttons")
	h.check(main_src.contains("已收手"),
		"PF2 cashout button shows settled state immediately")

	# --- 3. exit match settlement ---
	var params: Dictionary = Balance.load_from(
		"res://config/balance.cfg")["params"]
	var b = Betting.new(1000, 1, params, false)
	b.place_bet(0, 100, 1.8)
	b.place_bet(1, 50, 2.0)
	b.close_betting()
	# Cash out ticket 1 first; exit must not pay it twice.
	var cashed: Dictionary = b.cashout(1, 0.6)
	var balance_before_exit: int = b.balance
	var exited: Dictionary = b.exit_match(0.6, 30)
	var expect_ticket2 := Betting.cashout_price(50, 2.0, 0.4, params)
	h.check(exited["ok"], "PF3 exit match ok")
	h.eq(int(exited["payout"]), expect_ticket2,
		"PF3 unsettled ticket exits at current cashout price")
	h.eq(int(exited["tickets_cashed"]), 1,
		"PF3 already-cashed ticket not paid again on exit")
	h.eq(b.balance, balance_before_exit + expect_ticket2 + 30,
		"PF3 exit adds ticket payout plus collected chest gold")
	h.check(b.active_tickets().is_empty(), "PF3 no active tickets after exit")
	h.check(not b.exit_match(0.6, 0)["ok"], "PF3 double exit rejected")
	h.check(not b.settle(0)["ok"], "PF3 settle after exit rejected")
	# Chest-only exit (no bets) still opens collected chests.
	var c = Betting.new(500, 1, params, true)
	c.close_betting()
	var exited2: Dictionary = c.exit_match(0.5, 45)
	h.check(exited2["ok"] and int(exited2["payout"]) == 0
		and c.balance == 545, "PF3 chest-only exit keeps chest gold")
	h.check(main_src.contains("退出比賽"),
		"PF3 fight UI has exit-match button")
	h.check(int(cashed["amount"]) > 0, "PF3 pre-exit cashout paid")
