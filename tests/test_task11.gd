extends RefCounted
## Task 11 town screen logic (SDD §12): 3 zones, facilities, top bar,
## sleep advances day+weather, locked facility hint, weather particles.
const Flow = preload("res://scripts/game_flow.gd")
const SaveGame = preload("res://scripts/save_game.gd")

func run(h) -> void:
	var zones := Flow.town_zones()
	h.eq(zones.size(), 3, "T11 three zones")
	h.check(zones.has("賭博區") and zones.has("生活區") and zones.has("打工區"),
		"T11 zone names")
	var fac := Flow.facilities_in("賭博區")
	h.check(fac.any(func(f): return f["id"] == "arena" and f["open"]),
		"T11 arena open in gambling zone")
	# Batch E opens barracks (life) + recruit (work) + banker hall;
	# bank/temple/shop/farm/fishing/mine stay locked until Batch F.
	h.check(Flow.facilities_in("生活區").any(
		func(f): return f["id"] == "barracks" and f["open"]),
		"T11 barracks open (Batch E)")
	h.check(Flow.facilities_in("打工區").any(
		func(f): return f["id"] == "recruit" and f["open"]),
		"T11 recruit market open (Batch E)")
	h.check(fac.any(func(f): return f["id"] == "banker_hall" and f["open"]),
		"T11 banker hall open (Batch E)")
	h.check(str(Flow.facility_tap("farm")["hint"]).contains("未開放"),
		"T11 locked facility hint no crash")
	h.eq(Flow.facility_tap("arena")["action"], "open_arena", "T11 arena shortcut")
	# Top bar reflects gold immediately, action points shown 7 not consumed
	var state := SaveGame.default_state()
	var bar := Flow.top_bar_model(state)
	h.eq(bar["gold"], 1000, "T11 top bar gold 1000")
	h.eq(bar["action_points"], 7, "T11 action points shown 7 segment1")
	state["gold"] = 1234
	h.eq(Flow.top_bar_model(state)["gold"], 1234, "T11 top bar gold updates")
	h.check(str(bar["title"]).contains("閒家") or str(bar["title"]).contains("乞丐"),
		"T11 identity title shown")
	# Sleep: day+1, weather rerolled from seed, AP untouched
	var slept := Flow.sleep(state)
	h.eq(slept["day"], int(state["day"]) + 1, "T11 sleep day+1")
	h.check(["sunny","rain","fog","thunderstorm","wind"].has(slept["weather"]),
		"T11 sleep weather rerolled valid")
	h.eq(slept["action_points"], 7, "T11 sleep AP not consumed segment1")
	# Weather particle kind per weather, no snow
	h.eq(Flow.particle_kind("rain"), "rain", "T11 rain particles")
	h.eq(Flow.particle_kind("fog"), "fog", "T11 fog particles")
	h.eq(Flow.particle_kind("thunderstorm"), "lightning", "T11 thunder particles")
	h.eq(Flow.particle_kind("wind"), "leaves", "T11 wind particles")
	h.eq(Flow.particle_kind("sunny"), "dust", "T11 sunny particles")
