extends GutTest
## A man knocked down in the ranks lies where he slid to until he is up, and only then goes to his place
## (FallenMan, SoldierBodies.step).

const DT: float = 1.0 / 60.0


func _block(at: Vector2) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = 12
	add_child_autofree(u)
	u.position = at
	u.frontage_override = 4
	u.seed_sim_soldiers()
	return u


func test_a_man_down_off_his_place_lies_still_until_he_is_up() -> void:
	var u := _block(Vector2(500, 500))
	var place: Vector2 = u._sim_soldier_pos[1]
	var fell_at: Vector2 = place + Vector2(0, -60)
	u._sim_soldier_pos[1] = fell_at
	u._sim_prone[1] = SoldierCombat.PRONE_RISE_TIME
	for _t in range(30):
		SoldierBodies.step(u, DT)
	assert_lt(u._sim_soldier_pos[1].distance_to(fell_at), 0.01, "he lies where he fell")
	assert_gt(u._sim_prone[1], 0.0, "still down")
	for _t in range(300):
		SoldierBodies.step(u, DT)
	assert_eq(u._sim_prone[1], 0.0, "then he gets up")
	assert_lt(u._sim_soldier_pos[1].distance_to(place + Vector2(0, -36)), 1.0,
			"and joins the back of his file, which has closed up over his place")


func test_a_man_struck_off_his_feet_slides_to_a_stop() -> void:
	var u := _block(Vector2(500, 500))
	var from: Vector2 = u._sim_soldier_pos[1]
	u._sim_prone[1] = SoldierCombat.PRONE_RISE_TIME
	u._sim_body_vel[1] = Vector2(0, -60)
	for _t in range(60):
		SoldierBodies.step(u, DT)
	assert_eq(u._sim_body_vel[1], Vector2.ZERO, "he has come to rest")
	assert_almost_eq(from.distance_to(u._sim_soldier_pos[1]),
			60.0 * 60.0 / (2.0 * FallenMan.SLIDE_FRICTION * FallenMan.GRAVITY), 1.0,
			"as far off as the ground let him slide")
