extends GutTest
## A replay watched slowly, or fast, shows the battle that was fought, only at another speed.

const HUDScript = preload("res://scripts/HUD.gd")
const TICKS: int = 120


func after_each() -> void:
	Replay.reset()
	Replay.forced_seed = -1
	SimClock.reset()


func _battle() -> Node:
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.scenario = [
		{"team": 0, "type": "Spearmen", "x": 400, "y": 380, "count": 24, "facing": [0, 1]},
		{"team": 1, "type": "Cavalry", "x": 480, "y": 700, "count": 10, "facing": [0, -1]},
	]
	add_child(battle)
	return battle


## Where every man stands after each tick (none where a frame ran several), with the speed `cycle`d before each tick in `presses`.
func _men(battle: Node, presses: Array, cycle: String = "_cycle_slowmo") -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	out.resize(TICKS)
	while battle.current_tick() < TICKS:
		var before: int = battle.current_tick()
		if presses.has(before):
			await get_tree().process_frame
			battle.get_node("HUD").call(cycle)
		await get_tree().physics_frame
		while battle.current_tick() == before:
			await get_tree().physics_frame
		if battle.current_tick() > TICKS:
			break
		var men := PackedVector2Array()
		for u: Unit in get_tree().get_nodes_in_group("units"):
			men.append_array(u._sim_soldier_pos)
		out[battle.current_tick() - 1] = men
	return out


## The first tick on which a replay watched with the speed `cycle`d at `watched` differs from the battle, or -1.
func _first_difference(fought_slowly: Array, watched: Array,
		cycle: String = "_cycle_slowmo") -> int:
	Replay.forced_seed = 77
	var live: Node = _battle()
	live.enqueue_order([0], Vector2(400, 640), -1)
	var fought: Array[PackedVector2Array] = await _men(live, fought_slowly)
	var path: String = Replay.save("Test", TICKS)
	live.free()
	await get_tree().process_frame
	assert_true(Replay.start_playback(path), "the replay loads")
	var again: Node = _battle()
	var seen: Array[PackedVector2Array] = await _men(again, watched, cycle)
	again.free()
	assert_ne(fought[0], fought[TICKS - 1], "the men moved")
	return _parted(fought, seen)


func _parted(one: Array[PackedVector2Array], other: Array[PackedVector2Array]) -> int:
	assert_false(other[TICKS - 1].is_empty(), "both reach the last tick")
	for i in TICKS:
		if one[i] != other[i] and not one[i].is_empty() and not other[i].is_empty():
			return i
	return -1


func test_a_replay_watched_slowly_shows_the_same_battle() -> void:
	assert_eq(await _first_difference([], [30, 50, 70, 90]), -1)


func test_a_replay_watched_fast_shows_the_same_battle() -> void:
	assert_eq(await _first_difference([40, 60], [20, 30], "_cycle_fast"), -1)


func test_a_live_battle_watched_fast_is_the_same_battle_and_records_no_change_of_pace() -> void:
	var fought: Array = []
	for presses: Array in [[], [20, 30]]:
		Replay.forced_seed = 77
		var battle: Node = _battle()
		battle.enqueue_order([0], Vector2(400, 640), -1)
		fought.append(await _men(battle, presses, "_cycle_fast"))
		assert_eq(Engine.physics_ticks_per_second, SimClock.ticks_per_s * (1 if presses == [] else 4))
		assert_eq(Replay._time_scale_track, [])
		battle.free()
		await get_tree().process_frame
	assert_eq(_parted(fought[0], fought[1]), -1)


func test_a_battle_fought_in_slow_motion_and_watched_slowly_is_the_same_battle() -> void:
	assert_eq(await _first_difference([40, 60], [30, 50, 80]), -1)


## Whether any pace of the engine makes a tick exactly this long at so many ticks a second: tries the
## floats next to the pace that should.
func _can_hit(length: float, rate: int) -> bool:
	var bits: PackedByteArray = PackedFloat64Array([length * rate]).to_byte_array()
	var middle: int = bits.decode_s64(0)
	for step: int in range(-8, 9):
		bits.encode_s64(0, middle + step)
		if (1.0 / rate) * bits.decode_double(0) == length:
			return true
	return false


func test_every_speed_leaves_a_tick_as_long_as_it_was_fought() -> void:
	for fought: float in HUDScript.SLOWMO_PRESETS:
		for watched: float in HUDScript.SLOWMO_PRESETS + HUDScript.FAST_PRESETS:
			SimClock.reset()
			SimClock.fight_at(fought)
			SimClock.watch_at(watched)
			var at: String = "fought at %s, watched at %s" % [fought, watched]
			assert_eq((1.0 / Engine.physics_ticks_per_second) * Engine.time_scale,
					(1.0 / SimClock.ticks_per_s) * fought, at)
			var rate: int = roundi(SimClock.ticks_per_s * watched)
			var off: int = 1 if not _can_hit((1.0 / SimClock.ticks_per_s) * fought, rate) else 0
			assert_eq(absi(Engine.physics_ticks_per_second - rate), off, at)
			assert_eq(SimClock.pace(), fought, at)


func test_leaving_a_replay_watched_slowly_gives_the_engine_its_speed_back() -> void:
	Replay.mode = Replay.Mode.PLAYBACK
	var battle: Node = _battle()
	battle.get_node("HUD")._cycle_slowmo()
	assert_eq([Engine.physics_ticks_per_second, SimClock.pace()], [SimClock.ticks_per_s / 2, 1.0])
	battle.free()
	assert_eq([Engine.physics_ticks_per_second, Engine.time_scale], [SimClock.ticks_per_s, 1.0])


## A tick 0.43 as long can be made neither at 21 ticks a second nor at one more or less.
func test_a_pace_no_speed_can_hit_still_runs_at_the_speed_asked_for() -> void:
	SimClock.fight_at(0.43)
	SimClock.watch_at(0.35)
	var wanted: float = (1.0 / SimClock.ticks_per_s) * 0.43
	for rate: int in [20, 21, 22]:
		assert_false(_can_hit(wanted, rate), "no pace hits it at %d" % rate)
	assert_eq(Engine.physics_ticks_per_second, 21)
	assert_almost_eq((1.0 / Engine.physics_ticks_per_second) * Engine.time_scale, wanted, 1e-12)
	assert_eq(SimClock.pace(), 0.43)
