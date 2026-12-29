extends GutTest
## Where the guide of a block narrowed for a gap turns, and whether it gets by with its front kept (GapTurns,
## GuideFlank), on plain ground with boxes laid on it. The marches that rest on it are in test_guide_gap.gd,
## test_rivers.gd and test_march_round_friends.gd.

const DOWN := Vector2.DOWN
const HALF := Vector2(50, 100)   # a column twice as deep as it is wide
const BODY := 5.0


func _box(rect: Rect2) -> Array[KeepOffBox]:
	var out: Array[KeepOffBox] = [KeepOffBox.new(rect, 0.0)]
	return out


func _ways(rects: Array) -> RouteRoundBoxes:
	var out := RouteRoundBoxes.new(HALF.x, HALF.length(), Rect2(-2000, -2000, 4000, 4000))
	for r: Rect2 in rects:
		out.add(r, 0.0)
	return out


func _block() -> Unit:
	var u: Unit = autofree(Unit.new())
	u.max_soldiers = 60
	u.soldiers = 60
	u.frontage_override = 6
	u.facing = DOWN
	return u


func test_a_front_kept_on_a_slant_sweeps_the_depth_of_the_block_too() -> void:
	var from := Vector2.ZERO
	assert_true(GuideFlank.is_open(_box(Rect2(-400, 100, 200, 100)), from, Vector2(0, 300), DOWN, HALF, BODY),
			"straight ahead it passes a box beyond its flank")
	assert_false(GuideFlank.is_open(_box(Rect2(-400, 100, 200, 100)), from, Vector2(-300, 300), DOWN, HALF, BODY),
			"aslant it does not")
	assert_false(GuideFlank.is_open(_box(Rect2(-400, -90, 200, 60)), from, Vector2(-300, 0), DOWN, HALF, BODY),
			"by the flank its last ranks catch on a box behind its middle")


func test_a_block_wheels_onto_a_slant_that_shuts_out_its_kept_front_if_it_is_long_enough() -> void:
	var box: Array[KeepOffBox] = _box(Rect2(-200, 100, 100, 60))
	assert_true(GuideFlank.must_wheel(box, Vector2.ZERO, Vector2(-100, 250), DOWN, HALF, BODY), "a slant past the box")
	assert_false(GuideFlank.must_wheel(box, Vector2.ZERO, Vector2(0, 250), DOWN, HALF, BODY), "straight on it is clear")
	assert_false(GuideFlank.must_wheel(box, Vector2.ZERO, Vector2(-250, 120), DOWN, HALF, BODY),
			"more than half a right angle off it goes by the flank")
	assert_false(GuideFlank.must_wheel(box, Vector2.ZERO, Vector2(-40, 80), DOWN, HALF, BODY),
			"a leg shorter than its front is wide is not worth it")


func test_a_block_goes_off_by_the_flank_only_once_its_last_men_are_past_the_corner() -> void:
	var friends: Array[KeepOffBox] = _box(Rect2(-300, 0, 300, 50))
	var legs: Array[Vector2] = [Vector2(60, -300), Vector2(60, 80), Vector2(-250, 250)]
	var at: Vector2 = GuideFlank.past(friends, legs, DOWN, HALF, BODY)
	assert_almost_eq(at.x, 60.0, 0.01, "on the leg it is on")
	assert_gt(at.y - HALF.y - BODY, 30.0, "its last rank is out, or nearly so where the slant carries it clear")
	assert_true(GuideFlank.is_open(friends, at, legs[2], DOWN, HALF, BODY), "and the way from there is open")
	assert_eq(GuideFlank.past(friends, [Vector2(60, -300), Vector2(60, 400), Vector2(-250, 400)] as Array[Vector2],
			DOWN, HALF, BODY), Vector2(60, 400), "a turn clear already stays")
	var shut: Array[KeepOffBox] = friends + _box(Rect2(0, 200, 200, 50))
	assert_eq(GuideFlank.past(shut, legs, DOWN, HALF, BODY), Vector2.INF, "with others across the way on there is none")


