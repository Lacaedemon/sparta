extends GutTest
## PushBackFelt: whom each man felt against him on a tick, kept as his own memory for the next
## (Unit._sim_felt), from which the change of places picks (NeighboursTrade). A man feels a comrade
## of his own unit on his feet that he stopped short of, or whose body touches his once the bodies
## settle; nobody of another unit, and nobody down.

const Crowd = preload("res://scripts/PushBackCrowd.gd")
const TOUCH := 9.0


## A crowd of men standing still at `at`, of groups `groups` (all of one unit unless told), each
## group touching at TOUCH; `down` marks men lying felled.
func _crowd(at: Array, groups: Array = [], down: Array = []) -> Crowd:
	var c := Crowd.new()
	var most: int = 0
	for g in groups:
		most = maxi(most, g)
	for _g in range(most + 1):
		c.add_group(TOUCH, [])
	for k in range(at.size()):
		var g: int = groups[k] if k < groups.size() else 0
		var p: Vector2 = at[k]
		c.add(p, p, Vector2.ZERO, 80.0, 4.0, 1.0, 0, g, true, false, k in down)
	return c


## What `c` noted, as [man, comrade] pairs in the order noted.
func _noted(c: Crowd) -> Array:
	var out: Array = []
	for q in range(0, c.felt_by.size(), 2):
		out.append([c.felt_by[q], c.felt_by[q + 1]])
	return out


## A unit of `n` men, uid `id`, its bodies laid out (Unit._sim_soldier_pos).
func _unit(id: int, n: int) -> Unit:
	var u := Unit.new()
	u.uid = id
	u.max_soldiers = n
	add_child_autofree(u)
	u.seed_sim_soldiers()
	return u


func test_a_man_feels_only_a_comrade_of_his_own_unit_on_his_feet() -> void:
	var c := _crowd([Vector2(0, 0), Vector2(TOUCH, 0), Vector2(0, TOUCH), Vector2(-TOUCH, 0)],
			[0, 0, 1, 0], [3])
	PushBackFelt._note(c, 0, 1)
	assert_eq(_noted(c), [[0, 1]], "a comrade of his own unit: he felt him")
	PushBackFelt._note(c, 0, 2)
	assert_eq(_noted(c), [[0, 1]], "a man of another unit: not noted")
	PushBackFelt._note(c, 0, 3)
	PushBackFelt._note(c, 3, 0)
	assert_eq(_noted(c), [[0, 1]], "a comrade lying felled, or a felled man himself: not noted")


func test_a_man_feels_the_comrade_whose_body_touches_his() -> void:
	var c := _crowd([Vector2(100, 0), Vector2(100 + TOUCH, 0), Vector2(100, TOUCH + 0.01)])
	PushBackFelt._touching(c, PackedInt32Array([0, 1, 0, 2]))
	assert_eq(_noted(c), [[0, 1], [1, 0]], "touching, each felt the other; a hair apart, neither")
	# A thousand from the origin each stands to within ROUNDOFF * 1000, a thousandth: apart by
	# touching and a thousandth, the two are as good as touching.
	var hair := _crowd([Vector2(1000, 0), Vector2(1000 + TOUCH + 1e-3, 0)])
	PushBackFelt._touching(hair, PackedInt32Array([0, 1]))
	assert_eq(_noted(hair), [[0, 1], [1, 0]], "apart by no more than the roundoff of where they stand")


func test_a_man_feels_the_comrade_he_stopped_short_of() -> void:
	var c := _crowd([Vector2(0, 0), Vector2(20, 0), Vector2(40, 0), Vector2(60, 0)])
	var pairs := PackedInt32Array([0, 1, 2, 3])
	PushBackFelt._stopped(c, pairs, PackedByteArray([1, 0, 0, 1]))
	assert_eq(_noted(c), [[0, 1], [3, 2]], "each the comrade he stopped short of, and only him")


