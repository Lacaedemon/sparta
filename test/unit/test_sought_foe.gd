extends GutTest
## SoughtFoe: under fog of war a unit whose foe goes out of its side's sight marches to where he was last
## seen, goes for him again if he comes back in sight, and halts if it comes there and sees nobody.

const AT := Vector2(800, 1000)
const FOE_AT := Vector2(800, 760)      # inside a foot soldier's sight of AT
const HIDDEN_AT := Vector2(100, 100)   # far out of it
const FAR_LEG := Vector2(1200, 1000)

var _battle: Node


func before_each() -> void:
	Settings.set_fog_of_war_session(true)
	Replay.forced_seed = 1626


func after_each() -> void:
	Settings.set_fog_of_war_session(false)
	Replay.forced_seed = -1
	Replay.reset()
	await get_tree().physics_frame


## A block of infantry of `team` is sent against a foe it sees; returns [the block, the foe].
func _sent(team: int = 0) -> Array:
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.terrain = []
	_battle.scenario = [
		{"team": team, "type": "Infantry", "x": AT.x, "y": AT.y, "count": 24, "facing": [0, -1]},
		{"team": 1 - team, "type": "Infantry", "x": FOE_AT.x, "y": FOE_AT.y, "count": 24, "facing": [0, 1]},
	]
	add_child_autofree(_battle)
	var u: Unit = _battle.unit_by_uid(0)
	var foe: Unit = _battle.unit_by_uid(1)
	_battle._apply_order_cmd({"units": [u.uid], "target": foe.uid, "x": 0.0, "y": 0.0, "mode": u.order_mode}, false)
	await _ticks(2)
	return [u, foe]


func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## `foe` is gone from where he stood, men and all.
func _slip_away(foe: Unit, to: Vector2) -> void:
	var by: Vector2 = to - foe.position
	foe.position = to
	for i in foe._sim_soldier_pos.size():
		foe._sim_soldier_pos[i] += by


func test_he_marches_to_where_his_foe_was_last_seen(team = use_parameters([0, 1])) -> void:
	var pair: Array = await _sent(team)
	assert_eq(pair[0].current_order.type, Order.Type.ATTACK, "setup: sent against a foe he sees")
	_slip_away(pair[1], HIDDEN_AT)
	await _ticks(2)
	assert_true(SoughtFoe.is_looking(pair[0]))
	assert_null(pair[0].target_enemy, "nobody can say where he is now")
	assert_lt(pair[0].current_order.target_pos.distance_to(FOE_AT), 1.0, "so to where he stood")


func test_he_looks_at_the_pace_he_went_after_him() -> void:
	var pair: Array = await _sent()
	pair[0].order_mode = Unit.ORDER_CYCLE_CHARGE
	_slip_away(pair[1], HIDDEN_AT)
	await _ticks(2)
	assert_eq(pair[0].current_order.gait, Unit.GAIT_JOG)


func test_he_goes_for_him_again_once_he_is_seen() -> void:
	var pair: Array = await _sent()
	pair[0].order_mode = Unit.ORDER_ATTACK_FLANK
	_slip_away(pair[1], HIDDEN_AT)
	await _ticks(2)
	assert_true(SoughtFoe.is_looking(pair[0]), "setup: lost")
	_slip_away(pair[1], FOE_AT + Vector2(120, 0))
	await _ticks(2)
	assert_eq(pair[0].current_order.type, Order.Type.ATTACK)
	assert_eq(pair[0].target_enemy, pair[1])
	assert_eq(pair[0].current_order.order_mode, Unit.ORDER_ATTACK_FLANK, "in the way he was told to")
	assert_false(pair[0].has_move_target, "the march is off")


func test_he_halts_where_he_finds_nobody() -> void:
	var pair: Array = await _sent()
	_slip_away(pair[1], HIDDEN_AT)
	for i in 1500:
		await get_tree().physics_frame
		if pair[0].current_order == null:
			break
	assert_null(pair[0].current_order, "the order is done")
	assert_null(pair[0].target_enemy)
	assert_lt(pair[0].position.distance_to(FOE_AT), 20.0, "he came to the place")
	assert_eq(pair[0].order_summary(), "Holding position")


func test_he_goes_on_with_what_he_was_to_do_next() -> void:
	var pair: Array = await _sent()
	pair[0].append_order(Order.new_move(FAR_LEG))
	_slip_away(pair[1], HIDDEN_AT)
	await _ticks(2)
	assert_eq(pair[0].orders.size(), 2, "the look comes in place of the attack alone")
	assert_eq(pair[0].orders[1].target_pos, FAR_LEG)


func test_a_foe_nobody_ever_saw_leaves_nowhere_to_look() -> void:
	var pair: Array = await _sent()
	_slip_away(pair[1], HIDDEN_AT)
	_battle._fog_contacts.clear()
	await _ticks(3)
	assert_null(pair[0].current_order)
	assert_null(pair[0].target_enemy)


func test_without_fog_he_knows_where_his_foe_goes() -> void:
	Settings.set_fog_of_war_session(false)
	var pair: Array = await _sent()
	_slip_away(pair[1], HIDDEN_AT)
	await _ticks(2)
	assert_eq(pair[0].target_enemy, pair[1])


func test_a_man_at_blows_knows_whom_he_fights() -> void:
	var pair: Array = await _sent()
	_slip_away(pair[1], HIDDEN_AT)
	pair[0].state = Unit.State.FIGHTING
	_battle._tick_fog()
	assert_false(SoughtFoe._has_lost(pair[0]))
	pair[0].state = Unit.State.MOVING
	assert_true(SoughtFoe._has_lost(pair[0]), "on the march he has lost him")
	pair[0].current_order = Order.new_relief(5)
	assert_false(SoughtFoe._has_lost(pair[0]), "a relief goes to a friend, who is in his place")


func test_the_panel_says_whom_he_looks_for() -> void:
	var pair: Array = await _sent()
	_slip_away(pair[1], HIDDEN_AT)
	await _ticks(2)
	assert_string_starts_with(pair[0].order_summary(), "Looking for %s, last seen " % pair[1].unit_name)


func test_what_each_side_last_saw_is_kept_in_a_snapshot() -> void:
	var pair: Array = await _sent(1)
	assert_lt(_battle.last_seen(1, pair[1].uid).distance_to(FOE_AT), 1.0, "setup: the other side saw him")
	var snap: Dictionary = _battle.capture_snapshot()
	_battle._others_contacts.clear()
	assert_eq(_battle.last_seen(1, pair[1].uid), Vector2.INF)
	_battle.restore_snapshot(snap)
	assert_lt(_battle.last_seen(1, pair[1].uid).distance_to(FOE_AT), 1.0)
