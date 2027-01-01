extends GutTest
## Past several rocks a leader weighs whole ways to the end (WayPastRocks), so he does not go back
## and forth between a gap too narrow for his block and the way round.

const FIELD := Rect2(0.0, 0.0, 2400.0, 1600.0)
const PACE := 3.0
# Places from where a leader on the old reckoning went to and fro for good: where he starts, where
# he is sent, the room his block needs on a leg and at a corner, his lane, and the rocks.
const MARCHES := [
	[Vector2(1232, 1240), Vector2(1270, 718), 109.65, 180.51, -22.06, [Rect2(1408, 704, 384, 320), Rect2(1088, 832, 256, 192)]],
	[Vector2(901, 195), Vector2(1696, 1287), 99.32, 154.22, 37.64, [Rect2(1280, 384, 320, 320), Rect2(640, 512, 320, 128)]],
	[Vector2(1686, 394), Vector2(699, 1129), 107.29, 199.39, -15.15, [Rect2(896, 640, 256, 128), Rect2(960, 832, 448, 192)]],
	[Vector2(1640, 1167), Vector2(751, 750), 156.78, 290.1, 24.98, [Rect2(1344, 512, 512, 384), Rect2(576, 832, 384, 256)]],
]


func _field(rocks: Array) -> PathField:
	var ground := PathField.new(FIELD)
	for rock: Rect2 in rocks:
		ground.block_rect(rock)
	return ground


func _ways(rocks: Array[Rect2], goal: Vector2, wide: float, least: float, tight_cost: float) -> WayPastRocks:
	return WayPastRocks.new(goal, rocks, FIELD, wide, least, PathField.CORNER_STANDOFF, tight_cost)


# Two rocks end to end across the way, with a gap of 200 between them.
func _wall() -> Array[Rect2]:
	return [Rect2(500, 700, 600, 100), Rect2(1300, 700, 600, 100)]


func test_he_gets_past_two_rocks_without_turning_back() -> void:
	for march: Array in MARCHES:
		_goes_straight_through(march, _field(march[5]))


# Deep water that lies off his way takes nothing from him: he weighs the whole way past the rocks as he
# does on dry ground.
func test_water_elsewhere_does_not_send_him_to_and_fro() -> void:
	for march: Array in MARCHES:
		var ground := _field(march[5])
		ground.block_rect(Rect2(2340, 0, 60, 1600), false)
		_goes_straight_through(march, ground)


# Water across his way has its own crossings (FordPassage), so the ways past the rocks are left out of it.
func test_water_across_his_way_is_left_to_the_fords() -> void:
	var rocks: Array[Rect2] = [Rect2(500, 700, 200, 100), Rect2(900, 700, 200, 100)]
	var ground := _field(rocks)
	ground.block_rect(Rect2(0, 1000, 2400, 100), false)
	ground.next_step(Vector2(600, 400), Vector2(600, 1400), 40.0, 0.0, 60.0)
	assert_true(ground._ways.is_empty(), "no way past the rocks is weighed over the water")
	ground.next_step(Vector2(600, 400), Vector2(600, 930), 40.0, 0.0, 60.0)
	assert_eq(ground._ways.size(), 1, "one is on this side of it")


# He walks `march` over `ground` and comes to its end without once turning back.
func _goes_straight_through(march: Array, ground: PathField) -> void:
	var at: Vector2 = march[0]
	var walked: float = 0.0
	var turned_back: int = 0
	var way := Vector2.ZERO
	while at.distance_to(march[1]) > PACE and walked < 6000.0:
		var step: Vector2 = ground.next_step(at, march[1], march[2], march[4], march[3])
		var now: Vector2 = at.direction_to(step)
		turned_back += int(now.dot(way) < 0.0)
		way = now
		at = at.move_toward(step, PACE)
		walked += PACE
	assert_lt(at.distance_to(march[1]), PACE + 0.1, "sent to %s he comes there" % march[1])
	assert_eq(turned_back, 0, "sent to %s he never turns back on his way" % march[1])


func test_he_goes_round_when_the_gap_has_room_for_his_front_alone() -> void:
	var from := Vector2(1200, 1000)
	var goal := Vector2(1200, 500)
	assert_eq(_ways(_wall(), goal, 90.0, 60.0, 2.0).next_mark(from), goal, "a gap with room for all: straight on")
	assert_eq(_ways(_wall(), goal, 180.0, 60.0, 2.0).next_mark(from), goal,
			"the way round is over twice as long, so his front goes in at the gap")
	assert_ne(_ways(_wall(), goal, 180.0, 60.0, 20.0).next_mark(from), goal, "held dearer, he goes round")
	assert_ne(_ways(_wall(), goal, 180.0, 110.0, 2.0).next_mark(from), goal,
			"a gap his front does not fit is no way at all")


func test_the_way_round_keeps_his_front_inside_the_field() -> void:
	var rocks: Array[Rect2] = [Rect2(300, 700, 800, 100), Rect2(1150, 700, 900, 100)]
	var ways := _ways(rocks, Vector2(1100, 400), 260.0, 120.0, 2.0)
	var at := Vector2(1000, 1100)
	for i in 1500:
		at = at.move_toward(ways.next_mark(at, 60.0), PACE)
		if not FIELD.grow(-119.0).has_point(at):
			break
	assert_true(FIELD.grow(-119.0).has_point(at), "his middle stays half his front from the edge, at %s" % at)
	assert_lt(at.distance_to(Vector2(1100, 400)), 1.0, "and he comes to his place")


func test_he_goes_in_to_a_goal_with_less_room_than_his_front() -> void:
	var rocks: Array[Rect2] = [Rect2(1000, 600, 100, 400), Rect2(1160, 600, 100, 400)]
	var goal := Vector2(1130, 800)
	var ways := _ways(rocks, goal, 120.0, 80.0, 2.0)
	var at := Vector2(600, 800)
	for i in 1500:
		at = at.move_toward(ways.next_mark(at), PACE)
	assert_lt(at.distance_to(goal), 1.0, "he goes in between the rocks to where he was sent")


func test_a_new_rock_is_weighed_at_once() -> void:
	var ground := _field([Rect2(900, 700, 100, 100), Rect2(1400, 700, 100, 100)])
	var from := Vector2(950, 1000)
	var to := Vector2(950, 500)
	var before: Vector2 = ground.next_step(from, to, 20.0)
	ground.block_rect(Rect2(before - Vector2(40, 40), Vector2(80, 80)))
	assert_ne(ground.next_step(from, to, 20.0), before, "the corner he made for is under the new rock")
