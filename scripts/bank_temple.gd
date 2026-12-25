extends RefCounted
## Bank, temple and insurance (SDD §16.6, Batch F).
## Bank: loan limit 50% of total assets, 1% daily interest settled
## on sleep, 7-day term, then a 3-day collection period at 2%/day
## (the compound-3% variant is unresolved, SDD §17-38); no new
## loans during collection. After collection, forced liquidation
## sells in fixed order - unused items, unformed monsters, formed
## normal, elite, boss - at a discount, only until the debt is
## covered, with a preview list. Selling everything and still
## short means bankruptcy: reset to beggar, unlocks retained.
## Town shows a red collection badge ("催收 X 天"), flashing on
## the last day.
## Temple: trash zone / important zone, name, stars, disappearance
## countdown, revive fee, delay fee; revive keeps stars/level/
## loyalty. Revive fee = 80% of recruit price +10% per star
## (3 stars 110%, 5 stars 130%). Delay fee grows daily, capped at
## 50% of the revive fee over 7 days. Only important-zone monsters
## about to disappear prompt on the town screen.
## Insurance: full cover premium 15% of monster value pays 100%,
## partial premium 8% pays 50%; stronger opponents cost more
## (formula undecided, provisional strength factor).
const Army = preload("res://scripts/army.gd")
const Identity = preload("res://scripts/identity.gd")

static func ensure(state: Dictionary) -> void:
	if typeof(state.get("bank")) != TYPE_DICTIONARY:
		state["bank"] = {}
	if typeof(state["bank"].get("loan")) != TYPE_DICTIONARY:
		state["bank"]["loan"] = {}
	if not state["bank"].has("bankrupt_count"):
		state["bank"]["bankrupt_count"] = 0
	if typeof(state.get("temple")) != TYPE_DICTIONARY:
		state["temple"] = {}
	if typeof(state["temple"].get("dead")) != TYPE_ARRAY:
		state["temple"]["dead"] = []
	if typeof(state.get("insurance")) != TYPE_DICTIONARY:
		state["insurance"] = {}
	if typeof(state["insurance"].get("policies")) != TYPE_DICTIONARY:
		state["insurance"]["policies"] = {}

# ---------- bank ----------
static func loan(state: Dictionary) -> Dictionary:
	ensure(state)
	return state["bank"].get("loan", {})

static func loan_limit(state: Dictionary, by_id: Dictionary,
		params: Dictionary) -> int:
	return int(floor(float(Identity.total_assets(state, by_id, params))
		* float(params.get("loan_limit_frac", 0.50))))

static func loan_status(state: Dictionary,
		params: Dictionary) -> Dictionary:
	var current := loan(state)
	if current.is_empty():
		return {"active": false}
	var day := int(state.get("day", 1))
	var age := day - int(current["borrow_day"])
	var term := int(params.get("loan_term_days", 7))
	var collection := int(params.get("collection_days", 3))
	var phase := "active"
	if age > term + collection:
		phase = "liquidation"
	elif age > term:
		phase = "collection"
	return {"active": true, "phase": phase, "age": age,
		"balance": int(current["balance"]),
		"principal": int(current["principal"]),
		"due_day": int(current["borrow_day"]) + term,
		"days_left": maxi(0, term - age),
		"collection_days_left": maxi(0, term + collection - age),
		"rate": float(params.get("collection_daily_rate", 0.02))
			if phase != "active"
			else float(params.get("loan_daily_rate", 0.01))}

static func borrow(state: Dictionary, amount: int,
		by_id: Dictionary, params: Dictionary) -> Dictionary:
	ensure(state)
	if not loan(state).is_empty():
		var status := loan_status(state, params)
		if str(status["phase"]) == "collection":
			return {"ok": false, "error": "催收期不能再貸款"}
		return {"ok": false, "error": "已有貸款，先還清"}
	var limit := loan_limit(state, by_id, params)
	if amount <= 0 or amount > limit:
		return {"ok": false, "error": "超過貸款額度",
			"limit": limit}
	state["gold"] = int(state.get("gold", 0)) + amount
	state["bank"]["loan"] = {"principal": amount, "balance": amount,
		"borrow_day": int(state.get("day", 1))}
	return {"ok": true, "amount": amount, "limit": limit,
		"due_day": int(state.get("day", 1))
			+ int(params.get("loan_term_days", 7))}

