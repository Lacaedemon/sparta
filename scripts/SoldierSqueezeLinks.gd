class_name SoldierSqueezeLinks
extends RefCounted
## The links SoldierSqueeze passes force across, read once contact is done, and what each man
## drives with. A man drives into a body touching him when contact took away part of his own step
## toward it (beyond the roundoff of a position), with the force taking that much away took (mass
## times it, over delta squared), but never more than his legs push with (Crowd.strength): a press
## bears with the push men hold, not the jolt of stopping a run, which is a blow (PushBackStruck).
## He drives into the rock or a trunk as far as his step goes into it, and links to each body he
## drives into, in the share his step went into it, in wu. A man in no body link links to the men
## he pressed (Crowd.presses) and still touches, in shares of the impulse parting them, whether or
## not he drives into the rock. A felled man drives with nothing and is in no link.


## [drive, src, dst, wgt, frac] for crowd `c`: what each man drives with, each link's man, the man
## he passes to, and its share, and the share of each man's drive going into the rock or a trunk,
## as his step went into it and into bodies, over the pairs `touching` of settle's `pairs` (each
## pair whose two men touch, PushBackTouch.touching).
static func build(c: SoldierPushBack.Crowd, pairs: PackedInt32Array, touching: PackedInt32Array,
		delta: float) -> Array:
	var n: int = c.pos.size()
	var drive := PackedFloat32Array()
	drive.resize(n)
	var frac := PackedFloat32Array()
	frac.resize(n)
	var src := PackedInt32Array()
	var dst := PackedInt32Array()
	var wgt := PackedFloat32Array()
	var wide := PackedFloat32Array()   # [i]: how far his step went into bodies, in wu
	wide.resize(n)
	var touch := {}   # each touching pair, both ways, as from * n + to
	for q in touching:
		touch[pairs[2 * q] * n + pairs[2 * q + 1]] = true
		touch[pairs[2 * q + 1] * n + pairs[2 * q]] = true
		for d in [[pairs[2 * q], pairs[2 * q + 1]], [pairs[2 * q + 1], pairs[2 * q]]]:
			var a: int = d[0]
			var b: int = d[1]
			if c.down[a] == 1 or c.down[b] == 1:
				continue
			var s: float = _into(c, a, b)
			if s > PushBackRoundoff.at(c.pos[a]):
				drive[a] = maxf(drive[a], minf(c.strength[a], c.mass[a] * s / (delta * delta)))
				wide[a] += s
				src.append(a)
				dst.append(b)
				wgt.append(s)
	for i in range(n):
		if c.down[i] == 1:
			continue   # felled this tick: his legs push nothing
		# His whole own step into the rock, or the trunk it goes most into, however far short it began.
		var own: Vector2 = own_step(c, i)
		var into: float = maxf(PushBackHold.rock_into(c, i, own), PushBackHold.trunk_into(c, i, own))
		if into > PushBackRoundoff.at(c.pos[i]):
			drive[i] = maxf(drive[i], minf(c.strength[i], c.mass[i] * into / (delta * delta)))
			frac[i] = into / (into + wide[i])
	var p: PushBackPressed.Presses = c.presses
	for e in range(p.from.size()):   # shares in impulse: only for a man with no body link
		var a: int = p.from[e]
		var b: int = p.to[e]
		if wide[a] == 0.0 and c.down[a] == 0 and c.down[b] == 0 and touch.has(a * n + b):
			src.append(p.from[e])
			dst.append(p.to[e])
			wgt.append(p.j[e])
	return [drive, src, dst, wgt, frac]


## How much of man `a`'s own step contact took away toward man `b` of `c`, at most the part of his
## step that goes toward b: a man stepping away from b, however far another shoves him on, took
## none of his step toward b. What the solver's passes leave of his step as a deeper overlap with
## b was not let through either.
static func _into(c: SoldierPushBack.Crowd, a: int, b: int) -> float:
	var toward: Vector2 = (c.start[b] - c.start[a]).normalized()
	var t: float = PushBackTouch.touch(c, a, b)
	var deeper: float = (t - c.pos[a].distance_to(c.pos[b])) \
			- maxf(0.0, t - c.start[a].distance_to(c.start[b]))
	return minf(maxf(0.0, c.step[a].dot(toward)),
			(c.step[a] - (c.pos[a] - c.start[a])).dot(toward) + maxf(0.0, deeper))


## Man `i` of `c`'s own step as he took it: his step (Crowd.step) with what the rock and the trunks
## held him back off it in the body step before he was gathered (Crowd.held_off), so the part that
## went into them is read though the body step took it away.
static func own_step(c: SoldierPushBack.Crowd, i: int) -> Vector2:
	return c.step[i] - c.held_off[i]
