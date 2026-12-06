class_name SoldierPress
extends RefCounted
## Which men of a block stand in the press of a fight, by what each man sees of the foe men next to
## him: a foe body touching his own (SoldierTouch.touching, off what SoldierTouch.mark filed), or a foe
## man who fought last tick standing within his reach. A foe man fought last tick when he was one of
## the men his block's melee picked to strike with on the previous battle tick
## (SoldierFightingMen.last_tick), so the answer does not hang on which unit or pass runs first this
## tick. A routed unit saves only its men who fight (SoldierFightingMen.remember_routed): a man who
## only runs fights no one.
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
		if want[i] == 1 and pressed(unit, i, reach):
			out[i] = 1
	return out


## Whether man `i` of `unit`, with weapon reach `reach`, is in the press (mask's answer for him),
## read off the fighting men filed this frame: a caller asking man by man files them first
## (file_for), as mask does, and asking before they are filed is an error.
static func pressed(unit: Unit, i: int, reach: float) -> bool:
	assert(filed_now(), "SoldierPress.pressed asked before the fighting men were filed this frame")
	return SoldierTouch.touching(unit, i) or _near(unit._sim_soldier_pos[i], unit.team, reach)


## Whether the fighting men are filed for this frame, so mask would file nothing before answering.
static func filed_now() -> bool:
	return Engine.get_physics_frames() == _frame


## File the fighting men round `unit`'s tree if nothing is filed this frame, as mask does first.
static func file_for(unit: Unit) -> void:
	_build(unit)


## Forget this frame's filing, so the next ask files the field again.
static func reset() -> void:
	_frame = -1


static func _build(unit: Unit) -> void:
	if Engine.get_physics_frames() == _frame:
		return
	_frame = Engine.get_physics_frames()
	_cells = {}
	if unit.is_inside_tree():
		var tree: SceneTree = unit.get_tree()
		prepare(tree.get_nodes_in_group("units") + tree.get_nodes_in_group("routers"))


## File the men of `units` who fought on the previous battle tick (SoldierFightingMen.last_tick),
## by team and cell.
static func prepare(units: Array) -> void:
	_frame = Engine.get_physics_frames()
	_cells = {}
	var reach_max: float = 1.0
	for u: Unit in units:
		reach_max = maxf(reach_max, u.soldier_reach())
	_cell = reach_max
	for u: Unit in units:
		for j in SoldierFightingMen.last_tick(u):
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
