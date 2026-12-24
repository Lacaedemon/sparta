extends GutTest
## BodyOverlap (tools/benchmark/BodyOverlap.gd): the pair counter behind the benchmark's
## one-tick spawn-staging check.


func _group(team: int, radius: float, points: Array) -> Dictionary:
	var pos := PackedVector2Array()
	for p in points:
		pos.append(p)
	return {"team": team, "radius": radius, "pos": pos}


func test_no_groups_counts_nothing() -> void:
	var r: Dictionary = BodyOverlap.count_pairs([])
	assert_eq(r["bodies"], 0)
	assert_eq(r["foe_pairs"], 0)
	assert_eq(r["friend_pairs"], 0)
	assert_eq(r["foe_max_depth"], 0.0)
	assert_eq(r["friend_max_depth"], 0.0)


func test_bodies_further_apart_than_both_radii_do_not_overlap() -> void:
	var r: Dictionary = BodyOverlap.count_pairs([
		_group(0, 4.0, [Vector2(0, 0)]),
		_group(1, 4.0, [Vector2(8.5, 0)]),
	])
	assert_eq(r["foe_pairs"], 0)
	assert_eq(r["bodies"], 2)


func test_foe_pair_inside_the_radii_sum_counts_with_its_depth() -> void:
	var r: Dictionary = BodyOverlap.count_pairs([
		_group(0, 4.0, [Vector2(0, 0)]),
		_group(1, 4.0, [Vector2(6, 0)]),
	])
	assert_eq(r["foe_pairs"], 1)
	assert_eq(r["friend_pairs"], 0)
	assert_almost_eq(r["foe_max_depth"], 2.0, 0.0001)


func test_friend_pairs_split_from_foe_pairs_within_and_across_units() -> void:
	var r: Dictionary = BodyOverlap.count_pairs([
		_group(0, 4.0, [Vector2(0, 0), Vector2(5, 0)]),
		_group(0, 4.0, [Vector2(0, 7)]),
		_group(1, 4.0, [Vector2(100, 100)]),
	])
	# (0,0)-(5,0) overlap by 3; (5,0)-(0,7) are 8.6 apart, clear; (0,0)-(0,7) are 7 apart, overlap by 1.
	assert_eq(r["friend_pairs"], 2)
	assert_eq(r["foe_pairs"], 0)
	assert_almost_eq(r["friend_max_depth"], 3.0, 0.0001)


func test_each_pair_is_counted_once_across_grid_cells() -> void:
	# Straddles a cell boundary (cell = 2 * radius = 8): the pair is visited from both cells.
	var r: Dictionary = BodyOverlap.count_pairs([
		_group(0, 4.0, [Vector2(7.5, 0)]),
		_group(1, 4.0, [Vector2(8.5, 0)]),
	])
	assert_eq(r["foe_pairs"], 1)


func test_pairs_no_deeper_than_the_minimum_depth_are_touching_not_overlapping() -> void:
	var groups: Array = [
		_group(0, 4.0, [Vector2(0, 0)]),
		_group(1, 4.0, [Vector2(7.9, 0)]),
	]
	assert_eq(BodyOverlap.count_pairs(groups)["foe_pairs"], 1)
	assert_eq(BodyOverlap.count_pairs(groups, 0.5)["foe_pairs"], 0)
	assert_eq(BodyOverlap.count_pairs(groups, 0.05)["foe_pairs"], 1)


func test_a_negative_minimum_depth_is_treated_as_zero() -> void:
	# Two touching discs (centres exactly one diameter apart), and two a little apart in neighbouring
	# grid cells (cell = 2 * radius = 8), which the count does compare: none overlap.
	var groups: Array = [
		_group(0, 4.0, [Vector2(0, 0), Vector2(30, 0)]),
		_group(1, 4.0, [Vector2(8, 0), Vector2(39, 0)]),
	]
	var r: Dictionary = BodyOverlap.count_pairs(groups, -5.0)
	assert_eq(r["foe_pairs"], 0)
	assert_eq(r["friend_pairs"], 0)


func test_no_pair_is_deeper_than_a_minimum_depth_beyond_the_touching_distance() -> void:
	# The deepest two discs can lie is on one spot, 8 deep here.
	var groups: Array = [
		_group(0, 4.0, [Vector2(5, 5)]),
		_group(1, 4.0, [Vector2(5, 5)]),
	]
	assert_eq(BodyOverlap.count_pairs(groups, 7.0)["foe_pairs"], 1, "control: 8 deep is over 7")
	assert_eq(BodyOverlap.count_pairs(groups, 8.0)["foe_pairs"], 0)
	assert_eq(BodyOverlap.count_pairs(groups, 10.0)["foe_pairs"], 0)


func test_mixed_radii_use_their_sum() -> void:
	var r: Dictionary = BodyOverlap.count_pairs([
		_group(0, 3.0, [Vector2(0, 0)]),
		_group(1, 9.0, [Vector2(11, 0)]),
	])
	assert_eq(r["foe_pairs"], 1)
	assert_almost_eq(r["foe_max_depth"], 1.0, 0.0001)
