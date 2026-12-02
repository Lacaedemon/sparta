class_name SoldierGiveWay
extends RefCounted
## Whether a man can give way along a direction this tick, for the same-unit contact pass
## (SoldierBodies._standoff_pairs): a man whose body already touches another body on that side, or
## stands on the edge of impassable terrain facing that way, cannot. A pair still closing splits
## the stopping of its closing half and half; when one of the two cannot give way the other takes
## all of it, since two bodies cannot share the same ground.


## Whether the man at `pos` is held along the unit vector `dir`: a body he touches lies that way
## (`touching` holds the unit vectors from him to each body he touches), or he stands on the edge
## of a rect in `grown` (impassable terrain grown by his body radius) that `dir` runs into.
static func held(pos: Vector2, dir: Vector2, touching: PackedVector2Array,
		grown: Array[Rect2]) -> bool:
	for to_other in touching:
		if to_other.dot(dir) > 0.0:
			return true
	for g in grown:
		if on_edge_into(pos, dir, g):
			return true
	return false


## Whether `pos` lies on the boundary of `rect` (on or inside it) at a face that `dir` points into:
## the backstop (SoldierBodies._keep_out_of_terrain) leaves a body pressed against terrain exactly
## on the grown rect's edge, so the test is exact.
static func on_edge_into(pos: Vector2, dir: Vector2, rect: Rect2) -> bool:
	if pos.x < rect.position.x or pos.x > rect.end.x or pos.y < rect.position.y \
			or pos.y > rect.end.y:
		return false
	return (pos.x == rect.position.x and dir.x > 0.0) or (pos.x == rect.end.x and dir.x < 0.0) \
			or (pos.y == rect.position.y and dir.y > 0.0) or (pos.y == rect.end.y and dir.y < 0.0)
