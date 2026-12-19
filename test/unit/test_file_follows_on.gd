extends GutTest
## A man of a marching file who was held up while the men behind him went on past follows on behind
## them (FileFollowsOn): he trades ranks with the man of his file in front of him.

const TOUCH := 9.5
const A_STEP := 0.5
# Longer than 36 Spearmen take to march 300 wu; a cap, not a reading.
const MARCH_TICKS := 2400

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## The head of the file stands behind the two men who should follow him, touching the last of them:
## he trades with that man, who is then the head, and trades with the next when he touches him.
func test_the_man_left_behind_comes_to_the_rear_a_man_at_a_time() -> void:
	var files := PackedInt32Array([0, 0, 0])
	var here := PackedVector2Array([Vector2(0, 0), Vector2(18, 0), Vector2(9, 0)])
	var by_rank := [Vector2(30, 0), Vector2(21, 0), Vector2(12, 0)]
	var ranks := PackedInt32Array([0, 1, 2])
	for wanted in [[2, 1, 0], [2, 0, 1], [2, 0, 1]]:
		var places := PackedVector2Array()
		for r in ranks:
			places.append(by_rank[r])
		ranks = FileFollowsOn.trade(files, ranks, here, places, TOUCH, A_STEP)
		assert_eq(Array(ranks), wanted)


## Nobody trades with a man of another file, a man out of reach, or the man he rightly follows.
func test_a_file_in_order_and_men_of_two_files_trade_nothing() -> void:
	var ranks := PackedInt32Array([0, 1])
	var here := PackedVector2Array([Vector2(0, 0), Vector2(9, 0)])
	var past := PackedVector2Array([Vector2(30, 0), Vector2(21, 0)])
	assert_eq(FileFollowsOn.trade(PackedInt32Array([0, 1]), ranks, here, past, TOUCH, A_STEP), ranks,
			"two files")
	assert_eq(FileFollowsOn.trade(PackedInt32Array([0, 0]), ranks, here, past, 8.0, A_STEP), ranks,
			"out of reach")
	var behind := PackedVector2Array([Vector2(21, 0), Vector2(30, 0)])
	assert_eq(FileFollowsOn.trade(PackedInt32Array([0, 0]), ranks, here, behind, TOUCH, A_STEP), ranks,
			"his place is behind the man in front of him")


## A block quarter-turned and then marched with the reform hold off re-squares as it walks. The
## head of an outer file is held by a man crossing the other way and his file goes on past him; every
## man is on a place by the time the march ends.
func test_a_block_re_squared_on_the_march_leaves_no_man_off_his_place() -> void:
	Replay.forced_seed = 1702
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true   # set before add_child so Battle._ready reads it
	_battle.scenario = [{"team": 0, "type": "Spearmen", "x": 700, "y": -200, "count": 36,
			"frontage": 9, "facing": [0, -1], "reform_before_move": false}]
	add_child(_battle)
	for _i in range(20):
		await get_tree().physics_frame
	var u: Unit = _battle._units.get_child(0)
	u.quarter_turn(1)
	for _i in range(140):
		await get_tree().physics_frame
	assert_almost_eq(u.facing.x, 1.0, 1e-3, "precondition: turned east")
	_battle.enqueue_order([u.uid], Vector2(1000, -200), -1)
	for _t in range(MARCH_TICKS):
		await get_tree().physics_frame
		if u.current_order == null:
			break
	assert_null(u.current_order, "the march ends")
	assert_true(u._reform_bodies_settled(Unit.REFORM_SETTLE_EPS_RESHAPE), "every man on his place")
	var held := {}
	for i in range(u.soldiers):
		held[Vector2i(u._sim_soldier_file[i], u._sim_soldier_rank[i])] = i
	assert_eq(held.size(), u.soldiers, "and no two men on one place")
