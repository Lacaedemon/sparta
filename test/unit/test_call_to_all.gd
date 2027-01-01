extends GutTest
## A trumpet call that every unit in earshot obeys and sounds on (CallToAll,
## OrderCarriage.Reading.TRUMPET_TO_ALL): who hears it and when, and what each does on it.

const BattleScript = preload("res://scripts/Battle.gd")
const TRUMPET := OrderCarriage.Reading.TRUMPET
const RIDER := OrderCarriage.Reading.RIDER
## A hill between the general at POST and the unit at (1300, 700), but not between it and (800, 700).
const HILL := {"rect": [960, 300, 60, 300], "type": "hill", "kind": "block"}
const POST := Vector2(700, 300)


func after_each() -> void:
	Replay.reset()
	Replay.forced_seed = -1


func _spec(team: int, x: float, y: float, type: String = "Infantry") -> Dictionary:
	return {"team": team, "type": type, "x": x, "y": y, "count": 20}


## Three units of the player's, the third far to the right, and two of the enemy's, one before each side.
func _battle(patches: Array = [], orders: Dictionary = {}) -> Node:
	var map: Dictionary = BattleMap.parse({"field": [2400, 2400], "terrain": patches,
			"orders": {"carried_by": "trumpet_to_all"}.merged(orders)})
	assert_false(map.has("error"), str(map.get("error", "")))
	var b: Node = load("res://scenes/Battle.tscn").instantiate()
	b.drill_mode = true
	b.scenario = [_spec(0, 700, 700), _spec(0, 800, 700), _spec(0, 1300, 700), _spec(1, 700, 1900),
			_spec(1, 1300, 1900)]
	b.field = map["field"]
	b.terrain = map["terrain"]
	b.order_carriage = map["orders"]
	add_child_autofree(b)
	await get_tree().physics_frame
	b._dispatch.posts[0] = POST
	return b


func _attack(units: Array) -> Dictionary:
	return {"units": units, "x": 700.0, "y": 1900.0, "target": 3}


## By uid, how each order now on its way goes and whom it sends the unit against.
func _sent(b: Node) -> Dictionary:
	var out: Dictionary = {}
	for order in b._dispatch.carried:
		out[int(order["bearers"][0]["uid"])] = [int(order["bearers"][0]["by"]), int(order["cmd"]["target"])]
	return out


func test_a_call_to_one_unit_sends_in_all_who_hear_it_each_at_the_foe_before_it() -> void:
	var b: Node = await _battle()
	b._give_order(_attack([0]))
	assert_eq(_sent(b), {0: [TRUMPET, 3], 1: [TRUMPET, 3], 2: [TRUMPET, 4]})


func test_a_unit_behind_a_hill_hears_it_from_the_trumpeter_beside_it() -> void:
	var b: Node = await _battle([HILL])
	assert_false(SignalReach.reaches(TRUMPET, POST, Vector2(1300, 700), b.order_carriage, b.terrain),
			"the hill stops the general's own call")
	b._give_order(_attack([0]))
	assert_eq(_sent(b)[2], [TRUMPET, 4], "it has the call all the same")
	var waits: Array = b._dispatch.carried.map(func(o: Dictionary) -> float: return o["bearers"][0]["wait"])
	assert_lt(waits[1], 0.2, "the unit in the open hears the general")
	assert_between(waits[2], 2.0, 2.4, "and its trumpeter takes two seconds to sound it on")


func test_a_unit_nobody_can_sound_it_to_gets_a_rider_if_it_was_picked_out_and_no_word_if_not() -> void:
	var b: Node = await _battle([HILL], {"earshot_m": 10.0, "quiet_times": 2.2})
	b._give_order(_attack([0, 2]))
	assert_eq(_sent(b), {0: [TRUMPET, 3], 1: [TRUMPET, 3], 2: [RIDER, 3]})
	b._dispatch.carried.clear()
	b._give_order(_attack([0]))
	assert_eq(_sent(b).keys(), [0, 1])


