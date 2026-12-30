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
