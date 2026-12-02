class_name ExplicatioTouch
## Which men of a regiment in an explicatio drill a body of another regiment touches, the two
## bodies no further apart than their radii together: what the men behind can see of another
## regiment holding him. Read for every drilling regiment at one moment, from the bodies as they
## stand before any regiment steps this tick (Unit.step_all_sim_soldiers), so the order the
## regiments step in changes nothing.


## Give each drilling regiment of `units` this tick's touches (Unit._explicatio_touch_now), all
## read before any of them moves. Each regiment's bodies are bucketed once, in cells as wide as
## the widest two bodies of `units` together.
static func read_all(units: Array) -> void:
	var drilling: Array = units.filter(func(o): return _live(o) and o.explicatio_drill_active())
	if drilling.is_empty():
		return
	var cell: float = 0.0
	for o in units:
		if _live(o):
			cell = maxf(cell, 2.0 * (o as Unit).soldier_body_radius())
	var buckets: Dictionary = {}
	for u in drilling:
		u._explicatio_touch_now = men(u, units, cell, buckets)


## 1 for each of `u`'s men whom a body of another regiment of `units` touches. Only regiments
## whose block reaches `u`'s are looked at. `cell` (at least any two bodies' radii together) and
## `buckets` (each regiment's bodies by cell, filled as needed) let several calls share the work.
static func men(u: Unit, units: Array, cell: float = 0.0,
		buckets: Dictionary = {}) -> PackedByteArray:
	var touched := PackedByteArray()
	touched.resize(u.soldiers)
	if u._sim_soldier_pos.size() < u.soldiers:
		return touched
	var r: float = u.soldier_body_radius()
	var reach: float = u.soldier_block_extent()
	for o in units:
		if not _live(o) or o == u or (o as Unit)._sim_soldier_pos.is_empty():
			continue
		var other: Unit = o
		var touch: float = r + other.soldier_body_radius()
		if other.position.distance_to(u.position) > reach + other.soldier_block_extent() + touch:
			continue   # its block does not reach this one
		var size: float = maxf(cell, touch)
		var key: Array = [other.get_instance_id(), size]
		if not buckets.has(key):
			buckets[key] = _bucket(other._sim_soldier_pos, size)
		_mark(touched, u._sim_soldier_pos, buckets[key], size, touch)
	return touched


static func _live(o: Variant) -> bool:
	return o is Unit and (o as Unit).state != Unit.State.DEAD


## `bodies` (not empty) by the square cell `size` wide each falls in, and the box they fill:
## [cells, box].
static func _bucket(bodies: PackedVector2Array, size: float) -> Array:
	var cells: Dictionary = {}
	var box := Rect2(bodies[0], Vector2.ZERO)
	for p in bodies:
		box = box.expand(p)
		var k := Vector2i(floori(p.x / size), floori(p.y / size))
		if cells.has(k):
			(cells[k] as Array).append(p)
		else:
			cells[k] = [p]
	return [cells, box]


## Set touched[i] to 1 for each man `mine[i]` that a body of `bucket` (_bucket, its cells `size`
## wide, `size` no less than `touch`) lies within `touch` of. A man further than `touch` outside
## the box the bodies fill touches none; any other looks only at the 3x3 cells around his own:
## exact, since every body within `size` of him lies in one of them.
static func _mark(touched: PackedByteArray, mine: PackedVector2Array, bucket: Array,
		size: float, touch: float) -> void:
	var box: Rect2 = bucket[1]
	for i in range(mini(touched.size(), mine.size())):
		var at: Vector2 = mine[i]
		if touched[i] == 1 or at.x < box.position.x - touch or at.x > box.end.x + touch \
				or at.y < box.position.y - touch or at.y > box.end.y + touch:
			continue
		if _near(bucket[0], at, size, touch * touch):
			touched[i] = 1


## Whether a body in the 3x3 cells around the one `at` falls in lies within sqrt(`touch_sq`).
static func _near(cells: Dictionary, at: Vector2, size: float, touch_sq: float) -> bool:
	var c := Vector2i(floori(at.x / size), floori(at.y / size))
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			for p in cells.get(c + Vector2i(dx, dy), []):
				if at.distance_squared_to(p) <= touch_sq:
					return true
	return false
