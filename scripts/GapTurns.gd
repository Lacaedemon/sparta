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
## none, if it is to have room at `all_of_them`. Where it cannot go off as it stands, it goes elsewhere first, and so it
## does where it finds no room at a later turn but would have it from there.
static func with_room(unit: Unit, ways: RouteRoundBoxes, from: Vector2, points: PackedVector2Array,
		files: int, all_of_them: bool = false) -> PackedVector2Array:
	ways.ends_at = Vector2.INF if points.is_empty() else points[-1]
	var half: Vector2 = GuideFlank.along(unit, NarrowWay.extents(unit, files))
	# Its files are to fall back behind its front rank, so its middle comes to stand farther back.
	if files != unit.formation_files(unit.soldiers):
		from -= unit.facing * maxf(0.0, half.y - unit._formation_local_half_extents().y)
	var out: PackedVector2Array = placed(unit, ways, from, points, half, all_of_them)
	var off: bool = not out.is_empty() and goes_off(unit, ways, from, out[0], half)
	if points.is_empty() or off and (all_of_them or not placed(unit, ways, from, points, half, true).is_empty()):
		return InLineWithGap.from_here(unit, from, out)
	var first: Vector2 = InLineWithGap.first(unit, ways, from, points, half)
	if first.is_finite():
		var in_line: PackedVector2Array = placed(unit, ways, from, PackedVector2Array([first]) + points, half, off or all_of_them)
		out = out if off and in_line.is_empty() else in_line
	elif all_of_them:
		return PackedVector2Array()
	return InLineWithGap.from_here(unit, from, out)


## The way through `points` with each turn moved to where the block has room for it, as with_room says. A leg that
## ends at a turn grows or shrinks as that turn is moved in its place, so he first asks of it only the room of the
## front, and holds each leg to all it needs (_open_beyond) once he knows where it ends. If one falls short he lays the
## turns again, each leg held to all it needs from the start. If one falls short then too, there is no way with room at
## `all_of_them`.
static func placed(unit: Unit, ways: RouteRoundBoxes, from: Vector2, points: PackedVector2Array, half: Vector2,
		all_of_them: bool) -> PackedVector2Array:
	var out: PackedVector2Array
	for by_front: bool in [true, false]:
		var wheels_at: Dictionary = {}
		out = _laid(unit, ways, from, points, half, all_of_them, by_front, wheels_at)
		if not out.is_empty() and wheels_at.keys().all(func(i: int) -> bool:
				return _open_beyond(unit, ways, out[i], out[i + 1], wheels_at[i], half)):
			return out
	return PackedVector2Array() if all_of_them else out


## One go at placed. It notes in `wheels_at` the front the block has at each turn it wheels at. If `by_front`, it asks
## of a leg that ends at another turn only the room of the front.
static func _laid(unit: Unit, ways: RouteRoundBoxes, from: Vector2, points: PackedVector2Array, half: Vector2,
		all_of_them: bool, by_front: bool, wheels_at: Dictionary) -> PackedVector2Array:
	var out: PackedVector2Array = points.duplicate()
	var front: Vector2 = unit.facing
	var before: Vector2 = from
	for i in range(out.size() - 1):
		# Its front on the leg to a turn, which it wheels onto only with room for that where it stands now.
		var on_leg := func(to: Vector2) -> Vector2:
			return _front_on(unit, ways, before, to, front, half) if i > 0 or _swings(unit, ways, from, to, half) else front
		var legs: Array[Vector2] = [before, out[i], out[i + 1]]
		var kept: Vector2 = on_leg.call(out[i])
		var round_it: bool = wheels(unit, ways, out[i], out[i + 1], kept, half)
		var place: Vector2 = Vector2.INF if round_it \
				else GuideFlank.past(ways.boxes, legs, kept, half, unit.soldier_body_radius())
		if not place.is_finite():
			place = _place(unit, ways, legs, on_leg, half, by_front and i + 2 < out.size())
			var on_past: Vector2 = GuideFlank.past(ways.boxes, legs, kept, half, unit.soldier_body_radius()) \
					if round_it and not place.is_finite() else Vector2.INF
			round_it = place.is_finite() or round_it and not on_past.is_finite()
			place = place if place.is_finite() else on_past   # farther on it needs no wheel
		if place.is_finite():
			out[i] = place
		elif all_of_them:
			return PackedVector2Array()
		front = on_leg.call(out[i])
		if round_it:
			wheels_at[i] = front
		before = out[i] + (_aside(unit, front, _turn(unit, ways, front, out[i], legs[2], half), half) if round_it else Vector2.ZERO)
	return out


