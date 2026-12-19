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
	if cut.find(1) < 0:
		return   # nobody stopped short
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


## Two comrades of `c` passing each other do not close sideways until they are past: until their
## bodies no longer overlap along the line of their travel (their steps' difference), neither takes
## the part of his step that carries him across the other's lane (the line of the other's own step)
## toward him. A man who stepped aside to let the other by so holds his ground beside him, and goes
## back to his own line once they are clear.
##
## Each reads it from what he sees of himself and the one comrade he meets (_passing): their own
## steps `want` have opposed parts, and either their ways (PushBackSidestep._way) are opposed, or
## one of them stands on the other's place and steps toward him, so the two must get by each other
## (_coming_off_place). Two men whose places lie the same way are otherwise not passing each other,
## though one held up behind a body creeps a little back or across for a tick and so steps against
## the other; nor is a man who stands on a comrade's place and steps on along his own way, away
## from him, as the men of a file closing up do.
static func _keep_beside(c: Crowd, pairs: PackedInt32Array, want: PackedVector2Array) -> void:
	for k in range(0, pairs.size(), 2):
		var i: int = pairs[k]
		var j: int = pairs[k + 1]
		if c.team[i] != c.team[j] or c.down[i] == 1 or c.down[j] == 1:
			continue
		if not _passing(c, i, j, want):
			continue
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


## Whether comrades `i` and `j` of `c` are passing each other (_keep_beside).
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
