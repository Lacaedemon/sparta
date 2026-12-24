extends GutTest
## A full-sim integration check of the men a hold-ground about-face sends round their flank, at a
## clearance under a pitch. It reproduces no one fault: test_reflection_walker_arcs pins the rule
## itself. A squared block of 59 men on 8 files, alone on the field, is ordered straight to its
## rear: its front rank of 8 and rear rank of 3 stand half a pitch apart across the block, so the
## about-face sends all eleven round, the rear rank's centre man and the front rank's two centre men
## among them. With real bodies, read through the block's turn and position, every one must get
## out to where the arcs turn him down the side and come back into the ranks, to his own place.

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


## How far out from the block's centre line the walker's lane lies, for the cell he holds now:
## (|lateral| + CLEARANCE) pitches outside the outermost file, where lateral is the cell's files
## from its rank's centre.
func _lane_out(i: int, pitch: float) -> float:
	var cell: int = _u._sim_soldier_square_slot[i]
	var rank_count: int = mini(FILES, MEN - (cell / FILES) * FILES)
	var lateral: float = float(cell % FILES) - float(rank_count - 1) * 0.5
	return (float(FILES - 1) * 0.5 + absf(lateral) + CLEARANCE) * pitch


func test_every_walker_comes_round_at_a_clearance_under_a_pitch() -> void:
	var pitch: float = _u.file_pitch_wu()
	# The arcs walk a man level until he stands touching distance (their contact, two bodies'
	# radii) outside the outermost file, or no more than SoldierBodies.ARRIVE_EPS short of his lane,
	# whichever comes first. He leaves his level walk at the first tick the arcs, read where he
	# stands, send him level with his own place (the foot of his lane, or his place once round):
	# where he stands then is where he turned, and the cell he holds then gives the lane they
	# read. Both are read at that tick, since two walkers who come in one behind another may
	# change cells (NeighboursTrade), and so lanes, later. He must have turned no nearer than
	# that bound. How far out he got in all is kept for the message only: it is read from the same
	# positions, so it is never less than where he turned.
	var touch: float = float(FILES - 1) * 0.5 * pitch + 2.0 * _u.soldier_body_radius()
	var bound := {}
	var turned := {}
	var farthest := {}
	for i in _walkers:
		farthest[i] = 0.0
	var astray := {}
	for t in range(WATCH):
		await _ticks(1)
		var sent: PackedVector2Array = _u.formation_slots(MEN)
		var own: PackedVector2Array = _u.formation_slots(MEN, true, true, false)
		var here: PackedVector2Array = _u.to_slot_frame(_u._sim_soldier_pos)
		# His own place, not where the arcs send him next: a walker held on his way would
		# otherwise read as standing on his slot.
		var places: PackedVector2Array = _u.soldier_world_slots(MEN, true, false)
		for i in _walkers:
			if not bound.has(i) and sent[i].y == own[i].y:
				bound[i] = minf(touch, _lane_out(i, pitch) - SoldierBodies.ARRIVE_EPS)
				turned[i] = absf(here[i].x)
			farthest[i] = maxf(farthest[i], absf(_local(i).x))
			if _u._sim_soldier_pos[i].distance_to(places[i]) > pitch * 0.5 and t >= WATCH - STAND:
				astray[i] = true
	var short := []
	for i in _walkers:
		if not bound.has(i):
			short.push_back("%d: never turned" % i)
		elif turned[i] < bound[i]:
			short.push_back("%d: turned at %.3f, out to %.3f, of %.3f" \
					% [i, turned[i], farthest[i], bound[i]])
	assert_eq(short, [], "every walker gets out to where the arcs turn him down the side")
	assert_eq(astray.keys(), [], "every walker is back on his own place and stands there")
