extends RefCounted
## Family (racial) skills for all 11 families (SDD §7.2-7.3, §16.7).
## dragon: scale reduction tiers + roar stun once below 50% HP.
## deepsea: bubble shield blocks 3 hits, regenerates 25s after break.
## goblin: horn summons blade reinforcements worth 40% of caller cost.
## undead: rebirth once (night 50% HP / day 25%, 1.5s animation,
##   untargetable); lich grants a second rebirth to an undead ally
##   that already spent its own (never to one holding rebirth).
## vampire: 20% lifesteal, daylight drain 0.5% max HP/s, blood
##   domain (king skill) doubles team lifesteal for 10s (provisional
##   duration - planning doc says only "a period of time").
## demon: hellfire ground on every hit, 3s, radius 70px (=70/64
##   cells), burn 20% atk/s, same spot refreshes to the highest,
##   at most 12 grounds, oldest extinguished first.
## mech: overload HP<50% once, atk/attack-speed/move +40% for 6s.
## elf: moon shield absorbs 20% max HP (30% at night), once;
##   thorn_guard exception: no shield, thorn reflect instead
##   (20% of melee damage taken, provisional - amount unspecified).
## void: rift HP<30% once, 3s invulnerable/untargetable, heal 20%
##   max HP on exit, at most 2 simultaneous per team; star mark
##   stacks on hit, 5th stack explodes for 120% atk, 8s expiry.
## lava: armor -15% damage, melee attackers take 20% reflect,
##   burn aura 15% atk/s to enemies within 1.2 cells (provisional
##   radius for "close range").
## slime: small slime splits below 50% HP into a full copy occupying
##   a cell (copies cannot split), mucus slow -30% move/attack 2s on
##   hit; slime king every 15s spends 10% max HP to summon a squad
##   of 5 small slimes (they can split), king itself never splits.
## Boss transform (6): ancient dragon, abyss lord, lava overlord,
## mech colossus, demon king, void sovereign - 2s invulnerable,
## HP kept, atk +20% (provisional, SDD §17).

const Combat = preload("res://scripts/combat.gd")
const Summon = preload("res://scripts/summon.gd")

const ROAR_RADIUS := 2.0
const ROAR_STUN_SECONDS := 1.0
const BUBBLE_LAYERS := 3
const BUBBLE_REGEN_SECONDS := 25.0
const HORN_COST_RATIO := 0.40
const TRANSFORM_SECONDS := 2.0
const TRANSFORM_ATK_MULT := 1.20  # provisional (SDD §17)
const TRANSFORM_MONSTERS: Array = ["ancient_dragon", "abyss_lord",
	"lava_overlord", "mech_colossus", "demon_king", "void_sovereign"]

const REBIRTH_NIGHT_RATIO := 0.50
const REBIRTH_DAY_RATIO := 0.25
const REBIRTH_SECONDS := 1.5
const LIFESTEAL_RATE := 0.20
const DAYLIGHT_DRAIN_PER_SEC := 0.005  # of max HP
const BLOOD_DOMAIN_SECONDS := 10.0  # provisional duration
const HELLFIRE_SECONDS := 3.0
const HELLFIRE_RADIUS := 70.0 / 64.0  # 70px at 64px per cell
const HELLFIRE_DPS_RATIO := 0.20  # of attacker atk per second
const HELLFIRE_MAX_GROUNDS := 12
const OVERLOAD_BONUS := 0.40
const OVERLOAD_SECONDS := 6.0
const MOON_SHIELD_RATIO := 0.20
const MOON_SHIELD_NIGHT_RATIO := 0.30
const THORN_REFLECT_RATIO := 0.20  # provisional amount
const RIFT_SECONDS := 3.0
const RIFT_HEAL_RATIO := 0.20
const RIFT_MAX_SIMULTANEOUS := 2
const STAR_MARK_MAX := 5
const STAR_BURST_RATIO := 1.20  # of attacker atk
const STAR_MARK_EXPIRY := 8.0
const LAVA_ARMOR_REDUCTION := 0.15
const LAVA_REFLECT_RATIO := 0.20
const LAVA_AURA_DPS_RATIO := 0.15  # of atk per second
const LAVA_AURA_RADIUS := 1.2  # cells, provisional "close range"
const SLIME_SLOW_SECONDS := 2.0
const SLIME_KING_SUMMON_SECONDS := 15.0
const SLIME_KING_SUMMON_COUNT := 5
const SLIME_KING_HP_COST_RATIO := 0.10  # of max HP

