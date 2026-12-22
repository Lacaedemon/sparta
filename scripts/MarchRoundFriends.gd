class_name MarchRoundFriends
extends RefCounted
## A block on an ordered march comes on friendly blocks standing across its way. Bodies are solid, so
## its guide leads it the shortest way past all of them and the closed ground (RouteRoundBoxes), and
## the files follow him: the block's position and route are his, as round a hill (PathField). He reads
## where the friends' men stood at the last tick (FriendsGround), and keeps to his way while they
## stand (KeptWay). Where no way is open, or his mark lies among their men, he halts where he comes up
## on them and the march ends; his way is still the shortest to the mark, since where he halts moves as
## he goes. Where only some of his men's places lie among them the march ends once those men can get
## no nearer (MarchHeld).
##
## This is a guess: no source read so far tells of a march round a standing friendly block. It rests
## on "when in doubt, soldiers should follow their leaders" and on solid bodies.


## Where `unit`'s march to `to` ends, and the point its guide heads for round its friends, or
## Vector2.INF where none of them is in the way: the march is then PathField's. Looked for afresh, or
## with `keeps` as he keeps to it on the march.
static func way(unit: Unit, to: Vector2, keeps: bool = false) -> PackedVector2Array:
	var friends: Array[Unit] = FriendsGround.standing(unit)
	if friends.is_empty():
		if keeps:
			unit._kept_way = {}   # nothing to keep to: one who halts again is looked at afresh
		return PackedVector2Array([to, Vector2.INF])
	var files: int = unit._kept_way.get("files", 0) if keeps else 0   # the front he goes on
	var laid: Array = _lay(unit, friends, files)
	var found: Dictionary = KeptWay.still(unit, to, laid[0], friends) if keeps else {}
	if found.is_empty():
		var by_front: Dictionary = {}
		found = NarrowWay.best(unit, func(n: int) -> Dictionary:
				by_front[n] = _lay(unit, friends, n)
				return KeptWay.look(unit, to, by_front[n][0], by_front[n][1]))
		files = found["files"]
		laid = by_front[files if files > 0 else unit.formation_files(unit.soldiers)]
		if keeps:
			found = KeptWay.take(unit, to, laid[0], laid[1], friends, found)
	var theirs: Array[KeepOffBox] = laid[1]
	var extents: Vector2 = NarrowWay.extents(unit, files)
	var points: PackedVector2Array = found["points"].duplicate()
	if keeps:
		GapPassage.tend(unit, points, laid[0].boxes)
	if points.is_empty():
		var short: Array = _short_of(unit, to, friends, extents)
		if keeps:   # the friends he halts short of, not every one the search weighed
			unit._kept_way = found.merged({"friends": short[1]}, true)
		return PackedVector2Array([short[0], Vector2.INF])
	var turn: Vector2 = points[-2] if points.size() > 1 else unit.position   # the last, or his start
	for i in range(friends.size()):
		if theirs[i].rect.has_point(to.rotated(-theirs[i].angle)):
			points[-1] = _nearer(turn, points[-1], _up_to(unit, friends[i], turn, to, extents))
	points[-1] -= unit.facing * NarrowWay.shy(unit) if points[-1] == to else Vector2.ZERO
	var led: bool = files > 0 or (found["round"] and points.size() > 1)
	return PackedVector2Array([points[-1], points[0] if led else Vector2.INF])


## The ways open to `unit` on a front of `files` (NarrowWay.extents) past the ground of `friends` and the
## closed ground, and the boxes of the friends' in turn.
static func _lay(unit: Unit, friends: Array[Unit], files: int) -> Array:
	var ways: RouteRoundBoxes = _ways(unit, NarrowWay.extents(unit, files),
			files > 0 and files < unit.formation_files(unit.soldiers))
	var theirs: Array[KeepOffBox] = []
	for f in friends:
		theirs.append(ways.add(f._ground_box, f._grid_angle_at_step))
	if PathField.active != null:
		for rect in PathField.active.block_rects():
			ways.add(rect, 0.0)
	return [ways, theirs]


## The ways open to `unit`: its turns are laid out at its half-diagonal, since it wheels there
## (Unit.corner_clearance). A block that turns onto each leg needs the room of its front; one told to
## hold its front, what its grid sweeps along the leg (Unit.terrain_clearance). One in haste, or
## undisciplined, turns its heading without its grid, so it needs its half-diagonal on a leg too: its
## fold, which each turn of the heading writes (Unit.lag_reading_cannot_feed_back), would make the
## room change with the way he takes. One that makes for a gap on a `narrower` front goes in good order
## whatever its haste (Unit._is_move_order_in_haste).
static func _ways(unit: Unit, extents: Vector2, narrower: bool = false) -> RouteRoundBoxes:
	var wheel: float = unit.corner_clearance(extents)
	if unit.ordered_facing != Vector2.ZERO or unit.march_front != Vector2.ZERO:
		return RouteRoundBoxes.new(wheel, wheel, unit.field_bounds, unit.terrain_clearance.bind(extents))
	var front: float = Unit._swept_width(extents, PI * 0.5 + unit._formation_angle) + unit.soldier_body_radius()
	return RouteRoundBoxes.new(front if narrower or unit.lag_reading_cannot_feed_back() else wheel, wheel, unit.field_bounds)


static func _nearer(from: Vector2, a: Vector2, b: Vector2) -> Vector2:
	return a if from.distance_to(a) <= from.distance_to(b) else b


## Where `unit` ends a march to `mark` that no way is open for: where it comes up on the first of
## `friends` across the leg it walks without them, round the rock (Unit.step_past_rock). A march goes on
## where the rock leaves it less room than its front, so rock alone never ends it here, nor does a
## friend who stands off the leg. And the uids of those across it or on `mark`, whose ground he goes by.
static func _short_of(unit: Unit, mark: Vector2, friends: Array[Unit], extents: Vector2) -> Array:
	var to: Vector2 = unit.step_past_rock(mark, extents)
	var room: float = _ways(unit, extents).room_on(unit.position, to)
	var out: Vector2 = mark
	var looked := PackedInt32Array()
	for f in friends:
		var theirs := KeepOffBox.new(f._ground_box, f._grid_angle_at_step)
		var across: bool = theirs.across(unit.position, to, room)
		if across or theirs.rect.has_point(mark.rotated(-theirs.angle)):
			looked.append(f.uid)
		if across:
			out = _nearer(unit.position, out,
					_up_to(unit, f, unit.position, theirs.nearest_on(unit.position, to), extents))
	return [out, looked]


## The nearest point to `to` on the leg there from `start` where no body of `unit` touches one of
## `f`'s (OrderFootprint.clamp_destination, as for an order onto a hill), or `start`, if they touch
## there. With another leg to follow it must wheel there, so it keeps the room for that.
static func _up_to(unit: Unit, f: Unit, start: Vector2, to: Vector2, extents: Vector2) -> Vector2:
	var a: float = f._grid_angle_at_step
	var held := PathField.new(Rect2())
	held.block_rect(f._ground_box)
	var from: Vector2 = start.rotated(-a)
	var files: Vector2 = unit._order_held_facing(unit.position + to - start).rotated(
			PI * 0.5 + unit._formation_angle - a)
	var half: Vector2 = Vector2.ONE * unit.corner_clearance(extents) if unit._has_queued_move_leg() \
			else extents + Vector2.ONE * unit.soldier_body_radius()
	if held.footprint_blocked(from, files, half):
		return start
	return OrderFootprint.clamp_destination(held, from, to.rotated(-a), files, half).rotated(a)
