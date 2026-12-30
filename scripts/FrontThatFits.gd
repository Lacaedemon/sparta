class_name FrontThatFits
extends RefCounted
## The front on which a block whose men keep on each other goes to a mark close beside friends or rock, where it could
## not stand with its front the way it goes: close behind a line, say, that it comes to from that line's flank. Its
## leader then has it go by the flank, on the front it has if that gets it there, or else on one square to its way
## (GuideWheel), so that it comes in beside them with its depth and not its whole front. That he does so is the sim's
## own reading: no source held here says how a block was led to such a place.


## The front for the leg from `from` to `to` of a block of extents `half` and bodies `body`, now to `front`: the way it
## goes, unless it could not stand so at the end of it clear of `boxes`. Where no front leaves it clear, one that men
## less than a body too near can press in on will do.
static func on(boxes: Array[KeepOffBox], from: Vector2, to: Vector2, front: Vector2, half: Vector2, body: float) -> Vector2:
	var way: Vector2 = from.direction_to(to)
	for room: float in [body, 0.0]:
		if GuideFlank.is_open(boxes, to, to, way, half, room):
			return way
		if GuideFlank.is_open(boxes, from, to, front, half, room):
			return front
		if GuideFlank.is_open(boxes, to, to, way.orthogonal(), half, room):   # and so on either flank
			return way.orthogonal() if way.orthogonal().dot(front) >= 0.0 else -way.orthogonal()
	return way


## The front for a leg of the way of `unit`, of extents `half`, past the boxes of `ways`: as `on` says of the last, which
## ends where it is to stand (RouteRoundBoxes.ends_at), and the way it goes on any other. Friends who are to march off
## leave it their ground, so that it need not fit beside them. A block told to keep the front of its line does (LineFront).
static func on_leg(unit: Unit, ways: RouteRoundBoxes, from: Vector2, to: Vector2, front: Vector2, half: Vector2) -> Vector2:
	if to != ways.ends_at:
		return from.direction_to(to)
	if LineFront.holds(unit, to - from):
		return unit.current_order.line_front
	return on(ways.boxes.filter(func(b: KeepOffBox) -> bool: return not ways.leaving.has(b)), from, to, front, half,
			unit.soldier_body_radius())


## Whether `unit`, on the front `on_leg` gives it for that leg, goes by the flank, or aslant.
static func by_flank(unit: Unit, ways: RouteRoundBoxes, from: Vector2, to: Vector2, front: Vector2, half: Vector2) -> bool:
	return on_leg(unit, ways, from, to, front, half) != from.direction_to(to)


## `points` from `from`, which `unit` goes past friends and rock (`ways`) on a front of `files`, its last leg ended
## where the block still stands clear of them, on the front it goes that leg on, by the flank, or on the one it has
## now: there its march ends, or it would push at them for good. A leg with no such place on it stays, and so does one
## whose end lies on their own ground, by which it halts already (HaltShort).
static func up_to_there(unit: Unit, from: Vector2, points: PackedVector2Array, ways: RouteRoundBoxes,
		files: int) -> PackedVector2Array:
	var boxes: Array[KeepOffBox] = ways.boxes.filter(func(b: KeepOffBox) -> bool: return not (ways.water + ways.leaving).has(b))
	if points.is_empty() or boxes.is_empty() or boxes.any(func(b: KeepOffBox) -> bool: return b.holds(points[-1])):
		return points
	var start: Vector2 = points[-2] if points.size() > 1 else from
	var half: Vector2 = GuideFlank.along(unit, NarrowWay.extents(unit, files))
	var way: Vector2 = start.direction_to(points[-1])
	var room: float = 0.0   # men can press in by less than a body, but he leads them to no such place of his own choice
	for k in range(ceili(start.distance_to(points[-1]) / GapTurns.STEP)):
		var at: Vector2 = points[-1] - way * k * GapTurns.STEP
		for front: Vector2 in [way, way.orthogonal(), unit.facing]:   # to either flank it takes the same ground
			if GuideFlank.is_open(boxes, at, at, front, half, room):
				return points.slice(0, -1) + PackedVector2Array([at])
		room = unit.soldier_body_radius()
	return points
