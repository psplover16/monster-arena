extends SceneTree
## Balance simulation report (SDD §14.2): godot --headless --path . \
##   --script res://tests/balance_report.gd -- 100
## Writes BALANCE_REPORT.md. Red flags are reported, numbers not auto-changed.
const Flow = preload("res://scripts/game_flow.gd")
const MonsterData = preload("res://scripts/monster_data.gd")
const Balance = preload("res://scripts/balance.gd")

func _init() -> void:
	var per_pair := 100
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		per_pair = maxi(1, int(args[0]))
	var monsters: Array = MonsterData.load_from("res://data/monsters.json")["monsters"]
	var params := Balance.load_from("res://config/balance.cfg")
	var sim := Flow.balance_sim(monsters, params, per_pair, 20261225)
	var lines: Array = []
	lines.append("# 怪物鬥獸場平衡模擬報告（Task 13）")
	lines.append("")
	lines.append("日期：2026-12-25。每組 %d 場，純家族同編制（2 弱小／3 中等／1 菁英隊），無天氣。" % per_pair)
	lines.append("平均戰鬥時長：%.1f 秒（目標 60–90 秒）%s" % [
		sim["avg_duration"],
		"" if sim["avg_duration"] >= 60.0 and sim["avg_duration"] <= 90.0 else "【紅燈】"])
	lines.append("")
	lines.append("| 對戰 | 左隊勝率 | 場數 | 判讀 |")
	lines.append("|---|---|---|---|")
	var names := {"dragon_vs_deepsea": "龍族 vs 深海（水剋火）",
		"deepsea_vs_goblin": "深海 vs 哥布林（水生木）",
		"goblin_vs_dragon": "哥布林 vs 龍族（Demo 火剋木）"}
	for pair in sim["pairs"]:
		var wr := float(sim["pairs"][pair]["win_rate_a"])
		var verdict := "接近五五"
		if wr < 0.4 or wr > 0.6:
			verdict = "【紅燈】偏離五五超過 10 個百分點，含相剋順風效應，回報使用者校準，不自動改數值"
		lines.append("| %s | %.1f%% | %d | %s |" % [
			names.get(pair, pair), wr * 100.0, per_pair, verdict])
	lines.append("")
	lines.append("註：純家族對戰含相剋順風（剋方 +15%／被剋 −5%），勝率偏離五五為預期方向；")
	lines.append("複查報告順風估算約 64:36。Demo 火剋木為暫定外加，正式版改回五行環（火剋金）後須重跑本報告。")
	var f := FileAccess.open("res://BALANCE_REPORT.md", FileAccess.WRITE)
	f.store_string("\n".join(lines) + "\n")
	f.close()
	print("BALANCE avg=%.1f pairs=%s" % [sim["avg_duration"], str(sim["pairs"])])
	quit(0)
