class_name ExplicatioTouch
## Which men of a drilling regiment a body of another regiment touches in his way: what the men
## behind see of another regiment holding him. Read for every drilling regiment before any steps
## this tick (Unit.step_all_sim_soldiers), so stepping order changes nothing. Reads bodies, radii
## and each man's own place this tick (the way he heads); no slot grid.


## Give each drilling regiment of `units` whose drill goes on this tick
## (Unit.explicatio_drill_holds) its touches (Unit._explicatio_touch_now), all read first, along
## the dealt places this tick (Unit.explicatio_dealt_places, the tick's guide read first).
static func read_all(units: Array) -> void:
	var live: Array = units.filter(func(o): return o is Unit and o.state != Unit.State.DEAD)
	var drilling: Array = live.filter(func(o): return o.explicatio_drill_holds())
	if drilling.is_empty():
		return
	var cell: float = 0.0
	for o in live:
		cell = maxf(cell, 2.0 * (o as Unit).soldier_body_radius())
	var cache: Dictionary = {}
	for u in drilling:
		u._refresh_explicatio_follow(u.soldiers)
		# The dealt places the refresh read this tick; laid out afresh only where it read none (a
		# block opening out, or a duplicatio, whose follow plan is another).
		var dealt: PackedVector2Array = u._explicatio_dealt \
				if u._explicatio_dealt.size() == u.soldiers else u.explicatio_dealt_places(u.soldiers)
		u._explicatio_touch_now = men(u, units, dealt, cell, cache)


## For each of `u`'s men, the nearest body of another regiment of `units` touching him in his way
## to his place (`places`), from him, ZERO for none: ahead within two radii of his line
## (ExplicatioSettled.touching_ahead); a body behind neither counts nor hides one ahead.
static func men(u: Unit, units: Array, places: PackedVector2Array, cell: float = 0.0,
		cache: Dictionary = {}) -> PackedVector2Array:
	var touched := PackedVector2Array()
	touched.resize(u.soldiers)
	if u.soldiers <= 0 or u._sim_soldier_pos.size() < u.soldiers or places.size() != u.soldiers:
		return touched
	var mine: Rect2 = _box_of(u, cache)
	var r: float = u.soldier_body_radius()
	for o in units:
		if not o is Unit or o == u or o.state == Unit.State.DEAD or o._sim_soldier_pos.is_empty():
			continue
		var other: Unit = o
		var touch: float = r + other.soldier_body_radius()
		var box: Rect2 = _box_of(other, cache)
		if not mine.grow(touch).intersects(box, true):
			continue   # no body of it within two radii of any of ours
		var size: float = maxf(cell, touch)
		var key: Array = [other.get_instance_id(), size]
		if not cache.has(key):
			cache[key] = _cells(other._sim_soldier_pos, size)
		var reach: Rect2 = box.grow(touch)
		for i in range(u.soldiers):
			var at: Vector2 = u._sim_soldier_pos[i]
			if not Rect2(at, Vector2.ZERO).intersects(reach, true):
				continue   # further than two radii from every body of it
			var d: Vector2 = _nearest(cache[key], at, (places[i] - at).normalized(), size, touch)
			if d != Vector2.ZERO and _nearer(d, touched[i]):
				touched[i] = d
	return touched


## Whether offset `d` is nearer than `best` (none, Vector2.ZERO, is never nearer), ties broken by
## the offset itself (x, then y), so no order of regiments or bodies changes the choice.
static func _nearer(d: Vector2, best: Vector2) -> bool:
	var a: float = d.length_squared() - best.length_squared()
	return best == Vector2.ZERO or a < 0.0 or (a == 0.0 and (d.x < best.x or (d.x == best.x
			and d.y < best.y)))


## The box `u`'s bodies (not none) fill, kept in `cache` by the regiment.
static func _box_of(u: Unit, cache: Dictionary) -> Rect2:
	var id: int = u.get_instance_id()
	if not cache.has(id):
		var box := Rect2(u._sim_soldier_pos[0], Vector2.ZERO)
		for p in u._sim_soldier_pos:
			box = box.expand(p)
		cache[id] = box
	return cache[id]


## `bodies` by the square cell `size` wide each falls in.
static func _cells(bodies: PackedVector2Array, size: float) -> Dictionary:
	var cells: Dictionary = {}
	for p in bodies:
		var k := Vector2i(floori(p.x / size), floori(p.y / size))
		cells[k] = cells.get(k, []) + [p]
	return cells


## Where the nearest body (_nearer) in the 3x3 cells around `at`'s touches him ahead along unit
## `way` (ExplicatioSettled.touching_ahead within `touch`; a body on his own is ahead of nothing)
## stands from him, Vector2.ZERO for none: exact, every body within `size` lies in those cells.
static func _nearest(cells: Dictionary, at: Vector2, way: Vector2, size: float,
		touch: float) -> Vector2:
	var c := Vector2i(floori(at.x / size), floori(at.y / size))
	var best := Vector2.ZERO
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			for p in cells.get(c + Vector2i(dx, dy), []):
				var d: Vector2 = p - at
				if ExplicatioSettled.touching_ahead(d, way, 0.5 * touch, 0.0) and _nearer(d, best):
					best = d
	return best
