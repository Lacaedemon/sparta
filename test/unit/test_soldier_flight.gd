extends GutTest
## SoldierFlight and SoldierFlightStep: where one routed man runs and how he moves, on bare units
## outside a battle. The live battle stagings are in test_close_tier_rout_speed.gd.

const TICK := 1.0 / 60.0


func after_each() -> void:
	SoldierFlight.perceive_threats = true


func _unit(team: int, at: Vector2, count: int = 24) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = count
	u.team = team
	add_child_autofree(u)
	u.position = at
	u.facing = Vector2.UP if team == 0 else Vector2.DOWN
	u.frontage_override = 6
	u.seed_sim_soldiers()
	return u


func test_the_edge_refuge_is_each_side_s_own_rear_edge() -> void:
	var a := _unit(0, Vector2(500, 500))
	var b := _unit(1, Vector2(500, 900))
	assert_eq(SoldierFlight.refuge_direction(a, a.position), Vector2.UP, "team 0's camp lies north")
	assert_eq(SoldierFlight.refuge_direction(b, b.position), Vector2.DOWN,
			"team 1's camp lies south")


func test_the_lines_refuge_is_the_nearest_friendly_unit_toward_his_camp() -> void:
	var a := _unit(0, Vector2(500, 500))
	a.rout_refuge = SoldierFlight.Refuge.LINES
	assert_eq(SoldierFlight.refuge_direction(a, a.position), Vector2.UP,
			"with no friend in play it falls back on the rear edge")
	var near := _unit(0, Vector2(800, 200))
	_unit(0, Vector2(500, 0))   # farther away, straight toward his camp
	_unit(1, Vector2(600, 400))    # nearer, but an enemy
	var d: Vector2 = SoldierFlight.refuge_direction(a, a.position)
	assert_almost_eq(d, Vector2(300, -300).normalized(), Vector2(0.0001, 0.0001),
			"he runs for the nearest friend, north-east")
	near.state = Unit.State.DEAD
	assert_almost_eq(SoldierFlight.refuge_direction(a, a.position), Vector2.UP,
			Vector2(0.0001, 0.0001), "a dead friend is no refuge; the next nearest lies north")


func test_a_man_past_his_friends_runs_on_for_his_camp() -> void:
	var a := _unit(0, Vector2(500, 500))
	a.rout_refuge = SoldierFlight.Refuge.LINES
	_unit(0, Vector2(500, 560))   # the friend he has just run past, behind him
	_unit(0, Vector2(900, 500))   # one level with him, no nearer his camp
	assert_eq(SoldierFlight.refuge_direction(a, a.position), Vector2.UP,
			"no friend lies between him and his camp: he runs on for it, not back")


func test_mid_step_the_lines_refuge_is_where_the_friend_stood_when_the_step_began() -> void:
	var a := _unit(0, Vector2(500, 500))
	a.rout_refuge = SoldierFlight.Refuge.LINES
	var friend := _unit(0, Vector2(800, 200))
	BodyStep.begin([a, friend])
	friend.position = Vector2(200, 200)   # the friend's own step moved it earlier this tick
	var d: Vector2 = SoldierFlight.refuge_direction(a, a.position)
	BodyStep.end()
	assert_almost_eq(d, Vector2(300, -300).normalized(), Vector2(0.0001, 0.0001),
			"he runs for where his friend stood when the step began, whichever unit stepped first")


func test_mid_step_a_man_perceives_a_foe_whose_position_moved_earlier_in_the_step() -> void:
	var a := _unit(0, Vector2(500, 500), 1)
	var f := _unit(1, Vector2(500, 460), 1)
	a._sim_soldier_pos[0] = Vector2(500, 500)
	f._sim_soldier_pos[0] = Vector2(500, 460)
	var frame: int = Engine.get_physics_frames() + 2000
	SoldierFlight.prepare(frame, [a, f], [], null)
	BodyStep.begin([a, f])
	f.position += Vector2(5000, 0)   # the foe's own step moved its position, not its man
	var seen: Dictionary = SoldierFlight.perceived(a, 0, frame)
	BodyStep.end()
	assert_eq(seen["nearest_unit"], f,
			"the cull reads the foe where it stood when the step began, so his man is seen")


func test_with_perception_off_a_man_runs_for_his_refuge() -> void:
	var a := _unit(0, Vector2(500, 500))
	SoldierFlight.perceive_threats = false
	assert_eq(SoldierFlight.perceived(a, 0, Engine.get_physics_frames())["threat"], Vector2.ZERO,
			"no threat")
	assert_eq(SoldierFlightWay.choose(a, 0, Vector2.ZERO), Vector2.UP,
			"his own direction is his refuge")


