class_name GuideLooks
extends RefCounted
## How the guide of a block whose men keep on each other looks for a way to its mark (GuideWay). That he
## weighs room against length as he does is the sim's own reading: no source held here says.

## The default for Unit.guide_ample_way.
const AMPLE_WAY := 1.25


## The way of `unit` from `from`, where it stands, to its mark, or to where it halts short of friends who
## stand on that (MarchRoundFriends). He gives the friends and the rock the room the block needs
## whichever way it faces, since it keeps its front where it cannot wheel (WheelRoom), unless that takes
## him much farther round (Unit.guide_ample_way); then only the room of its front, as a block that turns
## onto each leg needs. Where neither leaves a way, he heads for the next turn past the rock all the same
## (Unit.step_past_rock).
static func way(unit: Unit, from: Vector2) -> PackedVector2Array:
	var to: Vector2 = MarchRoundFriends.way(unit, unit.move_target, false, false)[0]
	if to == unit.move_target + ComingOut.off_centre(unit):
		to = unit.move_target   # how far short of it he halts he sees as he comes to it (ComingOut.led_to)
	var close: PackedVector2Array = GuideWay.ways(unit).find(from, to)
	var ample: PackedVector2Array = _ample(unit).find(from, to)
	if not ample.is_empty() and (close.is_empty()
			or length(from, ample) <= length(from, close) * unit.guide_ample_way):
		return ample
	if not close.is_empty():
		return close
	var turn: Vector2 = unit.step_past_rock(to, NarrowWay.extents(unit, 0))
	return PackedVector2Array([to]) if turn == to else PackedVector2Array([turn, to])


## The ways open to `unit` (GuideWay.ways) with room for the block whichever way it faces.
static func _ample(unit: Unit) -> RouteRoundBoxes:
	var out: RouteRoundBoxes = GuideWay.ways(unit)
	out.clearance = out.corner_clearance
	return out


## How long the way from `from` through `points` is.
static func length(from: Vector2, points: PackedVector2Array) -> float:
	var out: float = 0.0
	for to in points:
		out += from.distance_to(to)
		from = to
	return out
