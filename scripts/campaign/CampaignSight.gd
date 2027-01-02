extends RefCounted
## What each faction knows of the provinces on the campaign map (docs/fog-of-war-design.md, phase 4).
## It sees a province that it owns and every province beside one of its armies, and from an army on
## the march the two provinces that it goes between. Of one it saw before
## it remembers who held it, with how strong an army, and in which turn. Of any other it knows neither.
## The land itself is no secret: its name, its borders and its country are on the map.

const CampaignStateRef = preload("res://scripts/campaign/CampaignState.gd")

enum Seen { NOW, BEFORE, NEVER }

const NOBODY := -1

var _known: Dictionary = {}   # faction -> {province id -> {owner, army, turn}} as it last saw it


## Whether `faction` has the province `id` in sight.
static func sees(state: CampaignStateRef, faction: int, id: int) -> bool:
	return state.owner_of(id) == faction or state.adjacency[id].any(func(n: int) -> bool:
			return state.owner_of(n) == faction and not state.regiments_of(n).is_empty()) \
			or state.marches.any(func(column: Dictionary) -> bool:
			return column["faction"] == faction and id in [column["from"], column["to"]])


## Every faction takes note of all that it has in sight. After a fight or a march into the province
## `taken`, `loser` learns how it stands too: its men who got away tell whose it is now.
func look(state: CampaignStateRef, loser: int = NOBODY, taken: int = NOBODY) -> void:
	for faction: int in range(state.faction_names.size()):
		for id: int in state.provinces:
			if sees(state, faction, id) or (faction == loser and id == taken):
				var as_it_stands: Dictionary = now(state, id)
				as_it_stands.erase("seen")
				_known.get_or_add(faction, {})[id] = as_it_stands


## What `faction` knows of the province `id`: {seen (a Seen), owner, army, turn}. The owner is NOBODY
## and the army 0 where it never saw them.
func of(state: CampaignStateRef, faction: int, id: int) -> Dictionary:
	if sees(state, faction, id):
		return now(state, id)
	var seen: Dictionary = _known.get(faction, {})
	if not seen.has(id):
		return {"seen": Seen.NEVER, "owner": NOBODY, "army": 0, "turn": 0}
	return seen[id].merged({"seen": Seen.BEFORE})


## The province `id` as it stands.
static func now(state: CampaignStateRef, id: int) -> Dictionary:
	return {"seen": Seen.NOW, "owner": state.owner_of(id), "army": state.army_of(id), "turn": state.turn}


## What a battle fought out carries across the change of scene, and back (CampaignState.snapshot).
func snapshot() -> Dictionary:
	return _known.duplicate(true)


func restore(known: Dictionary) -> void:
	_known = known.duplicate(true)
