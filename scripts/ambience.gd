extends RefCounted
## Batch I ambience: background day/night + weather pairing for all
## 11 scenes. Pure presentation model - period tint (7 periods:
## dawn bright warm, noon brightest, dusk orange, night/midnight
## dark blue) multiplied by weather tint (sunny warm, rain cool
## dim, fog pale grey, thunderstorm dark blue, wind fresh teal),
## plus overlay parameters (rain curtain, fog banks, lightning
## flash, wind streaks/leaves, sunny god rays/dust). main.gd
## renders these over every scene background; no gameplay effect.

const PERIODS: Array = ["dawn", "morning", "noon", "afternoon",
	"dusk", "night", "midnight"]
const WEATHERS: Array = ["sunny", "rain", "fog", "thunderstorm",
	"wind"]
## Every scene background the pairing applies to (11 scenes).
const SCENE_BACKGROUNDS: Array = ["bg_town", "bg_arena", "bg_farm",
	"bg_fishing", "bg_mine", "bg_shop", "bg_bank", "bg_temple",
	"bg_barracks", "bg_recruit", "bg_banker"]

const PERIOD_TINT := {
	"dawn": Color(1.06, 0.94, 0.80),
	"morning": Color(1.08, 1.04, 0.94),
	"noon": Color(1.14, 1.11, 1.00),
	"afternoon": Color(1.06, 0.98, 0.87),
	"dusk": Color(1.04, 0.76, 0.58),
	"night": Color(0.52, 0.60, 0.86),
	"midnight": Color(0.36, 0.44, 0.72),
}
const WEATHER_TINT := {
	"sunny": Color(1.05, 1.02, 0.94),
	"rain": Color(0.78, 0.86, 1.00),
	"fog": Color(0.92, 0.94, 0.96),
	"thunderstorm": Color(0.62, 0.68, 0.92),
	"wind": Color(0.94, 1.02, 0.98),
}
## Readability veil alpha per period (darker at night so the
## tinted background never fights the UI text).
const PERIOD_VEIL := {
	"dawn": 0.16, "morning": 0.14, "noon": 0.12,
	"afternoon": 0.16, "dusk": 0.22, "night": 0.30,
	"midnight": 0.38,
}

static func period_tint(period: String) -> Color:
	return PERIOD_TINT.get(period, PERIOD_TINT["morning"])

static func weather_tint(weather: String) -> Color:
	return WEATHER_TINT.get(weather, WEATHER_TINT["sunny"])

## Combined background modulate: period x weather, channel-wise.
static func combined_tint(period: String, weather: String) -> Color:
	var p := period_tint(period)
	var w := weather_tint(weather)
	return Color(p.r * w.r, p.g * w.g, p.b * w.b)

static func veil_color(period: String, weather: String) -> Color:
	var alpha := float(PERIOD_VEIL.get(period, 0.18))
	if weather == "fog":
		alpha += 0.10
	elif weather == "thunderstorm":
		alpha += 0.08
	elif weather == "rain":
		alpha += 0.05
	# Warm veil at dusk, cool veil at night, neutral by day.
	var base := Color(0.04, 0.03, 0.10)
	if period == "dusk":
		base = Color(0.16, 0.06, 0.03)
	elif period in ["night", "midnight"]:
		base = Color(0.02, 0.03, 0.12)
	base.a = clampf(alpha, 0.0, 0.6)
	return base

static func brightness(c: Color) -> float:
	return 0.299 * c.r + 0.587 * c.g + 0.114 * c.b

static func is_dark_period(period: String) -> bool:
	return period in ["night", "midnight"]

## Overlay effect kind drawn above the background.
static func overlay_kind(weather: String) -> String:
	match weather:
		"rain": return "rain_curtain"
		"fog": return "fog_banks"
		"thunderstorm": return "storm"
		"wind": return "wind_streaks"
		_: return "sun_rays"

static func rain_intensity(weather: String) -> float:
	match weather:
		"rain": return 1.0
		"thunderstorm": return 1.6
		_: return 0.0

static func fog_alpha(weather: String, period: String) -> float:
	if weather != "fog":
		return 0.0
	# Fog reads thicker at dawn/dusk/night, thinner at noon.
	var base := 0.30
	if period in ["dawn", "dusk"]:
		base = 0.40
	elif is_dark_period(period):
		base = 0.36
	elif period == "noon":
		base = 0.22
	return base

static func wind_strength(weather: String) -> float:
	return 1.0 if weather == "wind" else (
		0.45 if weather == "thunderstorm" else 0.0)

## Sunny god-ray strength: strong at noon, gone at night.
static func sun_ray_alpha(period: String, weather: String) -> float:
	if weather != "sunny" or is_dark_period(period):
		return 0.0
	match period:
		"noon": return 0.20
		"morning", "afternoon": return 0.15
		"dawn": return 0.12
		"dusk": return 0.10
		_: return 0.0

## Deterministic lightning flash alpha for thunderstorm: a short
## double-flash every 4.7s, zero the rest of the time.
static func lightning_flash(time_s: float, weather: String) -> float:
	if weather != "thunderstorm":
		return 0.0
	var t := fmod(time_s, 4.7)
	if t < 0.09:
		return 0.55 * (1.0 - t / 0.09)
	if t >= 0.16 and t < 0.30:
		return 0.38 * (1.0 - (t - 0.16) / 0.14)
	return 0.0

## Moon/stars show at night and midnight under clear-ish skies.
static func star_alpha(period: String, weather: String) -> float:
	var base := 0.0
	if period == "midnight":
		base = 0.9
	elif period == "night":
		base = 0.65
	elif period == "dusk":
		base = 0.25
	else:
		return 0.0
	if weather in ["rain", "thunderstorm"]:
		return 0.0
	if weather == "fog":
		base *= 0.25
	return base
