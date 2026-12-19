class_name PushBackDress
extends RefCounted
## SoldierPushBack's touch of the elbow: a man pressed by the comrade he dresses on steps off with
## him. The drill has each man feel the elbow of the man toward the guide, and, as he marches,
## "yield to pressure coming from the side of the guide, and resist that coming from the opposite
## side" (Hardee, Rifle and Infantry Tactics, 2nd ed., School of the Soldier, par. 327). So a guide
## who bears toward his own men is not shut in by them: the man beside him feels him come and gives,
## the next man feels that man, and so down the rank. The other way nothing gives: a man who comes
## on at the comrade he dresses on stops short of him (PushBackStopShort). Reading the ancient
## block by this modern drill is the sim's own modelling: no ancient source we have checked says
## which neighbour a man gives way to.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## Each man of `c` who dresses on a comrade (Crowd.dresses) steps off with him as far as that
## comrade's step presses into him (_yield_to). The comrade himself may have just stepped off with
## the man he dresses on, so each chain of men is walked from the guide's end outward, once a tick.
static func _step_off(c: Crowd, delta: float) -> void:
	var n: int = c.pos.size()
	var met := PackedByteArray()   # 1 for a man whose chain has been walked
	met.resize(n)
	for m in range(n):
		if c.dresses[m] < 0 or met[m] == 1:
			continue
		var chain := PackedInt32Array()   # m, the man he dresses on, and on toward the guide
		var k: int = m
		while k >= 0 and met[k] == 0:
			met[k] = 1
			chain.append(k)
			k = c.dresses[k]
		for q in range(chain.size() - 1, -1, -1):
			if c.dresses[chain[q]] >= 0:
				_yield_to(c, chain[q], c.dresses[chain[q]], delta)


## Man `m` of `c`, pressed by the comrade `o` he dresses on, adds to his own step the part of o's
## that comes into him, and to his speed the speed o comes on at, each no more than his own legs can
## give him in the tick. What he cannot give, `o` stops short of, as of any comrade.
static func _yield_to(c: Crowd, m: int, o: int, delta: float) -> void:
	if c.stops[m] == 0 or c.down[m] == 1 or c.down[o] == 1:
		return
	var press: float = PushBackTouch._excess(c, o, m)
	if press <= PushBackTouch._roundoff(c, m):
		return
	var n: Vector2 = PushBackTouch._stop_normal(c, o, m)   # from m toward o
	var legs: float = c.strength[m] / maxf(c.mass[m], 0.01) * delta   # the speed they can add
	var off: Vector2 = n * minf(press + maxf(0.0, c.step[m].dot(n)), legs * delta)
	c.pos[m] -= off
	c.step[m] -= off
	c.vel[m] -= n * clampf((c.vel[m] - c.vel[o]).dot(n), 0.0, legs)