## The front of such a block, now to `front`, on the leg from `from` to `to`.
static func _front_on(unit: Unit, ways: RouteRoundBoxes, from: Vector2, to: Vector2, front: Vector2,
		half: Vector2) -> Vector2:
	return front.rotated(_turn(unit, ways, front, from, to, half)) if wheels(unit, ways, from, to, front, half) else front


## Whether the block, on the front it is on, gets from `from` through `points` with its turns where they lie: it can
## go off as it stands, and at each turn wheel, or go on with its front kept, clear of every box of `ways`.
static func fits(unit: Unit, ways: RouteRoundBoxes, from: Vector2, points: PackedVector2Array) -> bool:
	ways.ends_at = Vector2.INF if points.is_empty() else points[-1]
	var half: Vector2 = GuideFlank.along(unit, NarrowWay.extents(unit, 0))
	if points.is_empty() or not goes_off(unit, ways, from, points[0], half):
		return points.is_empty()
	var body: float = unit.soldier_body_radius()
	var front: Vector2 = unit.facing
	var before: Vector2 = from
	for i in range(points.size() - 1):
		front = _front_on(unit, ways, before, points[i], front, half)
		before = points[i]
		if not wheels(unit, ways, before, points[i + 1], front, half):
			if not GuideFlank.is_open(ways.boxes, before, points[i + 1], front, half, body):
				return false
		elif _wheels_at(unit, ways, before, points[i + 1], front, half + Vector2.ONE * body, half):
			before += _aside(unit, front, _turn(unit, ways, front, before, points[i + 1], half), half)
		else:
			return false
	return true


## Whether the block, its front to `front`, wheels onto the leg from `from` to `to` (GuideWheel).
static func wheels(unit: Unit, ways: RouteRoundBoxes, from: Vector2, to: Vector2, front: Vector2,
		half: Vector2) -> bool:
	return absf(front.angle_to(to - from)) > unit.guide_wheel_least \
			and _worth_it(unit, from, to, half) \
			and FrontThatFits.on_leg(unit, ways, from, to, front, half) != front \
			or GuideFlank.must_wheel(ways.boxes, from, to, front, half, unit.soldier_body_radius())


## Whether the leg from `from` to `to` is long enough to be worth a wheel for its own sake.
static func _worth_it(unit: Unit, from: Vector2, to: Vector2, half: Vector2) -> bool:
	return from.distance_to(to) > unit.guide_wheel_worth * 2.0 * unit.corner_clearance(half)


## Whether the block, faced as it is, can go off from `from` to `to`: with its front kept, or wheeling and on from
## there.
static func goes_off(unit: Unit, ways: RouteRoundBoxes, from: Vector2, to: Vector2, half: Vector2) -> bool:
	return GuideFlank.is_open(ways.boxes, from, to, unit.facing, half, unit.soldier_body_radius()) \
			or wheels_off(unit, ways, from, to, half)


## Whether it can go off so by a wheel at `from`, which it has room for, the way on to `to` open from where that brings it.
static func wheels_off(unit: Unit, ways: RouteRoundBoxes, from: Vector2, to: Vector2, half: Vector2) -> bool:
	return wheels(unit, ways, from, to, unit.facing, half) and _swings(unit, ways, from, to, half) \
			and _open_beyond(unit, ways, from, to, unit.facing, half)


## Whether it has room at `from` to wheel as it stands onto the leg to `to`.
static func _swings(unit: Unit, ways: RouteRoundBoxes, from: Vector2, to: Vector2, half: Vector2) -> bool:
	var turn: float = _turn(unit, ways, unit.facing, from, to, half)
	return WheelRoom.swings(ways.boxes, from, unit.facing, half + Vector2.ONE * unit.soldier_body_radius(),
			_hinge(unit, unit.facing, turn, half), turn)


