extends GutTest
## Orders carried from the general to his units (OrderCarriage, OrderDispatch): each way of carrying
## one, what it cannot carry, and that a battle whose orders travel replays and rewinds the same.

const BattleScript = preload("res://scripts/Battle.gd")
const RIDER := OrderCarriage.Reading.RIDER
const TICK_S := 1.0 / 60.0

const FIELD := [1600, 2400]
const HILL := {"rect": [300, 520, 1000, 40], "type": "hill", "kind": "block"}
const WOOD := {"rect": [300, 520, 1000, 40], "type": "forest", "kind": "slow", "speed": 0.5}


func after_each() -> void:
	Replay.reset()
	Replay.forced_seed = -1


func _spec(team: int, x: float, y: float, type: String = "Infantry", count: int = 20) -> Dictionary:
	return {"team": team, "type": type, "x": x, "y": y, "count": count}


## A battle whose orders go by `block` (a map's `orders`), over `patches`.
func _battle(specs: Array, block: Dictionary, patches: Array = [], drill: bool = true) -> Node:
	var map: Dictionary = BattleMap.parse({"field": FIELD, "terrain": patches, "orders": block})
	assert_false(map.has("error"), str(map.get("error", "")))
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.drill_mode = drill
	battle.scenario = specs
	battle.field = map["field"]
	battle.terrain = map["terrain"]
	battle.order_carriage = map["orders"]
	add_child_autofree(battle)
	return battle


