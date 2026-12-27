extends GutTest
## Relational formation keeping (SoldierKeeping): each man keeps his file and rank (Asclepiodotus,
## Tactics 2.6), covering the man ahead and dressing on the man of his rank to his right, and the
## right-hand file leader, the guide (the sim's own modelling, SoldierKeepingPlan), walks his own
## path. The acceptance case: a block of 4 files by 8 ranks, given only the guide's path, marches
## and halts in shape, and no man's target reads Unit.position. (The oblique leg and halt are
## test_soldier_keeping_chain's.)

const DT := 1.0 / 60.0
const NONE := SoldierKeepingPlan.NONE
## How far a halted man may stand off his place on the men, and the guide off his mark (wu): a
## fortieth of the 18 wu rank pitch, far under a body's width.
const SHAPE_TOL := 0.45
## Steps for the 4 by 8 block to march its 180 wu at a walk and come to rest: the guide walks it
## in about 4 s (240 steps); the rest is for the rear ranks to close and stand.
const MARCH_STEPS := 900
## The guide's march, straight ahead (the block faces down).
const MARCH := Vector2(0.0, 180.0)


func _block(uid: int) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = 32
	u.frontage_override = 4
	add_child_autofree(u)
	u.uid = uid
	u.facing = Vector2.DOWN
	u.position = Vector2(300.0, 200.0)
	u.seed_sim_soldiers()
	u.relational_keeping = true
	return u


func _guide(u: Unit) -> int:
	var keeping: Dictionary = SoldierKeepingPlan.plan(u._sim_soldier_file, u.soldier_ranks(32))
	return keeping["guide"]


# --- plan -------------------------------------------------------------------------------------

func test_each_man_follows_the_man_ahead_and_dresses_on_the_man_to_his_right() -> void:
	# Three files of two ranks, dealt out of order.
	var files := PackedInt32Array([2, 0, 1, 0, 2, 1])
	var ranks := PackedInt32Array([1, 0, 0, 1, 0, 1])
	var k: Dictionary = SoldierKeepingPlan.plan(files, ranks)
	assert_eq(k["guide"], 4, "the right-hand file leader (file 2, rank 0) is the guide")
	assert_eq(k["leaders"], PackedInt32Array([4, NONE, NONE, 1, NONE, 2]),
			"each rear-rank man follows his file leader; file leaders follow nobody")
	assert_eq(k["dressers"], PackedInt32Array([NONE, 2, 4, 5, NONE, 0]),
			"each man dresses on the man of his rank in the next file to his right")


func test_a_file_whose_leader_has_fallen_is_led_by_its_next_man() -> void:
	# The right-hand file has lost its leader: its rank-1 man heads it and is the guide.
	var files := PackedInt32Array([0, 0, 1, 1, 2])
	var ranks := PackedInt32Array([0, 1, 0, 1, 1])
	var k: Dictionary = SoldierKeepingPlan.plan(files, ranks)
	assert_eq(k["guide"], 4, "the head of the right-hand file is the guide")
	assert_eq(k["leaders"][4], NONE, "he follows nobody")
	assert_eq(k["dressers"][2], 4, "the next file's leader dresses on him")
	assert_eq(k["dressers"][3], 4, "and so does the man of his own rank in that file")


func test_a_gap_in_a_file_is_kept_not_closed() -> void:
	# Rank 1 of file 0 has fallen: the rank-2 man follows the file leader, two ranks behind him.
	var files := PackedInt32Array([0, 0, 1, 1, 1])
	var ranks := PackedInt32Array([0, 2, 0, 1, 2])
	var k: Dictionary = SoldierKeepingPlan.plan(files, ranks)
	assert_eq(k["leaders"][1], 0, "he follows the nearest man ahead in his file")
	var bodies := PackedVector2Array([Vector2(0, 0), Vector2(0, 0), Vector2(10, 0), Vector2(10, -9),
			Vector2(10, -18)])
	var facings := PackedVector2Array()
	facings.resize(5)
	facings.fill(Vector2.UP)
	var places: PackedVector2Array = SoldierKeeping.places(bodies, facings, files, ranks, k, 10.0, 9.0)
	assert_almost_eq(places[1].x, 0.0, 0.0001, "he covers his file leader")
	assert_almost_eq(places[1].y, -18.0, 0.0001, "level with the rank-2 man to his right")


