class_name ExplicatioTouch
## Which men of a regiment in an explicatio drill a body of another regiment touches, the two
## bodies no further apart than their radii together: what the men behind can see of another
## regiment holding him. Read for every drilling regiment at one moment, from the bodies as they
## stand before any regiment steps this tick (Unit.step_all_sim_soldiers), so the order the
## regiments step in changes nothing. Reads only bodies and radii: no slot, place or plan.


## Give each drilling regiment of `units` this tick's touches (Unit._explicatio_touch_now), all
## read before any of them moves. Each regiment's bodies are boxed once, and bucketed once in
## cells as wide as the widest two bodies of `units` together.
static func read_all(units: Array) -> void:
	var drilling: Array = units.filter(func(o): return _live(o) and o.explicatio_drill_active())
	if drilling.is_empty():
		return
	var cell: float = 0.0
	for o in units:
		if _live(o):
			cell = maxf(cell, 2.0 * (o as Unit).soldier_body_radius())
	var cache: Dictionary = {}
	for u in drilling:
		u._explicatio_touch_now = men(u, units, cell, cache)


## 1 for each of `u`'s men whom a body of another regiment of `units` touches. A regiment whose
## bodies' box lies further than two radii from the box of `u`'s bodies touches nobody and is
## not looked into. `cell` (at least any two bodies' radii together) and `cache` (each regiment's
## box and cells, filled as needed) let several calls share the work.
static func men(u: Unit, units: Array, cell: float = 0.0,
		cache: Dictionary = {}) -> PackedByteArray:
	var touched := PackedByteArray()
	touched.resize(u.soldiers)
	if u.soldiers <= 0 or u._sim_soldier_pos.size() < u.soldiers:
		return touched
	var mine: Rect2 = _box_of(u, cache)
	var r: float = u.soldier_body_radius()
	for o in units:
		if not _live(o) or o == u or (o as Unit)._sim_soldier_pos.is_empty():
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
			if touched[i] == 0 and at.x >= reach.position.x and at.x <= reach.end.x \
					and at.y >= reach.position.y and at.y <= reach.end.y \
					and _near(cache[key], at, size, touch * touch):
				touched[i] = 1
	return touched


static func _live(o: Variant) -> bool:
	return o is Unit and (o as Unit).state != Unit.State.DEAD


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
		if cells.has(k):
			(cells[k] as Array).append(p)
		else:
			cells[k] = [p]
	return cells


## Whether a body in the 3x3 cells around the one `at` falls in lies within sqrt(`touch_sq`):
## exact, as every body within `size` (no less than the touch) of him lies in one of them.
static func _near(cells: Dictionary, at: Vector2, size: float, touch_sq: float) -> bool:
	var c := Vector2i(floori(at.x / size), floori(at.y / size))
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			for p in cells.get(c + Vector2i(dx, dy), []):
				if at.distance_squared_to(p) <= touch_sq:
					return true
	return false
