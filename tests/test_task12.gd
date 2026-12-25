extends RefCounted
## Task 12 save system (SDD §13): roundtrip, corrupt, version migration,
## atomic tmp+rename.
const SaveGame = preload("res://scripts/save_game.gd")
const PATH := "user://test_save_task12.json"

func run(h) -> void:
	var state := SaveGame.default_state()
	h.eq(state["gold"], 1000, "T12 default gold 1000")
	h.eq(state["version"], SaveGame.SAVE_VERSION, "T12 default version")
	state["gold"] = 777
	state["inventory"] = [{"type": "card", "grade": "mid"}]
	var saved := SaveGame.save_to(PATH, state)
	h.check(saved["ok"], "T12 save ok")
	h.check(not FileAccess.file_exists(PATH + ".tmp"), "T12 tmp renamed away")
	state["gold"] = 1
	var loaded := SaveGame.load_from(PATH)
	h.check(loaded["ok"], "T12 load ok")
	h.eq(loaded["state"]["gold"], 777, "T12 gold restored")
	h.eq(loaded["state"]["inventory"].size(), 1, "T12 inventory restored")
	# Corrupt (truncated) -> no crash, error + fresh state offered
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	f.store_string("{\"version\":1,\"gold\":")
	f.close()
	var bad := SaveGame.load_from(PATH)
	h.check(not bad["ok"], "T12 corrupt load not ok")
	h.check(bad.has("state") and bad["state"]["gold"] == 1000,
		"T12 corrupt offers fresh state")
	# Missing file -> fresh
	DirAccess.remove_absolute(PATH)
	var missing := SaveGame.load_from(PATH)
	h.check(not missing["ok"] and missing["state"]["gold"] == 1000,
		"T12 missing offers fresh")
	# Old version v0 migrates
	var f2 := FileAccess.open(PATH, FileAccess.WRITE)
	f2.store_string(JSON.stringify({"version": 0, "gold": 555, "day": 3}))
	f2.close()
	var mig := SaveGame.load_from(PATH)
	h.check(mig["ok"] and mig["migrated"], "T12 v0 migrated")
	h.eq(mig["state"]["gold"], 555, "T12 migration keeps gold")
	h.eq(mig["state"]["version"], SaveGame.SAVE_VERSION, "T12 migration bumps version")
	h.check(mig["state"].has("inventory"), "T12 migration adds inventory")
	# Future version -> explicit error, fresh offered
	var f3 := FileAccess.open(PATH, FileAccess.WRITE)
	f3.store_string(JSON.stringify({"version": 999, "gold": 5}))
	f3.close()
	var future := SaveGame.load_from(PATH)
	h.check(not future["ok"], "T12 future version rejected")
	DirAccess.remove_absolute(PATH)
