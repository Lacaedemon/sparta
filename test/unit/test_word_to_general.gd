extends GutTest
## News carried back to a general (WordToGeneral): the enemy's general plans on a foe only once he has
## been told of him, and a unit's change to an order reaches its general when the rider does.

const TICK_S := 1.0 / 60.0
const FIELD := [1600, 2400]
const FAR_LEFT := Vector2(300, 300)


func after_each() -> void:
	Settings.set_fog_of_war_session(false)
	Replay.reset()
	Replay.forced_seed = -1


func _spec(team: int, x: float, y: float) -> Dictionary:
	return {"team": team, "type": "Infantry", "x": x, "y": y, "count": 20}


## A battle under fog, its orders carried `by`, with nothing yet moved on its first tick.
func _battle(specs: Array, by: String = "rider", fog: bool = true, drill: bool = false) -> Node:
	Settings.set_fog_of_war_session(fog)
	Replay.forced_seed = 1712
	var map: Dictionary = BattleMap.parse({"field": FIELD, "terrain": [], "orders": {"carried_by": by}})
	assert_false(map.has("error"), str(map.get("error", "")))
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.drill_mode = drill
	battle.scenario = specs
	battle.field = map["field"]
	battle.terrain = map["terrain"]
	battle.order_carriage = map["orders"]
	add_child_autofree(battle)
	while battle.current_tick() < 1:
		await get_tree().physics_frame
	return battle


## Two of the enemy's units, 1 well out to the right of 0, his general behind 0, and a foe (2) out of sight.
func _out_of_sight() -> Node:
	var b: Node = await _battle([_spec(1, 300, 1900), _spec(1, 1300, 1900), _spec(0, 1300, 300)])
	b.set_physics_process(false)   # each test takes its own steps
	b._dispatch.posts[1] = Vector2(300, 2150)
	assert_true(b._word.opened, "the general has looked once, as the battle opened")
	return b


func _known(b: Node) -> bool:
	return b._known_to_enemy_general(b._ai_perceptible_units(1)).has(b.unit_by_uid(2))


## Carry orders and news until no rider is out, and give how many ticks that took.
func _ride_out(b: Node, limit: int = 1200) -> int:
	for i in range(limit):
		if b._word.riders.is_empty():
			return i
		b._carry_orders(TICK_S)
	return -1


func test_the_enemy_general_knows_of_a_foe_only_once_the_rider_is_in() -> void:
	var b: Node = await _out_of_sight()
	b.unit_by_uid(2).position = Vector2(1300, 1700)
	assert_true(b._ai_perceptible_units(1).has(b.unit_by_uid(2)), "his unit sees the foe at once")
	assert_false(_known(b), "and he does not know yet")
	assert_eq(b._word.riders.size(), 1)
	assert_eq(b._word.riders[0]["from"], 1, "the unit that sees the foe sends the man")
	_known(b)
	assert_eq(b._word.riders.size(), 1, "one man is enough")
	# Some 1,000 wu less a shout, at 11.1 m/s: under three seconds, and two more to tell it.
	assert_between(await _ride_out(b), 180, 360)
	assert_true(_known(b), "now he has been told")


func test_a_foe_lost_to_sight_is_news_again_when_it_shows() -> void:
	var b: Node = await _out_of_sight()
	b.unit_by_uid(2).position = Vector2(1300, 1700)
	_known(b)
	_ride_out(b)
	assert_true(_known(b))
	b.unit_by_uid(2).position = FAR_LEFT
	assert_false(_known(b))
	b.unit_by_uid(2).position = Vector2(1300, 1700)
	assert_false(_known(b))
	assert_eq(b._word.riders.size(), 1)


func test_what_he_sees_himself_needs_no_rider() -> void:
	var b: Node = await _out_of_sight()
	b.unit_by_uid(2).position = b._dispatch.posts[1] + Vector2(100, 0)
	assert_true(_known(b))
	assert_true(b._word.riders.is_empty())


func test_what_was_in_view_at_the_start_needs_no_rider() -> void:
	var b: Node = await _battle([_spec(1, 300, 1900), _spec(1, 1300, 1900), _spec(0, 1300, 1650)])
	assert_true(b._word.told.has(2))
	assert_true(b._word.riders.is_empty())