static func repay(state: Dictionary, amount: int) -> Dictionary:
	ensure(state)
	var current := loan(state)
	if current.is_empty():
		return {"ok": false, "error": "沒有貸款"}
	var pay := mini(mini(amount, int(current["balance"])),
		int(state.get("gold", 0)))
	if pay <= 0:
		return {"ok": false, "error": "金幣不足或金額錯誤"}
	state["gold"] = int(state["gold"]) - pay
	current["balance"] = int(current["balance"]) - pay
	var cleared := int(current["balance"]) <= 0
	if cleared:
		state["bank"]["loan"] = {}
	return {"ok": true, "paid": pay, "cleared": cleared,
		"balance": 0 if cleared else int(current["balance"])}

## Red badge for the town bank icon; flashes on the last day.
static func collection_badge(state: Dictionary,
		params: Dictionary) -> Dictionary:
	var status := loan_status(state, params)
	if not bool(status.get("active", false)) \
			or str(status["phase"]) == "active":
		return {"show": false, "text": "", "flashing": false}
	var left := int(status["collection_days_left"])
	return {"show": true, "text": "催收 %d 天" % left,
		"flashing": left <= 1}

## Liquidation order: unused items -> unformed monsters -> formed
## normal (weak/lesser) -> formed elite (strong) -> formed boss.
## Values are discounted; only enough is sold to cover the debt.
static func liquidation_preview(state: Dictionary,
		by_id: Dictionary, params: Dictionary) -> Array:
	ensure(state)
	var frac := float(params.get("liquidation_value_frac", 0.50))
	var formed_uids := {}
	for entry in state.get("formation", []):
		for uid in entry.get("uids", []):
			formed_uids[int(uid)] = true
	var rows: Array = []
	for i in (state.get("inventory", []) as Array).size():
		var item: Dictionary = state["inventory"][i]
		var value := int(item.get("value", 0))
		var type_names := {"card": "干預卡", "food": "食物",
			"ration": "口糧", "fertilizer": "肥料",
			"pesticide": "除蟲劑", "bait": "誘餌",
			"mineral": "礦物", "fish": "魚",
			"fish_material": "魚素材", "slab": "石板",
			"revive_ticket": "復活券", "hourglass": "沙漏",
			"material": "素材"}
		rows.append({"kind": "item", "index": i,
			"label": "未使用道具（%s）" % str(type_names.get(
				str(item.get("type", "")), "道具")),
			"value": int(floor(float(value) * frac)), "order": 0})
	for ind in state.get("army", []):
		var m: Dictionary = by_id.get(str(ind["monster_id"]), {})
		if m.is_empty():
			continue
		var uid := int(ind["uid"])
		var formed := formed_uids.has(uid)
		var tier := str(m["tier"])
		var order := 1
		if formed and tier == "boss":
			order = 4
		elif formed and tier == "strong":
			order = 3
		elif formed:
			order = 2
		rows.append({"kind": "monster", "uid": uid,
			"label": "%s（%s）" % [str(m["name"]),
				"編制內" if formed else "未編入"],
			"value": int(floor(float(Army.individual_value(
				ind, m, params)) * frac)), "order": order})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["order"]) != int(b["order"]):
			return int(a["order"]) < int(b["order"])
		return int(a["value"]) < int(b["value"]))
	return rows

