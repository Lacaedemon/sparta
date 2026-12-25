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
	units[0].wheel_held_lag = INF   # however long he holds them
	_battle.enqueue_wheel([0], -1)
	var run: Array = await _wheel_out(units[0], units[1], 500)
	assert_gt(run[0], 30, "precondition: it wheeled")
	assert_lt(run[1], 0.5, "no man in another's body")


## The leader does not swing on without the men a friend has stopped.
func test_a_wheel_ends_where_a_friend_holds_its_men() -> void:
	var units: Array[Unit] = await _stand([["Infantry", 800, 500, 60, 10], ["Infantry", 830, 640, 60, 10]])
	var u: Unit = units[0]
	_battle.enqueue_wheel([0], -1)
	await _wheel_out(u, units[1], 500)
	assert_false(u.is_wheeling())
	assert_between(rad_to_deg(Vector2.DOWN.angle_to(u.facing)), -80.0, -20.0, "part of the way round")
	for _t in range(900):
		await get_tree().physics_frame
	var places: PackedVector2Array = u.soldier_world_slots(u._sim_soldier_pos.size())
	var off: float = 0.0
	for i in range(places.size()):
		off = maxf(off, places[i].distance_to(u._sim_soldier_pos[i]))
	assert_lt(off, u.file_pitch_wu(), "every man in his place")


## Told to wheel whatever stands there, as when a friend comes up after the wheel began.
func test_horses_carried_on_a_wheel_stop_against_a_friend() -> void:
	var units: Array[Unit] = await _stand([["Cavalry", 800, 500, 24, 8], ["Infantry", 860, 680, 60, 10]])
	var u: Unit = units[0]
	var order := Order.new_move(Vector2(1400, 700))
	u.set_current_order(order)
	assert_true(u.begin_moving_wheel(order, -1, UnitManeuver.moving_wheel_turn_angle(u.facing,
			order.target_pos - u.position)))
	u.wheel_held_lag = INF   # however long he holds them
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


## Its march brings a rider of its flank up against the corner of the foot, who stand too close for him
## to ride between: he goes along them and round, and the troop is not left waiting for him.
func test_a_rider_brought_up_against_a_friends_corner_gets_round_it() -> void:
	var units: Array[Unit] = await _stand([["Cavalry", 801, 500, 24, 8], ["Infantry", 860, 680, 60, 10]])
	var u: Unit = units[0]
	_battle.enqueue_order([0], Vector2(1400, 700), -1)
	var longest: int = 0   # the longest any rider stood still while he was well off his place
	var still := PackedInt32Array()
	still.resize(24)
	for _t in range(1500):
		await get_tree().physics_frame
		if u.current_order == null:
			break
		var places: PackedVector2Array = u.soldier_world_slots(24)
		for i in range(24):
			var held: bool = u._sim_body_vel[i].length() < 5.0 \
					and places[i].distance_to(u._sim_soldier_pos[i]) > 2.0 * u.file_pitch_wu()
			still[i] = still[i] + 1 if held else 0
			longest = maxi(longest, still[i])
	assert_null(u.current_order, "its march ends")
	assert_lt(longest, 400, "nobody is left standing against the foot")


## A friend it touches already does not let it wheel on into him.
func test_a_troop_touching_a_friend_does_not_wheel_farther_onto_his_ground() -> void:
	var units: Array[Unit] = await _stand([["Cavalry", 800, 500, 24, 8], ["Infantry", 860, 680, 60, 10]])
	var u: Unit = units[0]
	var half: Vector2 = u._formation_local_half_extents() + Vector2.ONE * u.soldier_body_radius()
	var f: Unit = units[1]
	f._ground_box = f._ground_box.grow_side(SIDE_TOP if f._grid_angle_at_step == 0.0 else SIDE_BOTTOM,
			180.0 - half.y - f._ground_box.size.y * 0.5 + 3.0)
	var held := PathField.new(Rect2())
	held.block_rect(f._ground_box)
	var turned: float = -f._grid_angle_at_step
	assert_gt(held.footprint_overlap_area(u.position.rotated(turned),
			Vector2.from_angle(u.soldier_block_world_angle() + turned), half), 1.0, "precondition: they touch")
	assert_false(u.moving_wheel_suits(Vector2(1400, 700)))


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