func test_an_undealt_file_is_ranked_in_array_order() -> void:
	assert_eq(SoldierKeepingPlan.ranks_in_index_order(PackedInt32Array([0, 1, 0, 2, 1, 0])),
			PackedInt32Array([0, 0, 1, 0, 1, 2]), "each man's depth in his file, front to back")


func test_arrays_that_do_not_line_up_give_no_plan_and_no_places() -> void:
	var k: Dictionary = SoldierKeepingPlan.plan(PackedInt32Array([0, 1]), PackedInt32Array([0]))
	assert_eq(k["guide"], NONE, "files and ranks of different lengths name no guide")
	assert_true(k["leaders"].is_empty() and k["dressers"].is_empty(), "and no relations")
	var good: Dictionary = SoldierKeepingPlan.plan(PackedInt32Array([0, 1]), PackedInt32Array([0, 0]))
	var places: PackedVector2Array = SoldierKeeping.places(PackedVector2Array([Vector2.ZERO, Vector2.ONE]),
			PackedVector2Array([Vector2.UP]), PackedInt32Array([0, 1]), PackedInt32Array([0, 0]), good,
			10.0, 9.0)
	assert_true(places.is_empty(), "a facing short of the men gives no places")


func test_a_dealt_rank_is_read_as_dealt() -> void:
	var u := _block(5)
	var dealt := PackedInt32Array()
	dealt.resize(32)
	for i in range(32):
		dealt[i] = 7 - (i >> 2)   # the files dealt rear rank first
	u._sim_soldier_rank = dealt
	assert_eq(u.soldier_ranks(32), dealt, "the rank a deal stored is each man's rank, not his array depth")


# --- places -----------------------------------------------------------------------------------

func test_places_cover_the_leader_and_dress_on_the_rank() -> void:
	# Two files by two ranks facing up (-y); the right is +x. The guide (file 1, rank 0) stands at
	# the origin; every other man stands off his place.
	var files := PackedInt32Array([0, 1, 0, 1])
	var ranks := PackedInt32Array([0, 0, 1, 1])
	var k: Dictionary = SoldierKeepingPlan.plan(files, ranks)
	assert_eq(k["guide"], 1, "file 1's leader is the guide")
	var bodies := PackedVector2Array([Vector2(-14, -3), Vector2(0, 0), Vector2(-12, 11), Vector2(2, 8)])
	var facings := PackedVector2Array([Vector2.UP, Vector2.UP, Vector2.UP, Vector2.UP])
	var places: PackedVector2Array = SoldierKeeping.places(bodies, facings, files, ranks, k, 10.0, 9.0)
	assert_eq(places[1], Vector2(0, 0), "the guide's place is where he stands")
	assert_almost_eq(places[0].x, -10.0, 0.0001, "file 0's leader stands one interval left of the guide")
	assert_almost_eq(places[0].y, 0.0, 0.0001, "level with him")
	assert_almost_eq(places[3].x, 0.0, 0.0001, "the guide's rear-rank man covers him")
	assert_almost_eq(places[3].y, 9.0, 0.0001, "a rank pitch behind him")
	assert_almost_eq(places[2].x, -14.0, 0.0001, "file 0's rear-rank man covers his own leader")
	assert_almost_eq(places[2].y, 8.0, 0.0001, "level with the man to his right")


