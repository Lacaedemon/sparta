extends GutTest
## The player's own general (OwnGeneral): he takes the whole army or a part of it, plans for it as the enemy's general
## does for his, and gives up whatever the player gives an order to.


func after_each() -> void:
	Replay.forced_seed = -1
	Replay.mode = Replay.Mode.IDLE


## A battle of `scenario` whose enemy stands still, stepped once, with orders `carried_by` a rider or at once.
func _battle(scenario: Array, carried_by: String = "at_once") -> Node:
	Replay.forced_seed = 605102
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.all_teams_control = true
	battle.scenario = scenario
	battle.terrain = [] as Array[Dictionary]
	battle.order_carriage = BattleMap.parse({"terrain": [], "orders": {"carried_by": carried_by}})["orders"]
	add_child_autofree(battle)
	return battle


## Three of foot and a troop of horse on the right, against two of foot.
func _army() -> Array:
	return [
		{"team": 0, "type": "Infantry", "x": 450, "y": 900, "count": 40, "facing": [0, -1]},
		{"team": 0, "type": "Spearmen", "x": 650, "y": 900, "count": 40, "facing": [0, -1]},
		{"team": 0, "type": "Infantry", "x": 850, "y": 900, "count": 40, "facing": [0, -1]},
		{"team": 0, "type": "Cavalry", "x": 1200, "y": 900, "count": 16, "facing": [0, -1]},
		{"team": 1, "type": "Infantry", "x": 600, "y": 300, "count": 30, "facing": [0, 1]},
		{"team": 1, "type": "Infantry", "x": 800, "y": 300, "count": 30, "facing": [0, 1]},
	]


func _ours(battle: Node) -> Array:
	return battle._team_units(0)


func _step(battle: Node, to: int) -> void:
	while battle.current_tick() < to:
		await get_tree().physics_frame


func _press(battle: Node) -> void:
	var ev := InputEventKey.new()
	ev.keycode = KEY_G
	ev.ctrl_pressed = true
	ev.shift_pressed = true
	ev.pressed = true
	battle.get_node("SelectionManager")._unhandled_input(ev)


func test_the_key_hands_him_everybody_and_takes_everybody_back() -> void:
	var battle: Node = _battle(_army())
	_press(battle)
	assert_eq(OwnGeneral.led(_ours(battle)).size(), 4, "with nobody selected he takes the whole army")
	assert_eq(OwnGeneral.led(battle._team_units(1)).size(), 0, "and none of the enemy's")
	_press(battle)
	assert_eq(OwnGeneral.led(_ours(battle)).size(), 0, "the same key takes them all back")


func test_the_key_hands_him_only_those_selected() -> void:
	var battle: Node = _battle(_army())
	var chosen: Unit = _ours(battle)[1]
	battle.get_node("SelectionManager")._select(chosen)
	_press(battle)
	assert_eq(OwnGeneral.led(_ours(battle)), [chosen])


func test_the_key_does_nothing_in_a_replay_or_with_nobody_left() -> void:
	var battle: Node = _battle(_army())
	Replay.mode = Replay.Mode.PLAYBACK
	_press(battle)
	assert_eq(OwnGeneral.led(_ours(battle)).size(), 0, "a replay keeps to what was done")
	Replay.mode = Replay.Mode.IDLE
	for u: Unit in _ours(battle):
		u.remove_from_group("units")
	battle.get_node("HUD").flash_message("")
	_press(battle)
	assert_ne(battle.get_node("HUD")._flash_label.text, "Your general takes command", "nobody to hand over")


func test_he_sends_the_horse_round_while_the_foot_goes_forward() -> void:
	var battle: Node = _battle(_army())
	_press(battle)
	await _step(battle, 200)
	var ours: Array = _ours(battle)
	for i in 3:
		assert_eq(ours[i].current_order.type, Order.Type.ATTACK, "foot %d goes for the enemy" % i)
	assert_null(ours[3].target_enemy, "the horse is not sent straight at them")
	assert_gt(ours[3].move_target.x, 1000.0, "but round the end of their line")
	assert_eq(battle._own_general._wings.wings.size(), 1)


func test_an_order_takes_one_back_and_he_goes_on_with_the_rest() -> void:
	var battle: Node = _battle(_army())
	_press(battle)
	await _step(battle, 130)
	var ours: Array = _ours(battle)
	battle.enqueue_order([ours[0].uid], Vector2(300, 800), -1)
	await _step(battle, 260)
	assert_false(ours[0].is_delegated())
	assert_lt(ours[0].move_target.distance_to(Vector2(300, 800)), 1.0, "it does what the player told it")
	assert_eq(OwnGeneral.led(ours), ours.slice(1))
	assert_eq(ours[1].current_order.type, Order.Type.ATTACK)


func test_he_keeps_back_the_reserve_the_players_doctrine_asks_for() -> void:
	var battle: Node = _battle(_army())
	battle.player_doctrine = "cautious"
	_press(battle)
	await _step(battle, 70)
	assert_eq(battle._own_general.reserve.size(), 1)
	var back: Unit = battle._own_general.reserve[0]
	assert_null(back.target_enemy, "the unit held back is sent at nobody")