func test_a_man_runs_away_from_a_crowd_of_foes_on_his_refuge_side() -> void:
	var a := _unit(0, Vector2(500, 500), 6)
	var foes := _unit(1, Vector2(500, 440), 60)
	var frame: int = Engine.get_physics_frames() + 1000
	SoldierFlight.prepare(frame, [a, foes], [], null)
	var t: Vector2 = SoldierFlight.perceived(a, 0, frame)["threat"]
	assert_lt(t.y, -1.0, "he perceives the crowd to his north, weighing more than his refuge")
	assert_gt(SoldierFlightWay.choose(a, 0, t).dot(-t.normalized()), 0.7,
			"so he runs away from it, round it toward his refuge, never into it")
	assert_eq(SoldierFlight.perceived(a, 0, frame + 1)["threat"], Vector2.ZERO,
			"a frame nothing prepared perceives nothing")


func test_a_man_who_perceives_nothing_he_can_flee_from_runs_for_his_refuge() -> void:
	var a := _unit(0, Vector2(500, 500))
	a.rout_refuge_weight = 0.0
	SoldierFlight.perceive_threats = false
	assert_eq(SoldierFlightWay.choose(a, 0, Vector2.ZERO), Vector2.UP,
			"a zero pull and no threat still leave him his refuge's direction")


## Man 1 of a two-man unit runs north; man 0 stands `ahead` wu north of him running east.
func _pair_with_mate(ahead: float, follow: int) -> Unit:
	var u := _unit(0, Vector2(500, 500), 2)
	u.rout_follow = follow
	u._sim_soldier_pos[1] = Vector2(500, 500)
	u._sim_soldier_pos[0] = Vector2(500, 500 - ahead)
	u._sim_body_vel[0] = Vector2(80, 0)
	return u


func test_a_man_takes_part_of_his_line_from_a_comrade_ahead() -> void:
	var u := _pair_with_mate(100.0, SoldierFlight.Follow.HERD)
	var pitch: float = 50.0
	var d: Vector2 = SoldierComrades.line(u, 1, Vector2.UP, PackedInt32Array([0]), pitch)
	var want: Vector2 = (Vector2.UP * (1.0 - u.rout_herding)
			+ Vector2.RIGHT * u.rout_herding).normalized()
	assert_almost_eq(d.x, want.x, 0.0001,
			"a full pitch ahead, he mixes in rout_herding of the comrade's run")
	assert_almost_eq(d.y, want.y, 0.0001, "both components")
	var half := _pair_with_mate(25.0, SoldierFlight.Follow.HERD)
	var dh: Vector2 = SoldierComrades.line(half, 1, Vector2.UP, PackedInt32Array([0]), pitch)
	assert_gt(dh.x, 0.0, "half a pitch ahead, still some")
	assert_lt(dh.x, d.x, "but less")


func test_he_goes_with_the_mean_run_of_the_comrades_he_sees_ahead() -> void:
	var u := _unit(0, Vector2(500, 500), 3)
	u.rout_follow = SoldierFlight.Follow.HERD
	u._sim_soldier_pos[2] = Vector2(500, 500)
	u._sim_soldier_pos[0] = Vector2(460, 400)   # a pitch and more ahead, to his left
	u._sim_soldier_pos[1] = Vector2(540, 400)   # and to his right
	u._sim_body_vel[0] = Vector2(80, -80)   # north-east
	u._sim_body_vel[1] = Vector2(0, -80)    # north
	var d: Vector2 = SoldierComrades.line(u, 2, Vector2.UP, PackedInt32Array([0, 1]), 50.0)
	var mean: Vector2 = (Vector2(1, -1).normalized() + Vector2.UP) / 2.0
	var want: Vector2 = (Vector2.UP * (1.0 - u.rout_herding) + mean * u.rout_herding).normalized()
	assert_almost_eq(d, want, Vector2(0.0001, 0.0001), "toward their mean run")
	u._sim_body_vel[0] = Vector2(80, 0)   # east
	u._sim_body_vel[1] = Vector2(-80, 0)   # west: split round both sides
	assert_almost_eq(SoldierComrades.line(u, 2, Vector2.UP, PackedInt32Array([0, 1]), 50.0),
			Vector2.UP, Vector2(0.0001, 0.0001), "comrades split both ways pull him into neither")


