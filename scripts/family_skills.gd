extends RefCounted
## Demo three-family skills (SDD §7.2-7.3).
## Dragon: scale reduction tiers + roar stun once below 50% HP.
## Deepsea: bubble shield blocks 3 hits, regenerates 25s after break.
## Goblin: horn summons blade reinforcements worth 40% of caller cost.
## Boss transform: ancient dragon / abyss lord, 2s invulnerable, HP kept.

const Combat = preload("res://scripts/combat.gd")
const Summon = preload("res://scripts/summon.gd")

const ROAR_RADIUS := 2.0
const ROAR_STUN_SECONDS := 1.0
const BUBBLE_LAYERS := 3
const BUBBLE_REGEN_SECONDS := 25.0
const HORN_COST_RATIO := 0.40
const TRANSFORM_SECONDS := 2.0
const TRANSFORM_ATK_MULT := 1.20  # provisional (SDD §17)
const TRANSFORM_MONSTERS: Array = ["ancient_dragon", "abyss_lord"]

static func init_state(unit: Dictionary, _now: float) -> void:
	unit["roar_used"] = false
	unit["horn_used"] = false
	unit["transformed"] = false
	unit["transform_until"] = -1.0
	unit["atk_mult"] = float(unit.get("atk_mult", 1.0))
	unit["bubble_layers"] = BUBBLE_LAYERS if str(unit.get("family", "")) == "deepsea" else 0
	unit["bubble_ready_at"] = -1.0
	unit["shield_reduction_until"] = -1.0
	unit["shield_reduction"] = 0.0
	unit["atk_buff_until"] = -1.0
	unit["atk_buff"] = 0.0

static func _hp_ratio(unit: Dictionary) -> float:
	return float(unit["hp"]) / maxf(1.0, float(unit["max_hp"]))

static func dragon_scale_reduction(hp_ratio: float) -> float:
	if hp_ratio >= 0.70:
		return 0.05
	if hp_ratio >= 0.40:
		return 0.10
	return 0.15

static func dragon_scale_alpha(hp_ratio: float) -> float:
	if hp_ratio >= 0.70:
		return 0.45
	if hp_ratio >= 0.40:
		return 0.72
	return 1.0

## Apply family defenses to incoming damage; returns actual damage.
## Order: transform invuln -> bubble shield (per hit) -> dragon scale
## -> self-shield buff reduction.
static func apply_incoming(unit: Dictionary, raw_damage: float,
		now: float) -> float:
	if raw_damage <= 0.0:
		return 0.0
	if now < float(unit.get("transform_until", -1.0)):
		return 0.0
	if int(unit.get("bubble_layers", 0)) > 0:
		unit["bubble_layers"] = int(unit["bubble_layers"]) - 1
		if int(unit["bubble_layers"]) == 0:
			unit["bubble_ready_at"] = now + BUBBLE_REGEN_SECONDS
		return 0.0
	var dmg := raw_damage
	if str(unit.get("family", "")) == "dragon":
		dmg *= 1.0 - dragon_scale_reduction(_hp_ratio(unit))
	if now < float(unit.get("shield_reduction_until", -1.0)):
		dmg *= 1.0 - float(unit.get("shield_reduction", 0.0))
	return dmg

## Time-based family state: bubble regen, transform completion.
static func update(unit: Dictionary, now: float) -> void:
	if str(unit.get("family", "")) == "deepsea" \
			and int(unit.get("bubble_layers", 0)) == 0 \
			and float(unit.get("bubble_ready_at", -1.0)) >= 0.0 \
			and now >= float(unit["bubble_ready_at"]):
		unit["bubble_layers"] = BUBBLE_LAYERS
		unit["bubble_ready_at"] = -1.0
	if bool(unit.get("transform_pending_range", false)) \
			and now >= float(unit.get("transform_until", -1.0)):
		unit["transform_pending_range"] = false
		if str(unit.get("monster_id", "")) == "ancient_dragon":
			# Dragon form keeps distance with ranged attacks.
			unit["range"] = 3.5

## Dragon roar: HP < 50%, once per battle, radius 2 stun 1s
## (tenacity shortens via Combat.apply_status).
static func roar_if_needed(unit: Dictionary, units: Array, now: float) -> bool:
	if str(unit.get("family", "")) != "dragon":
		return false
	if bool(unit.get("roar_used", false)) or not unit["alive"]:
		return false
	if _hp_ratio(unit) >= 0.50:
		return false
	unit["roar_used"] = true
	for u in units:
		if u["alive"] and int(u["side"]) != int(unit["side"]) \
				and (unit["pos"] as Vector2).distance_to(u["pos"]) <= ROAR_RADIUS:
			Combat.apply_status(u, "stun", ROAR_STUN_SECONDS, now)
	return true

## Reinforcement count from horn: total cost = caller squad cost x 40%,
## divided by per-unit blade cost (squad cost / full count), rounded,
## at least 1.
static func horn_blade_count(caller_cost: float, blade_squad_cost: float,
		blade_full_count: int) -> int:
	var per_unit := blade_squad_cost / float(maxi(1, blade_full_count))
	if per_unit <= 0.0:
		return 1
	return maxi(1, int(round(caller_cost * HORN_COST_RATIO / per_unit)))

## Goblin horn: HP < 50%, once per squad, reinforcements cannot horn.
## Horn is only consumed when the summon actually triggers.
static func horn_if_needed(unit: Dictionary, board, squad_id: int,
		blade: Dictionary, now: float, front_dir: Vector2i) -> bool:
	if str(unit.get("family", "")) != "goblin":
		return false
	if bool(unit.get("horn_used", false)) or not unit["alive"]:
		return false
	if not Summon.can_summon(unit):
		return false
	if _hp_ratio(unit) >= 0.50:
		return false
	var caller_cost := float(unit.get("unit_cost", 5.8))
	var count := horn_blade_count(caller_cost,
		float(blade.get("unit_cost", 5.8)), 6)
	var res: Dictionary = Summon.try_summon(board, squad_id, blade, count,
		now, front_dir)
	if not res.get("triggered", false):
		return false
	unit["horn_used"] = true
	unit["horn_result"] = res
	return true

## Boss transform: HP < 50%, once, 2s invulnerable, HP kept, atk +20%
## (provisional), ancient dragon switches to ranged after animation.
static func transform_if_needed(unit: Dictionary, now: float) -> bool:
	if not TRANSFORM_MONSTERS.has(str(unit.get("monster_id", ""))):
		return false
	if bool(unit.get("transformed", false)) or not unit["alive"]:
		return false
	if _hp_ratio(unit) >= 0.50:
		return false
	unit["transformed"] = true
	unit["transform_until"] = now + TRANSFORM_SECONDS
	unit["transform_pending_range"] = true
	unit["atk_mult"] = float(unit.get("atk_mult", 1.0)) * TRANSFORM_ATK_MULT
	return true
