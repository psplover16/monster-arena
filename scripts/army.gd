extends RefCounted
## Barracks + deployment (SDD §16.2, Batch E): common filter
## (family/element/role/tier/star/loyalty/locked/trash), 4x4
## formation max 10 squads with live synergy preview, monster
## detail, total cost, saved formation, sellback 30% (+10% per
## star), premium lock (bulk ops skip locked), bulk sell/feed/
## enlist, trash tab. A formation squad = same-species individuals
## up to the tier squad count (weak10/lesser6/strong3/boss1,
## boss occupies 2 cells, max 1 boss).

const Board = preload("res://scripts/board.gd")
const Power = preload("res://scripts/power.gd")
const Progression = preload("res://scripts/progression.gd")

const SQUAD_COUNT := {"weak": 10, "lesser": 6, "strong": 3, "boss": 1}
const TIER_NAMES := {"weak": "弱小", "lesser": "中等",
	"strong": "菁英", "boss": "Boss"}

static func recruit_base_price(monster: Dictionary,
		params: Dictionary) -> int:
	var mult := float(params.get(
		"recruit_mult_" + str(monster["tier"]), 20.0))
	return int(round(float(monster["unit_cost"]) * mult))

## Sellback: 30% of recruit base price, +10% per star (relative).
static func sellback_value(ind: Dictionary, monster: Dictionary,
		params: Dictionary) -> int:
	var rate := float(params.get("sellback_rate", 0.30)) \
		* (1.0 + float(params.get("sellback_star_bonus", 0.10))
			* float(int(ind.get("stars", 0))))
	return int(floor(float(recruit_base_price(monster, params)) * rate))

## Army asset value for total assets: recruit base price with
## star appreciation (same +10%/star as sellback base).
static func individual_value(ind: Dictionary, monster: Dictionary,
		params: Dictionary) -> int:
	return int(round(float(recruit_base_price(monster, params))
		* (1.0 + 0.10 * float(int(ind.get("stars", 0))))))

static func army_value(army: Array, by_id: Dictionary,
		params: Dictionary) -> int:
	var total := 0
	for ind in army:
		var m: Dictionary = by_id.get(str(ind["monster_id"]), {})
		if not m.is_empty() and bool(ind.get("alive", true)):
			total += individual_value(ind, m, params)
	return total

## Common filter shared by barracks / recruit / deployment.
## filters keys (all optional, "" / -1 = any): family, element,
## role, tier, star_min, loyalty_min, locked_only, trash
## ("all"/"only"/"hide"), premium_only, search (name substring).
static func filter_individuals(army: Array, by_id: Dictionary,
		filters: Dictionary) -> Array:
	var out: Array = []
	for ind in army:
		var m: Dictionary = by_id.get(str(ind["monster_id"]), {})
		if m.is_empty():
			continue
		if not _match_species(m, filters):
			continue
		if int(ind.get("stars", 0)) < int(filters.get("star_min", 0)):
			continue
		if int(ind.get("loyalty", 50)) \
				< int(filters.get("loyalty_min", 0)):
			continue
		if bool(filters.get("locked_only", false)) \
				and not bool(ind.get("locked", false)):
			continue
		if bool(filters.get("premium_only", false)) \
				and not bool(ind.get("premium", false)):
			continue
		var trash_mode := str(filters.get("trash", "hide"))
		if trash_mode == "only" and not bool(ind.get("trash", false)):
			continue
		if trash_mode == "hide" and bool(ind.get("trash", false)):
			continue
		out.append(ind)
	return out

static func filter_species(monsters: Array,
		filters: Dictionary) -> Array:
	var out: Array = []
	for m in monsters:
		if _match_species(m, filters):
			out.append(m)
	return out

static func _match_species(m: Dictionary,
		filters: Dictionary) -> bool:
	for key in ["family", "element", "role", "tier"]:
		var want := str(filters.get(key, ""))
		if want != "" and str(m.get(key, "")) != want:
			return false
	var search := str(filters.get("search", ""))
	if search != "" and not str(m.get("name", "")).contains(search):
		return false
	return true

