extends GutTest
## A block keeping on its men (SoldierKeeping) under a plain march order: the order goes to the
## guide, who walks to his own post in the block laid at the destination (Unit.guide_route), every
## other man keeps on the men he sees, and `position` only reads where they stand
## (SoldierBodies.couple). The march ends when the guide has walked it
## (SoldierKeepingGuide.arrived). Any other order moves the block on the slot grid.

const DT := 1.0 / 60.0
## Float slack on the speed bounds (wu/s): far under any gait.
const SPEED_EPS := 0.05
## How far a halted man may stand off his place (wu): a fortieth of the 18 wu rank pitch.
const SHAPE_TOL := 0.45
## Steps for a march of up to 160 wu at a walk (about 3.6 s) and every rank coming to rest.
const MARCH_STEPS := 900


func _block(uid: int) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = 32
	u.frontage_override = 4
	add_child_autofree(u)
	u.uid = uid
	u.facing = Vector2.DOWN
	u.position = Vector2(300.0, 200.0)
	u.reform_before_move = false
	u.seed_sim_soldiers()
	u.relational_keeping = true
	u.guide_wheels = false   # these march obliquely; test_guide_wheel.gd has the wheel
	_tick(u, 1)   # the block stands keeping on its men before any order comes
	return u


func _order(u: Unit, dest: Vector2, gait: int = Unit.GAIT_WALK) -> void:
	u.current_order = Order.new_move(dest, 0, gait)
	u.move_target = dest
	u.has_move_target = true
	u.state = Unit.State.MOVING


func _guide(u: Unit) -> int:
	var n: int = u.soldiers
	return SoldierKeepingPlan.plan(u._sim_soldier_file.slice(0, n), u.soldier_ranks(n), u.keep_guide_file)["guide"]


## Marches `u` on its order for MARCH_STEPS ticks and reads the march: whether the men kept on each
## other on every tick of it, the guide's and the other men's peak speeds, how far `position` ever
## stood off the slot grid laid on the men, and the tick the march ended (-1 if it did not).
func _march(u: Unit) -> Dictionary:
	var guide: int = _guide(u)
	var out := {"kept": true, "guide_peak": 0.0, "peak": 0.0, "readout": 0.0, "ended": -1}
	for s in range(MARCH_STEPS):
		u._physics_process(DT)
		if u.has_move_target:
			out["kept"] = out["kept"] and u.keeps_relationally(u.soldiers)
		elif out["ended"] < 0:
			out["ended"] = s
		SoldierBodies.step(u, DT)
		SoldierBodies.couple(u, DT)
		out["readout"] = maxf(out["readout"], u.position.distance_to(u.explicatio_grid_position()))
		for i in range(u.soldiers):
			var key: String = "guide_peak" if i == guide else "peak"
			out[key] = maxf(out[key], u._sim_body_vel[i].length())
	return out


## The block stands on the order's destination in shape, every man at rest on his place.
func _check_halted(u: Unit, dest: Vector2, what: String, front: Vector2 = Vector2.DOWN) -> void:
	var places: PackedVector2Array = SoldierKeeping.targets(u, u.soldiers)["places"]
	var off: float = 0.0
	var fastest: float = 0.0
	for i in range(u.soldiers):
		off = maxf(off, u._sim_soldier_pos[i].distance_to(places[i]))
		fastest = maxf(fastest, u._sim_body_vel[i].length())
	assert_true(off < SHAPE_TOL, "%s: the block stands in shape (worst %.3f wu off)" % [what, off])
	assert_true(fastest < 0.5, "%s: every man has halted (fastest %.3f wu/s)" % [what, fastest])
	assert_true(u.position.distance_to(dest) < SHAPE_TOL,
			"%s: the block stands on the destination (%.3f wu off)" % [what, u.position.distance_to(dest)])
	assert_eq(u.state, Unit.State.IDLE, "%s: the march is done" % what)
	assert_null(u.current_order, "%s: and its order retired" % what)
	assert_true(u.facing.is_equal_approx(front), "%s: the front is %s, not %s" % [what, u.facing, front])


func test_a_keeping_block_marches_on_its_guide_to_the_order_and_halts() -> void:
	var u := _block(1)
	var dest: Vector2 = u.position + Vector2(0.0, 150.0)
	_order(u, dest)
	var m: Dictionary = _march(u)
	assert_true(m["kept"], "the men keep on each other for the whole march")
	assert_true(m["ended"] > 0, "the march ends (tick %d)" % m["ended"])
	assert_eq(m["readout"], 0.0, "position is the grid laid on the men on every tick")
	assert_true(m["guide_peak"] <= u.walk_speed * u.formation_speed_factor() + SPEED_EPS,
			"the guide walks (peak %.2f)" % m["guide_peak"])
	assert_true(m["peak"] <= m["guide_peak"] + SPEED_EPS,
			"no man outruns the guide (peak %.2f against %.2f)" % [m["peak"], m["guide_peak"]])
	_check_halted(u, dest, "ahead")


func test_an_oblique_march_keeps_the_front() -> void:
	# The block faces +y, so its left is +x.
	var u := _block(2)
	var dest: Vector2 = u.position + Vector2(60.0, 140.0)
	_order(u, dest)
	var m: Dictionary = _march(u)
	assert_true(m["kept"] and m["ended"] > 0, "the men keep on each other to the end of the march")
	_check_halted(u, dest, "half-left")


func test_a_jog_order_jogs_the_guide() -> void:
	var u := _block(3)
	var dest: Vector2 = u.position + Vector2(0.0, 160.0)
	_order(u, dest, Unit.GAIT_JOG)
	var m: Dictionary = _march(u)
	var jog: float = u.jog_speed * u.formation_speed_factor()
	assert_true(m["guide_peak"] > u.walk_speed + SPEED_EPS and m["guide_peak"] <= jog + SPEED_EPS,
			"the guide jogs (peak %.2f against %.2f)" % [m["guide_peak"], jog])
	assert_true(m["peak"] <= m["guide_peak"] + SPEED_EPS, "no man outruns him")
	_check_halted(u, dest, "jog")


func test_the_guide_stands_until_the_order_reaches_the_men() -> void:
	var u := _block(5)
	_order(u, u.position + Vector2(0.0, 150.0))
	u.start_order_response()
	var guide: int = _guide(u)
	var start: Vector2 = u._sim_soldier_pos[guide]
	var held: int = int(u.order_response_delay / DT) - 1
	for _s in range(held):
		u._physics_process(DT)
		SoldierBodies.step(u, DT)
		SoldierBodies.couple(u, DT)
	assert_true(held > 0, "setup: the order takes %d ticks to reach the men" % held)
	assert_true(u._sim_soldier_pos[guide].distance_to(start) < 0.01,
			"the guide stands while the order is on its way (%.3f wu)"
			% u._sim_soldier_pos[guide].distance_to(start))
	for _s in range(60):
		u._physics_process(DT)
		SoldierBodies.step(u, DT)
		SoldierBodies.couple(u, DT)
	assert_true(u._sim_soldier_pos[guide].y > start.y + 1.0, "and walks once it has come")


func _tick(u: Unit, steps: int) -> void:
	for _s in range(steps):
		u._physics_process(DT)
		SoldierBodies.step(u, DT)
		SoldierBodies.couple(u, DT)


func test_a_march_given_in_a_fight_waits_for_the_men_and_is_walked() -> void:
	# A fighting unit is not frozen through the response delay (_think), so the march branch runs
	# while the order is still on its way. Its men were on the fight, not on each other, so the
	# march runs on the slot grid until it reaches them and goes to the guide after.
	var u := _block(6)
	u.state = Unit.State.FIGHTING
	SoldierBodies.step(u, DT)   # a fighting tick: the men keep on the fight, not on each other
	assert_false(u._kept_on_men, "setup: a block in a fight does not keep on its men")
	var dest: Vector2 = u.position + Vector2(0.0, 150.0)
	_order(u, dest)
	u.state = Unit.State.FIGHTING   # as Battle._apply_order_cmd leaves it, until _think runs
	u.start_order_response()
	var on_guide_in_delay: bool = false
	var on_guide_after: bool = false
	for _s in range(MARCH_STEPS):
		_tick(u, 1)
		if u._order_response_timer > 0.0:
			on_guide_in_delay = on_guide_in_delay or u.keeps_relationally(32)
		else:
			on_guide_after = on_guide_after or u.keeps_relationally(32)
	assert_false(on_guide_in_delay, "the march runs on the slot grid while it is on its way")
	assert_true(on_guide_after, "and goes to the guide once it has reached the men")
	_check_halted(u, dest, "from a fight")


