extends GutTest
## A routed man has no place to go to: each tick his step writes his way to his place
## (Unit._sim_to_place) as ZERO (SoldierBodies.step), so the push-back's rule of the road reads no
## place for him (PushBackUnits.gather), not the way he last read while his unit stood in order.
## A reap closes those ways up over a dead man (SoldierMelee.reap), so each survivor keeps his own.

const TICK := 1.0 / 60.0
const MEN := 6


## `n` ZERO ways, one to a man.
func _none(n: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(n)
	out.fill(Vector2.ZERO)
	return out


## A formed unit of MEN men, man i standing 10 * (i + 1) wu south of his place, stepped once.
func _formed() -> Unit:
	var u := Unit.new()
	u.max_soldiers = MEN
	add_child_autofree(u)
	u.seed_sim_soldiers()
	for i in range(MEN):
		u._sim_soldier_pos[i] += Vector2(0, 10 * (i + 1))
	SoldierBodies.step(u, TICK)
	return u


func test_a_reap_closes_the_ways_to_the_mens_places_up_over_the_dead() -> void:
	var u: Unit = _formed()
	var ways: PackedVector2Array = u._sim_to_place.duplicate()
	assert_eq(ways.size(), MEN, "setup: each man of the formed unit read his way")
	for i in range(MEN):
		for j in range(i):
			assert_ne(ways[i], ways[j], "setup: men %d and %d read ways of their own" % [j, i])
		assert_ne(ways[i], Vector2.ZERO, "setup: man %d stands off his place" % i)
	u._sim_soldier_hp[2] = 0.0
	SoldierMelee.reap(u, null)
	assert_eq(u._sim_soldier_pos.size(), MEN - 1, "setup: man 2 fell and was reaped")
	ways.remove_at(2)
	assert_eq(u._sim_to_place, ways, "each survivor keeps his own way, the men above 2 one down")
	var bodies: Array[Unit] = [u]
	assert_eq(PushBackUnits.gather(bodies).place, ways, "and the push-back reads it")


func test_a_routed_man_reads_no_place_to_go_to_and_after_a_reap() -> void:
	var u: Unit = _formed()
	assert_ne(u._sim_to_place, _none(MEN), "setup: a way to a place he stands off")
	u.state = Unit.State.ROUTING
	SoldierBodies.step(u, TICK)
	assert_eq(u._sim_to_place, _none(MEN), "routed, no man has a place to go to")
	var bodies: Array[Unit] = [u]
	assert_eq(PushBackUnits.gather(bodies).place, _none(MEN), "and the push-back reads none")
	u._sim_soldier_hp[2] = 0.0
	SoldierMelee.reap(u, null)
	assert_eq(u._sim_soldier_pos.size(), MEN - 1, "setup: one man fell and was reaped")
	assert_eq(u._sim_to_place, _none(MEN - 1), "after the reap still none, one to a man")
	SoldierBodies.step(u, TICK)
	assert_eq(u._sim_to_place, _none(MEN - 1), "nor on the next tick, one to a man")
	assert_eq(PushBackUnits.gather(bodies).place, _none(MEN - 1), "and the push-back reads none")
