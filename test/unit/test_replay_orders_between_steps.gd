extends GutTest
## A replay plays out as the battle it recorded. The player's orders come between two physics frames,
## after every unit has acted and before the men take their next step, and a replay gives them back at
## that same point, with everything the order said. Each battle here is recorded with orders given that
## way, saved, played back from the file, and compared tick by tick by its state hash.

const BattleScript = preload("res://scripts/Battle.gd")

const SEED: int = 60613
const TICKS: int = 260

var _battle: Node = null
var _stream: Dictionary = {}
var _max_steps: int = 0


func before_each() -> void:
	# A slow machine would run several ticks at once, and an order meant for one would miss it.
	_max_steps = Engine.max_physics_steps_per_frame
	Engine.max_physics_steps_per_frame = 1
	_stream = {}


func after_each() -> void:
	Engine.max_physics_steps_per_frame = _max_steps
	if get_tree().physics_frame.is_connected(_sample):
		get_tree().physics_frame.disconnect(_sample)
	get_tree().paused = false
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	Replay.reset()
	Replay.forced_seed = -1
	await get_tree().physics_frame


func _sample() -> void:
	_stream[_battle.current_tick()] = DemoStateHash.full_tick_hash(get_tree(), Replay.rng.state)


## Bring a battle on, and start its men and its clock on one frame.
func _begin(scenario: Array) -> void:
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.scenario = scenario
	_battle.all_teams_control = true
	get_tree().paused = true
	add_child(_battle)
	await get_tree().physics_frame
	await get_tree().process_frame
	_stream = {}
	get_tree().physics_frame.connect(_sample)
	get_tree().paused = false


func _run_to(tick: int) -> void:
	while _battle.current_tick() < tick:
		await get_tree().physics_frame
	await get_tree().process_frame   # between two physics frames, as a click or a key comes


## Record a battle, giving `orders` ({tick: Callable}) between frames; play it back; return the first
## tick on which the two differ (-1 for none).
func _first_difference(scenario: Array, orders: Dictionary) -> int:
	Replay.forced_seed = SEED
	await _begin(scenario)
	for tick in orders:
		await _run_to(tick)
		orders[tick].call()
	await _run_to(TICKS)
	var live: Dictionary = _stream
	var path: String = Replay.save("Test", _battle.current_tick())
	_end()
	await get_tree().physics_frame
	assert_true(Replay.start_playback(path), "the saved replay loads")
	await _begin(scenario)
	await _run_to(TICKS)
	var compared: int = 0
	var first: int = -1
	for tick in live:
		if not _stream.has(tick):
			continue
		compared += 1
		if first < 0 and live[tick] != _stream[tick]:
			first = tick
	assert_gt(compared, TICKS - 10, "the two were compared all the way")
	return first


func _end() -> void:
	get_tree().physics_frame.disconnect(_sample)
	_battle.free()
	_battle = null


func _marching_foot() -> Array:
	return [
		{"team": 0, "type": "Infantry", "x": 800, "y": 700, "count": 40, "facing": [0, -1]},
		{"team": 1, "type": "Infantry", "x": 800, "y": 480, "count": 40, "facing": [0, 1]},
	]


func test_orders_given_on_the_march_and_in_the_fight_replay_as_given() -> void:
	var first: int = await _first_difference(_marching_foot(), {
		10: func() -> void: _battle.enqueue_order([0], Vector2(800, 480), 1),
		60: func() -> void: _battle.enqueue_order([0], Vector2(870, 560), -1),
		110: func() -> void: _battle.enqueue_order([0], Vector2(800, 480), 1),
		200: func() -> void: _battle.enqueue_order([0], Vector2(700, 800), -1),
	})
	assert_eq(first, -1, "the replay never parts from the battle")


func test_an_order_given_while_paused_replays_as_given() -> void:
	var first: int = await _first_difference(_marching_foot(), {
		40: func() -> void:
			get_tree().paused = true
			_battle.enqueue_order([1], Vector2(800, 700), 0)
			_battle.enqueue_order([0], Vector2(640, 640), -1)
			get_tree().paused = false,
	})
	assert_eq(first, -1, "the replay never parts from the battle")