func test_a_wheel_makes_up_what_it_carries_the_middle_aside_by_but_never_past_the_rear() -> void:
	var u: Unit = _block()
	for side: float in [-1.0, 1.0]:
		var slant := Vector2(side * 400, 700)
		assert_gt(absf(GapTurns._turn(u, GuideWay.ways(u), DOWN, Vector2.ZERO, slant, HALF)), absf(DOWN.angle_to(slant)) + 0.01,
				"onto a slant it turns somewhat farther than the way does")
		var rear := Vector2(side * 30, -800)
		var turn: float = DOWN.angle_to(rear)
		var hinge: Vector2 = GapTurns._hinge(u, DOWN, turn, HALF)
		var ahead: Vector2 = (rear - hinge).rotated(asin(hinge.dot(SoldierFollow.right_of(DOWN)) / (rear - hinge).length()))
		assert_lt(DOWN.angle_to(ahead) * turn, 0.0, "sanity check: made up for, that front lies the other way round")
		assert_almost_eq(GapTurns._turn(u, GuideWay.ways(u), DOWN, Vector2.ZERO, rear, HALF), turn, 0.0001,
				"nearly to the rear it squares to its way")


func test_the_turns_before_and_beyond_a_gap_leave_a_column_room_to_wheel() -> void:
	var u: Unit = _block()
	var half: Vector2 = NarrowWay.extents(u, 5)
	var side: float = half.x + 1.5 * u.soldier_body_radius()
	var ways: RouteRoundBoxes = _ways([Rect2(-900, 400, 900 - side, 80), Rect2(side, 400, 900 - side, 80)])
	ways.clearance = half.x
	var from := Vector2(-700, -300)
	var points := PackedVector2Array([Vector2(0, 390), Vector2(0, 490), Vector2(700, 1200)])
	var out: PackedVector2Array = GapTurns.with_room(u, ways, from, points, 5)
	assert_eq(out[-1], points[-1], "its mark is its mark")
	assert_lt(out[0].y, points[0].y - 0.8 * half.y, "it turns well short of the gap")
	assert_gt(out[1].y, points[1].y + 0.9 * half.y, "and is through before it turns again")
	assert_lt(absf(out[1].x), 2.0 * side, "in line with the gap")
	ways.add(Rect2(-900, 660, 1800, 40), 0.0)
	assert_true(GapTurns.with_room(u, ways, from, points, 5, true).is_empty(), "no way where it cannot turn beyond the gap")


func test_a_column_too_close_up_behind_others_goes_straight_back_first() -> void:
	var u: Unit = _block()
	var ways: RouteRoundBoxes = _ways([Rect2(-400, 60, 800, 60)])
	var out: PackedVector2Array = GapTurns.with_room(u, ways, Vector2.ZERO,
			PackedVector2Array([Vector2(500, 90), Vector2(500, 600)]), 3)
	assert_eq(out.size(), 3, "one leg more")
	assert_almost_eq(out[0].x, 0.0, 0.01, "straight")
	assert_lt(out[0].y, 0.0, "back")


func test_with_others_behind_it_too_such_a_column_goes_aside_into_line_with_the_gap_first() -> void:
	var u: Unit = _block()
	var half: Vector2 = NarrowWay.extents(u, 3)
	var from: Vector2 = -DOWN * (half.y - u._formation_local_half_extents().y)
	var front: float = from.y + half.y
	var behind := Rect2(-400, from.y - half.y - 80.0, 800, 60)
	var ways: RouteRoundBoxes = _ways([Rect2(-400, front + 15.0, 800, 60), behind])
	var mark := Vector2(500, 600)
	var out: PackedVector2Array = GapTurns.with_room(u, ways, Vector2.ZERO, PackedVector2Array([mark]), 3)
	assert_eq(out.size(), 2, "one leg more")
	assert_almost_eq(out[0].x, mark.x, 0.01, "in line with its mark")
	assert_lt(out[0].y, front, "and short of the others")


