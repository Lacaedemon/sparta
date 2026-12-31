extends GutTest
## A unit held in reserve follows one of the units in line (FollowsInReserve): behind it, as far to its
## side as it stood, by its officer's own eyes.

const BEHIND := 140.0

var _battle: Node = null


func after_each() -> void:
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	Replay.forced_seed = -1


func _unit(uid: int, pos: Vector2, facing: Vector2 = Vector2.UP, horse: bool = false) -> Unit:
	var u := Unit.new()
	add_child_autofree(u)
	u.uid = uid
	u.position = pos
	u.facing = facing
	u.team = 1
	u.is_cavalry = horse
	u.soldiers = 20
	return u


## Where `u`, in reserve behind `line`, is to stand as `f` told it.
func _place(f: FollowsInReserve, u: Unit, line: Array) -> Vector2:
	var word: Dictionary = f.directives([u], line, BEHIND)[u.uid]
	var seen: Dictionary = FollowsInReserve.as_seen(u, word, line + [u])
	assert_eq(seen["type"], Subcommander.DIRECTIVE_HOLD_LINE)
	return Vector2(seen["x"], seen["y"])


func test_it_stands_behind_the_nearest_and_as_far_aside_as_it_was() -> void:
	var line: Array = [_unit(1, Vector2(500, 500)), _unit(2, Vector2(900, 500))]
	var u := _unit(3, Vector2(860, 700))
	var f := FollowsInReserve.new()
	assert_lt(_place(f, u, line).distance_to(Vector2(860, 640)), 0.01)
	assert_eq(f.told[3]["ward_uid"], 2)


func test_it_goes_where_he_goes_and_does_not_swing_round_as_he_turns() -> void:
	var line: Array = [_unit(1, Vector2(500, 500))]
	var u := _unit(3, Vector2(560, 700))
	var f := FollowsInReserve.new()
	_place(f, u, line)
	var word: Dictionary = f.told[3].duplicate()
	line[0].position = Vector2(530, 300)
	line[0].facing = Vector2.RIGHT
	assert_lt(_place(f, u, line).distance_to(Vector2(590, 440)), 0.01)
	assert_eq(f.told[3], word, "and nobody had to send him word of it")


func test_when_the_one_it_follows_is_gone_it_stands_till_told_of_another() -> void:
	var line: Array = [_unit(1, Vector2(500, 500)), _unit(2, Vector2(900, 460))]
	var u := _unit(3, Vector2(900, 700))
	var f := FollowsInReserve.new()
	_place(f, u, line)
	line[1].state = Unit.State.ROUTING
	line[0].facing = Vector2.LEFT
	var seen: Dictionary = FollowsInReserve.as_seen(u, f.told[3], line + [u])
	assert_eq(Vector2(seen["x"], seen["y"]), u.position, "he stands where he is")
	assert_lt(_place(f, u, line).distance_to(Vector2(900, 640)), 0.01,
			"then behind the other, by the way the line faced when he was first told")
	assert_eq(f.told[3]["ward_uid"], 1)


func test_with_no_line_left_it_holds_its_ground() -> void:
	var u := _unit(3, Vector2(900, 700))
	assert_eq(_place(FollowsInReserve.new(), u, []), u.position)


func test_foot_follow_foot_while_there_is_any_and_horse_whoever_is_nearest() -> void:
	var line: Array = [_unit(1, Vector2(500, 500)), _unit(2, Vector2(900, 500), Vector2.UP, true)]
	var foot := _unit(3, Vector2(900, 700))
	var horse := _unit(4, Vector2(910, 700), Vector2.UP, true)
	var f := FollowsInReserve.new()
	f.directives([foot, horse], line, BEHIND)
	assert_eq(f.told[3]["ward_uid"], 1)
	assert_eq(f.told[4]["ward_uid"], 2)
	line[0].state = Unit.State.DEAD
	f.directives([foot], line, BEHIND)
	assert_eq(f.told[3]["ward_uid"], 2, "with no foot left he follows the horse")


func test_blocks_too_deep_for_the_distance_keep_room_between_them() -> void:
	var line: Array = [_unit(1, Vector2(500, 500))]
	var u := _unit(3, Vector2(500, 900))
	line[0].soldiers = 400
	line[0].set_frontage(10)
	var deep: float = line[0].tier_half_extents().y + u.tier_half_extents().y
	assert_gt(deep, BEHIND, "setup")
	assert_almost_eq(_place(FollowsInReserve.new(), u, line).y, 500.0 + deep + FollowsInReserve.ROOM, 0.01)
	assert_almost_eq(FollowsInReserve.ROOM, 20.0, 0.0001, "a metre")


