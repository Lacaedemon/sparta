extends GutTest
## A block some of whose men are held up on the march (SoldierBodies.step, SoldierBodies.couple):
## the rest carry the march their block makes, not the one it was ordered to make.

const DT := 1.0 / 60.0
const SPEED := 40.0


## A block on the march, its men on their places.
func _marching_unit() -> Unit:
	var u := Unit.new()
	u.max_soldiers = 60
	add_child_autofree(u)
	u.uid = 1
	u.facing = Vector2.DOWN
	u.position = Vector2.ZERO
	u.state = Unit.State.MOVING
	u.seed_sim_soldiers()
	return u


## March `u` for `ticks`, its last `held` men (the rear of it) standing fast; returns how far ahead of
## their places, along the march, the others stand on the mean at the end.
func _lead_after(u: Unit, held: int, ticks: int) -> float:
	var post: PackedVector2Array = u._sim_soldier_pos.slice(u.soldiers - held)
	for _t in range(ticks):
		u._approach_velocity = Vector2.DOWN * SPEED
		u.position += u._approach_velocity * DT
		SoldierBodies.step(u, DT)
		for i in range(held):
			u._sim_soldier_pos[u.soldiers - held + i] = post[i]
			u._sim_body_vel[u.soldiers - held + i] = Vector2.ZERO
		SoldierBodies.couple(u, DT)
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var lead: float = 0.0
	for i in range(u.soldiers - held):
		lead += (u._sim_soldier_pos[i] - slots[i]).dot(Vector2.DOWN)
	return lead / float(u.soldiers - held)


func test_the_free_men_of_a_block_held_back_do_not_run_on_past_their_places() -> void:
	var u := _marching_unit()
	var lead: float = _lead_after(u, 15, 600)
	gut.p("free men's mean lead with 15 of 60 held: %.2f, block at %s, follow %s, accel %s"
			% [lead, u.position, u._body_follow_vel, u.accel])
	assert_lt(lead, u.soldier_body_radius(), "they keep to their places, within half a man")


## Men behind their places because the grid swung off them, as a turn onto the march does: they are
## walking up to them, and nothing holds them.
func test_men_only_coming_up_to_their_places_take_nothing_off_the_march() -> void:
	const BEHIND := 40.0
	const TICKS := 60
	var u := _marching_unit()
	for i in range(u.soldiers):
		u._sim_soldier_pos[i] -= Vector2.DOWN * BEHIND
		u._sim_body_vel[i] = Vector2.DOWN * SPEED
	var from: Vector2 = u._sim_soldier_pos[0]
	var lead: float = _lead_after(u, 0, TICKS)
	var walked: float = (u._sim_soldier_pos[0] - from).dot(Vector2.DOWN)
	gut.p("men %.0f behind: walked %.1f in %d ticks, lead %.2f, block at %s"
			% [BEHIND, walked, TICKS, lead, u.position])
	assert_gt(walked, SPEED * TICKS * DT, "they make the whole march and gain on their places")


func test_a_block_nobody_holds_marches_as_ordered() -> void:
	var u := _marching_unit()
	var lead: float = _lead_after(u, 0, 600)
	assert_almost_eq(lead, 0.0, u.soldier_body_radius(), "its men on their places")
	assert_gt(u.position.y, SPEED * 600.0 * DT * 0.95, "and it made its march")
