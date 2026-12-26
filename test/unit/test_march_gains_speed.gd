extends GutTest
## A block on open ground gains speed as fast as its men can (SoldierBodies.step, SoldierBodies.couple):
## its men still getting up to the march do not hold it, and so each other, back.

const DT := 1.0 / 60.0
const SPEED := 60.0
const TICKS := 60


## The speed a lone man has after `ticks` of stepping out at his full acceleration: his own gain, less
## what friction takes.
func _lone_speed(u: Unit, ticks: int) -> float:
	var v := Vector2.ZERO
	for _t in range(ticks):
		v = SoldierCollision.apply_kinetic_friction(v, u.combat_profile()["mass"], 0.0, DT)
		v = v.move_toward(Vector2.DOWN * SPEED, maxf(u.accel, SoldierBodies.BODY_ACCEL_FLOOR) * DT)
	return v.y


## The mean speed of a 60-man block's men `TICKS` after it is sent off from a stand at SPEED, each man
## starting up to `astray` wu ahead of or behind his place, alternately.
func _block_speed(astray: float) -> Array[float]:
	var u := Unit.new()
	u.relational_keeping = false   # a test of the slot grid
	u.max_soldiers = 60
	add_child_autofree(u)
	u.uid = 1
	u.facing = Vector2.DOWN
	u.state = Unit.State.MOVING
	u.seed_sim_soldiers()
	for i in range(u.soldiers):
		u._sim_soldier_pos[i] += Vector2.DOWN * (astray if i % 2 == 0 else -astray)
	for _t in range(TICKS):
		u._approach_velocity = Vector2.DOWN * SPEED
		u.position += u._approach_velocity * DT
		SoldierBodies.step(u, DT)
		SoldierBodies.couple(u, DT)
	var sum: float = 0.0
	for v in u._sim_body_vel:
		sum += v.y
	return [sum / float(u.soldiers), _lone_speed(u, TICKS), maxf(u.accel, SoldierBodies.BODY_ACCEL_FLOOR) * DT]


func test_a_block_in_order_gains_speed_as_fast_as_a_lone_man() -> void:
	var r := _block_speed(0.0)
	gut.p("in order: men %.2f, lone man %.2f, one tick's gain %.2f" % r)
	assert_almost_eq(r[0], r[1], r[2], "within one tick's gain of a man on his own")


## As far astray on the mean as the pursuers of router-anchor-flight-side-1825 are once the block they
## fought breaks (some 13 wu).
func test_a_block_out_of_order_gains_speed_as_fast_as_a_lone_man() -> void:
	for astray: float in [4.5, 9.0, 13.0, 18.0]:
		var r := _block_speed(astray)
		gut.p("%.1f astray: men %.2f, lone man %.2f, one tick's gain %.2f" % [astray, r[0], r[1], r[2]])
		assert_almost_eq(r[0], r[1], r[2], "within one tick's gain of a man on his own (%.1f)" % astray)
