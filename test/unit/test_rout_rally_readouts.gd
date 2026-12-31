extends GutTest
## The routed and rallied unit's per-man rules and readouts, on bare units outside a battle:
## the escape once every man has left the field (Unit._fled_clear), the far tier's aggregate
## flight (Unit._far_flight), the stamina a routed man is billed at his own pace
## (Unit.man_stamina_flow_per_s), the pull-up of each rallied man still running
## (SoldierBodies.pull_up), the state dump's readout of it (Unit.shedding_flight), and the
## rally's deal from where the men stand in each layout (Unit.deal_slots_where_men_stand).

const TICK := 1.0 / 60.0


func _unit(count: int = 24) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = count
	add_child_autofree(u)
	u.position = Vector2(500, 500)
	u.facing = Vector2.UP
	u.frontage_override = 6
	u.seed_sim_soldiers()
	return u


func test_a_router_has_fled_clear_only_once_every_man_has_left_the_field() -> void:
	var u := _unit(4)
	u.retreat_bounds = Rect2(0, 0, 1000, 1000)
	assert_false(u._fled_clear(), "men on the field")
	for i in range(4):
		u._sim_soldier_pos[i] = Vector2(500, -10.0 - i)
	assert_true(u._fled_clear(), "every man past the edge")
	u._sim_soldier_pos[2] = Vector2(500, 5)
	assert_false(u._fled_clear(), "one man still on the field keeps the unit in play")
	u._sim_soldier_pos = PackedVector2Array()
	u.position = Vector2(500, -20)
	assert_true(u._fled_clear(), "a unit with no men reads its position")


func test_a_far_tier_router_runs_toward_its_refuge_and_escapes_past_the_edge() -> void:
	var u := _unit(4)
	u.tier = FormationTier.FAR
	u.retreat_bounds = Rect2(0, 0, 1000, 1000)
	u._far_flee_pace = u.flee_speed()
	assert_true(u._far_flight(TICK), "a step inside the field")
	assert_almost_eq(u.position.y, 500.0 - u.flee_speed() * TICK, 0.0001, "north at flee pace")
	u.position = Vector2(500, 0.5)
	u._rout()
	u._far_flee_pace = u.flee_speed()
	assert_false(u._far_flight(TICK), "a step past the edge escapes")
	assert_eq(u.state, Unit.State.DEAD, "and the unit leaves play")


func test_a_routed_man_is_billed_stamina_at_his_own_pace() -> void:
	var u := _unit(2)
	u._sim_body_vel[0] = Vector2.ZERO
	u._sim_body_vel[1] = Vector2(0, -u.move_speed)
	assert_eq(u.man_stamina_flow_per_s(0), StaminaFlow.flow_per_s(StaminaFlow.BAND_REST,
			u.stamina_rest_regen_per_s, u.stamina_walk_regen_per_s, u.stamina_jog_drain_per_s,
			u.stamina_sprint_drain_per_s), "a man standing still rests")
	assert_eq(u.man_stamina_flow_per_s(1), StaminaFlow.flow_per_s(Unit.GAIT_SPRINT,
			u.stamina_rest_regen_per_s, u.stamina_walk_regen_per_s, u.stamina_jog_drain_per_s,
			u.stamina_sprint_drain_per_s), "a man at a sprint pays a sprint")
	assert_eq(u.man_stamina_flow_per_s(7), u.man_stamina_flow_per_s(0), "no body reads as resting")


