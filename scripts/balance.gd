extends RefCounted
## balance.cfg loader + validation + odds formula (SDD 0.2 / 2.2 / 9.1).
## Odds = (1 / estimated win rate) * (1 - rake), clamped to [odds_min, odds_max].

static func load_from(path: String) -> Dictionary:
	var cfg := ConfigFile.new()
	var err := cfg.load(path)
	if err != OK:
		return {"ok": false, "errors": ["cannot load %s (error %d)" % [path, err]], "params": {}}
	var params := {}
	for section in cfg.get_sections():
		for key in cfg.get_section_keys(section):
			params[key] = cfg.get_value(section, key)
	var errors := validate(params)
	return {"ok": errors.is_empty(), "errors": errors, "params": params}

static func validate(params: Dictionary) -> Array:
	var errors: Array = []
	var required := [
		"starting_gold", "min_bet", "bet_caps", "rake", "cashout_fee",
		"odds_min", "odds_max", "tick_rate", "chest_drop_weak",
		"chest_drop_lesser", "chest_drop_strong", "chest_drop_boss",
	]
	for key in required:
		if not params.has(key):
			errors.append("missing parameter: " + key)
	if not errors.is_empty():
		return errors
	var rake: Array = params["rake"]
	if rake.size() != 4:
		errors.append("rake must have 4 tiers")
	for r in rake:
		if float(r) < 0.0 or float(r) > 0.5:
			errors.append("rake out of range 0-0.5: %s" % str(r))
	var caps: Array = params["bet_caps"]
	if caps.size() != 4:
		errors.append("bet_caps must have 4 tiers")
	for i in range(1, caps.size()):
		if float(caps[i]) <= float(caps[i - 1]):
			errors.append("bet_caps must strictly increase")
	if float(params["min_bet"]) <= 0.0:
		errors.append("min_bet must be > 0")
	if float(params["starting_gold"]) <= 0.0:
		errors.append("starting_gold must be > 0")
	if float(params["odds_min"]) <= 1.0 or float(params["odds_max"]) <= float(params["odds_min"]):
		errors.append("odds bounds invalid (need 1 < odds_min < odds_max)")
	for key in ["cashout_fee", "chest_drop_weak", "chest_drop_lesser",
			"chest_drop_strong", "chest_drop_boss"]:
		var v := float(params[key])
		if v < 0.0 or v > 1.0:
			errors.append("probability out of range 0-1: %s=%s" % [key, str(v)])
	if int(params["tick_rate"]) <= 0:
		errors.append("tick_rate must be > 0")
	return errors

static func odds(win_rate: float, rake_rate: float, params: Dictionary) -> float:
	var wr := clampf(win_rate, 0.0001, 0.9999)
	var raw := (1.0 / wr) * (1.0 - rake_rate)
	return clampf(raw, float(params.get("odds_min", 1.05)), float(params.get("odds_max", 20.0)))

static func odds_for_tier(win_rate: float, tier: int, params: Dictionary) -> float:
	var rake: Array = params.get("rake", [0.10, 0.08, 0.05, 0.03])
	var idx := clampi(tier - 1, 0, rake.size() - 1)
	return odds(win_rate, float(rake[idx]), params)
