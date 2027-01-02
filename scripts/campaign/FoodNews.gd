extends RefCounted
## What the player is told of the food on the campaign map (CampaignFood).

const CampaignStateRef = preload("res://scripts/campaign/CampaignState.gd")
const Supply = preload("res://scripts/campaign/CampaignSupply.gd")


## How the army in the province `id` is off: ", food for 12 days", or "" where armies need none.
static func of_an_army(state: CampaignStateRef, id: int) -> String:
	if not state.food.on or state.regiments_of(id).is_empty():
		return ""
	var days: float = state.food.lasts(state, state.regiments_of(id), id)
	if days == INF:
		return ", fed by the land" if Supply.spare(state, id) > 0.0 else ", fed from home"
	return ", no food left" if days < 1.0 else ", food here for %s" % count_of_days(floori(days))


static func count_of_days(n: int) -> String:
	return "1 day" if n == 1 else "%d days" % n


## How much food the province `id` has left: "food 80%", or "" where armies need none.
static func of_a_province(state: CampaignStateRef, id: int) -> String:
	return "food %d%%" % roundi(100.0 * state.food.lies_in(state, id) / state.food.holds(state, id)) \
			if state.food.on else ""


## The roads by which food comes to the army in the province `id` today, each as [from, to]. None where the
## land there feeds it.
static func supply_roads(state: CampaignStateRef, id: int) -> Array:
	var roads: Array = []
	if not state.food.on or Supply.spare(state, id) > 0.0:
		return roads
	var found: Array = Supply.sources(state, state.owner_of(id), id)
	found.reverse()   # the farthest first, so that a road is known to be used before its turn comes
	for s: Dictionary in found:
		if Supply.spare(state, s["id"]) > 0.0 or roads.any(func(road: Array) -> bool: return road[1] == s["id"]):
			roads.append([s["id"], s["by"]])
	return roads


## Draw those roads, a wheel where each begins. `centre` gives the middle of a province.
static func draw_supply(on: CanvasItem, state: CampaignStateRef, id: int, centre: Callable,
		color := Color(0.95, 0.9, 0.55, 0.9), wheel: float = 6.0, above := Vector2(0.0, -32.0)) -> void:
	for road: Array in supply_roads(state, id):
		on.draw_circle(centre.call(road[0]) + above, wheel, color, false, 2.0)
		on.draw_line(centre.call(road[0]) + above, centre.call(road[1]) + above, color, 2.0)


## Of the armies that have run out of food, those of `player`, a line each. All of them are then told of.
static func of_the_hungry(state: CampaignStateRef, player: int) -> String:
	var lines: PackedStringArray = []
	for army: Dictionary in state.food.ran_out:
		if army["faction"] == player:
			lines.append("Your army at %s has no food left. Its men lose heart and go home."
					% state.provinces[army["id"]]["name"])
	state.food.ran_out.clear()
	return "\n".join(lines)