func test_a_drill_or_a_relief_drops_the_guide_s_path() -> void:
	# Orders that skip start_order_response: the standalone drills and a relieved unit's retreat.
	var drills: Array[Callable] = [
		func(b: Unit) -> void: b.wheel(1),
		func(b: Unit) -> void:
			b.set_formation(Unit.FORMATION_LOOSE)   # from close order it opens out first, with no order yet
			b.countermarch(Unit.CountermarchVariant.CHORAL),
		func(b: Unit) -> void: b.quarter_turn_explicatio(1),
		func(b: Unit) -> void: UnitRelief.begin(_block(40), b, Order.new_relief(b.uid)),
	]
	for k in range(drills.size()):
		var u := _block(30 + k)
		u.guide_path = PackedVector2Array([u.position + Vector2(0.0, 300.0)])
		drills[k].call(u)
		assert_true(u.current_order != null, "setup %d: the order is taken" % k)
		assert_true(u.guide_path.is_empty(), "order %d drops what was left of his path" % k)


func test_a_march_still_on_its_way_is_not_walked() -> void:
	# The guide already stands on the post a new march gives him: until the order reaches the men it
	# is still to walk (SoldierKeepingGuide.arrived), whatever state the unit is in.
	var u := _block(25)
	_order(u, u.position)
	u.start_order_response()
	assert_true(u.marches_on_guide(), "setup: the men keep on each other, so the march is the guide's")
	assert_false(SoldierKeepingGuide.arrived(u, DT), "a march on its way is not yet walked")
	u._order_response_timer = 0.0
	assert_true(SoldierKeepingGuide.arrived(u, DT), "once it has reached the men, he stands on it")


func test_with_no_route_or_no_guide_there_is_nothing_to_walk() -> void:
	var u := _block(28)
	assert_true(u.guide_path.is_empty() and SoldierKeepingGuide.arrived(u, DT),
			"a standing guide with no path has nothing to walk")
	_order(u, u.position + Vector2(0.0, 150.0))
	u.guide_path = PackedVector2Array([Vector2(1, 2)])
	assert_eq(u.guide_route(-1), u.guide_path, "a man who is not in the block walks no post of it")
	u._sim_soldier_pos = PackedVector2Array()
	u._sim_soldier_file = PackedInt32Array()
	assert_true(SoldierKeepingGuide.arrived(u, DT), "and a block with no men has no guide to walk it")


func test_a_guide_passing_a_point_of_what_he_holds_drops_it() -> void:
	# A guide walking his path (two points) when a march order comes: he walks on through the delay
	# from what he holds, and a point he passes there is gone from it, so he never turns back to it.
	var u := _block(29)
	var guide: int = _guide(u)
	var start: Vector2 = u._sim_soldier_pos[guide]
	u.guide_path = PackedVector2Array([start + Vector2(0.0, 40.0), start + Vector2(0.0, 300.0)])
	while u._sim_soldier_pos[guide].distance_to(u.guide_path[0]) > u.guide_reach() + 6.0:
		_tick(u, 1)
	_order(u, u.position + Vector2(0.0, 150.0))
	u.start_order_response()
	_tick(u, 1)
	assert_eq(u._guide_held_route.size(), 2, "setup: he holds both points of his path")
	var back: float = 0.0
	for _s in range(_delay_ticks(u) - 1):
		_tick(u, 1)
		back = minf(back, u._sim_body_vel[guide].y)
	assert_eq(u._guide_held_route.size(), 1, "the point he passed in the delay is dropped")
	assert_true(back > -SPEED_EPS, "and he never turns back to it (%.2f wu/s back)" % back)


func test_a_rout_or_a_demotion_forgets_what_the_men_kept() -> void:
	# A block that breaks, or drops to the far tier, inside a march's delay: on a rally or a
	# promotion it must not walk the guide's route from before.
	for demote in [false, true]:
		var u := _block(26 + int(demote))
		_order(u, u.position + Vector2(0.0, 200.0))
		_tick(u, 120)
		_order(u, u.position + Vector2(0.0, 90.0))
		u.start_order_response()
		_tick(u, 3)
		u._forming_on_new_front = true
		assert_true(u._kept_on_men and not u._guide_held_route.is_empty(), "setup: the guide holds a route")
		var how: String = "a demotion"
		if demote:
			TierTransition.demote(u)
		else:
			how = "a rout"
			u.state = Unit.State.ROUTING
			SoldierBodies.step(u, DT)
		assert_false(u._kept_on_men, "%s: the men no longer keep on each other" % how)
		assert_true(u._guide_held_route.is_empty() and u._guide_held_pace == 0.0,
				"%s: the guide holds nothing" % how)
		assert_false(u._forming_on_new_front, "%s: no form-up is under way" % how)


func test_a_new_march_mid_walk_reaches_the_guide_after_the_delay() -> void:
	# A jog, then a walk order given mid-jog.
	var u := _block(7)
	_order(u, u.position + Vector2(0.0, 200.0), Unit.GAIT_JOG)
	_tick(u, 120)
	var guide: int = _guide(u)
	var jogging: Vector2 = u._sim_body_vel[guide]
	var dest: Vector2 = u.position + Vector2(40.0, 90.0)
	_order(u, dest)
	u.start_order_response()
	# Until the new order reaches him he carries on as he was: on his old line at the jog, though
	# the new order asks for a walk off to his left.
	var slowest: float = INF
	var off_line: float = 0.0
	for _s in range(_delay_ticks(u)):
		_tick(u, 1)
		slowest = minf(slowest, u._sim_body_vel[guide].length())
		off_line = maxf(off_line, absf(u._sim_body_vel[guide].x))
	assert_true(jogging.length() > u.walk_speed + 1.0 and slowest >= jogging.length() - SPEED_EPS,
			"the guide jogs on while the new order is on its way (slowest %.2f from %.2f)"
			% [slowest, jogging.length()])
	assert_true(off_line < SPEED_EPS, "on his old line (%.3f wu/s across it)" % off_line)
	assert_true(_march(u)["ended"] > 0, "then walks the new march")
	_check_halted(u, dest, "the new march")


## The ticks a march order takes to reach the men, less the tick it lands on.
func _delay_ticks(u: Unit) -> int:
	return int(u.order_response_delay / DT) - 1


func test_a_jog_order_mid_walk_waits_for_the_men() -> void:
	var u := _block(14)
	_order(u, u.position + Vector2(0.0, 200.0))
	_tick(u, 120)
	var guide: int = _guide(u)
	var dest: Vector2 = u.position + Vector2(0.0, 150.0)
	_order(u, dest, Unit.GAIT_JOG)
	u.start_order_response()
	var fastest: float = 0.0
	for _s in range(_delay_ticks(u)):
		_tick(u, 1)
		fastest = maxf(fastest, u._sim_body_vel[guide].length())
	var walk: float = u.walk_speed * u.formation_speed_factor()
	assert_true(fastest <= walk + SPEED_EPS,
			"the guide walks on until the jog reaches the men (peak %.2f against %.2f)" % [fastest, walk])
	assert_true(_march(u)["ended"] > 0, "then jogs the new march")
	_check_halted(u, dest, "the jog")


