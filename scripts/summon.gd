extends RefCounted
## Generic summon system (SDD §6). Reinforcement appears in an adjacent
## empty cell (front priority). If all 8 neighboring cells are occupied,
## merge into a same-type squad among them (fewest alive count); with no
## same-type neighbor the summon does not trigger and no CD is spent.
## Replaces the old "wait at field edge" rule.

## Reinforcements cannot chain-summon (goblin horn anti-chain rule).
static func can_summon(unit: Dictionary) -> bool:
	return not bool(unit.get("is_reinforcement", false))

static func _neighbors(cell: Vector2i) -> Array:
	var out: Array = []
	for dx in [-1, 0, 1]:
		for dy in [-1, 0, 1]:
			if dx == 0 and dy == 0:
				continue
			out.append(cell + Vector2i(dx, dy))
	return out

## board: Board instance of the summoner's side.
## front_dir: direction toward the enemy (Vector2i), for cell priority.
## Returns {ok, triggered, mode: new_squad|merge|none, squad_id, cell, added}.
static func try_summon(board, summoner_id: int, monster: Dictionary,
		count: int, now: float, front_dir: Vector2i) -> Dictionary:
	var summoner: Dictionary = board.get_squad(summoner_id)
	if summoner.is_empty() or not summoner["alive"] or count <= 0:
		return {"ok": false, "triggered": false, "mode": "none",
			"squad_id": -1, "added": 0}
	var origin: Vector2i = summoner["cell"]
	var neighbors := _neighbors(origin)

	# 1) Adjacent empty cell, front-priority then deterministic order.
	var empties: Array = []
	for c in neighbors:
		if c.x < 0 or c.x >= 4 or c.y < 0 or c.y >= 4:
			continue
		if board.squad_at(c) == -1:
			empties.append(c)
	if not empties.is_empty():
		empties.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
			var fa: int = (a.x - origin.x) * front_dir.x + (a.y - origin.y) * front_dir.y
			var fb: int = (b.x - origin.x) * front_dir.x + (b.y - origin.y) * front_dir.y
			if fa != fb:
				return fa > fb
			# Tie: straight-ahead cell before diagonal cells.
			var pa: int = absi((a.x - origin.x) * front_dir.y - (a.y - origin.y) * front_dir.x)
			var pb: int = absi((b.x - origin.x) * front_dir.y - (b.y - origin.y) * front_dir.x)
			if pa != pb:
				return pa < pb
			if a.y != b.y:
				return a.y < b.y
			return a.x < b.x)
		var cell: Vector2i = empties[0]
		var placed: Dictionary = board.place(monster, cell, {
			"count": count, "is_reinforcement": true, "joined_at": now,
			"bypass_squad_cap": true})
		if placed.get("ok", false):
			return {"ok": true, "triggered": true, "mode": "new_squad",
				"squad_id": int(placed["id"]), "cell": cell, "added": count}
		return {"ok": false, "triggered": false, "mode": "none",
			"squad_id": -1, "added": 0}

	# 2) All neighbors occupied: merge into same-type squad, fewest alive.
	var best_id := -1
	var best_alive := 9999
	for c in neighbors:
		var sid: int = board.squad_at(c)
		if sid == -1 or sid == summoner_id:
			continue
		var squad: Dictionary = board.get_squad(sid)
		if str(squad["monster_id"]) != str(monster.get("id", "")):
			continue
		if not squad["alive"]:
			continue
		var alive: int = board.alive_count(sid)
		if alive < best_alive or (alive == best_alive and sid < best_id):
			best_alive = alive
			best_id = sid
	if best_id == -1:
		return {"ok": true, "triggered": false, "mode": "none",
			"squad_id": -1, "added": 0}
	var added: int = board.add_to_squad(best_id, count)
	if added <= 0:
		return {"ok": true, "triggered": false, "mode": "none",
			"squad_id": -1, "added": 0}
	return {"ok": true, "triggered": true, "mode": "merge",
		"squad_id": best_id, "cell": board.get_squad(best_id)["cell"],
		"added": added}
