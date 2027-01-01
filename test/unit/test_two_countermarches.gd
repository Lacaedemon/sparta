extends GutTest
## The duplicatio done by two countermarches (TwoCountermarches): each column an explicatio sent up an
## interval goes about to the rear man by man, then to the front again, and every man is back on his own
## station.

const SEED := 198703
const HALF_FILE := UnitFormation.ExplicatioDrill.HALF_FILE
const ALTERNATE_RANK := UnitFormation.ExplicatioDrill.ALTERNATE_RANK
const TWICE := DuplicatioMarch.Reading.TWO_COUNTERMARCHES

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## A block of 18 spearmen in open order, 3 files of 6, unfolded by `drill` and told to go back.
func _going_back(drill: int = HALF_FILE) -> Unit:
	Replay.forced_seed = SEED
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.terrain = []
	_battle.scenario = [{"team": 0, "type": "Spearmen", "x": 640, "y": 400, "count": 18, "frontage": 3,
			"facing": [0, 1], "formation": Unit.FORMATION_LOOSE}]
	add_child(_battle)
	for _i in range(8):
		await get_tree().physics_frame
	var u: Unit = null
	for child in _battle._units.get_children():
		if child is Unit:
			u = child
	_battle.enqueue_file_double([u.uid], 1, UnitFormation.Anchor.CENTRE, drill)
	await _ends(u, 1500)
	_battle.enqueue_file_double([u.uid], -1, UnitFormation.Anchor.CENTRE, drill,
			UnitFormation.ExplicatioSide.OUTWARD, UnitFormation.ExplicatioGround.LENGTHEN, TWICE)
	return u


func _ends(u: Unit, ticks: int) -> bool:
	for _t in range(ticks):
		await get_tree().physics_frame
		if not u.explicatio_drill_active():
			return true
	return false


func test_every_man_goes_about_twice_and_ends_on_his_own_station() -> void:
	var u: Unit = await _going_back()
	var stations: PackedVector2Array = []
	var guide: int = -1
	for i in range(u.soldiers):
		if u._sim_soldier_file[i] == 1 and u._sim_soldier_rank[i] == 0:
			guide = i
	for i in range(u.soldiers):
		stations.append(u._sim_soldier_pos[guide]
				+ Vector2((1 - u._sim_soldier_file[i]) * u.file_pitch_wu(), -u._sim_soldier_rank[i] * u.rank_pitch_wu()))
	var back: PackedByteArray = u._duplicatio_returning.duplicate()
	var about := PackedByteArray()
	about.resize(u.soldiers)
	var all_about: bool = false
	var closest: float = INF
	var ended: bool = false
	for _t in range(3000):
		await get_tree().physics_frame
		var now: int = 0
		for i in range(u.soldiers):
			if u._sim_soldier_facing[i].dot(u.facing) < -0.99:
				about[i] = 1
				now += 1
			for j in range(i):
				closest = minf(closest, u._sim_soldier_pos[i].distance_to(u._sim_soldier_pos[j]))
		all_about = all_about or now == back.count(1)
		if not u.explicatio_drill_active():
			ended = true
			break
	assert_true(ended, "the drill ends of itself")
	assert_eq(about, back, "the men of the intervals face about, and no other man does")
	assert_true(all_about, "at one time every one of them faces the rear")
	assert_gt(closest, 2.0 * u.soldier_body_radius(), "no two men touch as they go by each other")
	for i in range(u.soldiers):
		assert_lt(u._sim_soldier_pos[i].distance_to(stations[i]), 3.0, "man %d is on his own station" % i)
		assert_gt(u._sim_soldier_facing[i].dot(u.facing), 0.99, "man %d fronts" % i)
	assert_true(u._two_countermarches.is_empty(), "no column is at it still")


func test_where_every_second_man_went_up_they_face_about() -> void:
	var u: Unit = await _going_back(ALTERNATE_RANK)
	assert_eq(u._duplicatio_march, DuplicatioMarch.Reading.FACE_ABOUT, "no column can end between the men who stayed")
	assert_true(u._two_countermarches.is_empty())


func test_a_man_falls_and_the_rest_go_back_the_short_way() -> void:
	var u: Unit = await _going_back()
	for _t in range(200):
		await get_tree().physics_frame
	assert_false(u._two_countermarches.is_empty(), "precondition: the columns are at it")
	var snapshot: Dictionary = u.to_snapshot_dict()
	var at: Dictionary = u._two_countermarches.duplicate(true)
	u._two_countermarches = {}
	u.apply_snapshot_dict(snapshot)
	assert_eq(u._two_countermarches, at, "a saved battle keeps what each column is at")
	u._sim_soldier_hp[u._duplicatio_returning.find(1)] = 0.0
	SoldierMelee.reap(u, null)
	assert_eq(u.soldiers, 17, "precondition: a man fell")
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_true(u._two_countermarches.is_empty(), "the countermarch is off")
	assert_true(await _ends(u, 2000), "and the drill still ends")