func test_a_halting_guide_reordered_back_halts_on_his_old_mark_first() -> void:
	var u := _block(15)
	var old: Vector2 = u.position + Vector2(0.0, 60.0)
	_order(u, old)
	var guide: int = _guide(u)
	var mark: Vector2 = u.guide_route(guide)[0]
	# March until he is pulling up for his mark.
	var last: float = 0.0
	for _s in range(MARCH_STEPS):
		_tick(u, 1)
		var v: float = u._sim_body_vel[guide].length()
		if v < last and v > 1.0:
			break
		last = v
	var halting: float = u._sim_body_vel[guide].length()
	assert_true(u.has_move_target and halting > 1.0, "setup: the guide is pulling up (%.2f wu/s)" % halting)
	var dest: Vector2 = u.position - Vector2(0.0, 60.0)
	_order(u, dest)
	u.start_order_response()
	var fastest: float = 0.0
	var furthest: float = -INF
	for _s in range(_delay_ticks(u)):
		_tick(u, 1)
		fastest = maxf(fastest, u._sim_body_vel[guide].length())
		furthest = maxf(furthest, u._sim_soldier_pos[guide].y)
	assert_true(fastest <= halting + SPEED_EPS,
			"he keeps pulling up while the order is on its way (peak %.2f from %.2f)" % [fastest, halting])
	assert_true(furthest <= mark.y + SHAPE_TOL,
			"and does not pass his old mark (%.3f wu beyond)" % (furthest - mark.y))
	assert_true(_march(u)["ended"] > 0, "then walks back")
	_check_halted(u, dest, "back")


func test_a_guide_s_leftover_motion_does_not_grow_in_the_delay() -> void:
	var u := _block(16)
	var guide: int = _guide(u)
	var drift: Vector2 = Vector2(0.4, 0.0)   # under the 0.5 wu/s a halted guide may keep
	u._sim_body_vel[guide] = drift
	_order(u, u.position + Vector2(0.0, 150.0))
	u.start_order_response()
	var fastest: float = 0.0
	for _s in range(_delay_ticks(u)):
		_tick(u, 1)
		fastest = maxf(fastest, u._sim_body_vel[guide].length())
	assert_true(fastest <= drift.length() + SPEED_EPS,
			"the guide's leftover motion does not grow (peak %.3f from %.3f)" % [fastest, drift.length()])


func test_a_march_cancelled_before_it_reaches_the_men_keeps_them_on_each_other() -> void:
	var u := _block(17)
	_order(u, u.position + Vector2(0.0, 150.0))
	_tick(u, 120)
	_order(u, u.position + Vector2(0.0, 90.0))
	u.orders.clear()
	u.orders.append(u.current_order)
	u.start_order_response()
	_tick(u, 5)
	u.cancel_order_at(0)
	var kept: bool = true
	for _s in range(_delay_ticks(u)):
		_tick(u, 1)
		kept = kept and u.keeps_relationally(32)
	assert_true(kept, "the men keep on each other through the rest of the delay")


func test_a_form_up_on_a_new_facing_forms_on_the_grid_then_keeps() -> void:
	# A march that ends on a new front (deploy_facing), reform_before_move off: the block forms on
	# its new front on the slot grid, exactly as a block that never keeps, and its men keep on each
	# other again once they stand formed, not while the guide still stands at the old corner.
	var blocks: Array[Unit] = []
	for keep in [false, true]:
		var u := _block(18 + int(keep))
		u.relational_keeping = keep
		_order(u, u.position + Vector2(0.0, 120.0))
		u.deploy_facing = Vector2.RIGHT
		_tick(u, 2 * MARCH_STEPS)
		blocks.append(u)
	var u: Unit = blocks[1]
	var fastest: float = 0.0
	for i in range(32):
		fastest = maxf(fastest, u._sim_body_vel[i].length())
	assert_true(u.facing.is_equal_approx(Vector2.RIGHT), "the block faces its new front (%s)" % u.facing)
	assert_true(u.position.distance_to(blocks[0].position) < SHAPE_TOL,
			"and stands where the slot grid forms it (%.3f wu off)" % u.position.distance_to(blocks[0].position))
	assert_true(fastest < 0.5, "every man at rest (fastest %.3f wu/s)" % fastest)
	assert_true(u.keeps_relationally(32), "and the men keep on each other again")


func test_a_march_given_on_the_slot_grid_waits_there_for_the_men() -> void:
	# A side-step (on the slot grid, its facing held), then a plain march given while the block
	# still steps: until the march reaches the men the block carries on on the slot grid, exactly as
	# a block that never keeps, and the march then goes to the guide.
	var blocks: Array[Unit] = []
	for keep in [false, true]:
		var u := _block(20 + int(keep))
		u.relational_keeping = keep
		_order(u, u.position + Vector2(80.0, 0.0))
		u.ordered_facing = u.facing
		_tick(u, 60)
		u.ordered_facing = Vector2.ZERO
		_order(u, u.position + Vector2(40.0, 120.0))
		u.start_order_response()
		blocks.append(u)
	var u: Unit = blocks[1]
	assert_true(u._sim_body_vel[_guide(u)].length() > 1.0, "setup: the block is stepping")
	var kept: bool = false
	var apart: float = 0.0
	while true:
		for b in blocks:
			_tick(b, 1)
		if u._order_response_timer <= 0.0:
			break   # the march has reached the men this tick
		kept = kept or u.keeps_relationally(32)
		for i in range(32):
			apart = maxf(apart, u._sim_soldier_pos[i].distance_to(blocks[0]._sim_soldier_pos[i]))
	assert_false(kept, "the block stays on the slot grid while the march is on its way")
	assert_true(apart < 0.001, "and its men move as a block that never keeps (%.4f wu apart)" % apart)
	var dest: Vector2 = u.move_target
	var m: Dictionary = _march(u)
	assert_true(m["kept"] and m["ended"] > 0, "then the men keep on each other to the end of the march")
	_check_halted(u, dest, "after the side-step")


func test_a_march_order_replaces_the_guide_s_path() -> void:
	var u := _block(22)
	u.guide_path = PackedVector2Array([u.position + Vector2(0.0, 300.0)])
	_tick(u, 60)
	var dest: Vector2 = u.position + Vector2(-60.0, 60.0)
	_order(u, dest)
	u.start_order_response()
	assert_true(u.guide_path.is_empty(), "the order drops what was left of his path")
	assert_true(_march(u)["ended"] > 0, "he walks the march")
	_tick(u, 240)
	_check_halted(u, dest, "and stays on it, not walking his old path again")


func test_a_march_after_a_reform_goes_to_the_guide() -> void:
	# The default reform before a move (Battle._apply_order_cmd): the order holds a reform step
	# and then the march, the reform on the slot grid and the march on the guide.
	var u := _block(13)
	u.reform_before_move = true
	var dest: Vector2 = u.position + Vector2(0.0, 150.0)
	var order: Order = Order.new_move(dest)
	var reform: Order = Order.new_move(dest)
	reform.phase = Order.Phase.REFORM
	reform.reform_timer = Unit.REFORM_DURATION
	reform.parent = order
	var march: Order = Order.new_move(dest)
	march.parent = order
	order.children = [reform, march]
	order._active_child = 0
	u.current_order = order
	u.start_order_response()
	var reformed_on_grid: bool = true
	var on_guide: bool = false
	for _s in range(MARCH_STEPS):
		if u.active_leaf() == reform:
			reformed_on_grid = reformed_on_grid and not u.keeps_relationally(32)
		on_guide = on_guide or u.marches_on_guide()
		_tick(u, 1)
	assert_true(reformed_on_grid, "the reform holds on the slot grid")
	assert_true(on_guide, "the march after it goes to the guide")
	_check_halted(u, dest, "after a reform")


func test_a_cancelled_march_leaves_the_guide_standing() -> void:
	var u := _block(8)
	_order(u, u.position + Vector2(0.0, 150.0))
	u.orders.append(u.current_order)
	_tick(u, 120)
	u.cancel_order_at(0)
	_tick(u, 240)
	var fastest: float = 0.0
	for i in range(u.soldiers):
		fastest = maxf(fastest, u._sim_body_vel[i].length())
	assert_true(u.keeps_relationally(u.soldiers), "the men keep on each other with no order")
	assert_true(fastest < 0.5, "and stand once the guide does (fastest %.3f wu/s)" % fastest)
	assert_true(u.position.y < 200.0 + 150.0 - 18.0, "short of the cancelled destination")


