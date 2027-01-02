extends RefCounted
## Food that is carted to an army from home (docs/campaign-layer-design.md, "Logistics"). Every province
## that its faction holds sends what its land grows beyond what the army there eats. The carts go by the
## faction's own provinces only, and the oxen eat on every road. A road that a foe's army marches on is
## closed to them, and that is how a supply line is cut.

const CampaignStateRef = preload("res://scripts/campaign/CampaignState.gd")


## What the province `id` can send away today, in rations.
static func spare(state: CampaignStateRef, id: int) -> float:
	return maxf(0.0, state.food.grown(state, id) - state.food.eaten(state.regiments_of(id)))


static func spares(state: CampaignStateRef) -> Dictionary:
	var out: Dictionary = {}
	for id: int in state.provinces:
		out[id] = spare(state, id)
	return out


## Whether carts of `faction` can go by the road between two provinces side by side.
static func is_open(state: CampaignStateRef, faction: int, a: int, b: int) -> bool:
	return not state.marches.any(func(column: Dictionary) -> bool:
			return state.at_war(faction, column["faction"]) and [column["from"], column["to"]] in [[a, b], [b, a]])


## The provinces that can send food to an army of `faction` in `id`, the nearest first, each as
## {id, by (the next province on its way), share (how much of a load arrives)}.
static func sources(state: CampaignStateRef, faction: int, id: int) -> Array:
	var found: Array = [{"id": id, "by": id, "share": 1.0}]
	var seen: Dictionary = {id: true}
	for at: Dictionary in found:   # grows as it goes, ring by ring
		for n: int in state.adjacency[at["id"]]:
			if not seen.has(n) and state.owner_of(n) == faction and is_open(state, faction, at["id"], n):
				seen[n] = true
				found.append({"id": n, "by": at["id"], "share": at["share"] * state.food.arrives})
	return found.slice(1)


## The rations a day that an army of `faction` in `id` can be sent, if nobody else is.
static func inflow(state: CampaignStateRef, faction: int, id: int) -> float:
	return sources(state, faction, id).reduce(func(sum: float, s: Dictionary) -> float:
			return sum + s["share"] * spare(state, s["id"]), 0.0)


## Brings the army `regiments` of `faction` in `id` what its land does not grow for them, out of `to_send`
## (province id -> what it still has to send today), and returns the rations that arrive.
static func bring(state: CampaignStateRef, faction: int, id: int, regiments: Array, to_send: Dictionary) -> float:
	var arrived: float = 0.0
	var wanted: float = state.food.eaten(regiments) - state.food.grown(state, id)
	if wanted <= 0.0 or state.food.arrives <= 0.0:
		return arrived
	for s: Dictionary in sources(state, faction, id):
		var load_sent: float = minf(minf(to_send[s["id"]], state.food.lies_in(state, s["id"])), (wanted - arrived) / s["share"])
		to_send[s["id"]] -= load_sent
		state.food.left[s["id"]] = state.food.lies_in(state, s["id"]) - load_sent
		arrived += load_sent * s["share"]
	return arrived
