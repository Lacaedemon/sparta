extends GutTest
## A line ordered off together on a slant keeps its front (LineFront) where its blocks would each wheel
## into the next, and only there.

const FRONT := Vector2(0, 1)
const SLANT := Vector2(130, 330)   # farther than a block of 60 measures from corner to corner

var _battle: Node2D


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.queue_free()
	_battle = null
	await get_tree().physics_frame


## Two blocks of swordsmen side by side, their middles `apart` wu from each other: 60 men, and `second`.
func _pair(apart: float, second: int = 60) -> Array[Unit]:
	Replay.forced_seed = 4021
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.field = Rect2(0, 0, 1800, 1400)
	_battle.terrain = []
	_battle.scenario = [[400.0, 60], [400.0 + apart, second]].map(func(b: Array) -> Dictionary:
		return {"team": 0, "type": "Infantry", "x": b[0], "y": 300, "count": b[1], "facing": [0, 1]})
	add_child(_battle)
	for _i in range(4):
		await get_tree().physics_frame
	var out: Array[Unit] = [_battle._unit_by_uid(0), _battle._unit_by_uid(1)]
	return out


func _kept(units: Array[Unit], shift: Vector2) -> bool:
	var centre: Vector2 = _battle._centroid_of_uids([0, 1])
	return LineFront.is_kept(units, centre, centre + shift)


func test_a_line_keeps_its_front_only_where_its_blocks_would_wheel_into_each_other() -> void:
	var units: Array[Unit] = await _pair(186.0)
	assert_true(_kept(units, SLANT), "side by side, on a slant")
	assert_true(_kept(units, Vector2(-SLANT.x, SLANT.y)), "and on the other slant")
	assert_false(_kept(units, Vector2(0, 330)), "straight ahead none of them wheels")
	assert_false(_kept(units, Vector2(330, 200)), "so far to the side is no slant: they turn to it")
	assert_false(_kept([units[0]] as Array[Unit], SLANT), "one block by itself has no line to keep")


func test_blocks_with_room_to_wheel_go_each_by_its_own_front() -> void:
	var units: Array[Unit] = await _pair(400.0)
	assert_false(_kept(units, SLANT), "they have room")
	_battle.enqueue_order([0, 1], _battle._centroid_of_uids([0, 1]) + SLANT, -1)
	for u in units:
		assert_eq(u.current_order.line_front, Vector2.ZERO, "unit %d is told nothing of a front" % u.uid)


func test_a_small_block_keeps_the_front_of_a_large_one_that_goes_as_it_stands() -> void:
	var units: Array[Unit] = await _pair(400.0, 16)
	var short := Vector2(50, 100)
	assert_true(LineFront.goes_as_it_stands(units[0], short) and not LineFront.goes_as_it_stands(units[1], short), "only the large one's is short")
	assert_true(_kept(units, short), "so the word is for both")
	assert_false(_kept(units, short * 0.2), "short for both: each goes as it stands, with no word given")
	await _march(units, short)


func test_the_line_arrives_on_the_front_it_set_off_on() -> void:
	await _march(await _pair(186.0), SLANT)


## Has `units` sent off together by `shift`, and checks that they arrive as they stood.
func _march(units: Array[Unit], shift: Vector2) -> void:
	const TICKS := 1500
	var stood: Array = units.map(func(u: Unit) -> Vector2: return u.position)
	_battle.enqueue_order([0, 1], _battle._centroid_of_uids([0, 1]) + shift, -1)
	for u in units:
		assert_eq(u.current_order.line_front, u.facing, "unit %d is told to keep its front" % u.uid)
	var worst := 0.0
	var took: int = TICKS
	for t in range(TICKS):
		await get_tree().physics_frame
		for u in units:
			worst = maxf(worst, absf(u.facing.angle_to(FRONT)))
		if units.all(func(u: Unit) -> bool: return u.current_order == null):
			took = t
			break
	gut.p("took %d ticks, turned at most %.2f degrees" % [took, rad_to_deg(worst)])
	assert_lt(took, TICKS, "both arrive")
	assert_lt(rad_to_deg(worst), 1.0, "neither turns on the way")
	for i in units.size():
		assert_lt(units[i].position.distance_to(stood[i] + shift), 2.0 * units[i].soldier_body_radius(),
				"unit %d stands at its mark" % i)


func test_the_word_is_saved_with_the_order() -> void:
	var order := Order.new_move(Vector2(200, 400))
	assert_eq(Order.from_dict(order.to_dict()).line_front, Vector2.ZERO, "none by itself")
	order.line_front = FRONT
	assert_eq(Order.from_dict(order.to_dict()).line_front, FRONT, "kept as it was given")
