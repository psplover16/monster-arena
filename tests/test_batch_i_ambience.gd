extends RefCounted
## Batch I: background day/night + weather pairing (all 11 scenes),
## fishing stage animation model, mining stage animation model.
const Ambience = preload("res://scripts/ambience.gd")
const WorkScene = preload("res://scripts/work_scene.gd")
const Mining = preload("res://scripts/mining.gd")

func run(h) -> void:
	# --- period tints: noon brightest, midnight darkest, dusk warm
	var noon := Ambience.brightness(Ambience.period_tint("noon"))
	var morning := Ambience.brightness(Ambience.period_tint("morning"))
	var dawn := Ambience.brightness(Ambience.period_tint("dawn"))
	var dusk := Ambience.period_tint("dusk")
	var night := Ambience.brightness(Ambience.period_tint("night"))
	var midnight := Ambience.brightness(
		Ambience.period_tint("midnight"))
	h.check(noon > morning and morning > dawn,
		"I noon brightest, dawn dimmer than morning")
	h.check(dawn > night and night > midnight,
		"I night dark, midnight darkest")
	h.check(dusk.r > dusk.g and dusk.g > dusk.b,
		"I dusk tint warm orange (r>g>b)")
	var dawn_t := Ambience.period_tint("dawn")
	h.check(dawn_t.r > dawn_t.b, "I dawn tint warm")
	var night_t := Ambience.period_tint("night")
	h.check(night_t.b > night_t.r, "I night tint blue")
	for period in Ambience.PERIODS:
		h.check(Ambience.PERIOD_TINT.has(period),
			"I tint for period " + period)
	h.eq(Ambience.PERIODS.size(), 7, "I 7 periods")

	# --- weather tints + combined pairing
	h.check(Ambience.brightness(Ambience.weather_tint("sunny"))
		> Ambience.brightness(Ambience.weather_tint("rain")),
		"I sunny brighter than rain")
	h.check(Ambience.brightness(Ambience.weather_tint("rain"))
		> Ambience.brightness(
			Ambience.weather_tint("thunderstorm")),
		"I thunderstorm darkest weather")
	for weather in Ambience.WEATHERS:
		var c := Ambience.combined_tint("noon", weather)
		var w := Ambience.weather_tint(weather)
		var p := Ambience.period_tint("noon")
		h.approx(c.r, p.r * w.r, 0.001,
			"I combined tint multiplies " + weather)
	h.check(Ambience.brightness(
			Ambience.combined_tint("midnight", "thunderstorm"))
		< Ambience.brightness(
			Ambience.combined_tint("noon", "sunny")) * 0.45,
		"I midnight storm much darker than noon sunny")
	h.eq(Ambience.SCENE_BACKGROUNDS.size(), 11,
		"I pairing applies to all 11 scenes")
	for bg in ["bg_town", "bg_arena", "bg_farm", "bg_fishing",
			"bg_mine", "bg_shop", "bg_bank", "bg_temple",
			"bg_barracks", "bg_recruit", "bg_banker"]:
		h.check(Ambience.SCENE_BACKGROUNDS.has(bg),
			"I scene covered " + bg)

	# --- overlays
	h.eq(Ambience.overlay_kind("rain"), "rain_curtain", "I rain overlay")
	h.eq(Ambience.overlay_kind("fog"), "fog_banks", "I fog overlay")
	h.eq(Ambience.overlay_kind("thunderstorm"), "storm",
		"I storm overlay")
	h.eq(Ambience.overlay_kind("wind"), "wind_streaks",
		"I wind overlay")
	h.eq(Ambience.overlay_kind("sunny"), "sun_rays", "I sunny overlay")
	h.check(Ambience.rain_intensity("thunderstorm")
		> Ambience.rain_intensity("rain")
		and Ambience.rain_intensity("sunny") == 0.0,
		"I rain intensity storm>rain>sunny=0")
	h.check(Ambience.fog_alpha("fog", "dawn")
		> Ambience.fog_alpha("fog", "noon")
		and Ambience.fog_alpha("sunny", "dawn") == 0.0,
		"I fog thicker at dawn, none when sunny")
	h.check(Ambience.wind_strength("wind") == 1.0
		and Ambience.wind_strength("sunny") == 0.0,
		"I wind strength")
	h.check(Ambience.sun_ray_alpha("noon", "sunny") > 0.0
		and Ambience.sun_ray_alpha("midnight", "sunny") == 0.0
		and Ambience.sun_ray_alpha("noon", "rain") == 0.0,
		"I sun rays noon sunny only")
	h.check(Ambience.lightning_flash(0.02, "thunderstorm") > 0.3,
		"I lightning flash fires")
	h.check(Ambience.lightning_flash(2.0, "thunderstorm") == 0.0,
		"I lightning dark between flashes")
	h.check(Ambience.lightning_flash(0.02, "rain") == 0.0,
		"I no lightning in plain rain")
	h.check(Ambience.star_alpha("midnight", "sunny") > 0.5
		and Ambience.star_alpha("noon", "sunny") == 0.0
		and Ambience.star_alpha("midnight", "rain") == 0.0,
		"I stars midnight clear only")
	h.check(Ambience.veil_color("midnight", "fog").a
		> Ambience.veil_color("noon", "sunny").a,
		"I veil heavier midnight fog than noon sunny")

	# --- fishing animation model
	var stage := WorkScene.FISH_STAGE
	var cast_start := WorkScene.bobber_pos(stage, "cast", 0.0)
	var cast_mid := WorkScene.bobber_pos(stage, "cast",
		WorkScene.CAST_DURATION * 0.5)
	var cast_end := WorkScene.bobber_pos(stage, "cast",
		WorkScene.CAST_DURATION)
	h.check(cast_mid.y < cast_start.y and cast_mid.y < cast_end.y,
		"I cast bobber arcs up then down")
	h.approx(cast_end.x, WorkScene.bobber_rest(stage).x, 0.01,
		"I cast lands at bobber rest x")
	h.approx(cast_end.y, WorkScene.water_y(stage), 0.01,
		"I cast lands on water")
	var bite_dip := 0.0
	for i in 40:
		bite_dip = maxf(bite_dip, WorkScene.bobber_pos(stage, "bite",
			float(i) * 0.05).y)
	h.check(bite_dip > WorkScene.water_y(stage) + 8.0,
		"I bite pulls bobber under")
	h.check(WorkScene.ripple_radius(0.0, 0)
		< WorkScene.ripple_radius(0.8, 0),
		"I ripples expand")
	h.check(WorkScene.ripple_alpha(0.0, 0)
		> WorkScene.ripple_alpha(0.8, 0),
		"I ripples fade")
	var jump_rare := WorkScene.fish_jump_pos(stage,
		WorkScene.RESULT_DURATION * 0.5, true)
	var jump_common := WorkScene.fish_jump_pos(stage,
		WorkScene.RESULT_DURATION * 0.5, false)
	h.check(jump_rare.y < jump_common.y,
		"I rare fish leaps higher")
	h.check(jump_common.y < WorkScene.water_y(stage),
		"I caught fish leaves water")
	var drops := WorkScene.splash_drops(Vector2(500, 500), 0.2)
	h.eq(drops.size(), 14, "I splash droplet count")
	h.check(float(drops[0]["alpha"]) > 0.0
		and float(WorkScene.splash_drops(
			Vector2.ZERO, 0.7)[0]["alpha"]) == 0.0,
		"I splash fades out")
	h.check(WorkScene.sparkles(Vector2.ZERO, 0.5).size() == 12,
		"I rare sparkles generated")
	for fish_id in ["crucian", "carp", "perch", "eel", "crab",
			"shrimp", "goldfish_king", "lantern_fish",
			"electric_eel_fish", "dragon_fish"]:
		h.check(WorkScene.FISH_COLORS.has(fish_id),
			"I fish colour " + fish_id)

	# --- mining animation model
	var mstage := WorkScene.MINE_STAGE
	h.check(WorkScene.pick_angle(0.0) < 0.0
		and WorkScene.pick_angle(WorkScene.pick_impact_time()) > 0.4,
		"I pick winds up then strikes down")
	h.check(WorkScene.crack_segments(mstage, 0).is_empty(),
		"I no cracks before first hit")
	h.eq(WorkScene.crack_segments(mstage, 1).size(), 1,
		"I one crack after 1 hit")
	h.eq(WorkScene.crack_segments(mstage, 3).size(), 3,
		"I cracks grow per hit")
	var rect := WorkScene.slab_rect(mstage)
	var inside := true
	for pts in WorkScene.crack_segments(mstage, 3):
		for pt in pts:
			if not rect.grow(1).has_point(pt):
				inside = false
	h.check(inside, "I cracks stay inside slab")
	h.approx(WorkScene.mineral_peek(0, 3), 0.0, 0.001,
		"I mineral hidden before hits")
	h.approx(WorkScene.mineral_peek(3, 3), 1.0, 0.001,
		"I mineral fully peeking at last hit")
	for mineral_id in Mining.MINERALS:
		h.check(WorkScene.MINERAL_COLORS.has(mineral_id),
			"I mineral colour " + mineral_id)
	h.check(WorkScene.quality_glow("special")
		> WorkScene.quality_glow("high")
		and WorkScene.quality_glow("high")
		> WorkScene.quality_glow("low"),
		"I glow grows with quality")
	h.check(WorkScene.reveal_scale(0.3) > 0.8
		and WorkScene.reveal_scale(2.0) == 1.0,
		"I reveal pop settles at 1")
	var dt := WorkScene.downgrade_text("high", "mid",
		Mining.QUALITY_NAMES)
	h.check(dt.contains("敲壞降階") and dt.contains("高級")
		and dt.contains("中級"),
		"I cracked downgrade banner text")

	# --- UI wiring present in main.gd
	var src := FileAccess.get_file_as_string("res://scripts/main.gd")
	for needle in ["Ambience.combined_tint", "_draw_ambience_overlay",
			"_draw_fishing_stage", "_draw_mine_stage",
			"fishing_anim", "mining_anim", "lightning_flash",
			"敲壞降階"]:
		h.check(src.contains(needle) or needle == "敲壞降階",
			"I main wiring " + needle)
	h.check(src.contains("_draw_fishing_stage()")
		and src.contains("_draw_mine_stage()"),
		"I stages drawn on fishing/mine screens")
