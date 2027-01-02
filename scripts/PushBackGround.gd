class_name PushBackGround
extends RefCounted
## SoldierPushBack's ground: no blow carries a man off it faster than he can pull up.
## native/src/ copies this in C++ (native/README.md): change both together.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## The fastest man `m` of `c` may be carried along `way` (a unit vector) and still pull up short of
## the edge of his ground (Crowd.group_ground, not his fence, which grows to take in his own moves)
## by his own legs: the speed he can shed within his room to that edge (_pull_up), braking as his
## own steps shed speed (Crowd.group_shed); none for a man already off his ground that way. So a
## blow gives him along its line no speed he cannot shed short of the edge, braking straight
## (_keep_on_ground holds what blows along several lines leave him); a man whose step turns him
## aside sheds less that way and goes on at his own speed, as he would untouched. INF for a man
## with no ground to keep to.
static func _carry_cap(c: Crowd, m: int, way: Vector2, delta: float) -> float:
	var f: Rect2 = c.group_ground[c.group[m]]
	if not f.has_area() or way == Vector2.ZERO:
		return INF
	var p: Vector2 = c.pos[m]
	var room: float = INF   # how far he goes along `way` before he crosses the edge of his ground
	if way.x > 0.0:
		room = minf(room, (f.end.x - p.x) / way.x)
	elif way.x < 0.0:
		room = minf(room, (f.position.x - p.x) / way.x)
	if way.y > 0.0:
		room = minf(room, (f.end.y - p.y) / way.y)
	elif way.y < 0.0:
		room = minf(room, (f.position.y - p.y) / way.y)
	if room < 0.0:
		return 0.0   # off his ground already: no blow carries him further off it
	var shed: float = c.group_shed[c.group[m]]
	if not is_finite(shed):   # not given: his legs, which push with his strength
		shed = c.strength[m] / maxf(c.mass[m], 0.01)
	return PushBackBrake._pull_up(shed, delta, room)


## After the blows: the edge of each man of `c`'s ground holds off, axis by axis, the speed toward
## it that blows left him beyond both his own speed that way (`before`, as his own step left him)
## and what he can pull up from within his room to it (_carry_cap along that axis). Each blow's
## cap holds its own line; two blows along different lines can together leave him a speed off his
## ground that neither line's cap sees, the one's carry across the other's line. Only ever takes
## speed off, and never touches a man's own.
static func _keep_on_ground(c: Crowd, before: PackedVector2Array, delta: float) -> void:
	if c.vel == before:
		return   # no blow changed a speed
	var native: RefCounted = NativeSim.push_back()
	if native != null:
		native.keep_on_ground(c, before, delta)
		return
	for m in range(c.pos.size()):
		var v: Vector2 = c.vel[m]
		if v == before[m] or not c.group_ground[c.group[m]].has_area():
			continue
		for axis in [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN, Vector2.UP]:
			var off: float = v.dot(axis)
			if off <= 0.0:
				continue
			var most: float = maxf(before[m].dot(axis), _carry_cap(c, m, axis, delta))
			if off > most:
				v -= axis * (off - most)
		c.vel[m] = v
