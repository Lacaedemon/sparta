class_name PushBackStopShort
extends RefCounted
## SoldierPushBack's stopping short: a man does not walk into a comrade's body.

const Crowd = preload("res://scripts/PushBackCrowd.gd")
const Grid = preload("res://scripts/PushBackGrid.gd")


## First a man pressed by the comrade he dresses on steps off with him (PushBackDress). Then
## each man of `c` who stops short gives up the part of his step that would carry him into a
## comrade's body, for every comrade pair in `pairs`; then two men who block each other give way
## (_give_way), and a man held up with no way round follows his file leader (PushBackFollow).
## His step is then the step he took: a man who stopped short of another is no
## longer coming on at him, so he pushes back on him (_part).
static func _stop_short(c: Crowd, pairs: PackedInt32Array, delta: float, grid: Grid,
		look: float, longest: float) -> void:
	PushBackDress._step_off(c, delta)
	var want: PackedVector2Array = c.step.duplicate()   # each man's own step, before any stop
	var standing: PackedByteArray = PushBackDoubt._standing(c, want, delta)   # on their own places
	var cut := PackedByteArray()   # [k]: i stopped short of j; [k + 1]: j of i
	cut.resize(pairs.size())
	var ahead := PackedInt32Array()   # the comrade each man found in his way (_ahead), or -1
	ahead.resize(c.pos.size())
	var beside := PackedInt32Array()   # the comrade each man found coming beside his way, or -1
	beside.resize(c.pos.size())
	var rush: PackedInt32Array = PushBackBrake._brake_for(c, delta, grid, longest, ahead, beside)
	var walked: PackedVector2Array = c.pos.duplicate()   # where each man's step, braked, ends
	# Stopping short of one comrade can slide a man along him into another, so the pairs are
	# walked again while any man still had too much of his step; a pass per Gauss-Seidel round.
	for round_count in range(maxi(1, SoldierPushBack.iterations)):
		var fired: bool = false
		for k in range(0, pairs.size(), 2):
			var i: int = pairs[k]
			var j: int = pairs[k + 1]
			if c.team[i] != c.team[j] or c.down[i] == 1 or c.down[j] == 1:
				continue
			# Two men coming at each other get by through the rule of the road (_give_way), not by
			# sliding along each other: a man stopped short of one goes on until the two touch.
			var meeting: bool = standing[i] == 0 and standing[j] == 0 \
					and PushBackLanes._meeting(c, i, j, want)
			if c.stops[i] == 1 and rush[i] != j and c.step[i] != Vector2.ZERO and _stop(c, i, j):
				cut[k] = 1
				fired = true
				if meeting:
					c.pos[i] = _up_to(c, i, j, walked)
			if c.stops[j] == 1 and rush[j] != i and c.step[j] != Vector2.ZERO \
					and _stop(c, j, i):
				cut[k + 1] = 1
				fired = true
				if meeting:
					c.pos[j] = _up_to(c, j, i, walked)
		if not fired:
			break
	PushBackWedge._halt_wedged(c, pairs, cut, want, rush)
	var near := pairs.duplicate()   # the pairs, then each man and the comrades ahead and beside him
	for m in range(c.pos.size()):
		if ahead[m] >= 0:
			near.append(m)
			near.append(ahead[m])
		if beside[m] >= 0:
			near.append(m)
			near.append(beside[m])
	PushBackBeside._keep_beside(c, near, want, standing)
	var doubt: PackedByteArray = PushBackGiveWay._give_way(c, pairs, cut, want, delta, grid, look,
			ahead)
	PushBackFollow._follow(c, pairs, cut, delta, doubt)
	for i in range(c.pos.size()):
		c.step[i] = c.pos[i] - c.start[i]


## Where man `i` of `c`, meeting comrade `j`, comes to: along his own step, which ends at `walked`,
## until the two touch, `j` taking his own step the while. No way along it when they touch already.
static func _up_to(c: Crowd, i: int, j: int, walked: PackedVector2Array) -> Vector2:
	var apart: Vector2 = c.start[i] - c.start[j]
	var mine: Vector2 = walked[i] - c.start[i]
	var both: Vector2 = mine - (walked[j] - c.start[j])
	return c.start[i] + mine * PushBackWedge._share_before(apart, both,
			minf(PushBackTouch.touch(c, i, j), apart.length()))


## Man `i` stops short of comrade `j`: he ends his step no nearer to where `j` stood when the tick
## began than touching (or than he stood, if nearer), plus what `j` steps away from him, and he
## sheds the speed that would carry him on into `j` beyond the speed `j` draws away at. Returns
## whether he stopped short.
static func _stop(c: Crowd, i: int, j: int) -> bool:
	if c.stops[i] == 0:
		return false
	var excess: float = PushBackTouch._excess(c, i, j)
	if excess <= PushBackTouch._roundoff(c, i):
		return false
	var n: Vector2 = PushBackTouch._stop_normal(c, i, j)   # from j toward i
	c.pos[i] += n * excess
	var closing: float = -c.vel[i].dot(n) - maxf(0.0, -c.vel[j].dot(n))
	if closing > 0.0:
		c.vel[i] += n * closing
	return true
