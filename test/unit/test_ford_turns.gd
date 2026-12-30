extends "res://test/helpers/river_case.gd"
## Blocks that meet at a ford (FordTurn): who waits and who goes over, and what the one that waits does.

const CoverageLength = preload("res://test/helpers/coverage_length.gd")
const WU: float = preload("res://scripts/WorldScale.gd").WU_PER_M


## Send `south` and a block of 40 foot over the river against each other to their `marks`, by a ford from x = 560 to
## `to`, with `foes` about.
func _meet(south: Dictionary, to: float, foes: Array = [],
		marks: Array = [Vector2(400, 820), Vector2(860, 100)]) -> void:
	var units: Array[Unit] = await _start([{"from": 560, "to": to, "depth_m": 0.7}],
			[south, _foot(40, Vector2(620, 760)).merged({"facing": [0, -1]}, true)] + foes)
	units.resize(2)
	for i in range(2):
		_battle.enqueue_order([units[i].uid], marks[i], -1)
	var together: bool = false
	var waited: bool = false
	var ticks: int = 0
	while ticks < 10000 and (ticks < 120 or units[0].has_move_target or units[1].has_move_target):
		await get_tree().physics_frame
		ticks += 1
		together = together or units.all(func(u: Unit) -> bool: return FordPassage.in_ford(u))
		waited = waited or units.any(func(u: Unit) -> bool: return FordTurn.waits_for(u, u.move_target) != null)
	assert_true(waited and not together, "one waits, and they are never both in it")
	assert_gt(units[0].position.y, FAR_BANK + 100.0, "one is over")
	assert_lt(await _off(units[1], marks[1]), 10.0, "and so is the other")


func test_two_blocks_from_either_bank_take_turns() -> void:
	var horse: Dictionary = _foot(12, Vector2(680, 120)).merged({"type": "Cavalry"}, true)
	# At a narrow ford, at a wide one, horse with foot, far from any foe, and where the first out has to wheel round
	# the other to go on.
	for meet: Array in CoverageLength.cases([[_foot(40, Vector2(480, 120)), 680.0, []],
			[_foot(40, Vector2(680, 120)), 800.0, []], [horse, 800.0, []],
			[_foot(40, Vector2(680, 120)), 800.0, [_foot(10, Vector2(680, 4000), 1)]],
			[_foot(60, Vector2(620, 120)), 1000.0, []]], [0, 2, 4]):
		await _meet(meet[0], meet[1], meet[2])
		await after_each()
	# Straight across, where the first out has to back off to have room to turn round the one who waits.
	await _meet(_foot(60, Vector2(620, 120)), 720.0, [], [Vector2(620, 820), Vector2(620, 100)])


func test_a_block_attacked_as_it_waits_fights_and_then_marches_on() -> void:
	for go: Array in CoverageLength.cases([[2, false], [8, false], [2, true]], [0, 2]):   # the fight leaves it now nearer the ford, now farther off
		var rolls: int = go[0]
		var units: Array[Unit] = await _start(FORD,
				[_foot(60, Vector2(400, 180)), _foot(60, Vector2(620, 760)).merged({"facing": [0, -1]}, true),
				_foot(40, Vector2(860, 760), 1)], 1.9, [], rolls)
		units[0].relational_keeping = go[1]
		units[1].relational_keeping = go[1]   # on each other its men have stepped back to give room before it is struck
		_battle.enqueue_order([units[0].uid], Vector2(400, 820), -1)
		_battle.enqueue_order([units[1].uid], Vector2(700, 60), -1)
		_battle.enqueue_order([units[1].uid], Vector2(900, 80), _battle.ORDER_APPEND_WAYPOINT)
		_battle.enqueue_order([units[2].uid], units[1].position, units[1].uid)
		for t in range(15000):
			await get_tree().physics_frame
			if units[2].soldiers < 40 and units[2].target_enemy != null:
				assert_null(units[1].target_enemy, "it goes after nobody")
				_battle.enqueue_order([units[2].uid], Vector2(1000, 760), -1)
			if t > 120 and units[1].orders.is_empty():
				break
		assert_lt(units[2].soldiers, 40, "the foe loses men to it")
		assert_lt(units[1].position.distance_to(Vector2(900, 80)), 10.0, "%d: and then it goes over, and on" % rolls)
		await after_each()


