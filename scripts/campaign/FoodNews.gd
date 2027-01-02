extends RefCounted
## What the player is told of the food on the campaign map (CampaignFood).

const CampaignStateRef = preload("res://scripts/campaign/CampaignState.gd")


## How the army in the province `id` is off: ", food for 12 days", or "" where armies need none.
static func of_an_army(state: CampaignStateRef, id: int) -> String:
	if not state.food.on or state.regiments_of(id).is_empty():
		return ""
	var days: float = state.food.lasts(state, state.regiments_of(id), id)
	if days == INF:
		return ", fed by the land"
	return ", no food left" if days < 1.0 else ", food here for %s" % count_of_days(floori(days))


static func count_of_days(n: int) -> String:
	return "1 day" if n == 1 else "%d days" % n


## How much food the province `id` has left: "food 80%", or "" where armies need none.
static func of_a_province(state: CampaignStateRef, id: int) -> String:
	return "food %d%%" % roundi(100.0 * state.food.lies_in(state, id)
			/ (state.food.full_days * state.food.grown(state, id))) if state.food.on else ""


## Of the armies that have run out of food, those of `player`, a line each. All of them are then told of.
static func of_the_hungry(state: CampaignStateRef, player: int) -> String:
	var lines: PackedStringArray = []
	for army: Dictionary in state.food.ran_out:
		if army["faction"] == player:
			lines.append("Your army at %s has no food left. Its men lose heart and go home."
					% state.provinces[army["id"]]["name"])
	state.food.ran_out.clear()
	return "\n".join(lines)
