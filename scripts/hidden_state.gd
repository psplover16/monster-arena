extends RefCounted
## Hidden states (SDD §15.1, planning doc "隱藏狀態三種"):
##   wounded 帶傷       - squad HP pool -20%
##   poor_form 狀態差   - damage dealt -15% (additive bonus -0.15)
##   sealed 技能封印    - monster skill never casts, basic attacks normal
## Each team randomly gets 0-2 affected squads per match.
##
## Assignments live on the team ENTRY ("hidden_state" key), never on the
## monster stats, so the bookmaker odds model (power.gd / betting.gd)
## cannot see them - that blind spot is the player's edge. The battle
## simulation applies them for real (battle.gd). Players learn them by
## buying info from a broker (info_broker.gd).
## Defaults mirror config/balance.cfg [hidden_state].

const Power = preload("res://scripts/power.gd")

const STATES: Array = ["wounded", "poor_form", "sealed"]
const STATE_NAMES := {
	"wounded": "帶傷（血量-20%）",
	"poor_form": "狀態差（傷害-15%）",
	"sealed": "技能封印",
}
const DEFAULT_WOUNDED_HP_MULT := 0.8
const DEFAULT_POOR_DAMAGE_BONUS := -0.15
const DEFAULT_MAX_PER_TEAM := 2
## Provisional power factor for a sealed squad in the REAL estimate
## only (skill value lost); bookmaker estimate never uses this.
const SEALED_POWER_FACTOR := 0.85

static func state_name(state: String) -> String:
	return str(STATE_NAMES.get(state, state))

## Roll 0-2 hidden states onto one team's entries (mutates entries,
## clearing any previous assignment). Returns the assignment list:
## [{index, state, monster_id, name}]. Distinct squads, one state each.
static func roll_for_team(team: Array, rng: RandomNumberGenerator,
		params: Dictionary = {}) -> Array:
	for entry in team:
		entry.erase("hidden_state")
	var max_count := mini(int(params.get("hidden_max_per_team",
		DEFAULT_MAX_PER_TEAM)), team.size())
	if max_count <= 0:
		return []
	var count := rng.randi_range(0, max_count)
	if count == 0:
		return []
	var indices: Array = []
	for i in team.size():
		indices.append(i)
	for i in range(indices.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = indices[i]
		indices[i] = indices[j]
		indices[j] = tmp
	var assignments: Array = []
	for n in count:
		var idx := int(indices[n])
		var state: String = STATES[rng.randi_range(0, STATES.size() - 1)]
		team[idx]["hidden_state"] = state
		assignments.append(_assignment(team[idx], idx, state))
	assignments.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["index"]) < int(b["index"]))
	return assignments

## Roll for both teams of a match dict (team_gen.generate_match output).
## Uses a derived RNG stream so team_gen/battle sequences never shift.
## Stores match_data["hidden_a"] / ["hidden_b"], returns both lists.
static func roll_for_match(match_data: Dictionary, master_seed: int,
		params: Dictionary = {}) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(hash("%d:hidden_state" % master_seed))
	var a := roll_for_team(match_data["team_a"], rng, params)
	var b := roll_for_team(match_data["team_b"], rng, params)
	match_data["hidden_a"] = a
	match_data["hidden_b"] = b
	return {"team_a": a, "team_b": b}

static func _assignment(entry: Dictionary, idx: int, state: String) -> Dictionary:
	var monster: Dictionary = entry.get("monster", {})
	return {"index": idx, "state": state,
		"monster_id": str(monster.get("id", "")),
		"name": str(monster.get("name", monster.get("id", "?")))}

## Current truth for one team, read back from its entries.
static func assignments_of(team: Array) -> Array:
	var out: Array = []
	for i in team.size():
		var state := str(team[i].get("hidden_state", ""))
		if state != "":
			out.append(_assignment(team[i], i, state))
	return out

## Human-readable truth report for both teams (what honest info says,
## and what the post-match reveal compares against).
static func describe_match(match_data: Dictionary) -> String:
	var lines: Array = []
	for side in 2:
		var team: Array = match_data["team_a"] if side == 0 \
			else match_data["team_b"]
		var label := "左隊" if side == 0 else "右隊"
		var assigns := assignments_of(team)
		if assigns.is_empty():
			lines.append("%s：無隱藏狀態" % label)
		for a in assigns:
			lines.append("%s %s：%s" % [label, a["name"],
				state_name(str(a["state"]))])
	return "\n".join(lines)

## Apply an assignment to a battle unit dict (battle.gd _make_unit).
## Wounded scales the whole HP pool AND unit_hp together, so the
## alive-count output ratio still starts at 100% (no double penalty).
static func apply_to_unit(unit: Dictionary, state: String,
		params: Dictionary = {}) -> void:
	unit["hidden_state"] = state
	unit["hidden_sealed"] = state == "sealed"
	unit["hidden_damage_bonus"] = float(params.get(
		"hidden_poor_damage_bonus", DEFAULT_POOR_DAMAGE_BONUS)) \
		if state == "poor_form" else 0.0
	if state == "wounded":
		var mult := float(params.get("hidden_wounded_hp_mult",
			DEFAULT_WOUNDED_HP_MULT))
		unit["hp"] = float(unit["hp"]) * mult
		unit["max_hp"] = float(unit["max_hp"]) * mult
		unit["unit_hp"] = float(unit["unit_hp"]) * mult

## Additive damage bonus from hidden state (poor form -0.15, else 0).
static func damage_bonus(unit: Dictionary) -> float:
	return float(unit.get("hidden_damage_bonus", 0.0))

static func is_sealed(unit: Dictionary) -> bool:
	return bool(unit.get("hidden_sealed", false))

## REAL team power including hidden states + counter + weather.
## This is what the battle actually feels; the bookmaker estimate
## (Power.team_power with bookmaker=true) sees none of the hidden part.
static func real_team_power(team: Array, opponent: Array,
		weather: String, params: Dictionary = {}) -> float:
	var opp_monsters := _monsters_of(opponent)
	var total := 0.0
	for entry in team:
		var m: Dictionary = entry["monster"].duplicate()
		m["count"] = int(entry.get("count", 1))
		var state := str(entry.get("hidden_state", ""))
		var factor := 1.0
		if state == "wounded":
			m["hp"] = float(m["hp"]) * float(params.get(
				"hidden_wounded_hp_mult", DEFAULT_WOUNDED_HP_MULT))
		elif state == "poor_form":
			m["atk"] = float(m["atk"]) * (1.0 + float(params.get(
				"hidden_poor_damage_bonus", DEFAULT_POOR_DAMAGE_BONUS)))
		elif state == "sealed":
			factor = SEALED_POWER_FACTOR
		# Counter/weather via the shared model on a one-squad team.
		total += Power.team_power([m], opp_monsters, weather, false) * factor
	return total

static func real_win_rate(team_a: Array, team_b: Array, weather: String,
		params: Dictionary = {}) -> float:
	var pa := real_team_power(team_a, team_b, weather, params)
	var pb := real_team_power(team_b, team_a, weather, params)
	return Power.win_rate_from_power(pa, pb)

static func _monsters_of(team: Array) -> Array:
	var out: Array = []
	for entry in team:
		var m: Dictionary = entry["monster"].duplicate()
		m["count"] = int(entry.get("count", 1))
		out.append(m)
	return out
