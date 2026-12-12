extends GutTest
## SoldierBodies.couple for a troop some of whose riders ride a rout down: while every rider not
## riding a runner stands in his place, those riders are the troop, and the grid is read off them
## (the front anchor and the turn hold included), not off the riders who ride off.

const TICK := 1.0 / 60.0
const AT := Vector2(500, 500)
const COUNT := 20


## A horse troop of COUNT riders, each standing on his place, facing up.
func _troop() -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = COUNT
	u.team = 1
	u.is_cavalry = true
	add_child_autofree(u)
	u.position = AT
	u.seed_sim_soldiers()
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	for i in range(COUNT):
		u._sim_soldier_pos[i] = slots[i]
	return u


## Rider `i` of `u` rides a runner down along `way`.
func _chase(u: Unit, i: int, way: Vector2) -> void:
	if u._sim_chase_dir.is_empty():
		u._sim_chase_dir.resize(COUNT)
	u._sim_chase_dir[i] = way


func test_a_lone_chaser_does_not_carry_the_formed_riders_grid() -> void:
	var u := _troop()
	_chase(u, COUNT - 1, Vector2.UP)
	u._sim_soldier_pos[COUNT - 1] += Vector2(0, -300)   # he has ridden 300 wu off after a runner
	SoldierBodies.couple(u, TICK)
	assert_almost_eq(u.position.x, AT.x, 0.001, "the grid stays on the riders in their places")
	assert_almost_eq(u.position.y, AT.y, 0.001, "and is not drawn after the rider riding off")


func test_the_grid_moves_with_the_formed_riders_and_not_after_the_chaser_tick_by_tick() -> void:
	var u := _troop()
	var push := Vector2(3, 0)   # a friendly shove on the formed riders, inside a horse's radius
	assert_lt(push.length(), u.soldier_body_radius(), "setup: the shove leaves each on his place")
	var chaser: int = COUNT - 1
	_chase(u, chaser, Vector2.LEFT)
	var last: Vector2 = u.position
	for k in range(60):
		var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
		for i in range(COUNT - 1):
			u._sim_soldier_pos[i] = slots[i] + push   # the shove holds them off by the same 3 wu
		u._sim_soldier_pos[chaser] = AT + Vector2(-5.0 * float(k + 1), 0)   # he rides west at pace
		SoldierBodies.couple(u, TICK)
		var step: Vector2 = u.position - last
		assert_gte(step.x, 0.0, "tick %d: the grid never steps west after the chaser" % k)
		assert_lte(step.length(), push.length() * Unit.FOLLOW_RATE * TICK + 0.0001,
				"tick %d: it steps no further than the formed riders' own follow" % k)
		last = u.position
	assert_gt(u.position.x, AT.x, "over the second it has gone east with the formed riders")


func test_a_rider_off_his_place_stays_out_of_the_formed_riders_until_he_stands_in_it() -> void:
	var u := _troop()
	_chase(u, COUNT - 1, Vector2.UP)
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	u._sim_soldier_pos[COUNT - 1] = slots[COUNT - 1] + Vector2(0, -300)
	var back := Vector2(40, 0)   # a rider riding back from his chase, 40 wu off his place
	u._sim_soldier_pos[0] = slots[0] + back
	SoldierBodies.couple(u, TICK)
	assert_almost_eq(u.position.x, AT.x, 0.001,
			"the grid stays on the riders in their places, not drawn after the rider riding back")
	assert_almost_eq(u.position.y, AT.y, 0.001, "nor after the rider still riding a runner down")
	u._sim_soldier_pos[0] = slots[0] + Vector2(0, 1)   # back in his place, shoved 1 wu down
	SoldierBodies.couple(u, TICK)
	assert_almost_eq(u.position.y, AT.y + Unit.FOLLOW_RATE * TICK / float(COUNT - 1), 0.0001,
			"standing in his place again, he is one of the riders the grid is read off")
	assert_almost_eq(u.position.x, AT.x, 0.0001, "and is not drawn sideways")


## Every rider of `u` looks round once (SoldierTakeUp.look_round, one reaction time), with a
## runner in play out of every rider's sight, so each chaser in turn sees none and stops. The
## couple runs each tick; returns the largest step it took the grid in one tick.
func _riders_look_round_for_a_runner_gone_from_sight(u: Unit) -> float:
	var runner := Unit.new()
	runner.max_soldiers = 1
	add_child_autofree(runner)
	runner.position = AT + Vector2(0, -(u.sight_range + 2000.0))
	runner.seed_sim_soldiers()
	runner._sim_soldier_pos[0] = runner.position
	runner._rout()
	var largest: float = 0.0
	for k in range(u.rout_reaction_ticks()):
		await get_tree().physics_frame
		SoldierFlight.tick = k
		SoldierFlight.prepare(Engine.get_physics_frames(), [u, runner], [], null)
		SoldierTakeUp.look_round(u, COUNT)
		var before: Vector2 = u.position
		SoldierBodies.couple(u, TICK)
		largest = maxf(largest, (u.position - before).length())
	return largest


