class_name GapTurns
extends RefCounted
## Where the guide of a block on a front narrowed for a gap turns before it and beyond it (GuideGap). The
## block is a deep column then, and wheels on the leader of its flank file (GuideWheel), which carries its
## middle aside. So he turns far enough short of the gap, and far enough to one side, to bring it round square
## to the gap and in line with it, and goes straight on beyond till it can wheel clear. With no room to wheel it
## would go in by its flank, its long side across the gap.

## How far apart the places are that he weighs for a turn.
const STEP := 10.0   # tuned in wu
## The room he allows for beside his men there, in body radii: a block comes to a turn a little off its line.
const SPARE := 2.0


## The way of `unit` from `from` through `points` on a front of `files`: each turn moved back along the leg
## after it, or on along the leg before it, by the least that leaves the block room to wheel there clear of
## every box of `ways`, or to go off with its front kept. A turn with no such place near stays, or the way is
## none, if it is to have room at `all_of_them`. Too close up behind others to go off, it goes back first.
static func with_room(unit: Unit, ways: RouteRoundBoxes, from: Vector2, points: PackedVector2Array,
		files: int, all_of_them: bool = false) -> PackedVector2Array:
	var half: Vector2 = NarrowWay.extents(unit, files)
	# Its files fall back behind its front rank, so its middle comes to stand farther back.
	from -= unit.facing * maxf(0.0, half.y - unit._formation_local_half_extents().y)
	var out: PackedVector2Array = points.duplicate()
	if not out.is_empty() and not _goes_off(unit, ways, from, out[0], half):
		var back: Vector2 = _back(unit, ways, from, out[0], half)
		if back.is_finite():
			out.insert(0, back)
		elif all_of_them:
			return PackedVector2Array()
	var front: Vector2 = unit.facing
	var before: Vector2 = from
	for i in range(out.size() - 1):
		if _wheels(unit, ways, before, out[i], front, half):
			front = before.direction_to(out[i])
		var legs: Array[Vector2] = [before, out[i], out[i + 1]]
		var wheels: bool = _wheels(unit, ways, out[i], out[i + 1], front, half)
		var place: Vector2 = _place(ways, legs, front, half, unit.soldier_body_radius()) if wheels \
				else GuideFlank.past(ways.boxes, legs, front, half, unit.soldier_body_radius())
		if place.is_finite():
			out[i] = place
		elif all_of_them:
			return PackedVector2Array()
		before = out[i] + (_aside(front, front.angle_to(legs[2] - legs[1]), half) if wheels else Vector2.ZERO)
	if out.size() > 1 and from.distance_to(out[0]) <= unit.guide_reach():
		out.remove_at(0)   # he stands there already
	return out


## Whether the block, its front to `front`, wheels onto the leg from `from` to `to` (GuideWheel).
static func _wheels(unit: Unit, ways: RouteRoundBoxes, from: Vector2, to: Vector2, front: Vector2, half: Vector2) -> bool:
	return absf(front.angle_to(to - from)) > unit.guide_wheel_least \
			and from.distance_to(to) > unit.guide_wheel_worth * 2.0 * unit.corner_clearance(half) \
			or GuideFlank.must_wheel(ways.boxes, from, to, front, half, unit.soldier_body_radius())


## Whether the block, faced as it is, can go off from `from` to `to`: wheeling, or with its front kept.
static func _goes_off(unit: Unit, ways: RouteRoundBoxes, from: Vector2, to: Vector2, half: Vector2) -> bool:
	var turn: float = unit.facing.angle_to(to - from)
	return GuideFlank.is_open(ways.boxes, from, to, unit.facing, half, unit.soldier_body_radius()) \
			or _wheels(unit, ways, from, to, unit.facing, half) \
			and WheelRoom.swings(ways.boxes, from, unit.facing, half + Vector2.ONE * unit.soldier_body_radius(),
			_hinge(unit.facing, turn, half), turn)


## How far straight back from `from` the block goes before it can go off to `to`, or INF.
static func _back(unit: Unit, ways: RouteRoundBoxes, from: Vector2, to: Vector2, half: Vector2) -> Vector2:
	for k in range(1, ceili(2.0 * half.length() / STEP) + 1):
		var at: Vector2 = from - unit.facing * k * STEP
		if not KeptWay.is_open(ways, from, PackedVector2Array([at])):
			break
		if _goes_off(unit, ways, at, to, half):
			return at
	return Vector2.INF


## Whom, off its middle, such a block wheels on by `turn`: the leader of the file on that flank.
static func _hinge(front: Vector2, turn: float, half: Vector2) -> Vector2:
	return front * half.y + SoldierFollow.right_of(front) * half.x * signf(turn)


## What that wheel carries its middle by.
static func _aside(front: Vector2, turn: float, half: Vector2) -> Vector2:
	return _hinge(front, turn, half) - _hinge(front, turn, half).rotated(turn)


## Where such a block of bodies `body` wheels between the two `legs` (three points), or INF.
static func _place(ways: RouteRoundBoxes, legs: Array[Vector2], front: Vector2, half: Vector2, body: float) -> Vector2:
	var onto: Vector2 = legs[1].direction_to(legs[2])
	var turn: float = front.angle_to(onto)
	var aside: Vector2 = _aside(front, turn, half)
	for k in range(ceili(4.0 * half.length() / STEP) + 1):
		for at: Vector2 in [legs[1] - onto * k * STEP - aside, legs[1] + legs[0].direction_to(legs[1]) * k * STEP]:
			if KeptWay.is_open(ways, legs[0], PackedVector2Array([at])) \
					and KeptWay.is_open(ways, at + aside, PackedVector2Array([legs[2]])) \
					and WheelRoom.swings(ways.boxes, at, front, half + Vector2.ONE * SPARE * body,
						_hinge(front, turn, half), turn):
				return at
	return Vector2.INF
