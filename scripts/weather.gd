extends RefCounted
## Weather + day/night periods (SDD 8.2). Five weathers, 20% each, no snow.
## Seven periods; dusk onward is night (dusk = transition: night
## traits on, vampires take no daylight drain). Day/night family
## mechanics (undead rebirth ratio, vampire drain, elf shield) live
## in family_skills.gd / battle.gd keyed off is_night(period); there
## is no flat day/night damage bonus for any family.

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
	# No flat modifier; night traits are mechanical (see header).
	return 0.0
