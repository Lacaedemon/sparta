extends GutTest
## A block whose men keep on each other falls back by files for a gap (KeepersFallBack): the men drop back together,
## each giving ground before the one ahead of him, and the block begins no wheel till they stand in their places.

const DT := 1.0 / 60.0


func _fallen_back() -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = 60
	u.frontage_override = 10
	add_child_autofree(u)
	u.uid = 1
	u.facing = Vector2.DOWN
	u.position = Vector2(400.0, 300.0)
	u.reform_before_move = false
	u.seed_sim_soldiers()
	u.relational_keeping = true
	_tick(u)
	u.orders.append(Order.new_move(Vector2(400, 1500), 0, Unit.GAIT_WALK))
	u.current_order = u.orders[0]
	u.move_target = Vector2(400, 1500)
	u.has_move_target = true
	u.state = Unit.State.MOVING
	_tick(u)
	FilesFallBack.fall_back(u)
	assert_eq(u.formation_files(60), 5, "setup: five of its ten files have fallen back")
	return u


func _tick(u: Unit) -> void:
	u._physics_process(DT)
	SoldierBodies.step(u, DT)
	SoldierBodies.couple(u, DT)


func test_all_the_men_of_a_file_that_falls_back_give_ground_at_once() -> void:
	var u: Unit = _fallen_back()
	var places: PackedVector2Array = SoldierKeeping.targets(u, 60)["places"]
	var back := PackedFloat32Array()
	for i in range(60):
		if u._sim_soldier_fell_back[i]:
			back.append((u._sim_soldier_pos[i] - places[i]).dot(u.facing))
	assert_eq(back.size(), 30)
	var deep: float = 6.0 * u.rank_pitch_wu()   # the six men of the file they go behind
	for i in range(30):
		assert_almost_eq(back[i], deep, 0.25 * u.rank_pitch_wu(), "he drops back as far as the head of his file")


func test_a_man_who_stands_too_far_forward_is_not_penned_in_by_those_behind_him() -> void:
	var u: Unit = _fallen_back()
	u.guide_way = PackedVector2Array()
	u.has_move_target = false   # the block stands: nobody leaves them behind by marching on
	u.orders.clear()
	u.current_order = null
	u.state = Unit.State.IDLE
	for _t in range(900):
		_tick(u)
	var places: PackedVector2Array = u.soldier_world_slots(60)
	var worst: float = 0.0
	for i in range(60):
		worst = maxf(worst, places[i].distance_to(u._sim_soldier_pos[i]))
	assert_lt(worst, u.file_pitch_wu(), "each has come to his place behind")


func test_it_begins_no_wheel_while_its_files_fall_back() -> void:
	var u: Unit = _fallen_back()
	u.guide_way = PackedVector2Array([Vector2(1000, 900), Vector2(400, 1500)])
	u.guide_way_to = u.move_target
	u.guide_front_mark = Vector2.INF
	assert_true(u.couple_transit_active(60), "setup: they are on their way")
	GuideWheel.step(u, DT)
	assert_eq(GuideWheel.left(u), 0.0, "it keeps its front")
	u.clear_couple_transit()
	GuideWheel.step(u, DT)
	assert_ne(GuideWheel.left(u), 0.0, "and wheels once they stand in their places")
