extends RefCounted
## The campaign in real time, a tick at a time: armies march, each computer faction looks to its
## armies every few days, every day all of them eat, and a round of days brings every faction what the end of a turn does.
## The ticks alone decide, so the same orders on the same ticks make the same war at any speed.

const CampaignStateRef = preload("res://scripts/campaign/CampaignState.gd")
const Command = preload("res://scripts/campaign/CampaignCommand.gd")
const Marches = preload("res://scripts/campaign/CampaignMarches.gd")

## A turn's worth of days: about what an army needs to the next province, as it did in a turn.
var days_in_a_round: int = 10
## How often a computer faction gives orders. Each has its own day for it.
var days_between_orders: int = 2
var km_a_day: Dictionary = Marches.KM_A_DAY

var _ticks_per_day: int
var _distance_m: Callable   # (from_id, to_id) -> the length of the road between two provinces


func _init(ticks_per_day: int, distance_m: Callable) -> void:
	_ticks_per_day = ticks_per_day
	_distance_m = distance_m


## One tick, the `tick`th. `player` gives his own orders, and so is passed over. Returns
## {men (who joined his armies), news (what other factions declared)}; what is due for the columns
## that arrived is the caller's to settle (CampaignMarches.next_due).
func step(state: CampaignStateRef, tick: int, player: int) -> Dictionary:
	var told := {"men": 0, "news": []}
	Marches.step(state, 1.0 / _ticks_per_day, km_a_day)
	if tick % _ticks_per_day == 0:
		state.food.day(state)
	for faction: int in range(state.faction_names.size()):
		var turn_of_his: int = days_between_orders * _ticks_per_day * faction / state.faction_names.size()
		if faction != player and tick % (days_between_orders * _ticks_per_day) == turn_of_his:
			_give_orders(state, faction)
	if tick % (days_in_a_round * _ticks_per_day) == 0:
		for faction: int in range(state.faction_names.size()):
			if faction != player:
				told["news"].append_array(state.run_ai_diplomacy(faction))
		told["men"] = state.end_round(player)
	return told


func _give_orders(state: CampaignStateRef, faction: int) -> void:
	for orders: Callable in Command.orders():
		for id: int in state.provinces:
			if state.owner_of(id) != faction or state.regiments_of(id).is_empty() or _foe_is_coming(state, id):
				continue
			var to: int = orders.call(state, id)
			if to != Command.STAY and Marches.may_set_out(state, id, to):
				Marches.set_out(state, id, to, _distance_m.call(id, to))


## Whether a foe is on his way to the province `id`: its army then waits for him on its own ground.
static func _foe_is_coming(state: CampaignStateRef, id: int) -> bool:
	return state.marches.any(func(column: Dictionary) -> bool:
			return column["to"] == id and state.at_war(column["faction"], state.owner_of(id)))


## Send the army of `from_id` to `to_id`, as the player orders it.
func send(state: CampaignStateRef, from_id: int, to_id: int) -> Dictionary:
	return Marches.set_out(state, from_id, to_id, _distance_m.call(from_id, to_id))
