class_name PushBackDress
extends RefCounted
## SoldierPushBack's touch of the elbow: a man pressed by the comrade he dresses on steps off with
## him. The drill has each man feel the elbow of the man toward the guide, and, as he marches,
## "yield to pressure coming from the side of the guide, and resist that coming from the opposite
## side" (Hardee, Rifle and Infantry Tactics, 2nd ed., School of the Soldier, par. 327). So a guide
## who bears toward his own men is not shut in by them: he does not stop short of the man who
## dresses on him (PushBackStopShort), who sets neither his feet nor his strength against him
## (PushBackPart), so the two go on together as their weights say. What a man feels of that press
## one tick (_feel) he steps off with the next, on his own legs (SoldierBodies.step), and so presses
## the next man, and so on down the rank. The other way nothing gives: a man who comes on at the
## comrade he dresses on stops short of him, and is braced against. Reading the ancient block by
## this modern drill is the sim's own modelling: no ancient source we have checked says which
## neighbour a man gives way to.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## Reads into `c` the comrade each of `u`'s `n` men dresses on (Crowd.dresses); `first` is the
## regiment's first man in the crowd. Nobody, while its men dress on no one.
static func _set_dressing(c: Crowd, u: Unit, n: int, first: int) -> void:
	if u._sim_dresses_on.size() != n:
		return
	for i in range(n):
		if u._sim_dresses_on[i] >= 0:
			c.dresses[first + i] = first + u._sim_dresses_on[i]


## What each man of `c` feels of the comrade he dresses on (Crowd.felt), once the bodies have
## settled: touching him, the speed that comrade's own step came on at him, away from him, when
## it is faster than the man's own step went that way; nothing else is a press.
static func _feel(c: Crowd) -> void:
	for m in range(c.pos.size()):
		var o: int = c.dresses[m]
		if o < 0 or c.down[m] == 1 or c.down[o] == 1:
			continue
		var gap: Vector2 = c.pos[m] - c.pos[o]
		var d: float = gap.length()
		# TODO(#2157): a relative margin, not roundoff; PushBackFelt._touching reads touching otherwise.
		if d <= SoldierPushBack.COINCIDENT or d > PushBackTouch.touch(c, m, o) * (1.0 + 1e-4):
			continue
		var n: Vector2 = gap / d   # from o toward m
		var came: float = c.own[o].dot(n)
		if came > maxf(0.0, c.own[m].dot(n)):
			c.felt[m] = n * came


## The velocity `want` of a man who felt `press` last tick (_feel): he goes the way he was pressed
## at least as fast as the man who pressed him came on.
## native/src/ copies this in C++ (native/README.md): change both together.
static func _yield_to(want: Vector2, press: Vector2) -> Vector2:
	var pace: float = press.length()
	if pace <= 0.0:
		return want
	var way: Vector2 = press / pace
	return want + way * maxf(0.0, pace - want.dot(way))
