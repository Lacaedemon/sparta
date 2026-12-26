extends GutTest
## A block that widens beside standing friends keeps off their ground (GroundTaken, LeavesRoom, OpensAway).

const AT := Vector2(800, 460)

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	await get_tree().physics_frame


## A block of 63 archers in `formation`, nine files of seven, with a block of 80 spearmen level with it at
## each of `friends` (x). The widening block comes first.
func _stage(friends: Array, formation: int = Unit.FORMATION_LOOSE) -> Array[Unit]:
	Replay.forced_seed = 2118
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	var bare: Array[Dictionary] = []
	_battle.terrain = bare
	_battle.scenario = [{"team": 0, "type": "Archers", "x": AT.x, "y": AT.y, "count": 63, "frontage": 9,
			"formation": formation, "facing": [0, -1]}]
	for x: float in friends:
		_battle.scenario.append({"team": 0, "type": "Spearmen", "x": x, "y": AT.y, "count": 80, "frontage": 10,
				"facing": [0, -1]})
	add_child(_battle)
	for _i in range(20):
		await get_tree().physics_frame
	var units: Array[Unit] = []
	units.assign(_battle._units.get_children().filter(func(c: Node) -> bool: return c is Unit))
	units.sort_custom(func(a: Unit, b: Unit) -> bool: return a.uid < b.uid)
	return units


func _run(ticks: int) -> void:
	for _i in range(ticks):
		await get_tree().physics_frame


## The least room between a man of `a` and one of `b`, or between two of `a`.
func _room(a: Unit, b: Unit) -> float:
	var least: float = INF
	for i in range(a.soldiers):
		for k in range(i if a == b else b.soldiers):
			least = minf(least, a._sim_soldier_pos[i].distance_to(b._sim_soldier_pos[k]))
	return least


func test_the_file_beside_a_friend_stands_and_the_rest_widen_away_from_him() -> void:
	for case: Array in [[1030.0, UnitFormation.Anchor.RIGHT], [570.0, UnitFormation.Anchor.LEFT]]:
		var units: Array[Unit] = await _stage([case[0]])
		var u: Unit = units[0]
		var friend: Unit = units[1]
		var stood: PackedVector2Array = friend._sim_soldier_pos.duplicate()
		_battle.enqueue_file_double([u.uid], 1)
		await _run(2)
		assert_eq(u._explicatio_held, case[1], "the file beside the friend at %d stands" % case[0])
		var ticks: int = 0
		while ticks < 3000 and u.explicatio_drill_active():
			await get_tree().physics_frame
			ticks += 1
		assert_false(u.explicatio_drill_active(), "the drill is over")
		assert_eq(UnitFormation.frontage(u), 18, "on twice the files")
		assert_gt(_room(u, friend), 0.9 * u.file_pitch_wu(), "a file's distance from the friend")
		assert_eq(friend._sim_soldier_pos, stood, "who has not been pushed")
		await after_each()


func test_between_two_friends_the_files_open_as_far_as_there_is_ground() -> void:
	var units: Array[Unit] = await _stage([1100.0, 500.0])
	var u: Unit = units[0]
	_battle.enqueue_file_double([u.uid], 1)
	await _run(900)
	assert_true(u.explicatio_drill_active(), "some men have no ground to step up on, so the drill waits")
	assert_gt(u._explicatio_waiting.count(1), 0, "they stand in their files")
	assert_gt(_room(u, u), 0.9 * u.file_pitch_wu(), "nobody is squeezed")
	for f: Unit in [units[1], units[2]]:
		assert_gt(_room(u, f), 0.9 * u.file_pitch_wu(), "nobody comes nearer a friend than a file's distance")


func test_a_close_block_with_too_little_ground_shares_what_there_is() -> void:
	# In close order, 162 wu of front with 60 wu free on either side: too little for its nine files in open
	# order, which need 288.
	var units: Array[Unit] = await _stage([981.0, 619.0], Unit.FORMATION_NORMAL)
	var u: Unit = units[0]
	assert_almost_eq(u.file_pitch_wu(), 18.0, 0.01, "precondition: it stands in close order")
	_battle.enqueue_file_double([u.uid], 1)
	assert_true(u._drill_opening, "precondition: it opens out first")
	await _run(900)
	assert_false(u._drill_opening, "it has opened as far as it can")
	assert_gt(_room(u, u), 18.5, "every man has more room than he had")
	for f: Unit in [units[1], units[2]]:
		assert_gt(_room(u, f), 0.9 * u.file_pitch_wu(), "and nobody is pressed against a friend")


func test_the_rest_step_up_once_the_friend_has_marched_off() -> void:
	var units: Array[Unit] = await _stage([1100.0, 500.0])
	var u: Unit = units[0]
	var friend: Unit = units[1]
	_battle.enqueue_file_double([u.uid], 1)
	await _run(900)
	var waiting: int = u._explicatio_waiting.count(1)
	_battle.enqueue_order([friend.uid], Vector2(1100, 80), -1)
	var least: float = INF
	for _i in range(1200):
		await get_tree().physics_frame
		if _i % 20 == 0:
			least = minf(least, _room(u, friend))
	assert_lt(u._explicatio_waiting.count(1), waiting, "the files on his side open and their men step up")
	assert_gt(least, 0.75 * u.file_pitch_wu(), "and none of them went into his ranks as he left")


func test_a_friend_who_comes_up_beside_it_sends_no_file_back() -> void:
	var units: Array[Unit] = await _stage([1500.0])
	var u: Unit = units[0]
	_battle.enqueue_file_double([u.uid], 1)
	await _run(300)
	var taken: Array[KeepOffBox] = [KeepOffBox.new(Rect2(850, 300, 300, 300), 0.0)]
	var out: float = 0.0
	for i in range(u.soldiers):
		if u._sim_soldier_rank[i] == 0:
			out = maxf(out, u._sim_soldier_pos[i].x - AT.x)
	assert_gt(out, 50.0, "precondition: files stand on that ground already")
	assert_almost_eq(LeavesRoom._open(u, taken, Vector2(AT.x, 352.0), 1.0, 1000.0), out, 0.5,
			"the ground they stand on is theirs")


func test_the_front_does_not_come_forward_when_a_friend_stands_where_it_is_told_to_widen() -> void:
	# Its right flank is to stand and its files to go out to the left, where the friend is.
	var units: Array[Unit] = await _stage([570.0])
	var u: Unit = units[0]
	var line: float = _front(u)
	_battle.enqueue_file_double([u.uid], 1, UnitFormation.Anchor.RIGHT)
	var forward: float = 0.0
	for _i in range(700):
		await get_tree().physics_frame
		forward = maxf(forward, line - _front(u))
	assert_lt(forward, 0.25 * u.rank_pitch_wu(), "no man of the front rank is shoved off his place")
	assert_gt(_room(u, u), 0.9 * u.file_pitch_wu(), "and nobody is squeezed")


## Where the foremost man of `u`, who faces up the field, stands.
func _front(u: Unit) -> float:
	return Array(u._sim_soldier_pos).map(func(p: Vector2) -> float: return p.y).min()
