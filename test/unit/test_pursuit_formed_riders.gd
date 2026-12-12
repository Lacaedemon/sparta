extends GutTest
## SoldierBodies.couple for a troop some of whose riders ride a rout down: while every rider not
## riding a runner stands in his place, those riders are the troop, and the grid is read off them
## (the front anchor and the turn hold included), not off the riders who ride off.

const TICK := 1.0 / 60.0
const AT := Vector2(500, 500)
const COUNT := 20


## A horse troop of COUNT riders, each standing on his place, facing up.
func _troop() -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = COUNT
	u.team = 1
	u.is_cavalry = true
	add_child_autofree(u)
	u.position = AT
	u.seed_sim_soldiers()
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	for i in range(COUNT):
		u._sim_soldier_pos[i] = slots[i]
	return u


## Rider `i` of `u` rides a runner down along `way`.
func _chase(u: Unit, i: int, way: Vector2) -> void:
	if u._sim_chase_dir.is_empty():
		u._sim_chase_dir.resize(COUNT)
	u._sim_chase_dir[i] = way


func test_a_lone_chaser_does_not_carry_the_formed_riders_grid() -> void:
	var u := _troop()
	_chase(u, COUNT - 1, Vector2.UP)
	u._sim_soldier_pos[COUNT - 1] += Vector2(0, -300)   # he has ridden 300 wu off after a runner
	SoldierBodies.couple(u, TICK)
	assert_almost_eq(u.position.x, AT.x, 0.001, "the grid stays on the riders in their places")
	assert_almost_eq(u.position.y, AT.y, 0.001, "and is not drawn after the rider riding off")


func test_the_grid_moves_with_the_formed_riders_and_not_after_the_chaser_tick_by_tick() -> void:
	var u := _troop()
	var push := Vector2(3, 0)   # a friendly shove on the formed riders, inside a horse's radius
	assert_lt(push.length(), u.soldier_body_radius(), "setup: the shove leaves each on his place")
	var chaser: int = COUNT - 1
	_chase(u, chaser, Vector2.LEFT)
	var last: Vector2 = u.position
	for k in range(60):
		var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
		for i in range(COUNT - 1):
			u._sim_soldier_pos[i] = slots[i] + push   # the shove holds them off by the same 3 wu
		u._sim_soldier_pos[chaser] = AT + Vector2(-5.0 * float(k + 1), 0)   # he rides west at pace
		SoldierBodies.couple(u, TICK)
		var step: Vector2 = u.position - last
		assert_gte(step.x, 0.0, "tick %d: the grid never steps west after the chaser" % k)
		assert_lte(step.length(), push.length() * Unit.FOLLOW_RATE * TICK + 0.0001,
				"tick %d: it steps no further than the formed riders' own follow" % k)
		last = u.position
	assert_gt(u.position.x, AT.x, "over the second it has gone east with the formed riders")


func test_a_troop_with_a_rider_off_his_place_stands_where_all_its_riders_are() -> void:
	var u := _troop()
	_chase(u, COUNT - 1, Vector2.UP)
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	u._sim_soldier_pos[COUNT - 1] = slots[COUNT - 1] + Vector2(0, -300)
	var back := Vector2(40, 0)   # a rider riding back from his chase, 40 wu off his place
	u._sim_soldier_pos[0] = slots[0] + back
	SoldierBodies.couple(u, TICK)
	var drift: Vector2 = (Vector2(0, -300) + back) / float(COUNT)
	assert_almost_eq(u.position.x, AT.x + drift.x, 0.001,
			"no formed body stands: the troop is read off all its riders")
	assert_almost_eq(u.position.y, AT.y + drift.y, 0.001, "the chaser and the returning rider too")


func test_a_troop_in_contact_keeps_its_front_anchor_while_a_front_rider_chases() -> void:
	var u := _troop()
	u._in_enemy_contact = true
	var front: PackedInt32Array = u.position_anchor_indices(COUNT)
	assert_false(front.is_empty(), "setup: a troop in contact anchors on its front")
	var chaser: int = front[0]
	var ahead: Vector2 = u.facing
	_chase(u, chaser, ahead)
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var held := 4.0   # the front riders are held back 4 wu by the enemy they touch
	for i in front:
		u._sim_soldier_pos[i] = slots[i] - ahead * held
	u._sim_soldier_pos[chaser] = slots[chaser] + ahead * 300.0   # he rides on ahead of them
	assert_true(u.position_anchor_indices(COUNT).has(chaser), "setup: the chaser leads the front")
	SoldierBodies.couple(u, TICK)
	var moved: Vector2 = u.position - AT
	assert_gt(-moved.dot(ahead), 0.0, "the grid falls back with the front riders held by the enemy")
	assert_almost_eq(-moved.dot(ahead), held * Unit.FOLLOW_RATE * TICK, 0.0001,
			"at the front's own follow, read off the riders in their places")
	assert_almost_eq(moved.dot(ahead.orthogonal()), 0.0, 0.0001, "and not drawn sideways")