func test_a_guide_falling_mid_march_hands_the_order_to_the_next_file_leader() -> void:
	var u := _block(9)
	var dest: Vector2 = u.position + Vector2(0.0, 150.0)
	_order(u, dest)
	_tick(u, 120)
	var old_file: int = u._sim_soldier_file[_guide(u)]
	u._sim_soldier_hp[_guide(u)] = 0.0
	SoldierKeepingGuide.pass_on(u)
	SoldierMelee.reap(u, null)
	assert_eq(u.soldiers, 31, "setup: the guide fell")
	assert_ne(u._sim_soldier_file[_guide(u)], old_file, "the next file's leader is guide")
	var m: Dictionary = _march(u)
	assert_true(m["kept"] and m["ended"] > 0, "he walks the march to its end")
	_check_halted(u, dest, "after the guide fell")


func test_the_man_who_takes_the_role_from_a_fallen_guide_waits_for_nobody() -> void:
	var u := _block(9)
	_order(u, u.position + Vector2(0.0, 150.0))
	_tick(u, 60)
	u.guide_awaits_right = true   # as with a reserve's file on its way up
	u._sim_soldier_hp[_guide(u)] = 0.0
	SoldierMelee.reap(u, null)
	assert_false(u.guide_awaits_right, "the wait was the fallen man's")
	var file: int = u.keep_guide_file
	assert_gt(file, -1, "setup: the role passed to another file")
	_tick(u, 60)
	assert_eq(u.keep_guide_file, file, "and he leads on")


func test_a_guide_falling_while_an_order_is_on_its_way_hands_on_what_he_holds() -> void:
	var u := _block(23)
	_order(u, u.position + Vector2(0.0, 200.0))
	_tick(u, 120)
	var dest: Vector2 = u.position + Vector2(0.0, 90.0)
	_order(u, dest)
	u.start_order_response()
	_tick(u, 3)
	var held: Vector2 = u._guide_held_route[0]
	var old_file: int = u._sim_soldier_file[_guide(u)]
	u._sim_soldier_hp[_guide(u)] = 0.0
	SoldierMelee.reap(u, null)
	assert_ne(u._sim_soldier_file[_guide(u)], old_file, "setup: the next file's leader is guide")
	var moved: Vector2 = u._guide_held_route[0] - held
	assert_true(absf(moved.y) < 0.01 and absf(absf(moved.x) - u.file_pitch_wu()) < 0.5,
			"what the guide held moves one interval across the front to the new guide (%s)" % moved)
	assert_true(_march(u)["ended"] > 0, "who walks the march")
	_check_halted(u, dest, "after the guide fell in the delay")


func test_the_guide_s_role_passes_whatever_the_block_did_this_tick() -> void:
	# The role passes from a strike's reap, which can come before the block's own tick clears what
	# it did last tick: a block that moved by its own hand, or stands on the slot grid, still hands
	# the role on.
	var u := _block(24)
	u._moved_last_frame = true
	assert_false(u.keeps_relationally(32), "setup: the block does not keep on its men this tick")
	var old_file: int = u._sim_soldier_file[_guide(u)]
	u._sim_soldier_hp[_guide(u)] = 0.0
	SoldierMelee.reap(u, null)
	assert_ne(u._sim_soldier_file[_guide(u)], old_file, "the next file's leader is guide")


func test_the_readout_counts_only_the_men_s_own_motion() -> void:
	# A block whose slot grid lagged its men (the drift law) and then keeps on them: the readout
	# jumps `position` onto the men, but they stand, so the block's speed reads zero.
	var u := _block(10)
	u.position += Vector2(3.0, 0.0)
	SoldierBodies.couple(u, DT)
	assert_true(u.position.distance_to(u.explicatio_grid_position()) < 0.001, "setup: read off the men")
	assert_true(u._current_speed < 0.01 and u._approach_velocity.length() < 0.01,
			"the jump onto the men is no speed (%.2f wu/s)" % u._current_speed)


func test_a_move_of_the_unit_s_own_moves_the_block_on_the_slot_grid() -> void:
	# An advance on sight, a skirmisher's kiting, a chase or a charge's peel-back move the unit by
	# _move_to with no order and no march: the block then runs on the slot grid, and its men are
	# not read back onto where they stood.
	var u := _block(11)
	var start: Vector2 = u.position
	for _s in range(60):
		u._move_to(start + Vector2(0.0, 100.0), DT, true)
		assert_false(u.keeps_relationally(32), "the move is on the slot grid")
		SoldierBodies.step(u, DT)
		SoldierBodies.couple(u, DT)
	assert_true(u.position.y > start.y + 10.0, "and the block moves (%.2f wu)" % (u.position.y - start.y))


func test_a_keeping_block_does_not_coast() -> void:
	var u := _block(12)
	u._current_speed = 20.0
	u._approach_velocity = Vector2(0.0, 20.0)
	var at: Vector2 = u.position
	u._tick_idle_coast(DT)
	assert_eq(u.position, at, "its position is read off the men, not coasted")


func test_only_a_plain_march_or_a_block_standing_unordered_keeps() -> void:
	var u := _block(4)
	assert_true(u.keeps_relationally(32) and u.stands_unordered(), "a block with no order keeps")
	_order(u, u.position + Vector2(0.0, 150.0))
	assert_true(u.keeps_relationally(32) and u.marches_on_guide(), "as does a plain march")
	var march: Order = u.current_order
	u.ordered_facing = u.facing
	assert_false(u.keeps_relationally(32), "a side-step or back-step holds its facing on the grid")
	u.ordered_facing = Vector2.ZERO
	u.deploy_facing = Vector2.RIGHT
	assert_false(u.keeps_relationally(32), "as does a march with a facing to take up on arrival")
	u.deploy_facing = Vector2.ZERO
	u._withdrawal_peeling = true
	assert_false(u.keeps_relationally(32), "and a fighting withdrawal's peel")
	u._withdrawal_peeling = false
	for mode in [Unit.ORDER_MARCH_TO_CONTACT, Unit.ORDER_CHASE, Unit.ORDER_SKIRMISH]:
		u.order_mode = mode
		assert_false(u.keeps_relationally(32), "a march in stance %d acts on what it meets" % mode)
	u.order_mode = Unit.ORDER_HOLD
	assert_true(u.keeps_relationally(32), "a march in hold stance goes to the guide")
	u.order_mode = 0
	var enemy: Unit = Unit.new()
	add_child_autofree(enemy)
	u.target_enemy = enemy
	assert_false(u.keeps_relationally(32), "a block closing with an enemy is on the grid")
	u.target_enemy = null
	# A reform before the march: the order holds a reform leaf and the march, with no march yet.
	u.has_move_target = false
	u.state = Unit.State.IDLE
	u.current_order = Order.new_combo([Order.new_about_face(), march] as Array[Order])
	assert_false(u.keeps_relationally(32), "an order in steps runs on the grid")
	u.current_order = Order.new_support(99)
	u.support_target = enemy
	assert_false(u.keeps_relationally(32), "as does a support order")
	u.current_order = null
	assert_false(u.keeps_relationally(32), "and a friend to support with no order")
	u.support_target = null
	u.state = Unit.State.FIGHTING
	assert_false(u.keeps_relationally(32), "and a fight")
	u.state = Unit.State.IDLE
	assert_true(u.keeps_relationally(32), "a block standing with nothing to do keeps again")
	assert_eq(u.guide_route(_guide(u)), u.guide_path, "and the guide walks his own path")


## Gives `u` a route of plain march legs to `points` in turn, the second and later queued behind
## the first, as a waypoint route queues them; `modes` sets each queued leg's stance.
func _route(u: Unit, points: Array[Vector2], modes: Array[int] = [], gait: int = Unit.GAIT_WALK) -> void:
	_order(u, points[0], gait)
	u.orders.clear()
	u.orders.append(u.current_order)
	for k in range(1, points.size()):
		var leg := Order.new_move(points[k], modes[k - 1] if k - 1 < modes.size() else 0, gait)
		u.orders.append(leg)