func test_no_line_from_no_comrade_a_still_one_or_the_alone_reading() -> void:
	var u := _pair_with_mate(100.0, SoldierFlight.Follow.HERD)
	assert_eq(SoldierComrades.line(u, 1, Vector2.UP, PackedInt32Array(), 50.0), Vector2.UP,
			"no comrade")
	assert_eq(SoldierComrades.line(u, 1, Vector2.UP, PackedInt32Array([0]), 0.0), Vector2.UP,
			"no pitch")
	var alone := _pair_with_mate(100.0, SoldierFlight.Follow.ALONE)
	assert_eq(SoldierComrades.line(alone, 1, Vector2.UP, PackedInt32Array([0]), 50.0), Vector2.UP,
			"ALONE")
	u._sim_body_vel[0] = Vector2.ZERO
	assert_eq(SoldierComrades.line(u, 1, Vector2.UP, PackedInt32Array([0]), 50.0), Vector2.UP,
			"a comrade standing still")


func test_the_column_reading_heads_for_the_place_behind_the_nearest_comrade() -> void:
	var u := _unit(0, Vector2(500, 500), 3)
	u.rout_follow = SoldierFlight.Follow.COLUMN
	u._sim_soldier_pos[1] = Vector2(500, 500)
	u._sim_soldier_pos[0] = Vector2(560, 400)   # the nearer, a pitch north and 60 wu east
	u._sim_body_vel[0] = Vector2(0, -80)
	u._sim_soldier_pos[2] = Vector2(300, 200)   # a farther one
	u._sim_body_vel[2] = Vector2(-80, 0)
	var d: Vector2 = SoldierComrades.line(u, 1, Vector2.UP, PackedInt32Array([0, 2]), 50.0)
	var to_place: Vector2 = (Vector2(560, 450) - Vector2(500, 500)).normalized()
	var want: Vector2 = (Vector2.UP * (1.0 - u.rout_herding) + to_place * u.rout_herding).normalized()
	assert_almost_eq(d, want, Vector2(0.0001, 0.0001), "toward his place behind the nearest")


func test_the_column_reading_follows_the_nearest_comrade_when_the_runs_cancel() -> void:
	var u := _unit(0, Vector2(500, 500), 3)
	u.rout_follow = SoldierFlight.Follow.COLUMN
	u._sim_soldier_pos[2] = Vector2(500, 500)
	u._sim_soldier_pos[0] = Vector2(500, 440)   # the nearer, running east
	u._sim_body_vel[0] = Vector2(80, 0)
	u._sim_soldier_pos[1] = Vector2(540, 440)   # level with him, running west: the runs cancel
	u._sim_body_vel[1] = Vector2(-80, 0)
	var d: Vector2 = SoldierComrades.line(u, 2, Vector2.UP, PackedInt32Array([0, 1]), 50.0)
	var to_place: Vector2 = (Vector2(450, 440) - Vector2(500, 500)).normalized()
	var want: Vector2 = (Vector2.UP * (1.0 - u.rout_herding) + to_place * u.rout_herding).normalized()
	assert_almost_eq(d, want, Vector2(0.0001, 0.0001),
			"toward his place behind the nearest, whichever way the others run")


func test_a_routed_man_builds_his_run_at_his_own_acceleration_and_faces_it() -> void:
	var u := _unit(0, Vector2(500, 500), 12)
	u._rout()
	SoldierFlight.perceive_threats = false
	var accel: float = maxf(u.accel, SoldierBodies.BODY_ACCEL_FLOOR)
	SoldierFlightStep.step(u, u._sim_soldier_pos.size(), {}, TICK)
	for i in range(u._sim_soldier_pos.size()):
		assert_almost_eq(u._sim_body_vel[i].length(), accel * TICK, 0.001,
				"man %d took one tick of his own acceleration" % i)
		assert_almost_eq(u.soldier_facing(i).y, -1.0, 0.0001, "and faces his run, north")
	for _t in range(2000):
		SoldierFlightStep.step(u, u._sim_soldier_pos.size(), {}, TICK)
	assert_almost_eq(u._sim_body_vel[0].length(), u.flee_speed(), 0.01,
			"he tops out at his flee pace")


func test_his_comrades_are_the_men_of_his_unit_he_sees_ahead() -> void:
	var u := _unit(0, Vector2(500, 500), 12)
	var at: Vector2 = u._sim_soldier_pos[0]
	u._sim_soldier_pos[6] = at + Vector2(0, -40)   # ahead, in his file
	u._sim_soldier_pos[3] = at + Vector2(80, -60)   # ahead, in another file
	var frame: int = -1   # nothing prepared: within his sight is seen
	var c: PackedInt32Array = SoldierComrades.ahead(u, 0, Vector2.UP, frame)
	assert_true(c.has(6) and c.has(3), "comrades ahead of him, in his file or not")
	assert_false(c.has(0), "not himself")
	for j in c:
		assert_gt((u._sim_soldier_pos[j] - at).dot(Vector2.UP), 0.0, "every one ahead")