func test_a_call_carries_farther_before_the_fighting_starts() -> void:
	var b: Node = await _battle([], {"earshot_m": 15.0})
	b._give_order(_attack([0]))
	assert_eq(_sent(b).size(), 3, "they stand 20 m from the general or more, and hear it in the quiet")
	b._dispatch.carried.clear()
	b.unit_by_uid(4).state = Unit.State.FIGHTING
	b._give_order(_attack([0]))
	assert_eq(_sent(b), {0: [RIDER, 3]}, "over a fight they do not, and only the one picked out is sent word")


func test_a_unit_in_a_fight_or_after_a_foe_of_its_own_goes_on_with_it() -> void:
	var b: Node = await _battle()
	b.unit_by_uid(1).state = Unit.State.FIGHTING
	b.unit_by_uid(2).target_enemy = b.unit_by_uid(3)
	b._give_order(_attack([0]))
	assert_eq(_sent(b).keys(), [0])


func test_in_fog_a_unit_that_sees_no_foe_does_not_go_in() -> void:
	var b: Node = await _battle()
	var before: bool = Settings.fog_of_war
	Settings.fog_of_war = true
	assert_true(b.is_fog_active())
	b._give_order(_attack([0]))
	Settings.fog_of_war = before
	assert_eq(_sent(b).keys(), [0])


func test_the_call_to_halt_stops_every_unit_and_drops_all_it_had_to_do() -> void:
	var b: Node = await _battle()
	for uid in [0, 1, 2]:
		b._apply_order_cmd({"units": [uid], "x": 700.0 + 300.0 * uid, "y": 1200.0, "target": -1})
	b._apply_order_cmd({"units": [2], "x": 1300.0, "y": 1500.0, "target": BattleScript.ORDER_APPEND_WAYPOINT})
	assert_eq(b.unit_by_uid(2).orders.size(), 2, "the third has a second leg to march")
	var halt := {"units": [0], "x": 0.0, "y": 0.0, "target": BattleScript.ORDER_CANCEL_ONLY, "frontage": 0}
	b._give_order(halt)
	for _i in range(30):
		await get_tree().physics_frame
	for uid in [0, 1, 2]:
		assert_eq(b.unit_by_uid(uid).orders.size(), 0, "unit %d has nothing left to do" % uid)
		assert_false(b.unit_by_uid(uid).has_move_target, "unit %d stands" % uid)


func test_dropping_one_leg_of_several_is_no_halt_and_goes_by_rider() -> void:
	var b: Node = await _battle()
	b._apply_order_cmd({"units": [0], "x": 700.0, "y": 1200.0, "target": -1})
	b._apply_order_cmd({"units": [0], "x": 900.0, "y": 1500.0, "target": BattleScript.ORDER_APPEND_WAYPOINT})
	b._give_order({"units": [0], "x": 0.0, "y": 0.0, "target": BattleScript.ORDER_CANCEL_ONLY, "frontage": 0})
	assert_eq(_sent(b), {0: [RIDER, BattleScript.ORDER_CANCEL_ONLY]})


func test_the_call_to_break_off_reaches_all_and_a_march_to_a_place_only_those_sent() -> void:
	var b: Node = await _battle()
	b._give_order({"units": [0], "x": 0.0, "y": 0.0, "target": BattleScript.ORDER_DISENGAGE})
	assert_eq(_sent(b).size(), 3)
	assert_eq(_sent(b)[2], [TRUMPET, BattleScript.ORDER_DISENGAGE])
	b._dispatch.carried.clear()
	b._give_order({"units": [0], "x": 700.0, "y": 1200.0, "target": -1})
	assert_eq(_sent(b), {0: [RIDER, -1]})


func test_a_unit_that_hears_the_call_is_taken_back_from_its_subcommander() -> void:
	var b: Node = await _battle()
	b.unit_by_uid(1).player_group_id = 1
	b._give_order(_attack([0]))
	assert_false(b.unit_by_uid(1).is_delegated())
