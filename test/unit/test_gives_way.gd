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


func _start(scenario: Array) -> Array[Unit]:
	Replay.forced_seed = SEED
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.terrain = []
	_battle.scenario = scenario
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
	for _t in range(3000):
		await get_tree().physics_frame
		stood += int(units[0]._gives_way_to == units[1].uid and not FriendsGround.goes_on(units[0]))
		gone += int(units[1]._gives_way_to >= 0)
		if units[0].current_order == null and units[1].current_order == null:
			break
	assert_gt(stood, 60, "the larger block stands")
	assert_eq(gone, 0, "the smaller goes first")
	for i in range(2):
		assert_lt(units[i].position.distance_to(marks[i]), 5.0, "block %d is at its mark" % i)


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