## A block of 55 that waits at the ford for one coming over: levies, or drilled foot sent to form up beyond it,
## who march on their places in the block and not on each other.
func _one_waits(levies: bool) -> Unit:
	var units: Array[Unit] = await _start(FORD, [_foot(60, Vector2(627, 200)),
			_foot(55, Vector2(704, 767)).merged({"facing": [0, -1], "disciplined": not levies}, true)], 1.9, [], 2)
	_battle.enqueue_order([units[0].uid], Vector2(400, 820), -1)
	for t in range(400):
		await get_tree().physics_frame
	if levies:
		_battle.enqueue_order([units[1].uid], Vector2(700, 60), -1)
	else:
		_battle.enqueue_form_up([units[1].uid], Vector2(620, 60), -PI / 2.0, 11)
	for t in range(600):
		await get_tree().physics_frame
	assert_true(units[1].has_move_target and units[1]._current_speed == 0.0, "precondition: it waits")
	return units[1]


func test_a_waiting_block_stands_while_a_man_left_outside_comes_back_to_it() -> void:
	for go: Array in CoverageLength.cases([[4, true], [14, true], [38, true], [4, false]], [0, 3]):   # of its front rank, and of its rear
		var waits: Unit = await _one_waits(go[1])
		var stood: Vector2 = waits.position
		waits._sim_soldier_pos[go[0]] += Vector2(-8.0 * WU, 0.8 * WU)   # where a fight could have left him
		var most: float = 0.0
		for t in range(900):
			await get_tree().physics_frame
			most = maxf(most, waits.position.distance_to(stood))
		var off: float = 0.0
		var places: PackedVector2Array = waits.soldier_world_slots(waits.soldiers)
		for i in range(waits.soldiers):
			off = maxf(off, places[i].distance_to(waits._sim_soldier_pos[i]))
		assert_true(waits.has_move_target, "%s: it still waits" % [go])
		assert_lt(most, 0.5 * WU, "%s: it does not go after him" % [go])
		assert_lt(off, 0.5 * WU, "%s: and every man is in a place" % [go])
		await after_each()


func test_a_waiting_block_goes_with_its_men_when_they_are_all_borne_away() -> void:
	var waits: Unit = await _one_waits(true)
	var stood: Vector2 = waits.position
	for i in range(waits.soldiers):
		waits._sim_soldier_pos[i] += Vector2(-6.0 * WU, 0.0)
	for t in range(300):
		await get_tree().physics_frame
	assert_lt(waits.position.x - stood.x, -4.0 * WU, "it goes to them, not they back to it")


func test_a_waiting_block_steps_back_no_farther_than_it_has_room() -> void:
	for behind: Array in [[], [_foot(40, Vector2(620, 670))]]:
		var units: Array[Unit] = await _start(FORD, [_foot(40, Vector2(620, 120)), _foot(40, Vector2(620, 600))] + behind)
		units[0].move_target = Vector2(600, 820)
		units[1].move_target = Vector2(620, 60)
		var back: Vector2 = FordTurn.standing_back(units[1], Vector2(620, 60), units[0])
		assert_eq([back.x, back.y > 0.0], [0.0, behind.is_empty()], "not into a friend behind it")
		await after_each()


func test_a_block_waits_for_nobody_at_another_ford() -> void:
	var units: Array[Unit] = await _start([{"from": 150, "to": 270, "depth_m": 0.7}, {"from": 700, "to": 820, "depth_m": 0.7}],
			[_foot(40, Vector2(210, 180)), _foot(40, Vector2(760, 700)).merged({"facing": [0, -1]}, true)])
	_battle.enqueue_order([units[0].uid], Vector2(210, 800), -1)
	_battle.enqueue_order([units[1].uid], Vector2(760, 100), -1)
	for _i in range(900):
		await get_tree().physics_frame
		if not units[1].has_move_target:
			continue
		assert_null(FordTurn.waits_for(units[1], units[1].move_target))
		if FordPassage.in_ford(units[1]):
			break
	assert_true(FordPassage.in_ford(units[1]), "it goes straight in")


func test_a_block_out_of_one_of_two_fords_side_by_side_knows_who_waits_there() -> void:
	var units: Array[Unit] = await _start([{"from": 560, "to": 640, "depth_m": 0.7}, {"from": 660, "to": 740, "depth_m": 0.7}],
			[_foot(40, Vector2(650, 490)), _foot(40, Vector2(700, 700))])
	units[1].move_target = Vector2(700, 60)
	units[1].has_move_target = true
	assert_eq(FordTurn.coming_against(units, units[0], Vector2(700, 800)), [units[1]], "at the other one")
