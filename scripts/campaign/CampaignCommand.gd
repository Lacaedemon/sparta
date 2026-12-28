extends RefCounted
## What an AI faction's armies do on its turn on the campaign map. Each army that expects to beat
## a foe beside it attacks. The others march to join the strongest army of their own that faces a
## foe, until together they can. Only reads the state: the caller makes the moves.

const CampaignStateRef = preload("res://scripts/campaign/CampaignState.gd")

const STAY := -1


## Of the provinces beside `id` that a foe of its owner holds, the weakest that its army can
## occupy (undefended) or expects to take (CampaignState.expects_to_take), or STAY.
static func attack(state: CampaignStateRef, id: int) -> int:
	var target := STAY
	for n: int in _foes_beside(state, id):
		if (target == STAY or state.weight_of(n) < state.weight_of(target)) and state.expects_to_take(id, n):
			target = n
	return target


## The next province on the shortest way from `id`, through its own country only, to its
## faction's strongest army with a foe beside it. STAY if it is that army, or no way leads there.
static func gather(state: CampaignStateRef, id: int) -> int:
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
					return at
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