## Marches `u` on its route until its first leg ends (at most MARCH_STEPS ticks) and reads the
## guide then: his speed, and how far he stands from his post at that leg's end.
func _first_leg(u: Unit) -> Dictionary:
	var guide: int = _guide(u)
	var post: Vector2 = u.guide_route(guide)[0]
	for _s in range(MARCH_STEPS):
		_tick(u, 1)
		if u.orders.size() < 2:
			return {"speed": u._sim_body_vel[guide].length(),
					"off": u._sim_soldier_pos[guide].distance_to(post)}
	return {"speed": -1.0, "off": -1.0}


func test_a_route_of_two_legs_is_walked_at_pace() -> void:
	# A route of two legs straight on, as a waypoint route queues them: the guide walks through the
	# first leg's end at his gait (he brakes only for where the route ends, SoldierBodies), the leg
	# ends as he heads on past it (SoldierKeepingGuide.arrived), and the block halts at the second.
	var u := _block(40)
	var dest: Vector2 = u.position + Vector2(0.0, 160.0)
	_route(u, [u.position + Vector2(0.0, 80.0), dest] as Array[Vector2])
	var pace: float = u.walk_speed * u.formation_speed_factor()
	var leg: Dictionary = _first_leg(u)
	assert_true(leg["speed"] > pace - 1.0,
			"he walks through the first leg's end at his gait (%.2f against %.2f)" % [leg["speed"], pace])
	assert_true(leg["off"] >= 0.0 and leg["off"] <= u.guide_reach(),
			"the leg ends as he heads on past its end (%.2f wu off it)" % leg["off"])
	_tick(u, MARCH_STEPS)
	_check_halted(u, dest, "two legs")


func test_a_route_turning_a_corner_is_walked_through_and_halts_in_shape() -> void:
	# The second leg turns half-left: the guide slows for the turn only as far as his body needs
	# (SoldierKeepingGuide.corner_speed), at a walk, a jog and a sprint; the men keep on him.
	_bend(_block(41), 45.0, Unit.GAIT_WALK, "walk")
	_bend(_block(55), 45.0, Unit.GAIT_JOG, "jog")
	_bend(_block(56), 45.0, Unit.GAIT_SPRINT, "sprint")


func test_a_gentle_bend_keeps_most_of_the_gait() -> void:
	# An 8 degree bend: v^2 = 2 a reach / sin(8), with the guide's 9 wu reach and 30 wu/s^2 about
	# 62 wu/s, so a jog and a sprint each keep at least the floor _bend derives from it.
	_bend(_block(57), 8.0, Unit.GAIT_JOG, "jog")
	_bend(_block(58), 8.0, Unit.GAIT_SPRINT, "sprint")


## A route at `gait` of 200 wu straight on, then 160 wu turned `deg` degrees (a right angle or
## less): the guide takes the turn at no less than the speed it allows him (corner_speed, his gait
## at most) times cos(deg), what he keeps along the new leg while he sheds what lies across it
## (turn_first), less what his body's friction (SoldierCollision.apply_kinetic_friction) takes of
## it over the ticks the shedding lasts, v sin(deg) / (a DT) at most, at friction's highest rate
## (a man at a stand), and one tick of his acceleration for the step; and goes no further across
## the new leg's line than one tick's step at his gait. Then the block halts on its end. Returns
## his slowest speed near the turn and his gait.
func _bend(u: Unit, deg: float, gait: int, what: String) -> Dictionary:
	var corner: Vector2 = u.position + Vector2(0.0, 200.0)
	var dest: Vector2 = corner + Vector2.DOWN.rotated(deg_to_rad(deg)) * 160.0
	_route(u, [corner, dest] as Array[Vector2], [], gait)
	var guide: int = _guide(u)
	var route: PackedVector2Array = u.guide_route(guide)
	var onto: Vector2 = (route[1] - route[0]).normalized()
	var accel: float = maxf(u.accel, SoldierBodies.BODY_ACCEL_FLOOR)
	var pace: float = u.guide_speed()
	var turn: float = minf(pace, SoldierKeepingGuide.corner_speed(route[0] - u._sim_soldier_pos[guide],
			onto, u.guide_reach(), accel))
	var friction: float = (SoldierCombat.KINETIC_FRICTION_DAMPING + SoldierCombat.KINETIC_FRICTION_STATIONARY_BOOST) \
			/ maxf(0.01, float(u.combat_profile()["mass"]))
	var shed_ticks: int = ceili(turn * sin(deg_to_rad(deg)) / (accel * DT))
	var floor_speed: float = turn * cos(deg_to_rad(deg)) * pow(1.0 - minf(1.0, friction * DT), shed_ticks) \
			- accel * DT
	var side: float = signf(onto.cross(u._sim_soldier_pos[guide] - route[0]))
	var bound: float = _turn_bound(u)
	var slowest: float = INF
	var across: float = 0.0
	for _s in range(MARCH_STEPS):
		_tick(u, 1)
		var p: Vector2 = u._sim_soldier_pos[guide]
		if p.distance_to(route[0]) < 40.0:
			slowest = minf(slowest, u._sim_body_vel[guide].length())
		across = maxf(across, -side * onto.cross(p - route[0]))
	assert_true(slowest >= floor_speed, "%s, %.0f degrees: he takes the turn at %.2f, against %.2f"
			% [what, deg, slowest, floor_speed])
	assert_true(across <= bound, "%s, %.0f degrees: he goes %.2f wu across the new leg's line"
			% [what, deg, across])
	_check_halted(u, dest, "%s, %.0f degrees" % [what, deg])
	return {"slowest": slowest, "gait": pace}


func test_a_leg_that_will_not_march_on_the_guide_is_halted_for() -> void:
	# The queued leg advances to contact, so it acts on what it meets rather than going to the
	# guide: the guide halts at the end of the leg before it.
	var u := _block(42)
	_route(u, [u.position + Vector2(0.0, 80.0), u.position + Vector2(0.0, 160.0)] as Array[Vector2],
			[Unit.ORDER_MARCH_TO_CONTACT] as Array[int])
	assert_eq(u.guide_route(_guide(u)).size(), 1, "his route ends at the leg before it")
	var leg: Dictionary = _first_leg(u)
	assert_true(leg["speed"] >= 0.0 and leg["speed"] < 1.0,
			"he halts at that leg's end (%.2f wu/s)" % leg["speed"])


func test_a_leg_that_will_not_march_on_the_guide_is_not_walked_with_the_one_before() -> void:
	# A leg advancing to contact ends 3 wu on from the leg before, within the guide's reach, and a
	# plain leg follows: the guide halts for it, and it is not retired with the leg before as a
	# point within his reach of a route he walks on through would be.
	var u := _block(69)
	var end: Vector2 = u.position + Vector2(0.0, 80.0)
	_route(u, [end, end + Vector2(3.0, 0.0), end + Vector2(0.0, 80.0)] as Array[Vector2],
			[Unit.ORDER_MARCH_TO_CONTACT] as Array[int])
	for _s in range(MARCH_STEPS):
		_tick(u, 1)
		if u.orders.size() < 3:
			break
	assert_eq(u.orders.size(), 2, "only the first leg is retired")
	assert_eq(u.current_order.order_mode, Unit.ORDER_MARCH_TO_CONTACT, "the leg to contact is next")


func test_the_last_leg_the_guide_walks_is_not_retired_with_the_one_before() -> void:
	# A plain leg ends 3 wu on from the leg before, within the guide's reach, and a leg advancing to
	# contact follows: his route ends at that plain leg's end, so he walks to it and halts, and it
	# is not retired with the leg before.
	var u := _block(72)
	var end: Vector2 = u.position + Vector2(0.0, 80.0)
	_route(u, [end, end + Vector2(3.0, 0.0), end + Vector2(0.0, 80.0)] as Array[Vector2],
			[0, Unit.ORDER_MARCH_TO_CONTACT] as Array[int])
	for _s in range(MARCH_STEPS):
		_tick(u, 1)
		if u.orders.size() < 3:
			break
	assert_eq(u.orders.size(), 2, "only the first leg is retired")
	assert_eq(u.current_order.order_mode, 0, "the plain leg to his route's end is next")


