extends GutTest
## Relational formation keeping (SoldierKeeping): each man covers the man ahead of him in his file
## and dresses on the man of his rank to his right (Asclepiodotus, Tactics 2.6), and the
## right-hand file leader, the guide, walks his own path. The acceptance case: a block of 4 files
## by 8 ranks, given only the guide's path, marches and halts in shape, and no man's target reads
## Unit.position.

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
## Steps for the oblique march: the guide walks its 120 + 81 wu in about 5 s (300 steps) and halts
## by step 400; the rear ranks have closed and stood by step 650.
const OBLIQUE_STEPS := 1000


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
	var path := PackedVector2Array([Vector2(0, 10), Vector2(10, 10)])
	var s: Dictionary = SoldierKeepingPlan.guide_step(Vector2.ZERO, path, 1.0)
	assert_eq(s["mark"], Vector2(0, 10), "he heads for the first point")
	assert_eq(s["passed"], 0, "and has passed none")
	s = SoldierKeepingPlan.guide_step(Vector2(0, 9.5), path, 1.0)
	assert_eq(s["mark"], Vector2(10, 10), "within reach of it, he heads for the next")
	assert_eq(s["passed"], 1, "having passed the first")
	s = SoldierKeepingPlan.guide_step(Vector2(10, 10), PackedVector2Array([Vector2(10, 10)]), 1.0)
	assert_eq(s["mark"], Vector2(10, 10), "he halts on the last point")
	s = SoldierKeepingPlan.guide_step(Vector2(3, 4), PackedVector2Array(), 1.0)
	assert_eq(s["mark"], Vector2(3, 4), "with no path he stands where he is")


# --- the block --------------------------------------------------------------------------------

func test_keeping_is_off_by_default() -> void:
	var u: Unit = Unit.new()
	add_child_autofree(u)
	assert_false(u.relational_keeping, "a unit keeps to its slots unless told otherwise")
	assert_false(u.keeps_relationally(u.soldiers), "so no man steps on SoldierKeeping")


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


func test_a_block_keeps_its_shape_through_an_oblique_leg_and_a_halt() -> void:
	# The guide marches ahead, then bears off half-left for the last leg (the block faces +y, so its
	# left is +x), the front unchanged, and halts. Every man keeps his place link by link; a man more than half a pitch off his place
	# would stand nearer another man's place than his own.
	var u := _block(4)
	var guide: int = _guide(u)
	var g: Vector2 = u._sim_soldier_pos[guide]
	u.guide_path = PackedVector2Array([g + Vector2(0.0, 120.0), g + Vector2(40.0, 190.0)])
	var half_pitch: float = 0.5 * minf(u.file_pitch_wu(), u.rank_pitch_wu())
	var worst: float = 0.0
	var closest: float = INF
	for _s in range(OBLIQUE_STEPS):
		var k: Dictionary = SoldierKeeping.targets(u, 32)
		var places: PackedVector2Array = k["places"]
		for i in range(32):
			if i != guide:
				worst = maxf(worst, u._sim_soldier_pos[i].distance_to(places[i]))
			for j in range(i + 1, 32):
				closest = minf(closest, u._sim_soldier_pos[i].distance_to(u._sim_soldier_pos[j]))
		SoldierBodies.step(u, DT)
	assert_true(worst < half_pitch,
			"no man falls half a pitch off his place on the men (worst %.3f wu)" % worst)
	assert_true(closest >= 2.0 * u.soldier_body_radius(),
			"no two men overlap (closest %.3f wu)" % closest)
	assert_true(u._sim_soldier_pos[guide].distance_to(g + Vector2(40.0, 190.0)) < SHAPE_TOL,
			"the guide halts on the end of his path")
	var keeping: Dictionary = SoldierKeepingPlan.plan(u._sim_soldier_file, u.soldier_ranks(32))
	var places: PackedVector2Array = SoldierKeeping.places(u._sim_soldier_pos, u._sim_soldier_facing,
			u._sim_soldier_file, u.soldier_ranks(32), keeping, u.file_pitch_wu(), u.rank_pitch_wu())
	for i in range(32):
		assert_true(u._sim_body_vel[i].length() < 0.5, "man %d has halted" % i)
		assert_true(u._sim_soldier_pos[i].distance_to(places[i]) < SHAPE_TOL,
				"man %d stands on his place on the men (%.3f wu off)" % [i,
				u._sim_soldier_pos[i].distance_to(places[i])])
