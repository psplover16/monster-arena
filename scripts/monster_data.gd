extends RefCounted
## Monster data table loader + validation (SDD 2.1).
## Bad data (missing field / negative HP / crit rate > 100 ...) must error
## naming the species and field; never silently fall back to defaults.

const REQUIRED_FIELDS: Array = [
	"id", "name", "family", "element", "role", "tier",
	"hp", "atk", "def", "speed", "crit_rate_pct", "crit_damage_pct",
	"hit_pct", "dodge_pct", "tenacity_pct",
	"attack_range", "attack_interval", "chest_drop_rate",
	"unit_cost", "recruit_price", "skill",
]
const ELEMENTS: Array = ["metal", "wood", "water", "fire", "earth", "neutral"]
const TIERS: Array = ["weak", "lesser", "strong", "boss"]
const ROLES: Array = [
	"melee", "ranged", "tank", "assassin", "healer",
	"mage", "charger", "bomber", "brute", "boss",
	"ghost", "elite", "sniper", "turret",
]

static func load_from(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "errors": ["file not found: " + path], "monsters": [], "by_id": {}}
	var text := FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY or not parsed.has("monsters"):
		return {"ok": false, "errors": ["invalid JSON structure in " + path],
			"monsters": [], "by_id": {}}
	var monsters: Array = parsed["monsters"]
	var errors := validate_monsters(monsters)
	var by_id := {}
	for m in monsters:
		if typeof(m) == TYPE_DICTIONARY and m.has("id"):
			by_id[m["id"]] = m
	return {"ok": errors.is_empty(), "errors": errors, "monsters": monsters, "by_id": by_id}

static func validate_monsters(monsters: Array) -> Array:
	var errors: Array = []
	var seen_ids := {}
	for m in monsters:
		if typeof(m) != TYPE_DICTIONARY:
			errors.append("monster entry is not an object: %s" % str(m))
			continue
		var label: String = str(m.get("id", m.get("name", "<unknown>")))
		for field in REQUIRED_FIELDS:
			if not m.has(field):
				errors.append("%s: missing field %s" % [label, field])
		if seen_ids.has(label):
			errors.append("%s: duplicate id" % label)
		seen_ids[label] = true
		if m.has("element") and not ELEMENTS.has(m["element"]):
			errors.append("%s: element unknown value %s" % [label, str(m["element"])])
		if m.has("tier") and not TIERS.has(m["tier"]):
			errors.append("%s: tier unknown value %s" % [label, str(m["tier"])])
		if m.has("role") and not ROLES.has(m["role"]):
			errors.append("%s: role unknown value %s" % [label, str(m["role"])])
		_check_range(errors, m, label, "hp", 0.0, 100000.0, true)
		_check_range(errors, m, label, "atk", 0.0, 100000.0, false)
		_check_range(errors, m, label, "def", 0.0, 100000.0, false)
		_check_range(errors, m, label, "speed", 0.0, 1000.0, true)
		_check_range(errors, m, label, "crit_rate_pct", 0.0, 100.0, false)
		_check_range(errors, m, label, "crit_damage_pct", 100.0, 1000.0, false)
		_check_range(errors, m, label, "hit_pct", 0.0, 100.0, false)
		_check_range(errors, m, label, "dodge_pct", 0.0, 100.0, false)
		_check_range(errors, m, label, "tenacity_pct", 0.0, 100.0, false)
		_check_range(errors, m, label, "attack_range", 0.0, 100.0, true)
		_check_range(errors, m, label, "attack_interval", 0.0, 100.0, true)
		_check_range(errors, m, label, "chest_drop_rate", 0.0, 1.0, false)
		_check_range(errors, m, label, "unit_cost", 0.0, 100000.0, true)
		_check_range(errors, m, label, "recruit_price", 0.0, 1000000.0, false)
		if m.has("skill"):
			var skill = m["skill"]
			if typeof(skill) != TYPE_DICTIONARY:
				errors.append("%s: skill must be an object" % label)
			else:
				for sf in ["name", "cd", "shape", "status"]:
					if not skill.has(sf):
						errors.append("%s: skill missing field %s" % [label, sf])
				if skill.has("cd") and float(skill["cd"]) < 0.0:
					errors.append("%s: skill.cd must be >= 0" % label)
	return errors

static func _check_range(errors: Array, m: Dictionary, label: String, field: String,
		lo: float, hi: float, exclusive_lo: bool) -> void:
	if not m.has(field):
		return
	var v = m[field]
	if typeof(v) != TYPE_INT and typeof(v) != TYPE_FLOAT:
		errors.append("%s: %s must be a number, got %s" % [label, field, str(v)])
		return
	var fv := float(v)
	if (exclusive_lo and fv <= lo) or (not exclusive_lo and fv < lo) or fv > hi:
		errors.append("%s: %s out of range (%s)" % [label, field, str(v)])
