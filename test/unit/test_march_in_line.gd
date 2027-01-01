extends GutTest
## Units sent off together in line stay level with each other (MarchInLine).

const BattleScript = preload("res://scripts/Battle.gd")
const BOG := {"kind": "slow", "rect": [900, 320, 300, 500], "ground": "swampy_bog", "speed": 1.0}


func after_each() -> void:
	get_tree().paused = false   # a replay that has come to its end leaves it paused
	Replay.reset()
	Replay.forced_seed = -1


func _spec(x: float, type: String = "Infantry", y: float = 300.0) -> Dictionary:
	return {"team": 0, "type": type, "x": x, "y": y, "count": 24, "facing": [0, 1]}


func _battle(specs: Array, patches: Array = [BOG]) -> Node:
	var map: Dictionary = BattleMap.parse({"field": [1600, 1800], "terrain": patches})
	assert_false(map.has("error"), str(map.get("error", "")))
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.drill_mode = true
	battle.scenario = specs
	battle.field = map["field"]
	battle.terrain = map["terrain"]
	add_child_autofree(battle)
	return battle


func _ticks(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame


## Until the order has reached the men of every unit of `b` and they step off.
func _step_off(b: Node, uids: Array) -> void:
	for _i in range(300):
		await get_tree().physics_frame
		if uids.all(func(uid: int) -> bool: return b.unit_by_uid(uid).has_move_target \
				and b.unit_by_uid(uid)._current_speed > 1.0):
			return
	fail_test("they never stepped off")


func _march(b: Node, uids: Array, to: Vector2, in_line: bool = true, append: bool = false) -> void:
	b.enqueue_order(uids, to, BattleScript.ORDER_APPEND_WAYPOINT if append else -1,
			BattleScript.OrderMode.NORMAL, 0, -1, false, BattleScript.ReinforceAxis.NONE, false,
			uids if in_line else [])


## The most that the units of `b` come apart along the way, in metres, over `n` ticks.
func _most_apart(b: Node, uids: Array, n: int) -> float:
	var most: float = 0.0
	for _i in range(n):
		await get_tree().physics_frame
		var ys: Array = uids.map(func(uid: int) -> float: return b.unit_by_uid(uid).position.y)
		most = maxf(most, ys.max() - ys.min())
	return most / WorldScale.WU_PER_M


func test_the_line_waits_for_the_one_the_bog_holds_back() -> void:
	var apart: Dictionary = {}
	for in_line in [false, true]:
		var b: Node = _battle([_spec(500), _spec(770), _spec(1040)])
		await _ticks(2)
		_march(b, [0, 1, 2], Vector2(770, 1300), in_line)
		apart[in_line] = await _most_apart(b, [0, 1, 2], 1500)
		b.free()
	assert_gt(apart[false], 5.0, "each at its own pace, the bog pulls the line apart")
	assert_lt(apart[true], 3.5, "in line, its neighbours wait for it")


func test_the_far_end_halts_as_it_sees_its_neighbour_halt() -> void:
	var b: Node = _battle([_spec(500), _spec(770), _spec(1040)])
	await _ticks(2)
	_march(b, [0, 1, 2], Vector2(770, 1300))
	var first: Dictionary = {}
	for i in range(1200):
		await get_tree().physics_frame
		for uid in 3:
			if MarchInLine.stands(b.unit_by_uid(uid)) and not first.has(uid):
				first[uid] = i
	assert_true(first.has(1), "the one beside the bog halts")
	assert_false(first.has(2), "the one in the bog has nobody to wait for")
	assert_between(first.get(0, 9999) - first.get(1, 0), 1, 90, "the far one halts soon after his neighbour")
	assert_false(MarchInLine.stands(b.unit_by_uid(0)), "and all have gone on")


func test_horse_wait_for_foot() -> void:
	var b: Node = _battle([_spec(500), _spec(850, "Cavalry")], [])
	await _ticks(2)
	_march(b, [0, 1], Vector2(675, 1300))
	assert_lt(await _most_apart(b, [0, 1], 900), 4.5)


func test_he_goes_on_without_one_who_does_not_come() -> void:
	var b: Node = _battle([_spec(500), _spec(770)], [])
	await _ticks(2)
	_march(b, [0, 1], Vector2(635, 1300))
	await _step_off(b, [0, 1])
	var u: Unit = b.unit_by_uid(0)
	b.unit_by_uid(1).position.y -= 100.0
	for _i in range(20):
		MarchInLine.step(u, 1.0, 50.0, 10.0, 15.0)
		if u.current_order.abreast.size() == 1:
			break
		assert_true(MarchInLine.stands(u))
		assert_string_contains(u.order_summary(), "halted for its neighbour")
	assert_eq(u.current_order.abreast, [0], "he has given him up")
	assert_false(MarchInLine.stands(u))


func test_whom_he_looks_to() -> void:
	var b: Node = _battle([_spec(500, "Infantry", 500), _spec(770, "Infantry", 500),
			_spec(1040, "Infantry", 500), _spec(770, "Infantry", 180)], [])
	await _ticks(2)
	_march(b, [0, 1, 2, 3], Vector2(770, 1300))
	await _step_off(b, [0, 1, 2, 3])
	var line: Array = range(4).map(func(uid: int) -> Unit: return b.unit_by_uid(uid))
	assert_eq(MarchInLine.neighbours(line[0]), [line[1]], "the next man, not the one beyond him")
	assert_eq(MarchInLine.neighbours(line[1]).size(), 2, "one on either side, and not the one behind")
	assert_eq(MarchInLine.neighbours(line[3]), [], "the one behind has nobody beside him")
	line[2].retire_current_order()
	line[2].has_move_target = false
	assert_eq(MarchInLine.neighbours(line[1]), [line[0]], "one who marches no more is not waited for")


func test_the_line_parts_where_one_turns_aside() -> void:
	var b: Node = _battle([_spec(500), _spec(770)], [])
	await _ticks(2)
	_march(b, [0, 1], Vector2(635, 1300))
	await _step_off(b, [0, 1])
	b.unit_by_uid(0).position += Vector2(-60.0, -100.0)
	MarchInLine.step(b.unit_by_uid(1), 0.1)
	assert_false(MarchInLine.stands(b.unit_by_uid(1)), "he stands for nobody who is out of the line")
	assert_eq(b.unit_by_uid(1).current_order.abreast, [1], "nor does he wait for him later")


func test_further_legs_count_as_part_of_the_way() -> void:
	var b: Node = _battle([_spec(500), _spec(770)], [])
	await _ticks(2)
	_march(b, [0, 1], Vector2(635, 600))
	_march(b, [0, 1], Vector2(635, 1000), true, true)
	await _step_off(b, [0, 1])
	for uid in 2:
		var u: Unit = b.unit_by_uid(uid)
		assert_almost_eq(MarchInLine.to_go(u), 700.0, 20.0)
		assert_eq(u.orders[1].abreast, [0, 1], "the next leg is marched in line too")


func test_the_order_goes_with_a_snapshot_and_a_record() -> void:
	var order := Order.new_move(Vector2(1, 2), 0, -1, false)
	order.abreast = [3, 4]
	order.halted_in_line = 1.5
	var back: Order = Order.from_dict(order.to_dict())
	assert_eq(back.abreast, [3, 4])
	assert_eq(back.halted_in_line, 1.5)
	var entry = preload("res://scripts/ReplayOrderEntry.gd").new()
	assert_false(entry.build(1, [0], Vector2.ZERO, -1).has("abreast"))
	var args: Array = [1, [0], Vector2.ZERO, -1, 0, 0, 0, INF, 0, 0.0, -1, 0, 0, -1, -1, 0, 0, 0, 0, 0, 0, 0, 0,
			-1, false, false, false, [0, 1]]
	assert_eq(entry.callv("build", args)["abreast"], [0, 1])


func _places(b: Node) -> Array:
	return range(2).map(func(uid: int) -> Vector2: return b.unit_by_uid(uid).position)


func test_a_march_in_line_replays_the_same() -> void:
	var specs: Array = [_spec(770), _spec(1040)]
	Replay.forced_seed = 2135
	var b: Node = _battle(specs)
	await _ticks(5)
	_march(b, [0, 1], Vector2(905, 1300))
	var halted: bool = false
	var went: Dictionary = {}
	for _i in range(950):
		await get_tree().physics_frame
		went[b.current_tick()] = _places(b)
		halted = halted or MarchInLine.stands(b.unit_by_uid(0))
	assert_true(halted, "the battle has a halt in it")
	var path: String = Replay.save("Test", b.current_tick())
	b.free()
	await get_tree().physics_frame
	assert_true(Replay.start_playback(path))
	b = load("res://scenes/Battle.tscn").instantiate()
	b.scenario = specs
	add_child_autofree(b)
	var differs: int = -1
	for _i in range(950):
		await get_tree().physics_frame
		if differs < 0 and went.has(b.current_tick()) and went[b.current_tick()] != _places(b):
			differs = b.current_tick()
	assert_eq(differs, -1)


func _press(sel: Node, key: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = key
	e.physical_keycode = key
	e.alt_pressed = true
	e.pressed = true
	sel._unhandled_input(e)


func test_the_key_chooses_it_for_marches_and_dragged_lines() -> void:
	var b: Node = _battle([_spec(500), _spec(770)], [])
	await _ticks(2)
	var sel: Node = b.get_node("SelectionManager")
	sel._selected = [b.unit_by_uid(0), b.unit_by_uid(1)] as Array
	sel._issue_order(Vector2(635, 900))
	assert_eq(b.unit_by_uid(0).current_order.abreast, [], "each at its own pace unless you choose")
	_press(sel, KEY_L)
	assert_string_contains(b._hud._flash_label.text, "in line")
	sel._issue_order(Vector2(635, 1000))
	assert_eq(b.unit_by_uid(0).current_order.abreast, [0, 1])
	sel._issue_form_up(Vector2(900, 1100), Vector2(400, 1100))
	assert_eq(b.unit_by_uid(1).orders[-1].abreast.size(), 2)
	sel._selected = [b.unit_by_uid(0)] as Array
	sel._issue_order(Vector2(500, 900))
	assert_eq(b.unit_by_uid(0).current_order.abreast, [], "one unit alone has no line to keep")
	_press(sel, KEY_L)
	assert_false(sel._in_line)


func test_a_line_told_beforehand_marches_in_line_at_the_signal() -> void:
	var b: Node = _battle([_spec(500), _spec(770)], [])
	await _ticks(2)
	b.enqueue_order([0, 1], Vector2(635, 900), -1, BattleScript.OrderMode.NORMAL, 0, -1, false,
			BattleScript.ReinforceAxis.NONE, true, [0, 1])
	b.enqueue_signal([0, 1])
	assert_eq(b.unit_by_uid(1).current_order.abreast, [0, 1])
