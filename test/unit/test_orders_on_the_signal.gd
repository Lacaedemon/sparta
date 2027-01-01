extends GutTest
## Orders told beforehand, which units carry out when the general gives the signal (SignalOrders).

const BattleScript = preload("res://scripts/Battle.gd")
const FIELD := [1600, 2400]


func after_each() -> void:
	Replay.reset()
	Replay.forced_seed = -1


func _spec(team: int, x: float, y: float) -> Dictionary:
	return {"team": team, "type": "Infantry", "x": x, "y": y, "count": 20, "facing": [0, 1 - 2 * team]}


func _battle(specs: Array, by: String = "at_once", patches: Array = []) -> Node:
	var map: Dictionary = BattleMap.parse({"field": FIELD, "terrain": patches,
			"orders": {"carried_by": by, "pass_down_s": 0.5}})
	assert_false(map.has("error"), str(map.get("error", "")))
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.drill_mode = not specs.any(func(s: Dictionary) -> bool: return s["team"] == 1)
	battle.all_teams_control = not battle.drill_mode
	battle.scenario = specs
	battle.field = map["field"]
	battle.terrain = map["terrain"]
	battle.order_carriage = map["orders"]
	add_child_autofree(battle)
	return battle


func _ticks(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame


func _beforehand(b: Node, uids: Array, to: Vector2, target: int = -1, spread: int = 0) -> void:
	b.enqueue_order(uids, to, target, BattleScript.OrderMode.NORMAL, spread, -1, false,
			BattleScript.ReinforceAxis.NONE, true)


func test_men_wait_for_the_signal_and_then_go_each_to_his_place_in_the_line() -> void:
	var b: Node = _battle([_spec(0, 500, 400), _spec(0, 1100, 400)])
	await _ticks(2)
	_beforehand(b, [0, 1], Vector2(800, 900))
	await _ticks(60)
	for uid in 2:
		assert_null(b.unit_by_uid(uid).current_order, "he has his order, and stands")
		assert_true(b.waits_for_signal(b.unit_by_uid(uid)))
		assert_eq(b.signal_words(b.unit_by_uid(uid)), "march")
	assert_true(b.enqueue_signal([0, 1]))
	assert_almost_eq(b.unit_by_uid(0).current_order.target_pos.x, 500.0, 1.0, "the left unit keeps the left")
	assert_almost_eq(b.unit_by_uid(1).current_order.target_pos.x, 1100.0, 1.0, "the right unit keeps the right")
	assert_false(b.waits_for_signal(b.unit_by_uid(0)))
	assert_false(b.enqueue_signal([0, 1]), "nobody waits any more")


func test_the_signal_reaches_only_those_it_is_given_to() -> void:
	var b: Node = _battle([_spec(0, 500, 400), _spec(0, 1100, 400)])
	await _ticks(2)
	_beforehand(b, [0, 1], Vector2(800, 900))
	b.enqueue_signal([1])
	assert_null(b.unit_by_uid(0).current_order)
	assert_almost_eq(b.unit_by_uid(1).current_order.target_pos.x, 1100.0, 1.0, "his mark is the one he was told")


func test_what_a_unit_is_doing_goes_on_while_it_waits() -> void:
	var b: Node = _battle([_spec(0, 800, 400)])
	await _ticks(2)
	b.enqueue_order([0], Vector2(800, 700), -1)
	_beforehand(b, [0], Vector2(400, 700))
	assert_almost_eq(b.unit_by_uid(0).current_order.target_pos.x, 800.0, 1.0, "he marches as he was ordered first")
	assert_true(b.waits_for_signal(b.unit_by_uid(0)))


func test_a_later_march_or_order_takes_the_place_of_the_one_held() -> void:
	var b: Node = _battle([_spec(0, 800, 400)])
	await _ticks(2)
	_beforehand(b, [0], Vector2(400, 700))
	_beforehand(b, [0], Vector2(1200, 700))
	b.enqueue_formation([0], Unit.FORMATION_TIGHT)
	assert_true(b.waits_for_signal(b.unit_by_uid(0)), "closing up is not another place to go")
	assert_almost_eq(float(b._signal_orders.held[0]["x"]), 1200.0, 1.0)
	b.enqueue_order([0], Vector2(800, 900), -1)
	assert_false(b.waits_for_signal(b.unit_by_uid(0)))


func test_men_told_whom_to_go_for_share_out_the_foes_beforehand() -> void:
	var b: Node = _battle([_spec(0, 600, 400), _spec(0, 1000, 400), _spec(1, 600, 1300), _spec(1, 1000, 1300)])
	await _ticks(2)
	_beforehand(b, [0, 1], b.unit_by_uid(2).position, 2, BattleScript.GroupAttackMode.DISTRIBUTED)
	assert_eq(b.signal_words(b.unit_by_uid(0)), "attack %s" % b.unit_by_uid(2).unit_name)
	b.enqueue_signal([1])
	b.enqueue_signal([0])
	assert_eq([b.unit_by_uid(0).target_enemy.uid, b.unit_by_uid(1).target_enemy.uid], [2, 3],
			"each has his own, though the signal came to them one by one")


func test_an_order_lapses_with_its_mark_and_with_men_who_break() -> void:
	var b: Node = _battle([_spec(0, 600, 400), _spec(0, 1000, 400), _spec(1, 600, 1300), _spec(1, 1000, 1300)])
	await _ticks(2)
	_beforehand(b, [0], Vector2.ZERO, 2)
	_beforehand(b, [1], Vector2(1000, 900))
	b.unit_by_uid(2).state = Unit.State.DEAD
	b.unit_by_uid(1)._rout()
	await _ticks(2)
	assert_string_contains(b._hud._flash_label.text, "has gone", "his officer says so")
	assert_true(b._signal_orders.held.is_empty())
	assert_eq(b.signal_words(b.unit_by_uid(0)), "")


func test_a_unit_handed_to_a_subcommander_waits_no_more() -> void:
	var b: Node = _battle([_spec(0, 600, 400)])
	await _ticks(2)
	_beforehand(b, [0], Vector2(600, 900))
	b.enqueue_delegation([0], 1)
	assert_false(b.waits_for_signal(b.unit_by_uid(0)))


func test_riders_take_the_order_and_a_flag_gives_the_signal() -> void:
	var b: Node = _battle([_spec(0, 500, 400), _spec(0, 1100, 900)], "all_means")
	await _ticks(2)
	b._dispatch.posts[0] = Vector2(500, 200)
	_beforehand(b, [0, 1], Vector2(800, 1200))
	await _ticks(1)
	assert_true(b._dispatch.carried.all(func(o: Dictionary) -> bool:
		return not SignalReach.is_signal(o["bearers"][0]["by"])), "no flag can say where to go")
	assert_true(b.waits_for_signal(b.unit_by_uid(1)), "it is on its way to him")
	await _ticks(600)
	assert_eq(b._signal_orders.held.size(), 2)
	assert_null(b.unit_by_uid(0).current_order)
	b.enqueue_signal([0])
	await _ticks(2)
	assert_not_null(b.unit_by_uid(0).current_order, "he sees the flag at once: no rider, no word passed down")
	assert_null(b.unit_by_uid(1).current_order)
	b.enqueue_signal([1])
	await _ticks(1)
	assert_eq(b._dispatch.carried[0]["bearers"][0]["by"], OrderCarriage.Reading.TRUMPET,
			"he is the only one who still waits, so a call will do")


func test_men_who_see_the_signal_before_the_rider_comes_go_as_he_arrives() -> void:
	var b: Node = _battle([_spec(0, 800, 1400)], "all_means")
	await _ticks(2)
	b._dispatch.posts[0] = Vector2(800, 400)
	_beforehand(b, [0], Vector2(800, 1700))
	await _ticks(5)
	b.enqueue_signal([0])
	var told: int = -1
	for i in 1200:
		await _ticks(1)
		assert_true(b._signal_orders.held.is_empty(), "he never waits for a signal already given")
		if b.unit_by_uid(0).current_order != null:
			told = i
			break
	assert_gt(told, 60)


func test_a_call_to_all_in_earshot_is_the_signal_for_every_unit_that_waits() -> void:
	var b: Node = _battle([_spec(0, 600, 700), _spec(0, 800, 700), _spec(0, 1000, 700), _spec(1, 800, 2000)],
			"trumpet_to_all")
	await _ticks(2)
	b._dispatch.posts[0] = Vector2(800, 600)
	for uid in 2:
		b._signal_orders.hold({"units": [uid], "x": 600.0 + 200.0 * uid, "y": 1000.0, "target": -1, "mode": 0})
	assert_true(b.enqueue_signal([0]), "only the first is picked out")
	await _ticks(120)
	for uid in 2:
		assert_almost_eq(b.unit_by_uid(uid).current_order.target_pos.y, 1000.0, 1.0, "he waited, and heard it")
	assert_null(b.unit_by_uid(2).current_order, "told nothing beforehand, he does not go in at the foe")


func test_an_earlier_march_that_comes_late_leaves_the_held_order_alone() -> void:
	var standing := OrderStanding.new()
	var b: Node = _battle([_spec(0, 800, 400)])
	await _ticks(2)
	var held := {"units": [0], "target": -1, "x": 1.0, "y": 1.0, "on_signal": true}
	var march := {"units": [0], "target": -1, "x": 2.0, "y": 2.0}
	assert_eq(OrderStanding.settles(held), ["on signal"])
	assert_true(standing.holds({"cmd": held, "seq": 5, "friend": -1}, b.unit_by_uid))
	assert_true(standing.holds({"cmd": march, "seq": 4, "friend": -1}, b.unit_by_uid))
	assert_eq(march["keep_held"], [0])
	var late := {"units": [0], "target": BattleScript.ORDER_ON_SIGNAL}
	assert_false(standing.holds({"cmd": late, "seq": 3, "friend": -1}, b.unit_by_uid),
			"a signal given before he had the order is not for it")
	b._signal_orders.hold(held.merged({"on_signal": true}))
	b._apply_order_cmd(march, false)
	assert_true(b.waits_for_signal(b.unit_by_uid(0)))


func _state(b: Node) -> String:
	return var_to_str([0, 1].map(func(uid: int) -> Array:
		var u: Unit = b.unit_by_uid(uid)
		return [u.position, u.facing, b.waits_for_signal(u), u._sim_soldier_pos]))


func _first_difference(b: Node, states: Dictionary, ticks: int) -> int:
	for _i in range(ticks):
		await get_tree().physics_frame
		var t: int = b.current_tick()
		if states.has(t) and states[t] != _state(b):
			return t
	return -1


func test_a_battle_with_a_signal_replays_and_rewinds_the_same() -> void:
	var specs: Array = [_spec(0, 500, 400), _spec(0, 1100, 500), _spec(1, 800, 2000)]
	for by in ["at_once", "all_means"]:
		Replay.forced_seed = 2265
		var b: Node = _battle(specs, by)
		var states: Dictionary = {}
		for i in range(300):
			if i == 5:
				_beforehand(b, [0, 1], Vector2(800, 900))
			elif i == 200:
				b.enqueue_signal([0, 1])
			await get_tree().physics_frame
			states[b.current_tick()] = _state(b)
		var path: String = Replay.save("Test", b.current_tick())
		b.free()
		await get_tree().physics_frame
		assert_true(Replay.start_playback(path))
		b = load("res://scenes/Battle.tscn").instantiate()
		b.scenario = specs
		b.replay_snapshot_interval_ticks = 30
		b.all_teams_control = true
		add_child_autofree(b)
		assert_eq(await _first_difference(b, states, 300), -1, "every tick matches the battle: " + by)
		assert_false(b.waits_for_signal(b.unit_by_uid(0)))
		b.seek_to_tick(180)
		assert_eq(b._signal_orders.held.size(), 2, "rewound, they wait again")
		assert_eq(await _first_difference(b, states, 110), -1, "and it plays out the same again: " + by)
		b.free()
		Replay.reset()


func test_the_record_says_which_orders_wait() -> void:
	var entry = preload("res://scripts/ReplayOrderEntry.gd").new()
	assert_false(entry.build(1, [0], Vector2.ZERO, -1).has("on_signal"))
	var args: Array = [1, [0], Vector2.ZERO, -1, 0, 0, 0, INF, 0, 0.0, -1, 0, 0, -1, -1, 0, 0, 0, 0, 0, 0, 0, 0,
			-1, false, false, true]
	assert_true(entry.callv("build", args)["on_signal"])


func test_a_pennant_stands_by_each_unit_that_waits() -> void:
	var b: Node = _battle([_spec(0, 600, 400), _spec(0, 1000, 400), _spec(1, 600, 1300)])
	await _ticks(2)
	_beforehand(b, [0], Vector2(600, 900))
	_beforehand(b, [1], Vector2.ZERO, 2)
	await get_tree().process_frame
	await get_tree().process_frame
	var marks: Array = b.get_node("Pennants").marks()
	assert_eq(marks.size(), 2)
	assert_lt(marks[1]["to"].distance_to(b.unit_by_uid(2).position), 2.0, "the line goes to the foe himself")


func _press(sel: Node, key: Key, alt: bool = false, shift: bool = false) -> void:
	var e := InputEventKey.new()
	e.keycode = key
	e.physical_keycode = key
	e.alt_pressed = alt
	e.shift_pressed = shift
	e.pressed = true
	sel._unhandled_input(e)


func test_the_keys_arm_one_order_and_give_the_signal() -> void:
	var b: Node = _battle([_spec(0, 600, 400), _spec(0, 1000, 400), _spec(1, 600, 1300)])
	await _ticks(2)
	var sel: Node = b.get_node("SelectionManager")
	_press(sel, KEY_G, true)
	assert_false(sel._armed_on_signal, "nobody is selected")
	sel._selected = [b.unit_by_uid(0)] as Array
	_press(sel, KEY_G, true)
	_press(sel, KEY_ESCAPE)
	assert_false(sel._armed_on_signal, "Esc takes it back")
	sel._selected = [b.unit_by_uid(0)] as Array
	_press(sel, KEY_G, true)
	sel._issue_order(Vector2(600, 700), true)
	assert_true(sel._armed_on_signal, "a further leg does not use it up")
	sel._issue_order(Vector2(600, 800))
	assert_false(sel._armed_on_signal, "one order only")
	assert_true(b.waits_for_signal(b.unit_by_uid(0)))
	sel._selected = [b.unit_by_uid(1)] as Array
	_press(sel, KEY_G, true)
	sel._issue_form_up(Vector2(1100, 800), Vector2(900, 800))
	assert_eq(b.signal_words(b.unit_by_uid(1)), "form up")
	sel._selected = [] as Array
	_press(sel, KEY_G, true, true)
	assert_not_null(b.unit_by_uid(1).current_order, "with none selected, all who wait have it")
	assert_false(b.waits_for_signal(b.unit_by_uid(0)))
	_press(sel, KEY_G, true, true)
	assert_string_contains(b._hud._flash_label.text, "No unit here waits")


func test_a_relief_does_not_wait() -> void:
	assert_ne(SignalOrders.refusal(true), "")
	assert_eq(SignalOrders.refusal(false), "")
	var b: Node = _battle([_spec(0, 600, 400), _spec(0, 1000, 400), _spec(1, 600, 1300)])
	await _ticks(2)
	var sel: Node = b.get_node("SelectionManager")
	b.unit_by_uid(1).state = Unit.State.FIGHTING
	sel._selected = [b.unit_by_uid(0)] as Array
	_press(sel, KEY_G, true)
	sel._issue_order(b.unit_by_uid(1).position)
	assert_null(b.unit_by_uid(0).current_order, "no relief is ordered, and nothing is held")
	assert_false(b.waits_for_signal(b.unit_by_uid(0)))
	assert_true(sel._armed_on_signal)
