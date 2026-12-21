class_name PushBackGoRound
extends RefCounted
## Which way a man under SoldierPushBack's rule of the road goes round a comrade in his way
## (PushBackGiveWay).

const Crowd = preload("res://scripts/PushBackCrowd.gd")
const Grid = preload("res://scripts/PushBackGrid.gd")


## The sidestep man `m` of `c` takes round comrade `o` in his way, from where he began the tick;
## zero when he holds. Marks `doubt` for him when he would go round but his place is taken. His own
## step is `want`; `o`'s, as `m` saw it, `saw`. Each man's way to his place is read as `m` reads it
## (Crowd.way_seen): his own as he reads it now, `o`'s as he saw it on the last tick.
static func _round(c: Crowd, grid: Grid, look: float, m: int, o: int, want: PackedVector2Array,
		saw: PackedVector2Array, delta: float, doubt: PackedByteArray) -> Vector2:
	var y: int = PushBackYield._yields(c, m, o, want, saw, delta)
	if y < 0 or PushBackLanes._keeps_behind(c, y, m + o - y, m):
		return Vector2.ZERO
	if y == m:
		if PushBackDoubt._place_taken(c, grid, look, m, m):
			doubt[m] = 1
			return Vector2.ZERO
		return PushBackSidestep._sidestep(c, grid, look, m, o, want, saw, delta, m)
	# The comrade should go round him: he goes round the comrade instead when the comrade can not,
	# his place taken or no room on either side, and he heads for him.
	if not PushBackYield._heads(c, m, o, want, delta, m):
		return Vector2.ZERO
	if not PushBackDoubt._place_taken(c, grid, look, o, m) \
			and PushBackSidestep._sidestep(c, grid, look, o, m, saw, want, delta, m) != Vector2.ZERO:
		return Vector2.ZERO
	return PushBackSidestep._sidestep(c, grid, look, m, o, want, saw, delta, m)


## Whether man `m` of `c` would rather take sidestep `s`, for a comrade standing `d` off (squared),
## than `had`, picked for one standing `was` off: the nearer comrade, and of two as near, the step
## the more to his right along his way (PushBackSidestep._way), then the more along it.
static func _rather(c: Crowd, m: int, want: PackedVector2Array, d: float, s: Vector2, was: float,
		had: Vector2) -> bool:
	if d != was:
		return d < was
	var way: Vector2 = PushBackSidestep._way(c, m, want, m)
	var right: Vector2 = Vector2(-way.y, way.x)   # in the y-down frame
	if s.dot(right) != had.dot(right):
		return s.dot(right) > had.dot(right)
	return s.dot(way) > had.dot(way)
