class_name PushBackHold
extends RefCounted
## SoldierPushBack's holds: the rock, the trunks and boulders, and the edge of a man's ground.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## Hold every body of `c` the rock holds on the rock's margin, noting the way it held him on each
## axis it moved him (rock_n, read by rock_holds); the speed carrying him into it is dropped (what
## presses him SoldierSqueeze reads once contact is done). Marks each man it moves in `heat`.
## Looks only at the men `heat` marks as moved this pass: the others stand where the step's own
## backstop (SoldierBodies._keep_out_of_terrain) or an earlier pass last held them off.
static func _rock(c: Crowd, heat: PackedByteArray) -> void:
	if c.holds.find(1) < 0:
		return   # no rock on the field, or nobody it holds
	SimOps.add(SimOps.TERRAIN_PROJECT, c.pos.size())
	if heat.find(1) < 0:
		return   # nobody moved
	var pos: PackedVector2Array = c.pos
	var holds: PackedByteArray = c.holds
	var group: PackedInt32Array = c.group
	var low: PackedVector2Array = c.group_rock_low
	var high: PackedVector2Array = c.group_rock_high
	for i in range(pos.size()):
		if heat[i] == 0 or holds[i] == 0:
			continue
		var p: Vector2 = pos[i]
		var g: int = group[i]
		# Only a man inside what the grown rects cover together is moved (PathField.push_out_of_rects), and
		# that lies in the box round them all: a man out of the box, or on its edge, is clear.
		if p.x <= low[g].x or p.x >= high[g].x or p.y <= low[g].y or p.y >= high[g].y:
			continue
		var grown: Array[Rect2] = c.group_grown[g]
		var q: Vector2 = PathField.push_out_of_rects(p, grown, SoldierPushBack.ROCK_PASSES, c.bounds)
		if q == p:
			continue
		var outward: Vector2 = _hold(c, i, q, Vector2.ZERO, heat)
		var held: Vector2 = c.rock_n[i]   # a push on one axis keeps the other's side, as _fence does
		if q.x != p.x:
			held.x = signf(outward.x)
		if q.y != p.y:
			held.y = signf(outward.y)
		c.rock_n[i] = held


## Hold every body of `c` that `heat` marks as moved off the trunks and boulders of the field, as
## _rock holds him off the rock (StandingBodies.held_off), noting each body that held him off this
## tick and how far from its centre (trunk_by, read by trunk_holds); what presses him there
## SoldierSqueeze reads once contact is done (rock_into).
static func _trunks(c: Crowd, heat: PackedByteArray) -> void:
	var standing: StandingBodies = GroundField.active.standing if GroundField.active != null else null
	if standing == null:
		return
	for i in range(c.pos.size()):
		if heat[i] == 0:
			continue
		# held_off appends each body that holds him off to his own list (a packed array is shared)
		var q: Vector2 = standing.held_off(c.start[i], c.pos[i], c.radius[i], c.trunk_by[i])
		if q != c.pos[i]:
			_hold(c, i, q, Vector2.ZERO, heat)


## Lay each man's `fence` once his own moves are done (his step, and any stop, step-back or
## sidestep of _stop_short): his group's ground, grown to take in where he began the tick and where
## he now stands, so the fence never undoes a move of his own.
static func _lay_fence(c: Crowd) -> void:
	c.fence.resize(c.pos.size())
	for i in range(c.pos.size()):
		var g: int = c.group[i]
		var ground: Rect2 = c.group_ground[g] if g < c.group_ground.size() else Rect2()
		c.fence[i] = ground.expand(c.start[i]).expand(c.pos[i]) if ground.has_area() else Rect2()


## Hold every body of `c` inside his `fence`, as _rock holds him off the rock, noting the way it
## held him (fence_n, read by fence_holds), adding nothing to his compression (the edge is no body),
## and the speed carrying him past it beyond his own speed that way (Crowd.own, as his step left
## him) is dropped. The fence holds off what contact carries him, never his own running: a runner
## off his ground, caught from behind, runs on at his own pace. Marks each man it moves in `heat`,
## and looks only at the men `heat` marks as moved this pass.
static func _fence(c: Crowd, heat: PackedByteArray) -> void:
	if heat.find(1) < 0:
		return   # nobody moved
	for i in range(c.pos.size()):
		if heat[i] == 0:
			continue
		var f: Rect2 = c.fence[i]
		if not f.has_area():
			continue
		var p: Vector2 = c.pos[i]
		var q := Vector2(clampf(p.x, f.position.x, f.end.x), clampf(p.y, f.position.y, f.end.y))
		if q == p:
			continue
		var outward: Vector2 = _hold(c, i, q, c.own[i], heat)
		var held: Vector2 = c.fence_n[i]   # a clamp on one axis keeps the other's side
		if q.x != p.x:
			held.x = signf(outward.x)
		if q.y != p.y:
			held.y = signf(outward.y)
		c.fence_n[i] = held


