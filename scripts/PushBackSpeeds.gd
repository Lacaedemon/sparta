class_name PushBackSpeeds
extends RefCounted
## SoldierPushBack's contact speeds, once the bodies are parted.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## Change the speeds of the touching men of `c` (among `pairs`, whose touching distances squared
## `touch_sq` holds) once settle() has parted their bodies, with what each man's strength has left
## this tick (`left`). Returns how many looks at a pair it took.
static func _contact_speeds(c: Crowd, pairs: PackedInt32Array, touch_sq: PackedFloat32Array,
		left: PackedFloat32Array, delta: float) -> int:
	PushBackTouch._touch_sq(c, pairs, touch_sq)
	# TODO(#2157): a relative margin, not roundoff; PushBackFelt._touching reads touching otherwise.
	var near_sq: float = (1.0 + 1e-4) * (1.0 + 1e-4)
	# Enemies collide first. A blow one pair takes can set its man closing on another foe, so their
	# passes run until none changes a speed, up to the solver's pass count (a convergence count, as
	# for parting). A pair whose two speeds are, bit for bit, as its own last meeting left them is
	# passed by: nothing has touched either man since they were made one, and what they still read
	# as closing along a slant is how a float stores the speed they share, not a step of theirs.
	# Only a blow from another pair, which changes a speed, brings them to meet again. Then comrades
	# meet each other, once (PushBackComrades._go_together): a man struck from the front with a
	# comrade at his back meets him whichever pair the grid walk found first, and the man who struck
	# him, still coming on, meets him again next tick, a body the heavier for the file behind him.
	var foes := PackedInt32Array()   # the touching pairs of enemies, and those of comrades
	var comrades := PackedInt32Array()
	# Every pair touching (PushBackTouch.touching), in the grid walk's order: what the press stop
	# and the squeeze read, so no margin decides who is held fast or who bears a press.
	var touching := PackedInt32Array()
	for q in range(pairs.size() / 2):
		var i: int = pairs[2 * q]
		var j: int = pairs[2 * q + 1]
		if PushBackTouch.touching(c, i, j):
			touching.append(q)
		if c.pos[i].distance_squared_to(c.pos[j]) > touch_sq[q] * near_sq:
			continue   # the cheap test, before either call
		if c.team[i] == c.team[j]:
			comrades.append(q)
		else:
			foes.append(q)
	var looks: int = pairs.size() / 2 + comrades.size()   # the test above, the comrades' pass below
	var before: PackedVector2Array = c.vel.duplicate()   # as each man's own step left him
	var blow := PackedByteArray()   # [q]: pair q's runner has taken his blow this tick
	blow.resize(pairs.size() / 2)
	var met := PackedByteArray()   # [q]: pair q has met this tick, its speeds then in `left_at`
	met.resize(pairs.size() / 2)
	var left_at := PackedVector2Array()   # [2q], [2q + 1]: i's, j's speeds as q last left them
	left_at.resize(pairs.size())
	for _pass in range(maxi(1, SoldierPushBack.iterations)):
		looks += foes.size()
		var changed: bool = false
		for q in foes:
			var i: int = pairs[2 * q]
			var j: int = pairs[2 * q + 1]
			if met[q] == 1 and c.vel[i] == left_at[2 * q] and c.vel[j] == left_at[2 * q + 1]:
				continue
			if PushBackCollide._collide(c, i, j, left, before, delta, blow, q):
				changed = true
				met[q] = 1
				left_at[2 * q] = c.vel[i]
				left_at[2 * q + 1] = c.vel[j]
		if not changed:
			break
	PushBackStruck._hurt(c)   # each runner once, by what all his blows summed to
	for q in comrades:
		PushBackComrades._go_together(c, pairs[2 * q], pairs[2 * q + 1], before)
	# Men held fast stop the men behind them down the whole press (SoldierPressStop), but for the
	# two men of a pair a blow fell on: the striker still comes on at the man he struck.
	looks += SoldierPressStop.settle(c, pairs, touching, blow, met)
	# The edge of his ground holds off what foes' and comrades' blows alike left him.
	PushBackGround._keep_on_ground(c, before, delta)
	# Then the force on each man, read from what contact took of each man's own step.
	SoldierSqueeze.solve(c, pairs, touching, delta)
	return looks
