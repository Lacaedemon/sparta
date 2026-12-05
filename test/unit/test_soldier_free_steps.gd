extends GutTest
## SoldierFreeSteps and the step around it: a rallied man still pulling up and a rider riding a
## runner down are each stepped once a tick, from where the unit's men stood when the step began,
## and the terrain backstop covers them as it does every man.

const TICK := 1.0 / 60.0
const HILL := Rect2(1150, 380, 250, 200)

var _old_field: PathField = null


func before_each() -> void:
	_old_field = PathField.active
	PathField.active = null


func after_each() -> void:
	PathField.active = _old_field


func _riders(count: int, at: Vector2) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = count
	u.is_cavalry = true
	add_child_autofree(u)
	u.facing = Vector2.UP
	u.position = at
	u.seed_sim_soldiers()
	u.state = Unit.State.IDLE
	return u


func test_a_rider_both_pulling_up_and_chasing_is_stepped_once_by_the_chase() -> void:
	var u := _riders(2, Vector2(500, 500))
	u._sim_body_vel[0] = Vector2(0, -200)   # still at the gallop from his flight
	u._sim_pulling_up = PackedByteArray([1, 0])
	u._sim_chase_dir = PackedVector2Array([Vector2.UP, Vector2.ZERO])   # and he sees a runner
	var at: Vector2 = u._sim_soldier_pos[0]
	SoldierBodies.pull_up(u, 2, 400.0, TICK)
	assert_eq(u._sim_soldier_pos[0], at, "pull_up passes over a rider the chase steps")
	assert_gt(200.0, u.move_speed, "setup: faster than the chase's pace, he still sheds his flight")
	assert_true(u.pulling_up(0), "and he still counts as pulling up")
	u._sim_body_vel[0] = Vector2(0, -u.move_speed)   # the chase has brought him to its pace
	assert_gt(u.move_speed, u.jog_speed, "setup: still faster than a jog")
	SoldierBodies.pull_up(u, 2, 400.0, TICK)
	assert_false(u.shedding_flight(), "at the chase's pace he has stopped pulling up: it sets his gait")


func test_a_rider_who_barely_moves_this_tick_keeps_his_own_facing() -> void:
	var u := _riders(2, Vector2(500, 500))
	u.accel = 0.0   # he gathers pace at the bodies' floor: no more than a rest speed this tick
	var tick_was: int = SoldierFlight.tick
	SoldierFlight.tick = 1   # not his tick to look round, so he keeps riding his runner down
	u._sim_chase_dir = PackedVector2Array([Vector2.DOWN, Vector2.ZERO])
	u._sim_body_vel[0] = Vector2.ZERO
	u._sim_soldier_facing[0] = Vector2.RIGHT   # his own, across the unit's heading (UP)
	SoldierBodies.step(u, TICK)
	SoldierFlight.tick = tick_was
	assert_true(SoldierPursuitStep.chasing(u, 0), "setup: he still rides his runner down")
	assert_true(u._sim_body_vel[0].length() <= SoldierBodies.REST_SPEED, "setup: barely moving")
	assert_almost_eq(u._sim_soldier_facing[0], Vector2.RIGHT, Vector2(0.0001, 0.0001),
		"he keeps his own facing until his step turns it, not the unit's heading")


func test_each_free_man_steps_from_where_the_others_stood_and_the_unit_is_left_as_it_was() -> void:
	var u := _riders(2, Vector2(500, 500))
	u._sim_soldier_pos[0] = Vector2(500, 500)
	u._sim_soldier_pos[1] = Vector2(500, 492)   # just ahead of rider 0, closing on him
	u._sim_body_vel[0] = Vector2(0, -150)
	u._sim_body_vel[1] = Vector2(0, 300)   # well over a jog: he pulls up this tick
	u._sim_chase_dir = PackedVector2Array([Vector2.UP, Vector2.ZERO])
	u._sim_pulling_up = PackedByteArray([0, 1])
	var start_pos: PackedVector2Array = u._sim_soldier_pos.duplicate()
	var start_vel: PackedVector2Array = u._sim_body_vel.duplicate()
	var both: Array[PackedVector2Array] = SoldierFreeSteps.step(u, 2, true, true, TICK)
	assert_eq(u._sim_soldier_pos, start_pos, "the unit's men stand where they stood")
	assert_eq(u._sim_body_vel, start_vel, "at the speeds they had")
	var chase_only: Array[PackedVector2Array] = SoldierFreeSteps.step(u, 2, false, true, TICK)
	assert_eq(both[0][0], chase_only[0][0],
			"the rider's step does not see the other man's pull-up of the same tick")
	assert_ne(both[0][1], start_pos[1], "setup: the other man did pull up")


func test_a_man_pulling_up_into_rock_is_put_back_on_its_edge() -> void:
	var field := PathField.new(Rect2(0, 0, 4000, 4000))
	field.block_rect(HILL)
	PathField.active = field
	var u: Unit = Unit.new()
	u.max_soldiers = 4
	add_child_autofree(u)
	u.facing = Vector2.UP
	u.position = Vector2(1000, 480)
	u.seed_sim_soldiers()
	u.state = Unit.State.IDLE
	u._sim_soldier_pos[0] = Vector2(1149, 480)   # a hand off the hill's west face
	u._sim_body_vel[0] = Vector2(300, 0)   # running at it, pulling up from his flight
	u._sim_pulling_up = PackedByteArray([1, 0, 0, 0])
	SoldierBodies.step(u, TICK)
	assert_lte(u._sim_soldier_pos[0].x, HILL.position.x - u.soldier_body_radius() + 0.001,
			"the backstop puts him back on the edge of the rock's margin, as any man")
