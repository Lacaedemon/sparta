class_name SignalReach
extends RefCounted
## Whether a trumpet call or a raised flag reaches a unit. High ground stops both, and trees hide a
## flag and let a call through: that is our reading of the ground, not a source's. The manuals name dust
## and mist too (Asclepiodotus, Tactics 2.9, keeps a trumpeter for when a signal cannot be seen for
## dust); the battle has neither.


## Settle how `bearer`'s signal gets to `unit`: with the men at once, less the time the sound takes, or
## not at all, when a rider goes instead. Every man hears or sees it himself, so nobody passes it down.
static func settle(bearer: Dictionary, unit: Unit, rules: Dictionary, terrain: Array) -> void:
	var from: Vector2 = bearer["at"]
	var heard: bool = int(bearer["by"]) == OrderCarriage.Reading.TRUMPET
	var away: float = from.distance_to(unit.position)
	if hidden(from, unit.position, heard, terrain) or (heard and away > float(rules["earshot"])):
		bearer["by"] = OrderCarriage.Reading.RIDER
	else:
		bearer["wait"] = away / OrderCarriage.SOUND_SPEED if heard else 0.0


## Whether the ground between `from` and `to` stops the signal.
static func hidden(from: Vector2, to: Vector2, heard: bool, terrain: Array) -> bool:
	for patch in terrain:
		var solid: String = "block" if patch.get("kind", "block") == "block" else "screen"
		var sight: String = patch.get("sight", solid)
		if (sight == "block" or (sight == "screen" and not heard)) \
				and PathField.segment_intersects_rect(from, to, patch["rect"]):
			return true
	return false
