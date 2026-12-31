extends GutTest
## DemoStateSink: the replay path's env-gated state dumping (DemoRunner is freed when the
## battle scene replaces it, so a root-surviving sink carries the dump instead). Covers the
## env arming contract and a real dump against a live Battle, through the same shared
## DemoState.build_snapshot the scripted-input recorder uses.

const SinkScript = preload("res://tools/demo/DemoStateSink.gd")

var _battle: Node = null
var _saved_env: Dictionary = {}


func before_each() -> void:
	# Snapshot/restore the env vars the sink reads, so a developer's shell (or another
	# test) can't leak arming state in either direction.
	_saved_env = {}
	for key in ["SPARTA_DEMO_STATE", "SPARTA_DEMO_STATE_DIR", "SPARTA_DEMO_STATE_FULL"]:
		_saved_env[key] = OS.get_environment(key) if OS.has_environment(key) else null
		OS.unset_environment(key)


func after_each() -> void:
	for key in _saved_env:
		if _saved_env[key] == null:
			OS.unset_environment(key)
		else:
			OS.set_environment(key, _saved_env[key])
	get_tree().paused = false
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


func test_arm_from_env_is_null_when_unarmed() -> void:
	assert_null(SinkScript.arm_from_env("test"),
			"no SPARTA_DEMO_STATE -> no sink at all (a movie recording never creates one)")
	OS.set_environment("SPARTA_DEMO_STATE", "")
	assert_null(SinkScript.arm_from_env("test"), "an empty tick list arms nothing either")


func test_arm_from_env_reads_ticks_dir_and_full() -> void:
	OS.set_environment("SPARTA_DEMO_STATE", "8,60,120")
	OS.set_environment("SPARTA_DEMO_STATE_DIR", "user://sink_test_out")
	OS.set_environment("SPARTA_DEMO_STATE_FULL", "1")
	var sink = SinkScript.arm_from_env("test")
	assert_not_null(sink, "a tick list arms the sink")
	autofree(sink)
	assert_eq(sink._ticks, [8, 60, 120], "the env tick list parses in order")
	assert_eq(sink._dir, "user://sink_test_out", "the output dir reads through")
	assert_true(sink._full, "FULL=1 requests the raw per-soldier arrays")


## A drill of one unit, and a sink armed for `ticks` that writes to `dir` but is not in the tree.
func _sink_on_a_drill(ticks: String, dir: String) -> Node:
	Replay.forced_seed = 1831
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.scenario = [{"team": 0, "type": "Archers", "x": 700.0, "y": 420.0, "count": 12},
			{"team": 0, "type": "Infantry", "x": 1000.0, "y": 420.0, "count": 12}]
	add_child(_battle)
	OS.set_environment("SPARTA_DEMO_STATE", ticks)
	OS.set_environment("SPARTA_DEMO_STATE_DIR", dir)
	var sink = SinkScript.arm_from_env("test")
	autofree(sink)
	DirAccess.make_dir_recursive_absolute(dir)
	return sink


func _snapshot(dir: String, tick: int) -> Dictionary:
	var path: String = "%s/state_%05d.json" % [dir, tick]
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	return parsed


func test_a_battle_that_ends_early_is_marked_and_leaves_no_tick_to_wait_for() -> void:
	var sink: Node = _sink_on_a_drill("0,500,900", "user://sink_test_end")
	sink._bit_ticks = [700]
	var tick: int = _battle.current_tick()
	sink._dumped[0] = true
	sink._close(_battle, tick)
	assert_true(_snapshot("user://sink_test_end", tick).get("battle_over", false), "the end is marked")
	assert_eq(sink._dumped.size(), 3, "no armed tick is left to wait for")
	assert_eq(sink._bit_dumped.size(), 1, "nor a raw-bit one")


func test_the_sink_runs_on_when_the_end_of_the_battle_pauses_the_tree() -> void:
	var sink: Node = _sink_on_a_drill("0,500", "user://sink_test_paused")
	add_child(sink)
	get_tree().paused = true
	assert_true(sink.can_process(), "or it would never see that the battle is over")
	remove_child(sink)
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://sink_test_paused/hash_stream.jsonl"))


func test_a_battle_that_ends_after_the_last_tick_writes_nothing_more() -> void:
	var sink: Node = _sink_on_a_drill("0", "user://sink_test_late")
	sink._dumped[0] = true
	sink._close(_battle, 77)
	assert_false(FileAccess.file_exists("user://sink_test_late/state_00077.json"))


func test_a_unit_that_runs_off_the_map_is_listed_and_one_cut_down_is_not() -> void:
	var sink: Node = _sink_on_a_drill("0", "user://sink_test_away")
	var runs: Unit = _battle._units.get_child(0)
	var falls: Unit = _battle._units.get_child(1)
	sink._leavers.watch(_battle)
	sink._leavers.watch(_battle)   # each tick, and each unit is heard once
	var none: Dictionary = {}
	sink._leavers.add_to(none)
	assert_true(none.is_empty(), "nobody has gone yet")
	runs.soldiers = 7
	runs._escape()
	falls._remove_from_play()
	var tick: int = _battle.current_tick()
	sink._dump(_battle, tick)
	var away: Array = _snapshot("user://sink_test_away", tick).get("escaped", [])
	assert_eq(away.size(), 1, "one got away")
	assert_eq([int(away[0]["uid"]), int(away[0]["team"]), int(away[0]["men"]), int(away[0]["tick"])],
			[runs.uid, 0, 7, tick])


func test_dump_writes_a_parseable_snapshot_of_a_live_battle() -> void:
	Replay.forced_seed = 12345
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.scenario = [{"team": 0, "type": "Infantry", "x": 400.0, "y": 300.0}]
	add_child(_battle)

	OS.set_environment("SPARTA_DEMO_STATE", "0")
	OS.set_environment("SPARTA_DEMO_STATE_DIR", "user://sink_test_dump")
	var sink = SinkScript.arm_from_env("test")
	assert_not_null(sink, "sanity: armed")
	autofree(sink)
	# Drive _dump directly rather than adding the sink to the tree: in the tree it would
	# quit the whole test run once its ticks were satisfied (that behavior is the tool
	# contract, deliberately not exercised inside a GUT run).
	DirAccess.make_dir_recursive_absolute(sink._dir)
	sink._dump(_battle, _battle.current_tick())

	var path: String = "user://sink_test_dump/state_%05d.json" % _battle.current_tick()
	assert_true(FileAccess.file_exists(path), "the snapshot file lands at the armed dir")
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	assert_not_null(parsed, "the snapshot is valid JSON")
	assert_eq(int(parsed["tick"]), _battle.current_tick(), "the tick field matches")
	assert_eq(parsed["units"].size(), 1, "the staged unit is in the snapshot")
	assert_eq(parsed["units"][0]["name"], "Infantry 1",
			"the record carries the shared unit_record fields")
	# remove_absolute needs a real OS path -- a raw user:// silently fails to delete,
	# leaving a stray file in the app-data dir after every run.
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
