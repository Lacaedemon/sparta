class_name ManContact
extends RefCounted
## Which men stand in a foe's reach as the units begin to act. Each close-tier man of every unit is
## marked (Unit._sim_in_reach) when a living foe man stands within the longer of their two weapons'
## reach of him, centre to centre (Unit.soldier_reach), or their bodies touch: he can strike the foe,
## or the foe him. Battle runs it once a tick, before any unit acts, on the men where the last tick
## left them, so no answer hangs on which unit acts first. A routing unit is in contact while one of
## its men is marked, and a formed unit while one is marked by a routing foe
## (Unit._refresh_enemy_contact); a routing unit cannot rally while a man of a regiment that is not
## routing stands in reach of one of its men (Unit._can_rally).

## Bit: a man of a routing regiment stands in his reach.
const ROUTED_IN_REACH: int = 1
## Bit: a man of a regiment that is not routing stands in his reach.
const HELD: int = 2

# This tick's men, filed by team and cell: team -> {cell key -> PackedInt32Array of man ids}.
static var _cells: Dictionary = {}
static var _pos := PackedVector2Array()
static var _reach := PackedVector2Array()   # per filed man: (weapon reach, body radius)
static var _held := PackedByteArray()


## Clear and fill every unit's reach marks, and note whether it routs, for this tick.
static func mark(units: Array) -> void:
	var near: Array[Unit] = []
	var cell: float = 0.0   # the widest range any pair can reach, so a 3x3 look misses no foe
	for o in units:
		var u: Unit = o as Unit
		if u == null:
			continue
		u._sim_in_reach = PackedByteArray()
		u._contact_routed = u.state == Unit.State.ROUTING
		if u.state != Unit.State.DEAD and u.tier != FormationTier.FAR \
				and not u._sim_soldier_pos.is_empty():
			near.append(u)
			cell = maxf(cell, maxf(u.soldier_reach(), 2.0 * u.soldier_body_radius()))
	if near.is_empty() or cell <= 0.0:
		return
	_cells = {}
	_pos = PackedVector2Array()
	_reach = PackedVector2Array()
	_held = PackedByteArray()
	for u in near:
		var by_cell: Dictionary = _cells.get_or_add(u.team, {})
		# TODO(#1996): a man holds a routed man by what he does, not by his regiment's state.
		var holds: int = ROUTED_IN_REACH if u._contact_routed else HELD
		for i in range(u._sim_soldier_pos.size()):
			if not _alive(u, i):
				continue
			var q: Vector2 = u._sim_soldier_pos[i]
			var key: int = _key(floori(q.x / cell), floori(q.y / cell))
			if not by_cell.has(key):
				by_cell[key] = PackedInt32Array()
			by_cell[key].append(_pos.size())
			_pos.append(q)
			_reach.append(Vector2(u.soldier_reach(), u.soldier_body_radius()))
			_held.append(holds)
	for u in near:
		var foes: Array = []   # the other teams' cells
		for t: int in _cells:
			if t != u.team:
				foes.append(_cells[t])
		if foes.is_empty():
			continue
		u._sim_in_reach.resize(u._sim_soldier_pos.size())
		for i in range(u._sim_soldier_pos.size()):
			if _alive(u, i):
				u._sim_in_reach[i] = _seen(u, u._sim_soldier_pos[i], foes, cell)


## The ROUTED_IN_REACH and HELD bits for a man of `u` at `p`, against the foe men filed in `foes`.
static func _seen(u: Unit, p: Vector2, foes: Array, cell: float) -> int:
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
					var r: float = maxf(maxf(u.soldier_reach(), _reach[m].x),
							u.soldier_body_radius() + _reach[m].y)
					if _pos[m].distance_squared_to(p) <= r * r:
						out |= _held[m]
						if out == ROUTED_IN_REACH | HELD:
							return out
	return out


static func _alive(u: Unit, i: int) -> bool:
	return i >= u._sim_soldier_hp.size() or u._sim_soldier_hp[i] > 0.0


static func _key(x: int, y: int) -> int:
	return (x << 32) ^ (y & 0xFFFFFFFF)
