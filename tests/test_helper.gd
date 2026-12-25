extends RefCounted
## Minimal test helper: counts PASS/FAIL, collects failure names.

var passed: int = 0
var failed: int = 0
var failures: Array = []

func check(cond: bool, name: String) -> void:
	if cond:
		passed += 1
		print("PASS: ", name)
	else:
		failed += 1
		failures.append(name)
		print("FAIL: ", name)

func approx(actual: float, expected: float, tol: float, name: String) -> void:
	check(absf(actual - expected) <= tol,
		"%s (actual=%.4f expected=%.4f tol=%.4f)" % [name, actual, expected, tol])

func eq(actual, expected, name: String) -> void:
	check(actual == expected, "%s (actual=%s expected=%s)" % [name, str(actual), str(expected)])
