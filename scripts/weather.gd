extends RefCounted
## Weather + day/night periods (SDD 8.2). Five weathers, 20% each, no snow.
## Seven periods; dusk onward is night. Demo families have no day/night
## bonus (dragon/deepsea/goblin all "day/night no bonus" ruling) - first
## segment day/night only affects lighting/period display.

const WEATHERS: Array = ["sunny", "rain", "fog", "thunderstorm", "wind"]
const PERIODS: Array = ["dawn", "morning", "noon", "afternoon",
	"dusk", "night", "midnight"]
const NIGHT_PERIODS: Array = ["dusk", "night", "midnight"]

static func roll(rng: RandomNumberGenerator) -> String:
	return WEATHERS[rng.randi_range(0, WEATHERS.size() - 1)]

static func roll_period(rng: RandomNumberGenerator) -> String:
	return PERIODS[rng.randi_range(0, PERIODS.size() - 1)]

static func is_night(period: String) -> bool:
	return NIGHT_PERIODS.has(period)

static func day_night_bonus(_family: String, _period: String) -> float:
	# Demo three families: no day/night modifier. Full-version families
	# (undead/vampire/dark-elf) hook in here later.
	return 0.0
