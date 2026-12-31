class_name PushBackWedge
extends RefCounted
## SoldierPushBack's wedged men, and whether two comrades are passing each other.
## native/src/ copies this in C++ (native/README.md): change both together.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## A man of `c` who stopped short of two comrades or more (`cut`) is wedged between them when no
## slide along them is open to him: after the rounds of stopping short his step still carries him
## into a comrade he stops short of (one of them, or a third his slide took him into in the last
## round; never one he is rushing into, `rush`, nor a man down), or what is left of it no longer
## takes him any way along his own step `want` (the men stand across his way, ahead to either side
## of him). In the first case he shortens his step to what is clear of every comrade
## (_clear_share), and keeps that share of his speed: between two men standing he soon has none of
## it, and between two marching on ahead of him he comes on a shade slower than they, not at a
## stand. In the second he stands where he began the tick, and sheds his speed. A man passing
## between two who stand a body's width either side of his line is not wedged: sliding along the one
## is sliding along the other, and he goes on between them.
static func _halt_wedged(c: Crowd, pairs: PackedInt32Array, cut: PackedByteArray,
		want: PackedVector2Array, rush: PackedInt32Array) -> void:
	if cut.find(1) < 0:
		return   # nobody stopped short
	var n: int = c.pos.size()
	var stopped := PackedInt32Array()   # how many comrades each man stopped short of
	stopped.resize(n)
	for k in range(0, pairs.size(), 2):
		stopped[pairs[k]] += cut[k]
		stopped[pairs[k + 1]] += cut[k + 1]
	var share := PackedFloat32Array()   # how much of his step is clear of his comrades
	share.resize(n)
	share.fill(1.0)
	for k in range(0, pairs.size(), 2):
		for side in range(2):
			var i: int = pairs[k + side]
			var j: int = pairs[k + 1 - side]
			if stopped[i] >= 2 and c.team[i] == c.team[j] and c.down[i] == 0 and c.down[j] == 0 \
					and rush[i] != j and c.dresses[j] != i \
					and PushBackTouch._excess(c, i, j) > PushBackTouch._roundoff(c, i):
				share[i] = minf(share[i], _clear_share(c, i, j))
	for i in range(n):
		if stopped[i] < 2:
			continue
		if (c.pos[i] - c.start[i]).dot(want[i]) <= 0.0:
			share[i] = 0.0
		if share[i] < 1.0:
			c.pos[i] = c.start[i] + (c.pos[i] - c.start[i]) * share[i]
			c.vel[i] *= share[i]


## How much of man `i` of `c`'s step, as it now stands, he can take before he comes into comrade
## `j`: up to the point where he would be nearer than PushBackTouch._excess allows both to where `j`
## stood when the tick began and to where j's own step takes him.
static func _clear_share(c: Crowd, i: int, j: int) -> float:
	var apart: Vector2 = c.start[i] - c.start[j]
	var off: float = minf(PushBackTouch.touch(c, i, j), apart.length())
	var step: Vector2 = c.pos[i] - c.start[i]
	return maxf(_share_before(apart, step, off), _share_before(apart - c.step[j], step, off))


## How much of `step`, taken from `from`, ends before it comes within `off` of the origin: all of it
## (1) when it never does, none when it starts there and goes on in.
static func _share_before(from: Vector2, step: Vector2, off: float) -> float:
	var toward: float = -from.dot(step)
	if toward <= 0.0:
		return 1.0
	var outside: float = from.length_squared() - off * off
	var root: float = toward * toward - step.length_squared() * outside
	if root <= 0.0:
		return 1.0
	return clampf((toward - sqrt(root)) / step.length_squared(), 0.0, 1.0)


## Whether comrades `i` and `j` of `c` are passing each other (PushBackBeside._keep_beside).
static func _passing(c: Crowd, i: int, j: int, want: PackedVector2Array) -> bool:
	if want[i].dot(want[j]) >= 0.0:
		return false   # not stepping against each other
	if PushBackSidestep._way(c, i, want).dot(PushBackSidestep._way(c, j, want)) < 0.0:
		return true    # their places lie opposite ways
	return _coming_off_place(c, want, j, i) or _coming_off_place(c, want, i, j)


## Whether man `o` of `c` stands on comrade `m`'s place (his body covers it: within `touch` of it,
## the two bodies' width at contact) and steps toward `m` (his own step `want` has a part toward
## him), so the two must get by each other. A man with no place (Crowd.place zero) has none to stand on.
static func _coming_off_place(c: Crowd, want: PackedVector2Array, o: int, m: int) -> bool:
	if c.place[m] == Vector2.ZERO:
		return false
	return c.start[o].distance_to(c.start[m] + c.place[m]) < PushBackTouch.touch(c, o, m) \
			and want[o].dot(c.start[m] - c.start[o]) > 0.0