## How far such a block at `from`, its front to `front`, wheels to have its way to `to` straight ahead (GuideWheel).
## The wheel carries its middle aside, which it allows for, except on a leg too short to make that up on. Where it is to
## go by the flank to fit beside its mark, it wheels square to its way (FrontThatFits).
static func _turn(unit: Unit, ways: RouteRoundBoxes, front: Vector2, from: Vector2, to: Vector2, half: Vector2) -> float:
	var hinge: Vector2 = _hinge(unit, front, front.angle_to(to - from), half)
	if not _worth_it(unit, from, to, half):
		return front.angle_to(to - from)
	if FrontThatFits.by_flank(unit, ways, from, to, front, half):
		return front.angle_to(FrontThatFits.on_leg(unit, ways, from, to, front, half))
	return front.angle_to(GuideWheel.straight_ahead(front, to - from, to - from - hinge,
			hinge.dot(SoldierFollow.right_of(front))))


## Whom, off its middle, such a block wheels on by `turn`: the leader of the file on that flank, or, where its men
## stand turned to a flank, of the file that goes first (GuideFlank.wheel_side).
static func _hinge(unit: Unit, front: Vector2, turn: float, half: Vector2) -> Vector2:
	return front * half.y + SoldierFollow.right_of(front) * half.x * GuideFlank.wheel_side(unit, turn)


## What that wheel carries its middle by.
static func _aside(unit: Unit, front: Vector2, turn: float, half: Vector2) -> Vector2:
	return _hinge(unit, front, turn, half) - _hinge(unit, front, turn, half).rotated(turn)


## Where such a block wheels between the two `legs` (three points), its front on the first that
## `on_leg` gives for where it ends, on the field, or INF. If `by_front`, the second needs the room of the front only.
static func _place(unit: Unit, ways: RouteRoundBoxes, legs: Array[Vector2], on_leg: Callable, half: Vector2,
		by_front: bool) -> Vector2:
	var spare: Vector2 = half + Vector2.ONE * SPARE * unit.soldier_body_radius()
	var onto: Vector2 = legs[1].direction_to(legs[2])
	var kept: Vector2 = on_leg.call(legs[1])
	for k in range(ceili(4.0 * half.length() / STEP) + 1):
		# Where it wheels to bring its middle `k` steps short of the turn in line with the leg after it. Its front there
		# hangs on where that is, so it is found in a few rounds, starting from the step before.
		var short: Vector2 = legs[1] - onto * k * STEP
		for _round in range(8 if k == 0 else 2):
			kept = on_leg.call(short - _aside(unit, kept, kept.angle_to(onto), half))
		for at: Vector2 in [short - _aside(unit, kept, kept.angle_to(onto), half),
				legs[1] + legs[0].direction_to(legs[1]) * k * STEP]:
			if unit.field_bounds.has_point(at) and KeptWay.is_open(ways, legs[0], PackedVector2Array([at])) \
					and wheels(unit, ways, at, legs[2], on_leg.call(at), half) \
					and _wheels_at(unit, ways, at, legs[2], on_leg.call(at), spare, half, by_front):
				return at
	return Vector2.INF


## Whether such a block, `body_half` its extents to the edge of its bodies, wheels at `at` onto the way to `to` clear of
## every box and has that way open from there, to its front only if `by_front`.
static func _wheels_at(unit: Unit, ways: RouteRoundBoxes, at: Vector2, to: Vector2, front: Vector2,
		body_half: Vector2, half: Vector2, by_front: bool = false) -> bool:
	var turn: float = _turn(unit, ways, front, at, to, half)
	return (KeptWay.is_open(ways, at + _aside(unit, front, turn, half), PackedVector2Array([to])) if by_front \
			else _open_beyond(unit, ways, at, to, front, half)) \
			and WheelRoom.swings(ways.boxes, at, front, body_half, _hinge(unit, front, turn, half), turn)


## Whether the way to `to` is open to the block from where it stands once it has wheeled onto it at `at`, its front
## then to `front`. On a leg long enough its way runs straight ahead (_turn) and takes the room of its front. On a
## shorter one it goes aslant, by as much as the wheel carried its middle aside, and sweeps wider than that.
static func _open_beyond(unit: Unit, ways: RouteRoundBoxes, at: Vector2, to: Vector2, front: Vector2,
		half: Vector2) -> bool:
	var turn: float = _turn(unit, ways, front, at, to, half)
	var from: Vector2 = at + _aside(unit, front, turn, half)
	return KeptWay.is_open(ways, from, PackedVector2Array([to])) and (_worth_it(unit, at, to, half) \
			and not FrontThatFits.by_flank(unit, ways, at, to, front, half) \
			or GuideFlank.is_open(ways.boxes, from, to, front.rotated(turn), half, unit.soldier_body_radius()))
