extends RefCounted
## Local save (SDD §13): versioned JSON, atomic tmp+rename write,
## corrupt/future saves never crash - fresh state is offered.
const SAVE_VERSION := 1
const DEFAULT_PATH := "user://monster_arena_save.json"

static func default_state() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"gold": 1000,
		"total_assets": 1000,
		"day": 1,
		"day_seed": 20261225,
		"weather": "sunny",
		"period": "dawn",
		"action_points": 7,
		"tutorial_done": false,
		"demo_mode": true,
		"inventory": [],
		"army": [],
		"formation": [],
		"unlocked": {},
		"free_ticket": {},
		"banker_history": [],
		"recruit_pressure": {},
		"recruit_refused": [],
		"next_uid": 1,
		"own_match_id": "",
		"action_day": 1,
		"farm": {},
		"fishing": {},
		"mining": {},
		"shop": {},
		"bank": {},
		"temple": {},
		"insurance": {},
		"settings": {"sound": true, "language": "zh_Hant"},
	}

static func save_to(path: String, state: Dictionary) -> Dictionary:
	var to_save := state.duplicate(true)
	to_save["version"] = SAVE_VERSION
	# Batch E: total assets = gold + army + items, maintained by
	# identity.evaluate; keep it, only fall back to gold if absent.
	if not to_save.has("total_assets"):
		to_save["total_assets"] = int(to_save.get("gold", 0))
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "error": "cannot open tmp save"}
	f.store_string(JSON.stringify(to_save))
	f.close()
	var err := DirAccess.rename_absolute(tmp, path)
	if err != OK:
		return {"ok": false, "error": "rename failed %d" % err}
	return {"ok": true}

static func load_from(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "error": "no save", "state": default_state(),
			"migrated": false}
	var text := FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"ok": false, "error": "corrupt save",
			"state": default_state(), "migrated": false}
	var data: Dictionary = parsed
	var version := int(data.get("version", 0))
	if version > SAVE_VERSION:
		return {"ok": false, "error": "save version too new",
			"state": default_state(), "migrated": false}
	var state := default_state()
	for k in data:
		state[k] = data[k]
	state["version"] = SAVE_VERSION
	# JSON numbers arrive as float; normalise int fields.
	for k in ["gold", "total_assets", "day", "day_seed", "action_points",
			"next_uid", "action_day"]:
		state[k] = int(state.get(k, 0))
	if typeof(state.get("inventory")) != TYPE_ARRAY:
		state["inventory"] = []
	for k in ["army", "formation", "banker_history", "recruit_refused"]:
		if typeof(state.get(k)) != TYPE_ARRAY:
			state[k] = []
	for k in ["unlocked", "free_ticket", "recruit_pressure",
			"farm", "fishing", "mining", "shop", "bank", "temple",
			"insurance"]:
		if typeof(state.get(k)) != TYPE_DICTIONARY:
			state[k] = {}
	return {"ok": true, "state": state, "migrated": version < SAVE_VERSION}
