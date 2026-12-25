extends RefCounted
## Identity / unlock qualifications (SDD §16.1, Batch E).
## Qualifications stack and are retained once unlocked:
## beggar/idle -> army (total assets 5x starting) -> banker (20x).
## Total assets = gold + army value + item value. Own banker match:
## cannot bet, cannot grab chests. Daily free ticket: 1/day,
## expires the same day (no carry-over).

const Army = preload("res://scripts/army.gd")
const Cards = preload("res://scripts/intervention_cards.gd")

const TITLES := {"beggar": "乞丐", "idle": "閒家",
	"army": "組軍", "banker": "莊家"}
const ORDER: Array = ["beggar", "idle", "army", "banker"]

static func items_value(state: Dictionary,
		params: Dictionary) -> int:
	var total := 0
	for item in state.get("inventory", []):
		if item.has("value"):
			total += int(item["value"])
		elif str(item.get("type", "")) == "card" \
				and str(item.get("card_id", "")) != "":
			var card := Cards.card_by_id(str(item["card_id"]), params)
			if not card.is_empty():
				total += int(card.get("price", 0))
	return total

static func total_assets(state: Dictionary, by_id: Dictionary,
		params: Dictionary) -> int:
	return int(state.get("gold", 0)) \
		+ Army.army_value(state.get("army", []), by_id, params) \
		+ items_value(state, params)

static func unlock_threshold(identity_id: String,
		params: Dictionary) -> int:
	var starting := float(params.get("starting_gold", 1000))
	match identity_id:
		"army":
			return int(starting
				* float(params.get("army_unlock_mult", 5.0)))
		"banker":
			return int(starting
				* float(params.get("banker_unlock_mult", 20.0)))
	return 0

## Re-evaluate unlocks from current total assets. Sticky: once
## unlocked, dropping below the threshold keeps the qualification
## (banker can still open; single-bet cap shrinks with assets).
## Returns newly unlocked ids and refreshes state total_assets.
static func evaluate(state: Dictionary, by_id: Dictionary,
		params: Dictionary) -> Array:
	var assets := total_assets(state, by_id, params)
	state["total_assets"] = assets
	var unlocked: Dictionary = state.get("unlocked", {})
	var newly: Array = []
	for identity_id in ["army", "banker"]:
		if not bool(unlocked.get(identity_id, false)) \
				and assets >= unlock_threshold(identity_id, params):
			unlocked[identity_id] = true
			newly.append(identity_id)
	state["unlocked"] = unlocked
	return newly

static func is_unlocked(state: Dictionary,
		identity_id: String) -> bool:
	if identity_id in ["beggar", "idle"]:
		return true
	return bool(state.get("unlocked", {}).get(identity_id, false))

## Highest title for the top bar + unlocked icon list.
static func title(state: Dictionary, by_id: Dictionary,
		params: Dictionary) -> String:
	if is_unlocked(state, "banker"):
		return TITLES["banker"]
	if is_unlocked(state, "army"):
		return TITLES["army"]
	var assets := total_assets(state, by_id, params)
	if assets >= int(params.get("starting_gold", 1000)):
		return TITLES["idle"]
	return TITLES["beggar"]

static func unlocked_icons(state: Dictionary, by_id: Dictionary,
		params: Dictionary) -> Array:
	var icons: Array = ["乞丐", "閒家"]
	if is_unlocked(state, "army"):
		icons.append("組軍")
	if is_unlocked(state, "banker"):
		icons.append("莊家")
	return icons

static func unlock_hint(state: Dictionary, by_id: Dictionary,
		params: Dictionary) -> String:
	var assets := total_assets(state, by_id, params)
	if not is_unlocked(state, "army"):
		return "總資產達 %d 解鎖組軍（目前 %d）" % [
			unlock_threshold("army", params), assets]
	if not is_unlocked(state, "banker"):
		return "總資產達 %d 解鎖莊家（目前 %d）" % [
			unlock_threshold("banker", params), assets]
	return "身分全解鎖"

## Own opened match: no betting, no chest grabbing (SDD §16.1).
static func can_bet(match_owner: String) -> bool:
	return match_owner != "player"

static func can_grab_chest(match_owner: String) -> bool:
	return match_owner != "player"

## Banker single-bet cap shrinks with total assets.
static func banker_bet_cap(state: Dictionary, event_tier: int,
		by_id: Dictionary, params: Dictionary) -> int:
	var caps: Array = params.get("bet_caps", [100, 500, 2000, 10000])
	var tier_cap := int(caps[clampi(event_tier - 1, 0, caps.size() - 1)])
	var asset_cap := int(floor(float(total_assets(state, by_id, params))
		* float(params.get("banker_cap_asset_frac", 0.05))))
	return clampi(mini(tier_cap, asset_cap),
		int(params.get("min_bet", 10)), tier_cap)

# --- Daily free ticket (1/day, expires same day) ---
static func ensure_free_ticket(state: Dictionary) -> Dictionary:
	var day := int(state.get("day", 1))
	var ticket: Dictionary = state.get("free_ticket", {})
	if int(ticket.get("day", -1)) != day:
		ticket = {"day": day, "available": true, "used": false}
		state["free_ticket"] = ticket
	return ticket

static func free_ticket_available(state: Dictionary) -> bool:
	var ticket := ensure_free_ticket(state)
	return bool(ticket.get("available", false)) \
		and not bool(ticket.get("used", false))

static func use_free_ticket(state: Dictionary,
		params: Dictionary) -> Dictionary:
	if not free_ticket_available(state):
		return {"ok": false, "error": "今日免費券已用或已作廢"}
	var ticket: Dictionary = state["free_ticket"]
	ticket["used"] = true
	ticket["available"] = false
	state["free_ticket"] = ticket
	return {"ok": true,
		"value": int(params.get("free_ticket_value", 50))}
