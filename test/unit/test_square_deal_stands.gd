extends GutTest
## A square dealt again from where its men stand: men already on the grid's places keep them,
## whatever the length of its rear rank, and nobody walks.

const SPAWN := Vector2(700, 450)

var _battle: Node = null


func after_each() -> void:
	get_tree().paused = false
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


func test_no_square_standing_on_its_places_is_dealt_a_swap() -> void:
	var u: Unit = Unit.new()
	u.max_soldiers = 200
	add_child_autofree(u)
	u.facing = Vector2.DOWN
	u.set_formation(Unit.FORMATION_SQUARE)
	var full: int = 0
	for n in range(9, 201):
		var files: int = UnitFormation.square_files(n)
		full += 1 if n % files == 0 else 0
		var cells: PackedVector2Array = UnitFormation.block_slots(n, files, u.file_pitch_wu())
		var ang: float = u.soldier_block_world_angle()
		u._sim_soldier_pos = PackedVector2Array()
		for cell in cells:
			u._sim_soldier_pos.push_back(u.position + cell.rotated(ang))
		u._square_slot_files = -1   # the square forms here
		assert_true(u._ensure_square_slot_assignment(n, files, cells), "%d men are dealt" % n)
		assert_eq(u._sim_soldier_square_slot, UnitFormation.identity_assignment(n),
				"each of %d men on %d files keeps the place he stands on" % [n, files])
	assert_gt(full, 10, "full rear ranks are among them")


func test_a_square_dealt_again_where_it_stands_stands_still() -> void:
	# Sixty men on eight files: seven ranks and a centred rear rank of four.
	Replay.forced_seed = 12345
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true   # set before add_child so Battle._ready reads it
	_battle.scenario = [
		{"team": 0, "type": "Infantry", "formation": Unit.FORMATION_SQUARE, "x": SPAWN.x,
			"y": SPAWN.y, "count": 60, "facing": [0, 1]},
	]
	add_child(_battle)
	for _t in range(10):
		await get_tree().physics_frame
	var u: Unit = null
	for unit in get_tree().get_nodes_in_group("units"):
		if unit is Unit and unit.team == 0:
			u = unit
	assert_eq(60 % UnitFormation.square_files(60), 4, "precondition: a short rear rank")
	var stood: PackedVector2Array = u._sim_soldier_pos.duplicate()
	u._square_slot_files = -1
	var farthest: float = 0.0
	for _t in range(600):
		await get_tree().physics_frame
		for i in range(60):
			farthest = maxf(farthest, u._sim_soldier_pos[i].distance_to(stood[i]))
	assert_lt(farthest, Unit.REFORM_SETTLE_EPS, "no man leaves the place he stands on")
