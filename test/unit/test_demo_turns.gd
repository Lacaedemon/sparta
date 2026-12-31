extends GutTest
## DemoTurns: the clip check that no man turns his body faster than a man can.

const ROUNDING := DemoDefects.FACING_ROUNDING_DEG
const EAST := [1.0, 0.0]
const SOUTH := [0.0, 1.0]
const WEST := [-1.0, 0.0]


func test_a_block_that_snaps_about_fails_and_says_when() -> void:
	var v: Dictionary = DemoTurns.verdict(3, [0, 4, 8], [[EAST, EAST], [EAST, EAST], [EAST, WEST]], ROUNDING)
	assert_false(v["pass"], "one man about in 4 ticks")
	assert_eq(v["uid"], 3)
	assert_eq(v["worst_tick"], 8, "the tick by which he had turned")
	assert_almost_eq(v["worst"], (180.0 - ROUNDING) * 15.0, 0.1, "his pace, in degrees a second")


func test_a_man_turning_at_a_mans_pace_passes() -> void:
	var v: Dictionary = DemoTurns.verdict(0, [0, 15], [[EAST], [SOUTH]], ROUNDING)
	assert_true(v["pass"], "a quarter turn in a quarter of a second")
	assert_gt(v["worst"], 0.0, "and his pace is given")
	assert_false(DemoTurns.verdict(0, [0, 14], [[EAST], [SOUTH]], ROUNDING)["pass"], "a tick less is too quick")


func test_samples_that_say_nothing_are_passed_over() -> void:
	assert_true(DemoTurns.verdict(0, [0, 30], [[EAST], [WEST]], ROUNDING)["pass"], "time enough to turn about")
	assert_true(DemoTurns.verdict(0, [0, 4], [[EAST, WEST], [WEST]], ROUNDING)["pass"], "a man has fallen")
	assert_true(DemoTurns.verdict(0, [4, 4], [[EAST], [WEST]], ROUNDING)["pass"], "the same tick twice")
	assert_true(DemoTurns.verdict(0, [0, 1], [[[0.0, 0.0]], [WEST]], ROUNDING)["pass"], "he had no facing yet")


func test_the_clip_check_reads_every_mans_facing() -> void:
	assert_has(DemoDefects.EXEMPTABLE_METRICS, "snapped_round")


func test_the_pace_is_the_games_own() -> void:
	assert_almost_eq(DemoTurns.MOST_IN_A_SECOND, rad_to_deg(Unit.CONVERSIO_TURN_RATE), 0.001)


func test_men_snapped_round_by_a_charge_are_caught_on_close_samples() -> void:
	# A troop whose men went from north to south-east in two ticks, and stood so for 36 more.
	var v: Dictionary = DemoTurns.verdict(9, [742, 744, 780],
			[[[0.0, -1.0]], [[0.76, 0.65]], [[0.75, 0.66]]], ROUNDING)
	assert_false(v["pass"], "130 degrees in two ticks")
	assert_eq(v["first_tick"], 744)
