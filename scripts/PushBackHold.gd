class_name PushBackHold
extends RefCounted
## SoldierPushBack's holds: the rock, the trunks and boulders, and the edge of a man's ground.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## Hold every body of `c` the rock holds on the rock's margin; the rock's reaction is added to
## the man's compression and the speed carrying him into it is dropped. Marks each man it moves in
## `heat`. Looks only at the men `heat` marks as moved this pass: the others stand where the step's
## own backstop (SoldierBodies._keep_out_of_terrain) or an earlier pass last held them off.
static func _rock(c: Crowd, delta: float, heat: PackedByteArray) -> void:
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
		# Only a man strictly inside one of the grown rects is moved (PathField.push_out_of_rects), and
		# each of them lies in the box round them all: a man out of the box, or on its edge, is in none.
		if p.x <= low[g].x or p.x >= high[g].x or p.y <= low[g].y or p.y >= high[g].y:
			continue
		var grown: Array[Rect2] = c.group_grown[g]
		var q: Vector2 = PathField.push_out_of_rects(p, grown, SoldierPushBack.ROCK_PASSES, c.bounds)
		if q == p:
			continue
		_hold(c, i, q, Vector2.ZERO, delta, heat)


## Hold every body of `c` that `heat` marks as moved off the trunks and boulders of the field, as
## _rock holds him off the rock (StandingBodies.held_off).
static func _trunks(c: Crowd, delta: float, heat: PackedByteArray) -> void:
	var standing: StandingBodies = GroundField.active.standing if GroundField.active != null else null
	if standing == null:
		return
	for i in range(c.pos.size()):
		if heat[i] == 0:
			continue
		var q: Vector2 = standing.held_off(c.start[i], c.pos[i], c.radius[i])
		if q != c.pos[i]:
			_hold(c, i, q, Vector2.ZERO, delta, heat)


## Lay each man's `fence` once his own moves are done (his step, and any stop, step-back or
## sidestep of _stop_short): his group's ground, grown to take in where he began the tick and where
## he now stands, so the fence never undoes a move of his own.
static func _lay_fence(c: Crowd) -> void:
	c.fence.resize(c.pos.size())
	for i in range(c.pos.size()):
		var g: int = c.group[i]
		var ground: Rect2 = c.group_ground[g] if g < c.group_ground.size() else Rect2()
		c.fence[i] = ground.expand(c.start[i]).expand(c.pos[i]) if ground.has_area() else Rect2()


## Hold every body of `c` inside his `fence`, as _rock holds him off the rock: the edge's reaction
## is added to the man's compression and the speed carrying him past it beyond his own speed that
## way (Crowd.own, as his step left him) is dropped. The fence holds off what contact carries him,
## never his own running: a runner off his ground, caught from behind, runs on at his own pace.
## Marks each man it moves in `heat`, and looks only at the men `heat` marks as moved this pass.
static func _fence(c: Crowd, delta: float, heat: PackedByteArray) -> void:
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
		_hold(c, i, q, c.own[i], delta, heat)


## Move man `i` of `c` out to `q`, where something holds him off: its reaction is added to his
## compression, he is marked in `heat`, and the speed carrying him into it beyond that of `own` is
## dropped (`own` ZERO: all of it).
static func _hold(c: Crowd, i: int, q: Vector2, own: Vector2, delta: float,
		heat: PackedByteArray) -> void:
	var p: Vector2 = c.pos[i]
	var push: float = p.distance_to(q)
	var outward: Vector2 = (q - p) / push
	c.pos[i] = q
	heat[i] = 1
	var into: float = c.vel[i].dot(outward)
	var his: float = minf(0.0, own.dot(outward))
	if into < his:
		c.vel[i] -= outward * (into - his)
	c.compression[i] += c.mass[i] * push / (delta * delta)
