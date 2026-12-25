# 怪物鬥獸場開發進度

更新：2026-12-25
總進度：100%（Task 0–13 完成，原型第一段 14/14 Task）

- [x] Task 0 環境 Godot 專案骨架 100%
- [x] Task 1 資料層 100%
- [x] Task 2 佔位排陣相生 100%
- [x] Task 3 移動索敵傷害 100%
- [x] Task 4 技能 AI AOE 100%
- [x] Task 5 召喚系統 100%
- [x] Task 6 Demo 三家族 100%
- [x] Task 7 隊伍生成天氣日夜 100%
- [x] Task 8 下注收手 100%
- [x] Task 9 寶箱 100%
- [x] Task 10 鬥獸場 UI 100%
- [x] Task 11 城鎮主畫面 100%
- [x] Task 12 存檔 100%
- [x] Task 13 整合驗收 100%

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

## Task 7–9 施工紀錄（2026-12-25）

- Task 7 隊伍生成天氣日夜（SDD §8）：`scripts/team_gen.gd`（小隊 3–10、雙方總戰力比夾 0.85–1.18 重擲保證 ±20% 內、階級強度分階：低階弱小／中階中等混／高階菁英多／頂階 Boss 戰每邊 1 隻佔 2 格、Demo 三家族可同族內戰或跨族、個體 RNG ±10% 不吃寶箱掉落率）、`scripts/weather.gd`（天氣 5 種各 20% 無雪、7 時段傍晚起算夜晚、Demo 三家日夜不加）。1000 場生成不變量全驗。
- Task 8 下注收手（SDD §9）：`scripts/betting.gd`（莊家盲點賠率看不見相剋、反映天氣；抽水 10/8/5/3% 定案；單注下限 10、上限依階級、多張對沖每張單獨收手、開賽後不可新下注、Demo 單注旗標；氣勢條 −100…+100 只顯示方向不標勝率；收手價＝注金×賠率×目前勝率×0.95 無條件捨去；結算順序先注金後寶箱、和局退注）。`power.gd` 隊伍戰力改以小隊隻數加權。
- Task 9 寶箱（SDD §10）：`scripts/chest.gd`（兩層機率：掉落弱小 20／中等 35／菁英 60／Boss 90%，層級分布照定案 Boss 可掉中箱約 18%；閃爍 5 秒點擊搶箱、電腦乞丐延遲 0.4–0.9 秒玩家每搶一箱縮短 0.05 下限 0.2 每場重置、不設搶奪上限；內容金錢區間小 5–20／中 20–60／高 60–150／特 150–400 隨階級 ×1/2/4/8、干預卡率中 10／高 25／特 60% 先收藏不可用；賽後集中開箱）。
- **窮人加倍已拿掉（使用者 2026-12-25 裁決）**：寶箱金錢照原值入帳，不實作加倍，覆蓋 SDD §0.2／§9.5／§10.3 舊條文，測試有專項守門。
- TDD：`tests/run_all.gd` 全跑 316 PASS／0 FAIL（新增 95 項），exit code 0。

## Task 10–13 施工紀錄（2026-12-25）

- Task 10 鬥獸場 UI（SDD §11）：`scripts/main.gd` 橫式 1280×720，頂部氣勢條只顯示方向不標勝率、中央戰場左右對峙（戰鬥快照回放 `battle.gd` record_snapshots，代表圖＋數量＋血條）、底部彩票列單獨收手、寶箱 64×64 點擊搶箱閃爍 5 秒、開賽前下注區（選邊／注金／賠率／五行圖）、右側干預卡第一段未開放故不顯示；新手三場教學台詞與說明頁收手範例（公式一致）。繁中字體子集 `assets/fonts/NotoSerifCJK-Subset.ttf`（Noto Serif CJK TC，OFL）。
- Task 11 城鎮主畫面（SDD §12）：兩層三區（賭博／生活／打工）＋鬥獸場快捷、未開放設施提示、天氣粒子（雨／霧／雷暴／落葉／光塵，無雪）、頂部常駐金幣／總資產／行動點 7（顯示不消耗）／時段天氣／身分、睡覺推進日期與天氣並存檔。
- Task 12 存檔（SDD §13）：`scripts/save_game.gd` 版本化 JSON、暫存檔＋改名原子寫入、損壞／未來版本不崩潰給新檔、v0 遷移。
- Task 13 整合（SDD §14）：`scripts/game_flow.gd` 端到端 10 場（只搶箱 2／對沖 2／Demo 單注 2／一般 4）資產守恆無負資產；平衡模擬見 `BALANCE_REPORT.md`（每組 100 場，平均時長 69.3 秒達標；哥布林 vs 龍族 2% 紅燈，Demo 火剋木順風過強，回報使用者校準未自動改數值）。
- **正式版必改**：Demo 火剋木為暫定外加，正式版改回五行環火剋金（使用者 2026-12-25 裁決），改後重跑平衡報告。
- 截圖：`screenshots/town.png`、`screenshots/arena_fight.png`。Web 匯出 `build/web/index.html` 驗證成功（build 不進 repo）。
- TDD：`tests/run_all.gd` 全跑 423 PASS／0 FAIL，exit code 0。

