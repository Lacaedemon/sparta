extends GutTest
## Friendly blocks who march at each other (GivesWay): one goes first, round the other, who halts and
## stands until it has gone by, and both come to their marks.

const SEED := 228517
const TWO: Array = [
	{"team": 0, "type": "Infantry", "x": 620, "y": 520, "count": 48, "facing": [0, 1]},
	{"team": 0, "type": "Infantry", "x": 650, "y": 850, "count": 32, "facing": [0, -1]}]

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


func _start(scenario: Array, rivers: Array = [], terrain: Array = []) -> Array[Unit]:
	Replay.forced_seed = SEED
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.terrain = terrain
	_battle.scenario = scenario
	_battle.rivers.assign(RiverMap.parse(rivers)["rivers"] if not rivers.is_empty() else [])
	add_child(_battle)
	for _i in range(8):
		await get_tree().physics_frame
	var out: Array[Unit] = []
	for child in _battle._units.get_children():
		if child is Unit:
			out.append(child)
	out.sort_custom(func(a: Unit, b: Unit) -> bool: return a.uid < b.uid)
	return out


## Blocks as if on the march, each held up by the next and the last by the first.
func _held_in_a_ring(units: Array[Unit]) -> void:
	for i in range(units.size()):
		units[i].has_move_target = true
		units[i].move_target = units[(i + 1) % units.size()].position * 2.0 - units[i].position
		units[i]._held_up_by = units[(i + 1) % units.size()].uid


func test_two_blocks_who_meet_head_on_both_come_to_their_marks() -> void:
	var units: Array[Unit] = await _start(TWO)
	var marks: Array[Vector2] = [Vector2(620, 960), Vector2(650, 410)]
	for i in range(2):
		_battle.enqueue_order([units[i].uid], marks[i], -1)
	var stood: int = 0
	var gone: int = 0
	for _t in range(4500):
		await get_tree().physics_frame
		stood += int(units[0]._gives_way_to == units[1].uid and not FriendsGround.goes_on(units[0]))
		gone += int(units[1]._gives_way_to >= 0)
		if units[0].current_order == null and units[1].current_order == null:
			break
	assert_gt(stood, 60, "the larger block stands")
	assert_eq(gone, 0, "the smaller goes first")
	for i in range(2):
		assert_lt(units[i].position.distance_to(marks[i]), 5.0, "block %d is at its mark" % i)


func test_at_a_ford_he_who_waits_his_turn_there_is_not_let_go_first() -> void:
	# The larger block comes to the ford first, so the smaller waits for it there. In the first meeting they
	# hold back for each other only at the water, in the second one already gave way before they came to it.
	for meet: Array in [[480, 800, Vector2(400, 820), Vector2(860, 100)],
			[720, 680, Vector2(620, 820), Vector2(620, 100)]]:
		var units: Array[Unit] = await _start([
				{"team": 0, "type": "Infantry", "x": meet[0], "y": 120, "count": 40, "facing": [0, 1]},
				{"team": 0, "type": "Infantry", "x": 620, "y": 760, "count": 24, "facing": [0, -1]}],
				[{"rect": [0, 300, 1100, 200], "flow": "x", "depth_m": 1.9, "bank_rise_m": 0.2, "bank_run_m": 0.5,
				"shelf_m": 4.3, "fords": [{"from": 560, "to": meet[1], "depth_m": 0.7}]}])
		for i in range(2):
			_battle.enqueue_order([units[i].uid], meet[2 + i], -1)
		var waited: int = 0
		for _t in range(9000):   # the ford is waded, and slowly
			await get_tree().physics_frame
			waited += int(units[1].has_move_target and FordTurn.waits_for(units[1], units[1].move_target) == units[0])
			if units[0].current_order == null and units[1].current_order == null:
				break
		assert_gt(waited, 60, "the smaller waits at the ford")
		for _t in range(300):   # its leader is there first: his men, who waded on after him, come up
			await get_tree().physics_frame
		for i in range(2):
			assert_lt(units[i].position.distance_to(meet[2 + i]), 5.0, "block %d is at its mark" % i)
		await after_each()


