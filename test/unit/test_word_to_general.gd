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
func _battle(specs: Array, by: String = "rider", fog: bool = true, drill: bool = false,
		terrain: Array = []) -> Node:
	Settings.set_fog_of_war_session(fog)
	Replay.forced_seed = 1712
	var map: Dictionary = BattleMap.parse({"field": FIELD, "terrain": terrain, "orders": {"carried_by": by}})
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
	assert_between(_ride_out(b), 180, 360)
	assert_true(_known(b), "now he has been told")


## His unit 2 stands far ahead of the others, out of the foe's sight: a plan against a foe calls it back
## into line.
func test_his_plans_wait_for_the_rider() -> void:
	var b: Node = await _battle([_spec(1, 500, 1900), _spec(1, 800, 1900), _spec(1, 1400, 1500),
			_spec(0, 900, 300)])
	b.set_physics_process(false)
	b.ai_doctrine = ""
	b._dispatch.posts[1] = Vector2(300, 2200)
	b.unit_by_uid(3).position = Vector2(900, 1650)
	b._run_enemy_ai()
	assert_eq(b._word.riders.size(), 1, "a man is on his way")
	assert_true(b._held_directives.sent.get(2, {}).is_empty(), "the general has no foe to plan on")
	assert_gt(_ride_out(b), 0)
	b.unit_by_uid(2).cancel_order_at(0)   # its own chase of the foe, which he would leave it to
	b._run_enemy_ai()
	assert_false(b._held_directives.sent.get(2, {}).is_empty(), "told, he sends his unit an order")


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
	for by in [["rider", false], ["at_once", false], ["at_once", true]]:
		var b: Node = await _battle([_spec(0, 1300, 1700), _spec(1, 1300, 1900)], by[0], by[1])
		assert_eq(b._known_to_enemy_general(b._ai_perceptible_units(1)), b._ai_perceptible_units(1), str(by))
		assert_false(b._word.opened, "nothing is counted as told: " + str(by))
		assert_true(b._word.riders.is_empty())
		b.free()


func test_when_the_fog_comes_back_on_he_still_knows_of_what_was_in_view() -> void:
	var b: Node = await _out_of_sight()
	Settings.set_fog_of_war_session(false)
	b.unit_by_uid(2).position = Vector2(1300, 1700)
	assert_true(_known(b), "no fog")
	Settings.set_fog_of_war_session(true)
	assert_true(_known(b), "he has not forgotten it")
	assert_true(b._word.riders.is_empty())


func test_the_nearest_unit_that_sees_the_foe_sends_the_man() -> void:
	var b: Node = await _battle([_spec(1, 1000, 1900), _spec(1, 1200, 1900), _spec(0, 1300, 300)])
	b.set_physics_process(false)
	b._dispatch.posts[1] = Vector2(300, 2150)
	b.unit_by_uid(2).position = Vector2(1210, 1700)
	_known(b)
	assert_eq(b._word.riders[0]["from"], 1)


## One unit of the player's, 0, with his general well away to the left and nothing on the screen.
func _far_from_the_player() -> Node:
	var b: Node = await _battle([_spec(0, 1300, 600)], "rider", false, true)
	b.set_physics_process(false)
	b._dispatch.posts[0] = Vector2(300, 300)
	b._hud._flash_label.text = ""
	return b


func test_a_units_change_to_an_order_reaches_the_player_with_the_rider() -> void:
	var b: Node = await _far_from_the_player()
	var u: Unit = b.unit_by_uid(0)
	var outcome := OrderOutcomeReport.create(u, Vector2(900, 900), u.position,
			OrderOutcomeReport.Reason.REFUSED_HOLD)
	b._on_unit_order_outcome(outcome)
	assert_eq(b._hud._flash_label.text, "", "he has not heard yet")
	assert_between(_ride_out(b), 200, 420)
	assert_eq(b._hud._flash_label.text, outcome.message())


