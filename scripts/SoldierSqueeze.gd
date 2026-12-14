class_name SoldierSqueeze
extends RefCounted
## The force pressed on each man this soldier tick (SoldierPushBack.Crowd.compression), read once
## contact is done: each man's legs push on the men ahead of him, and he passes on to them what
## presses him from behind, less what his own legs hold back.
##
## A man driving puts his legs into the push; a man not driving holds against it with them. So a
## man passes what he drives with and what presses him, less his strength if he is not driving,
## across his links (SoldierSqueezeLinks) in their shares, but never back to a man along the
## force that man passed him. What he passes to nobody he bears: on his legs, or on the rock as
## far as it drives him into it. A contact presses on both its men with the larger force passed
## across it. So a file of k men driven into a man against
## rock presses him with k men's push and the rock pushes back with that less his own; two such
## files pressing him from both sides press him with both. The edge of a man's ground is not a body
## and bears nothing; a felled man is in no body contact, but the rock still holds him. Men are
## taken after every man passing to them (Kahn's topological sort), round a ring lowest index
## first: the man taken to break a ring passes on only what reached him before he was taken, and
## force reaching him later counts only on the contact it crosses. Deterministic.


## Write the force pressed on each man of `c` into c.compression. `pairs` and `touching` are
## settle's pairs and which touch.
static func solve(c: SoldierPushBack.Crowd, pairs: PackedInt32Array, touching: PackedByteArray,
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
	if m == 0 and c.holds.find(1) < 0:
		return   # no man drives into a body, passes a press on, or stands on the rock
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
		var out: float = maxf(0.0, drive[i] + pressed[i] - (c.strength[i] if drive[i] == 0.0 else 0.0))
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
		if kept > 0.0 and c.holds[i] == 1:   # on the rock as far as it drives him into it
			var into: Vector2 = way[i].normalized() if drive[i] == 0.0 else c.step[i].normalized()
			c.compression[i] += kept * maxf(0.0, -into.dot(SoldierSqueezeLinks.rock_way(c, i)))
	for e in range(m):   # each contact once, with the larger force passed across it
		if back[e] < 0 or e < back[e]:
			var f: float = maxf(flow[e], flow[back[e]] if back[e] >= 0 else 0.0)
			c.compression[src[e]] += f
			c.compression[dst[e]] += f
