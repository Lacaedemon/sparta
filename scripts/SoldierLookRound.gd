class_name SoldierLookRound
extends RefCounted
## A routed man looking round (SoldierFlightStep, once a reaction time): he chooses his way from
## what he perceives (SoldierFlightWay.choose). With a foe within his reach and no way open he is
## cornered (SoldierCornered), and cuts his way out or stands (SoldierBreakOut). Rock alone never
## corners him: he sees it, and runs the open way nearest the one he wants, so he backs out of a
## dead end and goes round a hill or a wall rather than into it.

## The turns off his wanted way he tries, nearest first, in radians.
const TURNS: Array[float] = [PI / 4.0, PI / 2.0, 3.0 * PI / 4.0, PI]


## Man `i` of `unit` looks round on `frame`; `grown` is the impassable ground grown by a body
## radius. Writes his chosen way to Unit._sim_flight_dir (ZERO: he stands and fights).
static func look(unit: Unit, i: int, frame: int, grown: Array[Rect2]) -> void:
	var seen: Dictionary = SoldierFlight.perceived(unit, i, frame)
	var own: Vector2 = SoldierFlightWay.choose(unit, i, seen["threat"], grown)
	var foe: Unit = seen["nearest_unit"]
	if foe != null and SoldierCornered.is_cornered(unit, i, own, seen, grown):
		var way: Vector2 = Vector2.ZERO
		if unit.cornered == SoldierBreakOut.Mode.CUT:
			way = SoldierBreakOut.way_out(unit, i, own, grown)   # he forces his way out
		own = way
		if own == Vector2.ZERO:   # he stands
			var to_foe: Vector2 = foe.seen_bodies()[seen["nearest_index"]] - unit._sim_soldier_pos[i]
			if to_foe.length_squared() > 0.0:
				unit._sim_soldier_facing[i] = to_foe.normalized()
	else:
		own = way_round_rock(unit, i, own, grown)
	unit._sim_flight_dir[i] = own


## `own` when no rock lies along it as far as man `i` can see (Unit.sight_range); else the way
## nearest it that is clear that far, turning first to his own side (SoldierFlightWay.own_side);
## else, with rock every way, the way along which the rock lies farthest off.
static func way_round_rock(unit: Unit, i: int, own: Vector2, grown: Array[Rect2]) -> Vector2:
	if grown.is_empty() or own == Vector2.ZERO:
		return own
	var pos: Vector2 = unit._sim_soldier_pos[i]
	var sight: float = unit.sight_range if unit.sight_range > 0.0 else Unit.DEFAULT_SIGHT_SCALE
	var best: Vector2 = own
	var best_clear: float = _clear(pos, own, sight, grown)
	if best_clear >= 1.0:
		return own
	# TODO(#2016): own_side answers along orthogonal() (counter-clockwise), but a positive turn
	# below swings him clockwise, so he tries his comrades' side first.
	var side: float = SoldierFlightWay.own_side(unit, i, own.orthogonal())
	for turn in TURNS:
		for s in [side, -side]:
			var way: Vector2 = own.rotated(turn * float(s))
			var clear: float = _clear(pos, way, sight, grown)
			if clear >= 1.0:
				return way
			if clear > best_clear:
				best_clear = clear
				best = way
	return best


## How far along `way` from `pos`, as a fraction of `sight`, the first grown rock lies (1: none).
static func _clear(pos: Vector2, way: Vector2, sight: float, grown: Array[Rect2]) -> float:
	var t: float = 1.0
	for g in grown:
		t = minf(t, open_entry(pos, pos + way * sight, g))
	return t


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
	var rest: Vector2 = run * (1.0 - t)
	var along: Vector2 = rest - n * rest.dot(n)
	if rest.length_squared() <= 0.0 or along.length_squared() <= 0.0:
		return contact
	var slide: Vector2 = along * (along.length() / rest.length())
	return contact + slide * _clear(contact, slide, 1.0, grown)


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


## Whether grown rock lies between `a` and `b`: the segment enters the inside of one of `grown`.
static func rock_between(a: Vector2, b: Vector2, grown: Array[Rect2]) -> bool:
	return _clear(a, b - a, 1.0, grown) < 1.0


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


## The impassable ground grown by `unit`'s body radius, as the bodies' step uses it; none on a map
## with no block terrain.
static func grown_rock(unit: Unit) -> Array[Rect2]:
	var field: PathField = PathField.active
	if field == null or not field.has_block_terrain():
		return []
	return field.grown_block_rects(unit.soldier_body_radius())
