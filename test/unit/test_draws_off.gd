extends GutTest
## A troop of horse that draws off from a charge to charge again: it goes back at its riders' own pace
## (DrawsOff), and two riders who block each other may change places on the way (OnHisWay.draws_off).

const TICK := 1.0 / 60.0


## Horse in rows, facing down the field.
func _troop(men: int = 24) -> Unit:
	var u := Unit.new()
	u.is_cavalry = true
	u.max_soldiers = men
	add_child_autofree(u)
	u.position = Vector2.ZERO
	u.facing = Vector2.DOWN
	u.order_mode = Unit.ORDER_CYCLE_CHARGE
	u.seed_sim_soldiers()
	return u


func test_a_troop_goes_back_at_the_pace_its_riders_have_that_way() -> void:
	var u: Unit = _troop()
	u._sim_body_vel.fill(Vector2(0, 30))
	assert_almost_eq(DrawsOff.pace(u, Vector2.DOWN), 30.0, 1e-4, "all of them ride that way")
	assert_eq(DrawsOff.pace(u, Vector2.UP), 0.0, "they still press on the other way")
	assert_almost_eq(DrawsOff.pace(u, Vector2.RIGHT), 0.0, 1e-4, "they ride across it")
	for i in range(12):
		u._sim_body_vel[i] = Vector2.ZERO
	assert_almost_eq(DrawsOff.pace(u, Vector2.DOWN), 15.0, 1e-4, "half of them stand")
	for i in range(12):
		u._sim_soldier_hp[i] = 0.0
	assert_almost_eq(DrawsOff.pace(u, Vector2.DOWN), 30.0, 1e-4, "the dead are not counted")
	u._sim_body_vel = PackedVector2Array()
	assert_eq(DrawsOff.pace(u, Vector2.DOWN), 0.0, "no rider to read")


func test_the_pace_of_the_charge_is_spent_when_the_blow_lands() -> void:
	var u: Unit = _troop()
	var foe := Unit.new()
	foe.team = 1
	foe.max_soldiers = 24
	add_child_autofree(foe)
	foe.position = Vector2(0, u.attack_range + Unit.RADIUS + foe.RADIUS - 2.0)
	u.target_enemy = foe
	u._current_speed = 140.0
	u._sim_body_vel.fill(Vector2(0, 100))
	u._think(TICK)
	assert_true(u._cycle_recharging, "precondition: the blow has landed")
	assert_eq(u._current_speed, 0.0, "its riders have no pace the way back yet")


## Rider `b` has come into his row before rider `a`, whose place lies past him: [a, b] swap only while the
## troop draws off, and then the places go with them.
func test_two_riders_who_block_each_other_change_places_as_they_draw_off() -> void:
	var u: Unit = _troop()
	var places: PackedVector2Array = u.formation_slots(u.soldiers, true, false)
	assert_false(u._effective_file_major_reform(), "precondition: a troop kept by its rows")
	u.hold_row_places()
	var before: PackedInt32Array = u._sim_soldier_row_slot.duplicate()
	var a: int = 0
	var b: int = u.formation_files(u.soldiers)   # behind him in his file
	var way: Vector2 = u.to_slot_frame(PackedVector2Array([Vector2.DOWN]))[0].normalized()
	assert_gt(absf((places[a] - places[b]).normalized().dot(way)), 0.99, "precondition: one file")
	u._sim_soldier_pos[a] = u._sim_soldier_pos[b] - (u._sim_soldier_pos[a] - u._sim_soldier_pos[b]).normalized() \
			* 2.0 * u.soldier_body_radius()
	u._sim_felt.resize(u.soldiers)
	for i in range(u.soldiers):
		u._sim_felt[i] = PackedInt32Array()
	u._sim_felt[a] = PackedInt32Array([b])
	u._sim_felt[b] = PackedInt32Array([a])
	u.state = Unit.State.MOVING
	assert_false(OnHisWay.draws_off(u), "riding in to charge")
	NeighboursTrade.step(u, TICK)
	assert_eq(u._sim_soldier_row_slot, before, "nobody changes on the way in")
	u._cycle_recharging = true
	assert_true(OnHisWay.draws_off(u), "drawing off")
	NeighboursTrade.step(u, TICK)
	assert_eq([u._sim_soldier_row_slot[a], u._sim_soldier_row_slot[b]], [before[b], before[a]], "they change")
	before[a] = u._sim_soldier_row_slot[a]
	before[b] = u._sim_soldier_row_slot[b]
	assert_eq(u._sim_soldier_row_slot, before, "and nobody else does")
	u.state = Unit.State.FIGHTING
	assert_false(OnHisWay.draws_off(u), "not while they fight")