func test_he_sends_the_reserve_to_an_officer_in_trouble_or_says_no() -> void:
	var battle: Node = _battle(_army())
	var ours: Array = _ours(battle)
	var general := OwnGeneral.new()
	general.reserve = [ours[2]]
	var calls := CallsForHelp.new()
	ours[0].morale = 20.0
	assert_eq(general.answers(ours[0], calls, {"reserve_commit_morale_threshold": 40.0}), CallsForHelp.DIRECTIVE_COMING)
	assert_eq(calls.sent[ours[0].uid]["by"], ours[2].uid)
	ours[1].morale = 60.0
	assert_eq(general.answers(ours[1], calls, {"reserve_commit_morale_threshold": 40.0}), CallsForHelp.DIRECTIVE_NO,
			"the other can hold on")
	assert_false(calls.sent.has(ours[1].uid))


func test_the_player_is_not_asked_for_help_by_those_the_general_leads() -> void:
	var battle: Node = _battle(_army())
	var ours: Array = _ours(battle)
	battle.enqueue_delegation([ours[0].uid], OwnGeneral.GROUP)
	for u: Unit in [ours[0], ours[1]]:
		u.state = Unit.State.FIGHTING
		u.morale = 20.0
	battle._own_general.reserve = [ours[2]]
	battle._players_officers_ask(ours)
	assert_eq(battle._calls[0].sent.keys(), [ours[0].uid], "the general sent him the unit he held back")
	assert_true(battle._calls[0].refused.has(ours[1].uid), "the player has yet to send anybody")


func test_what_he_has_in_hand_outlasts_a_snapshot() -> void:
	var battle: Node = _battle(_army())
	_press(battle)
	await _step(battle, 70)
	var copy := OwnGeneral.new()
	copy.apply_snapshot_dict(battle.capture_snapshot()["own_general"])
	assert_eq(copy.to_snapshot_dict(), battle._own_general.to_snapshot_dict())
	assert_eq(copy._wings.wings.size(), 1)


func test_the_panel_names_him() -> void:
	var battle: Node = _battle(_army())
	battle.enqueue_delegation([_ours(battle)[0].uid], OwnGeneral.GROUP)
	battle.get_node("HUD").show_unit(_ours(battle)[0], 1)
	assert_string_contains(battle.get_node("HUD")._info.text, "Led by your general (Tribune)")


# --- where orders travel -------------------------------------------------------------------------

func test_a_plan_settled_before_the_battle_needs_no_rider() -> void:
	var battle: Node = _battle(_army(), "rider")
	_press(battle)
	await _step(battle, 40)
	assert_eq(battle._own_general.word.held.size(), 4, "every officer knows what to do")
	assert_eq(battle._dispatch.carried, [])


func test_handed_over_later_each_officer_waits_for_his_rider() -> void:
	var battle: Node = _battle(_army(), "rider")
	await _step(battle, 60)
	_press(battle)
	await _step(battle, 100)
	assert_eq(battle._dispatch.carried.size(), 4, "a rider is on his way to each")
	assert_eq(battle._own_general.word.held, {})
	for u: Unit in _ours(battle):
		assert_false(u.has_move_target, "and nobody goes before he comes")
	# One is taken back before his rider has come.
	var back: Unit = _ours(battle)[0]
	battle.enqueue_delegation([back.uid], -1)
	await _step(battle, 900)
	assert_eq(battle._own_general.word.held.size(), 3)
	assert_false(battle._own_general.word.held.has(back.uid), "his word is no longer for him")
	assert_false(back.has_move_target)
	assert_true(_ours(battle).slice(1).all(func(u: Unit) -> bool: return u.position.y < 890.0), "the others went")


func test_the_plea_and_the_answer_ride_too() -> void:
	var battle: Node = _battle(_army(), "rider")
	_press(battle)
	await _step(battle, 40)
	battle.set_physics_process(false)
	var asker: Unit = _ours(battle)[0]
	for u: Unit in _ours(battle):
		u.state = Unit.State.FIGHTING   # so that no friend at hand is free to help
	asker.morale = 20.0
	battle._own_general.reserve = []
	battle._dispatch.posts[0] = Vector2(450, 1500)
	battle._players_officers_ask(_ours(battle))
	assert_eq(battle._word.riders.size(), 1)
	for i in 1200:
		if not battle._calls[0].pleas.is_empty():
			break
		battle._carry_orders(1.0 / 60.0)
	assert_eq(battle._calls[0].pleas, [asker.uid], "his general has heard")
	battle._players_officers_ask(_ours(battle))
	assert_false(battle._calls[0].refused.has(asker.uid), "the answer is on its way")
	for i in 1200:
		if battle._calls[0].refused.has(asker.uid):
			break
		battle._carry_orders(1.0 / 60.0)
	assert_true(battle._calls[0].refused.has(asker.uid), "now he knows that nobody comes")


func test_a_man_new_to_him_gets_word_in_any_case() -> void:
	var battle: Node = _battle(_army())
	var ours: Array = _ours(battle)
	var general := OwnGeneral.new()
	assert_eq(general.word_for([], {}, 10.0), {}, "nobody is his as the battle opens")
	assert_eq(general.word_for([ours[0], ours[1]], {ours[1].uid: {"type": "advance"}}, 10.0),
			{ours[0].uid: {}, ours[1].uid: {"type": "advance"}})
	assert_eq(general.word.held, {}, "it has still to get there")
	assert_eq(general.word_for([ours[0], ours[1]], {ours[1].uid: {"type": "advance"}}, 10.0), {}, "once is enough")
