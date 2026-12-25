extends GutTest
## PushBackAlongRow: a man who walks into the hollow between two standing men of another unit, too
## close for him to pass, goes along their row to its end instead of standing in it for good.

const Crowd = preload("res://scripts/PushBackCrowd.gd")
const Grid = preload("res://scripts/PushBackGrid.gd")
const DELTA := 1.0 / 60.0
const PACE := 40.0
const R := 10.0   # the walker's body
const ROW_R := 4.5   # and that of each man of the row


## The walker, man 0, at `at` with his place at `place` (both on the field), and men at `row`: of
## another unit unless `own`, going at `going`.
func _crowd(at: Vector2, place: Vector2, row: Array, own: bool = false, going := Vector2.ZERO) -> Crowd:
	var c := Crowd.new()
	c.add_group(R * 2.0, [])
	c.add_group(ROW_R * 2.0, [])
	var vel: Vector2 = (place - at).normalized() * PACE
	c.add(at, at + vel * DELTA, vel, 1.0, R, 100.0, 0, 0, true, false, false, PACE, place - at, 100.0)
	for p: Vector2 in row:
		c.add(p, p + going * DELTA, going, 1.0, ROW_R, 100.0, 0, 0 if own else 1, true, false, false,
				PACE, Vector2.ZERO, 100.0)
	return c


func _closes(c: Crowd, o: int) -> int:
	return PushBackAlongRow.closes_with(c, Grid.new(c.start, 20.0), 60.0, 0, o, c.place[0])


func _step(c: Crowd, o: int, b: int) -> Vector2:
	return PushBackAlongRow.step(c, Grid.new(c.start, 20.0), 60.0, 0, o, b, c.place[0], 0.5)


## The two men either side of his way close it; a man past the end of the row does not.
func test_two_men_too_close_to_pass_between_close_his_way() -> void:
	var c := _crowd(Vector2(-11.4, 0), Vector2(60, -25), [Vector2(0, 9), Vector2(0, -9), Vector2(0, -60)])
	assert_eq(_closes(c, 1), 2)
	assert_eq(_closes(c, 2), 1, "read off either man")


func test_a_gap_he_can_pass_closes_nothing() -> void:
	var wide: float = R + ROW_R
	assert_eq(_closes(_crowd(Vector2(-11, 0), Vector2(60, 0), [Vector2(0, wide), Vector2(0, -wide)]), 1), -1)


func test_both_men_on_one_side_of_his_way_close_nothing() -> void:
	assert_eq(_closes(_crowd(Vector2(-11, 0), Vector2(60, 0), [Vector2(0, 12), Vector2(0, 22)]), 1), -1)


## Men of his own unit he waits on, and men on the move clear his way themselves.
func test_only_standing_men_of_another_unit_close_his_way() -> void:
	var row: Array = [Vector2(0, 9), Vector2(0, -9)]
	assert_eq(_closes(_crowd(Vector2(-11.4, 0), Vector2(60, -25), row, true), 1), -1, "his own unit")
	assert_eq(_closes(_crowd(Vector2(-11.4, 0), Vector2(60, -25), row, false, Vector2(0, 20)), 1), -1,
			"on the move")


## He goes to the side his way leans to, the same whichever of the two he reads it off, and round the
## body of the man on that side: out of the hollow, no nearer to him.
func test_he_goes_along_the_row_to_the_side_his_way_leans_to() -> void:
	for up: float in [-1.0, 1.0]:
		var c := _crowd(Vector2(-11.4, 0), Vector2(60, 25 * up), [Vector2(0, 9), Vector2(0, -9)])
		var s: Vector2 = _step(c, 1, 2)
		assert_eq(s, _step(c, 2, 1))
		assert_gt(s.y * up, 0.2)
		assert_lt(s.x, -0.2, "back out of the hollow")
		assert_almost_eq(s.length(), 0.5, 0.001)


func test_square_on_the_row_he_goes_to_his_right() -> void:
	var c := _crowd(Vector2(-11.4, 0), Vector2(60, 0), [Vector2(0, 9), Vector2(0, -9)])
	assert_gt(_step(c, 1, 2).y, 0.2, "facing +x, his right is +y")
	assert_eq(_step(c, 1, 2), _step(c, 2, 1))


func test_he_holds_when_another_man_stands_in_that_step() -> void:
	var c := _crowd(Vector2(-11.4, 0), Vector2(60, -25),
			[Vector2(0, 9), Vector2(0, -9), Vector2(-19, -12.4)])
	assert_eq(_step(c, 1, 2), Vector2.ZERO)


## Walking on tick by tick, he comes out of the hollow and round the end of the row to his place.
func test_he_gets_round_the_end_of_the_row() -> void:
	var row: Array = []
	for k in range(6):
		row.append(Vector2(0, 9 + 18 * k))
		row.append(Vector2(18, 9 + 18 * k))
	var at := Vector2(-12, 18)
	var place := Vector2(60, -10)
	for _t in range(900):
		var c := _crowd(at, place, row)
		if at.distance_to(place) < 1.0:
			break
		PushBackSettle.settle(c, DELTA)
		at = c.pos[0]
	assert_lt(at.distance_to(place), 1.0)