func test_a_turn_hard_up_against_a_corner_is_no_way_on_the_front_it_is_on() -> void:
	var u: Unit = _block()
	var wall := Rect2(-900, 400, 890, 60)
	var ways: RouteRoundBoxes = _ways([wall])
	var on := PackedVector2Array([Vector2(60, 330), Vector2(-500, 900)])
	assert_true(GapTurns.fits(u, _ways([]), Vector2(60, -400), on), "with nothing there it turns")
	assert_false(GapTurns.fits(u, ways, Vector2(60, -400), on), "with a corner there it would wheel into it")
	assert_true(GapTurns.fits(u, ways, Vector2(60, -400), PackedVector2Array()), "nothing to turn for")
	assert_false(GapTurns.fits(u, ways, Vector2(-200, 280), on), "too close up to it to go off")


func test_a_block_wheels_so_far_that_its_mark_lies_straight_ahead() -> void:
	var u: Unit = _block()
	var half := Vector2(40, 80)
	var to := Vector2(400, 300)
	var turn: float = GapTurns._turn(u, GuideWay.ways(u), DOWN, Vector2.ZERO, to, half)
	var middle: Vector2 = GapTurns._aside(u, DOWN, turn, half)
	assert_almost_eq(DOWN.rotated(turn).angle_to(to - middle), 0.0, 1e-4, "ahead of where the wheel brings its middle")
	assert_gt(absf(turn - DOWN.angle_to(to)), 0.05, "which is not the way it lay before")
	assert_almost_eq(GapTurns._turn(u, GuideWay.ways(u), DOWN, Vector2.ZERO, Vector2(-20, 80), half),
			DOWN.angle_to(Vector2(-20, 80)), 1e-6,
			"a mark beside the man it wheels on is just the way it lies")


## A block whose men stand turned to a flank goes with one of its files first, and wheels on the man who led that
## file as it was drawn up, whichever way it turns. He is the one its guide then is (GuideWheel).
func test_a_turned_block_wheels_on_the_man_at_its_head() -> void:
	for fold: float in [-PI * 0.5, PI * 0.5]:
		var u: Unit = _block()
		u._formation_angle = fold
		var half: Vector2 = GuideFlank.along(u, NarrowWay.extents(u, 0))
		for turn: float in [-0.5, 0.5]:
			var on: Vector2 = GapTurns._hinge(u, u.facing, turn, half)
			assert_almost_eq(on.dot(u.facing), half.y, 1e-3, "he goes at the head")
			assert_gt(on.dot(u.facing.rotated(fold)), 0.0, "in the rank that was the front one")
			assert_eq(GuideFlank.wheels_on_the_right(u, turn), fold < 0.0, "of the file that goes first")


func test_a_wheel_that_would_leave_its_way_on_shut_is_none() -> void:
	var u: Unit = _block()
	var half: Vector2 = NarrowWay.extents(u, 3)
	var to := Vector2(600, 0)
	var turn: float = u.facing.angle_to(to)
	assert_true(GapTurns.goes_off(u, _ways([]), Vector2.ZERO, to, half), "on open ground it wheels off")
	var at: Vector2 = GapTurns._aside(u, u.facing, turn, half)
	var shut: RouteRoundBoxes = _ways([Rect2(at.x + 250, at.y - 20, 60, 40)])
	assert_true(WheelRoom.swings(shut.boxes, Vector2.ZERO, u.facing, half, GapTurns._hinge(u, u.facing, turn, half), turn),
			"the box is out of its swing")
	assert_false(GapTurns.goes_off(u, shut, Vector2.ZERO, to, half), "but across the way on from there")


## On a leg too short to line up on, the wheel leaves the block aslant of its way.
func test_on_a_short_leg_a_wheel_needs_the_room_of_a_block_going_aslant() -> void:
	var u: Unit = _block()
	var half: Vector2 = NarrowWay.extents(u, 3)
	var to := Vector2(150, 40)
	var turn: float = GapTurns._turn(u, GuideWay.ways(u), DOWN, Vector2.ZERO, to, half)
	var from: Vector2 = GapTurns._aside(u, DOWN, turn, half)
	assert_false(GapTurns._worth_it(u, Vector2.ZERO, to, half), "precondition: a short leg")
	assert_true(GapTurns._open_beyond(u, _ways([]), Vector2.ZERO, to, DOWN, half), "on open ground it goes")
	# A box beside the way, clear of the front of a block in line with it but not of the corner of one aslant.
	var way: Vector2 = from.direction_to(to)
	var side: Vector2 = way.orthogonal() * signf(way.angle_to(DOWN.rotated(turn)))
	var beside: Vector2 = to + side * (half.x + 14.0)
	var ways: RouteRoundBoxes = _ways([Rect2(beside - Vector2.ONE * 4.0, Vector2.ONE * 8.0)])
	ways.clearance = half.x
	assert_true(KeptWay.is_open(ways, from, PackedVector2Array([to])), "precondition: its front has room")
	assert_false(GapTurns._open_beyond(u, ways, Vector2.ZERO, to, DOWN, half), "aslant it has not")


