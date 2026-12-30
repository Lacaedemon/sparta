extends GutTest
## A block that turns far off its front to run in on a foe close by keeps its men with it: it goes no
## faster than the man on the outer end can while the ranks come round (TurnOnTheRun).

const START := Vector2(520.0, 640.0)
const FOE_AT := Vector2(798.0, 606.0)   # close by, 83 degrees round from the front
const RUN_TICKS: int = 420


func after_each() -> void:
	Replay.forced_seed = -1


func _turning(rate: float) -> Unit:
	var u := Unit.new()
	u.max_soldiers = 60
	add_child_autofree(u)
	u.set_physics_process(false)
	u.seed_sim_soldiers()
	u._grid_lag_rate = rate
	return u


func test_a_block_with_square_ranks_goes_at_its_own_pace() -> void:
	var u: Unit = _turning(0.0)
	assert_eq(TurnOnTheRun.pace(u, u.move_speed), u.move_speed)


func test_the_outer_man_has_the_rest_of_his_best_pace_to_keep_up_with() -> void:
	var u: Unit = _turning(0.0)
	var arm: float = u._formation_local_half_extents().length()
	var spare: float = (u.walk_speed + u.move_speed) * 0.5
	for way in [1.0, -1.0]:
		u._grid_lag_rate = way * (u.move_speed - spare) / arm
		assert_almost_eq(TurnOnTheRun.pace(u, u.move_speed), spare, 0.001)
		assert_eq(TurnOnTheRun.pace(u, u.walk_speed), u.walk_speed, "a walk leaves him enough already")
	var wide := Vector2(arm * 0.25, 0.0)   # a caller that has the block's extents hands them over
	u._grid_lag_rate = (u.move_speed - spare) / arm
	assert_almost_eq(TurnOnTheRun.pace(u, u.move_speed, wide),
			u.move_speed - (u.move_speed - spare) * 0.25, 0.001)


func test_a_block_never_goes_below_a_walk_for_it() -> void:
	var u: Unit = _turning(100.0)
	assert_eq(TurnOnTheRun.pace(u, u.move_speed), u.walk_speed)


## The pace is held on the way to a foe only: any other march is as it was.
func test_a_march_to_a_place_is_not_held() -> void:
	var u: Unit = _turning(100.0)
	var near: Vector2 = u.position + Vector2(0, 50)
	var foe: Unit = _turning(0.0)
	foe.position = near
	u.facing = Vector2(0, 1)
	u._current_speed = u.move_speed
	u._move_to(near, 1.0 / 60.0, false, true)
	var to_a_place: float = u.current_speed
	u.position = near - Vector2(0, 50)
	u._current_speed = u.move_speed
	u._move_to(near, 1.0 / 60.0, false, true, false, Vector2.INF, false, foe)
	assert_lt(u.current_speed, to_a_place, "closing on a foe, it slows for its outer man")
	assert_almost_eq(to_a_place, u.move_speed, 0.001)


func test_foot_sent_at_a_foe_on_their_flank_square_up_and_then_run_in() -> void:
	Replay.forced_seed = 23981
	var battle = load("res://scenes/Battle.tscn").instantiate()
	battle.all_teams_control = true
	battle.scenario = [
		{"team": 0, "type": "Infantry", "x": START.x, "y": START.y, "count": 60, "facing": [0, -1]},
		{"team": 1, "type": "Archers", "x": FOE_AT.x, "y": FOE_AT.y, "count": 40, "facing": [-1, 0]},
	]
	add_child_autofree(battle)
	battle.terrain = []
	await get_tree().physics_frame
	var u: Unit = battle._unit_by_uid(0)
	battle.enqueue_order([0], FOE_AT, 1)
	var turned: float = 0.0
	var outer: float = 0.0   # the most the turn and the block's own pace ask of the outer man
	var fastest: float = 0.0
	for _i in RUN_TICKS:
		await get_tree().physics_frame
		if u._in_enemy_contact:
			break
		turned = maxf(turned, absf(u._grid_lag_rate))
		fastest = maxf(fastest, u.current_speed)
		if u._grid_lag_rate != 0.0:
			outer = maxf(outer, u.current_speed
					+ absf(u._grid_lag_rate) * u._formation_local_half_extents().length())
	assert_true(u._in_enemy_contact, "it comes to grips")
	assert_gt(turned, 0.0, "it turned its ranks on the way")
	assert_lt(outer, u.move_speed * 1.15, "and asked no more of the outer man than he has, but for the slowing down")
	assert_gt(fastest, u.move_speed * 0.8, "then it ran in")
