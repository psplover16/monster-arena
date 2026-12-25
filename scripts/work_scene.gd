extends RefCounted
## Batch I work-scene animation model: fishing (cast arc, bobber,
## ripples, bite splash, caught fish jump with rare-fish golden
## effects, escape splash) and mining (pick swing, slab cracks
## growing per hit, mineral glow peeking through, reveal pop,
## cracked downgrade banner). Pure geometry/timing so it is
## headless-testable; main.gd renders it on the stage panels.

const FISH_STAGE := Rect2(820, 248, 436, 372)
const MINE_STAGE := Rect2(820, 248, 436, 372)

const CAST_DURATION := 0.85
const RESULT_DURATION := 1.8
const HIT_DURATION := 0.5
const REVEAL_DURATION := 1.8

const FISH_COLORS := {
	"crucian": Color(0.75, 0.72, 0.55),
	"carp": Color(0.85, 0.62, 0.30),
	"perch": Color(0.45, 0.65, 0.45),
	"eel": Color(0.35, 0.45, 0.40),
	"crab": Color(0.90, 0.38, 0.25),
	"shrimp": Color(0.95, 0.60, 0.55),
	"goldfish_king": Color(1.0, 0.78, 0.20),
	"lantern_fish": Color(0.35, 0.75, 0.95),
	"electric_eel_fish": Color(0.95, 0.90, 0.30),
	"dragon_fish": Color(0.95, 0.35, 0.30),
}
const MINERAL_COLORS := {
	"ruby": Color(0.92, 0.16, 0.28),
	"citrine": Color(0.98, 0.78, 0.20),
	"diamond": Color(0.85, 0.95, 1.0),
	"emerald": Color(0.15, 0.85, 0.45),
	"sapphire": Color(0.20, 0.45, 0.98),
	"obsidian": Color(0.28, 0.20, 0.42),
	"amethyst": Color(0.68, 0.35, 0.98),
}
const QUALITY_GLOW := {
	"low": 0.25, "mid": 0.5, "high": 0.8, "special": 1.2,
}

# ---------- fishing ----------

static func rod_base(stage: Rect2) -> Vector2:
	return stage.position + Vector2(52, stage.size.y * 0.62)

static func rod_tip(stage: Rect2, phase: String,
		elapsed: float) -> Vector2:
	var base := rod_base(stage)
	# Cast: rod sweeps forward; bite/caught: rod bends under load.
	var lift := 0.0
	if phase == "cast":
		lift = sin(clampf(elapsed / CAST_DURATION, 0.0, 1.0) * PI) \
			* 46.0
	elif phase in ["bite", "caught"]:
		lift = -16.0 + sin(elapsed * 18.0) * 4.0
	return base + Vector2(150, -168 - lift)

static func water_y(stage: Rect2) -> float:
	return stage.position.y + stage.size.y * 0.68

static func bobber_rest(stage: Rect2) -> Vector2:
	return Vector2(stage.position.x + stage.size.x * 0.72,
		water_y(stage))

## Bobber position: parabolic cast arc from rod tip to the water,
## then bobbing; during bite it gets pulled under in pulses.
static func bobber_pos(stage: Rect2, phase: String,
		elapsed: float) -> Vector2:
	var rest := bobber_rest(stage)
	match phase:
		"cast":
			var t := clampf(elapsed / CAST_DURATION, 0.0, 1.0)
			var from := rod_tip(stage, "idle", 0.0)
			var pos := from.lerp(rest, t)
			pos.y -= sin(t * PI) * 120.0
			return pos
		"bite":
			var dip := maxf(0.0, sin(elapsed * 7.0)) * 14.0
			return rest + Vector2(sin(elapsed * 9.0) * 3.0,
				2.0 + dip)
		"wait":
			return rest + Vector2(0, sin(elapsed * 2.4) * 3.0)
		_:
			return rest

static func ripple_radius(elapsed: float, ring: int) -> float:
	var t := fmod(elapsed * 0.55 + float(ring) * 0.33, 1.0)
	return 8.0 + t * 46.0

static func ripple_alpha(elapsed: float, ring: int) -> float:
	var t := fmod(elapsed * 0.55 + float(ring) * 0.33, 1.0)
	return (1.0 - t) * 0.55

## Caught fish leaps in an arc from the water toward the dock;
## rare fish leap higher. t is 0..1 over RESULT_DURATION.
static func fish_jump_pos(stage: Rect2, elapsed: float,
		rare: bool) -> Vector2:
	var t := clampf(elapsed / RESULT_DURATION, 0.0, 1.0)
	var from := bobber_rest(stage)
	var to := rod_base(stage) + Vector2(86, 26)
	var pos := from.lerp(to, t)
	pos.y -= sin(t * PI) * (150.0 if rare else 105.0)
	return pos