func test_a_rally_lays_the_grid_at_once_and_each_man_pulls_up_on_his_own() -> void:
	var u := _unit(2)
	u._rout()
	u._formation_angle = 0.5
	u._rally()
	assert_eq(u._formation_angle, 0.0, "the grid is laid at once, square to the men's heading")
	assert_eq(u._last_redeal_tick, Engine.get_physics_frames(), "stamped as a re-deal for the dump")
	assert_true(u.pulling_up(0) and u.pulling_up(1), "every man starts pulling up from his run")
	assert_true(u.shedding_flight(), "and the dump reads them as shedding their flight")
	u._sim_body_vel[0] = Vector2(0, -u.jog_speed * 2.0)   # still running north
	u._sim_body_vel[1] = Vector2(u.jog_speed * 0.5, 0)    # already down to a walk
	var before: Vector2 = u._sim_soldier_pos[0]
	var walker_vel: Vector2 = u._sim_body_vel[1]
	SoldierBodies.pull_up(u, 2, 60.0, TICK)
	assert_almost_eq(u._sim_body_vel[0].length(), u.jog_speed * 2.0 - 1.0, 0.0001,
			"the runner slows by one tick of the rate along his run")
	assert_almost_eq(before.distance_to(u._sim_soldier_pos[0]), u._sim_body_vel[0].length() * TICK,
			0.0001, "and runs on at what he kept")
	assert_almost_eq(u.soldier_facing(0).y, -1.0, 0.0001, "facing his run")
	assert_true(u.pulling_up(0), "he still pulls up")
	assert_false(u.pulling_up(1), "the man already under a jog walks to his place")
	assert_eq(u._sim_body_vel[1], walker_vel, "and the pull-up leaves him to the slotted step")
	u._sim_body_vel[0] = Vector2(0, -u.jog_speed)
	SoldierBodies.pull_up(u, 2, 60.0, TICK)
	assert_true(u._sim_pulling_up.is_empty(), "the last man under a jog: none pulls up")
	assert_false(u.shedding_flight(), "and nothing is shed any more")


## A man down to a jog brakes from his run on until the slotted step can stop him on his place: that
## step halts him there at whatever speed he has left.
func test_a_man_near_his_place_brakes_from_his_run_before_he_walks_to_it() -> void:
	var u := _unit(2)
	u._rout()
	u._rally()
	var pace: float = u.jog_speed * 0.9
	var room: float = pace * pace / (2.0 * SoldierBodies.body_brake_accel_for(u))
	u._sim_body_vel[0] = Vector2(0, -pace)
	u._sim_body_vel[1] = Vector2(0, -pace)
	u._sim_to_place = PackedVector2Array([Vector2(0, -room * 0.9), Vector2(0, -room * 1.1)])
	SoldierBodies.pull_up(u, 2, 60.0, TICK)
	assert_true(u.pulling_up(0), "he would come onto his place too fast to stop on it")
	assert_false(u.pulling_up(1), "he can stop within the way he has left")
	u._sim_to_place = PackedVector2Array([Vector2(0, room * 2.0), Vector2.ZERO])
	SoldierBodies.pull_up(u, 2, 60.0, TICK)
	assert_true(u.pulling_up(0), "a place behind him is no room to stop in")
	u._approach_velocity = Vector2(0, -10)
	SoldierBodies.pull_up(u, 2, 60.0, TICK)
	assert_false(u.pulling_up(0), "a marching block's place moves on ahead of him")


func test_a_rallied_block_comes_to_rest_with_nobody_stopped_dead() -> void:
	var u := _unit(12)
	u.rally_on = RallyLeaders.On.ANYWHERE
	u._rout()
	for i in range(12):
		u._sim_body_vel[i] = Vector2(0, -u.jog_speed * 2.0)
	u._rally()
	var hardest: float = 0.0
	for t in range(400):
		var before: PackedVector2Array = u._sim_body_vel.duplicate()
		SoldierBodies.step(u, TICK)
		for i in range(12):
			hardest = maxf(hardest, before[i].length() - u._sim_body_vel[i].length())
	assert_false(u.shedding_flight(), "setup: they have come to rest")
	assert_lt(hardest, u.jog_speed * 0.25, "no man loses a quarter of a jog in one tick")


func test_a_rally_lays_the_grid_on_where_each_man_will_stop() -> void:
	var u := _unit(2)
	u.rally_on = RallyLeaders.On.ANYWHERE   # no leader to re-form on (test_rally_leaders)
	u._rout()
	var fast: float = u.jog_speed * 3.0
	u._sim_body_vel[0] = Vector2(0, -fast)   # running north
	var slow: float = u.jog_speed * 0.5
	u._sim_body_vel[1] = Vector2(slow, 0)   # already under a jog: he brakes from that all the same
	var rate: float = maxf(SoldierBodies.body_brake_accel_for(u), u.decel)
	var p0: Vector2 = u._sim_soldier_pos[0]
	var p1: Vector2 = u._sim_soldier_pos[1]
	var stops: PackedVector2Array = u.rally_stops()
	assert_almost_eq(stops[0], p0 + Vector2(0, -fast * fast / (2.0 * rate)), Vector2(0.001, 0.001),
			"the runner stops v^2 / 2a along his run")
	assert_almost_eq(stops[1], p1 + Vector2(slow * slow / (2.0 * rate), 0), Vector2(0.001, 0.001),
			"and the walker along his walk")
	u._rally()
	assert_almost_eq(u.position, (stops[0] + stops[1]) / 2.0, Vector2(0.001, 0.001),
			"the grid is laid on their stopping points")
	assert_eq(u._sim_soldier_pos[0], p0, "and the men themselves have not moved")


