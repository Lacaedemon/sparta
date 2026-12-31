class_name PushBackStopShort
extends RefCounted
## SoldierPushBack's stopping short: a man does not walk into a comrade's body.

const Crowd = preload("res://scripts/PushBackCrowd.gd")
const Grid = preload("res://scripts/PushBackGrid.gd")


## Each man of `c` who stops short gives up the part of his step that would carry him into a
## comrade's body, for every comrade pair in `pairs`, but not into the man who dresses on him
## (PushBackDress), nor the part of it he leans on one with (PushBackLean); then two men who block
## each other give way
## (_give_way), and a man held up with no way round follows his file leader (PushBackFollow).
## His step is then the step he took: a man who stopped short of another is no
## longer coming on at him, so he pushes back on him (_part).
static func _stop_short(c: Crowd, pairs: PackedInt32Array, delta: float, grid: Grid,
		look: float, longest: float) -> void:
	var want: PackedVector2Array = c.step.duplicate()   # each man's own step, before any stop
	var standing: PackedByteArray = PushBackDoubt._standing(c, want, delta)   # on their own places
	var cut := PackedByteArray()   # [k]: i stopped short of j; [k + 1]: j of i
	cut.resize(pairs.size())
	var ahead := PackedInt32Array()   # the comrade each man found in his way (_look_ahead), or -1
	ahead.resize(c.pos.size())
	var beside := PackedInt32Array()   # the comrade each man found coming beside his way, or -1
	beside.resize(c.pos.size())
	var rush: PackedInt32Array = PushBackBrake._brake_for(c, delta, grid, longest, ahead, beside)
	var walked: PackedVector2Array = c.pos.duplicate()   # where each man's step, braked, ends
	var halts := PushBackHalts.new(c, pairs, rush)
	var who: PackedInt32Array = halts.who
	var whom: PackedInt32Array = halts.whom
	var touch_sq: PackedFloat64Array = halts.touch_sq
	var pos: PackedVector2Array = c.pos   # the crowd's own array: it shows each man where he stands now
	var start: PackedVector2Array = c.start
	var fired := PackedByteArray()   # the men who stopped short in this round
	fired.resize(c.pos.size())
	var walk := PackedInt32Array(range(who.size()))   # the halts this round looks at
	# Stopping short of one comrade can slide a man along him into another, so the pairs are
	# walked again while any man still had too much of his step; a pass per Gauss-Seidel round.
	for round_count in range(maxi(1, SoldierPushBack.iterations)):
		fired.fill(0)
		for m in walk:
			var i: int = who[m]
			var j: int = whom[m]
			# The cheap test before the call: clear of where j stood, he has nothing to stop for.
			if pos[i].distance_squared_to(start[j]) < touch_sq[m] and _stop(c, i, j):
				cut[halts.at[m]] = 1
				fired[i] = 1
				# Two men coming at each other get by through the rule of the road (_give_way), not by
				# sliding along each other: a man stopped short of one goes on until the two touch.
				if standing[i] == 0 and standing[j] == 0 and PushBackLanes._meeting(c, i, j, want):
					c.pos[i] = PushBackLanes._up_to(c, i, j, walked)
		# Whether a man stops short of a comrade hangs, of all that changes in these rounds, on
		# where he himself stands. A man who stopped for nobody this round has not moved since each
		# of his halts said no, and would be told no again: only the others are walked again.
		walk = halts.of_men(walk, fired)
		if walk.is_empty():
			break
	PushBackWedge._halt_wedged(c, pairs, cut, want, rush)
	PushBackFelt._stopped(c, pairs, cut)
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


## Man `i` stops short of comrade `j`: he ends his step no nearer to where `j` stood when the tick
## began than touching (or than he stood, if nearer), plus what `j` steps away from him, and he
## sheds the speed that would carry him on into `j` beyond the speed `j` draws away at, read at the
## velocity `j` had as the tick began (Crowd.seen), as `i` saw him going on the last tick, not at
## the step `j` takes this tick or what `j`'s own stop took off him. The part of his step and speed
## that goes the way he leans on `j` (PushBackLean) he keeps: he stops short as the rest of it
## alone would carry him. Returns whether he stopped short.
static func _stop(c: Crowd, i: int, j: int) -> bool:
	if c.stops[i] == 0 or c.dresses[j] == i:
		return false
	var w: Vector2 = PushBackLean.way(c, i, j)
	var lean_step: Vector2 = PushBackLean.part(c.pos[i] - c.start[i], w)
	var lean_vel: Vector2 = PushBackLean.part(c.vel[i], w)
	c.pos[i] -= lean_step
	c.vel[i] -= lean_vel
	var stopped: bool = _stop_short_of(c, i, j)
	c.pos[i] += lean_step
	c.vel[i] += lean_vel
	return stopped


## _stop's stopping short of man `i` of `c` from comrade `j`, at his step and speed as they stand.
static func _stop_short_of(c: Crowd, i: int, j: int) -> bool:
	var excess: float = PushBackTouch._excess(c, i, j)
	if excess <= PushBackTouch._roundoff(c, i):
		return false
	var n: Vector2 = PushBackTouch._stop_normal(c, i, j)   # from j toward i
	c.pos[i] += n * excess
	var closing: float = -c.vel[i].dot(n) - maxf(0.0, -c.seen[j].dot(n))
	if closing > 0.0:
		c.vel[i] += n * closing
	return true