## The ways the fence holds man `i` of `c` as he stands now, each axis alone (-1, 1 or 0 for none),
## pointing out past the edge: it held him off that edge this tick (Crowd.fence_n), and he still
## stands on it but for the roundoff in where he stands (PushBackRoundoff.at). A later move that
## carried him back inside, or the rock's off it, lets him go; one only along the edge leaves him
## held. The rock holds by the same rule (rock_holds): only while what stopped him still does.
static func fence_holds(c: Crowd, i: int) -> Vector2:
	var n: Vector2 = c.fence_n[i]   # points back inside, off each edge it held him on
	if n == Vector2.ZERO:
		return Vector2.ZERO
	var f: Rect2 = c.fence[i]
	var p: Vector2 = c.pos[i]
	var roundoff: float = PushBackRoundoff.at(p)
	var x_off: float = f.end.x - p.x if n.x < 0.0 else p.x - f.position.x
	var y_off: float = f.end.y - p.y if n.y < 0.0 else p.y - f.position.y
	var out := Vector2.ZERO
	if n.x != 0.0 and absf(x_off) <= roundoff:
		out.x = -n.x
	if n.y != 0.0 and absf(y_off) <= roundoff:
		out.y = -n.y
	return out


## The ways the rock holds man `i` of `c` as he stands now, each axis alone as the fence holds each
## edge (fence_holds): -1, 1 or 0 for none, pointing into it. On each axis it held him off it this
## tick (Crowd.rock_n; out of a corner, on both), it holds him while he still stands, but for the
## roundoff in where he stands, on a face of a rect of its margin turned the way it held him off
## on that axis. He is let go on that axis once he is off every such face; a man merely standing on
## it, his own step stopped there (SoldierBodies._keep_out_of_terrain), is not held, as the fence
## never holds a man's own running.
static func rock_holds(c: Crowd, i: int) -> Vector2:
	var n: Vector2 = c.rock_n[i]   # points out of it, off each face it held him on
	if n == Vector2.ZERO:
		return Vector2.ZERO
	var p: Vector2 = c.pos[i]
	var roundoff: float = PushBackRoundoff.at(p)
	var out := Vector2.ZERO
	for r: Rect2 in c.group_grown[c.group[i]]:
		var r_out: Rect2 = r.grow(roundoff)
		var along_x: bool = p.x >= r_out.position.x and p.x <= r_out.end.x
		var along_y: bool = p.y >= r_out.position.y and p.y <= r_out.end.y
		var off_x: float = p.x - r.end.x if n.x > 0.0 else r.position.x - p.x
		var off_y: float = p.y - r.end.y if n.y > 0.0 else r.position.y - p.y
		if n.x != 0.0 and along_y and absf(off_x) <= roundoff:
			out.x = -signf(n.x)
		if n.y != 0.0 and along_x and absf(off_y) <= roundoff:
			out.y = -signf(n.y)
	return out


