# 怪物鬥獸場開發進度

更新：2026-12-25
總進度：50%（Task 0–6 完成，原型第一段 7/14 Task，14 Task 平均）

- [x] Task 0 環境 Godot 專案骨架 100%
- [x] Task 1 資料層 100%
- [x] Task 2 佔位排陣相生 100%
- [x] Task 3 移動索敵傷害 100%
- [x] Task 4 技能 AI AOE 100%
- [x] Task 5 召喚系統 100%
- [x] Task 6 Demo 三家族 100%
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

## Task 4–6 施工紀錄（2026-12-25）

- Task 4 技能 AI AOE（SDD §5）：`scripts/skills.gd`（技能 CD 開場就緒、暈眩打斷不退 CD、技能 AI：AOE 聚集 2 隊才放／衝鋒只打後排或殘血／CD 中普攻／治療 70% 門檻／護盾 90% 門檻；AOE 圓扇直線形狀＋0.8 秒預警＋AI 走出範圍；死亡勝負／和局／180 秒超時血量比判勝在 `scripts/battle.gd`）。
- Task 5 召喚系統（SDD §6）：`scripts/summon.gd`（相鄰空格前排優先；八格全滿合併同類型數量最少格、隻數上限滿編×2；無同類型不觸發不耗 CD；援軍不能連鎖召喚）。召喚繞過 10 隊上限、以 16 格為限（SDD §7.2 十隊全吹號角）。
- Task 6 Demo 三家族（SDD §7）：`scripts/family_skills.gd`（龍鱗金光三檔減傷 5/10/15%＋龍嘯 HP<50% 半徑 2 暈眩 1 秒一場一次；泡泡護盾擋 3 次、打破 25 秒再生；群起吹號角援軍成本 40% 換算刀手隻數；古龍／深海主宰變身 2 秒無敵 HP 保留、攻擊 +20% 暫定、古龍變身後遠距）。33 種數據逐格驗證（每家 11 種、tier 4/4/2/1、龍血騎士速度 120）。
- 完整自動對戰模擬 `scripts/battle.gd`：固定 tick 20/s、種子 RNG、模擬與表現分離；小隊血池＋存活隻數比例輸出；死亡發寶箱擲骰事件（Task 9 消費）。
- 時長校準（SDD §17 未定暫定值）：原暫定值 100 場平均 110.5 秒超標，校準普攻間隔 1.0→0.65 秒（`data/monsters.json`＋`config/balance.cfg`）、技能倍率單體 150%→225%／AOE 100%→150%、治療攻擊×2→×1.4，校準後 100 場平均 76.4 秒（目標 60–90）、無一場超過 180 秒、無死鎖。校準值待使用者玩測確認。
- 相剋環維持現行實作（五行環外加火剋木），等使用者裁決未更動。
- TDD：`tests/run_all.gd` 全跑 221 PASS／0 FAIL，exit code 0。
