extends GutTest
## SoldierBodies.step's arrival clamp and a man's steer (Unit._sim_steer: a crowding friendly's
## push, or a fighting man's standoff, press or give-ground bias). The clamp stops a man coasting
## past his slot on his own arrival speed; the steer is no arrival speed either way. A steer away
## from his slot that he has not yet reached is no run onto it, and a steer that carries him toward
## and through it is a push, not an arrival, so it is not stopped there.

const DT := 1.0 / 60.0
const PUSH: float = SoldierSteering.STEER_STRENGTH


## A one-man unit standing idle where it was seeded; returns it with its man on his slot.
func _man() -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = 1
	add_child_autofree(u)
	u.uid = 41
	u.position = Vector2(300.0, 200.0)
	u.seed_sim_soldiers()
	for _t in range(30):   # settle on his slot
		u._sim_steer.fill(Vector2.ZERO)
		SoldierBodies.step(u, DT)
	return u


## Steered east at PUSH from a stand `off` wu west of his slot, tick by tick until he first stands
## on or past it: his speed east as that tick left him, and how far past his slot he stands.
func _pushed_through(off: float) -> Vector2:
	var u := _man()
	var slot: Vector2 = u._sim_soldier_pos[0]
	u._sim_soldier_pos[0] = slot - Vector2(off, 0)
	u._sim_body_vel[0] = Vector2.ZERO
	for _t in range(600):
		u._sim_steer[0] = Vector2(PUSH, 0)
		SoldierBodies.step(u, DT)
		if u._sim_soldier_pos[0].x >= slot.x:
			return Vector2(u._sim_body_vel[0].x, u._sim_soldier_pos[0].x - slot.x)
	return Vector2(NAN, NAN)


func test_a_steer_through_his_slot_is_a_push_not_stopped_on_it() -> void:
	var at: Vector2 = _pushed_through(2.0)
	assert_false(is_nan(at.x), "precondition: the steer carries him up to his slot")
	assert_gt(at.x, 0.0, "the tick he reaches his slot, he still goes on east with the push")


func test_a_steer_away_from_his_slot_is_reached_at_his_own_acceleration() -> void:
	var u := _man()
	var slot: Vector2 = u._sim_soldier_pos[0]
	u._sim_soldier_pos[0] = slot + Vector2(0.5, 0)   # a hair off it, east
	u._sim_body_vel[0] = Vector2.ZERO
	u._sim_steer[0] = Vector2(PUSH, 0)   # steered off east, away from it
	SoldierBodies.step(u, DT)
	var accel: float = maxf(u.accel, SoldierBodies.BODY_ACCEL_FLOOR)   # as SoldierBodies.step reads it
	assert_gt(PUSH, 0.5 / DT, "precondition: read as a run onto his slot, the steer would trip the clamp")
	assert_lte(absf(u._sim_body_vel[0].x), accel * DT + 1e-3,
			"he is not set at the steer at once, but gains it at his acceleration")


## One tick of a man a hair (0.2 wu) ahead of his place in a block marching east at `march` wu/s, who
## goes at `vel` as it starts: the velocity it leaves him.
func _overtaken(march: float, vel: Vector2) -> Vector2:
	var u := _man()
	u._sim_soldier_pos[0] += Vector2(0.2, 0)
	u._approach_velocity = Vector2(march, 0)
	u._body_march_ff_prev = u._approach_velocity   # the march is under way, not setting off
	u._sim_body_vel[0] = vel
	SoldierBodies.step(u, DT)
	return u._sim_body_vel[0]


func test_a_man_knocked_back_against_his_march_turns_round_at_his_own_acceleration() -> void:
	var u := _man()
	var accel: float = maxf(u.accel, SoldierBodies.BODY_ACCEL_FLOOR)
	var march := 22.0
	var back := Vector2(-21.5, 0)
	var friction: float = (SoldierCollision.apply_kinetic_friction(back, u.combat_profile()["mass"],
			0.0, DT) - back).x
	assert_lte(_overtaken(march, back).x, back.x + friction + accel * DT + 1e-3,
			"his place coming up on him from behind does not set him going with it at once")
	assert_almost_eq(_overtaken(march, Vector2(march, 0)).x, march, 2.0 * accel * DT,
			"while a man marching with his place goes on with it")
