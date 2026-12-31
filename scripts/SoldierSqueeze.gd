class_name SoldierSqueeze
extends RefCounted
## The force pressed on each man this soldier tick (SoldierPushBack.Crowd.compression), read once
## contact is done. A man passes what he drives with and what presses him, less what his legs hold
## of the press (as much as the strength his own step does not take), across his links
## (SoldierSqueezeLinks) in their shares, never back along the force a man passed him. What he
## passes to nobody he bears: on rock or a trunk, his drive into it as his step put it there and
## the press his legs do not hold as far as it goes into it the way it presses him, where he
## stands, and the rest on his legs. So the rock pushes back on a man stepping into it with what he
## drives into it, and a man driving a little toward the men pressing him on rock, or along its
## face, loads it as much as one standing still: what he holds and what he drives with change
## together. A contact presses on
## both its men with the larger force passed across it. So a file of k men driven into a man
## against rock presses him with k men's push and the rock pushes back with that less his own; two
## such files from both sides press him with both. The edge of his ground is no body and bears
## nothing; a felled man is in no body contact. Men are taken after every man passing to them
## (Kahn's sort). Two men left passing only to each other, as two men driving head-on into each
## other, are taken together, each passing what he has without the other's press, so which of
## them comes first in the crowd decides nothing. A longer ring is broken at its lowest index
## (TODO(#2477)): what reaches that man after he is taken is not passed on. What each man passes
## to nobody is read once all is passed, so it counts everything that pressed him.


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
	var bear: PackedFloat32Array = links[4]
	var m: int = src.size()
	SimOps.add(SimOps.CONTACT_PAIR, pairs.size() / 2 + m)
	if m == 0 and drive.count(0.0) == n:
		return   # no man drives into a body, the rock or a trunk, or passes a press on
	var outs: Array[PackedInt32Array] = []   # per man, his links out
	outs.resize(n)
	var ins: Array[PackedInt32Array] = []   # and in
	ins.resize(n)
	var waiting := PackedInt32Array()   # per man, the links into him not yet passed across
	waiting.resize(n)
	for e in range(m):
		outs[src[e]].append(e)
		ins[dst[e]].append(e)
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
	var taken: int = 0
	while taken < n:
		while head < ready.size() and done[ready[head]] == 1:
			head += 1
		var men := PackedInt32Array()
		if head < ready.size():
			men.append(ready[head])
		else:   # the rest pass round rings
			men = _pair(ins, src, back, waiting, done)
			if men.is_empty():
				while done[ring] == 1:
					ring += 1
				men.append(ring)
		var now := {}   # each link out of these men, and what passes across it
		for i in men:
			var out: float = _out(c, i, drive[i], pressed[i], delta)[1]
			var whole: float = 0.0
			for e in outs[i]:
				whole += wgt[e]
			for e in outs[i]:
				now[e] = maxf(0.0, out - (flow[back[e]] if back[e] >= 0 else 0.0)) * wgt[e] / whole
		for i in men:
			done[i] = 1
		taken += men.size()
		for e: int in now:
			var b: int = dst[e]
			flow[e] = now[e]
			pressed[b] += flow[e]
			way[b] += (c.pos[b] - c.pos[src[e]]).normalized() * flow[e]
			waiting[b] -= 1
			if waiting[b] == 0:
				ready.append(b)
	for i in range(n):   # what he passes to nobody, on the rock or the trunk he goes most into
		var hold: Vector2 = _out(c, i, drive[i], pressed[i], delta)
		var kept: float = hold[1]
		for e in outs[i]:
			kept -= flow[e]
		if kept > 0.0:
			# The rock or trunk bears back his drive into it as his own step put it there (bear), and
			# the press his legs do not hold as far as it goes into it the way it presses him, read
			# where he stands; but no more than he passes to nobody.
			var w: Vector2 = way[i].normalized()
			var share: float = maxf(SoldierSqueezeLinks.rock_into(c, i, w, 0.0), PushBackHold.trunk_into(c, i, w))
			c.compression[i] += minf(kept, bear[i] + (pressed[i] - hold[0]) * share)
	for e in range(m):   # each contact once, with the larger force passed across it
		if back[e] < 0 or e < back[e]:
			var f: float = maxf(flow[e], flow[back[e]] if back[e] >= 0 else 0.0)
			c.compression[src[e]] += f
			c.compression[dst[e]] += f


## (what his legs hold of `pressed`, all man `i` of `c` pushes with) when he drives with `drive`:
## his legs hold as much of the press as the strength his own step does not take.
static func _out(c: SoldierPushBack.Crowd, i: int, drive: float, pressed: float, delta: float) -> Vector2:
	var spent: float = minf(c.strength[i],
			c.mass[i] * SoldierSqueezeLinks.own_step(c, i).length() / (delta * delta))
	var held: float = minf(pressed, c.strength[i] - spent)
	return Vector2(held, drive + pressed - held)


## Two men not yet taken who wait each on the other alone, the lowest such first; none if no two do.
static func _pair(ins: Array[PackedInt32Array], src: PackedInt32Array, back: PackedInt32Array,
		waiting: PackedInt32Array, done: PackedByteArray) -> PackedInt32Array:
	for i in range(done.size()):
		if done[i] == 1 or waiting[i] != 1:
			continue
		for e in ins[i]:
			var j: int = src[e]
			if done[j] == 0 and back[e] >= 0 and waiting[j] == 1:
				return PackedInt32Array([i, j])
	return PackedInt32Array()
