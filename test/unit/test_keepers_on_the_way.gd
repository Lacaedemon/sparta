extends GutTest
## Blocks whose men keep on each other (SoldierKeeping) on marches that a gap, a friend, a ford or a new order
## breaks: they turn where they have room, leave nobody behind, and halt only where they have to.

const RIVER: Array = [{"rect": [0, 300, 1100, 200], "flow": "x", "depth_m": 1.9, "bank_rise_m": 0.2,
		"bank_run_m": 0.5, "shelf_m": 4.3, "fords": [{"from": 560, "to": 720, "depth_m": 0.7}]}]

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


func _keeping(at: Vector2, men: int, facing: Vector2 = Vector2.DOWN, more: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"team": 0, "type": "Infantry", "x": at.x, "y": at.y, "count": men,
			"facing": [facing.x, facing.y], "relational_keeping": true}
	out.merge(more, true)
	return out


func _start(scenario: Array, rivers: Array = []) -> Array[Unit]:
	Replay.forced_seed = 20480
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.terrain = []
	_battle.rivers.assign(RiverMap.parse(rivers)["rivers"] if not rivers.is_empty() else [])
	_battle.scenario = scenario
	add_child(_battle)
	for _i in range(8):
		await get_tree().physics_frame
	var out: Array[Unit] = []
	for child in _battle._units.get_children():
		if child is Unit:
			out.append(child)
	out.sort_custom(func(a: Unit, b: Unit) -> bool: return a.uid < b.uid)
	return out


## Run until none of `units` has an order left, or `ticks` have passed: true if their marches ended.
func _until_done(units: Array[Unit], ticks: int, each: Callable = Callable()) -> bool:
	for t in range(ticks):
		await get_tree().physics_frame
		if each.is_valid():
			each.call(t)
		if t > 10 and units.all(func(u: Unit) -> bool: return u.current_order == null and not u.has_move_target):
			return true
	return false


func _guide_pace(u: Unit) -> float:
	return u._sim_body_vel[SoldierKeepingGuide.guide_of(u)].length()


func test_a_new_order_on_the_march_brings_no_halt() -> void:
	var u: Unit = (await _start([_keeping(Vector2(500, 200), 60)]))[0]
	_battle.enqueue_order([u.uid], Vector2(500, 900), -1)
	for _i in range(400):
		await get_tree().physics_frame
	var pace: float = _guide_pace(u)
	assert_gt(pace, 20.0, "setup: it is on the march")
	_battle.enqueue_order([u.uid], Vector2(500, 1100), -1)
	var least: float = pace
	for _i in range(200):
		await get_tree().physics_frame
		least = minf(least, _guide_pace(u))
	assert_gt(least, 0.9 * pace, "its guide walks on and takes up the new way")
	assert_true(await _until_done([u], 2400))
	assert_lt(u.position.distance_to(Vector2(500, 1100)), 5.0, "to the new mark")


func test_a_block_standing_still_dresses_before_it_steps_off() -> void:
	var u: Unit = (await _start([_keeping(Vector2(500, 200), 60)]))[0]
	_battle.enqueue_order([u.uid], Vector2(500, 900), -1)
	assert_true(u._reform_holding(), "a standing block still dresses its ranks first")


func test_two_who_meet_and_whose_marks_lie_beyond_each_other_come_to_them() -> void:
	var units: Array[Unit] = await _start([_keeping(Vector2(620, 520), 48), _keeping(Vector2(650, 850), 32, Vector2.UP)])
	var marks: Array[Vector2] = [Vector2(620, 960), Vector2(650, 410)]
	for i in range(2):
		_battle.enqueue_order([units[i].uid], marks[i], -1)
	assert_true(await _until_done(units, 4500), "both marches end")
	for i in range(2):
		assert_lt(units[i].position.distance_to(marks[i]), 5.0, "block %d is at its mark" % i)


func test_no_man_is_left_behind_the_friends_when_the_files_come_up() -> void:
	const MARK := Vector2(960, 1120)
	var friends: Dictionary = {"type": "Spearmen", "frontage": 30, "relational_keeping": false}
	var units: Array[Unit] = await _start([_keeping(Vector2(960, 640), 72),
			_keeping(Vector2(750, 860), 90, Vector2.DOWN, friends), _keeping(Vector2(1170, 860), 90, Vector2.DOWN, friends)])
	var u: Unit = units[0]
	_battle.enqueue_order([u.uid], MARK, -1)
	assert_true(await _until_done([u], 4800), "its march ends")
	var strays: Array = Array(u._sim_soldier_pos).filter(func(p: Vector2) -> bool: return p.y < units[1].position.y)
	assert_eq(strays.size(), 0, "every man is through")
	assert_lt(u.position.distance_to(MARK), 2.0 * u.soldier_body_radius(), "and it stands at its mark")


