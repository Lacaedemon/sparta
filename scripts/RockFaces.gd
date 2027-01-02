class_name RockFaces
extends RefCounted
## The faces of a rock: the outer boundary of the union of its margin rects (Crowd.group_grown),
## worked out from those static rects each tick the crowd is gathered (PushBackGroups.add_group,
## called from PushBackUnits.gather), as the rects themselves are. Where two
## rects meet or overlap, the edge of one lying against the other is no face but a seam inside the
## rock, so a face is the part of a rect's edge with no rect holding the ground just outside it.


## The faces of the union of `rects`, five floats each: the axis across the face (0 for x, 1 for
## y), where on that axis it lies, the span it runs along the other axis (low, high), and the way
## out of the rock across it (-1 or 1). Exact: no tolerance, a face of no length is left out.
static func of(rects: Array[Rect2]) -> PackedFloat32Array:
	var faces := PackedFloat32Array()
	for r: Rect2 in rects:
		for k in range(4):   # west, east, north, south
			var a: int = k >> 1
			var b: int = 1 - a
			var west: bool = k % 2 == 0
			var at: float = r.position[a] if west else r.end[a]
			var held: Array[Vector2] = []   # spans along b where a rect holds the ground outside
			for q: Rect2 in rects:
				var outside: bool = q.position[a] < at and at <= q.end[a] if west \
						else q.position[a] <= at and at < q.end[a]
				if outside and q.end[b] > r.position[b] and q.position[b] < r.end[b]:
					held.append(Vector2(q.position[b], q.end[b]))
			held.sort()
			var from: float = r.position[b]
			for h: Vector2 in held + [Vector2(r.end[b], INF)]:
				if minf(h.x, r.end[b]) > from:
					faces.append_array([a, at, from, minf(h.x, r.end[b]), -1.0 if west else 1.0])
				from = maxf(from, h.y)
	return faces


## Whether the rock of `rects` turns away at the end `end` (its low end if `low`) of the face at
## `faces[e]` (of): no rect holds the ground just past that end on the rock's side of the face, so
## the end is a corner of the rock, not a seam with a face going on nor a hollow.
static func turns(rects: Array[Rect2], faces: PackedFloat32Array, e: int, end: float, low: bool) -> bool:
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


## The way from a man of radius `r` at `p` into the rock at the face at `faces[e]` of the margin
## `rects`, as on a round body: from his centre to the rock's own face, `r` in from the margin's,
## or past an end where it turns (turns) to its corner, `r` in from the margin's corner both ways.
## It is read from the face's own line, not from how far in he stands.
static func toward(rects: Array[Rect2], faces: PackedFloat32Array, e: int, p: Vector2, r: float) -> Vector2:
	var a: int = int(faces[e])
	var b: int = 1 - a
	var low: float = faces[e + 2] + r if turns(rects, faces, e, faces[e + 2], true) else -INF
	var high: float = faces[e + 3] - r if turns(rects, faces, e, faces[e + 3], false) else INF
	var n := Vector2.ZERO
	n[a] = -faces[e + 4] * r
	n[b] = (clampf(p[b], low, high) if low <= high else (low + high) / 2.0) - p[b]
	return n.normalized()


## How much of `w` contacts pushing back the ways `ins` bear (each from him into the rock, toward):
## `w` cast onto all the ways they push back together, so never more than `w` itself.
static func borne(ins: PackedVector2Array, w: Vector2) -> float:
	var most: float = 0.0
	for k in range(ins.size()):
		most = maxf(most, w.dot(ins[k]))
		for l in range(k + 1, ins.size()):
			var det: float = ins[k].cross(ins[l])
			if det != 0.0 and w.cross(ins[l]) / det >= 0.0 and ins[k].cross(w) / det >= 0.0:
				return w.length()   # `w` goes between two of them: they bear all of it
	return most
