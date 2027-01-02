extends GutTest
## What the player tells an officer to do with the units he hands him (OfficersTask): to hold the ground, or to lie in
## wait there for a foe who passes.

const WU_PER_M: float = WorldScale.WU_PER_M


func after_each() -> void:
	Replay.forced_seed = -1
	Replay.mode = Replay.Mode.IDLE
	get_tree().paused = false


## The player's foot at (500, 500) fronting east, a second block of his behind them, and `foes`, who stand.
func _battle(foes: Array) -> Node:
	Replay.forced_seed = 135001
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.all_teams_control = true
	battle.scenario = [
		{"team": 0, "type": "Infantry", "x": 500, "y": 500, "count": 24, "facing": [1, 0]},
		{"team": 0, "type": "Infantry", "x": 300, "y": 500, "count": 24, "facing": [1, 0]},
	] + foes
	battle.terrain = [] as Array[Dictionary]
	add_child_autofree(battle)
	return battle


func _foe(x: float, y: float, facing: Array) -> Dictionary:
	return {"team": 1, "type": "Infantry", "x": x, "y": y, "count": 24, "facing": facing}


func _far() -> Dictionary:
	return _foe(1500, 1100, [0, -1])


func _uids(units: Array) -> Array:
	return units.map(func(u: Unit) -> int: return u.uid)


func test_a_foe_who_passes_is_let_by_and_then_attacked() -> void:
	var battle: Node = _battle([_far()])
	var ours: Unit = battle._team_units(0)[0]
	var foe: Unit = battle._team_units(1)[0]
	foe.position = Vector2(780, 640)
	foe.facing = Vector2(0, -1)
	assert_null(OfficersTask.goes_for(ours, [ours, foe]), "he is still coming on")
	foe.position = Vector2(800, 440)
	assert_eq(OfficersTask.goes_for(ours, [ours, foe]), foe, "he has gone by")
	foe.position = Vector2(1100, 440)
	assert_null(OfficersTask.goes_for(ours, [ours, foe]), "he passes too far off")
	foe.position = Vector2(800, 440)
	foe.state = Unit.State.ROUTING
	assert_null(OfficersTask.goes_for(ours, [ours, foe]), "men who run are no prey for an ambush")


func test_a_foe_who_walks_into_them_finds_them_out() -> void:
	var battle: Node = _battle([_far()])
	var ours: Unit = battle._team_units(0)[0]
	var foe: Unit = battle._team_units(1)[0]
	foe.facing = Vector2(-1, 0)
	foe.position = Vector2(500 + 12.0 * WU_PER_M, 500)
	assert_null(OfficersTask.goes_for(ours, [ours, foe]), "he comes on, and has not found them yet")
	foe.position.x -= WordAlongLine.gap_between(ours, foe) - 4.9 * WU_PER_M
	assert_eq(OfficersTask.goes_for(ours, [ours, foe]), foe)


func test_all_who_lie_in_wait_spring_together_and_the_player_is_told() -> void:
	var battle: Node = _battle([_foe(800, 400, [0, -1])])
	var ours: Array = battle._team_units(0)
	battle.enqueue_delegation(_uids(ours), 3, OfficersTask.Task.LIE_IN_WAIT)
	assert_eq(ours[1].officers_task, OfficersTask.Task.LIE_IN_WAIT)
	battle._run_player_delegated_ai()
	for u: Unit in ours:
		assert_eq(u.officers_task, OfficersTask.Task.AS_HE_SEES_FIT, "the second block is far from him, and goes too")
		assert_eq(u.target_enemy, battle._team_units(1)[0])
	assert_eq(battle._hud._flash_label.text, "Your men spring from their ambush")


func test_while_nobody_passes_they_stand_still_and_do_not_go_for_a_foe_they_see() -> void:
	var battle: Node = _battle([_foe(850, 900, [0, -1])])
	var ours: Array = battle._team_units(0)
	battle.enqueue_delegation(_uids(ours), 3, OfficersTask.Task.LIE_IN_WAIT)
	for i in 3:
		battle._run_player_delegated_ai()
		await get_tree().physics_frame
	for u: Unit in ours:
		assert_eq(u.officers_task, OfficersTask.Task.LIE_IN_WAIT)
		assert_null(u.target_enemy)
		assert_eq(u.order_mode, Unit.ORDER_HOLD)
	assert_lt(ours[0].position.distance_to(Vector2(500, 500)), 3.0)


func test_one_struck_in_hiding_goes_with_his_friends() -> void:
	var battle: Node = _battle([_far()])
	var ours: Array = battle._team_units(0)
	battle.enqueue_delegation(_uids(ours), 3, OfficersTask.Task.LIE_IN_WAIT)
	assert_eq(OfficersTask.directives(ours, ours).size(), 2)
	ours[1]._engaged_linger = 1.0
	assert_eq(OfficersTask.directives(ours, ours), {})


