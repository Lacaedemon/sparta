extends GutTest
## A walker sent to a point behind a rock goes all the way round it: from corner to corner, never
## back to the one he has passed.

const FIELD := Rect2(0, 0, 1200, 900)
const HILL := Rect2(420, 440, 360, 100)
const CLEARANCE := 56.0


func _field(rock: Rect2 = HILL) -> PathField:
	var pf := PathField.new(FIELD)
	pf.block_rect(rock)
	return pf


func _corners(rock: Rect2) -> Array[Vector2]:
	return [rock.position, Vector2(rock.end.x, rock.position.y), rock.end,
			Vector2(rock.position.x, rock.end.y)]


## Where a walker sent from `at` to `goal` gets to in `steps` steps of `pace`.
func _walk(pf: PathField, at: Vector2, goal: Vector2, lane: float = 0.0, steps: int = 700,
		pace: float = 3.0) -> Vector2:
	for i in range(steps):
		at = at.move_toward(pf.next_step(at, goal, CLEARANCE, lane, CLEARANCE), pace)
		if at == goal:
			break
	return at


func test_the_way_on_is_straight_with_no_rock_between() -> void:
	assert_almost_eq(RoundRock.way_on(0, _corners(HILL.grow(1.0)), Vector2(419, 39), HILL), 400.0, 0.01,
		"from the north-west corner straight north")


func test_the_way_on_goes_round_by_the_corners() -> void:
	# From the north-west corner to just below the south-west one's face: down the west side, then
	# along the south side.
	var corners: Array[Vector2] = _corners(HILL.grow(1.0))
	assert_almost_eq(RoundRock.way_on(0, corners, Vector2(500, 541), HILL), 102.0 + 81.0, 0.01,
		"down the west face and along the south one, not the long way about")
	assert_almost_eq(RoundRock.way_on(1, corners, Vector2(700, 541), HILL), 102.0 + 81.0, 0.01,
		"and the same by the east face from the north-east corner")


func test_a_goal_inside_the_rock_still_has_a_way() -> void:
	assert_true(is_finite(RoundRock.way_on(0, _corners(HILL.grow(1.0)), HILL.get_center(), HILL)),
		"no corner sees a goal inside the rock, and the way on still has a length")


func test_a_lane_only_moves_a_corner_outward() -> void:
	var raw := Vector2(300, 400)
	var centre := Vector2(600, 500)   # so the corner is the north-west one
	assert_eq(RoundRock.lane_corner(raw, Vector2(12, -21), centre), Vector2(300, 379), "north, not east")
	assert_eq(RoundRock.lane_corner(raw, Vector2(-12, 21), centre), Vector2(288, 400), "west, not south")
	assert_eq(RoundRock.lane_corner(raw, Vector2.ZERO, centre), raw, "no lane, no move")
	assert_eq(RoundRock.lane_corner(raw, Vector2(-12, -20), centre), Vector2(288, 380), "straight out, as given")
	assert_eq(RoundRock.lane_corner(raw, Vector2(12, 20), centre), Vector2(294, 390),
		"straight in: turned about, at half the width")


func test_a_walker_at_a_corner_makes_for_the_next_not_the_last() -> void:
	# He has come round the north-west corner on his way south-east. The way back to it is shorter
	# than the way to the south-west one, and on from it through the rock shorter still.
	var step: Vector2 = _field().next_step(Vector2(361, 420), Vector2(600, 620), CLEARANCE)
	assert_almost_eq(step.x, HILL.position.x - CLEARANCE - PathField.CORNER_STANDOFF, 0.01, "west of the rock")
	assert_almost_eq(step.y, HILL.end.y + CLEARANCE + PathField.CORNER_STANDOFF, 0.01, "at its south end")


func test_walkers_get_round_a_wide_hill() -> void:
	var pf := _field()
	for goal: Vector2 in [Vector2(600, 620), Vector2(700, 780), Vector2(437, 605)]:
		for from_x: float in [312.0, 469.0, 626.0, 783.0]:
			for lane: float in [0.0, 24.0, -24.0]:
				var at: Vector2 = _walk(pf, Vector2(from_x, 330), goal, lane)
				assert_almost_eq(at.distance_to(goal), 0.0, 0.01,
					"from x %.0f to %s with lane %.0f he arrives; he stops at %s" % [from_x, goal, lane, at])


func test_a_goal_close_beside_the_rock_is_reached() -> void:
	# The goal is nearer the rock than the walker's own margin, off its far corner.
	var goal := Vector2(810, 575)
	assert_almost_eq(_walk(_field(), Vector2(155, 330), goal).distance_to(goal), 0.0, 0.01,
		"he goes along the far side and on to it")
