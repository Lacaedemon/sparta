class_name WaysPast
extends RefCounted
## The ways open to a marching block past the standing friends and the closed ground, for its guide to
## choose from (MarchRoundFriends), and the room it needs on them.


## The ways open to `unit` on a front of `files` (NarrowWay.extents) past the ground of `friends` and the
## closed ground, and the boxes of the friends' in turn.
static func lay(unit: Unit, friends: Array[Unit], files: int) -> Array:
	var out: RouteRoundBoxes = ways(unit, NarrowWay.extents(unit, files),
			files > 0 and files < unit.formation_files(unit.soldiers))
	var theirs: Array[KeepOffBox] = []
	for f in friends:
		theirs.append(out.add(f._ground_box, f._grid_angle_at_step))
		if f.has_move_target and FordTurn.waits_for(f, f.move_target) != unit:   # who waits for it leaves no sooner
			out.leaving.append(theirs[-1])
	FordPassage.add_ground(unit, out)
	return [out, theirs]


## The ways open to `unit`: its turns are laid out at its half-diagonal, since it wheels there
## (Unit.corner_clearance). A block that turns onto each leg needs the room of its front; one told to
## hold its front, what its grid sweeps along the leg (Unit.terrain_clearance). One in haste, or
## undisciplined, turns its heading without its grid, so it needs its half-diagonal on a leg too: its
## fold, which each turn of the heading writes (Unit.lag_reading_cannot_feed_back), would make the
## room change with the way he takes. One that makes for a gap on a `narrower` front goes in good order
## whatever its haste (Unit._is_move_order_in_haste), and so does one whose men keep on each other (GuideWheel).
static func ways(unit: Unit, extents: Vector2, narrower: bool = false) -> RouteRoundBoxes:
	var wheel: float = unit.corner_clearance(extents)
	if unit.ordered_facing != Vector2.ZERO or unit.march_front != Vector2.ZERO:
		return RouteRoundBoxes.new(wheel, wheel, unit.field_bounds, unit.terrain_clearance.bind(extents))
	var front: float = Unit._swept_width(extents, PI * 0.5 + FordPassage.fold(unit)) + unit.soldier_body_radius()
	var in_order: bool = narrower or unit.can_keep_relationally() or unit.lag_reading_cannot_feed_back()
	return RouteRoundBoxes.new(front if in_order else wheel, wheel, unit.field_bounds)


## The ground `unit` has to keep off: the friends' who stand, whatever its order says of them, and the rock.
static func ground_about(unit: Unit) -> Array[KeepOffBox]:
	var out: Array[KeepOffBox] = []
	for f in FriendsGround.standing(unit, true):
		out.append(KeepOffBox.new(f._ground_box, f._grid_angle_at_step))
	if PathField.active != null:
		for rect in PathField.for_unit(unit).block_rects():
			out.append(KeepOffBox.new(rect, 0.0))
	return out


## Whether the way of `unit` from `from` through `points` is open to it on a front of `files`.
static func open(unit: Unit, files: int, from: Vector2, points: PackedVector2Array) -> bool:
	return KeptWay.is_open(lay(unit, FriendsGround.standing(unit), files)[0], from, points)