static func fish_color(fish_id: String, rare: bool) -> Color:
	if FISH_COLORS.has(fish_id):
		return FISH_COLORS[fish_id]
	return Color(1.0, 0.8, 0.25) if rare else Color(0.7, 0.75, 0.8)

## Deterministic splash droplets around a centre point.
static func splash_drops(center: Vector2, elapsed: float,
		count: int = 14) -> Array:
	var out: Array = []
	var t := clampf(elapsed / 0.7, 0.0, 1.0)
	for i in count:
		var ang := -PI * (0.12 + 0.76 * float(i) / maxf(1.0,
			float(count - 1)))
		var speed := 70.0 + float((i * 37) % 50)
		var pos := center + Vector2(cos(ang), sin(ang)) * speed * t
		pos.y += 190.0 * t * t
		out.append({"pos": pos, "alpha": 1.0 - t,
			"r": 2.0 + float(i % 3)})
	return out

## Sparkle points for rare-fish / special-mineral effects.
static func sparkles(center: Vector2, elapsed: float,
		count: int = 12, radius: float = 64.0) -> Array:
	var out: Array = []
	for i in count:
		var ang := TAU * float(i) / float(count) + elapsed * 1.7
		var rr := radius * (0.55 + 0.45 * sin(elapsed * 3.1
			+ float(i) * 1.3))
		out.append({"pos": center + Vector2(cos(ang), sin(ang)) * rr,
			"alpha": 0.45 + 0.55 * absf(sin(elapsed * 4.0
				+ float(i)))})
	return out

# ---------- mining ----------

static func slab_center(stage: Rect2) -> Vector2:
	return stage.position + Vector2(stage.size.x * 0.5,
		stage.size.y * 0.56)

static func slab_rect(stage: Rect2) -> Rect2:
	var c := slab_center(stage)
	return Rect2(c - Vector2(118, 92), Vector2(236, 184))

## Pick swing angle (radians): wind up, strike down, recover.
static func pick_angle(elapsed: float) -> float:
	var t := clampf(elapsed / HIT_DURATION, 0.0, 1.0)
	if t < 0.45:
		return lerpf(-0.5, -1.25, t / 0.45)
	if t < 0.62:
		return lerpf(-1.25, 0.55, (t - 0.45) / 0.17)
	return lerpf(0.55, -0.5, (t - 0.62) / 0.38)

static func pick_impact_time() -> float:
	return HIT_DURATION * 0.62

## Crack polylines on the slab: one new crack branch per hit,
## deterministic shape, all inside the slab rect.
static func crack_segments(stage: Rect2, hits: int) -> Array:
	var rect := slab_rect(stage)
	var c := slab_center(stage)
	var out: Array = []
	for h in maxi(0, hits):
		var base_ang: float = [-0.4, 2.6, 1.2, -2.2][h % 4]
		var pts: Array = [c]
		var pos := c
		for step in 5:
			var ang := base_ang + sin(float(h * 7 + step * 3)) * 0.55
			pos += Vector2(cos(ang), sin(ang)) * (34.0
				+ float((h + step) % 3) * 10.0)
			pos.x = clampf(pos.x, rect.position.x + 8,
				rect.end.x - 8)
			pos.y = clampf(pos.y, rect.position.y + 8,
				rect.end.y - 8)
			pts.append(pos)
		out.append(pts)
	return out

## How much mineral glow peeks through: grows with hits.
static func mineral_peek(hits: int, hits_needed: int) -> float:
	if hits_needed <= 0:
		return 1.0
	return clampf(float(hits) / float(hits_needed), 0.0, 1.0)

static func mineral_color(mineral_id: String) -> Color:
	return MINERAL_COLORS.get(mineral_id, Color(0.9, 0.9, 0.95))

static func quality_glow(quality: String) -> float:
	return float(QUALITY_GLOW.get(quality, 0.4))

## Reveal pop scale: overshoot then settle.
static func reveal_scale(elapsed: float) -> float:
	var t := clampf(elapsed / 0.55, 0.0, 1.0)
	return 0.3 + 0.9 * sin(t * PI * 0.72) if t < 1.0 else 1.0

static func downgrade_text(from_quality: String,
		to_quality: String, quality_names: Dictionary) -> String:
	return "敲壞降階：%s → %s（不消失）" % [
		str(quality_names.get(from_quality, from_quality)),
		str(quality_names.get(to_quality, to_quality))]
