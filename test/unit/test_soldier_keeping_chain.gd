extends GutTest
## The keeping chain under load: a 16-wide front and a 16-deep file through a start, an oblique leg
## and a halt, and a block whose guide falls. Each man carries his kept men's start-of-tick
## velocity at gain 1 - keep_close_rate * dt and closes the rest of his error at keep_close_rate,
## so each link passes his kept man's motion on one tick late and unamplified (transfer z^-1). No
## man then outruns the guide, and none steps back after the halt faster than the guide himself
## settles onto his mark: those two are the derived bounds.

const DT := 1.0 / 60.0
const NONE := SoldierKeepingPlan.NONE
## Float slack on the derived bounds (wu/s): far under any gait.
const SPEED_EPS := 0.05
## Steps for a leg of 120 wu ahead then 80 wu on the oblique at a walk (about 5 s, 300 steps), the
## halt, and every link of a 16-man chain coming to rest one tick after the man he keeps.
const CHAIN_STEPS := 1500


func _unit(count: int, frontage: int, uid: int) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = count
	u.frontage_override = frontage
	add_child_autofree(u)
	u.uid = uid
	u.facing = Vector2.DOWN
	u.position = Vector2(300.0, 200.0)
	u.seed_sim_soldiers()
	u.relational_keeping = true
	return u


func _guide(u: Unit, count: int) -> int:
	return SoldierKeepingPlan.plan(u._sim_soldier_file.slice(0, count), u.soldier_ranks(count))["guide"]


## Marches `u` ahead and then on `oblique`, and returns the peak speed of any man, the peak speed
## against the march of any man once the guide has halted, and the worst error off his place.
func _march(u: Unit, count: int, oblique: Vector2) -> Dictionary:
	var guide: int = _guide(u, count)
	var g: Vector2 = u._sim_soldier_pos[guide]
	var mark: Vector2 = g + Vector2(0.0, 120.0) + oblique
	u.guide_path = PackedVector2Array([g + Vector2(0.0, 120.0), mark])
	var peak: float = 0.0
	var reverse: float = 0.0
	var guide_peak: float = 0.0
	var guide_reverse: float = 0.0
	var worst: float = 0.0
	var halted := false
	for _s in range(CHAIN_STEPS):
		var places: PackedVector2Array = SoldierKeeping.targets(u, count)["places"]
		for i in range(count):
			if i != guide:
				worst = maxf(worst, u._sim_soldier_pos[i].distance_to(places[i]))
		SoldierBodies.step(u, DT)
		halted = halted or u._sim_soldier_pos[guide].distance_to(mark) < 0.01
		for i in range(count):
			var back: float = -u._sim_body_vel[i].dot(oblique.normalized()) if halted else 0.0
			if i == guide:
				guide_peak = maxf(guide_peak, u._sim_body_vel[i].length())
				guide_reverse = maxf(guide_reverse, back)
			else:
				peak = maxf(peak, u._sim_body_vel[i].length())
				reverse = maxf(reverse, back)
	assert_true(halted, "the guide halts on his mark")
	return {"peak": peak, "reverse": reverse, "worst": worst, "guide_peak": guide_peak,
			"guide_reverse": guide_reverse}


func _check_chain(count: int, frontage: int, oblique: Vector2, what: String) -> void:
	var u := _unit(count, frontage, count + frontage)
	assert_true(u.keeps_relationally(count), "the %s keeps on its men" % what)
	var r: Dictionary = _march(u, count, oblique)
	assert_true(r["peak"] <= u.move_speed * u.superphysical_speed_frac,
			"no man of the %s passes the superphysical cap (peak %.2f)" % [what, r["peak"]])
	assert_true(r["guide_peak"] <= u.guide_speed() + SPEED_EPS, "the guide walks at his gait")
	assert_true(r["peak"] <= r["guide_peak"] + SPEED_EPS,
			"no man of the %s outruns the guide's %.2f wu/s (peak %.2f)" % [what, r["guide_peak"],
			r["peak"]])
	assert_true(r["reverse"] <= r["guide_reverse"] + SPEED_EPS,
			("no man of the %s steps back after the halt faster than the guide settles on his mark "
			+ "(%.3f against %.3f wu/s)") % [what, r["reverse"], r["guide_reverse"]])
	assert_true(r["worst"] < 0.5 * u.rank_pitch_wu(),
			"no man of the %s falls half a pitch off his place (worst %.3f wu)" % [what, r["worst"]])


