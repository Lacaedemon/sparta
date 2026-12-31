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


## [drive, src, dst, wgt, bear] for crowd `c`: what each man drives with, each link's man, the man
## he passes to, and its share, and what of each man's drive goes into the rock or a trunk, over
## the pairs `touching` of settle's `pairs` (each pair whose two men touch, PushBackTouch.touching).
static func build(c: SoldierPushBack.Crowd, pairs: PackedInt32Array, touching: PackedInt32Array,
		delta: float) -> Array:
	var n: int = c.pos.size()
	var drive := PackedFloat32Array()
	drive.resize(n)
	var bear := PackedFloat32Array()   # [i]: what of his drive goes into the rock or a trunk
	bear.resize(n)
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
		# however far short of it the tick began, as far as his legs push it: his own step, with what
		# the body step held him back off it.
		var own: Vector2 = own_step(c, i)
		var into: float = maxf(rock_into(c, i, own), PushBackHold.trunk_into(c, i, own))
		if into > _roundoff(c, i):
			bear[i] = minf(c.strength[i], c.mass[i] * into / (delta * delta))
			drive[i] = maxf(drive[i], bear[i])
	var p: SoldierPresses = c.presses
	for e in range(p.from.size()):   # shares in impulse: only for a man with no share in wu
		var a: int = p.from[e]
		var b: int = p.to[e]
		if drive[a] == 0.0 and body[a] == 0 and c.down[a] == 0 and c.down[b] == 0 and touch.has(a * n + b):
			src.append(p.from[e])
			dst.append(p.to[e])
			wgt.append(p.j[e])
	return [drive, src, dst, wgt, bear]


## How far `d` goes into the rock for man `i` of `c`, each axis alone: each axis bears the most of
## `d` going into a face of its margin's union (Crowd.group_faces) he stands on, but for the
## roundoff in where he stands, or, inside the rock off every face (on a seam in it too), nearest
## him; the faces together the length of those, zero off the rock. On or by a corner of the rock a
## face bears no more of `d` than goes on toward its span (_turns), so a step along one face past
## the corner of another bears nothing on it. With `scale` 1, `d` is his step in wu and the answer
## is in wu; with `scale` 0, `d` is the way a press on him goes, which moves him nowhere, read where
## he stands as on a round body (_pressed_into), and the answer is the share of it the rock bears,
## which turns smoothly round a corner of the rock. It reads neither rock_holds nor rock_n: a man whose own
## step the rock stopped is not held fast, but his legs still load the rock.
static func rock_into(c: SoldierPushBack.Crowd, i: int, d: Vector2, scale: float = 1.0) -> float:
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
			var b: int = 1 - a
			if scale == 0.0:
				var bears: Vector2 = _pressed_into(c, i, f, 5 * e, d)
				part = Vector2(maxf(part.x, bears.x), maxf(part.y, bears.y))
				continue
			var into: float = -f[5 * e + 4] * d[a]
			# Where the rock turns away at an end of the face (a corner of it, not a seam or a hollow),
			# the face bears no more of `d` than goes on along it from where he stands toward its span:
			# the rock lies only on that side of the corner.
			var low: float = _per(p[b] - f[5 * e + 2], scale) + d[b]
			if low < into and _turns(c.group_grown[c.group[i]], f, 5 * e, f[5 * e + 2], true):
				into = low
			var high: float = _per(f[5 * e + 3] - p[b], scale) - d[b]
			if high < into and _turns(c.group_grown[c.group[i]], f, 5 * e, f[5 * e + 3], false):
				into = high
			part[a] = maxf(part[a], into)
	return part.length()


## A distance `x` wu in shares of a step `scale` wu long (scale above 0).
static func _per(x: float, scale: float) -> float:
	return x / scale


## How much of a press the way `w` on man `i` of `c` the face at `faces[e]` bears, on each axis: what
## goes into the rock along the line from the rock itself to his centre, as on a round body. The
## margin is the rock grown by his radius, so the rock's own face lies his radius in from it, and
## where the rock turns away at an end of the face (_turns) its corner lies his radius in from the
## margin's corner both ways. Along the face short of that the line is the face's normal; nearer
## the end, or past it, it turns smoothly round the corner with where he stands. On the face, or
## inside the rock off it (the nearest face, as push-out takes him to), the line is read from the
## face's own line, not from how far in he stands.
static func _pressed_into(c: SoldierPushBack.Crowd, i: int, faces: PackedFloat32Array, e: int, w: Vector2) -> Vector2:
	var a: int = int(faces[e])
	var b: int = 1 - a
	var r: float = c.radius[i]
	var rects: Array[Rect2] = c.group_grown[c.group[i]]
	var low: float = faces[e + 2] + r if _turns(rects, faces, e, faces[e + 2], true) else -INF
	var high: float = faces[e + 3] - r if _turns(rects, faces, e, faces[e + 3], false) else INF
	var p: float = c.pos[i][b]
	var on: float = clampf(p, low, high) if low <= high else (low + high) / 2.0
	var n := Vector2.ZERO   # from the rock to his centre
	n[a] = faces[e + 4] * r
	n[b] = p - on
	n = n.normalized()
	var into: float = maxf(0.0, -w.dot(n))
	return Vector2(absf(n.x), absf(n.y)) * into


## Whether the rock of `rects` turns away at the end `end` (its low end if `low`) of the face at
## `faces[e]` (RockFaces.of): no rect holds the ground just past that end on the rock's side of the
## face, so the end is a corner of the rock, not a seam with a face going on nor a hollow.
static func _turns(rects: Array[Rect2], faces: PackedFloat32Array, e: int, end: float, low: bool) -> bool:
	var a: int = int(faces[e])
	var b: int = 1 - a
	var at: float = faces[e + 1]
	for r: Rect2 in rects:
		var past: bool = r.position[b] < end and end <= r.end[b] if low \
				else r.position[b] <= end and end < r.end[b]
		var inside: bool = r.position[a] <= at and at < r.end[a] if faces[e + 4] < 0.0 \
				else r.position[a] < at and at <= r.end[a]
		if past and inside:
			return false
	return true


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


## The roundoff in man `i` of `c`'s position as he stands now (PushBackRoundoff.at).
static func _roundoff(c: SoldierPushBack.Crowd, i: int) -> float:
	return PushBackRoundoff.at(c.pos[i])
