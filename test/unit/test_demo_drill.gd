extends GutTest
## The men of a drill judged by what the drill gives them (tools/demo/DemoDrill.gd, read off the
## dump's DemoState.drill_dealt): a small drill laid out by hand for the reading, and a live
## block for what the dump carries.

const PITCH := 9.0
const TOLERANCE := PITCH * DemoDefects.MISSLOT_SETTLED_FRAC
const STILL := PITCH * DemoDefects.DRILL_STILL_FRAC
const SECOND := DemoDefects.DRILL_STALL_SECONDS
const HALF_FILE := UnitFormation.ExplicatioDrill.HALF_FILE

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## A guide (man 0), a man a pitch to his right, and a man a pitch behind that one, all facing
## north, each on his place.
func _men() -> Array:
	return [[100.0, 100.0], [100.0 + PITCH, 100.0], [100.0 + PITCH, 100.0 + PITCH]]


func _drill(waiting: Array = []) -> Dictionary:
	return {"leaders": [SoldierFollow.HOLD, 0, 1], "offsets": [[0.0, 0.0], [PITCH, 0.0], [0.0, PITCH]],
			"fronts": [[0.0, -1.0], [0.0, -1.0], [0.0, -1.0]], "waiting": waiting}


## `men` standing at each of `ticks`, judged.
func _stalled(ticks: Array, men: Array, drill: Dictionary) -> int:
	return DemoDrill.stalled_out_of_place(ticks, ticks.map(func(_t: int) -> Array: return men),
			ticks.map(func(_t: int) -> Dictionary: return drill), TOLERANCE, STILL, SECOND)


func test_a_man_is_read_off_the_man_he_follows_in_the_front_he_steers_by() -> void:
	var men: Array = _men()
	for far in DemoDrill.off_place(men, _drill()):
		assert_almost_eq(far, 0.0, 0.001, "beside or behind his leader, on his place")
	# The man beside the guide stands 5 short: he is out, and the man behind him, who has kept
	# his distance from him, is not.
	men[1][0] -= 5.0
	men[2][0] -= 5.0
	var off: PackedFloat32Array = DemoDrill.off_place(men, _drill())
	assert_almost_eq(off[1], 5.0, 0.001, "5 off the place beside his leader")
	assert_almost_eq(off[2], 0.0, 0.001, "on his place behind his own leader, wherever that man stands")
	# Facing east, a man a pitch to the right stands south.
	var east: Dictionary = _drill()
	east["fronts"] = [[1.0, 0.0], [1.0, 0.0], [1.0, 0.0]]
	off = DemoDrill.off_place([[0.0, 0.0], [0.0, PITCH], [-PITCH, PITCH]], east)
	assert_almost_eq(off[1], 0.0, 0.001, "to his right")
	assert_almost_eq(off[2], 0.0, 0.001, "behind him")


func test_a_man_who_follows_nobody_or_waits_is_where_the_drill_has_him() -> void:
	var men: Array = _men()
	men[1][0] += 20.0
	assert_almost_eq(DemoDrill.off_place(men, _drill([0, 1, 0]))[1], 0.0, 0.001, "waiting in his old file")
	assert_almost_eq(DemoDrill.off_place(men, _drill([0, 0, 0]))[1], 20.0, 0.001, "told to go")
	assert_almost_eq(DemoDrill.off_place(men, _drill())[0], 0.0, 0.001, "the guide holds his ground")
	assert_eq(DemoDrill.off_place(men, {}).count(0.0), 3, "no drill, nobody read")


func test_a_stalled_drill_counts_the_men_out_of_their_places() -> void:
	var men: Array = _men()
	assert_eq(_stalled([0, 30, 60, 90], men, _drill()), 0, "stalled with every man on his place")
	men[2][1] += 6.0
	assert_eq(_stalled([0, 30, 60, 90], men, _drill()), 1, "one man stands too far behind his leader")
	assert_eq(_stalled([0, 30], men, _drill()), 0, "half a second says nothing of a stall")
	assert_eq(_stalled([0, 30, 60, 90], men, {}), 0, "no drill under way")
	assert_eq(DemoDrill.stalled_out_of_place([0, 30, 60], [men, men, men], [_drill(), {}, _drill()],
			TOLERANCE, STILL, SECOND), 0, "a sample with no drill between ends the stall")
	assert_eq(DemoDrill.stalled_out_of_place([0, 60], [men + [[0.0, 0.0]], men], [_drill(), _drill()],
			TOLERANCE, STILL, SECOND), 0, "a man fell between the samples")