func test_each_unit_keeps_its_own_mens_lists_by_index_in_the_unit() -> void:
	var first := _unit(1, 3)
	var second := _unit(2, 4)
	var bodies: Array[Unit] = [first, second]
	assert_eq([first._sim_soldier_pos.size(), second._sim_soldier_pos.size()], [3, 4],
			"precondition: the units field three men and four")
	var c := _crowd([Vector2(0, 0), Vector2(TOUCH, 0), Vector2(50, 0),
			Vector2(200, 0), Vector2(200, TOUCH), Vector2(250, 0), Vector2(300, 0)],
			[0, 0, 0, 1, 1, 1, 1])
	PushBackFelt._note(c, 0, 1)
	PushBackFelt._note(c, 4, 3)   # the second unit's men 1 and 0
	PushBackFelt._note(c, 4, 6)   # its men 1 and 3
	PushBackFelt._note(c, 4, 3)   # felt twice: noted once
	PushBackFelt._scatter(bodies, c)
	assert_eq(first._sim_felt, [PackedInt32Array([1]), PackedInt32Array(), PackedInt32Array()],
			"the first unit's men, by their index in it")
	assert_eq(second._sim_felt, [PackedInt32Array(), PackedInt32Array([0, 3]), PackedInt32Array(),
			PackedInt32Array()], "the second unit's men, by their index in it, each comrade once")


## A man crushed dead in the body contact pass after it noted whom each man felt: the lists close up
## with him, his own list gone, nobody still feeling him, the others renumbered; so does each way to
## a place. Three men touching in a line, a foe stepping into the first, whom the least harm kills.
func test_the_lists_close_up_over_a_man_killed_in_contact() -> void:
	var a := _unit(1, 3)
	var b := _unit(2, 1)
	b.team = 1
	var touch: float = PushBackUnits.same_unit_touch(a)
	var foe: float = a.soldier_body_radius() + b.soldier_body_radius()
	var p := Vector2(500, 500)
	a._sim_soldier_pos = PackedVector2Array([p, p - Vector2(touch, 0), p - Vector2(2.0 * touch, 0)])
	a._sim_body_vel = PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	a._sim_to_place = PackedVector2Array([Vector2(1, 0), Vector2(2, 0), Vector2(3, 0)])
	a._sim_soldier_hp[0] = 1e-9   # any harm kills him
	b._sim_soldier_pos = PackedVector2Array([p + Vector2(foe - 1.0, 0)])
	b._pos_at_step = PackedVector2Array([p + Vector2(foe + 1.0, 0)])
	b._sim_body_vel = PackedVector2Array([Vector2(-60.0, 0)])
	PushBackUnits.resolve([a, b], 1.0 / 60.0)
	assert_eq(a._sim_soldier_hp.size(), 2, "setup: the man the foe stepped into died and was reaped")
	assert_eq(a._sim_felt, [PackedInt32Array([1]), PackedInt32Array([0])],
			"the two left each felt the other, by their new index, and nobody the dead man")
	assert_eq(a._sim_to_place, PackedVector2Array([Vector2(2, 0), Vector2(3, 0)]),
			"and each kept his own way to his place")


func test_whom_the_men_felt_rides_a_snapshot() -> void:
	var u := _unit(5, 3)
	u._sim_felt = [PackedInt32Array([1]), PackedInt32Array([0, 2]), PackedInt32Array()]
	u._sim_held_fast = PackedByteArray([1, 0, 1])
	var d: Dictionary = u.to_snapshot_dict()
	var r := _unit(6, 3)
	r.apply_snapshot_dict(d)
	assert_eq(r._sim_felt, u._sim_felt, "restored, each man felt whom he felt")
	assert_eq(r._sim_held_fast, u._sim_held_fast, "and was held fast or not")
	assert_true(r._sim_felt[1] is PackedInt32Array, "as an index list to a man")


## Bodies seeded afresh have felt nobody: the last bodies' lists go with them.
func test_bodies_seeded_afresh_have_felt_nobody() -> void:
	var u := _unit(9, 3)
	u._sim_felt = [PackedInt32Array([1]), PackedInt32Array([0, 2]),
			PackedInt32Array([1])]
	u._sim_held_fast = PackedByteArray([1, 1, 1])
	u.seed_sim_soldiers()
	assert_eq(u._sim_felt, [], "seeded again, no man has felt anyone")
	assert_eq(u._sim_held_fast, PackedByteArray(), "nor was held fast")


