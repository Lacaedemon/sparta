extends GutTest
## A routed man has no place to go to: each tick his step leaves no way to a place for him
## (Unit._sim_to_place empty, SoldierBodies.step), so the push-back's rule of the road reads no
## place for him (PushBackUnits.gather), not the way he last read while his unit stood in order, and
## no place in a file either, so he waits on no man of his old file (PushBackLanes._keeps_behind).
## A reap closes the ways up over a dead man (SoldierMelee.reap), so each survivor keeps his own, and
## bodies seeded or joining afresh read none of the old bodies' ways or force (SoldierBodies.seed,
## Unit.append_soldier_bodies).

const TICK := 1.0 / 60.0
const MEN := 6


## `n` ZERO ways, one to a man.
func _none(n: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(n)
	out.fill(Vector2.ZERO)
	return out


## `n` men of no file, one to a man.
func _no_file(n: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(n)
	out.fill(-1)
	return out


## A formed unit of MEN men that keeps its files on a re-form, man i standing 10 * (i + 1) wu south
## of his place, stepped once. Its men keep on their slots, so each man's way runs to a place of his own.
func _formed() -> Unit:
	var u := Unit.new()
	u.max_soldiers = MEN
	u.relational_keeping = false
	u.file_major_reform_mode = Unit.ReformMode.FILE_MAJOR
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
	var bodies: Array[Unit] = [u]
	var c := PushBackUnits.gather(bodies)
	assert_ne(u._sim_to_place, _none(MEN), "setup: a way to a place he stands off")
	assert_ne(c.file, _no_file(MEN), "setup: formed, the men stand in files")
	u.state = Unit.State.ROUTING
	SoldierBodies.step(u, TICK)
	assert_eq(u._sim_to_place, PackedVector2Array(), "routed, no man has a place to go to")
	c = PushBackUnits.gather(bodies)
	assert_eq(c.place, _none(MEN), "and the push-back reads none")
	assert_eq(c.file, _no_file(MEN), "nor a place in a file")
	u._sim_soldier_hp[2] = 0.0
	SoldierMelee.reap(u, null)
	assert_eq(u._sim_soldier_pos.size(), MEN - 1, "setup: one man fell and was reaped")
	assert_eq(u._sim_to_place, PackedVector2Array(), "after the reap still none")
	SoldierBodies.step(u, TICK)
	assert_eq(u._sim_to_place, PackedVector2Array(), "nor on the next tick")
	c = PushBackUnits.gather(bodies)
	assert_eq(c.place, _none(MEN - 1), "and the push-back reads none, one to a man")
	assert_eq(c.file, _no_file(MEN - 1), "nor a place in a file")


## Bodies seeded afresh, as many as before, read no way to a place nor any force on them: the push-back
## reads no place for them till they step, and the readings of the bodies before them go with them.
func test_bodies_seeded_afresh_read_no_way_nor_force_of_the_bodies_before() -> void:
	var u: Unit = _formed()
	u._sim_compression.resize(MEN)
	u._sim_compression.fill(1.0)
	assert_ne(u._sim_to_place, _none(MEN), "setup: each man read a way to a place he stands off")
	u.seed_sim_soldiers()
	assert_eq(u._sim_soldier_pos.size(), MEN, "setup: as many men stand in their stead")
	assert_eq(u._sim_compression, PackedFloat32Array(), "no force on any man yet")
	var bodies: Array[Unit] = [u]
	var c := PushBackUnits.gather(bodies)
	assert_eq(c.place, _none(MEN), "and the push-back reads no way to a place")
	assert_eq(c.file, _no_file(MEN), "nor a place in a file")


## Two men are taken off the count and two of a reserve join (Unit.append_soldier_bodies), which brings
## the men back to as many as the force and the ways read before: neither is read off the old men.
func test_a_reserve_joining_after_men_are_taken_off_reads_none_of_their_readings() -> void:
	var u: Unit = _formed()
	u._sim_compression.resize(MEN)
	u._sim_compression.fill(1.0)
	assert_eq(u._sim_to_place.size(), MEN, "setup: each man read his way")
	for field in ["_sim_soldier_pos", "_sim_body_vel", "_sim_steer", "_sim_soldier_hp", "_sim_prone",
			"_sim_soldier_stamina", "_sim_soldier_broken", "_sim_soldier_weapon_id",
			"_sim_soldier_shield_id", "_sim_soldier_shield_hold_angle", "_sim_soldier_facing"]:
		var men: Variant = u.get(field)
		if men.size() == MEN:   # the tail trim (SoldierBodies.step), on what it holds for each man
			men.resize(MEN - 2)
			u.set(field, men)
	var reserve := Unit.new()
	reserve.max_soldiers = 2
	add_child_autofree(reserve)
	reserve.position = u.position
	reserve.seed_sim_soldiers()
	u.append_soldier_bodies(reserve)
	assert_eq(u._sim_soldier_pos.size(), MEN, "setup: the reserve has joined")
	assert_eq(u._sim_compression, PackedFloat32Array(), "no force read off the men taken off")
	var bodies: Array[Unit] = [u]
	var c := PushBackUnits.gather(bodies)
	assert_eq(c.place, _none(MEN), "nor a way to a place in the old order")
	assert_eq(c.file, _no_file(MEN), "nor a place in a file till the men step")


## Two routed men who stood in one file: with no place to go to, neither waits on the other, as two
## men of one file with ZERO ways to their places would read (PushBackLanes._keeps_behind).
func test_a_routed_man_waits_on_no_man_of_his_old_file() -> void:
	var u: Unit = _formed()
	var bodies: Array[Unit] = [u]
	var c := PushBackUnits.gather(bodies)
	var y: int = -1
	var o: int = -1
	for i in range(MEN):
		for j in range(MEN):
			if i != j and y < 0 and c.file[i] >= 0 and c.file[i] == c.file[j]:
				y = i
				o = j
	assert_gt(y, -1, "setup: two men of one file")
	u.state = Unit.State.ROUTING
	SoldierBodies.step(u, TICK)
	c = PushBackUnits.gather(bodies)
	assert_false(PushBackLanes._keeps_behind(c, y, o), "he waits on no man of his old file")
	assert_false(PushBackLanes._keeps_behind(c, o, y), "nor does that man wait on him")
	c.file[y] = 0
	c.file[o] = 0
	assert_true(PushBackLanes._keeps_behind(c, y, o) or PushBackLanes._keeps_behind(c, o, y),
			"control: with no place but a file, one would wait on the other")


## Men set up afresh in place of others of the same number have taken no step yet, and come back from no
## rout or chase: what the last men's steps left behind does not pass to them (SoldierBodies.seed).
func test_men_set_up_afresh_take_nothing_over_from_the_last_mens_steps() -> void:
	var u: Unit = _formed()
	for reading in ["_pos_at_step", "_vel_at_step", "_pos_before_wheel", "_sim_rounds"]:
		u.set(reading, _none(MEN))
	for reading in ["_sim_pulling_up", "_sim_riding_back"]:
		var each := PackedByteArray()
		each.resize(MEN)
		each.fill(1)
		u.set(reading, each)
	assert_true(u.shedding_flight(), "setup: the last men slow down from a rout")
	SoldierBodies.seed(u)
	for reading in ["_pos_at_step", "_vel_at_step", "_pos_before_wheel", "_sim_rounds",
			"_sim_pulling_up", "_sim_riding_back"]:
		assert_eq(u.get(reading).size(), 0, reading)
	assert_false(u.shedding_flight(), "the new men have no flight to slow down from")
	assert_false(SoldierPursuitStep.riding_back(u, 0), "nor a chase to ride back from")
