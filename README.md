# 怪物鬥獸場
引擎：Godot 4.8.stable.official.6b1d9928d
基準解析度：1280x720 橫式，stretch keep aspect
施工依據：~/workspace/your_files/monster-arena/怪物鬥獸場-SDD-TDD開發任務.md

## 原型第一段（Task 0–13 完成）
- 玩法：城鎮三區 → 鬥獸場下注（或只搶寶箱）→ 比賽中搶箱／即時收手 → 結算注金 → 集中開箱 → 回城鎮。
- 本地玩：Godot 4.8 開 project.godot 按播放；或匯出 Web 版 build/web/index.html。
- 測試：`godot --headless --path . --script res://tests/run_all.gd`
- 平衡報告：BALANCE_REPORT.md；進度：PROGRESS.md。