func test_a_leg_end_the_guide_stands_within_reach_of_is_retired_as_he_heads_past_it() -> void:
	# Straight back from a corner, the next point lies 8.9 wu behind where the guide first comes
	# within his 9 wu reach of the corner, farther than that from the corner itself, and a third
	# lies 5 wu on from it, within his reach of the second but not of him: he stands within reach
	# of the corner and the second, so he heads on past both, and past the third, which he reaches
	# with the second, for the point after (SoldierKeepingGuide.step), and all three legs are
	# retired together. Braking along his way, he is out of the second point's reach a tick later,
	# so were its leg, or the third's, left current he would turn back for it.
	var probe := _block(73)
	var corner: Vector2 = probe.position + Vector2(0.0, 100.0)
	_route(probe, [corner, corner + Vector2(0.0, -30.0), corner + Vector2(40.0, -30.0)] as Array[Vector2])
	var guide: int = _guide(probe)
	var post: Vector2 = probe.guide_route(guide)[0]
	var turns_at := Vector2.INF
	for _s in range(MARCH_STEPS):
		_tick(probe, 1)
		if probe._sim_soldier_pos[guide].distance_to(post) <= probe.guide_reach():
			turns_at = probe._sim_soldier_pos[guide]
			break
	# The same block, its route's second point now 8.9 wu behind where he came within reach: the turn
	# at the corner is the same, so he comes to it the same way.
	var u := _block(73)
	var back: Vector2 = turns_at - post + corner + Vector2(0.0, -8.9)
	var on: Vector2 = back + Vector2(0.0, -5.0)
	var dest: Vector2 = back + Vector2(40.0, 0.0)
	_route(u, [corner, back, on, dest] as Array[Vector2])
	var accel: float = maxf(u.accel, SoldierBodies.BODY_ACCEL_FLOOR)
	var passed: PackedVector2Array = u.guide_route(guide).slice(1, 3)
	assert_true(passed[0].distance_to(post) > u.guide_reach(), "the second point lies beyond his reach of the corner")
	var turned_back: int = 0
	var headed_past: bool = false
	for _s in range(MARCH_STEPS):
		_tick(u, 1)
		if u.orders.size() < 4 and not headed_past:
			headed_past = true
			assert_eq(u.orders.size(), 1, "the legs to the second and third points retire with the corner's")
		var s: Dictionary = SoldierKeepingGuide.step(u._sim_soldier_pos[guide], u.guide_route(guide),
				u.guide_reach(), accel)
		if headed_past and s["mark"] in passed:
			turned_back += 1
	assert_eq(turned_back, 0, "having headed past them he never turns back for either")
	_check_halted(u, dest, "past a point within reach")


func test_a_guide_walking_his_own_path_walks_through_its_points_at_pace() -> void:
	# A path of his own (guide_path, as a scenario gives one) is walked the same way as a route of
	# legs: through a point he walks straight on from at his gait, halting only at its end.
	var u := _block(43)
	var guide: int = _guide(u)
	var start: Vector2 = u._sim_soldier_pos[guide]
	u.guide_path = PackedVector2Array([start + Vector2(0.0, 80.0), start + Vector2(0.0, 160.0)])
	var pace: float = u.guide_speed()
	var through: float = -1.0
	for _s in range(MARCH_STEPS):
		_tick(u, 1)
		if through < 0.0 and u.guide_path.size() < 2:
			through = u._sim_body_vel[guide].length()
	assert_true(through > pace - 1.0, "he walks through the first point at his gait (%.2f against %.2f)"
			% [through, pace])
	assert_true(u._sim_soldier_pos[guide].distance_to(start + Vector2(0.0, 160.0)) < SHAPE_TOL,
			"and halts on the last")


## Marches `u` on its route for MARCH_STEPS ticks and reads how far the guide ever went past the
## end of leg `leg` (the first unless given), along that leg, and his speed as the first leg ended
## (-1 if it did not).
func _overrun(u: Unit, leg: int = 0) -> Dictionary:
	var guide: int = _guide(u)
	var route: PackedVector2Array = u.guide_route(guide)
	var post: Vector2 = route[leg]
	var along: Vector2 = (post - (route[leg - 1] if leg > 0 else u._sim_soldier_pos[guide])).normalized()
	var out := {"past": 0.0, "speed": -1.0}
	for _s in range(MARCH_STEPS):
		_tick(u, 1)
		out["past"] = maxf(out["past"], (u._sim_soldier_pos[guide] - post).dot(along))
		if out["speed"] < 0.0 and u.orders.size() < 2:
			out["speed"] = u._sim_body_vel[guide].length()
	return out


## The model's claim for a turn of a quarter or more (SoldierKeepingGuide.corner_speed): the guide
## does not cross the next leg's line before his velocity lies along it, so he goes no further
## than the leg's end. The sim steps in ticks, so he may be up to one tick's step at his gait past
## the moment the claim speaks of: that step is the bound.
func _turn_bound(u: Unit) -> float:
	return u.guide_speed() * DT


## A route of two legs at `gait` with a quarter turn left at the first leg's end: reads the
## overrun past that end and checks it against the model's claim, and that the block halts.
func _quarter_turn(u: Unit, gait: int, what: String) -> float:
	var corner: Vector2 = u.position + Vector2(0.0, 200.0)
	var dest: Vector2 = corner + Vector2(160.0, 0.0)
	_route(u, [corner, dest] as Array[Vector2], [], gait)
	var bound: float = _turn_bound(u)
	var o: Dictionary = _overrun(u)
	assert_true(o["speed"] > 1.0, "%s: he takes the turn without halting (%.2f wu/s)" % [what, o["speed"]])
	assert_true(o["past"] <= bound, "%s: he goes %.2f wu past the corner, against one tick's step %.2f"
			% [what, o["past"], bound])
	_tick(u, MARCH_STEPS)
	_check_halted(u, dest, what)
	return o["past"]


func test_a_quarter_turn_in_the_route_is_taken_at_the_speed_the_guide_can_turn() -> void:
	# The guide carries into the turn only the speed from which his body turns his velocity onto
	# the new leg before he crosses its line (SoldierKeepingGuide.corner_speed, the sim's own
	# modelling), at a walk, a jog and a sprint alike.
	_quarter_turn(_block(44), Unit.GAIT_WALK, "walk")
	_quarter_turn(_block(50), Unit.GAIT_JOG, "jog")
	_quarter_turn(_block(51), Unit.GAIT_SPRINT, "sprint")


func test_a_route_doubling_back_is_halted_for_and_turned_about() -> void:
	# The second leg runs back the way the first came (a shift right-click behind the block): the
	# guide halts at the first leg's end, and the men turn about there and go back facing their way.
	var u := _block(45)
	var end: Vector2 = u.position + Vector2(0.0, 120.0)
	var dest: Vector2 = u.position + Vector2(0.0, 40.0)
	_route(u, [end, dest] as Array[Vector2])
	var o: Dictionary = _overrun(u)
	assert_true(o["speed"] >= 0.0, "the first leg ends")
	assert_true(o["past"] <= _turn_bound(u), "he goes %.2f wu past the first leg's end" % o["past"])
	_check_halted(u, dest, "doubling back", Vector2.UP)


func test_a_sprint_doubling_back_slows_for_the_turn_as_a_walk_does() -> void:
	var u := _block(46)
	var end: Vector2 = u.position + Vector2(0.0, 200.0)
	var dest: Vector2 = u.position + Vector2(0.0, 60.0)
	_route(u, [end, dest] as Array[Vector2], [], Unit.GAIT_SPRINT)
	var o: Dictionary = _overrun(u)
	assert_true(o["speed"] >= 0.0, "the first leg ends")
	assert_true(o["past"] <= _turn_bound(u), "he goes %.2f wu past the first leg's end" % o["past"])


