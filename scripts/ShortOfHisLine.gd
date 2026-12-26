class_name ShortOfHisLine
extends RefCounted
## Which friends stand in the way of a block sent to a friend, to relieve or reinforce it. Its
## guide goes up through the line the friend stands in, by that order's own drill, so he goes round only
## the friends who stand wholly on his own side of that line. That is the sim's own reading: no source
## found tells of it.


## Whether all the men of `f` stand between `unit` and the line that `friend`, whom its order names,
## stands in: nearer to `unit`, along the friend's files, than the ranks of a block like him at the end
## of `unit`'s march. The end of the march, not where the friend is now, for a block relieved falls back.
static func stands(unit: Unit, friend: Unit, f: Unit) -> bool:
	if f == friend or not unit.has_move_target:
		return false   # sent to support him, or into his fight: no march (UnitRelief.begin)
	var deep: Vector2 = friend.facing.normalized()
	if (unit.position - unit.move_target).dot(deep) < 0.0:
		deep = -deep   # from the line toward him
	var line: float = PassThrough.half_depth(friend, friend.soldier_block_world_angle(), deep)
	var square := Transform2D(f._grid_angle_at_step, Vector2.ZERO)
	for corner: Vector2 in [f._ground_box.position, f._ground_box.end,
			Vector2(f._ground_box.end.x, f._ground_box.position.y),
			Vector2(f._ground_box.position.x, f._ground_box.end.y)]:
		if (square * corner - unit.move_target).dot(deep) <= line:
			return false
	return true
