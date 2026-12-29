extends GutTest
## Blocks whose men keep on each other go over a ford in line with it, all their men with them, and of two between two
## rivers, each bound over the one behind the other, one goes round the other instead of each waiting for the other.

const FORD := {"from": 560, "to": 680, "depth_m": 0.7}

var _battle: Node = null


func after_each() -> void:
	if is_instance_valid(_battle):
		_battle.free()
	Replay.forced_seed = -1


## A battle on a field `deep` with a river 200 across from each of `rivers` on, over each of them the ford `ford`.
func _start(deep: float, rivers: Array, ford: Dictionary, specs: Array) -> Array[Unit]:
	Replay.forced_seed = 77
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.all_teams_control = true   # nobody but the test gives orders
	_battle.field = Rect2(0, 0, 1100, deep)
	_battle.terrain = []
	_battle.rivers.assign(RiverMap.parse(rivers.map(func(y: float) -> Dictionary:
			return {"rect": [0, y, 1100, 200], "flow": "x", "depth_m": 1.9, "bank_rise_m": 0.2, "bank_run_m": 0.5,
					"shelf_m": 4.3, "fords": [ford]}))["rivers"])
	_battle.scenario = specs
	add_child(_battle)
	for _i in range(5):
		await get_tree().physics_frame
	var out: Array[Unit] = []
	for child in _battle._units.get_children():
		if child is Unit:
			out.append(child)
	out.sort_custom(func(a: Unit, b: Unit) -> bool: return a.uid < b.uid)
	return out


func _foot(at: Vector2, faces: int) -> Dictionary:
	return {"team": 0, "type": "Infantry", "x": at.x, "y": at.y, "count": 40, "facing": [0, faces]}


## March `units` to `marks` till the first `of` them stand there, their last men out of the water and up with their
## leaders, for `most` ticks at most: how many of the first
## unit's men were ever among the second's.
func _march(units: Array[Unit], marks: Array, of: int, most: int) -> int:
	for i in range(units.size()):
		_battle.enqueue_order([units[i].uid], marks[i], -1)
	var mixed: int = 0
	for t in range(most):
		await get_tree().physics_frame
		if units.size() > 1 and t % 20 == 0:
			var ground: PackedVector2Array = Geometry2D.convex_hull(units[1]._sim_soldier_pos)
			mixed = maxi(mixed, Array(units[0]._sim_soldier_pos).filter(func(p: Vector2) -> bool:
					return Geometry2D.is_point_in_polygon(p, ground)).size())
		if t > 120 and range(of).all(func(i: int) -> bool:
				return not units[i].has_move_target and units[i].position.distance_to(marks[i]) < 10.0):
			break
	return mixed


## Whether every man of `u` is over the river, and it stands on its `mark`.
func _all_over(u: Unit, mark: Vector2) -> bool:
	return Array(u._sim_soldier_pos).all(func(p: Vector2) -> bool: return p.y > 500.0) and u.position.distance_to(mark) < 10.0


func test_a_block_that_falls_back_to_a_column_leaves_nobody_in_the_ford() -> void:
	var units: Array[Unit] = await _start(900.0, [300.0], FORD, [_foot(Vector2(520, 120), 1)])
	await _march(units, [Vector2(400, 820)], 1, 6000)
	assert_true(_all_over(units[0], Vector2(400, 820)), "its men all come over with it")


func test_a_block_with_no_room_to_wheel_at_the_ford_gets_in_line_with_it_first() -> void:
	# It would stand across the ford, its long side against the deep on both sides, and another waits for it for good.
	var units: Array[Unit] = await _start(900.0, [300.0], FORD, [_foot(Vector2(760, 120), 1), _foot(Vector2(620, 760), -1)])
	await _march(units, [Vector2(860, 820), Vector2(400, 100)], 1, 7000)
	assert_true(_all_over(units[0], Vector2(860, 820)), "its men all come over with it")


func test_no_turn_is_laid_off_the_field() -> void:
	# The room to turn before the ford runs out near the field's edge.
	var units: Array[Unit] = await _start(900.0, [330.0], {"from": 640, "to": 762, "depth_m": 0.6}, [_foot(Vector2(612, 140), 1)])
	_battle.enqueue_order([units[0].uid], Vector2(470, 846), -1)
	var laid: Dictionary = {}
	for _t in range(900):
		await get_tree().physics_frame
		for p: Vector2 in units[0].guide_way:
			laid[p] = units[0].field_bounds.has_point(p)
	assert_gt(laid.size(), 1, "it goes by a turn")
	assert_eq(laid.keys().filter(func(p: Vector2) -> bool: return not laid[p]), [], "every turn is on the field")


func test_two_between_two_rivers_do_not_wait_for_each_other_for_good() -> void:
	var units: Array[Unit] = await _start(1400.0, [100.0, 1000.0], {"from": 460, "to": 640, "depth_m": 0.7},
			[_foot(Vector2(550, 480), 1), _foot(Vector2(550, 820), -1)])
	var marks: Array = [Vector2(550, 1330), Vector2(550, 50)]
	assert_eq(await _march(units, marks, 2, 6000), 0, "one goes round the other, not through it")
	for i in range(2):
		assert_lt(units[i].position.distance_to(marks[i]), 10.0, "block %d is over its river" % i)