static func init_state(unit: Dictionary, _now: float,
		is_night: bool = false) -> void:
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
	# Batch D families.
	var family := str(unit.get("family", ""))
	unit["is_night"] = is_night
	unit["untargetable"] = false
	unit["rebirth_available"] = family == "undead"
	unit["rebirth_used"] = false
	unit["rebirth_granted"] = false
	unit["rebirthing_until"] = -1.0
	unit["blood_domain_until"] = -1.0
	unit["overload_used"] = false
	unit["overload_until"] = -1.0
	unit["moon_shield"] = 0.0
	if family == "elf" and str(unit.get("monster_id", "")) != "thorn_guard":
		var ratio := MOON_SHIELD_NIGHT_RATIO if is_night \
			else MOON_SHIELD_RATIO
		unit["moon_shield"] = float(unit.get("max_hp", 0.0)) * ratio
	unit["rift_used"] = false
	unit["rift_until"] = -1.0
	unit["rift_heal_pending"] = false
	unit["star_marks"] = 0
	unit["star_mark_expires_at"] = -1.0
	unit["star_mark_atk"] = 0.0
	unit["split_used"] = false
	unit["can_split"] = str(unit.get("monster_id", "")) == "small_slime"
	unit["king_summon_at"] = SLIME_KING_SUMMON_SECONDS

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

## Invulnerable windows: transform / rift / rebirth animation.
static func is_invulnerable(unit: Dictionary, now: float) -> bool:
	return now < float(unit.get("transform_until", -1.0)) \
		or now < float(unit.get("rift_until", -1.0)) \
		or now < float(unit.get("rebirthing_until", -1.0))

## Cannot act during transform / rift / rebirth animation.
static func cannot_act(unit: Dictionary, now: float) -> bool:
	return is_invulnerable(unit, now)

## Apply family defenses to incoming damage; returns actual damage.
## Order: invulnerable -> bubble shield (per hit) -> moon shield
## pool -> dragon scale / lava armor -> self-shield buff reduction.
static func apply_incoming(unit: Dictionary, raw_damage: float,
		now: float) -> float:
	if raw_damage <= 0.0:
		return 0.0
	if is_invulnerable(unit, now):
		return 0.0
	if int(unit.get("bubble_layers", 0)) > 0:
		unit["bubble_layers"] = int(unit["bubble_layers"]) - 1
		if int(unit["bubble_layers"]) == 0:
			unit["bubble_ready_at"] = now + BUBBLE_REGEN_SECONDS
		return 0.0
	var dmg := raw_damage
	var shield := float(unit.get("moon_shield", 0.0))
	if shield > 0.0:
		var absorbed := minf(shield, dmg)
		unit["moon_shield"] = shield - absorbed
		dmg -= absorbed
		if dmg <= 0.0:
			return 0.0
	if str(unit.get("family", "")) == "dragon":
		dmg *= 1.0 - dragon_scale_reduction(_hp_ratio(unit))
	elif str(unit.get("family", "")) == "lava":
		dmg *= 1.0 - LAVA_ARMOR_REDUCTION
	if now < float(unit.get("shield_reduction_until", -1.0)):
		dmg *= 1.0 - float(unit.get("shield_reduction", 0.0))
	return dmg

## Reflect damage back to a melee attacker (lava armor / thorn
## guard). Ranged attackers (range > 1) take no reflect.
static func reflect_amount(defender: Dictionary, actual_damage: float,
		attacker: Dictionary) -> float:
	if actual_damage <= 0.0 or attacker.is_empty():
		return 0.0
	if float(attacker.get("range", 1.0)) > 1.01:
		return 0.0
	if str(defender.get("family", "")) == "lava":
		return actual_damage * LAVA_REFLECT_RATIO
	if str(defender.get("monster_id", "")) == "thorn_guard":
		return actual_damage * THORN_REFLECT_RATIO
	return 0.0

## Time-based family state: bubble regen, transform completion,
## rift exit heal, rebirth/rift untargetable expiry, mark expiry.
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
	if bool(unit.get("rift_heal_pending", false)) \
			and now >= float(unit.get("rift_until", -1.0)):
		unit["rift_heal_pending"] = false
		unit["hp"] = minf(float(unit["max_hp"]), float(unit["hp"]) \
			+ float(unit["max_hp"]) * RIFT_HEAL_RATIO)
	if bool(unit.get("untargetable", false)) \
			and now >= float(unit.get("rift_until", -1.0)) \
			and now >= float(unit.get("rebirthing_until", -1.0)):
		unit["untargetable"] = false
	if int(unit.get("star_marks", 0)) > 0 \
			and now >= float(unit.get("star_mark_expires_at", -1.0)):
		unit["star_marks"] = 0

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

# ---------- undead rebirth ----------
## Death interception: consumes own rebirth first, then a granted
## one. HP is restored immediately but the 1.5s animation keeps the
## squad invulnerable, untargetable and unable to act; its cell
## stays occupied (board squad never dies).
static func try_rebirth(unit: Dictionary, now: float,
		is_night: bool) -> bool:
	if str(unit.get("family", "")) != "undead":
		return false
	if bool(unit.get("rebirth_available", false)):
		unit["rebirth_available"] = false
		unit["rebirth_used"] = true
	elif bool(unit.get("rebirth_granted", false)):
		unit["rebirth_granted"] = false
	else:
		return false
	var ratio := REBIRTH_NIGHT_RATIO if is_night else REBIRTH_DAY_RATIO
	unit["hp"] = float(unit["max_hp"]) * ratio
	unit["alive"] = true
	unit["rebirthing_until"] = now + REBIRTH_SECONDS
	unit["untargetable"] = true
	return true

