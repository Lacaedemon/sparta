extends GutTest
## A man whose slot comes up on him from behind as his block marches sets off with his own legs: no
## tick hands him the block's speed (SoldierBodies.step, the landing on a slot).

const DELTA := 1.0 / 60.0
const PACE := 22.0   # a Spearman's walk, the block's march
const TICKS := 420   # seven seconds: he is up to the march in under one, and on his slot soon after


func _block() -> Unit:
	var u: Unit = Unit.new()
	u.relational_keeping = false   # a test of the slot grid
	u.max_soldiers = 12
	add_child_autofree(u)
	u.facing = Vector2.DOWN
	u.position = Vector2.ZERO
	u.seed_sim_soldiers()
	return u


## Man 0 stands still, `ahead` of his slot, while the block marches on at PACE. Each tick the speed he
## gains is what his legs can add, whichever side the slot comes by him on, and he does not set off
## across the march. He comes to his slot, and goes on with it.
func test_a_slot_passing_a_standing_man_gives_him_no_speed() -> void:
	for ahead: Vector2 in [Vector2(0, 0.3), Vector2(0.05, 0.31), Vector2(0.15, 1.0), Vector2(-0.2, 2.0)]:
		var u: Unit = _block()
		u._sim_soldier_pos[0] += ahead
		for i in range(u.soldiers):
			u._sim_body_vel[i] = Vector2.ZERO if i == 0 else Vector2(0, PACE)
		var legs: float = maxf(u.accel, SoldierBodies.BODY_ACCEL_FLOOR) * DELTA
		var gained: float = 0.0   # the most speed he gained in a tick
		var across: float = 0.0
		var was: float = 0.0
		for _t in range(TICKS):
			u._approach_velocity = Vector2(0, PACE)
			SoldierBodies.step(u, DELTA)
			u.position += Vector2(0, PACE) * DELTA   # and the slots with it
			var v: Vector2 = u._sim_body_vel[0]
			gained = maxf(gained, v.length() - was)
			across = maxf(across, absf(v.x))
			was = v.length()
		var off: float = u._sim_soldier_pos[0].distance_to(u.soldier_world_slots(u.soldiers)[0])
		gut.p("from %s ahead: gained %.3f a tick (legs %.3f), across %.3f, ends %.3f off at %s" % [ahead,
				gained, legs, across, off, u._sim_body_vel[0]])
		assert_lte(gained, legs + 1e-3, "he gains no more than his legs add, from %s ahead" % ahead)
		assert_lt(across, 0.1 * PACE, "and does not set off across the march")
		assert_lt(off, 0.1, "he comes to his slot")
		assert_almost_eq(u._sim_body_vel[0], Vector2(0, PACE), Vector2(0.1, 0.1), "and goes on with it")
