extends GutTest
## Of two friendly blocks dead ahead of each other the smaller goes round the larger, though they halt almost touching: it
## has no room to wheel there (WheelRoom), so it goes off by the flank, and no man of one comes among those of the other.
## The larger marches straight on once it has gone by.

const MARKS: Array[Vector2] = [Vector2(700, 1180), Vector2(700, 80)]

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## Two blocks of `men` dead ahead of each other, `apart` from middle to middle, the first to go down the field.
func _face_to_face(men: Array[int], apart: float) -> Array[Unit]:
	Replay.forced_seed = 2396
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.terrain = []
	_battle.scenario = [
			{"team": 0, "type": "Infantry", "x": 700, "y": 630.0 - apart * 0.5, "count": men[0], "facing": [0, 1]},
			{"team": 0, "type": "Infantry", "x": 700, "y": 630.0 + apart * 0.5, "count": men[1], "facing": [0, -1]}]
	add_child(_battle)
	for _i in range(6):
		await get_tree().physics_frame
	var out: Array[Unit] = []
	for child in _battle._units.get_children():
		if child is Unit:
			out.append(child)
	out.sort_custom(func(a: Unit, b: Unit) -> bool: return a.uid < b.uid)
	return out


## How many men of `a` stand inside the line round those of `b`.
func _among(a: Unit, b: Unit) -> int:
	var ground: PackedVector2Array = Geometry2D.convex_hull(b._sim_soldier_pos)
	return Array(a._sim_soldier_pos).filter(func(p: Vector2) -> bool: return Geometry2D.is_point_in_polygon(p, ground)).size()


func test_blocks_of_unequal_size_dead_ahead_of_each_other_pass_clear() -> void:
	for men: Array[int] in [[60, 30] as Array[int], [30, 60] as Array[int]]:
		var units: Array[Unit] = await _face_to_face(men, 340.0)
		for i in range(2):
			_battle.enqueue_order([units[i].uid], MARKS[i], -1)
		var mixed: int = 0
		var strayed: float = 0.0
		var larger: Unit = units[0] if men[0] > men[1] else units[1]
		for t in range(5000):
			await get_tree().physics_frame
			strayed = maxf(strayed, absf(larger.position.x - 700.0))
			if t % 20 == 0:
				mixed = maxi(mixed, _among(units[0], units[1]) + _among(units[1], units[0]))
			if units[0].current_order == null and units[1].current_order == null:
				break
		assert_eq(mixed, 0, "nobody of %s comes among the others" % [men])
		assert_lt(strayed, 10.0, "the larger of %s goes straight on, round nobody" % [men])
		for i in range(2):
			assert_lt(units[i].position.distance_to(MARKS[i]), 5.0, "block %d of %s is at its mark" % [i, men])
		await after_each()


func test_a_block_already_on_the_edge_of_a_friends_ground_does_not_wheel_farther_into_it() -> void:
	var units: Array[Unit] = await _face_to_face([60, 30], 220.0)
	var u: Unit = units[1]
	var box: KeepOffBox = GuideWay.ways(u).boxes[0]
	var edge: float = Array(box.corners()).map(func(p: Vector2) -> float: return p.y).max()
	var front: float = Array(WheelRoom._outline(u)).map(func(p: Vector2) -> float: return p.y).min()
	var to: float = edge - front - 4.0   # its front rank just onto that ground
	for i in range(u._sim_soldier_pos.size()):
		u._sim_soldier_pos[i].y += to
	u.position.y += to
	assert_true(box.overlaps(WheelRoom._outline(u)), "sanity check: it stands on the edge of it")
	assert_gt(box.shared_with(WheelRoom._outline(u)), 0.0)
	var round_it: Vector2 = Vector2(168, 3)   # to its first turn, from where it stands
	var hinge: int = SoldierKeepingGuide.leads_from(u, true)
	var turn: float = deg_to_rad(141.0)
	assert_false(WheelRoom.has(u, hinge, turn, u.position + round_it), "it has no room to wheel")
	assert_true(WheelRoom.has(u, hinge, 0.0, u.position + round_it), "standing there is no hindrance")
	u.position.y += 150.0
	for i in range(u._sim_soldier_pos.size()):
		u._sim_soldier_pos[i].y += 150.0
	assert_true(WheelRoom.has(u, hinge, turn, u.position + round_it), "farther back it has")
