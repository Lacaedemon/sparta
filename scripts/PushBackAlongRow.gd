class_name PushBackAlongRow
extends RefCounted
## SoldierPushBack's way along a row of standing friends: a man who walks into the hollow between two
## men of another unit, who stand too close for him to pass, goes along their row to its end.
## native/src/ copies this in C++ (native/README.md): change both together.

const Crowd = preload("res://scripts/PushBackCrowd.gd")
const Grid = preload("res://scripts/PushBackGrid.gd")


## Whether man `y` of `c`, up against comrade `o` or within a walking step of it, walks into the hollow
## between `o` and another man (closes_with). His own step there slides him deeper into it, or his
## brake stops him in it, so whether he still gets on does not tell him that he is held.
static func in_hollow(c: Crowd, grid: Grid, look: float, y: int, o: int, want: PackedVector2Array,
		delta: float) -> bool:
	if c.group[y] == c.group[o] or want[y] == Vector2.ZERO or not is_finite(c.pace[y]):
		return false
	var reach: float = PushBackTouch.touch(c, y, o) + c.pace[y] * delta
	return c.start[y].distance_squared_to(c.start[o]) <= reach * reach \
			and closes_with(c, grid, look, y, o, PushBackSidestep._way(c, y, want)) >= 0


## The man with whom comrade `o`, in the way of man `y` of `c`, closes the ground `y` walks at: of
## `o`'s unit, standing like him, on the other side of `y`'s way (`way`) and too near `o` for `y` to
## pass between the two; the nearest such man, or -1. Both must be of another unit than `y`, and
## stand: men of his own he waits on, and men on the move clear his way themselves.
static func closes_with(c: Crowd, grid: Grid, look: float, y: int, o: int, way: Vector2) -> int:
	var to: Vector2 = c.start[o] - c.start[y]
	if way == Vector2.ZERO or to.dot(way) <= 0.0 or not _stands_apart(c, y, o):
		return -1
	var best: int = -1
	var near: float = INF
	for b in grid.near(c.start[y], look):
		if b == o or c.group[b] != c.group[o] or c.down[b] == 1 or not _stands_apart(c, y, b):
			continue
		var at: Vector2 = c.start[b] - c.start[y]
		var d: float = at.length_squared()
		if d < near and at.dot(way) > 0.0 and way.cross(at) * way.cross(to) < 0.0 and c.start[b] \
				.distance_to(c.start[o]) < PushBackTouch.touch(c, y, o) + PushBackTouch.touch(c, y, b):
			best = b
			near = d
	return best


## The step man `y` of `c` takes, `far` long, along the row of `o` and `b`, who close his way (`way`,
## closes_with): to the side of it his way leans to, by his right when it leans to neither, round the
## body of the one of the two on that side. So he reads the same side off either man, and comes out of
## the hollow instead of sliding back into it. Zero, and he holds, when another man or rock is in the
## way of that step. The sources give no rule for one man's way past a standing block: this is the
## sim's own.
static func step(c: Crowd, grid: Grid, look: float, y: int, o: int, b: int, way: Vector2,
		far: float) -> Vector2:
	var row: Vector2 = (c.start[b] - c.start[o]).normalized()
	var lean: float = row.dot(way)
	if lean == 0.0:
		lean = row.dot(Vector2(-way.y, way.x))   # his right, in the y-down frame
	var f: int = b if lean > 0.0 else o   # the man of the two he goes round
	var apart: Vector2 = (c.start[f] - c.start[y]).normalized()
	var along := Vector2(-apart.y, apart.x)
	along *= signf(along.dot(row) * lean) * far
	return along if PushBackSidestep._side_open(c, grid, look, y, f, along) else Vector2.ZERO


## Whether man `b` of `c` is of another unit than `y` and stood when the tick began.
static func _stands_apart(c: Crowd, y: int, b: int) -> bool:
	return c.group[b] != c.group[y] and c.seen[b].length() <= SoldierBodies.REST_SPEED \
			and not c.passes(y, b)