## Who was held fast goes with a join or the far tier; after a tail trim each left reads his own.
func test_who_was_held_fast_goes_with_a_join_or_the_far_tier_and_survives_a_tail_trim() -> void:
	var u := _unit(10, 2)
	u._sim_held_fast = PackedByteArray([0, 1, 1])   # a third man since taken off the tail
	var bodies: Array[Unit] = [u]
	assert_eq(PushBackUnits.gather(bodies).in_press, PackedByteArray([0, 1]), "each his own")
	u.append_soldier_bodies(_unit(11, 1))
	assert_eq(u._sim_held_fast, PackedByteArray(), "a reserve joined: nobody was held fast")
	u._sim_held_fast = PackedByteArray([1, 1, 1])
	TierTransition.demote(u)
	assert_eq(u._sim_held_fast, PackedByteArray(), "gone to the far tier: nor now")


## A reap closes the men's felt lists up over the dead (PushBackFelt.forget), as it closes up the
## force on each man (Unit._sim_compression): each dead man's list goes, every survivor forgets him,
## and a comrade cited above a dead man is renumbered one down for each dead man below him.
func test_a_reap_closes_whom_the_men_felt_up_over_the_dead() -> void:
	var u := _unit(7, 6)
	u._sim_felt = [PackedInt32Array([1, 3, 5]), PackedInt32Array([0, 2]), PackedInt32Array([1, 3]),
			PackedInt32Array([2, 4, 5]), PackedInt32Array([3]), PackedInt32Array([4, 0, 3])]
	u._sim_compression = PackedFloat32Array([10.0, 11.0, 12.0, 13.0, 14.0, 15.0])
	u._sim_held_fast = PackedByteArray([0, 1, 1, 0, 1, 0])
	u._sim_soldier_hp[1] = 0.0
	u._sim_soldier_hp[4] = 0.0
	SoldierMelee.reap(u, null)
	assert_eq(u._sim_soldier_pos.size(), 4, "setup: men 1 and 4 fell and were reaped")
	# The survivors, men 0, 2, 3 and 5, are now men 0 to 3.
	var felt: Array = [PackedInt32Array([2, 3]), PackedInt32Array([2]), PackedInt32Array([1, 3]),
			PackedInt32Array([0, 2])]
	assert_eq(u._sim_felt, felt, "each survivor's comrades, the dead gone and the rest renumbered")
	assert_eq(u._sim_compression, PackedFloat32Array([10.0, 12.0, 13.0, 15.0]),
			"and the force on each survivor is his own")
	assert_eq(u._sim_held_fast, PackedByteArray([0, 1, 0, 0]), "and whether he was held fast")


## On the tick after a reap a man coming in to his place reads the comrade standing on it by that
## comrade's index after the dead man's going (StandsClear.shut_out_of): he felt him, so he finds his
## place taken though the comrade walks on.
func test_after_a_reap_a_man_finds_his_place_taken_by_the_comrade_he_felt() -> void:
	var u := _unit(8, 3)
	u._sim_soldier_pos = PackedVector2Array([Vector2(-500, 0), Vector2(95, 0), Vector2(100, 0)])
	u._sim_body_vel = PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2(50, 0)])
	u._sim_felt = [PackedInt32Array(), PackedInt32Array([2]), PackedInt32Array([1])]
	u._sim_soldier_hp[0] = 0.0
	SoldierMelee.reap(u, null)
	assert_eq(u._sim_soldier_pos.size(), 2, "setup: man 0 fell and was reaped")
	# The survivors are men 0 and 1. Man 0 stands short of his place, on which man 1, off his own and
	# walking on, stands.
	var places := PackedVector2Array([Vector2(100, 0), Vector2(200, 0)])
	var shut: PackedByteArray = StandsClear.shut_out_of(u._sim_soldier_pos, places, TOUCH, 1.0,
			u._sim_felt, u._sim_body_vel)
	assert_eq(shut, PackedByteArray([1, 0]), "he felt the comrade on his place: it is taken")
