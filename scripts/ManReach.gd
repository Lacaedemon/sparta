class_name ManReach
extends RefCounted
## The foe men ManContact.mark reads each man's reach against: this tick's men, filed by team and
## cell, each with his weapon's reach, his body's radius, the bit he sets on a foe man he stands in
## reach of (ManContact.ROUTED_IN_REACH or ManContact.HELD) and his unit.

# This tick's men, filed by team and cell: team -> {cell key -> PackedInt32Array of man ids}.
static var _men: Dictionary = {}
static var _pos := PackedVector2Array()
static var _reach := PackedVector2Array()   # per filed man: (weapon reach, body radius)
static var _held := PackedByteArray()
static var _unit: Array[Unit] = []
# Each filed unit's men, by instance id: the span [x, y) of their ids in _pos.
static var _span: Dictionary = {}
# The box each filed unit's men fill, by instance id.
static var _boxes: Dictionary = {}


## File the living men of `near` in cells of side `cell`. A routed man who only runs
## (SoldierBreakOut.fights) is filed for no one, as SoldierTouch files him: brushing past, he holds
## no one in a fight.
static func file(near: Array[Unit], cell: float) -> void:
	_men = {}
	_pos = PackedVector2Array()
	_reach = PackedVector2Array()
	_held = PackedByteArray()
	_unit = []
	_span = {}
	_boxes = {}
	for u in near:
		var first: int = _pos.size()
		var by_cell: Dictionary = _men.get_or_add(u.team, {})
		# TODO(#1996): a man holds a routed man by what he does, not by his regiment's state.
		var holds: int = ManContact.ROUTED_IN_REACH if u._contact_routed else ManContact.HELD
		var grown: Array[Rect2] = GrownRock.grown_rock(u) \
				if u._contact_routed and u.cornered == SoldierBreakOut.Mode.CUT else ([] as Array[Rect2])
		var reach := Vector2(u.soldier_reach(), u.soldier_body_radius())
		for i in range(u._sim_soldier_pos.size()):
			if not alive(u, i) or (u._contact_routed
					and not SoldierBreakOut.fights(u, i, SoldierFlight.way_of(u, i), grown)):
				continue
			var q: Vector2 = u._sim_soldier_pos[i]
			var key: int = _key(floori(q.x / cell), floori(q.y / cell))
			if not by_cell.has(key):
				by_cell[key] = PackedInt32Array()
			by_cell[key].append(_pos.size())
			_pos.append(q)
			_reach.append(reach)
			_held.append(holds)
			_unit.append(u)
		var filed := Vector2i(first, _pos.size())
		_span[u.get_instance_id()] = filed
		if filed.x < filed.y:
			_boxes[u.get_instance_id()] = _box(filed)


## Where the nearest two filed men of `u` and `other` stood as the men were filed: [u's man,
## other's man], or empty when either unit had no man filed. Each side's men are taken nearest
## first to the box the other side's men fill, and the search stops once that distance, which no
## pair can beat, reaches the nearest pair found: between two blocks, only the men facing each
## other are measured against each other. Of pairs equally near, the first measured is kept.
static func nearest_pair(u: Unit, other: Unit) -> PackedVector2Array:
	var ours: Vector2i = _span.get(u.get_instance_id(), Vector2i.ZERO)
	var theirs: Vector2i = _span.get(other.get_instance_id(), Vector2i.ZERO)
	if ours.x >= ours.y or theirs.x >= theirs.y:
		return PackedVector2Array()
	var our_men: Array = _nearest_first(ours, _boxes[other.get_instance_id()])
	var their_men: Array = _nearest_first(theirs, _boxes[u.get_instance_id()])
	var best: float = INF
	var out := PackedVector2Array([_pos[ours.x], _pos[theirs.x]])
	var pairs: int = 0
	for a: Vector2 in our_men:
		if a.x >= best:
			break
		var i: int = int(a.y)
		for b: Vector2 in their_men:
			if b.x >= best:
				break
			pairs += 1
			var d_sq: float = _pos[i].distance_squared_to(_pos[int(b.y)])
			if d_sq < best:
				best = d_sq
				out[0] = _pos[i]
				out[1] = _pos[int(b.y)]
	SimOps.add(SimOps.CONTACT_PAIR, pairs + our_men.size() + their_men.size())
	return out


