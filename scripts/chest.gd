extends RefCounted
## Chest system (SDD §10): two-layer drop probability, 5-second grab
## race against computer beggars (dynamic delay), post-match opening.
## Poor-player doubling REMOVED by user ruling - contents paid as-is.
## Cards opened from chests enter the collection with a real card_id
## and are usable in matches (Batch C, SDD §15.3).

const Cards = preload("res://scripts/intervention_cards.gd")

const GRADES: Array = ["small", "mid", "high", "special"]

## Layer 1: drop chance by squad tier. Layer 2: grade distribution.
## Returns grade name, or "" for no drop. Bound to tier, no individual RNG.
static func roll_drop(tier: String, params: Dictionary,
		rng: RandomNumberGenerator) -> String:
	var drop_rate := float(params.get("chest_drop_" + tier, 0.0))
	if rng.randf() >= drop_rate:
		return ""
	var probs: Array = params.get("chest_grades_" + tier, [1.0, 0.0, 0.0, 0.0])
	var roll := rng.randf()
	var acc := 0.0
	for i in probs.size():
		acc += float(probs[i])
		if roll < acc:
			return GRADES[i]
	return GRADES[GRADES.size() - 1]

## Contents: gold range by grade x event-tier scale, or material / card
## (card rates SDD 10.3; material share provisional). Cards carry a
## card_id by chest grade and join the usable collection.
static func roll_content(grade: String, event_tier: int,
		params: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var card_rate := float(params.get("chest_card_rate_" + grade, 0.0))
	var material_rate := float(params.get("chest_material_rate_" + grade, 0.0))
	var roll := rng.randf()
	if roll < card_rate:
		return {"type": "card", "grade": grade, "gold": 0,
			"card_id": Cards.roll_chest_card(grade, rng, params)}
	if roll < card_rate + material_rate:
		var kind := "rare_material" if grade == "special" else "material"
		return {"type": kind, "grade": grade, "gold": 0}
	var gold_range: Array = params.get("chest_gold_" + grade, [5, 20])
	var scales: Array = params.get("chest_tier_scale", [1, 2, 4, 8])
	var scale := int(scales[clampi(event_tier - 1, 0, scales.size() - 1)])
	var gold := rng.randi_range(int(gold_range[0]), int(gold_range[1])) * scale
	return {"type": "gold", "grade": grade, "gold": gold}

## Post-match concentrated opening: every chest opened, rewards summed.
## No doubling of any kind.
static func open_all(grades: Array, event_tier: int, params: Dictionary,
		rng: RandomNumberGenerator) -> Dictionary:
	var contents: Array = []
	var gold := 0
	var items: Array = []
	for grade in grades:
		var c := roll_content(str(grade), event_tier, params, rng)
		contents.append(c)
		gold += int(c.get("gold", 0))
		if c["type"] != "gold":
			items.append(c)
	return {"contents": contents, "gold": gold, "items": items}


## Grab race field: chests blink 5s; computer beggar grabs after a
## reaction delay that shrinks 0.05s per player grab (floor 0.2s,
## resets each match). No per-match grab cap.
class GrabField:
	var params: Dictionary
	var streams
	var beggar_enabled: bool = true
	var collected: Array = []
	var beggar_taken: int = 0
	var _chests: Dictionary = {}
	var _next_id: int = 1
	var _base_delay: float
	var _player_grabs: int = 0

	func _init(p_params: Dictionary, p_streams) -> void:
		params = p_params
		streams = p_streams
		_base_delay = _roll_delay()

	func _roll_delay() -> float:
		return streams.randf_range("beggar",
			float(params.get("beggar_delay_min", 0.4)),
			float(params.get("beggar_delay_max", 0.9)))

	func current_delay() -> float:
		var step := float(params.get("beggar_delay_step", 0.05))
		var floor_delay := float(params.get("beggar_delay_floor", 0.2))
		return maxf(floor_delay, _base_delay - step * float(_player_grabs))

	func reset_match() -> void:
		_player_grabs = 0
		_chests.clear()
		# Collected chests are kept by caller; delay resets per match.
		_base_delay = _base_delay

	func spawn(grade: String, now: float) -> int:
		var id := _next_id
		_next_id += 1
		_chests[id] = {
			"grade": grade, "spawned_at": now,
			"expires_at": now + float(params.get("chest_blink_seconds", 5.0)),
			"beggar_at": now + current_delay(), "state": "waiting",
		}
		return id

	func player_grab(id: int, now: float) -> Dictionary:
		if not _chests.has(id):
			return {"ok": false, "error": "no such chest"}
		var chest: Dictionary = _chests[id]
		if chest["state"] != "waiting":
			return {"ok": false, "error": "chest already " + str(chest["state"])}
		if now >= float(chest["expires_at"]):
			chest["state"] = "expired"
			return {"ok": false, "error": "chest expired"}
		if beggar_enabled and now >= float(chest["beggar_at"]):
			chest["state"] = "beggar"
			beggar_taken += 1
			return {"ok": false, "error": "beggar got it first"}
		chest["state"] = "player"
		collected.append(str(chest["grade"]))
		_player_grabs += 1
		return {"ok": true, "grade": str(chest["grade"])}

	func update(now: float) -> void:
		for id in _chests:
			var chest: Dictionary = _chests[id]
			if chest["state"] != "waiting":
				continue
			if beggar_enabled and now >= float(chest["beggar_at"]) \
					and float(chest["beggar_at"]) < float(chest["expires_at"]):
				chest["state"] = "beggar"
				beggar_taken += 1
			elif now >= float(chest["expires_at"]):
				chest["state"] = "expired"