func test_two_from_either_bank_take_turns_at_a_ford() -> void:
	var units: Array[Unit] = await _start([_keeping(Vector2(620, 120), 40), _keeping(Vector2(620, 780), 60, Vector2.UP)], RIVER)
	var marks: Array[Vector2] = [Vector2(620, 820), Vector2(620, 100)]
	for i in range(2):
		_battle.enqueue_order([units[i].uid], marks[i], -1)
	var deep: Array[int] = [0]
	var done: bool = await _until_done(units, 9000, func(t: int) -> void:
			if t % 20 == 0:
				for u: Unit in units:
					deep[0] += Array(u._sim_soldier_pos).filter(PathField.for_unit(u).is_blocked).size())
	assert_true(done, "both marches end")
	for _t in range(1500):   # the last men still wade as their leader comes to his mark
		if range(2).all(func(i: int) -> bool: return units[i].position.distance_to(marks[i]) < 10.0):
			break
		await get_tree().physics_frame
	assert_eq(deep[0], 0, "nobody is pushed into the deep")
	for i in range(2):
		assert_lt(units[i].position.distance_to(marks[i]), 10.0, "block %d is over" % i)


## Closed ranks deep wait for a column that has to wheel as it comes out.
func test_a_deep_block_leaves_a_column_room_to_wheel_out() -> void:
	var units: Array[Unit] = await _start([_keeping(Vector2(610, 190), 60),
			_keeping(Vector2(620, 700), 48, Vector2.UP, {"type": "Spearmen"})],
			[RIVER[0].merged({"depth_m": 1.5, "fords": [{"from": 530, "to": 710, "depth_m": 0.45}]}, true)])
	_battle.enqueue_order([units[0].uid], Vector2(920, 820), -1)
	_battle.enqueue_order([units[1].uid], Vector2(390, 120), -1)
	var led_by: int = -1
	var off: float = 0.0   # how far any of its men comes off the man he keeps on as it goes back to give room
	for t in range(9000):
		await get_tree().physics_frame
		if t < 700 and GuideFlank.about(units[1]):
			var k: Dictionary = SoldierKeeping.targets(units[1], 48)
			led_by = units[1].soldier_ranks(48)[k["guide"]]
			for i in range(48):
				off = maxf(off, units[1]._sim_soldier_pos[i].distance_to(k["places"][i]) if i != k["guide"] else 0.0)
		if t > 120 and units[0].orders.is_empty() and units[1].orders.is_empty():
			break
	assert_eq(led_by, 15, "its men turn about to give room, and the rear man of a file leads")
	assert_lt(off, 0.2 * units[1].file_pitch_wu(), "in line")
	assert_lt(units[0].position.distance_to(Vector2(920, 820)), 10.0, "he comes out and goes on")
	assert_lt(units[1].position.distance_to(Vector2(390, 120)), 10.0, "and it goes over after him")


func test_men_who_rally_standing_in_their_ranks_walk_round_nobody() -> void:
	var u: Unit = (await _start([_keeping(Vector2(500, 500), 40)]))[0]
	var files: PackedInt32Array = u._sim_soldier_file.duplicate()
	var leader: int = SoldierKeepingGuide.guide_of(u) + 3
	KeepersRally.form_on(u, leader)
	assert_eq(u.keep_guide_file, -1, "the right-hand file's leader stays guide")
	assert_eq(u._sim_soldier_file, files, "and every man keeps his file")
	u._sim_soldier_pos[(leader + 5) % 40] += Vector2(0, -200)
	KeepersRally.form_on(u, leader)
	assert_eq(u.keep_guide_file, u._sim_soldier_file[leader], "with a man astray they form on their leader")


func test_one_who_waits_his_turn_at_a_ford_does_not_set_off_into_it() -> void:
	var narrow: Array = RIVER.duplicate(true)
	narrow[0]["fords"][0]["to"] = 680
	var units: Array[Unit] = await _start([_keeping(Vector2(720, 120), 40), _keeping(Vector2(620, 760), 24, Vector2.UP)], narrow)
	var marks: Array[Vector2] = [Vector2(620, 820), Vector2(620, 100)]
	for i in range(2):
		_battle.enqueue_order([units[i].uid], marks[i], -1)
	assert_true(await _until_done(units, 9000), "both marches end")
	for _t in range(300):   # its leader is there first: his men, who waded on after him, come up
		await get_tree().physics_frame
	for i in range(2):
		assert_lt(units[i].position.distance_to(marks[i]), 5.0, "block %d is at its mark" % i)


func test_no_files_fall_back_for_a_gap_a_mans_breadth_too_narrow() -> void:
	var friends: Dictionary = {"relational_keeping": false}
	var units: Array[Unit] = await _start([_keeping(Vector2(800, 400), 60), _keeping(Vector2(612, 560), 60, Vector2.DOWN, friends),
			_keeping(Vector2(988, 560), 60, Vector2.DOWN, friends)])
	var u: Unit = units[0]
	_battle.enqueue_order([u.uid], Vector2(800, 900), -1)
	var fell: Array[int] = [0]
	assert_true(await _until_done([u], 2400, func(_t: int) -> void: fell[0] += u._fronts_before.size()), "its march ends")
	assert_eq(fell[0], 0, "no file falls back")
	assert_lt(u.position.distance_to(Vector2(800, 900)), 5.0, "it stands at its mark")