func test_a_drill_the_unit_refuses_reaches_the_player_with_the_rider() -> void:
	var b: Node = await _far_from_the_player()
	b.unit_by_uid(0).drill_refused.emit("no")
	assert_eq(b._hud._flash_label.text, "")
	assert_gt(_ride_out(b), 0)
	assert_eq(b._hud._flash_label.text, "%s: no" % b.unit_by_uid(0).unit_name)


func test_the_player_hears_even_if_the_unit_is_handed_over_or_lost_meanwhile() -> void:
	for lost in [false, true]:
		var b: Node = await _far_from_the_player()
		var u: Unit = b.unit_by_uid(0)
		var outcome := OrderOutcomeReport.create(u, Vector2(900, 900), u.position,
				OrderOutcomeReport.Reason.REFUSED_HOLD)
		var said: String = outcome.message()
		b._on_unit_order_outcome(outcome)
		if lost:
			b._by_uid.erase(0)
		else:
			u.player_group_id = 1
		assert_gt(_ride_out(b), 0)
		assert_eq(b._hud._flash_label.text, said, "lost: %s" % lost)


func test_a_group_order_past_the_edge_is_cut_short_as_it_is_given() -> void:
	var b: Node = await _battle([_spec(0, 900, 600), _spec(0, 1300, 600)], "rider", false, true)
	b._hud._flash_label.text = ""
	b.enqueue_order([0, 1], Vector2(1590, 600), -1)
	for _i in range(3):
		await get_tree().physics_frame
	assert_string_contains(b._hud._flash_label.text, "edge of the field")
	assert_true(b._word.riders.is_empty(), "no unit has heard the order yet")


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


## The first tick of `states` that `b` plays otherwise, over `ticks` more, or -1.
func _first_difference(b: Node, states: Dictionary, ticks: int) -> int:
	for _i in range(ticks):
		await get_tree().physics_frame
		var t: int = b.current_tick()
		if states.has(t) and states[t] != _state(b):
			return t
	return -1


## The enemy's right-hand unit sees 2 march up, and 3 is ordered onto a hill: both kinds of news.
func test_a_battle_with_news_on_the_road_replays_and_rewinds_the_same() -> void:
	var hill: Array = [{"rect": [200, 500, 300, 160], "type": "hill", "kind": "block"}]
	var specs: Array = [_spec(1, 300, 1500), _spec(1, 1300, 1500), _spec(0, 1300, 1160), _spec(0, 350, 300)]
	var b: Node = await _battle(specs, "rider", true, false, hill)
	b.enqueue_order([2], Vector2(1300, 1450), -1)
	b.enqueue_order([3], Vector2(350, 580), -1)
	var states: Dictionary = {}
	var out: Dictionary = {}   # "foes" and "say" -> the first tick a rider had such news
	while b.current_tick() < 1500 and (out.size() < 2 or b.current_tick() < int(out.values().max()) + 200):
		await get_tree().physics_frame
		states[b.current_tick()] = _state(b)
		for rider in b._word.riders:
			for word in ["foes", "say"]:
				if rider.has(word) and not out.has(word):
					out[word] = b.current_tick()
	assert_eq(out.size(), 2, "both kinds of rider set out: " + str(out))
	if out.size() < 2:
		return
	var path: String = Replay.save("Test", b.current_tick())
	b.free()
	await get_tree().physics_frame
	assert_true(Replay.start_playback(path))
	b = load("res://scenes/Battle.tscn").instantiate()
	b.scenario = specs
	b.replay_snapshot_interval_ticks = 20
	b.replay_snapshot_max = 200   # none dropped before it is sought
	add_child_autofree(b)
	assert_eq(await _first_difference(b, states, int(out.values().max()) + 100), -1, "played back")
	var words: Array = out.keys()
	words.sort_custom(func(x: String, y: String) -> bool: return out[x] > out[y])   # it only seeks back
	for word in words:
		b.seek_to_tick(out[word] + 60)   # lands on the last snapshot before that
		assert_false(b._word.riders.is_empty(), "still on the road: " + word)
		assert_eq(await _first_difference(b, states, 300), -1, "rewound to " + word)