func test_guide_step_walks_the_path_in_turn() -> void:
	# Reach 1 wu, acceleration 30 wu/s^2 throughout.
	var path := PackedVector2Array([Vector2(0, 10), Vector2(10, 10)])
	var s: Dictionary = SoldierKeepingGuide.step(Vector2.ZERO, path, 1.0, 30.0)
	assert_eq(s["mark"], Vector2(0, 10), "he heads for the first point")
	assert_eq(s["passed"], 0, "and has passed none")
	# A quarter turn: v^2 = 2 a reach.
	var quarter: float = s["carry"]
	assert_almost_eq(quarter, sqrt(60.0), 0.0001, "he carries into the turn only what he can turn at")
	assert_eq(s["short"], 1.0, "where he turns, within reach of the point")
	s = SoldierKeepingGuide.step(Vector2(0, 9.5), path, 1.0, 30.0)
	assert_eq(s["mark"], Vector2(10, 10), "within reach of it, he heads for the next")
	assert_eq(s["passed"], 1, "having passed the first")
	assert_eq(s["carry"], 0.0, "and brakes to a stand on the last")
	assert_eq(s["short"], 0.0, "on it, not short of it")
	# Straight on he turns 1 wu short of the point, 3 wu from the end: sqrt(2 a 3).
	var on := PackedVector2Array([Vector2(0, 10), Vector2(0, 12)])
	assert_almost_eq(SoldierKeepingGuide.step(Vector2.ZERO, on, 1.0, 30.0)["carry"], sqrt(180.0),
			0.0001, "straight on, he carries what he can brake from over the rest of the path")
	# The quarter turn now at the second point: from where he turns at the first, 1 wu short of it,
	# it is 10 wu to where he turns at the second.
	var bend := PackedVector2Array([Vector2(0, 10), Vector2(0, 20), Vector2(10, 20)])
	assert_almost_eq(SoldierKeepingGuide.step(Vector2.ZERO, bend, 1.0, 30.0)["carry"],
			sqrt(quarter * quarter + 2.0 * 30.0 * 10.0), 0.001,
			"and no more than he can brake from to the next turn")
	# Half-left onto a last leg ending sqrt(2.5) wu from where he turns, (0, 9): he steers from
	# there straight for its end, at phi = atan(1/3) off his way, keeps v cos(phi) along that way
	# while he sheds v sin(phi) across it, then brakes, so v^2 (cos^2 + 2 sin cos) = 1.5 v^2 <=
	# 2 a sqrt(2.5), under the turn's own 60 / sin(45).
	var stub := PackedVector2Array([Vector2(0, 10), Vector2(0.5, 10.5)])
	var short_turn: float = SoldierKeepingGuide.step(Vector2.ZERO, stub, 1.0, 30.0)["carry"]
	assert_almost_eq(1.5 * short_turn * short_turn, 60.0 * sqrt(2.5), 0.001,
			"a turn onto a short leg leaves room to stop after it (%.4f)" % short_turn)
	assert_eq(SoldierKeepingGuide.turn_room(Vector2.DOWN, Vector2.UP, 0.0, 1.0, 30.0), INF,
			"steering back past a right angle he comes to a stand first, so it bounds nothing")
	# Steering 45 degrees off his way, needing 10 wu/s after 1 wu of it: at v cos(45) = 10 the turn
	# alone would take v^2 sin cos / a = 3.33 wu, so he is under 10 all through and need not brake:
	# v^2 sin cos <= a room, v^2 = 60.
	assert_almost_eq(SoldierKeepingGuide.turn_room(Vector2.DOWN, Vector2(1, 1), 10.0, 1.0, 30.0), sqrt(60.0),
			0.0001, "under the speed he needs after it, only the turn's own way bounds him")
	assert_eq(SoldierKeepingGuide.turn_room(Vector2.DOWN, Vector2.ZERO, 5.0, 0.0, 30.0), 5.0,
			"turning where he goes on to, he carries what he may have there")
	s = SoldierKeepingGuide.step(Vector2(10, 10), PackedVector2Array([Vector2(10, 10)]), 1.0, 30.0)
	assert_eq(s["mark"], Vector2(10, 10), "he halts on the last point")
	s = SoldierKeepingGuide.step(Vector2(3, 4), PackedVector2Array(), 1.0, 30.0)
	assert_eq(s["mark"], Vector2(3, 4), "with no path he stands where he is")


func test_a_point_given_twice_is_one_point_to_the_guide() -> void:
	# The same spot given twice, then a leg back: the turn back is braked for, from the way he
	# came, as if the spot were given once. A reversal: v^2 = 2 a reach.
	var path := PackedVector2Array([Vector2(0, 10), Vector2(0, 10), Vector2(0, 2)])
	var once := PackedVector2Array([Vector2(0, 10), Vector2(0, 2)])
	var twice: float = SoldierKeepingGuide.step(Vector2.ZERO, path, 1.0, 30.0)["carry"]
	assert_almost_eq(twice, sqrt(60.0), 0.0001, "he takes the turn back at %.4f" % twice)
	assert_almost_eq(twice, SoldierKeepingGuide.step(Vector2.ZERO, once, 1.0, 30.0)["carry"], 0.0001,
			"as he does with the spot given once")