static func _sort_key(ind: Dictionary, by_id: Dictionary,
		params: Dictionary, mode: String) -> float:
	match mode:
		"stars": return float(int(ind.get("stars", 0)))
		"loyalty": return float(int(ind.get("loyalty", 50)))
		"value":
			var m: Dictionary = by_id.get(str(ind["monster_id"]), {})
			return float(individual_value(ind, m, params)) \
				if not m.is_empty() else 0.0
		"quality": return Progression.quality_score(ind)
	return 0.0

static func sort_individuals(list: Array, by_id: Dictionary,
		params: Dictionary, mode: String) -> Array:
	var out := list.duplicate()
	out.sort_custom(func(a, b): return _sort_key(a, by_id, params, mode) > _sort_key(b, by_id, params, mode))
	return out

static func find_individual(army: Array, uid: int) -> Dictionary:
	for ind in army:
		if int(ind["uid"]) == uid:
			return ind
	return {}

## Entering the barracks reveals blind-box individuals.
static func reveal_all(army: Array) -> Array:
	var revealed: Array = []
	for ind in army:
		if not bool(ind.get("revealed", false)):
			ind["revealed"] = true
			revealed.append(int(ind["uid"]))
	return revealed

static func toggle_lock(army: Array, uid: int) -> Dictionary:
	var ind := find_individual(army, uid)
	if ind.is_empty():
		return {"ok": false, "error": "not found"}
	ind["locked"] = not bool(ind.get("locked", false))
	return {"ok": true, "locked": bool(ind["locked"])}

static func set_trash(army: Array, uids: Array,
		trash: bool) -> int:
	var changed := 0
	for uid in uids:
		var ind := find_individual(army, int(uid))
		if not ind.is_empty() and not bool(ind.get("locked", false)):
			ind["trash"] = trash
			changed += 1
	return changed

## Sell preview (confirm before selling); locked are skipped.
static func sell_preview(state: Dictionary, uids: Array,
		by_id: Dictionary, params: Dictionary) -> Dictionary:
	var army: Array = state.get("army", [])
	var total := 0
	var sellable: Array = []
	var skipped_locked: Array = []
	for uid in uids:
		var ind := find_individual(army, int(uid))
		if ind.is_empty():
			continue
		if bool(ind.get("locked", false)):
			skipped_locked.append(int(uid))
			continue
		var m: Dictionary = by_id.get(str(ind["monster_id"]), {})
		if m.is_empty():
			continue
		total += sellback_value(ind, m, params)
		sellable.append(int(uid))
	return {"total": total, "sellable_uids": sellable,
		"skipped_locked": skipped_locked}

static func sell(state: Dictionary, uids: Array,
		by_id: Dictionary, params: Dictionary) -> Dictionary:
	var preview := sell_preview(state, uids, by_id, params)
	var sellable: Array = preview["sellable_uids"]
	var kept: Array = []
	for ind in state.get("army", []):
		if not sellable.has(int(ind["uid"])):
			kept.append(ind)
	state["army"] = kept
	state["gold"] = int(state.get("gold", 0)) + int(preview["total"])
	_prune_formation(state)
	return {"ok": true, "gold_gained": int(preview["total"]),
		"sold_uids": sellable,
		"skipped_locked": preview["skipped_locked"]}

