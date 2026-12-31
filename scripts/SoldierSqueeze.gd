class_name SoldierSqueeze
extends RefCounted
## The force pressed on each man this soldier tick (SoldierPushBack.Crowd.compression), read once
## contact is done, from what each man passes on (SoldierSqueezePass). What he passes to nobody,
## read once all is passed, he bears: on rock or a trunk, his drive into it as his step put it there
## and the press his legs do not hold as far as it goes into it the way it presses him, where he
## stands, and the rest on his legs. A contact presses on both its men with the larger force
## passed across it. So a file of k men driven into a man against rock presses him with k men's
## push and the rock pushes back with that less his own. The edge of his ground is no body and
## bears nothing; a felled man is in no body contact.


## Write the force pressed on each man of `c` into c.compression, over the pairs `touching` of
## settle's `pairs` (each pair whose two men touch, PushBackTouch.touching).
static func solve(c: SoldierPushBack.Crowd, pairs: PackedInt32Array, touching: PackedInt32Array,
		delta: float) -> void:
	var n: int = c.pos.size()
	c.compression.fill(0.0)
	var links: Array = SoldierSqueezeLinks.build(c, pairs, touching, delta)
	var drive: PackedFloat32Array = links[0]
	var src: PackedInt32Array = links[1]
	var dst: PackedInt32Array = links[2]
	var bear: PackedFloat32Array = links[4]
	var m: int = src.size()
	SimOps.add(SimOps.CONTACT_PAIR, pairs.size() / 2 + m)
	if m == 0 and drive.count(0.0) == n:
		return   # no man drives into a body, the rock or a trunk, or passes a press on
	var passed: Array = SoldierSqueezePass.run(c, links, delta)
	var flow: PackedFloat32Array = passed[0]
	var pressed: PackedFloat32Array = passed[1]
	var way: PackedVector2Array = passed[2]
	var outs: Array[PackedInt32Array] = passed[3]
	var back: PackedInt32Array = passed[4]
	for i in range(n):   # what he passes to nobody, on the rock or the trunk he goes most into
		var hold: Vector2 = out(c, i, drive[i], pressed[i], way[i], delta)
		var kept: float = hold[1]
		for e in outs[i]:
			kept -= flow[e]
		if kept > 0.0:   # no more than he passes to nobody
			var w: Vector2 = way[i].normalized()
			var share: float = maxf(PushBackHold.rock_into(c, i, w, true), PushBackHold.trunk_into(c, i, w))
			c.compression[i] += minf(kept, bear[i] + (pressed[i] - hold[0]) * share)
	for e in range(m):   # each contact once, with the larger force passed across it
		if back[e] < 0 or e < back[e]:
			var f: float = maxf(flow[e], flow[back[e]] if back[e] >= 0 else 0.0)
			c.compression[src[e]] += f
			c.compression[dst[e]] += f


## (what his legs hold of `pressed`, all man `i` of `c` pushes with) when he drives with `drive`,
## pressed the way `way`: his legs hold as much of the press as the strength his own step does not
## take, and a step back against the press takes none of it, for that drive is the holding.
static func out(c: SoldierPushBack.Crowd, i: int, drive: float, pressed: float, way: Vector2,
		delta: float) -> Vector2:
	var own: Vector2 = SoldierSqueezeLinks.own_step(c, i)
	own -= way.normalized() * minf(0.0, own.dot(way.normalized()))
	var spent: float = minf(c.strength[i], c.mass[i] * own.length() / (delta * delta))
	var held: float = minf(pressed, c.strength[i] - spent)
	return Vector2(held, drive + pressed - held)
