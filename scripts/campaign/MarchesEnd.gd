extends RefCounted
## What comes of a column that has arrived, or met a foe on the road (CampaignMarches.next_due). Each
## function returns a result as CampaignState.move_or_attack does, with the `faction` that marched and
## whether they met `on_the_road`.

const CampaignStateRef = preload("res://scripts/campaign/CampaignState.gd")
const CampaignArmyRef = preload("res://scripts/campaign/CampaignArmy.gd")
const Marches = preload("res://scripts/campaign/CampaignMarches.gd")


## Whether there is a fight in it: a foe on the road, or an army that holds the province against it.
static func is_a_fight(state: CampaignStateRef, due: Dictionary) -> bool:
	var to_id: int = due["column"]["to"]
	return not due["foe"].is_empty() or (state.at_war(due["column"]["faction"], state.owner_of(to_id))
			and not state.regiments_of(to_id).is_empty())


## The foe's regiments in that fight.
static func foes(state: CampaignStateRef, due: Dictionary) -> Array:
	return state.regiments_of(due["column"]["to"]) if due["foe"].is_empty() else due["foe"]["regiments"]


## Settle on the map whatever is due: an army joins its own, marches into a province that nobody
## holds, turns back from one at peace, or fights. With peace at both ends of its road it scatters.
static func settle(state: CampaignStateRef, due: Dictionary) -> Dictionary:
	var column: Dictionary = due["column"]
	if is_a_fight(state, due):
		return fought(state, due, state.fight_on_the_map(column["regiments"], foes(state, due),
				state.edge_of_an_attack(column["from"], column["to"]) if due["foe"].is_empty() else 1.0,
				CampaignStateRef.DEFENDER_BONUS if due["foe"].is_empty() else 1.0))
	var result: Dictionary = _result(state, due)
	if state.owner_of(column["to"]) == column["faction"]:
		state.regiments_of(column["to"]).append_array(column["regiments"])
		result["reinforced"] = true
	elif state.at_war(column["faction"], state.owner_of(column["to"])):
		state.take(column["to"], column["faction"], column["regiments"], [])
	else:
		result["ok"] = false
		if state.owner_of(column["from"]) == column["faction"] or state.at_war(column["faction"], state.owner_of(column["from"])):
			Marches.turn_about(column)
			return result
		result["scattered"] = true   # no country of its own behind it, and none to fight for before it
	state.marches.erase(column)
	state.sight.look(state, result["defender_owner"], column["to"])
	return result


## Apply a decided fight, `outcome` as CampaignState.resolve_attack takes it. The winners go on, or
## hold the province. Beaten men turn back the way they came, or fall back from the province.
static func fought(state: CampaignStateRef, due: Dictionary, outcome: Dictionary) -> Dictionary:
	var column: Dictionary = due["column"]
	var foe: Dictionary = due["foe"]
	var won: bool = outcome["attacker_won"]
	var result: Dictionary = _result(state, due)
	column["regiments"] = outcome["attacker"]
	result.merge({"combat": true, "attacker_won": won, "seconds": float(outcome.get("seconds", 0.0)),
			"attacker_men": CampaignArmyRef.men(outcome["attacker"]),
			"defender_men": CampaignArmyRef.men(outcome["defender"])}, true)
	if not won:
		result["fell_back_to"] = _turns_back(state, column)
	if not foe.is_empty():
		foe["regiments"] = outcome["defender"]
		if won:
			result["fell_back_to"] = _turns_back(state, foe)
	elif won:
		result["fell_back_to"] = state.take(column["to"], column["faction"], column["regiments"], outcome["defender"])
		result["defender_men"] = 0 if result["fell_back_to"] == CampaignStateRef.NOWHERE else result["defender_men"]
		state.marches.erase(column)
	else:
		state.provinces[result["to"]]["regiments"] = outcome["defender"]
	state.sight.look(state, result["defender_owner"] if won else column["faction"], result["to"])
	return result


## Beaten on the road or at its end, a column goes back. Returns where to, or NOWHERE if it is gone.
static func _turns_back(state: CampaignStateRef, column: Dictionary) -> int:
	if column["regiments"].is_empty():
		state.marches.erase(column)
		return CampaignStateRef.NOWHERE
	Marches.turn_about(column)
	return column["to"]


static func _result(state: CampaignStateRef, due: Dictionary) -> Dictionary:
	var column: Dictionary = due["column"]
	return {"ok": true, "combat": false, "reinforced": false, "attacker_won": true, "from": column["from"],
			"to": column["to"], "faction": column["faction"], "on_the_road": not due["foe"].is_empty(),
			"defender_owner": state.owner_of(column["to"]) if due["foe"].is_empty() else due["foe"]["faction"],
			"fell_back_to": CampaignStateRef.NOWHERE, "seconds": 0.0}