func test_a_point_within_his_reach_of_the_next_does_not_set_his_way() -> void:
	# Reach 1 wu, 30 wu/s^2. A' lies within his reach of A and of B, B 1.14 wu on from A, C 10 wu
	# on from B. He reaches A' with A, so it sets neither the way he leaves A nor the way he comes
	# to B: the path reads as it does without it. Were B's way set from A', B would be a 40 degree
	# turn rather than a 15 degree one, and braking for it would bind what he carries into A.
	var a := Vector2(0, 0)
	var b := Vector2(0.3, 1.1)
	var c: Vector2 = b + Vector2(0, 10)
	var pos := Vector2(0, -10)
	var with_it: float = SoldierKeepingGuide.step(pos, PackedVector2Array([a, Vector2(0.8, 0.5), b, c]),
			1.0, 30.0)["carry"]
	assert_almost_eq(with_it, SoldierKeepingGuide.step(pos, PackedVector2Array([a, b, c]), 1.0, 30.0)["carry"],
			0.0001, "a point within his reach of the last sets no way (%.4f)" % with_it)


func test_a_point_slipped_within_his_reach_is_no_turn() -> void:
	# A straight path with a point slipped 0.9 wu aside of A, within his reach (1 wu): he reaches it
	# with A and goes on straight to B, braking only for the end, 11 wu from where he turns,
	# sqrt(2 a 11), not for a quarter turn onto the slip, sqrt(60). Standing his reach short of A
	# but farther than that from the slip, he heads on past both.
	var slipped := PackedVector2Array([Vector2(0, 10), Vector2(0.9, 10), Vector2(0, 20)])
	assert_almost_eq(SoldierKeepingGuide.step(Vector2.ZERO, slipped, 1.0, 30.0)["carry"],
			sqrt(60.0 * 11.0), 0.0001, "the slip does not turn him")
	var s: Dictionary = SoldierKeepingGuide.step(Vector2(0, 9), slipped, 1.0, 30.0)
	assert_eq(s["passed"], 2, "within reach of A he heads on past the slip")
	assert_eq(s["mark"], Vector2(0, 20), "for B")
	# With a half-left at B, the slip, farther than his reach from B, still does not set the way he
	# comes to B: he never walks to it.
	var on := PackedVector2Array([Vector2(0, 10), Vector2(0.9, 10), Vector2(0, 20), Vector2(10, 30)])
	var plain := PackedVector2Array([Vector2(0, 10), Vector2(0, 20), Vector2(10, 30)])
	assert_almost_eq(SoldierKeepingGuide.step(Vector2.ZERO, on, 1.0, 30.0)["carry"],
			SoldierKeepingGuide.step(Vector2.ZERO, plain, 1.0, 30.0)["carry"], 0.0001,
			"nor the way he comes to the next turn")


func test_the_way_into_a_turn_is_the_way_he_steers_from_the_last() -> void:
	# Reach 1 wu, 30 wu/s^2. A 30 degree turn at A onto 1.5 wu to B, then 60 degrees more onto a
	# long last leg. He turns for B 1 wu short of A, at (0, 9), and comes to B along the way he
	# steers from there, 18 degrees off his first way, not along the leg A-B, 30 off: so the turn at
	# B is 72 degrees, not 60, and the slower speed it allows binds, through the room after A,
	# what he carries into A.
	var a := Vector2(0, 10)
	var b: Vector2 = a + Vector2(0, 1).rotated(deg_to_rad(-30.0)) * 1.5
	var c: Vector2 = b + Vector2(20, 0)
	var at_a := Vector2(0, 9)
	var steered: Vector2 = b - at_a
	var chained: float = _two_turns(a, b, c, steered)
	assert_true(absf(chained - _two_turns(a, b, c, b - a)) > 0.01,
			"the way into B changes what he carries into A (%.4f)" % chained)
	assert_almost_eq(SoldierKeepingGuide.step(Vector2.ZERO, PackedVector2Array([a, b, c]), 1.0, 30.0)["carry"],
			chained, 0.0001, "the way into B is the way he steers from where he turns at A")


