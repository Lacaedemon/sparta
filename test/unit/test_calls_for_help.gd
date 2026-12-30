extends GutTest
## An officer whose men give way asks his general for help, and hears yes or no (CallsForHelp).

const TICK_S := 1.0 / 60.0

var _nobody := func(_u: Unit) -> bool: return false


func after_each() -> void:
	Settings.set_fog_of_war_session(false)
	Replay.reset()
	Replay.forced_seed = -1


func _unit(uid: int, pos: Vector2, morale: float = 100.0, state: int = Unit.State.IDLE) -> Unit:
	var u := Unit.new()
	add_child_autofree(u)
	u.uid = uid
	u.position = pos
	u.facing = Vector2.UP
	u.team = 1
	u.soldiers = 20
	u.morale = morale
	u.state = state
	return u


func _wavering(uid: int, pos: Vector2, morale: float = 30.0) -> Unit:
	return _unit(uid, pos, morale, Unit.State.FIGHTING)


# --- who asks ------------------------------------------------------------------------------------

func test_one_asks_who_fights_wavers_and_sees_no_help() -> void:
	var calls := CallsForHelp.new()
	var asker := _wavering(1, Vector2.ZERO)
	var steady := _wavering(2, Vector2(100, 0), 60.0)
	var idle := _unit(3, Vector2(200, 0), 30.0)
	assert_eq(calls.callers([asker, steady, idle], _nobody), [asker])
	assert_eq(CallsForHelp.new().callers([asker], func(_u: Unit) -> bool: return true), [],
			"with a friend at hand he does not ask")


func test_he_asks_once_and_again_only_when_refused_and_much_worse_off() -> void:
	var calls := CallsForHelp.new()
	var u := _wavering(1, Vector2.ZERO, 30.0)
	assert_eq(calls.callers([u], _nobody).size(), 1)
	u.morale = 10.0
	assert_eq(calls.callers([u], _nobody), [], "he waits for his answer")
	calls.hear(1, CallsForHelp.DIRECTIVE_COMING)
	assert_eq(calls.callers([u], _nobody), [], "help is coming")
	calls.hear(1, CallsForHelp.DIRECTIVE_NO)
	u.morale = 16.0
	assert_eq(calls.callers([u], _nobody), [], "not yet half of what it was")
	u.morale = 15.0
	assert_eq(calls.callers([u], _nobody), [u])
	assert_eq(calls.callers([u], _nobody), [], "and now he waits again")


func test_a_fight_that_eases_for_a_moment_is_no_new_fight() -> void:
	var calls := CallsForHelp.new()
	var u := _wavering(1, Vector2.ZERO)
	calls.callers([u], _nobody)
	u.state = Unit.State.MOVING
	calls.callers([u], _nobody)
	u.state = Unit.State.FIGHTING
	assert_eq(calls.callers([u], _nobody), [])
	u.morale = 50.0
	calls.callers([u], _nobody)
	assert_true(calls.asked.is_empty(), "his men have taken heart: it is over")
	u.morale = 30.0
	assert_eq(calls.callers([u], _nobody), [u])


func test_an_answer_that_comes_too_late_does_no_harm() -> void:
	var calls := CallsForHelp.new()
	var u := _wavering(1, Vector2.ZERO)
	calls.hear(1, CallsForHelp.DIRECTIVE_NO)
	assert_eq(calls.callers([u], _nobody), [u])


# --- whom the general sends ----------------------------------------------------------------------

func test_he_sends_the_nearest_fresh_unit_and_no_unit_to_two() -> void:
	var calls := CallsForHelp.new()
	var asker := _wavering(1, Vector2.ZERO)
	var far := _unit(4, Vector2(0, 900))
	var near := _unit(5, Vector2(0, 500))
	var tired := _unit(6, Vector2(0, 300), 20.0)
	var fighting := _unit(7, Vector2(0, 200), 100.0, Unit.State.FIGHTING)
	var reserve: Array = [far, near, tired, fighting]
	assert_eq(calls.helper_for(asker, reserve, 50.0), near)
	calls.send(near, asker, 140.0)
	assert_eq(calls.helper_for(_wavering(2, Vector2(300, 0)), reserve, 50.0), far)
	assert_null(calls.helper_for(asker, [near, tired, fighting], 50.0))


func test_he_refuses_one_who_can_hold_on() -> void:
	var fresh: Array = [_unit(5, Vector2(0, 500))]
	var asker := _wavering(1, Vector2.ZERO, 32.0)
	assert_null(CallsForHelp.new().helper_for(asker, fresh, 30.0))
	asker.morale = 29.0
	assert_not_null(CallsForHelp.new().helper_for(asker, fresh, 30.0))