## 玩測修正（2026-12-25）
- 格子/怪物不重疊：`battle.gd` 分離轉向 `separate_positions`，存活小隊保持 ≥0.55 格距（近戰射程 1.0 不受影響），每 tick 與快照前套用；戰場畫出兩邊 4×4 佔位格，sprite 顯示 ≤64px、名稱/血條收窄，圖示不重疊。
- 按鈕即時回應：所有按鈕改按下即觸發（ACTION_MODE_BUTTON_PRESS）；戰鬥中不再每 0.5 秒整批重建 UI（舊作法會把按鈕換掉、吞掉按下），彩票收手金額原地刷新；收手按下同步結算，按鈕立即顯示「已收手 +金額」、訊息與頂部金幣同幀更新。
- 退出比賽按鈕：戰鬥中右側「退出比賽」，未收手彩票照當下收手價結算（與即時收手同公式）、已收手不重複付、已搶寶箱照常開箱入帳，結算後進結算畫面可下一場/回城鎮。
- TDD：新增 `tests/test_playtest_fixes.gd` 17 項（分離/快照不重疊、按鈕接線、退出結算邊界），全測試見下方結果。

## 完整原型批次進度（2026-12-25）
- 原型第一段（Task 0–13）：100%
- [x] Batch A 美術整合 100%
- [x] Batch B 情報販子＋隱藏狀態 100%
- [ ] Batch C 待排
- [ ] Batch D 待排
- [ ] Batch E 待排
- [ ] Batch F 待排

### Batch A 美術整合（2026-12-25）
- 匯入 skill_show Demo 三家族（dragon／deepsea／goblin）33 隻 idle sprite 取代戰場色圓：`scripts/import_sprites.py` 自動解碼 `.png.b64` 圖集（384 格）、依怪物名稱與 `data/monsters.json` 逐隻核對、縮至 128px/格橫條圖集（每隻 8 格）寫入 `assets/sprites/<monster_id>.png`（含 `manifest.json` 與 Godot `.import`），資產總量約 2.92MB（<30MB）。例外：哥布林槍手無 idle 圖集，用 shoot 圖集；哥布林馴狼者為 webp static 圖集（192 格）。
- `scripts/sprite_view.gd`：monster id→貼圖對照表（33 種）、貼圖快取、idle 動畫幀計算（8fps、依單位錯相）；缺圖回傳 null，戰場 fallback 家族色圓。
- 戰場代表圖顯示正式 sprite（右隊水平翻轉、依 tier 52–64px），名稱×數量與血條兩段繪製在 sprite 之上不被遮擋；下注階段排陣同樣顯示 sprite。
- TDD：新增 `tests/test_batch_a_sprites.gd` 337 項（33 種對照完整、貼圖檔存在可解碼可載入、幀界、總量 <30MB、缺圖 fallback），`tests/run_all.gd` 全跑 778 PASS／0 FAIL，exit code 0。
- 截圖驗證：`screenshots/arena_sprites.png`（戰鬥中雙方 sprite、右隊翻轉、名稱血條可讀）。

### Batch B 情報販子＋隱藏狀態（2026-12-25，SDD §15.1–§15.2）
- 隱藏狀態 `scripts/hidden_state.gd`：帶傷血量-20%（血池與 unit_hp 同步縮放不雙重懲罰）、狀態差傷害-15%（加算 other_bonus）、技能封印（普攻正常、技能不施放）；每隊隨機 0–2 隻（不同小隊），`team_gen.generate_match` 自動擲、存 team entry 不改怪物數值，莊家賠率天然看不見（盲點測試：賠率不變、真實勝率估算會變）；戰鬥 `battle.gd` 實際套用，快照帶 hidden_state。
- 情報販子 `scripts/info_broker.gd`：池 6 人（獨特名字／外觀／顏色）、每天隨機 1–3 位（day_seed 決定性）、假情報率誠實貴 5%／中間 15%／便宜騙子 35% 每檔 2 人、無信譽紀錄欄位、賽後自言自語揭露說謊者（誠實者一併確認、只揭露一次）；情報種類隱藏狀態／技能 CD／天氣預報／NPC 手牌（先介面，Batch C 前買不到不收費）／相剋，假情報必與真相不同（翻狀態／改 CD／反相剋／換卡）。
- 價格：基礎隱藏 50／NPC 手牌 80／相剋 30（定案）、技能 CD 120／天氣 80（建議區間上緣）；販子價係數誠實×1.0／中×0.7／便宜×0.4（隱藏情報 50/35/20 對齊建議區間 20–50，SDD §17 未定 35 對齊方式）；階級倍率×1/3/10/30、賽中×1.5；鬥獸場內買不耗行動點。參數全進 `config/balance.cfg` [hidden_state]/[info_broker]。
- 天氣預報：今天剩餘時段＋明天全天一次買斷，整份擲一次假情報、假時恰錯 1–2 時段其餘正確；買兩家並列標販子名不覆蓋；時段切換（睡覺到明天清晨）預報錯了自言自語點名；天氣突變卡不算說謊（介面已留）；`game_flow.sleep` 明天天氣取自預報真相表，誠實預報真的會準。
- UI `scripts/main.gd`：鬥獸場下注階段與比賽中皆有「情報販子」入口，面板列當日販子外觀與五種情報價格、買後顯示情報內容並扣金幣（下注階段同步存檔）、賽後／退出結算附揭露自言自語；截圖 `screenshots/arena_brokers.png`。
- TDD：新增 `tests/test_batch_b_info.gd` 75 項（假情報率三檔 N=10000 統計、盲點賠率不變、賽中價×1.5、預報錯 1–2 段 200 樣本、封印不放技能、帶傷血池-20%），`tests/run_all.gd` 全跑 853 PASS／0 FAIL，exit code 0。
