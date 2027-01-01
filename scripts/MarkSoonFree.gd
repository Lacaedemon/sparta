class_name MarkSoonFree
extends RefCounted
## A block comes up to its mark and finds friends there who have a march of their own to make, as where
## one waits on the far bank for its turn at the ford. It halts short of them (MarchRoundFriends) and lets
## them go by as a block at rest, and goes on to its mark once they have left it room. Friends who are
## there to stay end its march. So does one who waits there himself, or neither would ever go first.
## No source read so far tells how two blocks settled it: this is the sim's own reading.


## The friend on the march for whom `unit`, halted short of its mark, waits there; null with none. One
## sent to a friend's side goes by its own rule (FriendsGround.sent_to).
static func held_by(unit: Unit) -> Unit:
	if not unit.has_move_target or unit.is_engaged() or FriendsGround.sent_to(unit) != null \
			or _has(unit, unit.move_target, 0.0):
		return null
	for node in unit.get_tree().get_nodes_in_group("units"):
		var f: Unit = node as Unit
		if f != null and f != unit and f.team == unit.team and f.has_move_target and not f._waits_for_mark \
				and not f.is_engaged() and f.tier != FormationTier.FAR and _has(f, unit.move_target, FordTurn._reach(unit)):
			return f
	return null


## Whether the guide of `unit`, come to where he was to halt short of friends, could now lead it on nearer
## its mark, as they have left since he looked.
static func lies_open(unit: Unit) -> bool:
	var end: Vector2 = GuideWay.end(unit)
	if end == unit.move_target:
		return false
	var kept: Dictionary = unit._kept_way
	var way: PackedVector2Array = GuideGap.look(unit, GuideWay.middle(unit))
	unit._kept_way = kept
	return not way.is_empty() and way[-1].distance_to(unit.move_target) \
			< end.distance_to(unit.move_target) - unit.guide_reach()


## Whether the men of `u` stand on `mark`, or nearer it than `room`.
static func _has(u: Unit, mark: Vector2, room: float) -> bool:
	return FriendsGround.box(u).grow(room).has_point(mark.rotated(-u._grid_angle_at_step))
