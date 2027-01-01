class_name SignalReach
extends RefCounted
## Whether a trumpet call or a raised flag reaches a unit. High ground stops both, and trees hide a
## flag and let a call through: that is our reading of the ground, not a source's. The manuals name dust
## and mist too (Asclepiodotus, Tactics 2.9, keeps a trumpeter for when a signal cannot be seen for
## dust); the battle has neither.


## Whether an order that goes `by` this reading of OrderCarriage is a signal, with the men at once.
static func is_signal(by: int) -> bool:
	return by == OrderCarriage.Reading.TRUMPET or by == OrderCarriage.Reading.FLAG


## Whether the signal `by` given at `from` reaches men at `to`.
static func reaches(by: int, from: Vector2, to: Vector2, rules: Dictionary, terrain: Array) -> bool:
	var heard: bool = by == OrderCarriage.Reading.TRUMPET
	return not hidden(from, to, heard, terrain) \
			and not (heard and from.distance_to(to) > float(rules["earshot"]))


## The seconds the signal takes to the men, who each hear or see it, so nobody passes it down: the
## time the sound takes, or none for a flag.
static func time_to(by: int, from: Vector2, to: Vector2) -> float:
	return from.distance_to(to) / OrderCarriage.SOUND_SPEED \
			if by == OrderCarriage.Reading.TRUMPET else 0.0


## Whether the ground between `from` and `to` stops the signal.
static func hidden(from: Vector2, to: Vector2, heard: bool, terrain: Array) -> bool:
	for patch in terrain:
		var solid: String = "block" if patch.get("kind", "block") == "block" else "screen"
		var sight: String = patch.get("sight", solid)
		if (sight == "block" or (sight == "screen" and not heard)) \
				and PathField.segment_intersects_rect(from, to, patch["rect"]):
			return true
	return false
