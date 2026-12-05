class_name ManReach
extends RefCounted
## The foe men ManContact.mark reads each man's reach against: this tick's men, filed by team and
## cell, each with his weapon's reach, his body's radius and the bit he sets on a foe man he stands
## in reach of (ManContact.ROUTED_IN_REACH or ManContact.HELD).

# This tick's men, filed by team and cell: team -> {cell key -> PackedInt32Array of man ids}.
static var _cells: Dictionary = {}
static var _pos := PackedVector2Array()
static var _reach := PackedVector2Array()   # per filed man: (weapon reach, body radius)
static var _held := PackedByteArray()
## The pairs of men measured since the last file(), for SimOps.
static var pairs: int = 0


## File the living men of `near` in cells of side `cell`. A routed man who only runs
## (SoldierBreakOut.fights) is filed for no one, as SoldierTouch files him: brushing past, he holds
## no one in a fight.
static func file(near: Array[Unit], cell: float) -> void:
	_cells = {}
	_pos = PackedVector2Array()
	_reach = PackedVector2Array()
	_held = PackedByteArray()
	pairs = 0
	for u in near:
		var by_cell: Dictionary = _cells.get_or_add(u.team, {})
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


## The filed cells of every team but `team`.
static func foes_of(team: int) -> Array:
	var foes: Array = []
	for t: int in _cells:
		if t != team:
			foes.append(_cells[t])
	return foes


## The ROUTED_IN_REACH and HELD bits for a man at `p` with weapon reach `reach` and body radius
## `radius`, against the foe men filed in `foes`.
static func seen(p: Vector2, reach: float, radius: float, foes: Array, cell: float) -> int:
	var cx: int = floori(p.x / cell)
	var cy: int = floori(p.y / cell)
	var out: int = 0
	for by_cell: Dictionary in foes:
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				var bucket: Variant = by_cell.get(_key(cx + dx, cy + dy))
				if bucket == null:
					continue
				for m: int in bucket:
					pairs += 1
					var r: float = maxf(maxf(reach, _reach[m].x), radius + _reach[m].y)
					if _pos[m].distance_squared_to(p) <= r * r:
						out |= _held[m]
						if out == ManContact.ROUTED_IN_REACH | ManContact.HELD:
							return out
	return out


static func alive(u: Unit, i: int) -> bool:
	return i >= u._sim_soldier_hp.size() or u._sim_soldier_hp[i] > 0.0


static func _key(x: int, y: int) -> int:
	return (x << 32) ^ (y & 0xFFFFFFFF)
