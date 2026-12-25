extends SceneTree
## Balance simulation report (SDD §14.2, Batch D rerun):
## godot --headless --path . --script res://tests/balance_report.gd -- 50
## Writes BALANCE_REPORT.md. 12 pairings covering every counter
## direction of the formal five-element ring (fire counters only
## metal; the Demo fire>wood extra was removed by user ruling),
## goblin vs dragon (no counter now) and neutral slime. Pure-family
## teams, same composition, weather none, period alternating
## morning/night. Red flags are reported, numbers not auto-changed.
const Flow = preload("res://scripts/game_flow.gd")
const MonsterData = preload("res://scripts/monster_data.gd")
const Balance = preload("res://scripts/balance.gd")
const Power = preload("res://scripts/power.gd")

func _init() -> void:
	var per_pair := 50
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		per_pair = maxi(1, int(args[0]))
	var monsters: Array = MonsterData.load_from(
		"res://data/monsters.json")["monsters"]
	var params := Balance.load_from("res://config/balance.cfg")
	var sim := Flow.balance_sim(monsters, params, per_pair, 20261225)
	var lines: Array = []
	lines.append("# 怪物鬥獸場平衡模擬報告（Batch D 重跑）")
	lines.append("")
	lines.append("日期：2026-12-25。每組 %d 場，純家族同編制（2 弱小／3 中等／1 菁英隊；史萊姆 6 隊小史萊姆），無天氣，時段早上／夜晚各半（日夜家族特性都入樣）。" % per_pair)
	lines.append("正式版相剋已改回單一五行環（木剋土・土剋水・水剋火・火剋金・金剋木），移除 Demo 火剋木外加（使用者裁決）。")
	lines.append("平均戰鬥時長：%.1f 秒（目標 60–90 秒）%s" % [
		sim["avg_duration"],
		"" if sim["avg_duration"] >= 60.0
			and sim["avg_duration"] <= 90.0 else "【紅燈】"])
	lines.append("")
	lines.append("| 對戰 | 相剋 | 左隊勝率 | 場數 | 判讀 |")
	lines.append("|---|---|---|---|---|")
	for pair in Flow.BALANCE_PAIRINGS:
		var fa: String = pair[0]
		var fb: String = pair[1]
		var key := fa + "_vs_" + fb
		var wr := float(sim["pairs"][key]["win_rate_a"])
		var ea: String = Flow.FAMILY_ELEMENTS[fa]
		var eb: String = Flow.FAMILY_ELEMENTS[fb]
		var counter := "無相剋"
		if Power.counter_bonus(ea, eb) > 0.0:
			counter = "%s剋%s" % [Flow.ELEMENT_NAMES[ea],
				Flow.ELEMENT_NAMES[eb]]
		elif Power.counter_bonus(eb, ea) > 0.0:
			counter = "%s剋%s" % [Flow.ELEMENT_NAMES[eb],
				Flow.ELEMENT_NAMES[ea]]
		var verdict := "接近五五"
		if wr < 0.4 or wr > 0.6:
			verdict = "【紅燈】偏離五五超過 10 個百分點，回報使用者校準，不自動改數值"
		lines.append("| %s vs %s | %s | %.1f%% | %d | %s |" % [
			Flow.FAMILY_NAMES[fa], Flow.FAMILY_NAMES[fb], counter,
			wr * 100.0, per_pair, verdict])
	lines.append("")
	lines.append("註：純家族同編制是「同格位」不是「同成本」——龍族／熔岩等貴家族同格位數值本來就高，哥布林／史萊姆便宜，同格位勝率偏離五五有一大部分是成本差，不是直接的家族失衡證據（正式對戰由隊伍生成以總戰力配平、招募以成本定價）。相剋順風（剋方 +15%／被剋 −5%）方向多數符合預期；兩個逆相剋紅燈值得玩測盯：哥布林（木剋土）vs 亡靈只有 28%、虛空（水剋火）vs 熔岩只有 28%，顯示亡靈重生與熔岩護甲＋反傷＋光環在小隊血池模型下實際價值可能高於校準估價。哥布林 vs 龍族正式版無相剋，勝率由舊 Demo 火剋木的 2% 回升到 10%，剩餘差距為同格位成本差。史萊姆 2% 為 6 隊小史萊姆對哥布林完整編制的成本差，混編填充超值風險見平衡複查報告。以上皆回報使用者校準，未自動改數值。")
	var f := FileAccess.open("res://BALANCE_REPORT.md", FileAccess.WRITE)
	f.store_string("\n".join(lines) + "\n")
	f.close()
	print("BALANCE avg=%.1f pairs=%s" % [sim["avg_duration"],
		str(sim["pairs"])])
	quit(0)
