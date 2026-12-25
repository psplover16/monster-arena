extends RefCounted
## Batch A/D art integration (SDD §1.3/§11): monster id -> idle sprite
## strip. Strips live in assets/sprites/<monster_id>.png, imported from
## skill_show all 11 families by scripts/import_sprites.py (slime drawn
## programmatically, matching skill_show's SlimeArt). Each strip is a
## horizontal
## row of square FRAME_PX frames facing right; the right team is drawn
## flipped. Missing art returns null so callers fall back to the family
## colour circle.

const SPRITE_DIR := "res://assets/sprites/"
const FRAME_PX := 128
const FPS := 8.0  # idle animation speed

## All 112 monsters (11 families, Batch D).
const MONSTER_IDS := [
	"young_dragon", "dragon_scout", "lava_lizard", "wyvern_bat",
	"dragon_lancer", "dragon_mage", "dragon_guard", "wyvern",
	"adult_dragon", "dragon_knight", "ancient_dragon", "murloc",
	"jellyfish", "hermit_crab", "sea_snake", "murloc_hunter",
	"sea_witch", "giant_crab", "electric_eel", "orca_warrior",
	"kraken_young", "abyss_lord", "goblin_spearman", "goblin_slinger",
	"goblin_thief", "goblin_blowgunner", "goblin_blade", "goblin_shield",
	"goblin_wolf_rider", "goblin_shaman", "goblin_berserker", "goblin_assassin",
	"goblin_warlord", "ghost", "skeleton_archer", "zombie",
	"ghoul", "skeleton_swordsman", "necromancer", "undead_knight",
	"wraith", "bone_colossus", "death_knight", "lich",
	"blood_servant", "vampire_bat", "newborn_vampire", "blood_leech",
	"blood_knight", "night_hunter", "blood_mage", "blood_priest",
	"countess", "blood_beast", "vampire_king", "imp",
	"demon_archer", "hellhound", "demon_warlock", "demon_sniper",
	"demon_priest", "succubus", "demon_cannoneer", "heavy_knight",
	"abyss_general", "demon_king", "bomber_wheel", "patrol_bot",
	"shocker_bot", "repair_bot", "hover_turret", "magnet_bot",
	"hammer_bot", "missile_bot", "titan_mech", "annihilator",
	"mech_colossus", "elf_scout", "shadow_assassin", "vine_demon",
	"night_owl", "elf_swordsman", "moon_priest", "thorn_guard",
	"shadow_dancer", "elf_ranger", "nightmare_knight", "elf_queen",
	"lava_worm", "fire_elemental", "ash_imp", "lava_bat",
	"lava_guardian", "pyromancer", "lava_archer", "obsidian_knight",
	"lava_giant", "flame_general", "lava_overlord", "void_larva",
	"beholder", "shadow_bug", "void_jellyfish", "void_walker",
	"star_priest", "void_guardian", "rift_archer", "void_devourer",
	"dark_star_knight", "void_sovereign", "small_slime", "slime_king",
]

static var _cache: Dictionary = {}


static func sprite_path(monster_id: String) -> String:
	return SPRITE_DIR + monster_id + ".png"


static func has_sprite(monster_id: String) -> bool:
	return MONSTER_IDS.has(monster_id) \
		and ResourceLoader.exists(sprite_path(monster_id))


## Loaded strip texture, or null when the monster has no art (fallback).
static func texture_for(monster_id: String) -> Texture2D:
	if _cache.has(monster_id):
		return _cache[monster_id]
	var tex: Texture2D = null
	if has_sprite(monster_id):
		tex = load(sprite_path(monster_id)) as Texture2D
	_cache[monster_id] = tex
	return tex


static func frame_count(tex: Texture2D) -> int:
	if tex == null:
		return 0
	return maxi(1, tex.get_width() / FRAME_PX)


## Source rect of the idle frame to show at `time` seconds. `phase` (any
## per-unit number) desynchronises units so squads do not bob in unison.
static func frame_rect(tex: Texture2D, time: float, phase: int = 0) -> Rect2:
	var count := frame_count(tex)
	if count == 0:
		return Rect2()
	var idx := (int(time * FPS) + phase) % count
	if idx < 0:
		idx += count
	return Rect2(idx * FRAME_PX, 0, FRAME_PX, FRAME_PX)