func test_a_waypoint_given_twice_then_a_leg_back_is_braked_for() -> void:
	# The real controls can give the same spot twice (two shift right-clicks on it) and then a leg
	# back: the turn back is braked for as if the spot were given once.
	var u := _block(53)
	var end: Vector2 = u.position + Vector2(0.0, 120.0)
	var dest: Vector2 = u.position + Vector2(0.0, 40.0)
	_route(u, [end, end, dest] as Array[Vector2])
	var o: Dictionary = _overrun(u)
	assert_true(o["past"] <= _turn_bound(u), "he goes %.2f wu past the spot" % o["past"])
	_tick(u, MARCH_STEPS)
	_check_halted(u, dest, "a spot given twice", Vector2.UP)


func test_a_quarter_turn_split_by_a_point_a_tenth_off_the_corner_is_one_quarter_turn() -> void:
	# A second point 0.1 wu past the corner, 70 degrees round, splits the quarter turn into turns
	# of 70 and 20 degrees. The way he comes to that point is not set by the 0.1 wu between them,
	# far under his reach, so it is braked for as the quarter turn it is.
	var u := _block(59)
	var corner: Vector2 = u.position + Vector2(0.0, 200.0)
	var jitter: Vector2 = corner + Vector2.DOWN.rotated(deg_to_rad(-70.0)) * 0.1
	var dest: Vector2 = jitter + Vector2(160.0, 0.0)
	_route(u, [corner, jitter, dest] as Array[Vector2])
	var bound: float = _turn_bound(u)
	var o: Dictionary = _overrun(u)
	assert_true(o["past"] <= bound, "he goes %.2f wu past the corner" % o["past"])
	_check_halted(u, dest, "a split quarter turn")


func test_a_short_last_leg_after_a_turn_is_braked_for_before_the_turn() -> void:
	# A jog through a quarter turn onto a last leg of 12 wu, about his reach: he brakes for it
	# before the turn, and halts on its end, no further past it than one tick's step. The quarter
	# turn's own speed binds here (SoldierKeepingGuide.corner_speed, 23.24 wu/s): steering from
	# where he turns, his reach short of the corner, straight for the leg's end, 53 degrees off his
	# way and 15 wu on, turn_room would allow 26.1.
	_short_leg(_block(47), 90.0, 12.0, Unit.GAIT_JOG, "a quarter turn onto 12 wu")


func test_a_short_leg_after_a_turn_is_braked_for_at_every_gait() -> void:
	# Last legs shorter than the room the turn takes, each needing turn_room: 50 degrees onto 9 wu at
	# each gait, a quarter turn onto 5 wu, and a leg back of 5 wu, under his 9 wu reach, which ends
	# ahead of where he turns.
	_short_leg(_block(60), 50.0, 9.0, Unit.GAIT_WALK, "walk, 50 degrees onto 9 wu")
	_short_leg(_block(61), 50.0, 9.0, Unit.GAIT_JOG, "jog, 50 degrees onto 9 wu")
	_short_leg(_block(62), 50.0, 9.0, Unit.GAIT_SPRINT, "sprint, 50 degrees onto 9 wu")
	_short_leg(_block(63), 90.0, 5.0, Unit.GAIT_WALK, "a quarter turn onto 5 wu")
	_short_leg(_block(64), 180.0, 5.0, Unit.GAIT_WALK, "back 5 wu")


func test_a_point_slipped_aside_of_a_straight_route_is_walked_straight_through() -> void:
	# The same spot clicked twice with a slip, then on straight: a slip within the guide's reach
	# (9 wu) is no turn, and its leg is walked with the one before it, so he walks through at his
	# gait (as _bend derives for a turn of the slip's own angle off the way on, at most one tick of
	# his acceleration short), whether the slip is slight or nearly his reach.
	_slipped(_block(65), 1.5)
	_slipped(_block(66), 6.0)
	_slipped(_block(67), 8.5)


## A route of 100 wu on, a point `slip` wu aside of its end, and 100 wu on from the end: the
## guide walks through at his gait, and the block halts at the end.
func _slipped(u: Unit, slip: float) -> void:
	var spot: Vector2 = u.position + Vector2(0.0, 100.0)
	var dest: Vector2 = spot + Vector2(0.0, 100.0)
	_route(u, [spot, spot + Vector2(slip, 0.0), dest] as Array[Vector2])
	var guide: int = _guide(u)
	var post: Vector2 = u.guide_route(guide)[0]
	var pace: float = u.guide_speed()
	var accel: float = maxf(u.accel, SoldierBodies.BODY_ACCEL_FLOOR)
	var slowest: float = INF
	for _s in range(MARCH_STEPS):
		_tick(u, 1)
		if u._sim_soldier_pos[guide].distance_to(post) < 20.0:
			slowest = minf(slowest, u._sim_body_vel[guide].length())
	assert_true(slowest >= pace * cos(atan(slip / 100.0)) - accel * DT,
			"a %.1f wu slip: he walks through at %.2f against his gait %.2f" % [slip, slowest, pace])
	_check_halted(u, dest, "a %.1f wu slip" % slip)


func test_two_turns_a_leg_apart_are_each_taken_as_the_model_claims() -> void:
	# Two turns with a short leg between, a little over the guide's 9 wu reach: he comes to the
	# second along the way he steers from where he turns at the first. The worst of 384 such
	# routes (turns of 30 to 120 degrees, then 30 to 135 either way, legs of 10 to 20 wu, at each
	# gait): 30 degrees, 15 wu, then 60 back, 0.23 wu across; and a quarter turn onto 10 wu, then
	# 135 back across it.
	for c in [[70, 30.0, 15.0, -60.0, "30 degrees, 15 wu, 60 back"],
			[71, 90.0, 10.0, -135.0, "a quarter turn, 10 wu, 135 back"]]:
		var u := _block(c[0])
		var o: Dictionary = _chain(u, c[1], c[2], c[3], -1)
		assert_true(o["across"] <= o["bound"], "%s: he goes %.2f wu across a leg's line, against %.2f"
				% [c[4], o["across"], o["bound"]])
		assert_true(o["past"] <= o["bound"], "%s: he goes %.2f wu past the end, against %.2f"
				% [c[4], o["past"], o["bound"]])
		_check_halted(u, o["dest"], c[4])


## A route at `gait` of 100 wu on, `mid` wu turned `first` degrees, then 60 wu turned `second`
## degrees more. Returns {"across", "past", "bound", "dest"}: how far the guide goes across the
## line of the leg he turns onto at each corner, beyond it from where he turns there, while he
## walks that leg (the model's claim, SoldierKeepingGuide.corner_speed); how far past the end
## (_past); and one tick's step at his gait.
func _chain(u: Unit, first: float, mid: float, second: float, gait: int) -> Dictionary:
	var way: Vector2 = Vector2.DOWN.rotated(deg_to_rad(first))
	var c1: Vector2 = u.position + Vector2(0.0, 100.0)
	var c2: Vector2 = c1 + way * mid
	var dest: Vector2 = c2 + way.rotated(deg_to_rad(second)) * 60.0
	_route(u, [c1, c2, dest] as Array[Vector2], [], gait)
	var guide: int = _guide(u)
	var route: PackedVector2Array = u.guide_route(guide)
	var reach: float = u.guide_reach()
	var bound: float = _turn_bound(u)
	var across: float = 0.0
	var past: float = 0.0
	var leg: int = -1   # the corner he has turned at last
	var side: float = 0.0
	for _s in range(MARCH_STEPS):
		_tick(u, 1)
		var p: Vector2 = u._sim_soldier_pos[guide]
		while leg < 1 and p.distance_to(route[leg + 1]) <= reach:
			leg += 1
			side = signf((route[leg + 1] - route[leg]).cross(p - route[leg]))
		if leg < 0:
			continue
		var onto: Vector2 = (route[leg + 1] - route[leg]).normalized()
		across = maxf(across, -side * onto.cross(p - route[leg]))
		if leg == 1:
			past = maxf(past, _past(p, route[1], route[2], Vector2.ZERO))
	return {"across": across, "past": past, "bound": bound, "dest": dest}