func test_told_to_hold_as_they_march_they_hold_where_they_are_sent() -> void:
	var battle: Node = _battle([_far()])
	var u: Unit = battle._team_units(0)[0]
	battle.enqueue_order([u.uid], Vector2(500, 800), -1)
	battle.enqueue_delegation([u.uid], 1, OfficersTask.Task.HOLD_GROUND)
	assert_eq(u.task_post, Vector2(500, 800))
	assert_eq(u.task_front, INF, "he fronts the way he comes")
	var word: Dictionary = OfficersTask.directives([u], [u])[u.uid]
	assert_eq([word["x"], word["y"]], [500.0, 800.0])
	assert_false(word.has("face"))


func test_one_who_followed_a_foe_too_far_is_called_back_to_his_place() -> void:
	var battle: Node = _battle([_far()])
	var u: Unit = battle._team_units(0)[0]
	battle.enqueue_delegation([u.uid], 1, OfficersTask.Task.HOLD_GROUND)
	assert_almost_eq(float(OfficersTask.directives([u], [u])[u.uid]["face"]), 0.0, 0.001)
	assert_false(OfficersTask.directives([u], [u])[u.uid].has("break_off"))
	battle._apply_order_cmd(UnitLeader._attack_cmd(u, battle._team_units(1)[0]), false)
	u.position = Vector2(500 + 16.0 * WU_PER_M, 500)
	assert_true(OfficersTask.directives([u], [u])[u.uid]["break_off"])
	battle._run_player_delegated_ai()
	assert_null(u.target_enemy, "he leaves off")
	assert_eq(u.current_order.target_pos, Vector2(500, 500))


func test_an_order_of_the_players_own_ends_the_task() -> void:
	var battle: Node = _battle([_far()])
	var u: Unit = battle._team_units(0)[0]
	battle.enqueue_delegation([u.uid], 1, OfficersTask.Task.HOLD_GROUND)
	battle.enqueue_order([u.uid], Vector2(500, 800), -1)
	assert_false(u.is_delegated())
	assert_eq(u.officers_task, OfficersTask.Task.AS_HE_SEES_FIT)


func test_alt_o_hands_them_to_an_officer_to_spare_and_steps_his_task() -> void:
	var battle: Node = _battle([_far()])
	var ours: Array = battle._team_units(0)
	var sel: Node = battle.get_node("SelectionManager")
	var key := InputEventKey.new()
	key.keycode = KEY_O
	key.alt_pressed = true
	key.pressed = true
	sel._unhandled_input(key)
	assert_false(ours[0].is_delegated(), "nobody is selected")
	battle.enqueue_delegation([ours[1].uid], 1)
	sel._select(ours[0])
	for task in [OfficersTask.Task.HOLD_GROUND, OfficersTask.Task.LIE_IN_WAIT, OfficersTask.Task.AS_HE_SEES_FIT]:
		sel._unhandled_input(key)
		assert_eq(ours[0].player_group_id, 2, "the first officer has a unit already")
		assert_eq(ours[0].officers_task, task)
		assert_eq(battle._hud._officers_task_btn.text, "Their officer: " + OfficersTask.NAMES[task])
		assert_eq(battle._hud._flash_label.text, OfficersTask.SAID[task])
	battle._hud._officers_task_btn.pressed.emit()
	assert_eq(ours[0].officers_task, OfficersTask.Task.HOLD_GROUND)
	battle.enqueue_delegation([ours[0].uid], OwnGeneral.GROUP)
	battle._hud.show_unit(ours[0], 1)
	assert_false(battle._hud._officers_task_btn.visible, "the general leads him by his own plan")


func test_when_all_ten_officers_are_busy_the_first_of_the_keys_takes_them() -> void:
	var battle: Node = _battle([_far()])
	var u: Unit = battle._team_units(0)[0]
	var busy: Array = []
	for group in range(1, 10):
		assert_eq(battle.officer_to_spare(), group)
		var more: Unit = autofree(Unit.new())
		more.player_group_id = group
		more.add_to_group("units")
		battle.add_child(more)
		busy.append(more)
	assert_eq(battle.officer_to_spare(), 0)
	assert_eq(u.player_group_id, Unit.UNDELEGATED)


func test_a_recording_and_a_snapshot_keep_the_task() -> void:
	var battle: Node = _battle([_far()])
	var u: Unit = battle._team_units(0)[0]
	battle.enqueue_delegation([u.uid], 1, OfficersTask.Task.LIE_IN_WAIT)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var recorded: Array = Replay._order_stream.orders.filter(
			func(o: Dictionary) -> bool: return int(o["target"]) == battle.ORDER_DELEGATION_ONLY)
	assert_eq(recorded.size(), 1)
	assert_eq(int(recorded[0]["mode"]), OfficersTask.Task.LIE_IN_WAIT)
	var kept: Dictionary = u.to_snapshot_dict()
	u.officers_task = 0
	u.task_post = Vector2.ZERO
	u.apply_snapshot_dict(kept)
	assert_eq(u.officers_task, OfficersTask.Task.LIE_IN_WAIT)
	assert_eq(u.task_post, Vector2(500, 500))
