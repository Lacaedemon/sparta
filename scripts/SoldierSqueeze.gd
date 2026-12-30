class_name SoldierSqueeze
extends RefCounted
## The force pressed on each man this soldier tick (SoldierPushBack.Crowd.compression), read once
## contact is done. A man passes what he drives with and what presses him, less what his legs hold
## of the press (as much as the strength his own step does not take), across his links
## (SoldierSqueezeLinks) in their shares, never back along the force a man passed him. What he
## passes to nobody he bears: on rock or a trunk as far as all he pushes with goes into it (his
## drive along his step, and the press his legs do not hold the way it presses him), or on his
## legs. So a man driving a little toward the men pressing him on rock loads it as much as one
## standing still: what he holds and what he drives with change together. A contact presses on both its men with the
## larger force passed across it. So a file of k men driven into a man against rock presses him with
## k men's push and the rock pushes back with that less his own; two such files from both sides
## press him with both. The edge of his ground is no body and bears nothing; a felled man is in no
## body contact. Men are taken after every man passing to them (Kahn's sort), round a ring lowest
## index first: force reaching that man after he is taken counts only on the contact it crosses.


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
	var wgt: PackedFloat32Array = links[3]
	var m: int = src.size()
	SimOps.add(SimOps.CONTACT_PAIR, pairs.size() / 2 + m)
	if m == 0 and drive.count(0.0) == n:
		return   # no man drives into a body, the rock or a trunk, or passes a press on
	var outs: Array[PackedInt32Array] = []   # per man, his links out
	outs.resize(n)
	var waiting := PackedInt32Array()   # per man, the links into him not yet passed across
	waiting.resize(n)
	for e in range(m):
		outs[src[e]].append(e)
		waiting[dst[e]] += 1
	var back := PackedInt32Array()   # each link's reverse link, or -1
	back.resize(m)
	back.fill(-1)
	for e in range(m):
		for f in outs[dst[e]]:
			if dst[f] == src[e]:
				back[e] = f
	var flow := PackedFloat32Array()   # the force passed across each link
	flow.resize(m)
	var pressed := PackedFloat32Array()   # what presses each man
	pressed.resize(n)
	var way := PackedVector2Array()   # and the way it presses him, summed
	way.resize(n)
	var done := PackedByteArray()
	done.resize(n)
	var ready := PackedInt32Array()
	for i in range(n):
		if waiting[i] == 0:
			ready.append(i)
	var head: int = 0
	var ring: int = 0   # no man below this index is still to be taken
	for _k in range(n):
		while head < ready.size() and done[ready[head]] == 1:
			head += 1
		if head == ready.size():   # the rest pass round a ring
			while done[ring] == 1:
				ring += 1
			ready.append(ring)
		var i: int = ready[head]
		done[i] = 1
		# What his legs hold of the press: as much as the strength his own step does not take.
		var spent: float = minf(c.strength[i], c.mass[i] * c.step[i].length() / (delta * delta))
		var held: float = minf(pressed[i], c.strength[i] - spent)
		var out: float = drive[i] + pressed[i] - held
		var whole: float = 0.0
		for e in outs[i]:
			whole += wgt[e]
		var kept: float = out   # what he passes to nobody
		for e in outs[i]:
			var b: int = dst[e]
			flow[e] = maxf(0.0, out - (flow[back[e]] if back[e] >= 0 else 0.0)) * wgt[e] / whole
			kept -= flow[e]
			pressed[b] += flow[e]
			way[b] += (c.pos[b] - c.pos[i]).normalized() * flow[e]
			waiting[b] -= 1
			if waiting[b] == 0:
				ready.append(b)
		if kept > 0.0:   # on the rock, or the trunk he goes most into, as far as all he pushes with goes
			# His drive along his step and the press his legs do not hold the way it presses him, as a
			# share of all of it: no more than one, and nothing where the two cancel.
			var into: Vector2 = (c.step[i].normalized() * drive[i]
					+ way[i].normalized() * (pressed[i] - held)) / out
			c.compression[i] += kept * maxf(SoldierSqueezeLinks.rock_into(c, i, into),
					PushBackHold.trunk_into(c, i, into))
	for e in range(m):   # each contact once, with the larger force passed across it
		if back[e] < 0 or e < back[e]:
			var f: float = maxf(flow[e], flow[back[e]] if back[e] >= 0 else 0.0)
			c.compression[src[e]] += f
			c.compression[dst[e]] += f