func _ticks(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame


## Ticks until `u` has a current order, or -1 when `limit` pass first.
func _ticks_to_order(u: Unit, limit: int) -> int:
	for i in range(limit):
		if u.current_order != null:
			return i
		await get_tree().physics_frame
	return -1


func test_a_rider_takes_longer_to_the_farther_unit_and_each_keeps_its_place() -> void:
	var b: Node = _battle([_spec(0, 500, 400), _spec(0, 1100, 400)],
			{"carried_by": "rider", "pass_down_s": 1.0})
	await _ticks(3)
	b._dispatch.posts[0] = Vector2(500, 300)
	b.enqueue_order([0, 1], Vector2(800, 900), -1)
	assert_null(b.unit_by_uid(0).current_order, "nothing reaches the men as the order is given")
	var near: int = await _ticks_to_order(b.unit_by_uid(0), 600)
	assert_null(b.unit_by_uid(1).current_order, "the farther unit has no word yet")
	var far: int = near + await _ticks_to_order(b.unit_by_uid(1), 900)
	assert_gt(near, 60, "the officers take their second to pass it down")
	# Some 600 wu less the block's reach, at 11.1 m/s: about two seconds behind the nearer.
	assert_gt(far, near + 90, "the ride tells")
	assert_almost_eq(b.unit_by_uid(0).current_order.target_pos.x, 500.0, 1.0, "the left unit keeps the left")
	assert_almost_eq(b.unit_by_uid(1).current_order.target_pos.x, 1100.0, 1.0, "the right unit keeps the right")


func test_a_line_is_given_the_same_marks_by_rider_as_at_once() -> void:
	var beside: Array = [_spec(0, 500, 400), _spec(0, 1100, 400)]
	var behind: Array = [_spec(0, 300, 505, "Infantry", 120).merged({"facing": [0, 1]}),
			_spec(0, 651, 460, "Archers", 90).merged({"facing": [0, 1]})]
	for case in [[beside, Vector2(1300, 900)], [behind, Vector2(774, 561)]]:
		var given: Array = []
		var asked: Vector2
		for by in ["at_once", "rider"]:
			var b: Node = _battle(case[0], {"carried_by": by, "pass_down_s": 0.0})
			await _ticks(2)
			b.unit_by_uid(0).ordered_facing = Vector2.LEFT
			asked = b.unit_by_uid(0).position + case[1] - b._centroid_of_uids([0, 1])
			b.enqueue_order([0, 1], case[1], -1)
			await _ticks(1)
			if by == "rider":
				assert_eq(b.unit_by_uid(0).ordered_facing, Vector2.LEFT, "his men hold their front till they hear")
				given.append(b._dispatch.carried.map(
						func(o: Dictionary) -> Vector2: return Vector2(o["cmd"]["x"], o["cmd"]["y"])))
			else:
				given.append([0, 1].map(func(uid: int) -> Vector2: return b.unit_by_uid(uid).current_order.target_pos))
			b.free()
		for i in 2:
			assert_lt(given[0][i].distance_to(given[1][i]), 0.1, "unit %d: %s" % [i, given])
		assert_gt(asked.distance_to(given[1][0]), 10.0, "its mark was moved, off the edge or short of the other")


func test_slow_ground_slows_the_rider() -> void:
	var took: Array = []
	for patches in [[], [WOOD.merged({"rect": [300, 400, 1000, 400]}, true)]]:
		var b: Node = _battle([_spec(0, 800, 1000)], {"carried_by": "rider", "pass_down_s": 0.0}, patches)
		await _ticks(2)
		b._dispatch.posts[0] = Vector2(800, 300)
		b.enqueue_order([0], Vector2(800, 1200), -1)
		took.append(await _ticks_to_order(b.unit_by_uid(0), 1200))
		b.free()
	assert_gt(took[0], 0)
	assert_gt(took[1], took[0] + 60, "400 wu of wood at half pace costs him seconds")


func test_an_attack_goes_by_the_way_chosen_and_takes_its_time() -> void:
	for by in ["rider", "word_along_line"]:
		assert_eq(await _bearers_for(by, [], 2), [OrderCarriage.KEYS[by], OrderCarriage.KEYS[by]])
		var b: Node = _battle([_spec(0, 800, 600), _spec(1, 800, 2000)], {"carried_by": by})
		await _ticks(2)
		b.enqueue_order([0], Vector2(800, 2000), 1)
		assert_gt(await _ticks_to_order(b.unit_by_uid(0), 900), 360, "six seconds to pass it down, at least")
		b.free()


func test_the_rider_finds_a_unit_that_has_marched_on() -> void:
	var b: Node = _battle([_spec(0, 800, 600)], {"carried_by": "rider", "pass_down_s": 0.0})
	await _ticks(2)
	b._dispatch.posts[0] = Vector2(800, 300)
	b._apply_order_cmd({"units": [0], "x": 1400.0, "y": 600.0, "target": -1})
	b.enqueue_formation([0], Unit.FORMATION_SQUARE)
	await _ticks(400)
	assert_eq(b.unit_by_uid(0).formation_mode, Unit.FORMATION_SQUARE)
	assert_eq(b._dispatch.carried.size(), 0)


func _bearers_for(by: String, patches: Array, target: int, units: Array = [0, 1],
		post := Vector2(800, 300)) -> Array:
	var b: Node = _battle([_spec(0, 700, 700), _spec(0, 900, 700), _spec(1, 800, 1600)],
			{"carried_by": by}, patches, true)
	await _ticks(1)
	b._dispatch.posts[0] = post
	var enemy: Dictionary = {"units": units, "x": 800.0, "y": 1600.0, "target": target}
	b._give_order(enemy)
	var out: Array = []
	for order in b._dispatch.carried:
		out.append(order["bearers"][0]["by"])
	b.free()
	return out


func test_a_trumpet_says_attack_to_the_whole_army_only_and_a_hill_stops_it() -> void:
	var by: int = OrderCarriage.Reading.TRUMPET
	assert_eq(await _bearers_for("trumpet", [], 2), [by, by], "the whole army hears the charge")
	assert_eq(await _bearers_for("trumpet", [], 2, [0]), [RIDER], "a call cannot single one unit out")
	assert_eq(await _bearers_for("trumpet", [], -1), [RIDER, RIDER], "nor name a place to march to")
	assert_eq(await _bearers_for("trumpet", [WOOD], 2), [by, by], "trees let it through")
	assert_eq(await _bearers_for("trumpet", [HILL], 2), [RIDER, RIDER], "high ground does not")


func test_a_flag_speaks_to_one_unit_and_has_to_be_seen() -> void:
	var by: int = OrderCarriage.Reading.FLAG
	assert_eq(await _bearers_for("flag", [], 2, [0]), [by])
	assert_eq(await _bearers_for("flag", [WOOD], 2, [0]), [RIDER], "trees hide it")
	assert_eq(await _bearers_for("flag", [HILL], 2, [0]), [RIDER])


func test_a_general_who_uses_every_means_takes_the_first_that_serves() -> void:
	var far := Vector2(800, 150)   # out of a shout of them
	var call: int = OrderCarriage.Reading.TRUMPET
	var flag: int = OrderCarriage.Reading.FLAG
	assert_eq(await _bearers_for("all_means", [], 2, [0, 1], far), [call, call], "the whole army hears the charge")
	assert_eq(await _bearers_for("all_means", [], 2, [0], far), [flag], "a flag speaks to one unit")
	assert_eq(await _bearers_for("all_means", [WOOD], 2, [0], far), [RIDER], "trees hide the flag")
	assert_eq(await _bearers_for("all_means", [HILL], 2, [0, 1], far), [RIDER, RIDER], "a hill stops both")
	assert_eq(await _bearers_for("all_means", [], -1, [0, 1], far), [RIDER, RIDER], "neither names a place")


func test_a_general_who_uses_every_means_tells_the_officer_beside_him_himself() -> void:
	var b: Node = _battle([_spec(0, 700, 700), _spec(0, 700, 1300)], {"carried_by": "all_means"})
	await _ticks(1)
	b._dispatch.posts[0] = Vector2(700, 500)
	b._give_order({"units": [0, 1], "x": 700.0, "y": 1600.0, "target": -1})
	var by: Array = b._dispatch.carried.map(
			func(order: Dictionary) -> int: return order["bearers"][0]["by"])
	assert_eq(by, [OrderCarriage.Reading.WORD_ALONG_LINE, RIDER],
			"a shout to the near one, a rider to the far")
	var near: int = await _ticks_to_order(b.unit_by_uid(0), 900)
	assert_between(near, 1, 899, "the word reaches the men")
	assert_null(b.unit_by_uid(1).current_order, "before the rider is with the others")


func test_a_unit_he_cannot_find_gets_a_rider() -> void:
	var dispatch := OrderDispatch.new(OrderCarriage.parse({"carried_by": "all_means"}))
	assert_eq(dispatch._means(null, Vector2.ZERO, [OrderCarriage.Reading.TRUMPET]), RIDER)


func test_a_flag_goes_where_the_trumpet_is_out_of_earshot() -> void:
	var b: Node = _battle([_spec(0, 700, 700), _spec(0, 900, 700), _spec(1, 800, 1600)],
			{"carried_by": "all_means", "earshot_m": 5.0})
	await _ticks(1)
	b._dispatch.posts[0] = Vector2(800, 300)
	b._give_order({"units": [0, 1], "x": 800.0, "y": 1600.0, "target": 2})
	for order in b._dispatch.carried:
		assert_eq(order["bearers"][0]["by"], OrderCarriage.Reading.FLAG)


func test_the_word_goes_along_the_line_and_a_rider_takes_it_over_a_wide_gap() -> void:
	var line: Array = [_spec(0, 300, 600), _spec(0, 500, 600), _spec(0, 700, 600)]
	var b: Node = _battle(line, {"carried_by": "word_along_line", "pass_down_s": 0.0, "shout_m": 8.0, "telling_s": 2.0})
	await _ticks(2)
	b._dispatch.posts[0] = Vector2(300, 450)
	b._give_order({"units": [2], "x": 900.0, "y": 1200.0, "target": -1})
	await _ticks(2)
	var bearer: Dictionary = b._dispatch.carried[0]["bearers"][0]
	assert_eq(bearer["via"], 0, "it goes to the nearest unit first")
	assert_gt(await _ticks_to_order(b.unit_by_uid(2), 1500), 240, "and on through the officers")
	b.free()
	line[2]["x"] = 1450
	b = _battle(line, {"carried_by": "word_along_line", "shout_m": 12.0})
	await _ticks(2)
	b._dispatch.posts[0] = Vector2(300, 450)
	b._give_order({"units": [2], "x": 900.0, "y": 1200.0, "target": -1})
	await _ticks(2)
	assert_eq(b._dispatch.carried[0]["bearers"][0]["by"], RIDER, "no shout carries so far")


## Tick until nothing is on its way, or `limit` pass.
func _settle(b: Node, limit: int = 900) -> void:
	await _ticks(2)
	for _i in range(limit):
		if b._dispatch.carried.is_empty():
			return
		await get_tree().physics_frame


func test_an_earlier_order_that_arrives_late_does_not_undo_a_later_one() -> void:
	var b: Node = _battle([_spec(0, 800, 600)], {"carried_by": "rider", "pass_down_s": 0.5})
	await _ticks(2)
	b._dispatch.posts[0] = Vector2(800, 2300)
	b.enqueue_order([0], Vector2(100, 600), -1)
	b.enqueue_stance([0], BattleScript.OrderMode.HOLD)
	b.enqueue_formation([0], Unit.FORMATION_SQUARE)
	await _ticks(2)
	b._dispatch.posts[0] = Vector2(800, 500)   # the general has ridden up, and sends from close by
	b.enqueue_order([0], Vector2(1400, 600), -1)
	await _settle(b)
	var u: Unit = b.unit_by_uid(0)
	assert_eq(u.formation_mode, Unit.FORMATION_SQUARE, "the change of formation still holds")
	assert_eq(u.order_mode, BattleScript.OrderMode.NORMAL, "the older stance does not")
	assert_almost_eq(u.current_order.target_pos.x, 1400.0, 1.0, "nor the older march")


func test_an_order_about_a_unit_that_has_gone_lapses() -> void:
	var b: Node = _battle([_spec(0, 600, 600), _spec(0, 1000, 600), _spec(1, 800, 2200)],
			{"carried_by": "rider"})
	await _ticks(2)
	b.enqueue_order([0, 1], Vector2(800, 2200), 2)
	b.enqueue_cancel_order([1], 0)
	await _ticks(3)
	b.unit_by_uid(2).free()
	b.unit_by_uid(1).free()
	await _settle(b)
	assert_eq(b._dispatch.carried.size(), 0)
	assert_null(b.unit_by_uid(0).current_order, "he does not march on the empty ground")


func test_a_merge_is_off_when_the_unit_to_join_has_a_later_order() -> void:
	var b: Node = _battle([_spec(0, 500, 500), _spec(0, 1100, 500)], {"carried_by": "rider"})
	await _ticks(2)
	b._dispatch.posts[0] = Vector2(500, 420)
	b.enqueue_order([0, 1], Vector2.ZERO, 0)
	await _ticks(2)
	b.enqueue_order([0], Vector2(500, 1500), -1)
	await _ticks(2)
	b._dispatch.carried[0]["bearers"][1]["at"] = Vector2(1100, 2300)   # the second has far to go
	await _settle(b)
	assert_eq(b.unit_by_uid(1).soldiers, 20)
	assert_null(b.unit_by_uid(1).current_order, "nor does he relieve him instead")
	assert_almost_eq(b.unit_by_uid(0).current_order.target_pos.y, 1500.0, 1.0)


func test_each_press_counts_from_the_last_order_not_from_the_men() -> void:
	var b: Node = _battle([_spec(0, 800, 600, "Infantry", 40)], {"carried_by": "rider", "pass_down_s": 0.5})
	await _ticks(2)
	var u: Unit = b.unit_by_uid(0)
	var files: int = UnitFormation.frontage(u)
	b.enqueue_frontage([0], 1)
	b.enqueue_frontage([0], 1)
	await _ticks(2)
	b.enqueue_frontage([0], 1)
	assert_eq(UnitFormation.frontage(u), files, "no man has heard yet")
	assert_eq(b.ordered_frontage(u), files + 3)
	b.enqueue_formation([0], Unit.FORMATION_TIGHT)
	assert_eq(b.ordered_formation(u), Unit.FORMATION_TIGHT)
	await _settle(b)
	assert_eq(UnitFormation.frontage(u), files + 3)
	assert_eq(b.ordered_formation(u), Unit.FORMATION_TIGHT)


func test_an_order_sent_before_a_unit_was_delegated_does_not_take_it_back() -> void:
	var b: Node = _battle([_spec(0, 800, 600)], {"carried_by": "rider", "pass_down_s": 0.5})
	await _ticks(2)
	b.enqueue_formation([0], Unit.FORMATION_SQUARE)
	await _ticks(2)
	b.enqueue_delegation([0], 0)
	await _settle(b)
	assert_true(b.unit_by_uid(0).is_delegated())
	b.enqueue_formation([0], Unit.FORMATION_NORMAL)
	await _ticks(2)
	assert_false(b.unit_by_uid(0).is_delegated(), "one given after it does, as it is given")


func test_a_cancellation_finds_its_order_where_it_stands_in_the_queue_now() -> void:
	var b: Node = _battle([_spec(0, 800, 600)], {"carried_by": "rider", "pass_down_s": 0.5})
	await _ticks(2)
	var u: Unit = b.unit_by_uid(0)
	for y in [700.0, 1500.0, 1900.0]:
		u.append_order(Order.new_move(Vector2(800, y)))
	b.enqueue_cancel_order([0], 1)
	await _ticks(2)
	u.cancel_order_at(0)   # the first leg is done before the word comes
	await _settle(b)
	assert_eq(u.orders.map(func(o: Order) -> float: return o.target_pos.y), [1900.0])


func test_a_cancellation_drops_only_the_order_it_named() -> void:
	var b: Node = _battle([_spec(0, 800, 600)], {"carried_by": "rider", "pass_down_s": 0.0})
	await _ticks(2)
	var u: Unit = b.unit_by_uid(0)
	var march: Dictionary = {"units": [0], "x": 800.0, "y": 1800.0, "target": -1}
	b._apply_order_cmd(march)
	b.enqueue_cancel_order([0], 0)
	await _ticks(1)
	b._apply_order_cmd(march.merged({"y": 1900.0}, true))
	await _ticks(300)
	assert_eq(b._dispatch.carried.size(), 0, "the cancellation arrived")
	assert_not_null(u.current_order, "and left the later march alone")
	b.enqueue_cancel_order([0], 0)
	await _ticks(300)
	assert_null(u.current_order, "one that names the march he is on ends it")


func test_units_that_act_together_wait_for_the_last_word() -> void:
	var b: Node = _battle([_spec(0, 500, 500), _spec(0, 1100, 500)], {"carried_by": "rider"})
	await _ticks(2)
	b.enqueue_order([0, 1], Vector2.ZERO, 0)   # the second joins the first
	await _ticks(2)
	assert_eq(b._dispatch.carried.size(), 1)
	assert_eq(b._dispatch.carried[0]["bearers"].size(), 2)
	await _ticks(900)
	assert_eq(b.unit_by_uid(0).soldiers, 40, "and they merge once both have it")


func test_a_subcommander_takes_over_without_a_messenger() -> void:
	var b: Node = _battle([_spec(0, 800, 600)], {"carried_by": "rider"})
	await _ticks(1)
	b.enqueue_delegation([0], 0)
	assert_true(b.unit_by_uid(0).is_delegated())


func test_the_enemy_general_opens_with_a_plan_and_then_sends_riders() -> void:
	var b: Node = _battle([_spec(0, 800, 400), _spec(1, 500, 1900), _spec(1, 1100, 1900)],
			{"carried_by": "rider"}, [], false)
	b.ai_doctrine = "defensive"
	await _ticks(60)
	assert_true(b._held_directives.opened)
	assert_eq(b._dispatch.carried.size(), 0, "the opening plan needs no rider")
	var units: Array = b._team_units(1)
	var before: Dictionary = b._held_directives.held.duplicate(true)
	var hold := {"type": Subcommander.DIRECTIVE_HOLD_LINE, "x": 10.0, "y": 10.0}
	var heard: Dictionary = b._directives_heard(units, {1: hold, 2: before.get(2, {})}, [])
	assert_eq(heard.get(1, {}), before.get(1, {}), "his leader still acts on the old word")
	assert_eq(b._dispatch.carried.size(), 1, "one rider, to the one whose task changed")
	b._directives_heard(units, {1: {}, 2: before.get(2, {})}, [])
	assert_eq(b._dispatch.carried.size(), 1, "and no second while the first is on his way")
	assert_eq(b._dispatch.carried[0]["bearers"][0]["by"], RIDER)
	b._dispatch.rules["pass_down_s"] = 0.0
	for _i in range(900):
		b._carry_orders(TICK_S)
		if b._dispatch.carried.is_empty():
			break
	assert_eq(b._held_directives.held[1], hold, "then he has the new one")
	b.unit_by_uid(1).state = Unit.State.FIGHTING
	assert_eq(b._directives_heard(units, {2: before.get(2, {})}, [])[1], hold)
	assert_eq(b._dispatch.carried.size(), 0, "nothing to say to a unit busy fighting")
	b.unit_by_uid(1).cancel_order_at(0)
	b.unit_by_uid(1).state = Unit.State.IDLE
	b._directives_heard(units, {2: before.get(2, {})}, [])
	assert_eq(b._dispatch.carried.size(), 1, "one that stands free is told to go on as it sees fit")


func test_a_general_who_rides_with_a_unit_sends_from_there() -> void:
	var b: Node = _battle([_spec(0, 500, 500), _spec(0, 900, 500)], {"carried_by": "rider"})
	await _ticks(1)
	var post: Vector2 = b._dispatch.posts[0]
	assert_lt(post.y, 500.0, "alone he stands behind his men")
	b.unit_by_uid(1).is_general = true
	await _ticks(2)
	assert_almost_eq(b._dispatch.posts[0].x, b.unit_by_uid(1).position.x, 5.0)


func test_a_general_in_the_ranks_from_the_start_sends_the_first_order_from_there() -> void:
	var seat := func(node: Node) -> void:
		if node is Unit and node.uid == 1:
			node.is_general = true
	get_tree().node_added.connect(seat)
	var b: Node = _battle([_spec(0, 500, 500), _spec(0, 1200, 500)], {"carried_by": "rider"})
	get_tree().node_added.disconnect(seat)
	assert_almost_eq(b._dispatch.posts[0].x, 1200.0, 5.0, "before a single tick has passed")


func test_marching_men_carry_the_word_with_them_and_pass_it_on() -> void:
	var b: Node = _battle([_spec(0, 600, 500), _spec(0, 900, 500)],
			{"carried_by": "word_along_line", "pass_down_s": 0.0})
	await _ticks(2)
	b._dispatch.posts[0] = Vector2(450, 500)
	b._apply_order_cmd({"units": [0, 1], "x": 750.0, "y": 2200.0, "target": -1})
	b.enqueue_formation([1], Unit.FORMATION_SQUARE)
	await _ticks(124)
	assert_eq(b._dispatch.carried[0]["bearers"][0]["in"], 0, "the nearer unit has it after one shout")
	await _settle(b, 1500)
	assert_eq(b._dispatch.carried.size(), 0)
	assert_eq(b.unit_by_uid(1).formation_mode, Unit.FORMATION_SQUARE)
	assert_not_null(b.unit_by_uid(0).current_order, "and they were still on the march")


func test_an_order_then_a_delegation_in_one_tick_leaves_the_unit_delegated() -> void:
	for target in [-1, BattleScript.ORDER_APPEND_WAYPOINT]:
		var b: Node = _battle([_spec(0, 800, 600)], {"carried_by": "rider"})
		await _ticks(1)
		b.enqueue_order([0], Vector2(800, 1200), target)
		b.enqueue_delegation([0], 0)
		await _ticks(2)
		assert_true(b.unit_by_uid(0).is_delegated(), "as it is on replay")
		b.free()


func test_the_word_passes_between_blocks_that_stand_close_and_to_one_side() -> void:
	for aside in [40.0, 90.0, 130.0]:
		var b: Node = _battle([_spec(0, 800, 600, "Infantry", 120), _spec(0, 800 + aside, 720, "Infantry", 120),
				_spec(0, 800 + 3.0 * aside, 900, "Infantry", 120)], {"carried_by": "word_along_line", "pass_down_s": 0.0})
		await _ticks(2)
		b.enqueue_formation([2], Unit.FORMATION_TIGHT)
		await _settle(b, 2400)
		assert_eq(b._dispatch.carried.size(), 0, "the word gets there, %d aside" % aside)
		b.free()
	# The next unit's middle inside the reach of the one that has the word.
	var close: Node = _battle([_spec(0, 800, 600, "Infantry", 120), _spec(0, 860, 640, "Infantry", 120)],
			{"carried_by": "word_along_line"})
	await _ticks(1)
	var units: Array = [close.unit_by_uid(0), close.unit_by_uid(1)]
	var bearer: Dictionary = OrderBearer.make(1, OrderCarriage.Reading.WORD_ALONG_LINE, units[1].position)
	bearer.merge({"in": 0, "stood": units[0].position, "via": 1}, true)
	for _i in range(125):
		WordAlongLine.step(bearer, units[1], units, close.order_carriage, TICK_S)
	assert_gt(float(bearer["wait"]), 0.0, "it is handed over, not held there")


func test_men_in_the_line_run_the_word_over_a_gap_too_wide_to_shout_across() -> void:
	var b: Node = _battle([_spec(0, 500, 600), _spec(0, 700, 600)], {"carried_by": "word_along_line", "shout_m": 8.0})
	await _ticks(1)
	var units: Array = [b.unit_by_uid(0), b.unit_by_uid(1)]
	var bearer: Dictionary = OrderBearer.make(1, OrderCarriage.Reading.WORD_ALONG_LINE, units[0].position)
	bearer.merge({"in": 0, "stood": units[0].position}, true)
	units[1].position.x = 1400.0
	OrderBearer.step(bearer, units[1], units, b.order_carriage, TICK_S)
	assert_true(bearer["on_foot"], "there is no horse in the line")
	var from: Vector2 = bearer["at"]
	OrderBearer.step(bearer, units[1], units, b.order_carriage, 1.0)
	assert_almost_eq(from.distance_to(bearer["at"]), float(b.order_carriage["runner_speed"]), 0.1)


func test_a_wide_unit_takes_longer_to_be_told() -> void:
	var b: Node = _battle([_spec(0, 500, 600), _spec(0, 1000, 600, "Infantry", 200)], {"carried_by": "rider"})
	await _ticks(1)
	var wide: Unit = b.unit_by_uid(1)
	assert_eq(OrderBearer.pass_down(b.unit_by_uid(0), b.order_carriage), 6.0)
	wide.set_frontage(100)
	var half_m: float = wide._formation_local_half_extents().x / WorldScale.WU_PER_M
	assert_gt(half_m, 40.0)
	assert_eq(OrderBearer.pass_down(wide, b.order_carriage), 6.0 + 2.0 * (ceilf(half_m / 20.0) - 1.0))


func test_what_overtakes_an_order_takes_only_its_own_part_of_it() -> void:
	var b: Node = _battle([_spec(0, 800, 600), _spec(0, 1000, 600)], {"carried_by": "rider"})
	await _ticks(1)
	var u: Unit = b.unit_by_uid(0)
	var standing := OrderStanding.new()
	var arrives := func(seq: int, cmd: Dictionary) -> Dictionary:
		cmd["units"] = [0]
		var order: Dictionary = {"seq": seq, "friend": -1, "cmd": cmd}
		return cmd if standing.holds(order, b.unit_by_uid) else {}
	arrives.call(5, {"target": BattleScript.ORDER_FRONTAGE_ONLY, "frontage": 12})
	arrives.call(6, {"target": BattleScript.ORDER_STANCE_ONLY, "mode": BattleScript.OrderMode.HOLD})
	assert_eq(arrives.call(1, {"target": BattleScript.ORDER_NUDGE, "frontage": 2})["frontage"], 2, "a step stays a step")
	assert_false(arrives.call(2, {"target": -1, "face": 0.0, "frontage": 9}).has("frontage"))
	assert_true(arrives.call(3, {"target": 1, "mode": BattleScript.OrderMode.SUPPORT}).is_empty(), "no guard duty now")
	u.state = Unit.State.FIGHTING
	u.order_mode = BattleScript.OrderMode.CHASE
	arrives.call(9, {"target": BattleScript.ORDER_DISENGAGE_SACRIFICE})
	assert_false(arrives.call(8, {"target": -1}).is_empty(), "a break off he will not do overtakes nothing")


func test_an_older_attack_leaves_a_newer_stance_alone() -> void:
	var b: Node = _battle([_spec(0, 600, 600), _spec(0, 1000, 600), _spec(1, 800, 2200)],
			{"carried_by": "rider", "pass_down_s": 0.5})
	await _ticks(2)
	b.enqueue_order([0, 1], Vector2(800, 2200), 2, BattleScript.OrderMode.NORMAL,
			BattleScript.GroupAttackMode.DISTRIBUTED)
	await _ticks(2)
	assert_eq(b._dispatch.carried[0]["bearers"].size(), 2, "one order for both, who wait for each other")
	b._dispatch.carried[0]["bearers"][1]["at"] = Vector2(1000, 2300)
	b.enqueue_stance([0], BattleScript.OrderMode.HOLD)
	await _settle(b)
	assert_eq(b.unit_by_uid(0).order_mode, BattleScript.OrderMode.HOLD)
	assert_eq(b.unit_by_uid(1).order_mode, BattleScript.OrderMode.NORMAL)
	assert_eq(b.unit_by_uid(0).target_enemy, b.unit_by_uid(2), "he attacks all the same")


func test_break_off_does_not_stop_the_march_of_men_who_are_not_fighting() -> void:
	var b: Node = _battle([_spec(0, 800, 600)], {"carried_by": "flag"})
	await _ticks(2)
	b.enqueue_order([0], Vector2(800, 1400), -1)
	b.enqueue_disengage([0])
	await _settle(b)
	assert_not_null(b.unit_by_uid(0).current_order)


func test_toggles_and_the_grip_count_from_the_last_order() -> void:
	var b: Node = _battle([_spec(0, 800, 600, "Infantry", 40)], {"carried_by": "rider"})
	await _ticks(2)
	var u: Unit = b.unit_by_uid(0)
	var sm: Node = b._selection
	sm._selected.assign([u])
	var relief: bool = u.rank_relief
	var weapon: int = u.weapon_type_id
	sm._toggle_rank_relief()
	assert_eq(b.ordered_rank_relief(u), not relief)
	sm._toggle_rank_relief()
	assert_eq(b.ordered_rank_relief(u), relief)
	sm._toggle_weapon()
	assert_eq(b.ordered_weapon(u), u.sidearm_type_id)
	sm._toggle_weapon()
	assert_eq(b.ordered_weapon(u), u.spawn_weapon_type_id)
	assert_eq(u.weapon_type_id, weapon, "no man has heard yet")
	var files: int = UnitFormation.frontage(u)
	b.enqueue_frontage([0], 1)
	sm._begin_resize(u, UnitFormation.Anchor.RIGHT)
	sm._finish_resize()
	assert_eq(b.ordered_frontage(u), files + 1, "a grip let go where it was asks for nothing")


func test_a_width_that_a_later_attack_overtook_is_not_counted_from() -> void:
	var b: Node = _battle([_spec(0, 800, 600, "Infantry", 40), _spec(1, 800, 2200)], {"carried_by": "flag"})
	await _ticks(2)
	var u: Unit = b.unit_by_uid(0)
	var files: int = UnitFormation.frontage(u)
	b.enqueue_form_up([0], Vector2(800, 900), PI / 2.0, 15)
	await _ticks(2)
	assert_eq(b.ordered_frontage(u), 15)
	b.enqueue_order([0], Vector2(800, 2200), 1)
	await _ticks(3)
	assert_eq(b.ordered_frontage(u), files, "the flag was seen before the rider came")


func test_the_enemy_general_lets_go_of_a_guard_once_the_fight_is_over() -> void:
	var b: Node = _battle([_spec(0, 800, 600), _spec(0, 1000, 600)], {"carried_by": "rider"})
	await _ticks(1)
	var guard: Unit = b.unit_by_uid(0)
	var ward: Unit = b.unit_by_uid(1)
	var told := {"type": Subcommander.DIRECTIVE_SUPPORT, "ward_uid": 1}
	guard.support_target = ward
	ward.state = Unit.State.FIGHTING
	assert_true(HeldDirectives._busy(guard, told))
	ward.state = Unit.State.IDLE
	assert_false(HeldDirectives._busy(guard, told))
	guard.state = Unit.State.FIGHTING
	assert_true(HeldDirectives._busy(guard, told))
	assert_false(HeldDirectives._busy(guard, {"type": SkirmisherScreen.DIRECTIVE_WITHDRAW}))
	guard.support_target = null


func _state(b: Node) -> String:
	var out: Array = []
	for u in b._team_units(0) + b._team_units(1):
		out.append([u.uid, u.position, u.facing, u.soldiers, u.state, u._sim_soldier_pos])
	return var_to_str(out)


func test_a_rider_who_comes_at_a_wide_front_slantwise_tells_it_when_he_is_there() -> void:
	var wide: Dictionary = _spec(0, 800, 900, "Infantry", 120)
	wide["frontage"] = 60
	var b: Node = _battle([wide, _spec(1, 800, 2200)], {"carried_by": "rider"})
	await _ticks(1)
	var u: Unit = b.unit_by_uid(0)
	assert_gt(u._formation_local_half_extents().x, 500.0, "precondition: a front over a thousand wide")
	assert_almost_eq(OrderBearer.gap_to(Vector2(350, 400), u), 500.0 - u._formation_local_half_extents().y, 1.0,
			"the nearest man is straight ahead of him")
	b._dispatch.posts[0] = Vector2(350, 400)
	b._give_order({"units": [0], "x": 800.0, "y": 1400.0, "target": -1})
	var told_from := Vector2.INF
	for _i in range(900):
		await get_tree().physics_frame
		if b._dispatch.carried.is_empty():
			break
		var bearer: Dictionary = b._dispatch.carried[0]["bearers"][0]
		if bearer["wait"] > 0.0:
			told_from = bearer["at"]
			break
	assert_lt(absf(told_from.y - u.position.y), u._formation_local_half_extents().y + 15.0,
			"he is at the rear rank when he tells them, not %s" % told_from)


func test_a_battle_whose_orders_travel_replays_tick_for_tick_and_rewinds() -> void:
	for by in ["rider", "word_along_line", "trumpet", "trumpet_to_all", "all_means"]:
		await _replays_and_rewinds(by)


func _replays_and_rewinds(by: String) -> void:
	var specs: Array = [_spec(0, 600, 700), _spec(0, 1000, 700), _spec(1, 600, 1100), _spec(1, 1000, 1100)]
	var block: Dictionary = {"carried_by": by, "pass_down_s": 1.0}
	Replay.forced_seed = 4242
	var b: Node = _battle(specs, block, [], false)
	var states: Dictionary = {}
	for i in range(420):
		if i == 20:
			b.enqueue_order([0, 1], Vector2(800, 900), -1)
		elif i == 100:
			b.enqueue_order([0], Vector2.ZERO, 2)
		elif i == 110:
			b.enqueue_cancel_order([1], 0)
		elif i == 160:
			b.enqueue_order([0, 1], Vector2.ZERO, 3)
		elif i == 200:
			b.enqueue_formation([1], Unit.FORMATION_SQUARE)
		await get_tree().physics_frame
		states[b.current_tick()] = _state(b)
	var path: String = Replay.save("Test", b.current_tick())
	b.free()
	await get_tree().physics_frame
	assert_true(Replay.start_playback(path))
	assert_eq(Replay.map["orders"], block)
	b = load("res://scenes/Battle.tscn").instantiate()
	b.scenario = specs
	b.replay_snapshot_interval_ticks = 60
	add_child_autofree(b)
	var parted: int = await _first_difference(b, states, 420)
	assert_eq(parted, -1, "every tick matches the battle: " + by)
	b.seek_to_tick(60)   # the riders of the first order are on their way
	assert_gt(b._dispatch.carried.size(), 0, "a rewind puts them back on the road")
	parted = await _first_difference(b, states, 300)
	assert_eq(parted, -1, "and it plays out the same again: " + by)
	b.free()
	Replay.reset()


func _first_difference(b: Node, states: Dictionary, ticks: int) -> int:
	for _i in range(ticks):
		await get_tree().physics_frame
		var t: int = b.current_tick()
		if states.has(t) and states[t] != _state(b):
			return t
	return -1


func test_at_once_is_the_default_and_records_nothing() -> void:
	var b: Node = load("res://scenes/Battle.tscn").instantiate()
	add_child_autofree(b)
	await _ticks(1)
	assert_null(b._dispatch)
	assert_true(Replay.map.is_empty())


func test_a_map_names_how_orders_travel_and_rejects_nonsense() -> void:
	assert_true(BattleMap.parse({"orders": {"carried_by": "pigeon"}}).has("error"))
	assert_true(BattleMap.parse({"orders": {}}).has("error"))
	assert_true(BattleMap.parse({"orders": {"carried_by": "rider", "pass_down_s": -1}}).has("error"))
	assert_true(BattleMap.parse({"orders": {"carried_by": "rider", "luck": 1}}).has("error"))
	assert_true(BattleMap.parse({"orders": {"carried_by": "rider", "rider_speed_mps": 0}}).has("error"))
	assert_true(BattleMap.parse({"orders": {"carried_by": "flag", "shout_m": 0}}).has("error"))


func test_the_layer_draws_the_players_own_riders_under_fog() -> void:
	var b: Node = _battle([_spec(0, 800, 600)], {"carried_by": "rider"})
	await _ticks(1)
	b._give_order({"units": [0], "x": 800.0, "y": 1200.0, "target": -1})
	b._dispatch.carried.append({"seq": 9, "team": 1, "friend": -1, "cmd": {}, "keep_stance": [],
			"bearers": [OrderBearer.make(0, RIDER, Vector2.ZERO)]})
	b._messengers.show_orders(b._dispatch.carried, b.unit_by_uid, -1)
	assert_eq(b._messengers.marks().size(), 2)
	b._messengers.show_orders(b._dispatch.carried, b.unit_by_uid, 0)
	assert_eq(b._messengers.marks().size(), 1)
	b._messengers.queue_redraw()
	await get_tree().process_frame