## Lich grant validation: undead ally that already spent its own
## rebirth and does not currently hold a granted one.
static func can_grant_rebirth(target: Dictionary) -> bool:
	return str(target.get("family", "")) == "undead" \
		and bool(target["alive"]) \
		and bool(target.get("rebirth_used", false)) \
		and not bool(target.get("rebirth_available", false)) \
		and not bool(target.get("rebirth_granted", false))

static func grant_rebirth(target: Dictionary) -> bool:
	if not can_grant_rebirth(target):
		return false
	target["rebirth_granted"] = true
	return true

# ---------- vampire ----------
static func lifesteal_rate(unit: Dictionary, now: float) -> float:
	if str(unit.get("family", "")) != "vampire":
		return 0.0
	var rate := LIFESTEAL_RATE
	if now < float(unit.get("blood_domain_until", -1.0)):
		rate *= 2.0
	return rate

static func daylight_drain_per_sec(unit: Dictionary,
		is_night: bool) -> float:
	if str(unit.get("family", "")) != "vampire" or is_night:
		return 0.0
	return float(unit["max_hp"]) * DAYLIGHT_DRAIN_PER_SEC

# ---------- demon hellfire ----------
## Insert/refresh a burning ground. Same spot (within half a cell,
## same side) does not stack: keeps the highest dps, refreshes 3s.
## Beyond 12 grounds the oldest is extinguished.
static func hellfire_upsert(grounds: Array, pos: Vector2, side: int,
		dps: float, now: float) -> void:
	for g in grounds:
		if int(g["side"]) == side \
				and (g["pos"] as Vector2).distance_to(pos) <= 0.5:
			g["dps"] = maxf(float(g["dps"]), dps)
			g["expires_at"] = now + HELLFIRE_SECONDS
			return
	grounds.append({"pos": pos, "side": side, "dps": dps,
		"expires_at": now + HELLFIRE_SECONDS, "created_at": now})
	while grounds.size() > HELLFIRE_MAX_GROUNDS:
		grounds.pop_front()

## Burn dps a unit standing in grounds takes: overlapping grounds
## do not stack, only the highest counts.
static func hellfire_dps_at(grounds: Array, unit: Dictionary,
		now: float) -> float:
	var best := 0.0
	for g in grounds:
		if int(g["side"]) == int(unit["side"]):
			continue
		if now >= float(g["expires_at"]):
			continue
		if (g["pos"] as Vector2).distance_to(unit["pos"]) \
				<= HELLFIRE_RADIUS:
			best = maxf(best, float(g["dps"]))
	return best

# ---------- mech overload ----------
static func overload_if_needed(unit: Dictionary, now: float) -> bool:
	if str(unit.get("family", "")) != "mech":
		return false
	if bool(unit.get("overload_used", false)) or not unit["alive"]:
		return false
	if _hp_ratio(unit) >= 0.50:
		return false
	unit["overload_used"] = true
	unit["overload_until"] = now + OVERLOAD_SECONDS
	return true

static func overload_active(unit: Dictionary, now: float) -> bool:
	return now < float(unit.get("overload_until", -1.0))

# ---------- void rift + star mark ----------
## Rift: HP < 30%, once, at most 2 simultaneous per team (a third
## waits until a slot frees instead of wasting the trigger).
static func rift_if_needed(unit: Dictionary, units: Array,
		now: float) -> bool:
	if str(unit.get("family", "")) != "void":
		return false
	if bool(unit.get("rift_used", false)) or not unit["alive"]:
		return false
	if _hp_ratio(unit) >= 0.30:
		return false
	var active := 0
	for u in units:
		if u["alive"] and int(u["side"]) == int(unit["side"]) \
				and now < float(u.get("rift_until", -1.0)):
			active += 1
	if active >= RIFT_MAX_SIMULTANEOUS:
		return false
	unit["rift_used"] = true
	unit["rift_until"] = now + RIFT_SECONDS
	unit["rift_heal_pending"] = true
	unit["untargetable"] = true
	return true

## Add one star mark; returns true when the 5th stack explodes
## (marks clear). Marks are shared across void attackers and expire
## 8s after the last stack.
static func add_star_mark(defender: Dictionary, attacker_atk: float,
		now: float) -> bool:
	defender["star_marks"] = int(defender.get("star_marks", 0)) + 1
	defender["star_mark_atk"] = attacker_atk
	defender["star_mark_expires_at"] = now + STAR_MARK_EXPIRY
	if int(defender["star_marks"]) >= STAR_MARK_MAX:
		defender["star_marks"] = 0
		return true
	return false

# ---------- lava aura / slime ----------
static func lava_aura_dps(unit: Dictionary) -> float:
	if str(unit.get("family", "")) != "lava":
		return 0.0
	return float(unit["atk"]) * LAVA_AURA_DPS_RATIO

static func split_ready(unit: Dictionary) -> bool:
	return bool(unit.get("can_split", false)) \
		and not bool(unit.get("split_used", false)) \
		and bool(unit["alive"]) and _hp_ratio(unit) < 0.50