## The wheel at the second turn is set short of it, which leaves too short a leg before it to line up on.
func test_a_way_with_a_leg_left_short_and_aslant_against_a_box_has_not_room_at_all_its_turns() -> void:
	var u: Unit = _block()
	var half := Vector2(20, 90)
	var from := Vector2(0, -500)
	var points := PackedVector2Array([Vector2.ZERO, Vector2(240, 0), Vector2(240, -900)])
	assert_eq(GapTurns.placed(u, _ways([]), from, points, half, true).size(), 3, "on open ground it has")
	var ways: RouteRoundBoxes = _ways([Rect2(140, -72, 10, 10)])
	ways.clearance = half.x
	var out: PackedVector2Array = GapTurns.placed(u, ways, from, points, half, false)
	var front: Vector2 = GapTurns._front_on(u, ways, from, out[0], DOWN, half)
	assert_true(GapTurns._open_beyond(u, ways, out[0], points[1], front, half), "precondition: open to where the turn lay")
	assert_false(GapTurns._open_beyond(u, ways, out[0], out[1], front, half), "precondition: shut to where it is now")
	assert_true(GapTurns.placed(u, ways, from, points, half, true).is_empty(), "so it is no way with room all along")


func test_a_guide_goes_straight_to_his_mark_only_where_the_block_can_go_off_that_way() -> void:
	var u: Unit = _block()
	u.move_target = Vector2(600, 300)
	assert_true(GuideGap._goes_straight_on(u, _ways([]), Vector2.ZERO), "on open ground it wheels onto it")
	var depth: float = NarrowWay.extents(u, 0).y
	var ahead: RouteRoundBoxes = _ways([Rect2(-400, depth + 15.0, 600, 60)])
	assert_false(GuideGap._goes_straight_on(u, ahead, Vector2.ZERO), "close up behind others it has no room to")
	u.facing = u.move_target.normalized()
	assert_true(GuideGap._goes_straight_on(u, ahead, Vector2.ZERO), "with its front that way already it needs no wheel")


func test_a_column_shut_in_all_round_finds_no_way() -> void:
	var u: Unit = _block()
	var half: Vector2 = NarrowWay.extents(u, 3)
	var from: Vector2 = -DOWN * (half.y - u._formation_local_half_extents().y)
	var ways: RouteRoundBoxes = _ways([Rect2(-400, from.y + half.y + 15.0, 800, 60),
			Rect2(-400, from.y - half.y - 80.0, 800, 60), Rect2(-120, from.y - 200.0, 60, 400), Rect2(60, from.y - 200.0, 60, 400)])
	var points := PackedVector2Array([Vector2(500, 600)])
	assert_true(GapTurns.with_room(u, ways, Vector2.ZERO, points, 3, true).is_empty(), "none that has room for it all the way")
	assert_eq(GapTurns.with_room(u, ways, Vector2.ZERO, points, 3), points, "or else the way as it was")


func test_no_man_trails_behind_friends_where_there_are_none() -> void:
	assert_false(ComingOut._behind_them(_block(), []), "nobody is there to trail behind")


func test_the_heading_of_a_way_kept_to_another_point_is_not_used() -> void:
	var u: Unit = _block()
	var aim := Vector2(100, 0)
	u._kept_way = {"points": PackedVector2Array([Vector2(0, 100)]), "from": Vector2.ZERO}
	assert_eq(KeptWay.heading(u, aim), Vector2.RIGHT, "a way with no point it makes for")
	u._kept_way["aim"] = aim
	assert_eq(KeptWay.heading(u, aim), Vector2.DOWN, "the leg it keeps to")
