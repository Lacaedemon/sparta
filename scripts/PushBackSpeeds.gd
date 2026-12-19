class_name PushBackSpeeds
extends RefCounted
## SoldierPushBack's contact speeds, once the bodies are parted.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## Change the speeds of the touching men of `c` (among `pairs`, whose touching distances squared
## `touch_sq` holds) once settle() has parted their bodies, with what each man's strength has left
## this tick (`left`). Returns how many walks over the pairs it took.
static func _contact_speeds(c: Crowd, pairs: PackedInt32Array, touch_sq: PackedFloat32Array,
		left: PackedFloat32Array, delta: float) -> int:
	PushBackTouch._touch_sq(c, pairs, touch_sq)
	var near_sq: float = (1.0 + 1e-4) * (1.0 + 1e-4)   # touching, give or take roundoff
	# Enemies collide first. A blow one pair takes can set its man closing on another foe, so their
	# passes run until none changes a speed, up to the solver's pass count (a convergence count, as
	# for parting). Then comrades meet each other, once (PushBackComrades._go_together): a man struck
	# from the front with a comrade at his back meets him whichever pair the grid walk found first,
	# and the man who struck him, still coming on, meets him again next tick, a body the heavier for
	# the file behind him.
	var touching := PackedByteArray()
	touching.resize(pairs.size() / 2)
	for q in range(pairs.size() / 2):
		if c.pos[pairs[2 * q]].distance_squared_to(c.pos[pairs[2 * q + 1]]) <= touch_sq[q] * near_sq:
			touching[q] = 1   # the cheap test, before either call
	var walks: int = 2   # the touching test above and the comrades' pass below
	var before: PackedVector2Array = c.vel.duplicate()   # as each man's own step left him
	var blow := PackedByteArray()   # [q]: pair q's runner has taken his blow this tick
	blow.resize(pairs.size() / 2)
	for _pass in range(maxi(1, SoldierPushBack.iterations)):
		walks += 1
		var changed: bool = false
		for q in range(pairs.size() / 2):
			var i: int = pairs[2 * q]
			var j: int = pairs[2 * q + 1]
			if touching[q] == 1 and c.team[i] != c.team[j] \
					and PushBackCollide._collide(c, i, j, left, before, delta, blow, q):
				changed = true
		if not changed:
			break
	PushBackGround._keep_on_ground(c, before, delta)
	for q in range(pairs.size() / 2):
		var i: int = pairs[2 * q]
		var j: int = pairs[2 * q + 1]
		if touching[q] == 1 and c.team[i] == c.team[j]:
			PushBackComrades._go_together(c, i, j, before)
	return walks
