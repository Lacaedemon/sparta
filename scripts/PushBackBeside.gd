class_name PushBackBeside
extends RefCounted
## SoldierPushBack's comrades passing beside each other: neither closes on the other's lane.
## native/src/ copies this in C++ (native/README.md): change both together.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## Two comrades of `c` passing each other do not close sideways until they are past: until their
## bodies no longer overlap along the line of their travel (their steps' difference), neither takes
## the part of his step that carries him across the other's lane (the line of the other's own step)
## toward him. A man who stepped aside to let the other by so holds his ground beside him, and goes
## back to his own line once they are clear.
##
## Each reads it from what he sees of himself and the one comrade he meets
## (PushBackWedge._passing): their own steps `want` have opposed parts, and either their ways
## (PushBackSidestep._way) are opposed, or one of them stands on the other's place and steps toward
## him, so the two must get by each other (PushBackWedge._coming_off_place). Two men whose places
## lie the same way are otherwise not passing each other, though one held up behind a body creeps a
## little back or across for a tick and so steps against the other; nor is a man who stands on a
## comrade's place and steps on along his own way, away from him, as the men of a file closing up do;
## nor is a man standing on his own place (`standing`, PushBackDoubt._standing) passing anybody.
##
## A man running from the enemy (Crowd.stops, 0) presses on into his comrades and gives way to none of
## them (PushBackGiveWay), so he keeps no lane beside one either. The comrade he runs past keeps his.
static func _keep_beside(c: Crowd, pairs: PackedInt32Array, want: PackedVector2Array,
		standing: PackedByteArray) -> void:
	for k in range(0, pairs.size(), 2):
		var i: int = pairs[k]
		var j: int = pairs[k + 1]
		if want[i].dot(want[j]) >= 0.0 or c.team[i] != c.team[j] or c.down[i] == 1 or c.down[j] == 1:
			continue   # not passing (the cheap test before the call), or not two comrades standing
		if standing[i] == 1 or standing[j] == 1 or not PushBackWedge._passing(c, i, j, want):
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
			if c.stops[m] == 0:
				continue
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
