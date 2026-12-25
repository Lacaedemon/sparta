class_name GrownRock
extends RefCounted
## Impassable ground grown by a body radius, as the bodies' step uses it, and how a man's line or
## run meets it: whether rock lies between two points, how far along a way it lies, and where a
## braking run against it ends. A routed man reads it when he looks round (SoldierLookRound).


## The impassable ground grown by `unit`'s body radius, as the bodies' step uses it; none on a map
## with no block terrain.
static func grown_rock(unit: Unit) -> Array[Rect2]:
	var field: PathField = PathField.for_unit(unit)
	if field == null or not field.has_block_terrain():
		return []
	return field.grown_block_rects(unit.soldier_body_radius())


## The impassable ground as it lies, for a blow: a weapon passes where a body cannot, so a man
## strikes a foe who stands pressed against the rock, or past its corner, and none with rock in the
## line between them (SoldierMelee.resolve_men). Deep water stops no blow. None on a map with
## no rock.
static func bare_rock() -> Array[Rect2]:
	var field: PathField = PathField.active
	return field.solid_rects() if field != null else ([] as Array[Rect2])


## How far along `way` from `pos`, as a fraction of `sight`, the first grown rock lies (1: none).
static func clear(pos: Vector2, way: Vector2, sight: float, grown: Array[Rect2]) -> float:
	var t: float = 1.0
	for g in grown:
		t = minf(t, open_entry(pos, pos + way * sight, g))
	return t


## Whether grown rock lies between `a` and `b`: the segment enters the inside of one of `grown`.
static func rock_between(a: Vector2, b: Vector2, grown: Array[Rect2]) -> bool:
	return clear(a, b - a, 1.0, grown) < 1.0


## Where a man at `pos` comes to rest whose braking run, unchecked, is `run` (v^2 / (2 a) along his
## velocity). On meeting grown rock his velocity into its face is taken off and he slides on along
## it at the rest, braking at the same rate: at contact a fraction `t` along the run, (1 - t) of
## the run is left for him to brake through; with his velocity into the face taken off, a slide at
## the cosine `c` of the face's angle to the run carries c^2 of that, along the face, up to any
## rock ahead of it there.
static func run_stop(pos: Vector2, run: Vector2, grown: Array[Rect2]) -> Vector2:
	var t: float = 1.0
	var hit := Rect2()
	for g in grown:
		var e: float = open_entry(pos, pos + run, g)
		if e < t:
			t = e
			hit = g
	if t >= 1.0:
		return pos + run
	var contact: Vector2 = pos + run * t
	var n: Vector2 = _face_normal(contact, hit)
	# On the face itself: pos + run * t can round to just inside it, where the slide would read
	# as entering the rock.
	if n.x != 0.0:
		contact.x = hit.position.x if n.x < 0.0 else hit.end.x
	else:
		contact.y = hit.position.y if n.y < 0.0 else hit.end.y
	var rest: Vector2 = run * (1.0 - t)
	var along: Vector2 = rest - n * rest.dot(n)
	if rest.length_squared() <= 0.0 or along.length_squared() <= 0.0:
		return contact
	var slide: Vector2 = along * (along.length() / rest.length())
	return contact + slide * clear(contact, slide, 1.0, grown)


## The outward normal of the face of `rect` that `p`, on its edge, lies on: the nearest face.
static func _face_normal(p: Vector2, rect: Rect2) -> Vector2:
	var faces: Array[Vector2] = [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]
	var gaps: Array[float] = [absf(p.x - rect.position.x), absf(p.x - rect.end.x),
			absf(p.y - rect.position.y), absf(p.y - rect.end.y)]
	var best: int = 0
	for k in range(1, 4):
		if gaps[k] < gaps[best]:
			best = k
	return faces[best]


## The fraction of the segment `from`..`to` at which it first enters the inside of `rect` (0 when
## it starts inside), or INF when it never does. A segment leaving from the rect's edge, running
## along it or touching a corner does not enter it: a body on the grown rock's edge stands against
## the rock, and may turn away from it. Liang-Barsky on the open rect.
static func open_entry(from: Vector2, to: Vector2, rect: Rect2) -> float:
	var d: Vector2 = to - from
	var t_min: float = 0.0
	var t_max: float = 1.0
	for axis in 2:
		var lo: float = rect.position[axis] - from[axis]
		var hi: float = rect.end[axis] - from[axis]
		if d[axis] == 0.0:
			if lo >= 0.0 or hi <= 0.0:
				return INF
			continue
		var t0: float = minf(lo / d[axis], hi / d[axis])
		var t1: float = maxf(lo / d[axis], hi / d[axis])
		t_min = maxf(t_min, t0)
		t_max = minf(t_max, t1)
	return t_min if t_min < t_max else INF
