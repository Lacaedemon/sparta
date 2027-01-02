extends RefCounted
## What an AI faction's armies do on its turn on the campaign map. Each army that expects to beat
## a foe beside it attacks. The others march to join the strongest army of their own that faces a
## foe, until together they can. Where armies need food (CampaignFood), one that soon has none left first
## goes where there is more, and they gather only where they can live. Only reads the state: the caller
## makes the moves.

const CampaignStateRef = preload("res://scripts/campaign/CampaignState.gd")

const STAY := -1
## How many days of food are so few that an army looks for more, and how many an army has to find where it
## goes to join another. Our own figures.
const TOO_FEW_DAYS := 12.0
const ENOUGH_DAYS := 20.0


## What a faction's armies are to do, in order: all of them the first, then all the second, and so on. Each
## is called with the state and the province an army is in, and returns where it goes, or STAY.
static func orders() -> Array[Callable]:
	return [attack, seek_food, gather]


## Of the provinces beside `id` that a foe of its owner holds, the weakest that its army can
## occupy (undefended) or expects to take (CampaignState.expects_to_take), or STAY.
static func attack(state: CampaignStateRef, id: int) -> int:
	var target := STAY
	for n: int in _foes_beside(state, id):
		if (target == STAY or state.weight_of(n) < state.weight_of(target)) and state.expects_to_take(id, n):
			target = n
	return target


## The province of its own beside `id` where its army can live the longest, with the army already there,
## if it has `too_few` days of food left where it is and would have more there. STAY if not.
static func seek_food(state: CampaignStateRef, id: int, too_few: float = TOO_FEW_DAYS) -> int:
	var best := STAY
	var longest: float = state.food.lasts(state, state.regiments_of(id), id)
	if not state.food.on or longest > too_few:
		return STAY
	for n: int in state.adjacency[id]:
		if state.owner_of(n) == state.owner_of(id) and _days_together(state, id, n) > longest:
			longest = _days_together(state, id, n)
			best = n
	return best


## For how many days the army of `id` and that of `to` could live together in `to`.
static func _days_together(state: CampaignStateRef, id: int, to: int) -> float:
	return state.food.lasts(state, state.regiments_of(id) + state.regiments_of(to), to)


## The next province on the shortest way from `id`, through its own country only, to its
## faction's strongest army with a foe beside it. STAY if it is that army, if no way leads there, or if
## they would not have `enough` days of food there.
static func gather(state: CampaignStateRef, id: int, enough: float = ENOUGH_DAYS) -> int:
	var muster := _muster(state, state.owner_of(id))
	if muster == STAY or muster == id:
		return STAY
	# Search outward from the army to join, so the first step found is on a shortest way.
	var seen: Dictionary = {muster: true}
	var ring: Array = [muster]
	while not ring.is_empty():
		var beyond: Array = []
		for at: int in ring:
			for n: int in state.adjacency[at]:
				if n == id:
					return STAY if state.food.on and _days_together(state, id, at) < enough else at
				if not seen.has(n) and state.owner_of(n) == state.owner_of(id):
					seen[n] = true
					beyond.append(n)
		ring = beyond
	return STAY


## The province of the faction's strongest army with a foe beside it, or STAY if none has one.
static func _muster(state: CampaignStateRef, faction: int) -> int:
	var best := STAY
	for id: int in state.provinces:
		if state.owner_of(id) == faction and state.army_of(id) > 0 and not _foes_beside(state, id).is_empty() \
				and (best == STAY or state.weight_of(id) > state.weight_of(best)):
			best = id
	return best


static func _foes_beside(state: CampaignStateRef, id: int) -> Array:
	return state.adjacency[id].filter(func(n: int) -> bool: return state.at_war(state.owner_of(id), state.owner_of(n)))