func test_other_directives_are_left_as_they_are() -> void:
	var u := _unit(3, Vector2(900, 700))
	assert_eq(FollowsInReserve.as_seen(u, {}, [u]), {})
	var hold := {"type": Subcommander.DIRECTIVE_HOLD_LINE, "x": 1.0, "y": 2.0}
	assert_eq(FollowsInReserve.as_seen(u, hold, [u]), hold)


# --- in a battle ---------------------------------------------------------------------------------

## Two of the enemy's blocks in line (1 and 2), one held back behind the second (3), and the player's
## one block (0) far up the field, with orders carried `by` trumpet, rider or at once.
func _start(by: String) -> void:
	Replay.forced_seed = 4242
	_battle = load("res://scenes/Battle.tscn").instantiate()
	var map: Dictionary = BattleMap.parse(
			{"field": [1800, 2400], "terrain": [], "orders": {"carried_by": by}})
	assert_false(map.has("error"), str(map.get("error", "")))
	_battle.field = map["field"]
	_battle.terrain = map["terrain"]
	_battle.order_carriage = map["orders"]
	_battle.ai_doctrine = "cautious"
	_battle.scenario = [{"team": 0, "type": "Spearmen", "x": 700, "y": 300, "count": 60},
			{"team": 1, "type": "Infantry", "x": 600, "y": 1700, "count": 60},
			{"team": 1, "type": "Infantry", "x": 800, "y": 1700, "count": 60},
			{"team": 1, "type": "Infantry", "x": 800, "y": 1860, "count": 60}]
	add_child(_battle)
	await get_tree().physics_frame


func test_with_orders_by_trumpet_it_keeps_up_with_the_line() -> void:
	await _start("trumpet")
	while _battle.current_tick() < 900:
		await get_tree().physics_frame
	var lead: Unit = _battle.unit_by_uid(2)
	var u: Unit = _battle.unit_by_uid(3)
	assert_eq(int(_battle._in_reserve.told[3]["ward_uid"]), 2)
	assert_lt(lead.position.y, 1500.0, "setup: the line has gone on")
	assert_lt(u.position.distance_to(lead.position), 220.0,
			"near enough to answer a call for relief (UnitLeader.RELIEF_CALL_RANGE)")
	var kept: Dictionary = _battle.capture_snapshot()["in_reserve"]
	assert_eq(kept, _battle._in_reserve.told, "a snapshot keeps whom he follows")


func test_he_goes_on_after_his_man_with_no_new_order() -> void:
	await _start("at_once")
	while _battle.current_tick() < 400:
		await get_tree().physics_frame
	var u: Unit = _battle.unit_by_uid(3)
	var order: Order = u.current_order
	assert_eq(order.type, Order.Type.MOVE)
	var on: Vector2 = u.position + u.facing * 200.0
	assert_true(FollowsInReserve.goes_on(u, on))
	assert_eq(u.current_order, order)
	assert_lt(u.requested_move_target.distance_to(on), 0.01)
	assert_false(FollowsInReserve.goes_on(u, u.position - u.facing * 200.0), "to turn about he needs an order")
	u.has_move_target = false
	assert_false(FollowsInReserve.goes_on(u, on), "and to set off")


func test_a_rear_line_keeps_the_distance_it_stood_at() -> void:
	var line: Array = [_unit(1, Vector2(500, 500))]
	var u := _unit(3, Vector2(500, 1100))
	u.line_index = 1
	var f := FollowsInReserve.new()
	assert_lt(_place(f, u, line).distance_to(Vector2(500, 1100)), 0.01)
	line[0].position = Vector2(500, 300)
	assert_lt(_place(f, u, line).distance_to(Vector2(500, 900)), 0.01, "it goes on as the line in front does")
	line[0].line_index = 1
	assert_lt(_place(FollowsInReserve.new(), u, line).distance_to(Vector2(500, 440)), 0.01,
			"one of the same line closes up as any reserve does")


func test_a_rear_line_does_not_follow_the_archers_while_there_are_others() -> void:
	var archers := _unit(1, Vector2(500, 500))
	archers.is_ranged = true
	var foot := _unit(2, Vector2(900, 500))
	var u := _unit(3, Vector2(500, 1100))
	u.line_index = 1
	var f := FollowsInReserve.new()
	_place(f, u, [archers, foot])
	assert_eq(f.told[3]["ward_uid"], 2)
	f = FollowsInReserve.new()
	_place(f, u, [archers])
	assert_eq(f.told[3]["ward_uid"], 1, "the archers, when there is nobody else")