func test_the_grid_never_jumps_as_far_chasers_stop_and_holds_on_its_formed_riders() -> void:
	var u := _troop()
	u.order_mode = Unit.ORDER_SWEEP_ROUTERS   # its riders ride runners down on a standing order
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	for i in range(COUNT - 5, COUNT):   # five riders have ridden 400 wu off after runners
		_chase(u, i, Vector2.UP)
		u._sim_soldier_pos[i] = slots[i] + Vector2(0, -400)
	var largest: float = await _riders_look_round_for_a_runner_gone_from_sight(u)
	assert_true(u._sim_chase_dir.is_empty(), "setup: every chaser has stopped")
	assert_lte(largest, Unit.MAX_FOLLOW_SPEED * TICK,
			"no tick moves the grid faster than the couple's own follow as a far chaser stops")
	for k in range(30):
		SoldierBodies.couple(u, TICK)
	assert_almost_eq(u.position.x, AT.x, 0.0001,
			"once the chase is over the grid holds on the riders in their places")
	assert_almost_eq(u.position.y, AT.y, 0.0001, "and is not drawn toward the riders riding back")
	assert_true(SoldierPursuitStep.any_away(u), "who ride back to their places")
	for i in range(COUNT - 5, COUNT):
		u._sim_soldier_pos[i] = slots[i]   # each rides back onto his place
	SoldierBodies.couple(u, TICK)
	assert_false(SoldierPursuitStep.any_away(u), "standing in them, none is away")
	assert_true(u._sim_riding_back.is_empty(), "and none rides back")


func test_a_grid_its_order_carries_off_its_riders_follows_them_at_the_couples_own_rate() -> void:
	var u := _troop()
	_chase(u, COUNT - 1, Vector2.UP)
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	u._sim_soldier_pos[COUNT - 1] = slots[COUNT - 1] + Vector2(0, -400)
	var held: PackedVector2Array = u._sim_soldier_pos.duplicate()
	var carried := Vector2(0, -3)   # its own move (_move_to, an attack order) carries it 3 wu a tick
	for k in range(30):
		u.position += carried   # the formed riders lag, held where they stood, until all are off
		var before: Vector2 = u.position
		u._sim_soldier_pos = held.duplicate()
		SoldierBodies.couple(u, TICK)
		assert_lte((u.position - before).length(), Unit.MAX_FOLLOW_SPEED * TICK + 0.0001,
				"tick %d: the couple never jumps the grid as its riders fall off their places" % k)
	var off: Vector2 = u.position - AT
	assert_lt(off.length(), carried.length() * 30.0,
			"the couple draws the grid back toward its riders all the while")


## Rider `i` of `u` rides back from a chase to his place.
func _riding_back(u: Unit, i: int) -> void:
	if u._sim_riding_back.is_empty():
		u._sim_riding_back.resize(u._sim_soldier_pos.size())
	u._sim_riding_back[i] = 1


func test_a_fallen_rider_takes_his_riding_back_flag_with_him() -> void:
	var u := _troop()
	_riding_back(u, 5)   # rider 5 rides back from a chase; rider 2, in his place, falls
	u._sim_soldier_hp[2] = 0.0
	SoldierMelee.reap(u, null)
	assert_eq(u._sim_riding_back.size(), COUNT - 1, "the flags keep one per living rider")
	assert_eq(u._sim_riding_back[4], 1, "the rider riding back, now fifth, still rides back")
	assert_eq(u._sim_riding_back.count(1), 1, "and no rider standing in his place is taken for him")


func test_a_routing_troop_rides_back_no_more() -> void:
	var u := _troop()
	_riding_back(u, 3)
	u.state = Unit.State.ROUTING   # broken: its men flee and no longer rally on their places
	SoldierTakeUp.look_round(u, COUNT)
	assert_true(u._sim_riding_back.is_empty(), "no rider of a routing troop rides back to his place")
	assert_false(SoldierPursuitStep.any_away(u), "so none counts as away from it")


func test_a_rider_joined_since_the_chase_does_not_ride_back_and_the_rider_riding_back_still_does() -> void:
	var u := _troop()
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	u._sim_riding_back.resize(COUNT - 1)   # flagged before the last rider joined the troop
	u._sim_riding_back[0] = 1
	u._sim_soldier_pos[0] = slots[0] + Vector2(40, 0)   # 40 wu off his place, riding back
	assert_true(SoldierPursuitStep.come_back(u, COUNT, slots), "the rider 40 wu off is still away")
	assert_eq(u._sim_riding_back.size(), COUNT, "the flags cover the rider who joined")
	assert_eq(u._sim_riding_back[COUNT - 1], 0, "who rode in no chase, so does not ride back")
	assert_eq(u._sim_riding_back[0], 1, "while the rider off his place still rides back")
	u._sim_soldier_pos[0] = slots[0]
	assert_false(SoldierPursuitStep.come_back(u, COUNT, slots), "in his place, none is away")
	assert_true(u._sim_riding_back.is_empty(), "and none rides back")


func test_a_troop_in_contact_keeps_its_front_anchor_while_a_front_rider_chases() -> void:
	var u := _troop()
	u._in_enemy_contact = true
	var front: PackedInt32Array = u.position_anchor_indices(COUNT)
	assert_false(front.is_empty(), "setup: a troop in contact anchors on its front")
	var chaser: int = front[0]
	var ahead: Vector2 = u.facing
	_chase(u, chaser, ahead)
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var held := 4.0   # the front riders are held back 4 wu by the enemy they touch
	for i in front:
		u._sim_soldier_pos[i] = slots[i] - ahead * held
	u._sim_soldier_pos[chaser] = slots[chaser] + ahead * 300.0   # he rides on ahead of them
	assert_true(u.position_anchor_indices(COUNT).has(chaser), "setup: the chaser leads the front")
	SoldierBodies.couple(u, TICK)
	var moved: Vector2 = u.position - AT
	assert_gt(-moved.dot(ahead), 0.0, "the grid falls back with the front riders held by the enemy")
	assert_almost_eq(-moved.dot(ahead), held * Unit.FOLLOW_RATE * TICK, 0.0001,
			"at the front's own follow, read off the riders in their places")
	assert_almost_eq(moved.dot(ahead.orthogonal()), 0.0, 0.0001, "and not drawn sideways")
