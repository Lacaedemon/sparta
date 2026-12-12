extends GutTest
## DemoChasers.drop: the shape DemoDefects judges is read off the men not riding a runner down.


func test_a_chasing_man_and_the_relations_to_him_are_left_out() -> void:
	var pos: Array = [[0.0, 0.0], [0.0, 10.0], [500.0, -300.0], [0.0, 30.0]]
	var rel: Dictionary = {
		"leaders": [-1, 0, 1, 2], "offsets": [[0, 0], [0, 10], [0, 10], [0, 10]],
		"dress": [-1, -1, -1, -1], "dress_offsets": [[0, 0], [0, 0], [0, 0], [0, 0]],
	}
	var out: Array = DemoChasers.drop(pos, rel, [0, 0, 1, 0])
	assert_eq(out[0], [[0.0, 0.0], [0.0, 10.0], [0.0, 30.0]], "the rider riding off is left out")
	assert_eq(out[1]["leaders"], [-1, 0, DemoRelational.LEADER_DROPPED],
			"a man whose leader rode off follows a man not read, and is no front man")
	assert_eq(out[1]["offsets"], [[0, 0], [0, 10], [0, 10]], "the kept men keep their offsets")
	assert_false(out[1].has("ahead_left_out"), "no man left out lost his leader")


func test_a_man_whose_dropped_leader_was_left_out_stays_left_out() -> void:
	# Man 1 still walks in a drill and rides off besides; man 2, behind him, was left out with
	# him and stays so once he is dropped, and so does man 3 behind man 2.
	var pos: Array = [[0.0, 0.0], [500.0, -300.0], [0.0, 20.0], [0.0, 30.0]]
	var rel: Dictionary = {"leaders": [-1, 0, 1, 2], "offsets": [[0, 0], [0, 10], [0, 10], [0, 10]],
			"following": [0, 1, 0, 0]}
	var out: Array = DemoChasers.drop(pos, rel, [0, 1, 0, 0])
	assert_eq(out[1]["ahead_left_out"], [0, 1, 0], "the man behind the dropped walker is marked")
	assert_eq(DemoRelational.left_out_mask(out[1], 3), PackedByteArray([0, 1, 1]),
			"he and the man behind him stay left out")


func test_a_second_drop_keeps_a_man_already_marked_left_out_ahead() -> void:
	# Man 2 was marked left out ahead by an earlier drop; dropping man 1 must not clear it.
	var pos: Array = [[0.0, 0.0], [500.0, -300.0], [0.0, 20.0]]
	var rel: Dictionary = {"leaders": [-1, -1, DemoRelational.LEADER_DROPPED],
			"offsets": [[0, 0], [0, 0], [0, 10]], "ahead_left_out": [0, 0, 1]}
	var out: Array = DemoChasers.drop(pos, rel, [0, 1, 0])
	assert_eq(out[1].get("ahead_left_out", []), [0, 1], "the earlier mark survives the second drop")
	assert_eq(DemoRelational.left_out_mask(out[1], 2), PackedByteArray([0, 1]), "he stays left out")


func test_the_kept_men_keep_their_own_drill_following_flags() -> void:
	var pos: Array = [[0.0, 0.0], [500.0, -300.0], [0.0, 10.0], [0.0, 20.0]]
	var rel: Dictionary = {"leaders": [-1, 0, 0, 2], "offsets": [[0, 0], [0, 10], [0, 10], [0, 10]],
			"following": [0, 1, 1, 0]}
	var out: Array = DemoChasers.drop(pos, rel, [0, 1, 0, 0])
	assert_eq(out[1]["following"], [0, 1, 0], "each kept man keeps his own flag, renumbered with him")
	rel["following"] = []
	assert_eq(DemoChasers.drop(pos, rel, [0, 1, 0, 0])[1]["following"], [], "no drill under way: none follow")


func test_with_no_chaser_the_men_are_judged_as_they_stand() -> void:
	var pos: Array = [[0.0, 0.0], [0.0, 10.0]]
	var rel: Dictionary = {"leaders": [-1, 0], "offsets": [[0, 0], [0, 10]]}
	var out: Array = DemoChasers.drop(pos, rel, [0, 0])
	assert_eq(out[0], pos)
	assert_eq(out[1], rel)
	assert_eq(DemoChasers.drop(pos, rel, [])[0], pos, "a dump before the field existed reads none")


func test_a_rider_riding_off_and_a_man_still_pulling_up_are_both_off_their_places() -> void:
	assert_eq(DemoChasers.off_place({"chasing": [1, 0, 0], "pulling_up": [0, 0, 1]}), [1, 0, 1])
	assert_eq(DemoChasers.off_place({"chasing": [0, 1]}), [0, 1], "a dump without pull-ups")
	assert_eq(DemoChasers.off_place({}), [], "a dump before either field existed reads none")


func test_a_rider_riding_back_from_a_chase_is_off_his_place() -> void:
	assert_eq(DemoChasers.off_place({"chasing": [0, 0, 0], "riding_back": [0, 1, 0]}), [0, 1, 0])
	assert_eq(DemoChasers.off_place({"riding_back": [1]}), [1], "a dump without the other fields")
