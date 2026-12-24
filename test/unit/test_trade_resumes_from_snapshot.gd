extends GutTest
## A battle resumed from a snapshot taken just before two men of a re-forming block trade places
## (NeighboursTrade) goes on exactly as the uninterrupted run did: every man's body, file and rank
## match it tick for tick. Guards a trade read off something the snapshot does not carry.

const ORDER_TICK := 40
# How many trades to resume before, one after another.
const TRADES := 2
# How long the two runs are compared for.
const COMPARED := 60
# Longer than the block takes to make that many trades; a cap, not a reading.
const ALL_TICKS := 1500

var _prev_mode: int
var _prev_steps: int


func before_each() -> void:
	_prev_mode = Replay.mode
	_prev_steps = Engine.max_physics_steps_per_frame
	# One tick to a drawn frame at most: the test looks for a trade once a drawn frame, and a slow
	# machine that runs several ticks between two frames would step over trades.
	Engine.max_physics_steps_per_frame = 1


func after_each() -> void:
	Replay.mode = _prev_mode
	Engine.max_physics_steps_per_frame = _prev_steps
	Replay.forced_seed = -1


func _men() -> Array:
	var u: Unit = get_tree().get_nodes_in_group("units").filter(
			func(v: Node) -> bool: return not v.is_queued_for_deletion())[0]
	return [u._sim_soldier_pos.duplicate(), u._sim_soldier_file.duplicate(),
			u._sim_soldier_rank.duplicate(), u.uid]


func test_a_trading_re_form_goes_on_from_a_snapshot_as_it_would_have() -> void:
	Replay.forced_seed = 1971
	Replay.start_recording()
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.drill_mode = true   # set before add_child so Battle._ready reads it
	battle.scenario = [{"team": 0, "type": "Spearmen", "x": 500, "y": 300, "count": 150,
			"facing": [0, 1], "formation": Unit.FORMATION_TIGHT, "frontage": 15}]
	add_child_autofree(battle)
	while battle.current_tick() < ORDER_TICK:
		await get_tree().physics_frame
	battle.enqueue_form_up([_men()[3]], Vector2(500, 600), -PI * 0.5, 6)
	for _i in range(5):
		await get_tree().physics_frame   # the order is taken and the files dealt
	Replay.mode = Replay.Mode.PLAYBACK   # a seek restores in playback
	var resumed: int = 0
	while resumed < TRADES and battle.current_tick() < ALL_TICKS:
		await get_tree().process_frame   # between ticks, as a seek (Battle.seek_to_tick) restores
		var snap: Dictionary = battle.capture_snapshot()
		var from: int = battle.current_tick()
		var before: Array = _men()
		# The bodies step ahead of the tick count (Battle._on_soldier_tick), so this is one step on.
		await get_tree().physics_frame
		var live: Dictionary = {battle.current_tick(): _men()}
		if _men()[1] == before[1] and _men()[2] == before[2]:
			continue   # nobody traded on that step
		while battle.current_tick() < from + COMPARED:
			await get_tree().physics_frame
			live[battle.current_tick()] = _men()
		await get_tree().process_frame
		battle.restore_snapshot(snap)
		var drift := {"positions": -1, "files": -1, "ranks": -1}
		while battle.current_tick() < from + COMPARED:
			await get_tree().physics_frame
			var now: Array = _men()
			for k in range(3):
				var what: String = drift.keys()[k]
				if drift[what] < 0 and now[k] != live[battle.current_tick()][k]:
					drift[what] = battle.current_tick()
		assert_eq(drift, {"positions": -1, "files": -1, "ranks": -1},
				"resumed at tick %d, just before a trade, the run first differs at these ticks" % from)
		resumed += 1
	assert_eq(resumed, TRADES, "the block traded often enough to test")