func test_a_hairpin_is_walked_to_its_end() -> void:
	# On 100 wu, 150 degrees back onto 10 wu, then a quarter turn onto 40 wu. From where he turns at
	# the first corner, his 9 wu reach short of it, the leg back ends 5.0 wu off and 86 degrees off
	# his way, within his reach, and he walks on from it: no room to brake in after that turn
	# (SoldierKeepingGuide.turn_room), so the law asks him to stand there (conservative, the sim's
	# own modelling). He does not stall: he walks the route to its end and goes no further past it
	# than one tick's step.
	var u := _block(68)
	var corner: Vector2 = u.position + Vector2(0.0, 100.0)
	var way: Vector2 = Vector2.DOWN.rotated(deg_to_rad(150.0))
	var back: Vector2 = corner + way * 10.0
	var dest: Vector2 = back + way.rotated(deg_to_rad(90.0)) * 40.0
	_route(u, [corner, back, dest] as Array[Vector2])
	var guide: int = _guide(u)
	var route: PackedVector2Array = u.guide_route(guide)
	var reach: float = u.guide_reach()
	var accel: float = maxf(u.accel, SoldierBodies.BODY_ACCEL_FLOOR)
	var into: Vector2 = route[0] - u._sim_soldier_pos[guide]
	var turns_at: Vector2 = route[0] - into.normalized() * reach
	assert_true(turns_at.distance_to(route[1]) < reach, "the leg back ends within his reach of where he turns")
	assert_almost_eq(rad_to_deg(absf(into.angle_to(route[1] - turns_at))), 86.0, 1.0,
			"and under a right angle off his way")
	assert_eq(SoldierKeepingGuide.step(u._sim_soldier_pos[guide], route, reach, accel)["carry"], 0.0,
			"so he may carry nothing into the turn")
	var bound: float = _turn_bound(u)
	var past: float = 0.0
	var on_last: bool = false
	for _s in range(MARCH_STEPS):
		_tick(u, 1)
		on_last = on_last or u._sim_soldier_pos[guide].distance_to(route[1]) <= reach
		if on_last:
			past = maxf(past, _past(u._sim_soldier_pos[guide], route[1], route[2], Vector2.ZERO))
	assert_true(past <= bound, "he goes %.2f wu past the hairpin's end, against %.2f" % [past, bound])
	_check_halted(u, dest, "a hairpin")


## A route at `gait` of 100 wu straight on, then `length` wu turned `deg` degrees and no more:
## the guide goes no further past its end than one tick's step at his gait (_past_end), and the
## block halts there.
func _short_leg(u: Unit, deg: float, length: float, gait: int, what: String) -> void:
	var o: Dictionary = _past_end(u, deg, length, gait)
	assert_true(o["past"] <= o["bound"], "%s: he goes %.2f wu past the end, against one tick's step %.2f"
			% [what, o["past"], o["bound"]])
	_check_halted(u, o["dest"], what)


## Marches `u` as _short_leg lays out and returns {"past", "bound", "dest"}: how far the guide
## goes past the end (_past), from the tick he comes within reach of the corner and heads on; one
## tick's step at his gait; and the destination.
func _past_end(u: Unit, deg: float, length: float, gait: int) -> Dictionary:
	var corner: Vector2 = u.position + Vector2(0.0, 100.0)
	var dest: Vector2 = corner + Vector2.DOWN.rotated(deg_to_rad(deg)) * length
	_route(u, [corner, dest] as Array[Vector2], [], gait)
	var guide: int = _guide(u)
	var route: PackedVector2Array = u.guide_route(guide)
	var reach: float = u.guide_reach()
	var into: Vector2 = (route[0] - u._sim_soldier_pos[guide]).normalized()
	var turns_at: Vector2 = route[0] - into * reach
	var bound: float = _turn_bound(u)
	var past: float = 0.0
	var turned: bool = false
	for _s in range(MARCH_STEPS):
		_tick(u, 1)
		turned = turned or u._sim_soldier_pos[guide].distance_to(route[0]) <= reach
		if turned:
			past = maxf(past, _past(u._sim_soldier_pos[guide], turns_at, route[1], into))
	return {"past": past, "bound": bound, "dest": dest}


## How far `p` lies past `end` for a man steering for it from `from`: once he is past the line
## across that way through it, his whole distance from it, so a miss to the side counts too.
## Steering from the end itself, his way is `into`, the way he came.
func _past(p: Vector2, from: Vector2, end: Vector2, into: Vector2) -> float:
	var way: Vector2 = (end - from).normalized()
	if way == Vector2.ZERO:
		way = into
	return p.distance_to(end) if (p - end).dot(way) > 0.0 else 0.0


func test_a_short_leg_straight_on_is_walked_through() -> void:
	# A last leg straight on, shorter than his reach: a point he walks straight on from costs no
	# reach, so he does not slow for it, only for the end.
	var u := _block(54)
	var mid: Vector2 = u.position + Vector2(0.0, 100.0)
	var dest: Vector2 = mid + Vector2(0.0, 6.0)
	_route(u, [mid, dest] as Array[Vector2])
	var room: float = u.guide_reach() + 6.0
	var accel: float = maxf(u.accel, SoldierBodies.BODY_ACCEL_FLOOR)
	var stop: float = minf(sqrt(2.0 * accel * room), u.guide_speed())
	var o: Dictionary = _overrun(u)
	# Read a tick after he heads on, so one tick of his acceleration is the slack.
	assert_true(o["speed"] >= stop - accel * DT,
			"he walks on through the point at %.2f, braking only for the end (%.2f)" % [o["speed"], stop])
	_tick(u, MARCH_STEPS)
	_check_halted(u, dest, "a short leg straight on")


func test_an_order_that_is_not_a_plain_march_is_halted_for() -> void:
	# An about face, or an order in steps, queued behind the march: neither is a leg the guide walks
	# on into (an about face has no destination at all), so his route ends at the march's end.
	var u := _block(48)
	_route(u, [u.position + Vector2(0.0, 80.0)] as Array[Vector2])
	u.orders.append(Order.new_about_face())
	assert_eq(u.guide_route(_guide(u)).size(), 1, "an about face is not walked on into")
	u.orders[1] = Order.new_combo([Order.new_about_face(), Order.new_move(u.position)] as Array[Order])
	assert_eq(u.guide_route(_guide(u)).size(), 1, "nor an order in steps")
	var leg: Dictionary = _first_leg(u)
	assert_true(leg["speed"] >= 0.0 and leg["speed"] < 1.0,
			"he halts at the march's end (%.2f wu/s)" % leg["speed"])


func test_a_route_held_through_an_order_s_delay_is_walked_through() -> void:
	# A guide walking a route of two legs when a new march comes: through its delay he walks on what
	# he holds, both legs' ends, through the first at his gait, and drops it once passed.
	var u := _block(49)
	var guide: int = _guide(u)
	var start: Vector2 = u._sim_soldier_pos[guide]
	_route(u, [u.position + Vector2(0.0, 80.0), u.position + Vector2(0.0, 200.0)] as Array[Vector2])
	var first: Vector2 = u.guide_route(guide)[0]
	var pace: float = u.walk_speed * u.formation_speed_factor()
	while u._sim_soldier_pos[guide].distance_to(first) > pace * u.order_response_delay * 0.5:
		_tick(u, 1)
	u.orders.clear()
	_order(u, u.position + Vector2(0.0, 40.0))
	u.orders.append(u.current_order)
	u.start_order_response()
	_tick(u, 1)
	assert_eq(u._guide_held_route.size(), 2, "setup: he holds both legs' ends")
	var slowest: float = INF
	for _s in range(_delay_ticks(u) - 1):
		_tick(u, 1)
		slowest = minf(slowest, u._sim_body_vel[guide].length())
	assert_eq(u._guide_held_route.size(), 1, "the end he passed in the delay is dropped")
	assert_true(slowest > pace - 1.0, "he walks through it at his gait (slowest %.2f)" % slowest)
	assert_true(u._sim_soldier_pos[guide].y > start.y, "setup: he has walked")