func test_the_pace_ordered_replays() -> void:
	var first: int = await _first_difference(_marching_foot(), {
		20: func() -> void: _battle.enqueue_order([0], Vector2(1150, 760), -1,
				BattleScript.OrderMode.NORMAL, BattleScript.GroupAttackMode.FOCUSED,
				BattleScript.Gait.RUN),
	})
	assert_eq(first, -1, "the men run in the replay as they ran in the battle")


func test_driving_men_back_without_limit_replays() -> void:
	var first: int = await _first_difference(_marching_foot(), {
		20: func() -> void: _battle.enqueue_order([0], Vector2(800, 480), 1,
				BattleScript.OrderMode.KNOCKBACK_FOCUS, BattleScript.GroupAttackMode.FOCUSED,
				-1, true),
		22: func() -> void:
			assert_true(_uid(0).knockback_push_indefinite, "the order drives them back without limit"),
	})
	assert_eq(first, -1, "the replay never parts from the battle")
	assert_true(_uid(0).knockback_push_indefinite, "the replayed order drives them back without limit")


## Foot that turn about, or to a flank, are struck from another side than if they had not.
func test_men_who_turn_where_they_stand_before_the_fight_do_so_in_the_replay() -> void:
	for key in [KEY_V, KEY_Q]:
		var first: int = await _first_difference(_marching_foot(), {
			10: func() -> void: _press(0, key),
			80: func() -> void: _battle.enqueue_order([1], Vector2(800, 700), 0),
		})
		assert_eq(first, -1, "the replay never parts from the battle: %s" % OS.get_keycode_string(key))
		_end()
		Replay.reset()
		await get_tree().physics_frame


## Select the unit `uid` and press `key`.
func _press(uid: int, key: Key) -> void:
	var sm: Node = _battle.get_node("SelectionManager")
	var chosen: Array[Unit] = [_uid(uid)]
	sm._selected = chosen
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = true
	sm._dispatch_key(event)


func _uid(uid: int) -> Unit:
	for u in DemoStateHash.units_by_uid(get_tree()):
		if u.uid == uid:
			return u
	return null


func test_an_order_between_steps_is_given_once_after_a_rewind() -> void:
	# An about-turn given twice would turn the men back again.
	Replay.start_recording()
	Replay.record_order(0, [0], Vector2(800, 900), -1, 0, 0, 0, INF, 0, 0.0, -1, 0, 0, -1, -1, 0, 0,
			0, 0, 0, 0, 0, 0, -1, false, true)
	Replay.record_order(12, [0], Vector2(760, 900), -1, 0, 0, 0, INF, 0, 0.0, -1, 0, 0, -1, -1, 0, 0,
			0, 0, 0, 0, 0, 0, -1, false, true)
	Replay.mode = Replay.Mode.PLAYBACK
	assert_eq(Replay.orders_between_steps(0).size(), 1, "the order waits between the steps")
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.scenario = _marching_foot()
	get_tree().paused = true
	add_child(_battle)
	await get_tree().process_frame
	await get_tree().process_frame
	assert_false(_uid(0).orders.is_empty(), "it is given before the first step, while still paused")
	var snap: Dictionary = _battle.capture_snapshot()
	get_tree().paused = false
	await _run_to(12)
	_battle.restore_snapshot(snap)
	assert_eq(_battle._given_tick, 0, "the restored battle knows it has been given")
	assert_eq(Replay.orders_between_steps(12).size(), 1, "a later order is still to come")
	await _run_to(10)
	assert_eq(_uid(0).orders[0].target_pos, Vector2(800, 900), "the first order stands")
	await get_tree().physics_frame
	await get_tree().process_frame
	assert_eq(_battle._given_tick, 12, "the later order is given between the steps, as before the rewind")
	assert_eq(_uid(0).orders[0].target_pos, Vector2(760, 900), "and it reaches the men")