## Whether a filed man of `u` and one of `other` stood within `reach` wu of each other as the men
## were filed. Two units whose men's boxes lie further apart than that hold no such pair, so none is
## measured.
static func any_within(u: Unit, other: Unit, reach: float) -> bool:
	var ours: Variant = _boxes.get(u.get_instance_id())
	var theirs: Variant = _boxes.get(other.get_instance_id())
	if ours == null or theirs == null or not (ours as Rect2).grow(reach).intersects(theirs, true):
		return false
	var met: PackedVector2Array = nearest_pair(u, other)
	return met[0].distance_squared_to(met[1]) <= reach * reach


## The box the men of the filed `span` fill.
static func _box(span: Vector2i) -> Rect2:
	var box := Rect2(_pos[span.x], Vector2.ZERO)
	for m in range(span.x + 1, span.y):
		box = box.expand(_pos[m])
	return box


## The men of the filed `span` as (squared distance to `box`, filing id), nearest first, ties by
## filing id.
static func _nearest_first(span: Vector2i, box: Rect2) -> Array:
	var out: Array = []
	for m in range(span.x, span.y):
		var p: Vector2 = _pos[m]
		var off := Vector2(maxf(maxf(box.position.x - p.x, 0.0), p.x - box.end.x),
				maxf(maxf(box.position.y - p.y, 0.0), p.y - box.end.y))
		out.append(Vector2(off.length_squared(), m))
	out.sort()
	return out


## The filed cells of the foe men a man of `u` reads: every filed man of every other team, routed or
## formed, as each man reads whoever stands within a weapon's reach of him.
static func foes_of(u: Unit) -> Array:
	var foes: Array = []
	for t: int in _men:
		if t != u.team:
			foes.append(_men[t])
	return foes


## The bits for a man at `p` with weapon reach `reach` and body radius `radius` against the foe men
## filed in `foes` (x), and how many he was measured against (y). His unit `u` and each foe unit whose
## man he stands in reach of note each other (Unit._met), so a runner filed for no one, who reads a
## foe man, is met by that man's unit too; and a formed foe man in reach of a routed man notes it on
## his own unit (Unit._holds_rout).
static func seen(u: Unit, p: Vector2, reach: float, radius: float, foes: Array, cell: float) -> Vector2i:
	var cx: int = floori(p.x / cell)
	var cy: int = floori(p.y / cell)
	var out := Vector2i.ZERO
	for by_cell: Dictionary in foes:
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				var bucket: Variant = by_cell.get(_key(cx + dx, cy + dy))
				if bucket != null:
					var s: Vector2i = _seen_in(u, p, reach, radius, bucket)
					out = Vector2i(out.x | s.x, out.y + s.y)   # the bits are or-ed, the counts added
	return out


## seen for the foe men in one cell's `bucket`.
static func _seen_in(u: Unit, p: Vector2, reach: float, radius: float, bucket: PackedInt32Array) -> Vector2i:
	var bits: int = 0
	for m: int in bucket:
		var touch: float = radius + _reach[m].y
		var r: float = maxf(maxf(reach, _reach[m].x), touch)
		var d_sq: float = _pos[m].distance_squared_to(p)
		if d_sq <= r * r:
			bits |= _held[m]
			u._met[_unit[m].get_instance_id()] = true
			_unit[m]._met[u.get_instance_id()] = true   # the two men meet, whichever read it
			if d_sq <= touch * touch:
				u._touched[_unit[m].get_instance_id()] = true
			if _held[m] == ManContact.HELD and u._contact_routed:
				_unit[m]._holds_rout = true
	return Vector2i(bits, bucket.size())


static func alive(u: Unit, i: int) -> bool:
	return i >= u._sim_soldier_hp.size() or u._sim_soldier_hp[i] > 0.0


static func _key(x: int, y: int) -> int:
	return (x << 32) ^ (y & 0xFFFFFFFF)