func test_the_one_sent_goes_square_behind_the_one_that_asked() -> void:
	var calls := CallsForHelp.new()
	var asker := _wavering(1, Vector2(500, 500))
	var helper := _unit(5, Vector2(1200, 900))
	calls.callers([asker, helper], _nobody)
	calls.send(helper, asker, 140.0)
	var directives: Dictionary = {5: {"type": "something else"}, 9: {}}
	calls.over(directives)
	var seen: Dictionary = FollowsInReserve.as_seen(helper, directives[5], [asker, helper])
	assert_lt(Vector2(seen["x"], seen["y"]).distance_to(Vector2(500, 640)), 0.01)
	assert_eq(directives[9], {}, "nobody else is told anything")


func test_the_errand_ends_with_the_first_blow_or_when_there_is_nobody_to_help() -> void:
	var asker := _wavering(1, Vector2(500, 500))
	var helper := _unit(5, Vector2(500, 900))
	for ends: Callable in [
			func() -> void: helper.state = Unit.State.FIGHTING,
			func() -> void: asker.morale = 80.0]:
		var calls := CallsForHelp.new()
		asker.morale = 30.0
		helper.state = Unit.State.IDLE
		calls.callers([asker, helper], _nobody)
		calls.send(helper, asker, 140.0)
		calls.callers([asker, helper], _nobody)
		assert_eq(calls.sent.size(), 1)
		ends.call()
		calls.callers([asker, helper], _nobody)
		assert_true(calls.sent.is_empty())


func test_he_may_ask_again_when_the_one_sent_is_lost() -> void:
	var calls := CallsForHelp.new()
	var asker := _wavering(1, Vector2(500, 500))
	calls.callers([asker], _nobody)
	calls.send(_unit(5, Vector2(500, 900)), asker, 140.0)
	asker.morale = 12.0
	assert_eq(calls.callers([asker], _nobody), [asker], "no unit 5 is left among his side")


# --- in a battle ---------------------------------------------------------------------------------

## The enemy's line of two, 1 and 2, his reserve 3 far behind them, and a foe (0) by unit 1.
func _start(by: String, doctrine: String = "aggressive") -> Node:
	Settings.set_fog_of_war_session(false)
	Replay.forced_seed = 1712
	var map: Dictionary = BattleMap.parse({"field": [2400, 2400], "terrain": [], "orders": {"carried_by": by}})
	assert_false(map.has("error"), str(map.get("error", "")))
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.field = map["field"]
	battle.terrain = map["terrain"]
	battle.order_carriage = map["orders"]
	battle.ai_doctrine = doctrine
	battle.scenario = [{"team": 0, "type": "Infantry", "x": 600, "y": 1000, "count": 40},
			{"team": 1, "type": "Infantry", "x": 600, "y": 1100, "count": 40},
			{"team": 1, "type": "Infantry", "x": 1000, "y": 1100, "count": 40},
			{"team": 1, "type": "Infantry", "x": 1100, "y": 1450, "count": 40}]
	add_child_autofree(battle)
	while battle.current_tick() < 1:
		await get_tree().physics_frame
	battle.set_physics_process(false)   # each test takes its own steps
	return battle


## Have unit 1's officer ask, with the general's answer `threshold`. Returns the unit.
func _ask(b: Node, reserve: Array, threshold: float) -> Unit:
	var asker: Unit = b.unit_by_uid(1)
	asker.state = Unit.State.FIGHTING
	asker.morale = 30.0
	b._hear_pleas(b._team_units(1), reserve, threshold)
	return asker


func test_where_orders_arrive_at_once_so_do_the_plea_and_the_answer() -> void:
	var b: Node = await _start("at_once")
	assert_null(b._dispatch, "setup")
	_ask(b, [b.unit_by_uid(3)], 50.0)
	assert_eq(int(b._calls[1].sent[1]["by"]), 3)
	assert_false(b._calls[1].refused.has(1))
	b = await _start("at_once")
	_ask(b, [], 50.0)
	assert_true(b._calls[1].refused.has(1), "with nobody to send he says no")


