extends GutTest
## Each man's body comes round to the way he is to face at a man's own pace (BodyTurn), however suddenly
## that way changes; he sees, covers himself and is drawn as his body is turned.

const DT := 1.0 / 60.0


func _make(team: int, at: Vector2, count: int = 24, horse: bool = false) -> Unit:
	var u := Unit.new()
	u.max_soldiers = count
	u.is_cavalry = horse
	u.uid = 1 + team
	u.team = team
	u.facing = Vector2.DOWN
	add_child_autofree(u)
	u.position = at
	SoldierBodies.seed(u)
	return u


## The ticks the men of `u` take to face `to`; none of them may turn faster than his rate on the way.
func _ticks_to_face(u: Unit, to: Vector2) -> int:
	u.set_all_soldier_facing(to)
	for t in range(240):
		var before: PackedVector2Array = u._sim_body_facing.duplicate()
		BodyTurn.step(u, DT)
		if u._sim_body_facing == before:
			return t
		for i in range(before.size()):
			assert_lt(absf(before[i].angle_to(u._sim_body_facing[i])), BodyTurn.rate(u) * DT + 0.0001,
					"man %d turns no faster than he can" % i)
	return -1


func test_foot_turn_about_in_half_a_second_and_horse_in_one() -> void:
	assert_almost_eq(_ticks_to_face(_make(0, Vector2.ZERO), Vector2.UP), 30, 1, "foot")
	assert_almost_eq(_ticks_to_face(_make(0, Vector2.ZERO, 24, true), Vector2.UP), 60, 1, "horse")


func test_a_man_on_the_ground_does_not_turn() -> void:
	var u := _make(0, Vector2.ZERO)
	u._sim_prone[3] = 1.0
	_ticks_to_face(u, Vector2.RIGHT)
	assert_eq(u.soldier_facing(3), Vector2.DOWN, "he lies as he fell")
	assert_eq(u.soldier_facing(4), Vector2.RIGHT, "the man beside him has turned")
	u._sim_prone[3] = 0.0
	BodyTurn.step(u, DT)
	assert_ne(u.soldier_facing(3), Vector2.DOWN, "up again, he turns too")


func test_he_sees_with_his_body_and_not_with_his_order() -> void:
	var u := _make(0, Vector2.ZERO)
	u.set_all_soldier_facing(Vector2.UP)
	assert_eq(u.soldier_facing(0), Vector2.DOWN, "told to turn about, he still looks the old way")
	assert_eq(u.soldier_facing(-1), u.facing, "of a man who is not there, the unit's heading")
	assert_eq(u.soldier_facing(999), u.facing, "of a man who is not there, the unit's heading")


func test_men_who_join_bring_their_own_bodies() -> void:
	var u := _make(0, Vector2.ZERO)
	var other := _make(0, Vector2(0.0, 80.0), 8)
	other.set_all_soldier_facing(Vector2.LEFT)
	BodyTurn.step(other, DT)
	var turning: Vector2 = other.soldier_facing(2)
	u.append_soldier_bodies(other)
	assert_eq(u._sim_body_facing.size(), 32, "one to a man")
	assert_eq(u.soldier_facing(26), turning, "he goes on from where he had turned to")


func test_a_man_with_no_body_of_record_stands_as_he_is_to_face() -> void:
	var u := _make(0, Vector2.ZERO)
	u.set_all_soldier_facing(Vector2.RIGHT)
	u._sim_body_facing.resize(20)
	BodyTurn.step(u, DT)
	assert_eq(u._sim_body_facing.size(), 24, "one to a man")
	assert_eq(u.soldier_facing(22), Vector2.RIGHT, "he stands as he is to face")
	assert_ne(u.soldier_facing(2), Vector2.RIGHT, "and the others go on turning")


func test_a_fallen_man_takes_his_own_body_out() -> void:
	var u := _make(0, Vector2.ZERO)
	u._sim_body_facing[5] = Vector2.LEFT
	u._sim_soldier_hp[5] = 0.0
	SoldierMelee.reap(u, null)
	assert_eq(u._sim_body_facing.size(), 23, "one to a man")
	assert_does_not_have(Array(u._sim_body_facing), Vector2.LEFT, "his went with him")


func test_a_routed_units_heading_is_the_way_its_men_run_and_not_how_they_have_turned() -> void:
	var u := _make(0, Vector2.ZERO)
	u.state = Unit.State.ROUTING
	u.set_all_soldier_facing(Vector2.RIGHT)
	BodyTurn.step(u, DT)
	SoldierBodies._read_router_off_men(u, u.soldiers, DT)
	assert_almost_eq(u.facing.angle(), Vector2.RIGHT.angle(), 0.0001, "the unit heads the way they run")
	assert_ne(u.soldier_facing(0), Vector2.RIGHT, "while their bodies still come round")
	u._sim_soldier_facing.resize(20)
	SoldierBodies._read_router_off_men(u, u.soldiers, DT)
	assert_almost_eq(u.facing.angle(), Vector2.RIGHT.angle(), 0.0001,
			"a man told nothing yet counts as heading with his unit")
