extends GutTest
## A rider on his way back from a chase canters to his place, facing the way he rides, and turns to
## the troop's front as he comes in; his comrades in the ranks, and a rider still after a runner, keep
## their own paces (SoldierRideHome).


const COUNT := 12
const DT := 1.0 / 60.0
const CANTER := 80.0   # wu/s: between a bare unit's jog (67.5) and its top pace (90)


func _troop(canter: float) -> Unit:
	var u := Unit.new()
	add_child_autofree(u)
	u.is_cavalry = true
	u.max_soldiers = COUNT
	u.soldiers = COUNT
	u.canter_speed = canter
	u.position = Vector2(500.0, 900.0)
	u.facing = Vector2.UP
	SoldierBodies.seed(u)
	return u


## The fastest rider `i` of `u` goes over `ticks` steps on his way in from `off` beyond his place.
func _fastest(u: Unit, i: int, off: Vector2, ticks: int) -> float:
	u._sim_soldier_pos[i] = u.soldier_world_slots(COUNT)[i] + off
	var most: float = 0.0
	for _t in range(ticks):
		var at: Vector2 = u._sim_soldier_pos[i]
		SoldierBodies.step(u, DT)
		most = maxf(most, u._sim_soldier_pos[i].distance_to(at) / DT)
	return most


func _riding_back(u: Unit, i: int) -> void:
	u._sim_riding_back = PackedByteArray()
	u._sim_riding_back.resize(COUNT)
	u._sim_riding_back[i] = 1


func test_a_rider_back_from_a_chase_canters_in() -> void:
	var u: Unit = _troop(CANTER)
	_riding_back(u, 0)
	# From behind the troop: he faces the way he rides, as the front of the troop does.
	assert_almost_eq(_fastest(u, 0, Vector2(0.0, 500.0), 240), CANTER, 1.0)


func test_a_rider_off_his_place_for_any_other_reason_trots_in() -> void:
	var u: Unit = _troop(CANTER)
	assert_lt(_fastest(u, 0, Vector2(0.0, 500.0), 240), u.jog_speed + 1.0)


func test_a_comrade_of_a_rider_riding_back_keeps_the_trot() -> void:
	var u: Unit = _troop(CANTER)
	_riding_back(u, 1)
	assert_eq(SoldierRideHome.pace(u, 0), u.jog_speed)
	assert_eq(SoldierRideHome.pace(u, 1), CANTER)


func test_a_rider_after_a_runner_again_is_not_riding_back() -> void:
	var u: Unit = _troop(CANTER)
	_riding_back(u, 0)
	u._sim_chase_dir = PackedVector2Array()
	u._sim_chase_dir.resize(COUNT)
	u._sim_chase_dir[0] = Vector2.UP
	assert_eq(SoldierRideHome.pace(u, 0), u.jog_speed)


func test_a_type_with_no_canter_keeps_its_jog() -> void:
	var u: Unit = _troop(0.0)
	_riding_back(u, 0)
	assert_eq(SoldierRideHome.pace(u, 0), u.jog_speed)


func test_he_pulls_up_onto_his_place_without_riding_through_it() -> void:
	var u: Unit = _troop(CANTER)
	_riding_back(u, 0)
	var past: float = 0.0
	u._sim_soldier_pos[0] = u.soldier_world_slots(COUNT)[0] + Vector2(-500.0, 0.0)
	for _t in range(600):
		SoldierBodies.step(u, DT)
		past = maxf(past, u._sim_soldier_pos[0].x - u.soldier_world_slots(COUNT)[0].x)
	assert_lt(past, 1.0, "he slows in time")
	assert_lt(u._sim_soldier_pos[0].distance_to(u.soldier_world_slots(COUNT)[0]), 1.0, "and is in")


func test_he_faces_the_way_he_rides_and_the_troop_s_front_once_in() -> void:
	var u: Unit = _troop(CANTER)
	_riding_back(u, 0)
	# Out to the troop's right and in front of it, so home lies behind his left shoulder.
	u._sim_soldier_pos[0] = u.soldier_world_slots(COUNT)[0] + Vector2(400.0, -400.0)
	for _t in range(240):
		SoldierBodies.step(u, DT)
	var way: Vector2 = u._sim_body_vel[0].normalized()
	assert_gt(u._sim_body_vel[0].length(), u.jog_speed, "he is cantering")
	assert_gt(u._sim_soldier_facing[0].dot(way), 0.99, "facing the way he rides")
	assert_gt(u._sim_soldier_facing[1].dot(u.facing), 0.999, "a comrade in the ranks faces the front")
	for _t in range(900):
		SoldierBodies.step(u, DT)
	assert_lt(u._sim_soldier_pos[0].distance_to(u.soldier_world_slots(COUNT)[0]), 1.0, "he is in")
	assert_gt(u._sim_soldier_facing[0].dot(u.facing), 0.999, "and faces the front")


func test_he_turns_his_horse_no_faster_than_the_turn_rate() -> void:
	var now := Vector2.UP
	var next: Vector2 = SoldierRideHome.heading(now, Vector2(0.0, 80.0), 500.0, Vector2.UP, 60.0, DT, 2.0)
	assert_almost_eq(absf(now.angle_to(next)), 2.0 * DT, 0.0001)


func test_near_his_place_he_turns_to_the_front() -> void:
	var next: Vector2 = SoldierRideHome.heading(Vector2.RIGHT, Vector2(80.0, 0.0), 50.0, Vector2.UP,
			60.0, 10.0)
	assert_almost_eq(next.x, 0.0, 0.0001)
	assert_almost_eq(next.y, -1.0, 0.0001)


func test_halted_on_his_way_he_keeps_his_facing() -> void:
	assert_eq(SoldierRideHome.heading(Vector2.RIGHT, Vector2.ZERO, 500.0, Vector2.UP, 60.0, DT),
			Vector2.RIGHT)


func test_he_tires_at_his_own_pace_on_the_way_home() -> void:
	var u: Unit = _troop(CANTER)
	_riding_back(u, 0)
	u._sim_soldier_pos[0] = u.soldier_world_slots(COUNT)[0] + Vector2(0.0, 900.0)
	for _t in range(240):
		SoldierBodies.step(u, DT)
	assert_lt(u._sim_soldier_stamina[0], u._sim_soldier_stamina[1], "his comrades rested meanwhile")


func test_he_rides_straight_for_his_place_not_round_by_the_rear() -> void:
	var u: Unit = _troop(CANTER)
	_riding_back(u, 0)
	# Behind the troop and out to its right, across both its files and its ranks.
	u._sim_soldier_pos[0] = u.soldier_world_slots(COUNT)[0] + Vector2(300.0, 500.0)
	for _t in range(120):
		SoldierBodies.step(u, DT)
	var home: Vector2 = u.soldier_world_slots(COUNT)[0] - u._sim_soldier_pos[0]
	assert_gt(u._sim_body_vel[0].normalized().dot(home.normalized()), 0.999)
