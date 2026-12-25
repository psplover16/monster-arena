# 怪物鬥獸場開發進度

更新：2026-12-25
總進度：29%（Task 0–3 完成，原型第一段 4/14 Task，14 Task 平均）

- [x] Task 0 環境 Godot 專案骨架 100%
- [x] Task 1 資料層 100%
- [x] Task 2 佔位排陣相生 100%
- [x] Task 3 移動索敵傷害 100%
- [ ] Task 4 技能 AI AOE 0%
- [ ] Task 5 召喚系統 0%
- [ ] Task 6 Demo 三家族 0%
- [ ] Task 7 隊伍生成天氣日夜 0%
- [ ] Task 8 下注收手 0%
- [ ] Task 9 寶箱 0%
- [ ] Task 10 鬥獸場 UI 0%
- [ ] Task 11 城鎮主畫面 0%
- [ ] Task 12 存檔 0%
- [ ] Task 13 整合驗收 0%

## Task 1–3 施工紀錄（2026-12-25）

- 最新裁決已套用：相生單向（生我者才算相生隊友、受者受益）、所有百分比加成加算（相生＋相剋＋天氣直接相加後乘基礎）。
- 資料：`data/monsters.json`（Demo 33 種，依 SDD §7.1；龍血騎士速度 120）、`config/balance.cfg`（§0.2 全參數外置）。
- 模擬層（與表現分離，固定 tick 20/s）：`scripts/monster_data.gd`、`balance.gd`、`rng_streams.gd`（team_gen／battle／chest_drop／chest_content／beggar／weather 六串流）、`power.gd`（戰力／勝率／莊家盲點／相剋天氣）、`board.gd`（4×4 佔位／小隊血池／嚴格版單向相生）、`combat.gd`（role 索敵／移動／命中暴擊／加算傷害／異常韌性）、`sim_clock.gd`。
- TDD：`tests/run_all.gd` 一鍵 headless 全跑（`godot --headless --path . --script res://tests/run_all.gd`），133 PASS／0 FAIL，exit code 0。