func test_two_blocks_side_by_side_both_get_past_a_hill_that_bends_the_way_of_one_toward_the_other() -> void:
	var units: Array[Unit] = await _start([
			{"team": 0, "type": "Infantry", "x": 560, "y": 220, "count": 36, "facing": [0, 1]},
			{"team": 0, "type": "Archers", "x": 800, "y": 220, "count": 24, "facing": [0, 1]}], [],
			[{"kind": "block", "type": "hill", "rect": Rect2(860, 430, 120, 130)}])
	_battle.enqueue_order([units[0].uid, units[1].uid], Vector2(800, 1000), -1)
	var times: int = 0
	var gave: bool = false
	for _t in range(3000):
		await get_tree().physics_frame
		var gives: bool = units[0]._gives_way_to == units[1].uid
		times += int(gives and not gave)
		gave = gives
		if units[0].current_order == null and units[1].current_order == null:
			break
	assert_between(times, 1, 3, "the infantry gives way and stands by it, and does not take it back each tick")
	assert_lt(units[0].position.distance_to(Vector2(680, 1000)), 5.0, "the infantry is at its mark")
	assert_lt(units[1].position.distance_to(Vector2(920, 1000)), 5.0, "the archers are at theirs")


func test_the_smallest_goes_first_and_of_equals_the_first_drawn_up() -> void:
	var units: Array[Unit] = await _start(TWO)
	_held_in_a_ring(units)
	GivesWay.take(units)
	assert_eq([units[0]._gives_way_to, units[1]._gives_way_to], [units[1].uid, -1], "the smaller goes")
	var men: int = units[0].soldiers
	units[0].soldiers = 1
	GivesWay.take(units)
	assert_eq([units[0]._gives_way_to, units[1]._gives_way_to], [units[1].uid, -1], "once settled, whoever loses men")
	units[0].soldiers = men
	units[0]._gives_way_to = -1
	units[0].soldiers = units[1].soldiers
	GivesWay.take(units)
	assert_eq([units[0]._gives_way_to, units[1]._gives_way_to], [-1, units[0].uid], "the first drawn up")


func test_one_who_has_come_over_a_ford_goes_before_a_smaller_block_yet_to_go() -> void:
	var units: Array[Unit] = await _start([
			{"team": 0, "type": "Infantry", "x": 620, "y": 680, "count": 48, "facing": [0, 1]},
			{"team": 0, "type": "Infantry", "x": 620, "y": 800, "count": 32, "facing": [0, -1]}],
			[{"rect": [0, 300, 1100, 200], "flow": "x", "depth_m": 1.9, "bank_rise_m": 0.2, "bank_run_m": 0.5,
			"shelf_m": 4.3, "fords": [{"from": 560, "to": 680, "depth_m": 0.7}]}])
	_held_in_a_ring(units)
	units[0].move_target = Vector2(620, 880)
	units[1].move_target = Vector2(620, 100)
	assert_true(FordTurn.has_come_over(units[0], units[1]), "he comes from the ford the other makes for")
	assert_false(FordTurn.has_come_over(units[1], units[0]), "who has yet to go over")
	GivesWay.take(units)
	assert_eq([units[0]._gives_way_to, units[1]._gives_way_to], [-1, units[0].uid], "so the other stands")
	units[0]._gives_way_to = -1
	units[1]._gives_way_to = -1
	units[1].move_target = Vector2(620, 560)
	assert_false(FordTurn.has_come_over(units[0], units[1]), "not before one bound for this bank")
	GivesWay.take(units)
	assert_eq([units[0]._gives_way_to, units[1]._gives_way_to], [units[1].uid, -1], "there the smaller goes")


## Two blocks of 40: the first has come over the ford and makes off to one side, the second is about to go over, its men
## at `turned` to the front of its block, and has just come to where it waits for the first.
func _one_over_and_one_to_go(turned: float) -> Array[Unit]:
	var units: Array[Unit] = await _start([
			{"team": 0, "type": "Infantry", "x": 540, "y": 640, "count": 40, "facing": [0, 1]},
			{"team": 0, "type": "Infantry", "x": 620, "y": 900, "count": 40, "facing": [0, -1]}],
			[{"rect": [0, 300, 1100, 200], "flow": "x", "depth_m": 1.9, "bank_rise_m": 0.2, "bank_run_m": 0.5,
			"shelf_m": 4.3, "fords": [{"from": 560, "to": 680, "depth_m": 0.7}]}])
	for u in units:
		u.has_move_target = true
	units[0].move_target = Vector2(100, 1100)
	units[1].move_target = Vector2(620, 100)
	units[1]._formation_angle = turned
	units[1].position.y += FordTurn._room(units[0], units[1]) + 1.0 - FordTurn._off(units[1], FordTurn.ahead(units[1]))
	return units


