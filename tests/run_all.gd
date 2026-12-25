extends SceneTree
## Headless test runner: godot --headless --path . --script res://tests/run_all.gd
## Exit code 0 = all pass, 1 = any failure. Prints PASS/FAIL counts.

const TestHelper = preload("res://tests/test_helper.gd")
const SUITES := [
	"res://tests/test_task1.gd",
	"res://tests/test_task2.gd",
	"res://tests/test_task3.gd",
	"res://tests/test_task4.gd",
	"res://tests/test_task5.gd",
	"res://tests/test_task6.gd",
	"res://tests/test_task7.gd",
	"res://tests/test_task8.gd",
	"res://tests/test_task9.gd",
	"res://tests/test_task10.gd",
	"res://tests/test_task11.gd",
	"res://tests/test_task12.gd",
	"res://tests/test_task13.gd",
	"res://tests/test_playtest_fixes.gd",
	"res://tests/test_batch_a_sprites.gd",
	"res://tests/test_batch_b_info.gd",
	"res://tests/test_batch_c_cards.gd",
	"res://tests/test_batch_d_families.gd",
	"res://tests/test_batch_e.gd",
	"res://tests/test_batch_f.gd",
	"res://tests/test_batch_g_art.gd",
	"res://tests/test_batch_i_ambience.gd",
]

func _init() -> void:
	var h = TestHelper.new()
	for path in SUITES:
		print("=== ", path, " ===")
		var script: GDScript = load(path)
		if script == null or not script.can_instantiate():
			h.check(false, "suite loads: " + path)
			continue
		var suite = script.new()
		suite.run(h)
	print("RESULT: PASS=%d FAIL=%d TOTAL=%d" % [h.passed, h.failed, h.passed + h.failed])
	if h.failed > 0:
		print("FAILURES:")
		for f in h.failures:
			print("  - ", f)
	quit(0 if h.failed == 0 else 1)
