extends "res://addons/gut/test.gd"
## Which pairs of samples the crossing checks read men's routes between (DemoRouteWindows).


func test_a_stretch_ends_at_a_casualty_and_at_a_sample_left_out() -> void:
	var counts: Array = [9, 9, 9, 8, 8, 8, 8, 8]
	var mask: Array = [true, true, true, true, true, false, true, true]
	assert_eq(DemoRouteWindows.stretches(counts, mask), [[0, 1, 2], [3, 4], [6, 7]])


func test_a_sample_on_its_own_is_no_stretch() -> void:
	assert_eq(DemoRouteWindows.stretches([9, 8, 8], [true, true, false]), [])
	assert_eq(DemoRouteWindows.stretches([], []), [])


func test_close_samples_are_read_a_second_apart() -> void:
	var ticks: Array = range(0, 181, 10)
	assert_eq(DemoRouteWindows.ends(range(19), ticks, 1.0), [0, 6, 12, 18])
	assert_eq(DemoRouteWindows.ends(range(19), ticks, 0.5), [0, 3, 6, 9, 12, 15, 18],
			"the window is the caller's to set")


func test_samples_already_a_second_apart_are_read_as_they_are() -> void:
	assert_eq(DemoRouteWindows.ends([2, 3, 4], [0, 1, 100, 160, 400], 1.0), [2, 3, 4])


func test_what_is_left_over_belongs_to_the_last_window() -> void:
	assert_eq(DemoRouteWindows.ends(range(6), [0, 30, 60, 90, 120, 150], 1.0), [0, 2, 5])
	assert_eq(DemoRouteWindows.ends([0, 1, 2], [0, 10, 20], 1.0), [0, 2],
			"a stretch shorter than a window is read from end to end")


func test_crossings_a_few_at_a_time_add_up_beyond_the_worst_window() -> void:
	var met: Array = [{1: 0, 2: 0}, {}, {2: 0, 3: 0}, {4: 1}]
	var ticks: Array = [0, 60, 120, 180, 240]
	assert_almost_eq(DemoRouteWindows.spread(met, range(5), ticks, {0: 10, 1: 4}), 0.1, 0.0001,
			"men 1, 2 and 3 of ten, less the two of the worst window; the one of group 1 is all in one")
	assert_eq(DemoRouteWindows.spread([{1: 0, 2: 0, 3: 0}], [0, 1], ticks, {0: 4}), 0.0,
			"a single window is a transient, however bad")
	assert_eq(DemoRouteWindows.spread(met, range(5), ticks, {0: 10, 1: 4}, 2.0), 0.0,
			"too far apart to add up")


func test_windows_between_samples_far_apart_do_not_add_up() -> void:
	assert_eq(DemoRouteWindows.spread([{1: 0}, {2: 0}], [0, 1, 2], [0, 160, 320], {0: 4}), 0.0)
	assert_eq(DemoRouteWindows.spread([{1: 0}, {2: 0}], [0, 1, 2], [0, 110, 220], {0: 4}), 0.25)
