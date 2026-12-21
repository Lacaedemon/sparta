class_name PushBackGiveWay
extends RefCounted
## SoldierPushBack's rule of the road between two comrades in each other's way.

const Crowd = preload("res://scripts/PushBackCrowd.gd")
const Grid = preload("res://scripts/PushBackGrid.gd")


## The rule of the road for each man of `c` who stops short of others (none running from the enemy,
## nor riding a runner down). A man under his own steering never walks into a comrade, so any
## passing happens before they touch. Each man decides for himself, from what he saw as the pass
## began: where he and the comrade stood, the steps they had taken of their own (`want`), and how far
## he himself is from his own place. Nobody reads what another decides this tick, so two men may both
## step aside, and no man's choice hangs on the order the men are taken in.
## A man is in a comrade's way when he stopped short of him (`cut`) and still gets nowhere on his
## own step (_gets_on), or when the two come down each other's lane (_in_lane). Read among the pairs
## and each man with the comrade he found in his way (`ahead`, _look_ahead).
## A man in the way steps aside when his own step heads for the comrade (PushBackYield._heads): a
## man standing at his place (no step of his own, or within a step of it, PushBackDoubt._on_place)
## heads for nobody and holds. Stepping aside (PushBackSidestep._sidestep) is read afresh each tick,
## so he keeps stepping aside until he is out of the other's lane; PushBackBeside._keep_beside then
## stops him closing back in until they are past, and he goes on. He steps aside once a tick, for
## the nearest of the comrades in his way, as they stood when the tick began; of two as near, for
## the one his sidestep takes him the more to his right ("keep right", as _sidestep), then the more
## along his way. One exception to going round: a walker stopped short of a man of his own file who
## stands between him and his place waits on him (_keeps_behind), and that man does not step aside
## for him either, so the file keeps its order. And a man whose own place lies under the body of a
## man of another unit (PushBackFollow._place_taken) has no side to go round to: a side read afresh
## each tick off where the two stand turns him back and forth. He is in doubt, so he does not step
## aside but follows his leader (PushBackFollow._follow), at this meet or any other. Returns, per
## man, 1 for each man in doubt so.
static func _give_way(c: Crowd, pairs: PackedInt32Array, cut: PackedByteArray,
		want: PackedVector2Array, delta: float, grid: Grid, look: float,
		ahead: PackedInt32Array) -> PackedByteArray:
	var n: int = c.pos.size()
	var doubt := PackedByteArray()   # the men whose place lies under a man of another unit
	doubt.resize(n)
	var meets := pairs.duplicate()   # the pairs, then each man and the comrade in his way
	for m in range(n):
		if ahead[m] >= 0:
			meets.append(m)
			meets.append(ahead[m])
	var step := PackedVector2Array()   # the sidestep each man picked, from where he began the tick
	step.resize(n)
	var nearest := PackedFloat64Array()   # how far off the comrade he picked it for stood
	nearest.resize(n)
	nearest.fill(INF)
	var met: int = pairs.size()
	for k in range(0, meets.size(), 2):
		var i: int = meets[k]
		var j: int = meets[k + 1]
		if c.team[i] != c.team[j] or c.down[i] == 1 or c.down[j] == 1 \
				or c.stops[i] == 0 or c.stops[j] == 0:
			continue
		for side in range(2):
			var m: int = i if side == 0 else j
			var o: int = j if side == 0 else i
			var stuck: bool = k < met and cut[k + side] == 1 and not PushBackYield._gets_on(c, m, want)
			if not stuck and not PushBackLanes._in_lane(c, m, o, want):
				continue
			if not PushBackYield._heads(c, m, o, want, delta) or PushBackLanes._keeps_behind(c, m, o) \
					or PushBackLanes._keeps_behind(c, o, m):
				continue
			if PushBackFollow._place_taken(c, grid, look, m):
				doubt[m] = 1
				continue
			var s: Vector2 = PushBackSidestep._sidestep(c, grid, look, m, o, want, delta)
			var d: float = c.start[m].distance_squared_to(c.start[o])
			if s != Vector2.ZERO and _rather(c, m, want, d, s, nearest[m], step[m]):
				nearest[m] = d
				step[m] = s
	for m in range(n):
		if step[m] != Vector2.ZERO and doubt[m] == 0:
			c.pos[m] = c.start[m] + step[m]
			c.vel[m] = Vector2.ZERO
	return doubt


## Whether man `m` of `c` would rather take sidestep `s`, for a comrade standing `d` off (squared),
## than `had`, picked for one standing `was` off: the nearer comrade, and of two as near, the step
## the more to his right along his way (PushBackSidestep._way), then the more along it.
static func _rather(c: Crowd, m: int, want: PackedVector2Array, d: float, s: Vector2, was: float,
		had: Vector2) -> bool:
	if d != was:
		return d < was
	var way: Vector2 = PushBackSidestep._way(c, m, want)
	var right: Vector2 = Vector2(-way.y, way.x)   # in the y-down frame
	if s.dot(right) != had.dot(right):
		return s.dot(right) > had.dot(right)
	return s.dot(way) > had.dot(way)
