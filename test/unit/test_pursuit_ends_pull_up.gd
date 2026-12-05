extends GutTest
## A rallied rider still pulling up from his flight who rides a runner down stops pulling up once
## the chase's ride holds him at its pace (SoldierPursuitStep.sheds), on any heading and on any
## ground, and not while it is still slowing him toward that pace.

const TICK := 1.0 / 60.0
const MAX_TICKS := 600

var _old_field: PathField = null


func before_each() -> void:
	_old_field = PathField.active
	PathField.active = null


func after_each() -> void:
	PathField.active = _old_field


## A rider running along `heading` at `frac` of his move_speed, pulling up, who sees a runner.
func _rider(heading: Vector2, frac: float) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = 1
	u.is_cavalry = true
	add_child_autofree(u)
	u.facing = Vector2.UP
	u.position = Vector2(2000, 2000)
	u.seed_sim_soldiers()
	u.state = Unit.State.IDLE
	u._sim_body_vel[0] = heading * (u.move_speed * frac)
	u._sim_pulling_up = PackedByteArray([1])
	u._sim_chase_dir = PackedVector2Array([heading])   # he sees a runner ahead on his own run
	return u


## Steps `u`'s rider, pull-up and chase as SoldierBodies.step does, until he stops pulling up;
## returns his speed on that tick, or -1 if he never did. `still` collects, for each earlier
## tick, his speed then.
func _ride_until_done(u: Unit, still: Array[float]) -> float:
	for t in range(MAX_TICKS):
		var moved: Array[PackedVector2Array] = SoldierFreeSteps.step(u, 1, true, true, TICK)
		u._sim_soldier_pos = moved[0]
		u._sim_body_vel = moved[1]
		if not u.pulling_up(0):
			return u._sim_body_vel[0].length()
		still.append(u._sim_body_vel[0].length())
	return -1.0


func test_he_stops_pulling_up_at_the_chase_pace_on_any_heading() -> void:
	for k in range(24):
		var heading: Vector2 = Vector2.RIGHT.rotated(TAU * (k + 0.37) / 24.0)
		var u := _rider(heading, 1.0)   # already at the chase's pace, off every axis
		var still: Array[float] = []
		var done: float = _ride_until_done(u, still)
		assert_almost_eq(done, u.move_speed, 0.01,
				"heading %d: at the chase's pace he has stopped pulling up" % k)


func test_still_above_the_pace_he_keeps_pulling_up_until_the_ride_holds_him_there() -> void:
	var heading: Vector2 = Vector2(0.6, -0.8)
	var u := _rider(heading, GaitLimits.FLEE_SPEED_MULTIPLIER)   # at flee pace, past the chase's cap
	var still: Array[float] = []
	var done: float = _ride_until_done(u, still)
	assert_gt(still.size(), 0, "setup: the chase first sheds his flight over some ticks")
	var shed: float = maxf(u.accel, SoldierBodies.BODY_ACCEL_FLOOR) * TICK
	for speed in still:
		assert_gt(speed, u.move_speed, "while the ride slows him toward its pace he pulls up")
	assert_lte(still[-1], u.move_speed + shed + 0.01, "setup: his last such tick is within a shed")
	assert_almost_eq(done, u.move_speed, 0.01, "he stops pulling up at the pace")


func test_on_slow_ground_he_pulls_up_until_he_is_down_to_its_pace() -> void:
	var field := PathField.new(Rect2(0, 0, 4000, 4000))
	field.set_speed_rect(Rect2(1000, 1000, 2000, 2000), 0.85)
	PathField.active = field
	var heading: Vector2 = Vector2(-0.28, 0.96)
	var u := _rider(heading, 1.0)   # at the open-ground pace, onto soft going
	var slow: float = u.move_speed * field.speed_at(u._sim_soldier_pos[0])
	assert_lt(slow, u.move_speed - 1.0, "setup: the ground slows the chase's pace")
	assert_gt(slow, u.jog_speed, "setup: to above a jog, below which any man stops pulling up")
	var still: Array[float] = []
	var done: float = _ride_until_done(u, still)
	assert_gt(still.size(), 0, "setup: the chase first brakes him toward the slower pace")
	for speed in still:
		assert_gt(speed, slow, "while braking toward the ground's pace he still pulls up")
	assert_almost_eq(done, slow, 0.01, "he stops pulling up once down to the ground's pace")
