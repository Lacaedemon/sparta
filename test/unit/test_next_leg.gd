extends GutTest
## A queued way that goes back on itself (NextLeg): the block comes to a stand at the mark, turns about
## as it would for a fresh order to the rear, and marches back facing the way it goes.

const TICK := 1.0 / 60.0

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## A standing block facing down the field, with a march down it under way and a leg to `next` queued.
func _on_a_way(next: Vector2, horse: bool = false, men: int = 40) -> Unit:
	var u := Unit.new()
	u.is_cavalry = horse
	u.max_soldiers = men
	add_child_autofree(u)
	u.position = Vector2(1000, 1000)
	u.facing = Vector2.DOWN
	u.seed_sim_soldiers()
	u.set_current_order(Order.new_move(u.position))
	u.append_order(Order.new_move(next))
	u.move_target = u.position
	u.has_move_target = true
	return u


## Ends the leg `u` is on, so that the next is taken up.
func _come_to_the_next(u: Unit) -> void:
	u.has_move_target = false
	u.retire_current_order()


func test_foot_turn_about_for_a_leg_back() -> void:
	var u: Unit = _on_a_way(Vector2(1000, 500))
	assert_true(NextLeg.goes_back(u), "it must stop before it can go back")
	assert_true(NextLeg.needs_a_turn_about(u), "and the men must turn")
	_come_to_the_next(u)
	assert_true(u.is_order_turning(), "the men turn about first")
	assert_false(u.has_move_target, "the march waits for them")
	assert_eq(u.current_order.children.size(), 2, "the turn, then the march")
	assert_almost_eq(u.active_leaf().turn_target.angle_to(Vector2.UP), 0.0, 0.001, "to face the way back")


func test_a_leg_back_and_to_the_side_adds_a_wheel() -> void:
	var u: Unit = _on_a_way(Vector2(1400, 500))
	assert_true(UnitManeuver.is_wheel_turn(u.facing, Vector2(400, -500)), "precondition: well off the rear")
	_come_to_the_next(u)
	assert_true(u.is_order_turning(), "the men turn about first")
	assert_eq(u.current_order.children.size(), 3, "the turn, the wheel, then the march")


func test_a_thin_line_of_horse_wheels_round_on_the_move() -> void:
	var mark: Vector2 = Vector2(1000, 1000) + Vector2.DOWN.rotated(deg_to_rad(138.0)) * 4000.0
	var u: Unit = _on_a_way(mark, true, 12)
	u.set_frontage(12)
	assert_true(u.moving_wheel_suits(mark), "precondition: the wheel brings it nearer")
	_come_to_the_next(u)
	assert_true(u.active_leaf().is_moving_wheel, "they wheel as they ride")
	assert_false(u.has_move_target, "the march waits for the wheel")


func test_a_short_step_back_is_walked_facing_the_old_way() -> void:
	var u: Unit = _on_a_way(Vector2(1000, 970))
	assert_false(NextLeg.needs_a_turn_about(u), "a step back needs none")
	_come_to_the_next(u)
	assert_false(u.is_order_turning(), "nobody turns for so little")
	assert_true(u.has_move_target, "the march starts at once")
	assert_eq(u.ordered_facing, Vector2.DOWN, "it keeps its front")


func test_a_leg_onward_or_to_the_side_is_the_same_march() -> void:
	for next in [Vector2(1000, 1600), Vector2(1600, 1100), Vector2(500, 1000)]:
		var u: Unit = _on_a_way(next)
		assert_false(NextLeg.goes_back(u), "%s: it rolls through the mark" % next)
		_come_to_the_next(u)
		assert_false(u.is_order_turning(), "%s: no halt for a drill" % next)
		assert_true(u.has_move_target, "%s: it marches on" % next)


func test_a_spot_given_twice_counts_once() -> void:
	var u: Unit = _on_a_way(Vector2(1000, 1002))
	u.append_order(Order.new_move(Vector2(1000, 500)))
	assert_true(NextLeg.needs_a_turn_about(u), "the leg after the second click goes back")


func test_no_march_queued_goes_nowhere() -> void:
	var u: Unit = _on_a_way(Vector2(1000, 500))
	u.orders.resize(1)
	assert_false(NextLeg.goes_back(u), "nothing follows")


func test_an_attack_queued_next_is_no_leg_of_the_way() -> void:
	var u: Unit = _on_a_way(Vector2(1000, 500))
	u.orders.insert(1, Order.new_attack(7))
	assert_false(NextLeg.goes_back(u), "it rolls on to the mark, and the attack decides from there")


func test_a_block_in_a_fight_does_not_turn_its_back() -> void:
	var u: Unit = _on_a_way(Vector2(1000, 500))
	u.state = Unit.State.FIGHTING
	assert_false(NextLeg.turns_about(u, u.orders[1]), "its men fight on facing the foe")
	assert_false(u.is_order_turning(), "and nobody turns")


func test_a_block_told_which_way_to_face_does_not_turn_about() -> void:
	var u: Unit = _on_a_way(Vector2(1000, 500))
	u.ordered_facing = Vector2.DOWN
	assert_false(NextLeg.turns_about(u, u.orders[1]), "its front is ordered")


## Sends `men` of `type` 15 m to their rear and then 10 m back again, queued; the fastest the block
## goes backward, by its own front, in wu/s, and the unit.
func _there_and_back(type: String, men: int) -> Array:
	Replay.forced_seed = 181018
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.terrain = []
	_battle.field = Rect2(0, 0, 2000, 2000)
	_battle.scenario = [{"team": 0, "type": type, "x": 1000, "y": 900, "count": men, "facing": [0, -1]}]
	add_child(_battle)
	for _i in range(8):
		await get_tree().physics_frame
	var u: Unit = _battle._units.get_child(0)
	var from: Vector2 = u.position
	_battle.enqueue_order([u.uid], from + Vector2(0, 300), -1)
	await get_tree().physics_frame
	_battle.enqueue_order([u.uid], from + Vector2(0, 100), _battle.ORDER_APPEND_WAYPOINT)
	var backward := 0.0
	var before: Vector2 = u.position
	var turns_from := Vector2.INF
	var slid := 0.0
	for t in range(1800):
		await get_tree().physics_frame
		backward = maxf(backward, -(u.position - before).dot(u.facing) / TICK)
		before = u.position
		if not u.is_order_turning():
			turns_from = Vector2.INF
		elif not turns_from.is_finite():
			turns_from = u.position
		else:
			slid = maxf(slid, u.position.distance_to(turns_from))
		if t > 60 and u.current_order == null:
			break
	assert_null(u.current_order, "both legs are done")
	assert_lt(slid, 1.0, "it stands on the first mark before it turns about")
	assert_lt(u.position.distance_to(from + Vector2(0, 100)), 10.0, "it stands on the last mark")
	assert_almost_eq(u.facing.angle_to(Vector2.UP), 0.0, 0.05, "facing the way it came back")
	return [backward, u]


func test_horse_do_not_ride_backward_on_the_way_back() -> void:
	var out: Array = await _there_and_back("Cavalry", 42)
	gut.p("horse: backward at most %.1f wu/s" % out[0])
	assert_lt(out[0], 34.0, "never faster than their walk")


func test_foot_do_not_walk_backward_on_the_way_back() -> void:
	var out: Array = await _there_and_back("Infantry", 60)
	gut.p("foot: backward at most %.1f wu/s" % out[0])
	assert_lt(out[0], 26.0, "never faster than their walk")
