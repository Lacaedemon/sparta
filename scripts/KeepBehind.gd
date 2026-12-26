class_name KeepBehind
extends RefCounted
## The guide of a marching block does not lead it into the rear of a friendly block marching ahead of
## it: bodies are solid, and men who press in among another block's ranks stay there when it halts. He
## reads the ground the other's men hold (FriendsMarching), as over the heads of his own front rank, and
## keeps the pace that lets him pull up a rank's distance short of it. A friend who stands is ground to
## go round (MarchRoundFriends).
##
## No source read so far gives the distance one block keeps behind another on the march: a rank's
## distance is the sim's own choice, the space every man keeps behind the man ahead of him.


## The pace `unit` can keep on its way to `to`, at most `pace`, with the block's half-extents
## `extents`: slowed where a marching friend's men are ahead on the ground its front will cover.
static func pace(unit: Unit, to: Vector2, extents: Vector2, pace_wanted: float) -> float:
	var out: float = pace_wanted
	unit._held_up_by = unit._gives_way_to
	if unit._gives_way_to >= 0:
		return 0.0   # his men stand till that friend has gone by (GivesWay)
	var way: Vector2 = to - unit.position
	var brake: float = unit.arrival_brake_rate()
	if way.length_squared() < 1.0 or brake <= 0.0:   # tuned in wu
		return out
	for f in FriendsMarching.near(unit):
		if f.current_order != null and f.current_order.target_uid == unit.uid:
			continue   # sent to relieve, reinforce or support this block, he makes his own way to it
		var room: float = room_behind(unit, f, way.normalized(), extents, f._march_box)
		if is_finite(room):
			var theirs: float = maxf(0.0, f._approach_velocity.dot(way.normalized()))
			out = minf(out, maxf(0.0, theirs + signf(room) * sqrt(2.0 * brake * absf(room))))
			if out <= SoldierBodies.REST_SPEED and unit._held_up_by < 0:
				unit._held_up_by = f.uid
	return out


## How far `unit`'s front rank, marching along the unit vector `dir`, can go before it stands a rank's
## distance behind the men of `f`, who are ahead of it on the ground `box`: negative where it is nearer already, INF where
## none of them is on the ground its front will cover, or where they are level with it or behind, the last
## of them no further on than its own middle.
static func room_behind(unit: Unit, f: Unit, dir: Vector2, extents: Vector2, box: Rect2) -> float:
	var files: Vector2 = Vector2.from_angle(unit.soldier_block_world_angle())
	var side: float = extents.x * absf(files.cross(dir)) + extents.y * absf(files.dot(dir))
	var front: float = extents.x * absf(files.dot(dir)) + extents.y * absf(files.cross(dir))
	var square := Transform2D(dir.angle(), unit.position).affine_inverse() \
			* Transform2D(f._grid_angle_at_step, Vector2.ZERO)
	if (square * box.get_center()).x <= 0.0:
		return INF
	var theirs := square * PackedVector2Array([box.position, Vector2(box.end.x, box.position.y), box.end,
			Vector2(box.position.x, box.end.y)])
	var reach: float = front + unit.position.distance_to(box.get_center().rotated(f._grid_angle_at_step)) \
			+ box.size.length()
	var lane := PackedVector2Array([Vector2(-front, -side), Vector2(reach, -side), Vector2(reach, side),
			Vector2(-front, side)])
	var nearest: float = INF
	for part in Geometry2D.intersect_polygons(theirs, lane):
		for p in part:
			nearest = minf(nearest, p.x)
	if nearest <= 0.0:
		return INF   # their ranks are among his already: he cannot stay out of them, only march on
	return nearest - front - unit.rank_pitch_wu() + f.soldier_body_radius()   # the box is their bodies'