func test_shedding_flight_is_a_rallying_unit_only() -> void:
	var u := _unit(2)
	assert_false(u.shedding_flight(), "a unit that never routed is not shedding a flight")
	u._rout()
	assert_false(u.shedding_flight(), "nor a router")
	u._rally()
	assert_true(u.shedding_flight(), "a rallied unit whose men are pulling up is")


func test_a_rallying_unit_stays_in_the_close_tier_until_its_men_have_pulled_up() -> void:
	var u := _unit(2)
	u._rout()
	u._rally()
	assert_false(TierTransition.can_demote(u), "its men are still running on their own")
	u._sim_pulling_up = PackedByteArray()
	assert_false(TierTransition.can_demote(u), "nor while they are on their way to their leader")
	u._sim_riding_back = PackedByteArray()
	assert_true(TierTransition.can_demote(u), "once none pulls up it may demote like any idle unit")


func test_a_far_tier_rally_leaves_no_pull_up_pending_and_a_demotion_no_chosen_ways() -> void:
	var u := _unit(2)
	u._rout()
	u._sim_flight_dir = PackedVector2Array([Vector2.UP, Vector2.UP])
	TierTransition.demote(u)
	assert_true(u._sim_flight_dir.is_empty(), "the aggregate record has no men to run")
	u._rally()
	assert_true(u._sim_pulling_up.is_empty(), "a far-tier unit has no men to pull up")


func test_a_horse_unit_riding_a_rout_down_does_not_demote() -> void:
	var r := _unit(2)
	r.team = 1
	r._rout()
	var p := _unit(2)
	p.is_cavalry = true
	p.target_enemy = r
	p.state = Unit.State.MOVING
	assert_true(TierTransition.can_demote(p), "its target routing is not enough: no rider is chasing")
	p._sim_chase_dir = PackedVector2Array([Vector2.UP, Vector2.ZERO])   # one rider rides a runner down
	assert_false(TierTransition.can_demote(p), "its riders are scattered after their runners")
	p.is_cavalry = false
	assert_true(TierTransition.can_demote(p), "foot following in their ranks may")


func test_a_rout_ends_every_man_s_pull_up() -> void:
	var u := _unit(2)
	u._rout()
	u._rally()
	u._rout()
	assert_true(u._sim_pulling_up.is_empty(), "a man who runs again is not pulling up")


func test_a_rally_marks_a_square_and_a_file_major_block_to_deal_from_the_bodies() -> void:
	var sq := _unit(36)
	sq.set_formation(Unit.FORMATION_SQUARE)
	sq.formation_slots(sq.soldiers, false)
	assert_ne(sq._square_slot_files, -1, "setup: the square holds a pairing")
	sq.deal_slots_where_men_stand()
	assert_eq(sq._square_slot_files, -1, "the square's next query deals from the bodies")
	var fm := _unit(36)
	fm.file_major_reform_mode = Unit.ReformMode.FILE_MAJOR
	fm.formation_slots(fm.soldiers, false)
	assert_ne(fm._file_assignment_files, -1, "setup: the file-major block holds an assignment")
	fm.deal_slots_where_men_stand()
	assert_eq(fm._file_assignment_files, -1, "its next query deals from the bodies")
	var bare: Unit = Unit.new()
	bare.max_soldiers = 6
	add_child_autofree(bare)
	var held: PackedInt32Array = bare._sim_soldier_row_slot.duplicate()
	bare.deal_slots_where_men_stand()
	assert_eq(bare._sim_soldier_row_slot, held, "a unit with no bodies keeps its layout")
