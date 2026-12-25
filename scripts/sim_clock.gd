extends RefCounted
## Fixed-step simulation clock: 20 tick/s (SDD 0.3). Durations are counted
## in ticks, never in frame-rate dependent delta. Presentation reads
## simulation state; it never drives it.

const TICK_RATE := 20
const TICK_DT := 0.05

var tick: int = 0

func advance() -> void:
	tick += 1

func now() -> float:
	return float(tick) * TICK_DT

static func seconds_to_ticks(seconds: float) -> int:
	return int(round(seconds * float(TICK_RATE)))

static func ticks_to_seconds(ticks: int) -> float:
	return float(ticks) * TICK_DT