func test_he_goes_only_with_comrades_he_can_see() -> void:
	var u := _unit(0, Vector2(500, 500), 2)
	var at: Vector2 = u._sim_soldier_pos[0]
	u._sim_soldier_pos[1] = at + Vector2(0, -40)
	var frame: int = Engine.get_physics_frames()
	SoldierFlight.prepare(frame, [u], [], null)
	assert_eq(SoldierComrades.ahead(u, 0, Vector2.UP, frame), PackedInt32Array([1]),
			"in sight, he goes with him")
	var wall := {"rect": Rect2(at + Vector2(-50, -25), Vector2(100, 10)), "kind": "block",
		"sight": "block"}
	SoldierFlight.prepare(frame, [u], [wall], null)
	assert_eq(SoldierComrades.ahead(u, 0, Vector2.UP, frame), PackedInt32Array(),
			"rock between them hides him")
	SoldierFlight.prepare(frame, [u], [], null)
	u._sim_soldier_pos[1] = at + Vector2(0, -(u.rout_herd_radius + 1.0))
	assert_eq(SoldierComrades.ahead(u, 0, Vector2.UP, frame), PackedInt32Array(),
			"nor a comrade in sight but past the herding radius R_i")


func test_a_routed_man_looks_round_once_a_reaction_time_on_a_tick_of_his_own() -> void:
	var u := _unit(0, Vector2(500, 500), 12)
	u._rout()
	SoldierFlight.perceive_threats = false
	var period: int = u.rout_reaction_ticks()
	assert_eq(period, roundi(Unit.ROUT_REACTION_TIME * Engine.physics_ticks_per_second),
			"his reaction time at the physics rate")
	u._sim_flight_dir.resize(12)
	u._sim_flight_dir.fill(Vector2.RIGHT)   # each man still runs the way he last chose
	SoldierFlight.tick = 7   # the battle tick the bodies step on
	SoldierFlightStep.step(u, 12, {}, TICK)
	var looked: int = 0
	for i in range(12):
		if (7 + i) % period == 0:
			looked += 1
			assert_eq(u._sim_flight_dir[i], Vector2.UP, "man %d looked round: his refuge" % i)
		else:
			assert_eq(u._sim_flight_dir[i], Vector2.RIGHT, "man %d keeps his last choice" % i)
	assert_eq(looked, ceili(12.0 / period) if 12 % period != 0 else 12 / period,
			"the men look round on ticks of their own, spread across the period")


## A broken man running for his camp who falls at full speed, stepped for `ticks`: how far he went.
func _fallen_goes(u: Unit, ticks: int) -> float:
	SoldierFlight.perceive_threats = false
	for i in range(u._sim_soldier_pos.size()):
		u._sim_body_vel[i] = Vector2.UP * u.flee_speed()
	u._sim_prone[0] = SoldierCombat.PRONE_RISE_TIME
	var from: Vector2 = u._sim_soldier_pos[0]
	for _t in range(ticks):
		SoldierFlightStep.step(u, u._sim_soldier_pos.size(), {}, TICK)
	return from.distance_to(u._sim_soldier_pos[0])


func test_a_man_who_falls_as_he_runs_slides_to_a_stop_and_lies_there() -> void:
	var a := _unit(0, Vector2(500, 500))
	a._rout()
	var beside: Vector2 = a._sim_soldier_pos[1]
	var went: float = _fallen_goes(a, 60)
	assert_eq(a._sim_body_vel[0], Vector2.ZERO, "he lies still")
	var top: float = a.flee_speed()
	assert_almost_eq(went, top * top / (2.0 * FallenMan.SLIDE_FRICTION * FallenMan.GRAVITY), 1.0,
			"having slid as far as the ground let him")
	assert_gt(beside.distance_to(a._sim_soldier_pos[1]), went * 1.5, "a man on his feet runs on")
	a._sim_prone[0] = 0.0
	SoldierFlightStep.step(a, a._sim_soldier_pos.size(), {}, TICK)
	assert_gt(a._sim_body_vel[0].length(), 0.0, "once up he sets off again")
	assert_lt(a._sim_body_vel[0].length(), top * 0.5, "from a stand")


func test_a_man_slides_farther_on_smoother_ground() -> void:
	var a := _unit(0, Vector2(500, 500))
	a._rout()
	a.slide_friction = FallenMan.SLIDE_FRICTION * 0.5
	var b := _unit(0, Vector2(1500, 500))
	b._rout()
	assert_almost_eq(_fallen_goes(a, 200), 2.0 * _fallen_goes(b, 200), 3.0,
			"half the friction, twice as far")
