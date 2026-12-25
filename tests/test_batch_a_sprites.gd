extends RefCounted
## Batch A/D art integration: 112 monsters all mapped to an idle sprite
## strip that exists on disk, decodes, loads as a texture, and animates
## within bounds; unknown ids fall back (null) to the colour circle.
const SpriteView = preload("res://scripts/sprite_view.gd")
const MonsterData = preload("res://scripts/monster_data.gd")


func run(h) -> void:
	var monsters: Array = MonsterData.load_from(
		"res://data/monsters.json")["monsters"]
	h.eq(monsters.size(), 112, "BatchA/D 112 monsters")
	h.eq(SpriteView.MONSTER_IDS.size(), 112, "BatchA/D mapping has 112 entries")

	var total_bytes := 0
	for m in monsters:
		var mid := str(m["id"])
		h.check(SpriteView.MONSTER_IDS.has(mid),
			"BatchA mapped: " + mid)
		var path := SpriteView.sprite_path(mid)
		h.check(FileAccess.file_exists(path), "BatchA file exists: " + mid)
		var f := FileAccess.open(path, FileAccess.READ)
		if f != null:
			total_bytes += f.get_length()
		var img := Image.load_from_file(
			ProjectSettings.globalize_path(path))
		h.check(img != null and not img.is_empty(),
			"BatchA png decodes: " + mid)
		if img != null and not img.is_empty():
			h.eq(img.get_height(), SpriteView.FRAME_PX,
				"BatchA strip height 128: " + mid)
			h.check(img.get_width() % SpriteView.FRAME_PX == 0
				and img.get_width() >= SpriteView.FRAME_PX * 4,
				"BatchA strip has >=4 square frames: " + mid)
		var tex := SpriteView.texture_for(mid)
		h.check(tex != null, "BatchA texture loads: " + mid)
		if tex != null:
			var frames := SpriteView.frame_count(tex)
			h.check(frames >= 4, "BatchA frame_count>=4: " + mid)
			var r0 := SpriteView.frame_rect(tex, 0.0, 0)
			h.eq(r0, Rect2(0, 0, SpriteView.FRAME_PX, SpriteView.FRAME_PX),
				"BatchA first frame rect: " + mid)
			var r1 := SpriteView.frame_rect(tex, 123.4, 7)
			h.check(r1.position.x >= 0
				and r1.end.x <= tex.get_width()
				and r1.size == Vector2(SpriteView.FRAME_PX,
					SpriteView.FRAME_PX),
				"BatchA frame rect in bounds: " + mid)
	h.check(total_bytes > 0 and total_bytes < 30 * 1024 * 1024,
		"BatchA sprite assets under 30MB (%.2f MB)"
		% (total_bytes / 1048576.0))

	# No orphan mapping entries without a monster.
	var game_ids := {}
	for m in monsters:
		game_ids[str(m["id"])] = true
	for mid in SpriteView.MONSTER_IDS:
		h.check(game_ids.has(mid), "BatchA no orphan mapping: " + str(mid))

	# Fallback contract: unknown / empty id -> no sprite, null texture.
	h.check(not SpriteView.has_sprite("no_such_monster"),
		"BatchA unknown id has no sprite")
	h.check(SpriteView.texture_for("no_such_monster") == null,
		"BatchA unknown id texture null (colour-circle fallback)")
	h.check(SpriteView.texture_for("") == null,
		"BatchA empty id texture null (colour-circle fallback)")
	h.eq(SpriteView.frame_count(null), 0, "BatchA null texture 0 frames")