## Bulk feed from inventory food items {type:"food", food:id}.
static func bulk_feed(state: Dictionary, uids: Array,
		food_id: String) -> Dictionary:
	var inv: Array = state.get("inventory", [])
	var available := 0
	for item in inv:
		if str(item.get("type", "")) == "food" \
				and str(item.get("food", "")) == food_id:
			available += 1
	var fed: Array = []
	for uid in uids:
		if fed.size() >= available:
			break
		var ind := find_individual(state.get("army", []), int(uid))
		if ind.is_empty():
			continue
		if Progression.feed(ind, food_id)["ok"]:
			fed.append(int(uid))
	var to_consume := fed.size()
	var kept_inv: Array = []
	for item in inv:
		if to_consume > 0 and str(item.get("type", "")) == "food" \
				and str(item.get("food", "")) == food_id:
			to_consume -= 1
			continue
		kept_inv.append(item)
	state["inventory"] = kept_inv
	return {"ok": not fed.is_empty(), "fed_uids": fed,
		"food_left": available - fed.size()}

## Bulk feed rations paid in gold (loyalty up like paid ration).
static func bulk_feed_ration(state: Dictionary, uids: Array,
		by_id: Dictionary, params: Dictionary) -> Dictionary:
	var fed: Array = []
	var spent := 0
	for uid in uids:
		var ind := find_individual(state.get("army", []), int(uid))
		if ind.is_empty():
			continue
		var m: Dictionary = by_id.get(str(ind["monster_id"]), {})
		if m.is_empty():
			continue
		var cost := int(ceil(Progression.ration_cost(m, ind, params)))
		if int(state.get("gold", 0)) < cost:
			break
		state["gold"] = int(state["gold"]) - cost
		spent += cost
		ind["loyalty"] = Progression.clamp_loyalty(
			float(ind.get("loyalty", 50))
			+ float(params.get("loyalty_ration_paid", 2)))
		fed.append(int(uid))
	return {"ok": not fed.is_empty(), "fed_uids": fed, "spent": spent}

static func detail(ind: Dictionary, monster: Dictionary,
		params: Dictionary) -> Dictionary:
	var scaled := Progression.apply_to_monster(monster, ind, params)
	return {
		"uid": int(ind["uid"]), "name": str(monster["name"]),
		"family": str(monster["family"]),
		"element": str(monster["element"]),
		"role": str(monster["role"]), "tier": str(monster["tier"]),
		"stars": int(ind.get("stars", 0)),
		"loyalty": int(ind.get("loyalty", 50)),
		"stamina": int(ind.get("stamina", 100)),
		"locked": bool(ind.get("locked", false)),
		"premium": bool(ind.get("premium", false)),
		"quality": Progression.quality_score(ind),
		"hp": float(scaled["hp"]), "atk": float(scaled["atk"]),
		"def": float(scaled["def"]), "speed": float(scaled["speed"]),
		"skill_name": str(monster["skill"]["name"]),
		"skill_cd": float(monster["skill"]["cd"]),
		"sellback": sellback_value(ind, monster, params),
		"ration_per_day": Progression.ration_cost(monster, ind, params),
		"refuses": Progression.refuses_battle(ind, params),
	}

# --- Formation (deployment) ---
## formation: [{monster_id, cell:[x,y], uids:[...]}]
static func validate_formation(state: Dictionary, formation: Array,
		by_id: Dictionary, params: Dictionary) -> Dictionary:
	var errors: Array = []
	if formation.size() > Board.MAX_SQUADS:
		errors.append("最多10隊")
	var occupied := {}
	var boss_count := 0
	var used_uids := {}
	for entry in formation:
		var m: Dictionary = by_id.get(str(entry.get("monster_id", "")), {})
		if m.is_empty():
			errors.append("未知怪物")
			continue
		var cell: Array = entry.get("cell", [-1, -1])
		var cx := int(cell[0])
		var cy := int(cell[1])
		var cells := [Vector2i(cx, cy)]
		if str(m["tier"]) == "boss":
			boss_count += 1
			cells.append(Vector2i(cx + 1, cy))
		for c in cells:
			if c.x < 0 or c.x >= 4 or c.y < 0 or c.y >= 4:
				errors.append("格子超出4x4")
			elif occupied.has(c):
				errors.append("格子重疊")
			occupied[c] = true
		var uids: Array = entry.get("uids", [])
		if uids.is_empty():
			errors.append("%s 沒有編入個體" % m["name"])
		if uids.size() > int(SQUAD_COUNT[str(m["tier"])]):
			errors.append("%s 超過滿編" % m["name"])
		for uid in uids:
			if used_uids.has(int(uid)):
				errors.append("個體重複編入")
			used_uids[int(uid)] = true
			var ind := find_individual(state.get("army", []), int(uid))
			if ind.is_empty():
				errors.append("持有檢查失敗：個體不存在（反灰不能出戰）")
			elif str(ind["monster_id"]) != str(m["id"]):
				errors.append("個體種類與隊伍不符")
			elif not bool(ind.get("alive", true)):
				errors.append("死亡個體不能出戰")
			elif Progression.refuses_battle(ind, params):
				errors.append("%s 忠誠過低拒戰" % m["name"])
	if boss_count > 1:
		errors.append("Boss限1隻")
	return {"ok": errors.is_empty(), "errors": errors}