func test_a_block_by_a_ford_waits_till_one_who_came_over_is_off_its_way_and_one_farther_off_does_not() -> void:
	var units: Array[Unit] = await _one_over_and_one_to_go(0.0)
	assert_gt(units[1].position.distance_to(units[0].position), FordTurn._reach(units[0]) + FordTurn._reach(units[1]),
			"sanity check: they are not about to touch")
	assert_eq(FordTurn.waits_for(units[1], units[1].move_target), units[0], "it stands while he is on its way")
	var was: float = units[0].position.x
	var beside: float = NarrowWay.extents(units[1], 0).x + 2.0 * units[0].soldier_body_radius() + 1.0
	units[0].position.x = units[1].position.x - beside - FordTurn._half(units[0]).x
	assert_lt(FordTurn._half(units[0]).x + 1.0, FordTurn._reach(units[0]),
			"sanity check: his corners would reach the way if he turned")
	assert_null(FordTurn.waits_for(units[1], units[1].move_target), "and goes once his men, as they stand, are off it")
	units[0].position.x = was
	units[1].position.y += 2.0 * FordTurn._reach(units[1])
	assert_null(FordTurn.waits_for(units[1], units[1].move_target), "from farther off it comes on meanwhile")


func test_a_block_that_stands_turned_waits_at_a_ford_by_the_width_it_goes_at() -> void:
	var units: Array[Unit] = await _one_over_and_one_to_go(PI * 0.5)
	var half: Vector2 = NarrowWay.extents(units[1], 0)
	var gap: float = 2.0 * units[0].soldier_body_radius() + 1.0
	assert_gt(half.x, half.y + 2.0 * gap, "sanity check: it goes narrower than it stood")
	assert_eq(FordTurn.waits_for(units[1], units[1].move_target), units[0], "it stands while he is on its way")
	units[0].position.x = units[1].position.x - half.y - gap - FordTurn._half(units[0]).x
	assert_null(FordTurn.waits_for(units[1], units[1].move_target), "and goes once he is off the ground it turned to")


func test_of_three_in_a_ring_only_the_one_before_the_first_to_go_stands() -> void:
	var units: Array[Unit] = await _start(TWO + [
			{"team": 0, "type": "Infantry", "x": 900, "y": 700, "count": 60, "facing": [-1, 0]}])
	_held_in_a_ring(units)
	GivesWay.take(units)
	assert_eq(units.map(func(u: Unit) -> int: return u._gives_way_to), [-1, -1, units[1].uid])


func test_who_is_not_held_up_in_turn_gives_way_to_nobody() -> void:
	var units: Array[Unit] = await _start(TWO)
	for undo: Callable in [
			func() -> void: units[1]._held_up_by = -1,
			func() -> void: units[1].has_move_target = false,
			func() -> void: units[1].state = Unit.State.FIGHTING,
			func() -> void: units[1].state = Unit.State.ROUTING]:
		units[1].state = Unit.State.MOVING
		_held_in_a_ring(units)
		undo.call()
		GivesWay.take(units)
		assert_eq([units[0]._gives_way_to, units[1]._gives_way_to], [-1, -1])


func test_he_stands_until_the_other_has_gone_by_or_marches_no_more() -> void:
	var units: Array[Unit] = await _start(TWO)
	_held_in_a_ring(units)
	GivesWay.take(units)
	var half: Vector2 = units[0]._formation_local_half_extents()
	assert_eq(KeepBehind.pace(units[0], units[0].move_target, half, 50.0), 0.0, "he stands")
	assert_eq(units[0]._held_up_by, units[1].uid, "for the other")
	assert_false(MarchingOff.about_to(units[0], units), "and his ground is ground to go round")
	units[1]._held_up_by = -1
	GivesWay.take(units)
	assert_eq(units[0]._gives_way_to, units[1].uid, "while the other comes on")
	var before: Vector2 = units[1].position
	units[1].position = units[0].position + Vector2(60, -60)
	GivesWay.take(units)
	assert_eq(units[0]._gives_way_to, -1, "until it has gone by")
	units[1].position = before
	units[0]._gives_way_to = units[1].uid
	units[1].has_move_target = false
	GivesWay.take(units)
	assert_eq(units[0]._gives_way_to, -1, "or has ended its march")


func test_whom_he_gives_way_to_is_kept_in_a_snapshot() -> void:
	var units: Array[Unit] = await _start(TWO)
	units[0]._gives_way_to = units[1].uid
	var kept: Dictionary = units[0].to_snapshot_dict()
	units[0]._gives_way_to = -1
	units[0].apply_snapshot_dict(kept)
	assert_eq(units[0]._gives_way_to, units[1].uid)