func test_without_fog_or_with_orders_at_once_he_knows_all_his_units_see() -> void:
	var b: Node = await _battle([_spec(1, 300, 1900), _spec(0, 1300, 300)], "rider", false)
	assert_eq(b._known_to_enemy_general(b._ai_perceptible_units(1)), b._ai_perceptible_units(1))
	b.free()
	b = await _battle([_spec(1, 300, 1900), _spec(0, 1300, 300)], "at_once")
	assert_eq(b._known_to_enemy_general(b._ai_perceptible_units(1)), b._ai_perceptible_units(1))


func test_the_nearest_unit_that_sees_the_foe_sends_the_man() -> void:
	var b: Node = await _battle([_spec(1, 1000, 1900), _spec(1, 1200, 1900), _spec(0, 1300, 300)])
	b.set_physics_process(false)
	b._dispatch.posts[1] = Vector2(300, 2150)
	b.unit_by_uid(2).position = Vector2(1210, 1700)
	_known(b)
	assert_eq(b._word.riders[0]["from"], 1)


func test_a_units_change_to_an_order_reaches_the_player_with_the_rider() -> void:
	var b: Node = await _battle([_spec(0, 1300, 600)], "rider", false, true)
	b.set_physics_process(false)
	b._dispatch.posts[0] = Vector2(300, 300)
	b._hud._flash_label.text = ""
	var u: Unit = b.unit_by_uid(0)
	var outcome := OrderOutcomeReport.create(u, Vector2(900, 900), u.position,
			OrderOutcomeReport.Reason.REFUSED_HOLD)
	b._on_unit_order_outcome(outcome)
	assert_eq(b._hud._flash_label.text, "", "he has not heard yet")
	assert_between(await _ride_out(b), 200, 420)
	assert_eq(b._hud._flash_label.text, outcome.message())


func test_a_delegated_unit_tells_its_subcommander_at_once() -> void:
	var b: Node = await _battle([_spec(0, 1300, 600)], "rider", false, true)
	b.set_physics_process(false)
	var u: Unit = b.unit_by_uid(0)
	u.player_group_id = 1
	b._on_unit_order_outcome(OrderOutcomeReport.create(u, Vector2(900, 900), u.position,
			OrderOutcomeReport.Reason.REFUSED_HOLD))
	assert_true(b._word.riders.is_empty())
	assert_not_null(b.ai_report_inbox.latest(0))


func test_the_layer_shows_the_players_own_news_only_under_fog() -> void:
	var b: Node = await _out_of_sight()
	b.unit_by_uid(2).position = Vector2(1300, 1700)
	_known(b)
	b._messengers.show_orders([], b.unit_by_uid, -1, b._word.riders, b._dispatch.posts)
	assert_eq(b._messengers.marks().size(), 1)
	b._messengers.show_orders([], b.unit_by_uid, 0, b._word.riders, b._dispatch.posts)
	assert_eq(b._messengers.marks().size(), 0, "the player does not see the enemy's riders")


func _state(b: Node) -> String:
	var out: Array = [b._word.to_snapshot_dict()]
	for u in b._team_units(0) + b._team_units(1):
		out.append([u.uid, u.position, u.state, u._sim_soldier_pos])
	return var_to_str(out)


func test_a_battle_with_news_on_the_road_replays_and_rewinds_the_same() -> void:
	var specs: Array = [_spec(1, 300, 1500), _spec(1, 1300, 1500), _spec(0, 1300, 1160)]
	var b: Node = await _battle(specs)
	b._dispatch.posts[1] = Vector2(300, 2000)
	b.enqueue_order([2], Vector2(1300, 1450), -1)   # he marches into the right-hand unit's sight
	var states: Dictionary = {}
	var on_the_road: int = -1
	var snap: Dictionary = {}
	for _i in range(600):
		await get_tree().physics_frame
		states[b.current_tick()] = _state(b)
		if on_the_road < 0 and not b._word.riders.is_empty():
			on_the_road = b.current_tick()
			snap = b.capture_snapshot()
	assert_gt(on_the_road, 0, "a rider did set out")
	if on_the_road < 0:
		return
	b.restore_snapshot(snap)
	assert_eq(_state(b), states[on_the_road])
	for _i in range(600 - on_the_road):
		await get_tree().physics_frame
		assert_eq(_state(b).hash(), str(states.get(b.current_tick(), "")).hash(), "tick %d" % b.current_tick())
