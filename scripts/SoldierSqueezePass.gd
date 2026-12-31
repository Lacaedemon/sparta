class_name SoldierSqueezePass
extends RefCounted
## How SoldierSqueeze passes force on, read once contact is done: a man passes what he drives with
## and what presses him, less what his legs hold of the press (SoldierSqueeze.out), across his links
## (SoldierSqueezeLinks) and into the rock or a trunk his step goes into, in their shares, never
## back along the force a man passed him. Men are taken after every man passing to them (Kahn's
## sort). Two men left passing only to each other, as two men driving head-on into each other, are
## taken together, each passing what he has without the other's press, so which of them comes
## first in the crowd decides nothing. A longer ring is broken at its lowest index; TODO(#2477):
## what reaches that man after he is taken is not passed on.


## [flow, pressed, way, outs, back] for crowd `c` and its `links` (SoldierSqueezeLinks.build): the
## force passed across each link, what presses each man and the way it presses him (summed), each
## man's links out, and each link's reverse link, or -1.
static func run(c: SoldierPushBack.Crowd, links: Array, delta: float) -> Array:
	var n: int = c.pos.size()
	var drive: PackedFloat32Array = links[0]
	var src: PackedInt32Array = links[1]
	var dst: PackedInt32Array = links[2]
	var wgt: PackedFloat32Array = links[3]
	var whole: PackedFloat32Array = links[5].duplicate()   # per man, the rock's or trunk's share and his links'
	var m: int = src.size()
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
		whole[src[e]] += wgt[e]
	var back := PackedInt32Array()
	back.resize(m)
	back.fill(-1)
	for e in range(m):
		for f in outs[dst[e]]:
			if dst[f] == src[e]:
				back[e] = f
	var flow := PackedFloat32Array()
	flow.resize(m)
	var pressed := PackedFloat32Array()
	pressed.resize(n)
	var way := PackedVector2Array()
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
		var men := PackedInt32Array([ready[head]]) if head < ready.size() else _pair(ins, src, back, waiting, done)
		while men.is_empty():   # the rest pass round longer rings
			men = PackedInt32Array([ring]) if done[ring] == 0 else men
			ring += 1
		var now := {}   # each link out of these men, and what passes across it
		for i in men:
			var given: float = SoldierSqueeze.out(c, i, drive[i], pressed[i], way[i], delta)[1]
			for e in outs[i]:
				now[e] = maxf(0.0, given - (flow[back[e]] if back[e] >= 0 else 0.0)) * wgt[e] / whole[i]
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
	return [flow, pressed, way, outs, back]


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
