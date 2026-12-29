extends GutTest
## Whom a man of a block whose men keep on each other dresses on: the nearest man toward the guide who
## stands in line (DressOnTheLine).

const PITCH: float = 20.0
const PAST: float = 9.0


## One rank of `n` men, the guide on the right (file 0 is on the left), facing up the field, with the
## men in `moved` shifted. Returns whom each dresses on.
func _dressers(n: int, moved: Dictionary, past: float = PAST) -> PackedInt32Array:
	var bodies := PackedVector2Array()
	var facings := PackedVector2Array()
	var files := PackedInt32Array()
	var ranks := PackedInt32Array()
	for i in range(n):
		bodies.append(Vector2(float(i) * PITCH, 0.0) + (moved.get(i, Vector2.ZERO) as Vector2))
		facings.append(Vector2.UP)
		files.append(i)
		ranks.append(0)
	var keeping: Dictionary = SoldierKeepingPlan.plan(files, ranks)
	assert_eq(keeping["guide"], n - 1, "setup: the guide is on the right")
	return DressOnTheLine.read(bodies, facings, files, ranks, keeping, PITCH, PITCH, past)["dressers"]


func test_in_line_each_dresses_on_the_man_beside_him() -> void:
	assert_eq(_dressers(5, {}), PackedInt32Array([1, 2, 3, 4, -1]))


func test_men_look_past_one_who_is_behind_the_line() -> void:
	assert_eq(_dressers(5, {3: Vector2(0.0, 30.0)}), PackedInt32Array([1, 2, 4, 4, -1]),
			"the man beyond him dresses on the guide, and he himself still does")


func test_men_look_past_one_who_is_before_the_line() -> void:
	assert_eq(_dressers(5, {3: Vector2(0.0, -30.0)}), PackedInt32Array([1, 2, 4, 4, -1]))


func test_men_look_past_several_side_by_side() -> void:
	var back := Vector2(0.0, 30.0)
	assert_eq(_dressers(6, {2: back, 3: back, 4: back}), PackedInt32Array([1, 5, 5, 5, 5, -1]))


func test_a_man_a_little_out_or_shoved_along_the_front_is_still_dressed_on() -> void:
	assert_eq(_dressers(5, {3: Vector2(0.0, 8.0)}), PackedInt32Array([1, 2, 3, 4, -1]))
	assert_eq(_dressers(5, {3: Vector2(-15.0, 0.0)}), PackedInt32Array([1, 2, 3, 4, -1]))


func test_the_tolerance_is_the_callers() -> void:
	assert_eq(_dressers(5, {3: Vector2(0.0, 8.0)}, 4.0), PackedInt32Array([1, 2, 4, 4, -1]))


## Two ranks of five files, the guide on the right, facing up the field, with the men in `moved`
## shifted (0 to 4 are the leaders, 5 to 9 the men behind them). The last of them stand `clear` behind the
## line. Returns where each makes for.
func _makes_for(moved: Dictionary, clear: float = 60.0) -> Array:
	var bodies := PackedVector2Array()
	var facings := PackedVector2Array()
	var files := PackedInt32Array()
	var ranks := PackedInt32Array()
	for i in range(10):
		bodies.append(Vector2(float(i % 5), floorf(i / 5.0)) * PITCH + (moved.get(i, Vector2.ZERO) as Vector2))
		facings.append(Vector2.UP)
		files.append(i % 5)
		ranks.append(floori(i / 5.0))
	var keeping: Dictionary = SoldierKeepingPlan.plan(files, ranks)
	var line: Dictionary = DressOnTheLine.read(bodies, facings, files, ranks, keeping, PITCH, PITCH, PAST)
	keeping["dressers"] = line["dressers"]
	var places: PackedVector2Array = SoldierKeeping.places(bodies, facings, files, ranks, keeping,
			PITCH, PITCH)
	return [DressOnTheLine.up_when_open(places, bodies, facings, files, keeping["leaders"], line, PAST, clear),
			bodies, line]


func test_a_newcomer_behind_his_open_interval_comes_up_into_it() -> void:
	var run: Array = _makes_for({2: Vector2(3.0, 60.0), 7: Vector2(3.0, 60.0)})
	assert_eq(run[0][2], Vector2(2.0 * PITCH, 0.0))


func test_a_newcomer_goes_across_behind_the_line_first() -> void:
	var run: Array = _makes_for({2: Vector2(15.0, 60.0), 7: Vector2(15.0, 60.0)})
	assert_eq(run[0][2], Vector2(2.0 * PITCH, 60.0), "over to his interval, no nearer the line")


func test_one_left_far_behind_comes_up_behind_the_others_as_he_goes_across() -> void:
	var far := Vector2(15.0, 200.0)
	var run: Array = _makes_for({2: far, 7: far})
	assert_eq(run[0][2], Vector2(2.0 * PITCH, 60.0), "over to his interval, and up behind the last of them")
	assert_eq(run[0][7], run[1][2] + Vector2(0.0, PITCH), "his men cover him on the way")
	assert_eq(_makes_for({2: far, 7: far}, 40.0)[0][2].y, 40.0, "as near as the last of them stands")


func test_a_newcomer_waits_till_the_men_on_both_sides_stand_in_their_places() -> void:
	var up := Vector2(0.0, 60.0)
	# The man beyond his interval, then the man toward the guide, still opens out along the line.
	assert_eq(_makes_for({2: up, 7: up, 1: Vector2(12.0, 0.0)})[0][2], Vector2(2.0 * PITCH, 60.0))
	assert_eq(_makes_for({2: up, 7: up, 3: Vector2(-12.0, 0.0)})[0][2].y, 60.0)


func test_a_man_before_the_line_falls_back_at_once() -> void:
	assert_eq(_makes_for({2: Vector2(15.0, -30.0)})[0][2], Vector2(2.0 * PITCH, 0.0))


func test_the_men_behind_a_newcomer_cover_him_and_come_up_with_him() -> void:
	var up := Vector2(0.0, 60.0)
	var run: Array = _makes_for({2: up, 7: up})
	var line: Dictionary = run[2]
	assert_eq(line["dressers"][7], -1, "the second man dresses on nobody while his leader is behind")
	assert_eq(run[0][7], run[1][2] + Vector2(0.0, PITCH), "he covers behind him")
	assert_eq(line["dressers"][6], 8, "and the men beyond look past him")
