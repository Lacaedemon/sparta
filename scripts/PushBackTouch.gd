class_name PushBackTouch
extends RefCounted
## SoldierPushBack's touching distances, and how far a step takes a man too near.
## native/src/ copies this in C++ (native/README.md): change both together.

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


## Whether men `i` and `j` of `c` touch, apart: within the touching distance, give or take the
## roundoff in where each of the two stands (_roundoff). Two men no farther apart than that roundoff
## stand on one point, with no line between them here. PushBackFelt._touching reads the same
## distance but also counts two men standing on one point.
static func touching(c: Crowd, i: int, j: int) -> bool:
	var d: float = c.pos[i].distance_to(c.pos[j])
	var roundoff: float = _roundoff(c, i) + _roundoff(c, j)
	return d > roundoff and d <= touch(c, i, j) + roundoff


## The widest distance at which man `i` of `c` touches any other: no less than touch(c, i, j) for
## every j.
static func _widest(c: Crowd, i: int) -> float:
	return maxf(c.group_touch[c.group[i]], c.radius[i] + c.max_radius)


## The roundoff in man `i` of `c`'s position as the tick began (PushBackRoundoff.at).
static func _roundoff(c: Crowd, i: int) -> float:
	return PushBackRoundoff.at(c.start[i])


## Where man `i` of `c` holds off comrade `j`: where `j` stood when the tick began, or where j's own
## step takes him when that is farther from where man `i`'s step has taken him. So a comrade coming
## on at him is held off from where he stood, and one stepping away, or abreast of him, from where
## he steps to: two men marching shoulder to shoulder come no nearer, however long their steps.
static func _stood(c: Crowd, i: int, j: int) -> Vector2:
	var stepped: Vector2 = c.start[j] + c.step[j]
	if c.pos[i].distance_squared_to(stepped) > c.pos[i].distance_squared_to(c.start[j]):
		return stepped
	return c.start[j]


## The line from where man `i` of `c` holds off comrade `j` (_stood) toward where his step has taken
## him, as a unit vector: the way _stop holds `i` off `j`. Along the line between where the two stood
## when the step ends on it.
static func _stop_normal(c: Crowd, i: int, j: int) -> Vector2:
	var gap: Vector2 = c.pos[i] - _stood(c, i, j)
	var d: float = gap.length()
	if d > SoldierPushBack.COINCIDENT:
		return gap / d
	return (c.start[i] - c.start[j]).normalized()


## How much nearer than _stop allows him man `i`'s step has taken him to comrade `j` of `c` (none:
## zero or less). He may end the step no nearer to where he holds him off (_stood) than touching, or
## than the two stood if they stood nearer. Read where the step ends, not along the line where they
## stood: a man passing a body's width beside another comes no nearer to him than touching, however
## long his step.
static func _excess(c: Crowd, i: int, j: int) -> float:
	var t: float = touch(c, i, j)
	if c.pos[i].distance_squared_to(c.start[j]) >= t * t:
		return 0.0   # clear of where he stood: the cheap test, before the roots
	var d0: float = c.start[i].distance_to(c.start[j])
	if d0 <= SoldierPushBack.COINCIDENT:
		return 0.0
	return minf(d0, t) - c.pos[i].distance_to(_stood(c, i, j))
