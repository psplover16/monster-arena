extends RefCounted
## Batch A art integration (SDD §1.3/§11): monster id -> idle sprite strip.
## Strips live in assets/sprites/<monster_id>.png, imported from skill_show
## Demo 3 families by scripts/import_sprites.py. Each strip is a horizontal
## row of square FRAME_PX frames facing right; the right team is drawn
## flipped. Missing art returns null so callers fall back to the family
## colour circle.

const SPRITE_DIR := "res://assets/sprites/"
const FRAME_PX := 128
const FPS := 8.0  # idle animation speed

## All 33 Demo monsters (dragon / deepsea / goblin, 11 each).
const MONSTER_IDS := [
	"young_dragon", "dragon_scout", "lava_lizard", "wyvern_bat",
	"dragon_lancer", "dragon_mage", "dragon_guard", "wyvern",
	"adult_dragon", "dragon_knight", "ancient_dragon",
	"murloc", "jellyfish", "hermit_crab", "sea_snake", "murloc_hunter",
	"sea_witch", "giant_crab", "electric_eel", "orca_warrior",
	"kraken_young", "abyss_lord",
	"goblin_spearman", "goblin_slinger", "goblin_thief",
	"goblin_blowgunner", "goblin_blade", "goblin_shield",
	"goblin_wolf_rider", "goblin_shaman", "goblin_berserker",
	"goblin_assassin", "goblin_warlord",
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
