extends GutTest
## A battle resumed from a snapshot taken while a block re-forms on other files goes on exactly as
## the uninterrupted run did: every man's body, file and rank match it tick for tick. Guards a
## reading carried from one tick to the next and left out of Unit.to_snapshot_dict.

# The order is given at this tick; the block is still re-forming at every snapshot.
const ORDER_TICK := 40
const SNAP_TICKS: Array[int] = [120, 200, 260]
# How long the two runs are compared for.
const COMPARED := 120

var _prev_mode: int


func before_each() -> void:
	_prev_mode = Replay.mode


func after_each() -> void:
	Replay.mode = _prev_mode
	Replay.forced_seed = -1


func _block() -> Unit:
	return get_tree().get_nodes_in_group("units").filter(
			func(u: Node) -> bool: return not u.is_queued_for_deletion())[0]


func _men() -> Array:
	var u: Unit = _block()
	return [u._sim_soldier_pos.duplicate(), u._sim_soldier_file.duplicate(),
			u._sim_soldier_rank.duplicate()]


func test_a_re_form_goes_on_from_a_snapshot_as_it_would_have() -> void:
	Replay.forced_seed = 1971
	Replay.start_recording()
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.drill_mode = true   # set before add_child so Battle._ready reads it
	battle.scenario = [{"team": 0, "type": "Spearmen", "x": 500, "y": 300, "count": 150,
			"facing": [0, 1], "formation": Unit.FORMATION_NORMAL, "frontage": 10}]
	add_child_autofree(battle)
	while battle.current_tick() < ORDER_TICK:
		await get_tree().physics_frame
	battle.enqueue_form_up([_block().uid], Vector2(500, 600), -PI * 0.5, 21)
	for snap_tick in SNAP_TICKS:
		while battle.current_tick() < snap_tick:
			await get_tree().physics_frame
		assert_true(_block()._reform_holding(), "tick %d: the block is re-forming" % snap_tick)
		await get_tree().process_frame   # between ticks, as a seek (Battle.seek_to_tick) restores
		var snap: Dictionary = battle.capture_snapshot()
		var live: Dictionary = {}
		while battle.current_tick() < snap_tick + COMPARED:
			await get_tree().physics_frame
			live[battle.current_tick()] = _men()
		await get_tree().process_frame
		Replay.mode = Replay.Mode.PLAYBACK   # a seek restores in playback
		battle.restore_snapshot(snap)
		var drift := {"positions": -1, "files": -1, "ranks": -1}
		while battle.current_tick() < snap_tick + COMPARED:
			await get_tree().physics_frame
			var now: Array = _men()
			for k in range(3):
				var what: String = drift.keys()[k]
				if drift[what] < 0 and now[k] != live[battle.current_tick()][k]:
					drift[what] = battle.current_tick()
		assert_eq(drift, {"positions": -1, "files": -1, "ranks": -1},
				"from tick %d the resumed run first differs at these ticks" % snap_tick)
		battle.restore_snapshot(snap)
