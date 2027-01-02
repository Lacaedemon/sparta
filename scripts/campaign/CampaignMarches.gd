extends RefCounted
## Armies under way between two provinces, while the campaign runs in real time
## (docs/campaign-layer-design.md, "Time model"). A column is a plain Dictionary, {faction, regiments,
## from, to, length_m, gone_m}, and CampaignState.marches holds them all. Only the caller's ticks move them.

const CampaignStateRef = preload("res://scripts/campaign/CampaignState.gd")
const CampaignArmyRef = preload("res://scripts/campaign/CampaignArmy.gd")

## How far each type marches in a day with its baggage, day after day. Foot: 13 to 15 miles, as
## reckoned for Alexander's whole army and for legions on a standard march. Vegetius (1.9) wants 20
## Roman miles, which is a drill. Horse alone went farther; 40 km is a guess.
const KM_A_DAY := {"Spearmen": 22.0, "Infantry": 22.0, "Archers": 22.0, "Cavalry": 40.0}


## Whether the army in `from_id` may march to `to_id`: beside it, and its own side's or a foe's.
static func may_set_out(state: CampaignStateRef, from_id: int, to_id: int) -> bool:
	return state.are_adjacent(from_id, to_id) and not state.regiments_of(from_id).is_empty() \
			and (state.owner_of(to_id) == state.owner_of(from_id)
			or state.at_war(state.owner_of(from_id), state.owner_of(to_id)))


## The army in `from_id` leaves for `to_id`, `length_m` away. Returns its column.
static func set_out(state: CampaignStateRef, from_id: int, to_id: int, length_m: float) -> Dictionary:
	var column := {"faction": state.owner_of(from_id), "regiments": state.regiments_of(from_id),
			"from": from_id, "to": to_id, "length_m": length_m, "gone_m": 0.0}
	state.provinces[from_id]["regiments"] = []
	state.marches.append(column)
	state.sight.look(state)
	return column


## The column goes back the way it came.
static func turn_about(column: Dictionary) -> void:
	var came_from: int = column["from"]
	column["from"] = column["to"]
	column["to"] = came_from
	column["gone_m"] = maxf(0.0, column["length_m"] - column["gone_m"])


## Metres a day: an army goes no faster than its slowest regiment.
static func metres_a_day(regiments: Array, km_a_day: Dictionary = KM_A_DAY) -> float:
	return regiments.reduce(func(slowest: float, r: Dictionary) -> float:
			return minf(slowest, km_a_day[r["type"]]), INF) * 1000.0


static func step(state: CampaignStateRef, days: float, km_a_day: Dictionary = KM_A_DAY) -> void:
	for column: Dictionary in state.marches:
		column["gone_m"] = minf(column["length_m"],
				column["gone_m"] + days * metres_a_day(column["regiments"], km_a_day))


## The next column that has met a foe, or that has arrived, as {column, foe}: `foe` is the column it
## met on the road, or empty. Empty itself if all are still on their way. Of two that meet, `column`
## is that of `leads`, or else the one that has come farther.
static func next_due(state: CampaignStateRef, leads: int = CampaignStateRef.NO_WINNER) -> Dictionary:
	for a: Dictionary in state.marches:
		for b: Dictionary in state.marches:
			if a["from"] == b["to"] and a["to"] == b["from"] and state.at_war(a["faction"], b["faction"]) \
					and a["gone_m"] + b["gone_m"] >= a["length_m"] and a["faction"] != b["faction"] \
					and (a["faction"] == leads or (b["faction"] != leads and a["gone_m"] >= b["gone_m"])):
				return {"column": a, "foe": b}
	for a: Dictionary in state.marches:
		if a["gone_m"] >= a["length_m"]:
			return {"column": a, "foe": {}}
	return {}
