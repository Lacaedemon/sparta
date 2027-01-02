extends GutTest
## A unit ordered to form up on a wider front (WidensAtMark) takes it where it stands if the ground beside
## it is free, and else at its mark.

const SEED := 256101
const PAIR: Array = [
	{"team": 0, "type": "Infantry", "x": 520, "y": 260, "count": 56, "facing": [0, 1]},
	{"team": 0, "type": "Infantry", "x": 790, "y": 260, "count": 56, "facing": [0, 1]}]
const FILES := 18

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


func _start(scenario: Array, terrain: Array = []) -> Array[Unit]:
	Replay.forced_seed = SEED
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.terrain = terrain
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


func _form_up(u: Unit, mark: Vector2, files: int) -> void:
	_battle.enqueue_form_up([u.uid], mark, PI * 0.5, files)


func test_two_side_by_side_both_march_off_and_stand_on_their_new_fronts() -> void:
	var units: Array[Unit] = await _start(PAIR)
	_form_up(units[0], Vector2(480, 640), FILES)
	_form_up(units[1], Vector2(830, 640), FILES)
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_eq(UnitFormation.frontage(units[0]), FILES, "the first has the room, and widens at once")
	assert_lt(UnitFormation.frontage(units[1]), FILES, "the second has the first beside it, and does not")
	var off := PackedInt32Array([-1, -1])
	for t in range(2400):
		await get_tree().physics_frame
		for i in range(2):
			if off[i] < 0 and units[i].position.y > 270.0:
				off[i] = t
		if units[0].current_order == null and units[1].current_order == null:
			break
	for i in range(2):
		assert_between(off[i], 0, 600, "block %d marches off within ten seconds" % i)
		assert_lt(units[i].position.distance_to(Vector2(480 + 350 * i, 640)), 12.0, "block %d is at its mark" % i)
		assert_eq(UnitFormation.frontage(units[i]), FILES, "block %d has the front it was ordered" % i)
	assert_true(WidensAtMark.forming(units[1]), "its men walk to their places on it")
	assert_true(OnHisWay.straight_in(units[1]), "and straight to them")
	var took: int = 0
	while WidensAtMark.forming(units[1]) and took < 400:
		await get_tree().physics_frame
		took += 1
	assert_lt(took, 400, "they all stand there within seven seconds")
	assert_eq(units[1].front_at_mark, 0, "and that front is the block's own now")
	units[1].front_at_mark = FILES
	units[1].set_frontage(FILES - 4)
	assert_eq(units[1].front_at_mark, 0, "a later front is not the one it took at its mark")
	units[1].set_frontage(FILES)
	assert_false(WidensAtMark.forming(units[1]), "nor is that one, given again")


func test_rock_beside_the_block_bars_the_wider_front() -> void:
	var rock := {"kind": "block", "type": "hill", "rect": Rect2(620, 160, 120, 200)}
	var units: Array[Unit] = await _start([PAIR[0]], [rock])
	assert_false(WidensAtMark.has_room(units[0], FILES, Vector2.DOWN), "the hill is on that ground")
	assert_true(WidensAtMark.has_room(units[0], UnitFormation.frontage(units[0]), Vector2.DOWN),
			"it has the room it stands in")


func test_a_narrower_front_is_taken_at_once_and_a_later_order_replaces_the_wait() -> void:
	var units: Array[Unit] = await _start(PAIR)
	units[1].front_at_mark = FILES
	WidensAtMark.order(units[1], 5, Vector2.DOWN)
	assert_eq(UnitFormation.frontage(units[1]), 5, "narrower needs no more ground")
	assert_eq(units[1].front_at_mark, 0, "and the front it was to take is forgotten")