func test_a_man_out_of_place_is_on_his_way_while_anybody_still_walks() -> void:
	# The last man stands a beat while the man he follows walks on: nobody has stalled.
	var samples: Array = []
	for k in range(5):
		var men: Array = _men()
		men[1][0] = 100.0 + PITCH + 20.0 - 5.0 * k
		men[2][1] += 6.0
		samples.append(men)
	var drills: Array = samples.map(func(_m: Array) -> Dictionary: return _drill())
	assert_eq(DemoDrill.stalled_out_of_place([0, 30, 60, 90, 120], samples, drills, TOLERANCE, STILL,
			SECOND), 0, "his leader still walks")
	# Slower than the bound from one sample to the next, but over it since he began: still walking.
	samples = []
	for k in range(5):
		var men: Array = _men()
		men[2][1] += 6.0 - 0.6 * STILL * k
		samples.append(men)
	assert_eq(DemoDrill.stalled_out_of_place([0, 30, 60, 90, 120], samples, drills, TOLERANCE, STILL,
			SECOND), 0, "a slow walk is a walk")


## Every man's dumped leader, offset and front put him on the place the unit has for him, the
## guide follows nobody, and nothing is dumped once the drill is over. In the drill back
## (duplicatio), a man steers by his file's front and may follow a man behind or beside him.
func test_the_dump_carries_what_the_drill_gives_each_man() -> void:
	Replay.forced_seed = 2007
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.scenario = [{"team": 0, "type": "Infantry", "x": 640.0, "y": 420.0, "count": 48,
			"facing": [1, 0], "formation": Unit.FORMATION_LOOSE}]
	add_child(_battle)
	for _i in range(12):
		await get_tree().physics_frame
	var u: Unit = null
	for child in _battle._units.get_children():
		if child is Unit:
			u = child
	assert_false(DemoState.relations(u).has("drill"), "no drill under way yet")
	for widen in [1, -1]:
		_battle.enqueue_file_double([u.uid], widen, UnitFormation.Anchor.CENTRE, HALF_FILE)
		for _i in range(60):
			await get_tree().physics_frame
		assert_true(u.explicatio_drill_active(), "precondition: under way")
		_assert_the_dump_gives_each_man_his_place(u, "widening" if widen > 0 else "closing")
		for _i in range(3200):
			if not u.explicatio_drill_active():
				break
			await get_tree().physics_frame
		assert_false(DemoState.relations(u).has("drill"), "the drill is over")


func _assert_the_dump_gives_each_man_his_place(u: Unit, what: String) -> void:
	var drill: Dictionary = DemoState.relations(u)["drill"]
	assert_eq(drill["leaders"].size(), u.soldiers, "%s: a leader for each man" % what)
	assert_true(drill["leaders"].any(func(l: int) -> bool: return l < 0), "%s: somebody holds" % what)
	var far: PackedFloat32Array = DemoDrill.off_place(DemoState.soldier_arrays(u)["pos"], drill)
	var walking: int = 0
	for i in range(u.soldiers):
		if int(drill["leaders"][i]) < 0:
			continue
		assert_almost_eq(far[i], u._sim_soldier_pos[i].distance_to(u._explicatio_places[i]), 0.05,
				"%s: man %d is as far off as the unit has him" % [what, i])
		walking += 1 if far[i] > 1.0 else 0
	assert_gt(walking, 0, "precondition, %s: somebody is still on his way" % what)


## Judged through the whole scan: the men of a stalled drill fail the clip when one is out of
## his place, and not when all stand on theirs.
func test_the_scan_fails_a_drill_stalled_with_a_man_out_of_place() -> void:
	for short in [0.0, 6.0]:
		var men: Array = _men()
		men[2][1] += short
		var snaps: Array = []
		for tick in [0, 30, 60, 90]:
			snaps.append({"tick": tick, "units": [{"uid": 4, "state": "IDLE", "facing": [0.0, -1.0],
					"soldiers_full": {"pos": men, "slots": men, "relations": {
						"leaders": [-1, -1, 1], "offsets": [[0.0, 0.0], [0.0, 0.0], [0.0, PITCH]],
						"dress": [1, -1, -1], "dress_offsets": [[PITCH, 0.0], [0.0, 0.0], [0.0, 0.0]],
						"following": [0, 0, 1], "drill": _drill()}},
					"motion_ref": {"formation_spacing": PITCH, "move_speed": 126.0, "turn_rate": PI,
						"walk_speed": 34.0, "pivot_radius": 56.0,
						"slot_grid": {"front": [0.0, -1.0]}}}]})
		var read: Array = DemoDefects.analyze(snaps)["verdicts"].filter(
				func(v: Dictionary) -> bool: return v["metric"] == "drill_out_of_place")
		assert_eq(read.size(), 1, "one verdict for the unit")
		assert_eq(bool(read[0]["pass"]), short == 0.0, "passes only with every man on his place")
		assert_eq(int(read[0]["worst"]), 0 if short == 0.0 else 1, "and names how many are not")