## What the guide may carry into `a` coming from the origin, on to `b`, coming to `b` along `into_b`,
## and on to `c`, the end: reach 1 wu, 30 wu/s^2.
func _two_turns(a: Vector2, b: Vector2, c: Vector2, into_b: Vector2) -> float:
	var at_b: Vector2 = b - into_b.normalized()
	var at_a: Vector2 = a - a.normalized()
	var carry_b: float = minf(SoldierKeepingGuide.corner_speed(into_b, c - b, 1.0, 30.0),
			SoldierKeepingGuide.turn_room(into_b, c - at_b, 0.0, at_b.distance_to(c), 30.0))
	return minf(SoldierKeepingGuide.corner_speed(a, b - a, 1.0, 30.0),
			SoldierKeepingGuide.turn_room(a, b - at_a, carry_b, at_a.distance_to(b) - 1.0, 30.0))


func test_the_guide_turns_no_faster_than_his_body_can() -> void:
	# Reach 9 wu, acceleration 30 wu/s^2: v^2 = 2 a reach / sin(min(theta, 90)) = 540 / sin.
	var back: float = SoldierKeepingGuide.corner_speed(Vector2.DOWN, Vector2.UP, 9.0, 30.0)
	assert_almost_eq(back * back, 540.0, 0.001, "an about turn brakes to a stand within his reach")
	var right: float = SoldierKeepingGuide.corner_speed(Vector2.DOWN, Vector2.RIGHT, 9.0, 30.0)
	assert_almost_eq(right * right, 540.0, 0.001, "a quarter turn sheds all he carries across it")
	var half: float = SoldierKeepingGuide.corner_speed(Vector2.DOWN, Vector2(1, 1), 9.0, 30.0)
	assert_almost_eq(half * half, 540.0 * sqrt(2.0), 0.001, "a half turn sheds v sin(45) across it")
	# Figures of Battle's Cavalry row, a horse's 20 wu reach and 40 wu/s^2: a cavalry block does not
	# yet keep on its men (Unit._effective_file_major_reform), so only the law is checked for it.
	var horse: float = SoldierKeepingGuide.corner_speed(Vector2.DOWN, Vector2.RIGHT, 20.0, 40.0)
	assert_almost_eq(horse, 40.0, 0.0001, "a horse turns a quarter at sqrt(1600)")
	var gentle: float = SoldierKeepingGuide.corner_speed(Vector2.DOWN, Vector2.DOWN.rotated(0.01), 9.0, 30.0)
	assert_almost_eq(gentle * gentle * sin(0.01), 540.0, 0.01, "a gentle bend barely slows him")
	assert_eq(SoldierKeepingGuide.corner_speed(Vector2.DOWN, Vector2.DOWN * 3.0, 9.0, 30.0), INF,
			"straight on there is no turn to slow for")
	assert_eq(SoldierKeepingGuide.corner_speed(Vector2.ZERO, Vector2.DOWN, 9.0, 30.0), INF,
			"nor with no direction to turn from")
	assert_eq(SoldierKeepingGuide.corner_speed(Vector2.DOWN, Vector2.ZERO, 9.0, 30.0), INF,
			"or to turn onto")
	assert_eq(SoldierKeepingGuide.corner_speed(Vector2.DOWN, Vector2.RIGHT, 0.0, 0.0), 0.0,
			"with no reach or no acceleration he can take no turn at all, and the answer is a number")
	assert_eq(SoldierKeepingGuide.corner_speed(Vector2.DOWN, Vector2.DOWN, 0.0, 0.0), INF,
			"but straight on there is still no turn to take")


func test_the_corner_speed_falls_smoothly_with_the_turn_at_every_gait() -> void:
	# At a walk, a jog and a sprint (45, 67.5 and 90 wu/s), reach 9 and 30 wu/s^2, the speed he
	# takes a turn at, his gait at most, never rises as the turn sharpens and never jumps: over a
	# degree, v^2 sin(theta) fixed lets it fall by at most a factor sqrt(sin(theta) / sin(theta +
	# 1 degree)), most at the gentlest turn checked, 5 degrees, where that is 0.91.
	var floor_ratio: float = sqrt(sin(deg_to_rad(5.0)) / sin(deg_to_rad(6.0)))
	for gait in [45.0, 67.5, 90.0]:
		var last: float = _turn_at(gait, 5)
		for deg in range(6, 181):
			var v: float = _turn_at(gait, deg)
			assert_true(v <= last + 0.0001, "at %.1f, %d degrees: %.3f after %.3f" % [gait, deg, v, last])
			assert_true(v >= last * floor_ratio - 0.0001,
					"at %.1f, %d degrees: %.3f after %.3f is no jump" % [gait, deg, v, last])
			last = v


