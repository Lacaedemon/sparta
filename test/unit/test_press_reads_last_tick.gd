extends GutTest
## In a running battle the press (SoldierPress.prepare) files the men each block's melee picked on
## the tick just run, not the one before it, and still does on the first tick after a seek: the
## battle tick (SoldierFlight.tick) is set before the press reads it.

var _battle: Node = null
var _expected: Dictionary = {}   # team -> positions of the men who fought on the tick just run
var _checked: int = 0   # ticks checked on which some man had fought
var _fighting: bool = false
var _mismatch: Array = []
var _seek_pass: int = 0   # 0 before the seek, 1 after it
var _filed: Array = [{}, {}]   # per pass: tick -> what the press filed then (_filed_now)
var _saved: Array = [{}, {}]   # per pass: tick -> each unit's saved pick and its men's hp then
var _noted: int = 0   # picks saved from a front noted at the soldier tick (note_fronts)


func _units() -> Array:
	var out: Array = []
	for group in ["units", "routers"]:
		out.append_array(_battle.get_tree().get_nodes_in_group(group))
	return out


## Runs first on each physics frame, before Battle's soldier tick: the picks saved on the tick
## just run are the ones the press should file.
func _before_soldier_tick() -> void:
	if _battle == null or not is_instance_valid(_battle) or not _battle.is_inside_tree():
		return
	_expected = {}
	_fighting = false
	var saved: Array = []
	for o in _units():
		var s: Unit = o as Unit
		if s != null:
			saved.append([s.uid, s._fighting_men, s._sim_soldier_hp])
			if s._front_tick == _battle.current_tick() and not s._fighting_men.is_empty():
				_noted += 1   # it saved the front noted at the soldier tick just run
	saved.sort()
	_saved[_seek_pass][_battle.current_tick()] = str(saved)
	for o in _units():
		var u: Unit = o as Unit
		if u == null or u.state == Unit.State.DEAD or u._sim_soldier_pos.is_empty():
			continue
		# Every unit in play ran its own tick last frame and saved its pick then, under that
		# tick: one saved under any other (a seek that left the battle tick behind) is a fault.
		if _battle.current_tick() >= 2 and u._fighting_tick != _battle.current_tick():
			_mismatch.append([_battle.current_tick(), u.team, "saved under", u._fighting_tick])
		var list: Array = _expected.get_or_add(u.team, [])
		for j in u._fighting_men:
			if j < u._sim_soldier_pos.size() and u._sim_soldier_hp[j] > 0.0:
				list.append(u._sim_soldier_pos[j])
				_fighting = true


## Runs after Battle's soldier tick: every expected man is filed, and no other.
func _after_soldier_tick() -> void:
	if _battle == null or not is_instance_valid(_battle) or _expected.is_empty():
		return
	if _fighting:
		_checked += 1
	for team: int in _expected:
		var filed: int = 0
		var by_cell: Dictionary = SoldierPress._cells.get(team, {})
		for key in by_cell:
			filed += (by_cell[key] as PackedVector2Array).size()
		var want: Array = _expected[team]
		var all_there := true
		for q: Vector2 in want:
			all_there = all_there and SoldierPress._near(q, 1 - team, 0.0)
		if filed != want.size() or not all_there:
			_mismatch.append([_battle.current_tick(), team, filed, want.size()])
	_filed[_seek_pass][_battle.current_tick()] = _filed_now()


## What the press filed this tick, team by team, as a sorted list of the men's positions.
func _filed_now() -> String:
	var out: Array = []
	for team: int in [0, 1]:
		var men: Array = []
		var by_cell: Dictionary = SoldierPress._cells.get(team, {})
		for key in by_cell:
			for q: Vector2 in by_cell[key]:
				men.append(str(q))
		men.sort()
		out.append(men)
	return str(out)


func test_the_press_files_the_men_who_fought_on_the_tick_just_run_even_after_a_seek() -> void:
	var prev_mode: int = Replay.mode
	Replay.forced_seed = 424242
	Replay.start_recording()
	Replay.mode = Replay.Mode.PLAYBACK
	get_tree().physics_frame.connect(_before_soldier_tick)
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.scenario = [
		{"team": 0, "type": "Infantry", "x": 500, "y": 470, "count": 20},
		{"team": 1, "type": "Infantry", "x": 500, "y": 560, "count": 20, "facing": [0, -1]},
	]
	_battle.replay_snapshot_interval_ticks = 1000
	add_child_autofree(_battle)
	get_tree().physics_frame.connect(_after_soldier_tick)
	var a: Unit = null
	var b: Unit = null
	while _battle.current_tick() < 5:
		await get_tree().physics_frame
	for o in _units():
		if (o as Unit).team == 0:
			a = o
		else:
			b = o
	_battle._apply_order_cmd({"units": [a.uid], "x": 0.0, "y": 0.0, "target": b.uid})
	_battle._apply_order_cmd({"units": [b.uid], "x": 0.0, "y": 0.0, "target": a.uid})
	while _battle.current_tick() < 900 and _checked < 30:
		await get_tree().physics_frame
	assert_gt(_checked, 0, "setup: the blocks fought")
	var snap: Dictionary = _battle.capture_snapshot()
	var at: int = _battle.current_tick()
	while _battle.current_tick() < at + 15:
		await get_tree().physics_frame
	var before_seek: int = _checked
	_seek_pass = 1
	_battle.restore_snapshot(snap)
	var carried: int = 0
	for o in _units():
		if (o as Unit)._front_tick == SoldierFlight.tick:
			carried += 1
	assert_gt(carried, 0, "the restored units carry the fronts noted at the soldier tick just run")
	while _battle.current_tick() < at + 8:
		await get_tree().physics_frame
	assert_gt(_checked, before_seek, "setup: the press was checked after the seek")
	assert_eq(_mismatch, [], "each tick the press files exactly the men who fought on the last")
	var compared: int = 0
	for t: int in _filed[1]:
		if _filed[0].has(t):
			compared += 1
			assert_eq(_filed[1][t], _filed[0][t],
					"tick %d: the press after the seek files what it filed the first time" % t)
	assert_gt(compared, 3, "setup: ticks after the seek were compared with the run before it")
	# The seek lands between the soldier tick and the units' own ticks: each unit still strikes
	# with, and saves, the front noted at that soldier tick (SoldierFightingMen.note_fronts).
	var saved_compared: int = 0
	for t: int in _saved[1]:
		if _saved[0].has(t):
			saved_compared += 1
			assert_eq(_saved[1][t], _saved[0][t],
					"tick %d: after the seek each unit saved and struck as the first time" % t)
	assert_gt(saved_compared, 3, "setup: saved picks after the seek were compared")
	assert_gt(_noted, 0, "each fighting unit saves the front noted at its soldier tick")
	get_tree().physics_frame.disconnect(_before_soldier_tick)
	get_tree().physics_frame.disconnect(_after_soldier_tick)
	Replay.mode = prev_mode