static func liquidate(state: Dictionary, by_id: Dictionary,
		params: Dictionary) -> Dictionary:
	ensure(state)
	var current := loan(state)
	if current.is_empty():
		return {"ok": false, "error": "沒有貸款"}
	var debt := int(current["balance"])
	var preview := liquidation_preview(state, by_id, params)
	var sold_items: Array = []
	var sold_uids: Array = []
	var raised := 0
	var sold_labels: Array = []
	for row in preview:
		if raised >= debt:
			break
		raised += int(row["value"])
		sold_labels.append(str(row["label"]))
		if str(row["kind"]) == "item":
			sold_items.append(int(row["index"]))
		else:
			sold_uids.append(int(row["uid"]))
	var inv: Array = state.get("inventory", [])
	var kept_inv: Array = []
	for i in inv.size():
		if not sold_items.has(i):
			kept_inv.append(inv[i])
	state["inventory"] = kept_inv
	var kept_army: Array = []
	for ind in state.get("army", []):
		if not sold_uids.has(int(ind["uid"])):
			kept_army.append(ind)
	state["army"] = kept_army
	Army._prune_formation(state)
	var gold := int(state.get("gold", 0)) + raised
	var bankrupt := false
	if gold >= debt:
		gold -= debt
	else:
		# Everything sold and still short: bankruptcy reset to
		# beggar; identity unlocks are retained.
		bankrupt = true
		gold = 0
		state["army"] = []
		state["inventory"] = []
		state["formation"] = []
		state["bank"]["bankrupt_count"] = int(
			state["bank"].get("bankrupt_count", 0)) + 1
	state["gold"] = gold
	state["bank"]["loan"] = {}
	return {"ok": true, "debt": debt, "raised": raised,
		"sold": sold_labels, "bankrupt": bankrupt,
		"gold_left": gold}

## Sleep settlement for the bank: daily interest, collection
## warning, forced liquidation after the collection period.
static func daily_update(state: Dictionary, by_id: Dictionary,
		params: Dictionary) -> Dictionary:
	ensure(state)
	var current := loan(state)
	if current.is_empty():
		return {"events": []}
	var status := loan_status(state, params)
	var rate := float(status["rate"])
	var interest := int(ceil(float(int(current["balance"])) * rate))
	current["balance"] = int(current["balance"]) + interest
	var events: Array = ["貸款利息 +%d（餘額 %d）"
		% [interest, int(current["balance"])]]
	var result := {"events": events, "interest": interest,
		"phase": str(status["phase"])}
	if str(status["phase"]) == "collection":
		events.append("銀行催收中！剩 %d 天，期滿強制清算"
			% int(status["collection_days_left"]))
	elif str(status["phase"]) == "liquidation":
		var settled := liquidate(state, by_id, params)
		result["liquidation"] = settled
		if bool(settled.get("bankrupt", false)):
			events.append("強制清算仍不足還款，破產歸零回乞丐（解鎖資格保留）")
		else:
			events.append("強制清算變賣 %d 件湊足欠款 %d"
				% [(settled["sold"] as Array).size(),
					int(settled["debt"])])
	return result

# ---------- temple ----------
static func register_death(state: Dictionary, ind: Dictionary,
		monster: Dictionary, params: Dictionary) -> Dictionary:
	ensure(state)
	var day := int(state.get("day", 1))
	var entry := ind.duplicate(true)
	entry["alive"] = false
	entry["died_day"] = day
	entry["expires_day"] = day \
		+ int(params.get("temple_countdown_days", 7))
	entry["important"] = false
	entry["delay_days_paid"] = 0
	entry["recruit_price"] = Army.recruit_base_price(monster, params)
	entry["tier"] = str(monster["tier"])
	(state["temple"]["dead"] as Array).append(entry)
	var payout := claim_insurance(state, int(ind["uid"]),
		Army.individual_value(ind, monster, params), params)
	return {"ok": true, "uid": int(ind["uid"]),
		"expires_day": int(entry["expires_day"]),
		"insurance_payout": payout}

static func dead_list(state: Dictionary, zone: String = "all") -> Array:
	ensure(state)
	var out: Array = []
	for entry in state["temple"]["dead"]:
		if zone == "important" and not bool(entry.get(
				"important", false)):
			continue
		if zone == "trash" and bool(entry.get("important", false)):
			continue
		out.append(entry)
	return out

static func find_dead(state: Dictionary, uid: int) -> Dictionary:
	for entry in dead_list(state):
		if int(entry["uid"]) == uid:
			return entry
	return {}