static func formation_cost(formation: Array,
		by_id: Dictionary) -> float:
	var total := 0.0
	for entry in formation:
		var m: Dictionary = by_id.get(str(entry.get("monster_id", "")), {})
		if not m.is_empty():
			total += float(m["unit_cost"]) \
				* float((entry.get("uids", []) as Array).size())
	return total

## Live synergy preview via the real board rules.
static func synergy_preview(formation: Array,
		by_id: Dictionary) -> Dictionary:
	var board = Board.new()
	var ids: Array = []
	for entry in formation:
		var m: Dictionary = by_id.get(str(entry.get("monster_id", "")), {})
		if m.is_empty():
			continue
		var cell: Array = entry.get("cell", [0, 0])
		var r: Dictionary = board.place(m,
			Vector2i(int(cell[0]), int(cell[1])),
			{"count": maxi(1, (entry.get("uids", []) as Array).size())})
		ids.append(int(r["id"]) if r["ok"] else -1)
	var lines: Array = []
	var total_lines := 0
	for id in ids:
		var n := board.synergy_lines(id, 0.0) if id > 0 else 0
		lines.append(n)
		total_lines += n
	return {"lines_per_squad": lines, "total_lines": total_lines,
		"bonus_text": "相生連線 %d 條（每條受者+5%%）" % total_lines}

static func save_formation(state: Dictionary, formation: Array,
		by_id: Dictionary, params: Dictionary) -> Dictionary:
	var v := validate_formation(state, formation, by_id, params)
	if not v["ok"]:
		return {"ok": false, "errors": v["errors"]}
	state["formation"] = formation.duplicate(true)
	return {"ok": true, "cost": formation_cost(formation, by_id),
		"synergy": synergy_preview(formation, by_id)}

static func _prune_formation(state: Dictionary) -> void:
	var formation: Array = state.get("formation", [])
	var kept: Array = []
	for entry in formation:
		var uids: Array = []
		for uid in entry.get("uids", []):
			if not find_individual(state.get("army", []),
					int(uid)).is_empty():
				uids.append(uid)
		if not uids.is_empty():
			var e: Dictionary = entry.duplicate(true)
			e["uids"] = uids
			kept.append(e)
	state["formation"] = kept

## Pick best individuals of a species for a squad (stars, loyalty).
static func pick_squad_uids(state: Dictionary, monster_id: String,
		params: Dictionary) -> Array:
	var pool: Array = []
	for ind in state.get("army", []):
		if str(ind["monster_id"]) == monster_id \
				and bool(ind.get("alive", true)) \
				and not Progression.refuses_battle(ind, params):
			pool.append(ind)
	pool = sort_individuals(pool, {}, params, "stars")
	var out: Array = []
	for ind in pool:
		out.append(int(ind["uid"]))
	return out

