class_name HaltShort
extends RefCounted
## Where a marching block halts as it comes up on standing friends, with no way open past them or its mark
## on their ground (MarchRoundFriends).


static func nearer(from: Vector2, a: Vector2, b: Vector2) -> Vector2:
	return a if from.distance_to(a) <= from.distance_to(b) else b


## Where `unit` ends a march to `mark` that no way is open for: where it comes up on the first of
## `friends` across the leg it walks without them, round the rock (Unit.step_past_rock). A march goes on
## where the rock leaves it less room than its front, so rock alone never ends it here, nor does a
## friend who stands off the leg. And the uids of those across it or on `mark`, whose ground he goes by.
static func short_of(unit: Unit, mark: Vector2, friends: Array[Unit], extents: Vector2) -> Array:
	var to: Vector2 = unit.step_past_rock(mark, extents)
	var room: float = WaysPast.ways(unit, extents).room_on(unit.position, to)
	var out: Vector2 = mark
	var looked := PackedInt32Array()
	for f in friends:
		var theirs := KeepOffBox.new(f._ground_box, f._grid_angle_at_step)
		var across: bool = theirs.across(unit.position, to, room)
		if across or theirs.holds(mark):
			looked.append(f.uid)
		if across:
			out = nearer(unit.position, out,
					up_to(unit, f, unit.position, theirs.nearest_on(unit.position, to), extents))
	return [out, looked]


## The nearest point to `to` on the leg there from `start` where no body of `unit` touches one of
## `f`'s (OrderFootprint.clamp_destination, as for an order onto a hill), or `start`, if they touch
## there. With another leg to follow it must wheel there, so it keeps the room for that.
static func up_to(unit: Unit, f: Unit, start: Vector2, to: Vector2, extents: Vector2) -> Vector2:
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
