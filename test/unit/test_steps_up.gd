extends GutTest
## The man beside an empty place steps up into it, and the man it was dealt to, who cannot get by him,
## takes his place (StepsUp, as NeighboursTrade.picks has it). Men stand 9 world units apart, body to
## body.

const ON_PLACE: float = 4.5


## Whom each man picks, with `felt` the comrades each felt against him, and every man on his way.
func _picks(here: Array, places: Array, felt: Array, on_place: float = ON_PLACE) -> PackedInt32Array:
	var n: int = here.size()
	var may := PackedByteArray()
	may.resize(n)
	may.fill(1)
	var each: Array = []
	for f in felt:
		each.append(PackedInt32Array(f))
	var files := PackedInt32Array(range(n))
	var ranks := PackedInt32Array()
	ranks.resize(n)
	return NeighboursTrade.picks(PackedVector2Array(here), PackedVector2Array(places), files, ranks,
			each, may, on_place)


func test_the_man_beside_the_gap_steps_up_and_leaves_his_place_to_the_one_who_needs_it() -> void:
	# The first man's place is at the origin. The second stands behind it and the third beside it, both
	# on their places, and he stands outside the corner they make, too close for him to pass between.
	var pick: PackedInt32Array = _picks([Vector2(-9, 8), Vector2(0, 9), Vector2(9, 0)],
			[Vector2.ZERO, Vector2(0, 9), Vector2(9, 0)], [[1], [0], []])
	assert_eq(pick, PackedInt32Array([1, 0, -1]))


func test_nobody_steps_up_where_no_man_may() -> void:
	var pick: PackedInt32Array = _picks([Vector2(-9, 8), Vector2(0, 9)], [Vector2.ZERO, Vector2(0, 9)],
			[[1], [0]], 0.0)
	assert_eq(pick, PackedInt32Array([-1, -1]))


func test_a_man_changes_only_with_one_he_felt() -> void:
	var pick: PackedInt32Array = _picks([Vector2(-9, 8), Vector2(0, 9)], [Vector2.ZERO, Vector2(0, 9)],
			[[], [0]])
	assert_eq(pick[0], -1, "the man coming in felt nobody, so the two do not agree")


func test_he_does_not_step_up_past_a_man_who_stands_nearer_the_gap() -> void:
	# The third man is on the empty place, on his way elsewhere.
	var pick: PackedInt32Array = _picks([Vector2(-9, 8), Vector2(0, 9), Vector2(2, -2)],
			[Vector2.ZERO, Vector2(0, 9), Vector2(2, -30)], [[1], [0], []])
	assert_eq(pick, PackedInt32Array([-1, -1, -1]))


func test_a_man_goes_on_to_a_place_nearer_than_his_comrades() -> void:
	# His own place is nearer him than the settled man's, so he walks in.
	var pick: PackedInt32Array = _picks([Vector2(-6, 0), Vector2(0, 9)], [Vector2.ZERO, Vector2(0, 9)],
			[[1], [0]])
	assert_eq(pick, PackedInt32Array([-1, -1]))


func test_the_settled_man_steps_up_for_the_nearest_gap() -> void:
	# Two men need places on either side of him; the second gap is a little nearer where he stands.
	var pick: PackedInt32Array = _picks([Vector2(-9, 8), Vector2(9, 8), Vector2(0.5, 0)],
			[Vector2(-9, -9), Vector2(9, -9), Vector2.ZERO], [[2], [2], [0, 1]])
	assert_eq(pick[2], 1)
