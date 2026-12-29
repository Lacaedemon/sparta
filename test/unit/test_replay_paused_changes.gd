extends GutTest
## A battle whose fog or pace is changed before its first tick, or between two ticks, plays back as it was fought.

const TICKS: int = 60
var slow: Callable = func(battle: Node) -> void: battle.get_node("HUD")._cycle_slowmo()


func after_each() -> void:
	Replay.reset()
	Replay.forced_seed = -1
	Settings.set_fog_of_war_session(false)
	Engine.time_scale = 1.0
	get_tree().paused = false


func _battle() -> Node:
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.scenario = [
		{"team": 0, "type": "Cavalry", "x": 500, "y": 300, "count": 12, "facing": [0, 1]},
		{"team": 1, "type": "Infantry", "x": 700, "y": 900, "count": 20, "facing": [0, -1]},
	]
	add_child(battle)
	return battle


## Where every unit and every man stands after each tick, calling `changes[tick]` before that tick.
func _fight(battle: Node, changes: Dictionary) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	while battle.current_tick() < TICKS:
		var before: int = battle.current_tick()
		if changes.has(before):
			await get_tree().process_frame   # a key reaches the game between two frames' ticks
			changes[before].call(battle)
		await get_tree().physics_frame
		while battle.current_tick() == before:
			await get_tree().physics_frame
		var men := PackedVector2Array()
		for u: Unit in get_tree().get_nodes_in_group("units"):
			men.append(u.position)
			men.append_array(u._sim_soldier_pos)
		out.append(men)
	return out


## The first tick on which a replay of the battle differs from it, or -1. The battle is paused before
## its first tick, and `paused_change` made there.
func _first_difference(paused_change: Callable, changes: Dictionary) -> int:
	Replay.forced_seed = 4242
	var live: Node = _battle()
	get_tree().paused = true
	await get_tree().physics_frame
	paused_change.call(live)
	await get_tree().physics_frame
	get_tree().paused = false
	changes[2] = func(battle: Node) -> void: battle.enqueue_order([0], Vector2(500, 900), -1)
	var fought: Array[PackedVector2Array] = await _fight(live, changes)
	var path: String = Replay.save("Test", TICKS)
	live.free()
	Engine.time_scale = 1.0
	await get_tree().process_frame   # as in the game, a battle joins the tree after a frame's ticks
	assert_true(Replay.start_playback(path), "the replay loads")
	var again: Node = _battle()
	var played: Array[PackedVector2Array] = await _fight(again, {})
	again.free()
	assert_ne(fought[0], fought[TICKS - 1], "the men moved")
	for i in TICKS:
		if played[i] != fought[i]:
			return i
	return -1


func test_fog_turned_off_before_the_first_tick_is_off_in_the_replay() -> void:
	Settings.set_fog_of_war_session(true)
	assert_eq(await _first_difference(func(_b: Node) -> void: Settings.fog_of_war = false, {}), -1)


func test_fog_turned_on_before_the_first_tick_is_on_in_the_replay() -> void:
	assert_eq(await _first_difference(func(_b: Node) -> void: Settings.fog_of_war = true, {}), -1)


func test_a_battle_slowed_before_its_first_tick_plays_back_as_it_was_fought() -> void:
	assert_eq(await _first_difference(slow, {}), -1)


func test_a_battle_slowed_twice_while_it_runs_plays_back_as_it_was_fought() -> void:
	assert_eq(await _first_difference(func(_b: Node) -> void: pass, {20: slow, 40: slow}), -1)


func test_a_frame_runs_one_tick_while_a_change_of_pace_is_near() -> void:
	var most: int = Engine.max_physics_steps_per_frame
	Replay.mode = Replay.Mode.PLAYBACK
	Replay._time_scale_track = [{"tick": 20, "value": 0.5}]
	var battle: Node = _battle()
	var steps: Dictionary = {}
	while battle.current_tick() < 22:
		await get_tree().physics_frame
		steps[battle.current_tick()] = Engine.max_physics_steps_per_frame
	assert_eq([steps[20 - most], steps[21 - most], steps[19], steps[20]], [most, 1, 1, most])
	battle.free()
	assert_eq(Engine.max_physics_steps_per_frame, most, "a battle leaves the engine as it found it")


func test_a_replay_with_no_change_of_pace_leaves_the_engine_alone() -> void:
	var was: int = Engine.max_physics_steps_per_frame
	Engine.max_physics_steps_per_frame = 3
	Replay.mode = Replay.Mode.PLAYBACK
	var battle: Node = _battle()
	await wait_physics_frames(5)
	battle.restore_snapshot(battle.capture_snapshot())
	assert_eq(Engine.max_physics_steps_per_frame, 3, "as whoever runs the battle set it")
	battle.free()
	assert_eq(Engine.max_physics_steps_per_frame, 3)
	Engine.max_physics_steps_per_frame = was
