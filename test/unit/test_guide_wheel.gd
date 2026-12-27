extends GutTest
## A block whose men keep on each other wheels onto the way it is to march before it steps off
## (GuideWheel): on the leader of the file on the side it turns to, every other man taking his front
## from the man he keeps on.

const DT := 1.0 / 60.0


func _block(files: int, men: int) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = men
	u.frontage_override = files
	add_child_autofree(u)
	u.uid = 1
	u.facing = Vector2.DOWN
	u.position = Vector2(300.0, 200.0)
	u.reform_before_move = false
	u.seed_sim_soldiers()
	u.relational_keeping = true
	_tick(u)
	return u


func _tick(u: Unit) -> void:
	u._physics_process(DT)
	SoldierBodies.step(u, DT)
	SoldierBodies.couple(u, DT)


func _order(u: Unit, points: Array[Vector2]) -> void:
	u.orders.clear()
	for p in points:
		u.orders.append(Order.new_move(p, 0, Unit.GAIT_WALK))
	u.current_order = u.orders[0]
	u.move_target = points[0]
	u.has_move_target = true
	u.state = Unit.State.MOVING


## Marches `u` to the end of its orders and 300 ticks more. "stepped_off" is how far its front was
## off the way it had still to go when its guide first moved a pace, "off" the farthest any man was
## off his place, "fastest" any man's pace, "wheeling" how long its front turned, "kept" whether the
## men kept on each other throughout, "ended" the tick the march was done.
func _march(u: Unit, ticks: int = 3000) -> Dictionary:
	var out := {"stepped_off": INF, "off": 0.0, "fastest": 0.0, "wheeling": 0, "kept": true, "ended": -1}
	_tick(u)
	var guide: int = SoldierKeepingGuide.guide_of(u)
	var from: Vector2 = u._sim_soldier_pos[guide]
	for s in range(ticks):
		var front: Vector2 = u.facing
		u._physics_process(DT)
		if u.has_move_target:
			out["kept"] = out["kept"] and u.keeps_relationally(u.soldiers)
		elif out["ended"] < 0:
			out["ended"] = s
		SoldierBodies.step(u, DT)
		SoldierBodies.couple(u, DT)
		if u.facing != front:
			out["wheeling"] += 1
		if out["stepped_off"] == INF and u._sim_soldier_pos[guide].distance_to(from) > 1.0:
			out["stepped_off"] = rad_to_deg(absf(u.facing.angle_to(u.move_target - u.position)))
		var places: PackedVector2Array = SoldierKeeping.targets(u, u.soldiers)["places"]
		var lead: int = SoldierKeepingGuide.guide_of(u)
		for i in range(u.soldiers):
			out["fastest"] = maxf(out["fastest"], u._sim_body_vel[i].length())
			if i != lead:
				out["off"] = maxf(out["off"], u._sim_soldier_pos[i].distance_to(places[i]))
		if out["ended"] >= 0 and s > out["ended"] + 300:
			break
	return out


func _check(u: Unit, dest: Vector2, m: Dictionary, what: String) -> void:
	assert_gt(m["ended"], 0, "%s: the march ends" % what)
	assert_true(m["kept"], "%s: the men keep on each other all the way" % what)
	assert_lt(m["stepped_off"], 1.0, "%s: the block faces its way when it steps off" % what)
	assert_lt(m["off"], u.rank_pitch_wu() * 0.25, "%s: every man keeps close to his place" % what)
	assert_lt(m["fastest"], u.jog_speed, "%s: nobody has to run" % what)
	assert_lt(u.position.distance_to(dest), 0.5, "%s: it halts on its mark" % what)
	for i in range(u.soldiers):
		if not u._sim_soldier_facing[i].is_equal_approx(u.facing):
			fail_test("%s: man %d faces %s, not the front" % [what, i, u._sim_soldier_facing[i]])
			return


func test_a_block_ordered_off_its_front_faces_its_way_before_it_steps_off() -> void:
	for deg in [45.0, -45.0, 100.0, -20.0]:
		var u := _block(8, 64)
		var dest: Vector2 = u.position + Vector2.DOWN.rotated(deg_to_rad(deg)) * 400.0
		_order(u, [dest])
		_check(u, dest, _march(u), "%d degrees" % deg)


func test_the_block_wheels_on_the_file_leader_of_the_side_it_turns_to() -> void:
	for side in [1.0, -1.0]:
		var u := _block(8, 64)
		var heads := {1.0: SoldierKeepingGuide.guide_of(u)}
		SoldierKeepingGuide.lead_from(u, false)
		heads[-1.0] = SoldierKeepingGuide.guide_of(u)
		SoldierKeepingGuide.lead_from(u, true)
		assert_ne(heads[1.0], heads[-1.0], "setup: two flanks")
		var stood: Vector2 = u._sim_soldier_pos[heads[side]]
		var ran: Vector2 = u._sim_soldier_pos[heads[-side]]
		_order(u, [u.position + Vector2.DOWN.rotated(side * PI / 4.0) * 400.0])
		_tick(u)
		var off: float = 0.0
		while GuideWheel.left(u) != 0.0:
			_tick(u)
			var places: PackedVector2Array = SoldierKeeping.targets(u, u.soldiers)["places"]
			for i in range(u.soldiers):
				if i != heads[side] and i != SoldierKeepingGuide.guide_of(u):
					off = maxf(off, u._sim_soldier_pos[i].distance_to(places[i]))
		assert_lt(off, 1.5, "each man moves with his place as it swings, not after it")
		assert_lt(u._sim_soldier_pos[heads[side]].distance_to(stood), 1.0, "he stands and turns")
		assert_gt(u._sim_soldier_pos[heads[-side]].distance_to(ran), 80.0, "the other flank swings round him")


