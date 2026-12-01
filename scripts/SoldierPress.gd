class_name SoldierPress
extends RefCounted
## Which men of a block stand in the press of a fight, by what each man sees of the foe men next to
## him: a foe body touching his own (Unit._sim_touching_foe, which SoldierTouch.mark fills), or a foe
## man who fought last tick standing within his reach. A foe man fought last tick when he was one of
## the men his block's melee picked to strike with (Unit._fighting_men, which each unit saves at the
## end of its own tick, remember), so the answer does not hang on which pass this tick happens to
## make the pick first. A running man (Unit._sim_flight_dir) fights no one.
## Battle files the fighting men once a tick before the bodies step (prepare); a test that rebuilds
## the field within one frame calls reset(), and an ask with nothing filed this frame files then.

static var _frame: int = -1
static var _cell: float = 1.0
static var _cells: Dictionary = {}   # team -> {cell key -> PackedVector2Array of fighting men}


## Per man of `unit`, 1 when `want` has him and he is in the press: a foe body touches his, or a
## foe man who fought last tick stands within his reach (Unit.soldier_reach).
static func mask(unit: Unit, want: PackedByteArray) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(unit._sim_soldier_pos.size())
	_build(unit)
	var reach: float = unit.soldier_reach()
	for i in range(mini(out.size(), want.size())):
		if want[i] != 1:
			continue
		if (i < unit._sim_touching_foe.size() and unit._sim_touching_foe[i] == 1) \
				or _near(unit._sim_soldier_pos[i], unit.team, reach):
			out[i] = 1
	return out


## Forget this frame's filing, so the next ask files the field again.
static func reset() -> void:
	_frame = -1


## Save the men `unit`'s melee picked to strike with this tick (Unit.engaged_soldier_indices'
## pick, as Unit._fighting_men), none when it made no pick. The unit calls it at the end of its own
## tick, once every pass that could make the pick has run, and the press reads it on the next.
static func remember(unit: Unit) -> void:
	if unit._engaged_indices_cache_frame == Engine.get_physics_frames() \
			and unit._engaged_indices_cache_engaged:
		unit._fighting_men = unit._engaged_indices_cache.duplicate()
	else:
		unit._fighting_men = PackedInt32Array()


## Drop man `i` of `unit`, reaped out of its arrays, from the men who fought last tick, and
## shift the men after him down one to their new indices.
static func forget_man(unit: Unit, i: int) -> void:
	if unit._fighting_men.is_empty():
		return
	var kept := PackedInt32Array()
	for j in unit._fighting_men:
		if j != i:
			kept.push_back(j - 1 if j > i else j)
	unit._fighting_men = kept


static func _build(unit: Unit) -> void:
	if Engine.get_physics_frames() == _frame:
		return
	_frame = Engine.get_physics_frames()
	_cells = {}
	if unit.is_inside_tree():
		var tree: SceneTree = unit.get_tree()
		prepare(tree.get_nodes_in_group("units") + tree.get_nodes_in_group("routers"))


## File the men of `units` who fought last tick (Unit._fighting_men), by team and cell, leaving
## out a man now running.
static func prepare(units: Array) -> void:
	_frame = Engine.get_physics_frames()
	_cells = {}
	var reach_max: float = 1.0
	for u: Unit in units:
		reach_max = maxf(reach_max, u.soldier_reach())
	_cell = reach_max
	for u: Unit in units:
		for j in u._fighting_men:
			if j >= u._sim_flight_dir.size() or u._sim_flight_dir[j] == Vector2.ZERO:
				_file(u, j)


## File man `j` of `u`, if he lives.
static func _file(u: Unit, j: int) -> void:
	if j >= u._sim_soldier_pos.size() \
			or (j < u._sim_soldier_hp.size() and u._sim_soldier_hp[j] <= 0.0):
		return
	var q: Vector2 = u._sim_soldier_pos[j]
	var by_cell: Dictionary = _cells.get_or_add(u.team, {})
	var key: int = (floori(q.x / _cell) << 32) ^ (floori(q.y / _cell) & 0xFFFFFFFF)
	if not by_cell.has(key):
		by_cell[key] = PackedVector2Array()
	by_cell[key].append(q)


## Whether a filed fighting man of a team other than `team` stands within `dist` of `p` (`dist` no
## more than the longest reach on the field, the cell size).
static func _near(p: Vector2, team: int, dist: float) -> bool:
	var cx: int = floori(p.x / _cell)
	var cy: int = floori(p.y / _cell)
	for t: int in _cells:
		if t == team:
			continue
		var by_cell: Dictionary = _cells[t]
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				for q: Vector2 in by_cell.get(((cx + dx) << 32) ^ ((cy + dy) & 0xFFFFFFFF),
						PackedVector2Array()):
					if q.distance_squared_to(p) <= dist * dist:
						return true
	return false