func test_a_16_wide_front_keeps_through_a_half_left_leg() -> void:
	# The block faces +y, so its left is +x.
	_check_chain(32, 16, Vector2(80.0, 80.0), "16-wide front")


func test_a_16_wide_front_keeps_through_a_half_right_leg() -> void:
	_check_chain(32, 16, Vector2(-80.0, 80.0), "16-wide front")


func test_a_16_deep_file_keeps_through_a_half_left_leg() -> void:
	_check_chain(16, 1, Vector2(80.0, 80.0), "16-deep file")


func test_a_16_deep_file_keeps_through_a_half_right_leg() -> void:
	_check_chain(16, 1, Vector2(-80.0, 80.0), "16-deep file")


# --- a fallen guide -----------------------------------------------------------------------------

## Kills the guide of a 4 by 8 block after `march_steps` (at least one, the tick on which a halted
## guide's mark is set where he stands) and steps on; returns how far any front-rank man ever fell
## back from his furthest point.
func _guide_falls(u: Unit, march_steps: int, marching: bool) -> float:
	var guide: int = _guide(u, 32)
	if marching:
		u.guide_path = PackedVector2Array([u._sim_soldier_pos[guide] + Vector2(0.0, 200.0)])
	for _s in range(march_steps):
		SoldierBodies.step(u, DT)
	var ranks: PackedInt32Array = u.soldier_ranks(32)
	var front: Array = []
	for i in range(32):
		if ranks[i] == 0 and i != guide:
			front.append(i if i < guide else i - 1)   # reap closes the arrays up over him
	u._sim_soldier_hp[guide] = 0.0
	SoldierMelee.reap(u, null)
	assert_eq(u._sim_soldier_pos.size(), 31, "the guide is reaped")
	assert_true(u.keeps_relationally(31), "the block keeps on its men without him")
	var furthest: Dictionary = {}
	var back: float = 0.0
	for _s in range(900):
		SoldierBodies.step(u, DT)
		for i in front:
			furthest[i] = maxf(furthest.get(i, -INF), u._sim_soldier_pos[i].y)
			back = maxf(back, furthest[i] - u._sim_soldier_pos[i].y)
	var y0: float = u._sim_soldier_pos[front[0]].y
	for i in front:
		assert_almost_eq(u._sim_soldier_pos[i].y, y0, 0.5, "the front rank ends level")
	return back


func test_an_undealt_block_does_not_fall_back_a_rank_when_its_guide_falls() -> void:
	var u := _unit(32, 4, 11)
	assert_true(u._sim_soldier_rank.is_empty(), "the block is undealt")
	var back: float = _guide_falls(u, 1, false)
	assert_true(back < 0.5 * u.rank_pitch_wu(), "the front rank holds (fell back %.3f wu)" % back)


func test_a_dealt_block_does_not_fall_back_a_rank_when_its_guide_falls() -> void:
	var u := _unit(32, 4, 12)
	u._sim_soldier_rank = SoldierKeepingPlan.ranks_in_index_order(u._sim_soldier_file)
	var back: float = _guide_falls(u, 1, false)
	assert_true(back < 0.5 * u.rank_pitch_wu(), "the front rank holds (fell back %.3f wu)" % back)


func test_a_marching_block_whose_guide_falls_halts_on_his_mark() -> void:
	var u := _unit(32, 4, 13)
	var mark: Vector2 = u._sim_soldier_pos[_guide(u, 32)] + Vector2(0.0, 200.0)
	_guide_falls(u, 60, true)
	var guide: int = _guide(u, 31)
	assert_true(u._sim_soldier_pos[guide].distance_to(mark) < 0.5,
			"the man who steps up to guide halts on the fallen guide's mark")


