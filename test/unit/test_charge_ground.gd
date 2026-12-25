extends GutTest
## Men closing on a foe run in once the nearest of them stands near enough to the nearest foe man,
## wherever the two regiments' centres stand (ChargeGround).

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## A deep block of horse riding south on a line of foot, their centres `apart` wu from each other.
func _horse_and_foot(apart: float) -> Array[Unit]:
	Replay.forced_seed = 64
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.all_teams_control = true
	_battle.terrain = []
	_battle.scenario = [
		{"team": 0, "type": "Cavalry", "x": 700, "y": 1000.0 - apart, "count": 40, "facing": [0, 1]},
		{"team": 1, "type": "Infantry", "x": 700, "y": 1000, "count": 60, "facing": [0, -1]}]
	add_child(_battle)
	await _ticks(4)
	var both: Array[Unit] = [null, null]
	for child in _battle._units.get_children():
		if child is Unit:
			both[child.uid] = child
	return both


func _ticks(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame


## The open ground between the nearest two men of the two units.
func _open_ground(both: Array[Unit]) -> float:
	var least: float = INF
	for a in both[0]._sim_soldier_pos:
		for b in both[1]._sim_soldier_pos:
			least = minf(least, a.distance_to(b))
	return least


func test_a_deep_block_of_horse_charges_home() -> void:
	var both: Array[Unit] = await _horse_and_foot(720.0)
	_battle.enqueue_order([0], both[1].position, 1)
	var began: float = -1.0
	for _i in range(900):
		await get_tree().physics_frame
		if began < 0.0 and both[0]._current_speed > both[0].walk_speed + 1.0:
			began = _open_ground(both)
		if both[0].state == Unit.State.FIGHTING:
			break
	assert_eq(both[0].state, Unit.State.FIGHTING, "precondition: they reach him")
	assert_gt(both[0].position.distance_to(both[1].position), both[0].charge_distance,
			"precondition: their centres are still far apart")
	assert_almost_eq(began, both[0].charge_distance, 10.0, "they walk until the men are near")
	assert_gt(both[0]._current_speed, both[0].jog_speed, "and meet him at a charge")


func test_the_distance_can_be_set() -> void:
	var both: Array[Unit] = await _horse_and_foot(720.0)
	ManContact.mark(both)
	var gap: float = _open_ground(both)
	both[0].charge_distance = gap - 5.0
	assert_false(ChargeGround.reached(both[0], both[1].position, both[1]))
	both[0].charge_distance = gap + 5.0
	assert_true(ChargeGround.reached(both[0], both[1].position, both[1]))


func test_a_way_to_no_foe_is_measured_from_the_regiment() -> void:
	var both: Array[Unit] = await _horse_and_foot(720.0)
	var ahead: Vector2 = both[0].position + Vector2(0.0, both[0].charge_distance)
	assert_true(ChargeGround.reached(both[0], ahead - Vector2(0.0, 1.0), null))
	assert_false(ChargeGround.reached(both[0], ahead + Vector2(0.0, 1.0), null))


func test_after_a_foe_who_runs_it_is_measured_from_the_regiment() -> void:
	var both: Array[Unit] = await _horse_and_foot(720.0)
	both[0].charge_distance = _open_ground(both) + 5.0
	ManContact.mark(both)
	assert_true(ChargeGround.reached(both[0], both[1].position, both[1]), "precondition: near enough to charge")
	both[1]._contact_routed = true
	assert_false(ChargeGround.reached(both[0], both[1].position, both[1]))


func test_men_out_of_their_files_do_not_run_in() -> void:
	var both: Array[Unit] = await _horse_and_foot(720.0)
	var horse: Unit = both[0]
	horse.charge_distance = _open_ground(both) + 5.0
	assert_true(ChargeGround.in_order(horse), "drawn up, each rides behind the man he follows")
	# Every man of the hindmost two ranks a file or more off to one side.
	for i in range(horse.soldiers - 14, horse.soldiers):
		horse._sim_soldier_pos[i] += Vector2(1.5 * horse.rank_pitch_wu(), 0.0)
	ManContact.mark(both)
	assert_false(ChargeGround.in_order(horse))
	assert_false(ChargeGround.reached(horse, both[1].position, both[1]), "they do not break into a run")
	horse._current_speed = horse.move_speed
	assert_true(ChargeGround.reached(horse, both[1].position, both[1]), "but those running already run on")
	horse._current_speed = 0.0
	horse.charge_stragglers = 0.5
	assert_true(ChargeGround.reached(horse, both[1].position, both[1]), "the share allowed can be set")
	horse.charge_stragglers = 0.0
	assert_true(ChargeGround.reached(horse, horse.position + Vector2(0.0, 10.0), both[1]),
			"nor does it hold back a regiment already on its foe")


func test_a_saved_unit_keeps_its_distance() -> void:
	var both: Array[Unit] = await _horse_and_foot(720.0)
	both[0].charge_distance = 321.0
	var saved: Dictionary = both[0].to_snapshot_dict()
	both[0].charge_distance = 5.0
	both[0].apply_snapshot_dict(saved)
	assert_eq(both[0].charge_distance, 321.0)


func test_horse_sent_at_a_flank_walk_round_to_it() -> void:
	var both: Array[Unit] = await _horse_and_foot(420.0)
	var from: Vector2 = both[0].position
	_battle.enqueue_order([0], both[1].position, 1, Unit.ORDER_ATTACK_FLANK)
	await _ticks(180)
	assert_gt(absf(both[0].position.x - from.x), 5.0, "they make for his flank")
	assert_almost_eq(both[0]._current_speed, both[0].walk_speed, 1.0,
			"with the ground to it still to cover, they walk, however near his front they pass")
