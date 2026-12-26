extends GutTest
## The files of a widening block leave each other room where rock bars a wing (LeavesRoom).

const PITCH := 36.0
## The files that stay of nine old files whose intervals open outward from the middle one.
const FILES := [1, 3, 5, 7, 8, 10, 12, 14, 16]
const STAND := 8


func _at(left: float, right: float) -> Dictionary:
	return LeavesRoom.off_guide(FILES, STAND, PITCH, Vector2(-left, right))


func test_on_open_ground_every_file_opens_to_its_place() -> void:
	var at: Dictionary = _at(1000.0, 1000.0)
	for f: int in FILES:
		assert_almost_eq(at[f], (f - STAND) * PITCH, 0.001, "file %d" % f)


func test_by_rock_each_file_leaves_those_beyond_it_a_pitch_each() -> void:
	var at: Dictionary = _at(1000.0, 170.0)
	assert_almost_eq(at[16], 170.0, 0.001, "the outer file stands at the rock")
	assert_almost_eq(at[14], 170.0 - PITCH, 0.001, "the next a pitch inside it")
	assert_almost_eq(at[10], 170.0 - 3.0 * PITCH, 0.001, "and so on inward")
	assert_almost_eq(at[1], -7.0 * PITCH, 0.001, "the other wing opens in full")


func test_with_ground_for_some_the_inner_files_open_in_full() -> void:
	var at: Dictionary = _at(200.0, 250.0)
	assert_almost_eq(at[10], 2.0 * PITCH, 0.001, "the file next the guide's has its place")
	assert_almost_eq(at[12], 4.0 * PITCH, 0.001, "and so has the next")
	assert_almost_eq(at[14], 250.0 - PITCH, 0.001, "the third stops short for the fourth")


func test_with_less_than_a_pitch_each_they_share_it() -> void:
	var at: Dictionary = _at(1000.0, 80.0)
	for n in range(1, 5):
		assert_almost_eq(at[FILES[4 + n]], 20.0 * n, 0.001, "file %d" % n)


func test_with_no_rock_the_plan_is_left_alone() -> void:
	Replay.forced_seed = 5
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.drill_mode = true
	battle.scenario = [{"team": 0, "type": "Spearmen", "x": 500, "y": 300, "count": 40, "facing": [0, 1],
			"formation": Unit.FORMATION_LOOSE}]
	add_child_autofree(battle)
	for _i in range(5):
		await get_tree().physics_frame
	Replay.forced_seed = -1
	var u: Unit = battle._units.get_children().filter(func(c: Node) -> bool: return c is Unit)[0]
	battle.enqueue_file_double([u.uid], 1)
	await get_tree().physics_frame
	for stand: int in [u._explicatio_stand_file, -5]:
		var plan: Dictionary = UnitFormation.explicatio_follow_plan(u._sim_soldier_file, u._sim_soldier_rank,
				u._sim_soldier_role, u._explicatio_lane_split, u._explicatio_stand_file, u.file_pitch_wu(),
				u.rank_pitch_wu())
		var before: PackedVector2Array = plan["offsets"].duplicate()
		plan = LeavesRoom.lay(plan, u, stand, u._explicatio_stand_point)
		assert_eq(plan["offsets"], before, "every offset as dealt, guide file %d" % stand)
		assert_eq(plan["shut"].size(), 0, "every file opens")