func test_the_right_hand_man_leads_again_after_a_wheel_to_the_left() -> void:
	var u := _block(8, 64)
	var right: int = SoldierKeepingGuide.guide_of(u)
	_order(u, [u.position + Vector2(300.0, 300.0)])
	_tick(u)
	assert_ne(SoldierKeepingGuide.guide_of(u), right, "the left-hand man leads the wheel")
	_march(u)
	assert_eq(SoldierKeepingGuide.guide_of(u), right, "and the right-hand man the march")


func test_a_route_with_a_corner_is_wheeled_at_the_corner() -> void:
	var u := _block(6, 48)
	var corner: Vector2 = u.position + Vector2(0.0, 200.0)
	var dest: Vector2 = corner + Vector2(-300.0, 0.0)
	_order(u, [corner, dest])
	var m: Dictionary = _march(u)
	_check(u, dest, m, "corner")
	assert_gt(u.facing.dot(Vector2.LEFT), 0.9, "it faces down the second leg")


func test_a_straight_route_is_walked_through_and_a_mark_underfoot_turns_nobody() -> void:
	var u := _block(6, 48)
	_order(u, [u.position + Vector2(0.0, 150.0), u.position + Vector2(0.0, 300.0)])
	assert_eq(_march(u)["wheeling"], 0, "straight on there is nothing to wheel for")
	var close: Vector2 = u.position + Vector2(15.0, 5.0)
	_order(u, [close])
	assert_eq(_march(u)["wheeling"], 0, "nor for a mark on its own ground")
	assert_lt(u.position.distance_to(close), 0.5, "which it still comes to")


func test_told_not_to_wheel_it_marches_obliquely() -> void:
	var u := _block(8, 64)
	u.guide_wheels = false
	var dest: Vector2 = u.position + Vector2(200.0, 200.0)
	_order(u, [dest])
	var m: Dictionary = _march(u)
	assert_eq(m["wheeling"], 0, "its front never turns")
	assert_lt(u.position.distance_to(dest), 0.5, "and it halts on its mark")


func test_a_wheel_s_man_who_falls_hands_it_on() -> void:
	var u := _block(8, 64)
	var dest: Vector2 = u.position + Vector2(-250.0, 250.0)
	_order(u, [dest])
	for _s in range(120):
		_tick(u)
	assert_ne(GuideWheel.left(u), 0.0, "setup: still wheeling")
	u._sim_soldier_hp[SoldierKeepingGuide.guide_of(u)] = 0.0
	SoldierMelee.reap(u, null)
	assert_eq(u.soldiers, 63, "setup: he fell")
	var m: Dictionary = _march(u)
	assert_true(m["kept"] and m["ended"] > 0, "the block wheels and marches on")
	assert_lt(u.position.distance_to(dest), u.file_pitch_wu(), "to its mark, within a file")


func test_each_man_turns_after_the_man_he_keeps_on() -> void:
	var u := _block(8, 64)
	_order(u, [u.position + Vector2(-250.0, 250.0)])
	for _s in range(120):
		_tick(u)
	var k: Dictionary = SoldierKeeping.targets(u, u.soldiers)
	assert_true(u._sim_soldier_facing[k["guide"]].is_equal_approx(u.facing), "the guide faces the block's front")
	for i in range(u.soldiers):
		var on: int = SoldierKeepingPlan.keeps_on(i, k["leaders"], k["dressers"])
		if on != SoldierKeepingPlan.NONE and u._sim_soldier_facing[i].angle_to(u._sim_soldier_facing[on]) <= 0.0:
			fail_test("man %d has turned as far as the man he keeps on" % i)
			return


func test_a_wide_line_wheels_in_shape() -> void:
	var u := _block(24, 96)
	var dest: Vector2 = u.position + Vector2(-400.0, 400.0)
	_order(u, [dest])
	_check(u, dest, _march(u, 4000), "24 files")


func test_a_man_carried_past_the_mark_by_the_wheel_squares_the_block_to_its_way() -> void:
	var front := Vector2.RIGHT
	var ahead: Vector2 = GuideWheel.straight_ahead(front, Vector2(0, 400), Vector2(-60, 340), 40.0)
	assert_gt(front.angle_to(ahead), PI * 0.5, "far from the mark he turns on till his own way runs straight ahead")
	assert_almost_eq(absf(Vector2(-60, 340).dot(ahead.orthogonal())), 40.0, 0.01,
			"with the mark as far aside as his post lies")
	for near: Vector2 in [Vector2(-60, -10), Vector2(-20, 10)]:   # past the rear for him, and nearer than his post is aside
		var square: Vector2 = GuideWheel.straight_ahead(front, Vector2(0, 90), near, 40.0)
		assert_almost_eq(square.x, 0.0, 0.001)
		assert_almost_eq(square.y, 1.0, 0.001)
