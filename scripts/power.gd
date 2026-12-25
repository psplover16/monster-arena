extends RefCounted
## Elements, power and win-rate estimation (SDD 2.4).
## Generation (one-way): wood->fire->earth->metal->water->wood.
## Counter cycle (formal version, user ruling 2026-12-25 Batch D):
## single five-element ring wood>earth>water>fire>metal>wood.
## Fire counters ONLY metal - the Demo fire>wood extra is removed.
## Neutral never participates.
## Bookmaker estimate is blind to counter and hidden states, but does
## reflect weather. Real estimate includes counter + weather (additive).

const GENERATOR_OF := {
	"fire": "wood", "earth": "fire", "metal": "earth",
	"water": "metal", "wood": "water",
}
const COUNTERS := {
	"wood": ["earth"], "earth": ["water"], "water": ["fire"],
	"fire": ["metal"], "metal": ["wood"],
}
const WEATHER_EFFECT := {
	"sunny": {"fire": 0.05, "water": -0.05},
	"rain": {"water": 0.05, "fire": -0.05},
	"fog": {"earth": 0.05, "metal": -0.05},
	"thunderstorm": {"metal": 0.05, "wood": -0.05},
	"wind": {"wood": 0.05, "earth": -0.05},
	"none": {},
}
## Family-skill value fractions from the balance calibration/recheck
## reports (guaranteed-effect pricing). Slime differs per species.
const FAMILY_SKILL_VALUE := {"dragon": 0.103, "deepsea": 0.11,
	"goblin": 0.24, "undead": 0.105, "vampire": 0.08, "demon": 0.13,
	"mech": 0.084, "elf": 0.118, "lava": 0.205, "void": 0.235,
	"slime": 0.35}
const MONSTER_SKILL_VALUE := {"small_slime": 0.93, "slime_king": 0.15}

static func generator_of(element: String) -> String:
	return str(GENERATOR_OF.get(element, ""))

static func counter_bonus(attacker_element: String, defender_element: String) -> float:
	if attacker_element == "neutral" or defender_element == "neutral":
		return 0.0
	var beats: Array = COUNTERS.get(attacker_element, [])
	if beats.has(defender_element):
		return 0.15
	var beaten_by: Array = COUNTERS.get(defender_element, [])
	if beaten_by.has(attacker_element):
		return -0.05
	return 0.0

static func weather_bonus(element: String, weather: String) -> float:
	if element == "neutral":
		return 0.0
	var table: Dictionary = WEATHER_EFFECT.get(weather, {})
	return float(table.get(element, 0.0))

static func base_power(m: Dictionary) -> float:
	return sqrt(float(m["hp"]) * float(m["atk"])) \
		* (1.0 + float(m["crit_rate_pct"]) / 100.0 * 0.5) \
		* (float(m["hit_pct"]) / 100.0) \
		* (1.0 + float(m["def"]) / 50.0) \
		* (1.0 + float(m["dodge_pct"]) / 100.0) \
		* sqrt(float(m["speed"]) / 100.0)

static func effective_power(m: Dictionary) -> float:
	var bonus := float(MONSTER_SKILL_VALUE.get(m.get("id", ""),
		FAMILY_SKILL_VALUE.get(m.get("family", ""), 0.0)))
	return base_power(m) * (1.0 + bonus)

static func win_rate_from_power(power_a: float, power_b: float, k: float = 2.0) -> float:
	if power_a <= 0.0 and power_b <= 0.0:
		return 0.5
	if power_a <= 0.0:
		return 0.0
	if power_b <= 0.0:
		return 1.0
	var wr := 1.0 / (1.0 + exp(-k * log(power_a / power_b)))
	return clampf(wr, 0.01, 0.99)

## Team power with additive counter/weather modifiers.
## bookmaker=true ignores counter (blind spot) but keeps weather.
static func team_power(team: Array, opponent: Array, weather: String,
		bookmaker: bool) -> float:
	var opp_total := 0.0
	for m in opponent:
		opp_total += effective_power(m) * float(m.get("count", 1))
	var total := 0.0
	for m in team:
		var modifier := weather_bonus(str(m["element"]), weather)
		if not bookmaker and opp_total > 0.0:
			var weighted_counter := 0.0
			for o in opponent:
				weighted_counter += counter_bonus(str(m["element"]), str(o["element"])) \
					* effective_power(o) * float(o.get("count", 1)) / opp_total
			modifier += weighted_counter
		total += effective_power(m) * float(m.get("count", 1)) * (1.0 + modifier)
	return total

static func estimate_win_rate(team_a: Array, team_b: Array, weather: String,
		bookmaker: bool) -> float:
	var pa := team_power(team_a, team_b, weather, bookmaker)
	var pb := team_power(team_b, team_a, weather, bookmaker)
	return win_rate_from_power(pa, pb)
