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
## `whom`, when valid, says for which of those friends.
static func pace(unit: Unit, to: Vector2, extents: Vector2, pace_wanted: float, whom: Callable = Callable()) -> float:
	var out: float = pace_wanted
	unit._held_up_by = unit._gives_way_to
	if unit._gives_way_to >= 0:
		return 0.0   # his men stand till that friend has gone by (GivesWay)
	var way: Vector2 = to - unit.position
	var brake: float = unit.arrival_brake_rate()
	if way.length_squared() < 1.0 or brake <= 0.0:   # tuned in wu
		return out
	for f in FriendsMarching.near(unit):
		if whom.is_valid() and not whom.call(f):
			continue
		if f.current_order != null and f.current_order.target_uid == unit.uid:
			continue   # sent to relieve, reinforce or support this block, he makes his own way to it
		var room: float = room_behind(unit, f, way.normalized(), extents, f._march_box)
		if is_finite(room):
			var theirs: float = maxf(0.0, f._approach_velocity.dot(way.normalized()))
			out = minf(out, maxf(0.0, theirs + signf(room) * sqrt(2.0 * brake * absf(room))))
			if out <= SoldierBodies.REST_SPEED and unit._held_up_by < 0:
				unit._held_up_by = f.uid
	return out


## The same for foot sent at `foe`: while he stands they keep their distance behind a friend sent at him too who
## is nearer him, so of any two one goes first. They go by the file in the middle: a friend before the files of one
## side alone does not hold them. Horse ride on, and after men who run nobody keeps ranks.
static func pace_at(unit: Unit, foe: Unit, to: Vector2, extents: Vector2, pace_wanted: float) -> float:
	if foe == null:
		return pace(unit, to, extents, pace_wanted)
	if unit.is_cavalry or foe.state == Unit.State.ROUTING:
		return pace_wanted
	return pace(unit, to, middle_file(unit, extents), pace_wanted,
			func(f: Unit) -> bool: return f.target_enemy == foe and _nearer(f, unit, foe))


## The half-extents of the one file in the middle of a block of half-extents `extents`.
static func middle_file(unit: Unit, extents: Vector2) -> Vector2:
	return Vector2(minf(extents.x, 0.5 * unit.file_pitch_wu()), extents.y)


static func _nearer(f: Unit, unit: Unit, foe: Unit) -> bool:
	var theirs: float = f.position.distance_squared_to(foe.position)
	var ours: float = unit.position.distance_squared_to(foe.position)
	return theirs < ours or theirs == ours and f.uid < unit.uid


## How far `unit`, marching along the unit vector `dir`, can go before the first of its men stands a rank's
## distance behind a man of `f`, whose men hold the ground `box`: negative where it is nearer already, INF
## where it would pass them all by, however far it went, or where their ranks reach back past its middle.
## Each man looks to the ground ahead of himself, so the block's ground is moved along as it lies: on a slant
## a block beside it is nobody's ground ahead, though a square drawn about its way would take it in.
static func room_behind(unit: Unit, f: Unit, dir: Vector2, extents: Vector2, box: Rect2) -> float:
	var ours := Transform2D(unit.soldier_block_world_angle(), unit.position) * _corners(Rect2(-extents, 2.0 * extents))
	var theirs := Transform2D(f._grid_angle_at_step, Vector2.ZERO) * _corners(box)
	if (box.get_center().rotated(f._grid_angle_at_step) - unit.position).dot(dir) <= 0.0:
		return INF
	var steps := PackedVector2Array()   # every step that would carry a man of ours onto a man of theirs
	for q in theirs:
		for p in ours:
			steps.append(q - p)
	var meets: Vector2 = _along(Geometry2D.convex_hull(steps), dir)
	if meets.x > meets.y or meets.y < 0.0:
		return INF   # the way passes them by
	var files: Vector2 = Vector2.from_angle(unit.soldier_block_world_angle())
	var front: float = extents.x * absf(files.dot(dir)) + extents.y * absf(files.cross(dir))
	if meets.x <= -front:
		return INF   # their ranks are among his already: he cannot stay out of them, only march on
	return meets.x - unit.rank_pitch_wu() + f.soldier_body_radius()   # the box is their bodies'


## The four corners of `r`, in turn.
static func _corners(r: Rect2) -> PackedVector2Array:
	return PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])


## Where the line through nought along the unit vector `dir` enters the convex `hull` and where it leaves it,
## as lengths along it; the first the greater where it misses it.
static func _along(hull: PackedVector2Array, dir: Vector2) -> Vector2:
	var way := Vector2(INF, -INF)
	for i in range(hull.size() - 1):   # convex_hull closes the ring on its first point
		var a: float = dir.cross(hull[i])
		var b: float = dir.cross(hull[i + 1])
		if a * b > 0.0 or a == b:
			continue   # both on one side of the line, or along it: its neighbours cross at its ends
		var at: float = lerpf(hull[i].dot(dir), hull[i + 1].dot(dir), a / (a - b))
		way = Vector2(minf(way.x, at), maxf(way.y, at))
	return way
