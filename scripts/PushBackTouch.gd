class_name PushBackTouch
extends RefCounted
## SoldierPushBack's touching distances, and how far a step takes a man too near.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## Fill `out` with each pair's touching distance squared, one per pair of `pairs`, adding only the
## pairs `out` does not yet hold (pairs are only ever added, at the end).
static func _touch_sq(c: Crowd, pairs: PackedInt32Array, out: PackedFloat32Array) -> void:
	var group: PackedInt32Array = c.group
	var radius: PackedFloat32Array = c.radius
	for q in range(out.size(), pairs.size() / 2):
		var i: int = pairs[2 * q]
		var j: int = pairs[2 * q + 1]
		var t: float = c.group_touch[group[i]] if group[i] == group[j] else radius[i] + radius[j]
		out.append(t * t)


## The distance at which men `i` and `j` of `c` touch.
static func touch(c: Crowd, i: int, j: int) -> float:
	if c.group[i] == c.group[j]:
		return c.group_touch[c.group[i]]
	return c.radius[i] + c.radius[j]


## The widest distance at which man `i` of `c` touches any other: no less than touch(c, i, j) for
## every j.
static func _widest(c: Crowd, i: int) -> float:
	return maxf(c.group_touch[c.group[i]], c.radius[i] + c.max_radius)


## The roundoff in man `i` of `c`'s position (ROUNDOFF).
static func _roundoff(c: Crowd, i: int) -> float:
	return SoldierPushBack.ROUNDOFF * maxf(1.0, c.start[i].length())


## The line from where comrade `j` of `c` stood when the tick began toward where man `i`'s step
## has taken him, as a unit vector: the way _stop holds `i` off `j`. Along the line between where
## the two stood when the step ends on it.
static func _stop_normal(c: Crowd, i: int, j: int) -> Vector2:
	var gap: Vector2 = c.pos[i] - c.start[j]
	var d: float = gap.length()
	if d > SoldierPushBack.COINCIDENT:
		return gap / d
	return (c.start[i] - c.start[j]).normalized()


## How much nearer than _stop allows him man `i`'s step has taken him to where comrade `j` of `c`
## stood when the tick began (none: zero or less). He may end the step no nearer to it than
## touching, or than he stood if he stood nearer, less what `j` steps away from him. Read where
## the step ends, not along the line where they stood: a man passing a body's width beside another
## comes no nearer to him than touching, however long his step.
static func _excess(c: Crowd, i: int, j: int) -> float:
	var d0: float = c.start[i].distance_to(c.start[j])
	if d0 <= SoldierPushBack.COINCIDENT:
		return 0.0
	var n: Vector2 = _stop_normal(c, i, j)   # from j toward i
	var draw: float = maxf(0.0, -c.step[j].dot(n))
	return minf(d0, touch(c, i, j)) - draw - c.pos[i].distance_to(c.start[j])
