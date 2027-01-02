extends RefCounted
## What the player is told and shown of armies on the march (CampaignMarches, MarchesEnd).

const CampaignStateRef = preload("res://scripts/campaign/CampaignState.gd")
const CampaignArmyRef = preload("res://scripts/campaign/CampaignArmy.gd")
const Marches = preload("res://scripts/campaign/CampaignMarches.gd")


## What came of a march, as `player` hears it: "" where he had no part in it.
static func came_of_it(state: CampaignStateRef, result: Dictionary, player: int) -> String:
	var ours: bool = result["faction"] == player
	if not ours and result["defender_owner"] != player:
		return ""
	var place: String = state.provinces[result["to"]]["name"]
	if result.get("scattered", false):
		return "Your army has no country left to go back to, and scatters at %s." % place
	if not result["ok"]:
		return "Your army turns back from %s, where you are at peace." % place
	if result["reinforced"]:
		return "Your army has joined the others in %s." % place
	var foe: String = state.faction_names[result["defender_owner"] if ours else result["faction"]]
	if not result["combat"]:
		return "Your army holds %s, which nobody defended." % place if ours \
				else "%s marched into %s, which nobody defended." % [foe, place]
	var won: bool = result["attacker_won"] == ours
	var side: String = "attacker_men" if ours else "defender_men"
	return "Your army %s %s %s with %s left; %s" % ["beat" if won else "lost to", foe,
			("on the road to %s" if result["on_the_road"] else "at %s") % place, CampaignArmyRef.count_label(result[side]),
			_of_the_beaten(state, result, "they" if won else "it")]


static func _of_the_beaten(state: CampaignStateRef, result: Dictionary, who: String) -> String:
	if result["fell_back_to"] == CampaignStateRef.NOWHERE:
		return "%s %s destroyed." % [who, "are" if who == "they" else "is"]
	return "%s %s back to %s." % [who, "fall" if who == "they" else "falls", state.provinces[result["fell_back_to"]]["name"]]


## How long `column` still has to go, in whole days.
static func days_left(column: Dictionary) -> int:
	return ceili((column["length_m"] - column["gone_m"]) / Marches.metres_a_day(column["regiments"]))


## Where on the map a column is, `centre` giving the middle of a province.
static func place_of(column: Dictionary, centre: Callable) -> Vector2:
	return centre.call(column["from"]).lerp(centre.call(column["to"]), column["gone_m"] / maxf(column["length_m"], 1.0))


## Draw a column: its road ahead, an arrowhead in its faction's color `size` across, and its strength.
static func draw(on: CanvasItem, column: Dictionary, color: Color, centre: Callable, size: float = 11.0) -> void:
	var at: Vector2 = place_of(column, centre)
	var ahead: Vector2 = centre.call(column["to"])
	on.draw_dashed_line(at, ahead, Color(1, 1, 0.85, 0.8), 2.0, 8.0)
	var along: Vector2 = (ahead - centre.call(column["from"])).normalized() * size
	var head := PackedVector2Array([at + along, at - along + along.orthogonal(), at - along - along.orthogonal()])
	on.draw_colored_polygon(head, color)
	on.draw_polyline(head + PackedVector2Array([head[0]]), Color.WHITE, 1.5)
	var army: String = str(CampaignArmyRef.strength(column["regiments"]))
	on.draw_string_outline(ThemeDB.fallback_font, at + Vector2(size + 3.0, -size * 0.5), army,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 5, Color(0, 0, 0, 0.8))
	on.draw_string(ThemeDB.fallback_font, at + Vector2(size + 3.0, -size * 0.5), army,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 1, 0.85))
