extends GutTest
## A square's centre follows the men it has in contact (SoldierBodies.couple). When those men all
## stand on one side of it and nobody has moved, the centre stays where it is.

const DELTA: float = 1.0 / 60.0


func _block(team: int, n: int) -> Unit:
	var u: Unit = Unit.new()
	u.team = team
	u.max_soldiers = n
	add_child_autofree(u)
	u.facing = Vector2.DOWN
	return u


## A fighting square of 120 men, each on his own place, and two foes touching its right side.
func _square_pressed_on_its_right() -> Unit:
	var u: Unit = _block(0, 120)
	u.set_formation(Unit.FORMATION_SQUARE)
	u.seed_sim_soldiers()
	u.state = Unit.State.FIGHTING
	u.tick_engaged(DELTA)
	var foe: Unit = _block(1, 2)
	foe.seed_sim_soldiers()
	var right: float = -INF
	for p in u._sim_soldier_pos:
		right = maxf(right, p.x)
	var off: float = u.soldier_body_radius() + foe.soldier_body_radius()
	foe._sim_soldier_pos = PackedVector2Array([Vector2(right + off, -off), Vector2(right + off, off)])
	foe.position = Vector2(right + off, 0.0)
	return u


func test_a_square_pressed_on_one_side_keeps_its_centre_while_its_men_stand() -> void:
	var u: Unit = _square_pressed_on_its_right()
	var engaged: PackedInt32Array = u.position_anchor_indices(u.soldiers)
	assert_between(engaged.size(), 1, u.soldiers / 4, "a few of the square's men are in contact")
	for i in engaged:
		assert_gt(u._sim_soldier_pos[i].x, u.position.x, "man %d of them stands on its right side" % i)
	var before: Vector2 = u.position
	for _t in range(30):
		SoldierBodies.couple(u, DELTA)
	assert_almost_eq(u.position, before, Vector2(0.01, 0.01), "no man has moved, nor has the square")


func test_a_square_follows_its_men_driven_back_on_one_side() -> void:
	var u: Unit = _square_pressed_on_its_right()
	var back := Vector2(-3.0, 0.0)
	for i in u.position_anchor_indices(u.soldiers):
		u._sim_soldier_pos[i] += back
	var before: Vector2 = u.position
	SoldierBodies.couple(u, DELTA)
	assert_almost_eq(u.position, before + back * Unit.FOLLOW_RATE * DELTA, Vector2(0.01, 0.01),
			"the centre follows the men in contact the way they were driven")