func test_a_file_head_dresses_on_his_own_rank_before_the_next_head() -> void:
	# File 1 has lost its leader; file 0's leader dresses on the rank-0 man of file 2, not on
	# file 1's head (a rank-1 man).
	var files := PackedInt32Array([0, 0, 1, 2, 2])
	var ranks := PackedInt32Array([0, 1, 1, 0, 1])
	var k: Dictionary = SoldierKeepingPlan.plan(files, ranks)
	assert_eq(k["dressers"][0], 3, "file 0's leader dresses on the rank-0 man of file 2")
	assert_eq(k["dressers"][2], 4, "file 1's head dresses on the rank-1 man of file 2")
	assert_eq(k["dressers"][1], 2, "file 0's rank-1 man dresses on file 1's head")


# --- the step's guards --------------------------------------------------------------------------

func test_targets_leave_the_guides_path_alone() -> void:
	var u := _unit(32, 4, 14)
	var g: Vector2 = u._sim_soldier_pos[_guide(u, 32)]
	u.guide_path = PackedVector2Array([g, g + Vector2(0.0, 50.0)])
	var k: Dictionary = SoldierKeeping.targets(u, 32)
	assert_eq(k["passed"], 1, "the guide stands on his first point, so he has passed it")
	assert_eq(u.guide_path.size(), 2, "but targets() does not drop it")
	SoldierBodies.step(u, DT)
	assert_eq(u.guide_path.size(), 1, "the step does")


func test_a_turning_block_keeps_to_its_slots() -> void:
	var u := _unit(32, 4, 16)
	assert_true(u.keeps_relationally(32), "the halted block keeps on its men")
	u._engage_turn_target = Vector2.RIGHT   # turning to face an enemy on its flank
	assert_true(u.is_maneuver_turning(), "it is turning")
	assert_false(u.keeps_relationally(32), "so its men take their slots while it turns")


func test_a_rank_array_longer_than_the_men_is_read_for_them() -> void:
	var u := _unit(32, 4, 17)
	var dealt: PackedInt32Array = SoldierKeepingPlan.ranks_in_index_order(u._sim_soldier_file)
	dealt.append(9)
	u._sim_soldier_rank = dealt
	assert_eq(u.soldier_ranks(32), dealt.slice(0, 32), "the first 32 ranks are the men's")
	assert_true(u.keeps_relationally(31), "and a count under the arrays still keeps")


func test_a_man_with_no_facing_keeps_his_ground() -> void:
	var files := PackedInt32Array([0, 1])
	var ranks := PackedInt32Array([0, 0])
	var k: Dictionary = SoldierKeepingPlan.plan(files, ranks)
	var bodies := PackedVector2Array([Vector2(3, 4), Vector2(20, 0)])
	var places: PackedVector2Array = SoldierKeeping.places(bodies,
			PackedVector2Array([Vector2.UP, Vector2.ZERO]), files, ranks, k, 10.0, 9.0)
	assert_eq(places[0], Vector2(3, 4), "dressing on a man with no facing, he stands where he is")


func test_keeping_fields_round_trip_and_default_on_an_old_snapshot() -> void:
	var u := _unit(32, 4, 18)
	u.guide_path = PackedVector2Array([Vector2(1, 2), Vector2(3, 4)])
	u.guide_gait = 30.0
	u.keep_close_rate = 3.5
	var d: Dictionary = u.to_snapshot_dict()
	var back: Unit = Unit.new()
	add_child_autofree(back)
	back.apply_snapshot_dict(d)
	assert_true(back.relational_keeping, "relational_keeping round-trips")
	assert_eq(back.guide_path, u.guide_path, "guide_path round-trips")
	assert_eq(back.guide_gait, 30.0, "guide_gait round-trips")
	assert_eq(back.keep_close_rate, 3.5, "keep_close_rate round-trips")
	var legacy: Dictionary = d.duplicate()
	for key in ["relational_keeping", "guide_path", "guide_gait", "keep_close_rate"]:
		legacy.erase(key)
	var old: Unit = Unit.new()
	add_child_autofree(old)
	old.apply_snapshot_dict(legacy)
	assert_false(old.relational_keeping, "an old snapshot keeps to its slots")
	assert_true(old.guide_path.is_empty(), "with no guide path")
	assert_eq(old.guide_gait, -1.0, "the guide at his walk")
	assert_eq(old.keep_close_rate, 2.0, "and the default closing rate")
	legacy["guide_path"] = [Vector2(5, 6)]
	old.apply_snapshot_dict(legacy)
	assert_eq(old.guide_path, PackedVector2Array([Vector2(5, 6)]), "a plain array is coerced")