static func toggle_important(state: Dictionary, uid: int) -> Dictionary:
	var entry := find_dead(state, uid)
	if entry.is_empty():
		return {"ok": false, "error": "not found"}
	entry["important"] = not bool(entry.get("important", false))
	return {"ok": true, "important": bool(entry["important"])}

static func revive_fee(entry: Dictionary,
		params: Dictionary) -> int:
	var frac := float(params.get("revive_fee_base_frac", 0.80)) \
		+ float(params.get("revive_fee_star_frac", 0.10)) \
		* float(int(entry.get("stars", 0)))
	return int(round(float(int(entry.get("recruit_price", 0))) * frac))

## Delay fee: daily increments grow (weights 1..7), cumulative
## capped at 50% of the revive fee after 7 days.
static func delay_fee_cumulative(entry: Dictionary, waited_days: int,
		params: Dictionary) -> int:
	var cap_days := int(params.get("delay_fee_days", 7))
	var waited := clampi(waited_days, 0, cap_days)
	var weight_sum := 0
	var total_weight := 0
	for d in range(1, cap_days + 1):
		total_weight += d
		if d <= waited:
			weight_sum += d
	var cap := float(revive_fee(entry, params)) \
		* float(params.get("delay_fee_cap_frac", 0.50))
	return int(round(cap * float(weight_sum) / float(total_weight)))

static func revive_cost(state: Dictionary, entry: Dictionary,
		params: Dictionary) -> Dictionary:
	var waited := maxi(0, int(state.get("day", 1))
		- int(entry.get("died_day", 1))
		- int(entry.get("delay_days_paid", 0)))
	var fee := revive_fee(entry, params)
	var delay := delay_fee_cumulative(entry, waited, params)
	return {"fee": fee, "delay_fee": delay, "total": fee + delay,
		"waited_days": waited,
		"days_left": maxi(0, int(entry.get("expires_day", 0))
			- int(state.get("day", 1)))}

## Pay delay fee to push the disappearance countdown back.
static func pay_delay(state: Dictionary, uid: int, days: int,
		params: Dictionary) -> Dictionary:
	var entry := find_dead(state, uid)
	if entry.is_empty() or days <= 0:
		return {"ok": false, "error": "not found"}
	var cost := revive_cost(state, entry, params)
	var delay_due := int(cost["delay_fee"])
	if int(state.get("gold", 0)) < delay_due:
		return {"ok": false, "error": "金幣不足", "price": delay_due}
	state["gold"] = int(state["gold"]) - delay_due
	entry["delay_days_paid"] = int(entry.get("delay_days_paid", 0)) \
		+ int(cost["waited_days"]) + days
	entry["expires_day"] = int(entry["expires_day"]) + days
	return {"ok": true, "paid": delay_due,
		"expires_day": int(entry["expires_day"])}

static func revive(state: Dictionary, uid: int,
		params: Dictionary, use_ticket: bool = false) -> Dictionary:
	ensure(state)
	var entry := find_dead(state, uid)
	if entry.is_empty():
		return {"ok": false, "error": "神殿沒有這隻怪物"}
	if int(state.get("day", 1)) > int(entry["expires_day"]):
		return {"ok": false, "error": "已消失，無法復活"}
	var cost := revive_cost(state, entry, params)
	var due := int(cost["total"])
	var ticket_used := false
	if use_ticket:
		var tier_key: String = {"weak": "normal", "lesser": "normal",
			"strong": "elite", "boss": "boss"}.get(
			str(entry.get("tier", "weak")), "normal")
		var inv: Array = state.get("inventory", [])
		for i in inv.size():
			if str(inv[i].get("type", "")) == "revive_ticket" \
					and str(inv[i].get("tier", "")) == tier_key:
				inv.remove_at(i)
				state["inventory"] = inv
				ticket_used = true
				due = int(cost["delay_fee"])
				break
		if not ticket_used:
			return {"ok": false, "error": "沒有對應復活券"}
	if int(state.get("gold", 0)) < due:
		return {"ok": false, "error": "金幣不足", "price": due}
	state["gold"] = int(state["gold"]) - due
	var ind := entry.duplicate(true)
	for key in ["died_day", "expires_day", "important",
			"delay_days_paid", "recruit_price", "tier"]:
		ind.erase(key)
	ind["alive"] = true
	ind["stamina"] = 50
	var army: Array = state.get("army", [])
	army.append(ind)
	state["army"] = army
	var kept: Array = []
	for dead in state["temple"]["dead"]:
		if int(dead["uid"]) != uid:
			kept.append(dead)
	state["temple"]["dead"] = kept
	return {"ok": true, "uid": uid, "paid": due,
		"ticket_used": ticket_used, "stars": int(ind["stars"]),
		"loyalty": int(ind["loyalty"])}

