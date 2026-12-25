# 怪物鬥獸場
引擎：Godot 4.8.stable.official.6b1d9928d
基準解析度：1280x720 橫式，stretch keep aspect
施工依據：~/workspace/your_files/monster-arena/怪物鬥獸場-SDD-TDD開發任務.md

## 完整原型（第一段 Task 0–13＋Batch A–F 完成）
- Batch A 美術整合、Batch B 情報販子＋隱藏狀態、Batch C 干預卡 28 張＋NPC 貼卡、Batch D 11 家族 112 種全開＋正式版五行環（火只剋金）＋賽事階級 1–4、Batch E 身分組軍招募談判莊家星級忠誠、Batch F 農場釣魚礦場商城銀行神殿保險行動點。
- 一天 7 行動點對應 7 時段；城鎮三區全部設施可進（農場招募商城銀行晚上關門），睡覺結算補滿刷新。
- 玩法：城鎮三區 → 鬥獸場下注（或只搶寶箱）→ 比賽中搶箱／即時收手 → 結算注金 → 集中開箱 → 回城鎮。
- 本地玩：Godot 4.8 開 project.godot 按播放；或匯出 Web 版 build/web/index.html。
- 測試：`godot --headless --path . --script res://tests/run_all.gd`
- 平衡報告：BALANCE_REPORT.md；進度：PROGRESS.md。