func test_where_orders_travel_the_plea_and_the_answer_ride() -> void:
	var b: Node = await _start("rider")
	b._dispatch.posts[1] = Vector2(1000, 2200)
	_ask(b, [], 50.0)
	assert_eq(b._word.riders.size(), 1)
	assert_true(b._calls[1].pleas.is_empty(), "the general has not heard yet")
	for i in 1200:
		if b._word.riders.is_empty():
			break
		b._carry_orders(TICK_S)
	assert_eq(b._calls[1].pleas, [1])
	b._hear_pleas(b._team_units(1), [], 50.0)
	assert_false(b._calls[1].refused.has(1), "the answer is on its way")
	var kept: Dictionary = b.capture_snapshot()
	for i in 1200:
		if b._calls[1].refused.has(1):
			break
		b._carry_orders(TICK_S)
	assert_true(b._calls[1].refused.has(1), "now he knows")
	assert_false(b._held_directives.held.get(1, {}).get("type", "") == CallsForHelp.DIRECTIVE_NO,
			"an answer is not an order")
	b.restore_snapshot(kept)
	assert_true(b._calls[1].asked.has(1), "a snapshot keeps his plea")
	assert_false(b._calls[1].refused.has(1), "as it stood then")


## The whole way: the reserve comes up behind the unit in trouble and takes over its fight.
func test_the_reserve_comes_and_relieves_him() -> void:
	var b: Node = await _start("at_once", "cautious")
	b.set_physics_process(true)
	var asker: Unit = b.unit_by_uid(1)
	var helper: Unit = b.unit_by_uid(3)
	var sent_from := 0.0
	var relieved: bool = false
	while b.current_tick() < 2100 and not relieved:
		if asker.state == Unit.State.FIGHTING:
			asker.morale = 25.0
			b.unit_by_uid(0).morale = 100.0
		if sent_from == 0.0 and b._calls[1].sent.has(1):
			sent_from = helper.position.distance_to(asker.position)
		relieved = UnitRelief.relieves(helper, asker)
		await get_tree().physics_frame
	assert_gt(sent_from, UnitLeader.RELIEF_CALL_RANGE, "he was too far off to be called over")
	assert_true(relieved, "he takes over the fight")


## Before, he turned back at once to the foe he was being relieved of.
func test_a_unit_being_relieved_is_left_to_fall_back() -> void:
	var tired := _unit(1, Vector2(500, 500), 20.0, Unit.State.MOVING)
	var fresh := _unit(2, Vector2(500, 600))
	var foe := _unit(3, Vector2(500, 300))
	foe.team = 0
	assert_eq(UnitLeader.decide(tired, [tired, fresh, foe])["target"], 3)
	var relief := Order.new_relief(tired.uid)
	fresh.set_current_order(relief)
	relief.friendly_target = tired
	assert_eq(UnitLeader.decide(tired, [tired, fresh, foe]), {})


func test_the_players_officer_asks_him_and_stops_once_help_is_sent() -> void:
	var b: Node = await _start("at_once")
	var asker: Unit = b.unit_by_uid(0)
	asker.state = Unit.State.FIGHTING
	asker.morale = 30.0
	b._players_officers_ask(b._team_units(0))
	assert_string_contains(b.get_node("HUD")._flash_label.text, "send us help")
	assert_string_contains(b.get_node("HUD")._flash_label.text, asker.unit_name)
	asker.morale = 15.0
	var friend := _unit(77, Vector2(600, 700))
	friend.team = 0
	friend.support_target = asker
	assert_true(UnitLeader.has_help_on_the_way(asker, [friend]))
	b._players_officers_ask([asker, friend])
	assert_eq(b._calls[0].asked[asker.uid], 30.0, "help is on its way: he does not ask again")
	friend.support_target = null
	b._players_officers_ask([asker, friend])
	assert_eq(b._calls[0].asked[asker.uid], 15.0, "nobody came, and he is far worse off")


func test_where_orders_travel_the_players_officer_sends_a_rider() -> void:
	var b: Node = await _start("rider")
	var asker: Unit = b.unit_by_uid(0)
	asker.state = Unit.State.FIGHTING
	asker.morale = 30.0
	b._players_officers_ask(b._team_units(0))
	assert_eq(b._word.riders.size(), 1)
	assert_string_contains(b._word.riders[0]["say"], "send us help")


func test_an_order_to_follow_the_same_unit_from_elsewhere_is_news() -> void:
	var a := {"type": FollowsInReserve.DIRECTIVE, "ward_uid": 1, "from_x": 400.0, "from_y": 140.0}
	assert_true(HeldDirectives.differs(a, a.merged({"from_x": 0.0}, true), 60.0))
	assert_false(HeldDirectives.differs(a, a.merged({"from_x": 380.0}, true), 60.0))