## The ways the trunks and boulders hold man `i` of `c` as he stands now, each a unit vector pointing
## into a body's centre: each body that held him off it this tick (Crowd.trunk_by) holds him while
## his distance from its centre is still the distance it held him out to, but for the roundoff in
## where he stands (PushBackRoundoff.at). A round body holds him only that one way, as the rock
## holds a face, and two he is wedged between hold him each its own way; carried off a body's
## surface he is let go by it, and a man merely standing by one, his own step stopped there
## (StepRound), is not held.
static func trunk_holds(c: Crowd, i: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	var p: Vector2 = c.pos[i]
	var roundoff: float = PushBackRoundoff.at(p)
	for by: Vector3 in c.trunk_by[i]:
		var centre := Vector2(by.x, by.y)
		var d: float = p.distance_to(centre)
		# on its centre, but for the roundoff, no way runs from him into it (PushBackTouch.touching)
		if d > roundoff and absf(d - by.z) <= roundoff:
			out.append((centre - p).normalized())
	return out


## How far `d` goes into the rock for man `i` of `c`, on the faces of its margin's union
## (Crowd.group_faces) he stands on, but for his roundoff, or inside the rock the nearest. Not
## `press`: `d` is his step, in wu as the answer; each face bears what goes into it, each axis alone,
## no more than goes toward its span by a corner (RockFaces.turns), and a corner's two faces, which
## push-out ends across one, bear the more of the two; the trunks he reaches (trunk_ways) bear it as
## round bodies (RockFaces.borne), and the more of the rock and them counts, but a step going between
## a face it goes into and a trunk goes all into the wedge of them. `press`: `d` is a press's way,
## the answer the share the rock and the trunks bear together, cast onto the ways from him into each
## as onto round bodies (RockFaces.toward, borne), so a wedge of them bears all of a press going
## between them. Step and press read a wedge alike. It reads no rock_holds.
static func rock_into(c: Crowd, i: int, d: Vector2, press: bool = false) -> float:
	var trunks: PackedVector2Array = trunk_ways(c, i)
	if c.holds[i] == 0:
		return RockFaces.borne(trunks, d)
	var p: Vector2 = c.pos[i]
	var rects: Array[Rect2] = c.group_grown[c.group[i]]
	var f: PackedFloat32Array = c.group_faces[c.group[i]]   # axis, at, low, high, way out
	var far := PackedFloat32Array()   # how far he stands from each face
	for e in range(0, f.size(), 5):
		var b: int = 1 - int(f[e])
		far.append(Vector2(p[1 - b] - f[e + 1], maxf(0.0, maxf(f[e + 2] - p[b], p[b] - f[e + 3]))).length())
	var reach: float = PushBackRoundoff.at(p)
	for r: Rect2 in rects:
		if r.encloses(Rect2(p, Vector2.ZERO)) and far.size() > 0:
			reach = maxf(reach, Array(far).min())   # inside the rock: the nearest faces
	var on := PackedInt32Array()   # each face he reaches
	var ins := PackedVector2Array()   # press: the way from him into the rock at each
	var bears := PackedFloat32Array()   # not: how much of `d` goes into each
	for e in range(0, f.size(), 5):
		if far[e / 5] > reach:
			continue
		if press:
			ins.append(RockFaces.toward(rects, f, e, p, c.radius[i]))
			continue
		on.append(e)
		var a: int = int(f[e])
		var b: int = 1 - a
		var into: float = -f[e + 4] * d[a]
		if p[b] - f[e + 2] + d[b] < into and RockFaces.turns(rects, f, e, f[e + 2], true):
			into = p[b] - f[e + 2] + d[b]   # the rock lies only on that side of its corner
		if f[e + 3] - p[b] - d[b] < into and RockFaces.turns(rects, f, e, f[e + 3], false):
			into = f[e + 3] - p[b] - d[b]
		bears.append(into)
	if press:
		return RockFaces.borne(ins + trunks, d)
	for k in range(on.size()):   # a wedge of a face his step goes into and a trunk
		var face := Vector2.ZERO
		face[int(f[on[k]])] = -f[on[k] + 4]
		for t in trunks:
			if bears[k] > 0.0 and RockFaces.borne(PackedVector2Array([face, t]), d) == d.length():
				return d.length()
	var part := Vector2.ZERO   # on each axis, the most of `d` going into a face or corner he reaches
	for k in range(on.size()):
		var top: int = k   # alone, or of a corner it makes with face l, the face bearing more
		for l in range(on.size()):
			if _corner(rects, f, on[k], on[l]):
				top = k if bears[k] > bears[l] or (bears[k] == bears[l] and k < l) else l
				part[int(f[on[top]])] = maxf(part[int(f[on[top]])], bears[top])
		if top == k:
			part[int(f[on[k]])] = maxf(part[int(f[on[k]])], bears[k])
	return maxf(part.length(), RockFaces.borne(trunks, d))


## Whether the faces at `faces[e]` and `faces[g]` of the rock `rects` meet at a corner of it, each
## ending on the other's line where the rock turns away (RockFaces.turns): one contact, not two.
static func _corner(rects: Array[Rect2], faces: PackedFloat32Array, e: int, g: int) -> bool:
	return faces[e] != faces[g] and _ends(rects, faces, e, faces[g + 1]) and _ends(rects, faces, g, faces[e + 1])


## Whether the face at `faces[e]` ends at `end` where the rock turns away there (RockFaces.turns).
static func _ends(rects: Array[Rect2], faces: PackedFloat32Array, e: int, end: float) -> bool:
	return (end == faces[e + 2] and RockFaces.turns(rects, faces, e, end, true)) \
			or (end == faces[e + 3] and RockFaces.turns(rects, faces, e, end, false))


## The way from man `i` of `c` into the centre of each trunk or boulder no further from him than his
## radius and its own, but for the roundoff in where he stands (PushBackRoundoff.at); a man
## overlapping one stands against it. As rock_into reads no rock hold, it reads no trunk_by: a man
## whose own step a trunk stopped is not held off it this tick (_trunks), but his legs still load it.
static func trunk_ways(c: Crowd, i: int) -> PackedVector2Array:
	var standing: StandingBodies = GroundField.active.standing if GroundField.active != null else null
	var p: Vector2 = c.pos[i]
	var reach: float = c.radius[i] + PushBackRoundoff.at(p)
	var ways := PackedVector2Array()
	for body in (standing.near(p, reach + standing.widest()) if standing != null else []):
		var centre := Vector2(body.x, body.y)
		if p.distance_to(centre) <= reach + body.z:
			ways.append((centre - p).normalized())
	return ways


## Move man `i` of `c` out to `q`, where something holds him off: nothing is added to his
## compression, he is marked in `heat`, and the speed carrying him into it beyond that of `own` is
## dropped (`own` ZERO: all of it). Returns the way the hold moved him, back off what held him.
static func _hold(c: Crowd, i: int, q: Vector2, own: Vector2, heat: PackedByteArray) -> Vector2:
	var p: Vector2 = c.pos[i]
	var push: float = p.distance_to(q)
	var outward: Vector2 = (q - p) / push
	c.pos[i] = q
	heat[i] = 1
	var into: float = c.vel[i].dot(outward)
	var his: float = minf(0.0, own.dot(outward))
	if into < his:
		c.vel[i] -= outward * (into - his)
	return outward
