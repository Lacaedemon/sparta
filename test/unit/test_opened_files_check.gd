extends GutTest
## The straying check (DemoDefects, "follow_error") for a block whose files are opened to let a
## relief through, and for one called back while its men are still on their way.

const PITCH := 18.0
const ALL := [true, true, true, true, true]


## Three files of two ranks, their rear rank opened by `aside` to either flank.
func _grid(aside: float = 0.0) -> PackedVector2Array:
	return PackedVector2Array([Vector2(-PITCH, 0.0), Vector2.ZERO, Vector2(PITCH, 0.0),
			Vector2(-PITCH - aside, PITCH), Vector2(0.0, PITCH), Vector2(PITCH + aside, PITCH)])


func _series(rms: Array, far: Array, aside: Array) -> Dictionary:
	return {"ticks": [600, 660, 720, 780, 840], "counts": [24, 24, 24, 24, 24],
			"follow_rms": rms, "follow_far": far, "opened_aside": aside,
			"deal": [[1], [1], [1], [1], [1]], "frontage": [6, 6, 6, 6, 6],
			"formation": ["NORMAL", "NORMAL", "NORMAL", "NORMAL", "NORMAL"],
			"last_reshape_tick": [-1, -1, -1, -1, -1], "last_redeal_tick": [-1, -1, -1, -1, -1],
			"anchor_held": [false, false, false, false, false],
			"motion_ref": {"formation_spacing": PITCH, "file_pitch": PITCH, "rank_pitch": PITCH,
					"jog_speed": 64.0, "back_speed_fraction": 0.5}}


func test_the_men_of_opened_files_follow_the_same_men_farther_off() -> void:
	var closed: PackedVector2Array = _grid()
	var plan: Dictionary = DemoRelations.plan(closed, 1.0, PITCH, PITCH)
	var opened: Dictionary = DemoRelations.opened_offsets(plan, closed, _grid(10.0), 1.0)
	assert_eq(opened["offsets"][3], Vector2(-10.0, PITCH), "the rear man of the left file, to the left of his leader")
	assert_eq(opened["offsets"][4], Vector2(0.0, PITCH), "the middle file stays closed")
	assert_eq(opened["dress_offsets"][3].x, PITCH + 10.0, "and farther from the man he dresses on")
	assert_eq(opened["aside"], 10.0)
	assert_eq(DemoRelations.opened_offsets(plan, closed, _grid(10.0), -1.0)["offsets"][3], Vector2(10.0, PITCH),
			"a mirrored grid's left is the men's right")


func test_with_the_files_closed_nothing_changes() -> void:
	var plan: Dictionary = DemoRelations.plan(_grid(), 1.0, PITCH, PITCH)
	var same: Dictionary = DemoRelations.opened_offsets(plan, _grid(), _grid(), 1.0)
	assert_eq(same["offsets"], plan["offsets"])
	assert_eq(same["dress_offsets"], plan["dress_offsets"])
	assert_eq(same["aside"], 0.0)


func test_men_walking_back_in_after_a_relief_are_not_judged() -> void:
	var series: Dictionary = _series([0.0, 4.0, 15.0, 15.0, 1.0], [0.0, 9.0, 50.0, 45.0, 2.0], [0.0, 50.0, 20.0, 0.0, 0.0])
	assert_eq(DemoDefects.follow_error_mask(series, ALL), [true, true, false, false, true],
			"none of them is farther off than the opened files had put him")


func test_a_block_farther_off_than_its_opened_files_put_it_is_judged() -> void:
	var series: Dictionary = _series([0.0, 4.0, 15.0, 15.0, 1.0], [0.0, 9.0, 70.0, 70.0, 2.0], [0.0, 50.0, 20.0, 0.0, 0.0])
	assert_eq(DemoDefects.follow_error_mask(series, ALL), ALL)


func test_a_block_still_astray_long_after_its_files_closed_is_judged() -> void:
	var series: Dictionary = _series([0.0, 15.0, 15.0, 15.0, 15.0], [0.0, 50.0, 50.0, 50.0, 50.0], [50.0, 0.0, 0.0, 0.0, 0.0])
	assert_eq(DemoDefects.follow_error_mask(series, ALL), [true, false, false, true, true],
			"the walk back in takes %.1f s" % DemoDefects.redeal_timeout(50.0, 64.0))


func test_men_called_back_on_their_way_have_their_time_till_they_no_longer_draw_away() -> void:
	var series: Dictionary = _series([90.0, 6.0, 9.0, 15.0, 5.0], [200.0, 20.0, 30.0, 25.0, 9.0], [0.0, 0.0, 0.0, 0.0, 0.0])
	series["formation"] = ["LOOSE", "TIGHT", "TIGHT", "TIGHT", "TIGHT"]
	assert_eq(DemoDefects.follow_error_mask(series, ALL), [true, false, false, false, true],
			"near their places when the word comes, they still walk on a little and come back")
