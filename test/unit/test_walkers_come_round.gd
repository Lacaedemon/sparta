extends GutTest
## A full-sim integration check of the men a hold-ground about-face sends round their flank, at a
## clearance under a pitch. It reproduces no one fault: test_reflection_walker_arcs pins the rule
## itself. A squared block of 59 men on 8 files, alone on the field, is ordered straight to its
## rear: its front rank of 8 and rear rank of 3 stand half a pitch apart across the block, so the
## about-face sends all eleven round, the rear rank's centre man and the front rank's two centre men
## among them. With real bodies, read through the block's turn and position, every one must get
## clear of the outermost file by touching distance and come back into the ranks, to his own place.

const SPAWN := Vector2(640, 520)
const MEN := 59
const FILES := 8
const CLEARANCE := 0.5
## Ticks of the hold watched. The last man is round well inside it.
const WATCH := 900
## Ticks at its end over which the men must be standing.
const STAND := 60

var _battle: Node = null
var _u: Unit = null
var _walkers: Array = []


func before_each() -> void:
	Replay.forced_seed = 18090
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true   # set before add_child so Battle._ready reads it
	_battle.scenario = [
		{"team": 0, "type": "Infantry", "formation": Unit.FORMATION_SQUARE, "x": SPAWN.x,
			"y": SPAWN.y, "count": MEN, "facing": [0, 1]},
	]
	add_child(_battle)
	await _ticks(10)
	for unit in get_tree().get_nodes_in_group("units"):
		if unit is Unit and unit.team == 0:
			_u = unit
	_u.traverse_arc_clearance = CLEARANCE
	assert_eq(_u.formation_files(MEN), FILES, "precondition: 59 men square onto 8 files")
	_battle.enqueue_order([_u.uid], SPAWN + Vector2(0, -220), -1)
	_walkers = []
	for _t in range(200):
		await _ticks(1)
		if _u._reform_holding() and _u._sim_soldier_reflect_walker.has(1):
			break
	for i in range(_u._sim_soldier_reflect_walker.size()):
		if _u._sim_soldier_reflect_walker[i] != 0:
			_walkers.push_back(i)
	assert_eq(_walkers.size(), 11, "precondition: eleven men walk the block's depth")


func after_each() -> void:
	get_tree().paused = false
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	_u = null
	await get_tree().physics_frame


func _ticks(n: int) -> void:
	for _t in range(n):
		await get_tree().physics_frame


## The man's body in the block's own frame: x along the ranks, y down the files.
func _local(i: int) -> Vector2:
	return (_u._sim_soldier_pos[i] - _u.position).rotated(-_u.soldier_block_world_angle())


func test_every_walker_comes_round_at_a_clearance_under_a_pitch() -> void:
	var pitch: float = _u.file_pitch_wu()
	var farthest := {}
	for i in _walkers:
		farthest[i] = 0.0
	var astray := {}
	for t in range(WATCH):
		await _ticks(1)
		var slots: PackedVector2Array = _u.soldier_world_slots(MEN)
		for i in _walkers:
			farthest[i] = maxf(farthest[i], absf(_local(i).x))
			if _u._sim_soldier_pos[i].distance_to(slots[i]) > pitch * 0.5 and t >= WATCH - STAND:
				astray[i] = true
	# Clear of the outermost file by touching distance, two bodies' radii, where the arcs turn a
	# man down the side. At this clearance the centre men's lanes (lateral 0 or a half) lie at or
	# inside that distance, so the rule alone turns them at their lanes; the men coming in
	# behind them push them out the rest of the way.
	var clear: float = float(FILES - 1) * 0.5 * pitch + 2.0 * _u.soldier_body_radius()
	var short := []
	for i in _walkers:
		if farthest[i] < clear:
			short.push_back("%d: %.3f of %.3f" % [i, farthest[i], clear])
	assert_eq(short, [], "every walker clears the outermost file by touching distance")
	assert_eq(astray.keys(), [], "every walker is back in the ranks and stands there")