## The speed a man at `gait` takes a turn of `deg` degrees at, reach 9 wu and 30 wu/s^2.
func _turn_at(gait: float, deg: int) -> float:
	return minf(gait, SoldierKeepingGuide.corner_speed(Vector2.DOWN, Vector2.DOWN.rotated(deg_to_rad(float(deg))),
			9.0, 30.0))


func test_the_guide_turns_before_he_speeds_up() -> void:
	# Moving 10 wu/s down and steering for 40 wu/s right, with 6 wu/s of change this tick: it all
	# goes to what lies across the new way, his 10 down.
	var v: Vector2 = SoldierKeepingGuide.turn_first(Vector2(0, 10), Vector2(40, 0), 360.0, 1.0 / 60.0)
	assert_almost_eq(v.x, 0.0, 0.0001, "nothing goes to speeding up while he turns")
	assert_almost_eq(v.y, 4.0, 0.0001, "it all goes to the turn")
	# Turned, what is left of the tick's change goes to the speed he steers for.
	v = SoldierKeepingGuide.turn_first(Vector2(0, 2), Vector2(40, 0), 360.0, 1.0 / 60.0)
	assert_almost_eq(v, Vector2(4, 0), Vector2(0.0001, 0.0001), "the rest speeds him up once turned")
	# Moving back from the new way, he comes to a stand before he speeds up along it.
	v = SoldierKeepingGuide.turn_first(Vector2(-10, 0), Vector2(40, 0), 360.0, 1.0 / 60.0)
	assert_almost_eq(v, Vector2(-4, 0), Vector2(0.0001, 0.0001), "he stops first")
	v = SoldierKeepingGuide.turn_first(Vector2(-10, 10), Vector2(40, 0), 360.0, 1.0 / 60.0)
	assert_almost_eq(v, Vector2(-10, 10).move_toward(Vector2.ZERO, 6.0), Vector2(0.0001, 0.0001),
			"all of it, not only what lies across the way")
	# Faster along the new way than he steers for, he brakes and turns at once: the plain step.
	v = SoldierKeepingGuide.turn_first(Vector2(10, 3), Vector2(4, 0), 360.0, 1.0 / 60.0)
	assert_almost_eq(v, Vector2(10, 3).move_toward(Vector2(4, 0), 6.0), Vector2(0.0001, 0.0001),
			"braking, he steers straight for what he steers for")
	assert_eq(SoldierKeepingGuide.turn_first(Vector2(3, 0), Vector2.ZERO, 360.0, 1.0 / 60.0), Vector2.ZERO,
			"to a stand, it is the plain step")
	assert_eq(SoldierKeepingGuide.turn_first(Vector2(3, 0), Vector2(40, 0), 360.0, 1.0 / 60.0), Vector2(9, 0),
			"along the way, it is the plain step")


# --- the block --------------------------------------------------------------------------------

func test_men_keep_on_each_other_by_default() -> void:
	var u: Unit = Unit.new()
	add_child_autofree(u)
	u.seed_sim_soldiers()
	assert_true(u.relational_keeping, "a block keeps on its men unless told otherwise")
	assert_true(u.keeps_relationally(u.soldiers), "so its men step on SoldierKeeping")


func test_a_block_without_discipline_stands_on_its_slots() -> void:
	var u: Unit = Unit.new()
	add_child_autofree(u)
	u.disciplined = false
	u.seed_sim_soldiers()
	assert_false(u.can_keep_relationally(), "its men are not drilled to keep files")
	assert_false(u.keeps_relationally(u.soldiers))


## A block with no files to keep (a mob reforms row-major, cavalry has none) stands on its slots
## even when told to keep on its men (can_keep_relationally), so it has no guide whose role could
## pass when he falls (SoldierKeepingGuide.pass_on).
func test_a_block_with_no_files_to_keep_has_no_guide_to_pass_on() -> void:
	for kind in ["mob", "cavalry"]:
		var u := _block(41 if kind == "mob" else 42)
		if kind == "mob":
			u.file_major_reform_mode = Unit.ReformMode.AUTO
			u.disciplined = false
		else:
			u.is_cavalry = true
		assert_false(u.can_keep_relationally(), "a %s cannot keep on its men" % kind)
		assert_false(u.keeps_relationally(32), "so its men stand on their slots (%s)" % kind)
		u._sim_soldier_hp[_guide(u)] = 0.0
		SoldierKeepingGuide.pass_on(u)
		assert_eq(u.keep_guide_file, -1, "and no guide's role passes (%s)" % kind)