## Bulk enlist: add species squads into first free cells.
static func bulk_enlist(state: Dictionary, monster_ids: Array,
		by_id: Dictionary, params: Dictionary) -> Dictionary:
	var formation: Array = state.get("formation", []).duplicate(true)
	var added: Array = []
	for mid in monster_ids:
		if formation.size() >= Board.MAX_SQUADS:
			break
		var m: Dictionary = by_id.get(str(mid), {})
		if m.is_empty():
			continue
		var already := false
		for entry in formation:
			if str(entry["monster_id"]) == str(mid):
				already = true
		if already:
			continue
		var uids := pick_squad_uids(state, str(mid), params)
		var cap := int(SQUAD_COUNT[str(m["tier"])])
		uids = uids.slice(0, mini(cap, uids.size()))
		if uids.is_empty():
			continue
		var cell := _first_free_cell(formation, by_id,
			str(m["tier"]) == "boss")
		if cell.x < 0:
			continue
		formation.append({"monster_id": str(mid),
			"cell": [cell.x, cell.y], "uids": uids})
		added.append(str(mid))
	var v := validate_formation(state, formation, by_id, params)
	if v["ok"]:
		state["formation"] = formation
	return {"ok": v["ok"], "added": added, "errors": v["errors"],
		"formation": formation}

static func _first_free_cell(formation: Array, by_id: Dictionary,
		is_boss: bool) -> Vector2i:
	var occupied := {}
	for entry in formation:
		var cell: Array = entry.get("cell", [0, 0])
		occupied[Vector2i(int(cell[0]), int(cell[1]))] = true
		var m: Dictionary = by_id.get(str(entry["monster_id"]), {})
		if not m.is_empty() and str(m["tier"]) == "boss":
			occupied[Vector2i(int(cell[0]) + 1, int(cell[1]))] = true
	for y in 4:
		for x in 4:
			if occupied.has(Vector2i(x, y)):
				continue
			if is_boss and (x > 2 or occupied.has(Vector2i(x + 1, y))):
				continue
			return Vector2i(x, y)
	return Vector2i(-1, -1)

## Battle-ready team entries from the saved formation. Monster
## stats use the squad's average individual scaling.
static func formation_to_team(state: Dictionary, by_id: Dictionary,
		params: Dictionary) -> Array:
	var team: Array = []
	for entry in state.get("formation", []):
		var m: Dictionary = by_id.get(str(entry["monster_id"]), {})
		if m.is_empty():
			continue
		var uids: Array = entry.get("uids", [])
		var scaled := m.duplicate(true)
		if not uids.is_empty():
			var avg := {}
			for field in Progression.SCALED_FIELDS:
				avg[field] = 0.0
			var counted := 0
			for uid in uids:
				var ind := find_individual(state.get("army", []),
					int(uid))
				if ind.is_empty():
					continue
				var one := Progression.apply_to_monster(m, ind, params)
				for field in Progression.SCALED_FIELDS:
					avg[field] = float(avg[field]) + float(one[field])
				counted += 1
			if counted > 0:
				for field in Progression.SCALED_FIELDS:
					scaled[field] = float(avg[field]) / float(counted)
		var cell: Array = entry.get("cell", [0, 0])
		team.append({"monster": scaled,
			"cell": Vector2i(int(cell[0]), int(cell[1])),
			"count": maxi(1, uids.size()),
			"power": Power.effective_power(scaled)
				* float(maxi(1, uids.size())),
			"uids": uids.duplicate()})
	return team

## Apply a formation battle result to every deployed individual.
static func apply_battle_result(state: Dictionary, won: bool,
		params: Dictionary, rng: RandomNumberGenerator,
		dead_uids: Array = []) -> Array:
	var summaries: Array = []
	for entry in state.get("formation", []):
		for uid in entry.get("uids", []):
			var ind := find_individual(state.get("army", []), int(uid))
			if ind.is_empty():
				continue
			var s := Progression.record_result(ind, won, params, rng,
				dead_uids.has(int(uid)))
			s["uid"] = int(uid)
			summaries.append(s)
	return summaries
