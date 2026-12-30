class_name SoldierSqueezeLinks
extends RefCounted
## The links SoldierSqueeze passes force across, read once contact is done, and what each man
## drives with. A man drives into a body touching him when contact took away part of his own step
## toward it (beyond the roundoff of a position), with the force taking that much away took (mass
## times it, over delta squared), but never more than his legs push with (Crowd.strength): a press
## bears on a chest with the push men hold on it, not the jolt of stopping a run within a tick,
## which is a blow (PushBackStruck), over in that tick. So a graze drives with little, a man going
## away as fast as he is followed with nothing, a run-in with no more than a man in a press, where
## each man steps only as far as his legs carry him (accel * delta^2) and drives with his strength.
## He also drives as far as his step goes into the rock or a trunk, with the largest, and links to
## each body he drives into in the share his step went into it, in wu. A man not driving and in no
## body link links to the men he pressed (Crowd.presses) and still touches, in shares of the impulse
## parting them, so a shove passes on through him; never both, though a man whose legs have no
## strength drives with nothing. A man felled, before this tick or in it, drives with nothing and is
## in no link.


## [drive, src, dst, wgt] for crowd `c`: what each man drives with, and each link's man, the man
## he passes to, and its share, over the pairs `touching` of settle's `pairs` (each pair whose two
## men touch, PushBackTouch.touching).
static func build(c: SoldierPushBack.Crowd, pairs: PackedInt32Array, touching: PackedInt32Array,
		delta: float) -> Array:
	var n: int = c.pos.size()
	var drive := PackedFloat32Array()
	drive.resize(n)
	var src := PackedInt32Array()
	var dst := PackedInt32Array()
	var wgt := PackedFloat32Array()
	var body := PackedByteArray()   # [i]: man i has a body link, its share his step into the body
	body.resize(n)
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
			if s > _roundoff(c, a):
				drive[a] = maxf(drive[a], minf(c.strength[a], c.mass[a] * s / (delta * delta)))
				body[a] = 1
				src.append(a)
				dst.append(b)
				wgt.append(s)
	for i in range(n):
		if c.down[i] == 1:
			continue   # felled this tick: his legs push nothing
		# The whole of his step into the rock, or the trunk or boulder it goes most into (PushBackHold),
		# however far short of it the tick began, as far as his legs push it.
		var into: float = maxf(rock_into(c, i, c.step[i]), PushBackHold.trunk_into(c, i, c.step[i]))
		if into > _roundoff(c, i):
			drive[i] = maxf(drive[i], minf(c.strength[i], c.mass[i] * into / (delta * delta)))
	var p: SoldierPresses = c.presses
	for e in range(p.from.size()):   # shares in impulse: only for a man with no share in wu
		var a: int = p.from[e]
		var b: int = p.to[e]
		if drive[a] == 0.0 and body[a] == 0 and c.down[a] == 0 and c.down[b] == 0 and touch.has(a * n + b):
			src.append(p.from[e])
			dst.append(p.to[e])
			wgt.append(p.j[e])
	return [drive, src, dst, wgt]


## How far `d` goes into the rock for man `i` of `c`, each axis alone: each axis bears the most of
## `d` going into a face of its margin's union (Crowd.group_faces) he stands on, but for the
## roundoff in where he stands, or, inside the rock off every face (on a seam in it too), nearest
## him; the faces together the length of those, zero off the rock. It reads neither rock_holds nor
## rock_n: a man whose own step the rock stopped is not held fast, but his legs still load the rock.
static func rock_into(c: SoldierPushBack.Crowd, i: int, d: Vector2) -> float:
	if c.holds[i] == 0:
		return 0.0
	var p: Vector2 = c.pos[i]
	var roundoff: float = _roundoff(c, i)
	var f: PackedFloat32Array = c.group_faces[c.group[i]]   # axis, at, low, high, way out
	var far := PackedFloat32Array()   # how far he stands from each face
	for e in range(0, f.size(), 5):
		var b: int = 1 - int(f[e])
		var along: float = maxf(0.0, maxf(f[e + 2] - p[b], p[b] - f[e + 3]))
		far.append(Vector2(p[1 - b] - f[e + 1], along).length())
	var reach: float = roundoff
	for r: Rect2 in c.group_grown[c.group[i]]:
		if r.encloses(Rect2(p, Vector2.ZERO)) and far.size() > 0:
			reach = maxf(roundoff, Array(far).min())   # inside the rock: the nearest faces
	var part := Vector2.ZERO   # on each axis, the most of `d` going into a face he reaches
	for e in range(far.size()):
		if far[e] <= reach:
			var a: int = int(f[5 * e])
			part[a] = maxf(part[a], -f[5 * e + 4] * d[a])
	return part.length()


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


## The roundoff in man `i` of `c`'s position as he stands now (PushBackRoundoff.at).
static func _roundoff(c: SoldierPushBack.Crowd, i: int) -> float:
	return PushBackRoundoff.at(c.pos[i])