func test_a_block_given_only_the_guides_path_marches_and_halts_in_shape() -> void:
	var u := _block(1)
	assert_true(u.keeps_relationally(32), "the 4 by 8 block keeps on its men")
	assert_eq(u.formation_files(32), 4, "four files")
	var guide: int = _guide(u)
	var mark: Vector2 = u._sim_soldier_pos[guide] + MARCH
	u.guide_path = PackedVector2Array([mark])
	var start: PackedVector2Array = u._sim_soldier_pos.duplicate()
	for _s in range(MARCH_STEPS):
		SoldierBodies.step(u, DT)
	assert_true(u._sim_soldier_pos[guide].distance_to(mark) < SHAPE_TOL,
			"the guide halts on his mark (%.3f wu off)" % u._sim_soldier_pos[guide].distance_to(mark))
	var keeping: Dictionary = SoldierKeepingPlan.plan(u._sim_soldier_file, u.soldier_ranks(32))
	var places: PackedVector2Array = SoldierKeeping.places(u._sim_soldier_pos, u._sim_soldier_facing,
			u._sim_soldier_file, u.soldier_ranks(32), keeping, u.file_pitch_wu(), u.rank_pitch_wu())
	for i in range(32):
		assert_true(u._sim_body_vel[i].length() < 0.5, "man %d has halted" % i)
		assert_true(u._sim_soldier_pos[i].distance_to(places[i]) < SHAPE_TOL,
				"man %d stands on his place on the men (%.3f wu off)" % [i,
				u._sim_soldier_pos[i].distance_to(places[i])])
		# The block halts in the shape it set off in, moved by the guide's march.
		assert_true(u._sim_soldier_pos[i].distance_to(start[i] + MARCH) < SHAPE_TOL,
				"man %d stands where his place in the block, marched on, puts him" % i)


func test_no_mans_target_reads_the_units_position() -> void:
	var a := _block(2)
	var b := _block(2)
	var mark: Vector2 = a._sim_soldier_pos[_guide(a)] + MARCH
	a.guide_path = PackedVector2Array([mark])
	b.guide_path = PackedVector2Array([mark])
	for s in range(MARCH_STEPS / 3):
		# b's position is thrown about every step; a's is left alone.
		b.position = Vector2(-5000.0 + 37.0 * s, 9000.0 - 11.0 * s)
		SoldierBodies.step(a, DT)
		SoldierBodies.step(b, DT)
	assert_eq(b._sim_soldier_pos, a._sim_soldier_pos,
			"every man steps the same, wherever the unit's position is")


func test_no_man_passes_or_runs_into_the_man_ahead() -> void:
	var u := _block(3)
	var guide: int = _guide(u)
	# A march that sets off and stops short: the rear ranks close on men who are braking.
	u.guide_path = PackedVector2Array([u._sim_soldier_pos[guide] + Vector2(0.0, 60.0)])
	var keeping: Dictionary = SoldierKeepingPlan.plan(u._sim_soldier_file, u.soldier_ranks(32))
	var leaders: PackedInt32Array = keeping["leaders"]
	var closest: float = INF
	var least_ahead: float = INF
	for _s in range(MARCH_STEPS / 2):
		SoldierBodies.step(u, DT)
		for i in range(32):
			for j in range(i + 1, 32):
				closest = minf(closest, u._sim_soldier_pos[i].distance_to(u._sim_soldier_pos[j]))
			if leaders[i] != NONE:
				least_ahead = minf(least_ahead,
						(u._sim_soldier_pos[leaders[i]] - u._sim_soldier_pos[i]).dot(u.facing))
	assert_true(least_ahead > 0.5 * u.rank_pitch_wu(),
			"every man stays well behind the man ahead of him (least %.3f wu)" % least_ahead)
	assert_true(closest >= 2.0 * u.soldier_body_radius(),
			"no two men overlap (closest %.3f wu)" % closest)