## Hourglass: +3 days on one temple countdown.
static func use_hourglass(state: Dictionary, uid: int,
		params: Dictionary) -> Dictionary:
	var entry := find_dead(state, uid)
	if entry.is_empty():
		return {"ok": false, "error": "神殿沒有這隻怪物"}
	var inv: Array = state.get("inventory", [])
	for i in inv.size():
		if str(inv[i].get("type", "")) == "hourglass":
			inv.remove_at(i)
			state["inventory"] = inv
			entry["expires_day"] = int(entry["expires_day"]) \
				+ int(params.get("hourglass_extend_days", 3))
			return {"ok": true,
				"expires_day": int(entry["expires_day"])}
	return {"ok": false, "error": "沒有延時沙漏"}

## Important-zone monsters about to disappear (town prompt only).
static func expiring_important(state: Dictionary) -> Array:
	var day := int(state.get("day", 1))
	var out: Array = []
	for entry in dead_list(state, "important"):
		if int(entry["expires_day"]) - day <= 1:
			out.append(entry)
	return out

static func temple_daily_update(state: Dictionary) -> Dictionary:
	ensure(state)
	var day := int(state.get("day", 1))
	var kept: Array = []
	var expired: Array = []
	for entry in state["temple"]["dead"]:
		if day > int(entry["expires_day"]):
			expired.append(int(entry["uid"]))
		else:
			kept.append(entry)
	state["temple"]["dead"] = kept
	return {"expired_uids": expired}

# ---------- insurance ----------
static func premium(ind: Dictionary, monster: Dictionary,
		plan: String, opponent_strength: float,
		params: Dictionary) -> int:
	var value := float(Army.individual_value(ind, monster, params))
	var rate := float(params.get("insurance_full_premium", 0.15)) \
		if plan == "full" \
		else float(params.get("insurance_partial_premium", 0.08))
	var factor := clampf(opponent_strength, 0.8, 2.0)
	return maxi(1, int(round(value * rate * factor)))

static func buy_insurance(state: Dictionary, uid: int, plan: String,
		opponent_strength: float, by_id: Dictionary,
		params: Dictionary) -> Dictionary:
	ensure(state)
	if plan not in ["full", "partial"]:
		return {"ok": false, "error": "unknown plan"}
	var ind := Army.find_individual(state.get("army", []), uid)
	if ind.is_empty():
		return {"ok": false, "error": "找不到怪物"}
	var monster: Dictionary = by_id.get(str(ind["monster_id"]), {})
	var price := premium(ind, monster, plan, opponent_strength, params)
	if int(state.get("gold", 0)) < price:
		return {"ok": false, "error": "金幣不足", "price": price}
	state["gold"] = int(state["gold"]) - price
	state["insurance"]["policies"][str(uid)] = {"plan": plan,
		"premium": price, "day": int(state.get("day", 1)),
		"opponent_strength": opponent_strength}
	return {"ok": true, "premium": price, "plan": plan}

static func claim_insurance(state: Dictionary, uid: int,
		monster_value: int, params: Dictionary) -> int:
	ensure(state)
	var policies: Dictionary = state["insurance"]["policies"]
	var policy: Dictionary = policies.get(str(uid), {})
	if policy.is_empty():
		return 0
	policies.erase(str(uid))
	var payout := monster_value if str(policy["plan"]) == "full" \
		else int(floor(float(monster_value)
			* float(params.get("insurance_partial_payout", 0.50))))
	state["gold"] = int(state.get("gold", 0)) + payout
	return payout
