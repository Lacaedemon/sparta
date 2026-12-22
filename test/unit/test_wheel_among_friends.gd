extends GutTest
## A wheel among friends (Unit._wheel_from, ClearToWheel): men carried on the arc stop against a friend's
## bodies, and a troop does not begin a wheel over ground a friend stands on.

var _battle: Node2D


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.queue_free()
	_battle = null
	await get_tree().physics_frame


## Friendly blocks, each [type, x, y, count, frontage], on a bare field.
func _stand(blocks: Array) -> Array[Unit]:
	Replay.forced_seed = 2141
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.scenario = blocks.map(func(b: Array) -> Dictionary:
		return {"team": 0, "type": b[0], "x": b[1], "y": b[2], "count": b[3], "frontage": b[4], "facing": [0, 1]})
	_battle.field = Rect2(0, 0, 1800, 1300)
	_battle.terrain = []
	add_child(_battle)
	for _i in range(8):
		await get_tree().physics_frame
	var out: Array[Unit] = []
	for uid in range(blocks.size()):
		out.append(_battle._unit_by_uid(uid))
	return out


## How deep a man of `a` stands in one of `b`, at the deepest.
func _deepest(a: Unit, b: Unit) -> float:
	var touch: float = a.soldier_body_radius() + b.soldier_body_radius()
	var out: float = 0.0
	for p in a._sim_soldier_pos:
		for q in b._sim_soldier_pos:
			out = maxf(out, touch - p.distance_to(q))
	return out


## Run while `u` wheels, at most `ticks`: [ticks it wheeled, how deep it came into `f` at the deepest].
func _wheel_out(u: Unit, f: Unit, ticks: int) -> Array:
	var deepest: float = 0.0
	var wheeled: int = 0
	for _t in range(ticks):
		await get_tree().physics_frame
		wheeled += int(u.is_wheeling())
		deepest = maxf(deepest, _deepest(u, f))
		if wheeled > 0 and not u.is_wheeling():
			break
	return [wheeled, deepest]


func test_foot_that_wheel_into_a_friend_stop_against_him() -> void:
	var units: Array[Unit] = await _stand([["Infantry", 800, 500, 60, 10], ["Infantry", 830, 640, 60, 10]])
	_battle.enqueue_wheel([0], -1)
	var run: Array = await _wheel_out(units[0], units[1], 500)
	assert_gt(run[0], 30, "precondition: it wheeled")
	assert_lt(run[1], 0.5, "no man in another's body")


## Told to wheel whatever stands there, as when a friend comes up after the wheel began.
func test_horses_carried_on_a_wheel_stop_against_a_friend() -> void:
	var units: Array[Unit] = await _stand([["Cavalry", 800, 500, 24, 8], ["Infantry", 860, 680, 60, 10]])
	var u: Unit = units[0]
	var order := Order.new_move(Vector2(1400, 700))
	u.set_current_order(order)
	assert_true(u.begin_moving_wheel(order, -1, UnitManeuver.moving_wheel_turn_angle(u.facing,
			order.target_pos - u.position)))
	var run: Array = await _wheel_out(u, units[1], 400)
	assert_gt(run[0], 30, "precondition: it wheeled")
	assert_lt(run[1], 0.5, "no horse in another's body")


func test_a_troop_does_not_wheel_over_a_friends_ground() -> void:
	var units: Array[Unit] = await _stand([["Cavalry", 800, 500, 24, 8], ["Infantry", 860, 680, 60, 10]])
	var u: Unit = units[0]
	assert_false(u.moving_wheel_suits(Vector2(1400, 700)), "the foot stand in the swing")
	_battle.enqueue_order([0], Vector2(1400, 700), -1)
	for _t in range(1700):
		await get_tree().physics_frame
		if u.current_order == null:
			break
	assert_null(u.current_order, "its march ends")
	assert_lt(u.position.distance_to(Vector2(1400, 700)), 6.0, "at its mark")


func test_a_troop_with_the_ground_clear_still_wheels() -> void:
	var units: Array[Unit] = await _stand([["Cavalry", 800, 500, 24, 8], ["Infantry", 300, 1100, 60, 10]])
	_battle.enqueue_order([0], Vector2(1400, 700), -1)
	var run: Array = await _wheel_out(units[0], units[1], 60)
	assert_gt(run[0], 5)


## Every man of a wheel with nobody near is carried as one block.
func test_a_free_wheel_keeps_its_ranks() -> void:
	var units: Array[Unit] = await _stand([["Infantry", 800, 500, 60, 10]])
	var u: Unit = units[0]
	var apart: float = u._sim_soldier_pos[0].distance_to(u._sim_soldier_pos[59])
	_battle.enqueue_wheel([0], -1)
	for _t in range(100):
		await get_tree().physics_frame
	assert_true(u.is_wheeling(), "precondition")
	assert_almost_eq(u._sim_soldier_pos[0].distance_to(u._sim_soldier_pos[59]), apart, 0.5)
	assert_true(u._pos_before_wheel.is_empty(), "used up by the step it was noted for")
