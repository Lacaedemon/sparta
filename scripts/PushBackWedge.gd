class_name PushBackWedge
extends RefCounted
## SoldierPushBack's wedged men, and comrades passing beside each other.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## A man of `c` who stopped short of two comrades or more (`cut`) is wedged between them when no
## slide along them is open to him: after the rounds of stopping short his step still carries him
## into a comrade he stops short of (one of them, or a third his slide took him into in the last
## round; never one he is rushing into, `rush`, nor a man down), or what is left of it no longer
## takes him any way along his own step `want` (the men stand across his way, ahead to either side
## of him). He then stands where he began the
## tick, which takes him into no one, and sheds his speed. A man passing between two who stand a
## body's width either side of his line is not wedged: sliding along the one is sliding along the
## other, and he goes on between them.
static func _halt_wedged(c: Crowd, pairs: PackedInt32Array, cut: PackedByteArray,
		want: PackedVector2Array, rush: PackedInt32Array) -> void:
	var n: int = c.pos.size()
	var stopped := PackedInt32Array()   # how many comrades each man stopped short of
	stopped.resize(n)
	for k in range(0, pairs.size(), 2):
		stopped[pairs[k]] += cut[k]
		stopped[pairs[k + 1]] += cut[k + 1]
	var into := PackedByteArray()   # 1 for a man his step still carries into a comrade
	into.resize(n)
	for k in range(0, pairs.size(), 2):
		for side in range(2):
			var i: int = pairs[k + side]
			var j: int = pairs[k + 1 - side]
			if stopped[i] >= 2 and c.team[i] == c.team[j] and c.down[i] == 0 and c.down[j] == 0 \
					and rush[i] != j and PushBackTouch._excess(c, i, j) > PushBackTouch._roundoff(c, i):
				into[i] = 1
	for i in range(n):
		if stopped[i] >= 2 and (into[i] == 1 or (c.pos[i] - c.start[i]).dot(want[i]) <= 0.0):
			c.pos[i] = c.start[i]
			c.vel[i] = Vector2.ZERO


## Two comrades of `c` passing each other (their own steps `want` have opposed parts) do not close
## sideways until they are past: until their bodies no longer overlap along the line of their
## travel (their steps' difference), neither takes the part of his step that carries him across
## the other's lane (the line of the other's own step) toward him. A man who stepped aside to let
## the other by so holds his ground beside him, and goes back to his own line once they are clear.
static func _keep_beside(c: Crowd, pairs: PackedInt32Array, want: PackedVector2Array) -> void:
	for k in range(0, pairs.size(), 2):
		var i: int = pairs[k]
		var j: int = pairs[k + 1]
		if c.team[i] != c.team[j] or c.down[i] == 1 or c.down[j] == 1:
			continue
		if want[i].dot(want[j]) >= 0.0:
			continue   # not passing each other
		var travel: Vector2 = want[i] - want[j]
		var t_len: float = travel.length()
		if t_len <= 0.0:
			continue
		travel /= t_len
		if (c.start[j] - c.start[i]).dot(travel) <= -PushBackTouch.touch(c, i, j):
			continue   # past each other
		for side in range(2):
			var m: int = i if side == 0 else j
			var o: int = j if side == 0 else i
			# The other's lane runs along his own step; m keeps from closing across it toward him.
			var lane: Vector2 = want[o].normalized()
			var off: Vector2 = c.start[o] - c.start[m]
			var toward: Vector2 = off - lane * off.dot(lane)
			var t_off: float = toward.length()
			if t_off <= SoldierPushBack.COINCIDENT:
				continue   # square in his lane: the rule of the road settles it
			toward /= t_off
			var closing: float = (c.pos[m] - c.start[m]).dot(toward)
			if closing > 0.0:
				c.pos[m] -= toward * closing
				c.vel[m] -= toward * maxf(0.0, c.vel[m].dot(toward))
