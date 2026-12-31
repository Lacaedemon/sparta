class_name SoldierSqueeze
extends RefCounted
## The force pressed on each man this soldier tick (SoldierPushBack.Crowd.compression), read once
## contact is done (SoldierSqueezePass). The rock and the trunks bear the share of his drive his
## step put into them, and their share, where he stands, of the presses' vector sum past his legs'
## hold (PushBackHold.rock_into). The press is cast onto the faces and trunks together, so a wedge of
## them bears all of a press going between them; the drive takes the larger of the rock's reading of
## his step and the trunks' (SoldierSqueezeLinks.build). He passes the rest on, and his legs bear
## what he has nobody to pass to. A contact presses on both its men with the
## larger force passed across it. The edge of his ground is no body and bears nothing; a felled
## man is in no body contact.


## Add the force pressed on each man of `c` to c.compression, over the `touching` `pairs`.
static func solve(c: SoldierPushBack.Crowd, pairs: PackedInt32Array, touching: PackedInt32Array,
		delta: float) -> void:
	var n: int = c.pos.size()
	var links: Array = SoldierSqueezeLinks.build(c, pairs, touching, delta)
	var drive: PackedFloat32Array = links[0]
	var src: PackedInt32Array = links[1]
	var dst: PackedInt32Array = links[2]
	var m: int = src.size()
	SimOps.add(SimOps.CONTACT_PAIR, pairs.size() / 2 + m)
	if m == 0 and drive.count(0.0) == n:
		return   # no man drives into a body, the rock or a trunk, or passes a press on
	var passed: Array = SoldierSqueezePass.run(c, links, delta)
	var flow: PackedFloat32Array = passed[0]
	var back: PackedInt32Array = passed[3]
	for i in range(n):
		c.compression[i] += out(c, i, drive[i], passed[1][i], passed[2][i], links[4][i], delta).z
	for e in range(m):   # each contact once, with the larger force passed across it
		if back[e] < 0 or e < back[e]:
			var f: float = maxf(flow[e], flow[back[e]] if back[e] >= 0 else 0.0)
			c.compression[src[e]] += f
			c.compression[dst[e]] += f


## (what his legs hold of `pressed`, what man `i` of `c` passes on, what the rock and the trunks
## bear) when he drives with `drive`, `frac` of it into them, pressed the way `way`: his legs hold as much of
## the press as the strength his own step does not take, and a step back against the press takes
## none of it, for that drive is the holding.
static func out(c: SoldierPushBack.Crowd, i: int, drive: float, pressed: float, way: Vector2,
		frac: float, delta: float) -> Vector3:
	var w: Vector2 = way.normalized()
	var own: Vector2 = SoldierSqueezeLinks.own_step(c, i)
	own -= w * minf(0.0, own.dot(w))
	var spent: float = minf(c.strength[i], c.mass[i] * own.length() / (delta * delta))
	var held: float = minf(pressed, c.strength[i] - spent)
	var rock: float = drive * frac
	if way.length() > held:   # the presses push him into it as their vector sum, past his legs' hold
		rock += (way.length() - held) * PushBackHold.rock_into(c, i, w, true)
	return Vector3(held, drive + pressed - held - rock, rock)
