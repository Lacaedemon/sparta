extends GutTest
## Relational keeping at its edges: a guide who falls, an empty block, a block turned about or a
## quarter-turn, the guide's path, the snapshot, and the per-axis velocity a man carries.

const DT := 1.0 / 60.0
const NONE := SoldierKeepingPlan.NONE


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
	return SoldierKeepingPlan.plan(u._sim_soldier_file.slice(0, count), u.soldier_ranks(count),
			u.keep_guide_file)["guide"]


# --- a fallen guide -----------------------------------------------------------------------------

## Kills the guide of a 4 by 8 block after `march_steps` and steps on; returns how far any
## front-rank man ever fell back from his furthest point, after checking the front ends level.
func _guide_falls(u: Unit, march_steps: int) -> float:
	var guide: int = _guide(u, 32)
	var old_file: int = u._sim_soldier_file[guide]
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
	assert_eq(u.keep_guide_file, old_file - 1, "the role passes to the next file to his left")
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
	# The next man of the fallen guide's file has stepped up level with the front.
	var files: PackedInt32Array = u._sim_soldier_file
	var head_y: float = -INF
	for i in range(31):
		if files[i] == old_file:
			head_y = maxf(head_y, u._sim_soldier_pos[i].y)
	assert_almost_eq(head_y, y0, 0.5, "the fallen guide's file has closed up to the front")
	return back


func test_an_undealt_block_holds_its_front_when_its_guide_falls_at_once() -> void:
	var u := _unit(32, 4, 11)
	assert_true(u._sim_soldier_rank.is_empty(), "the block is undealt")
	var back: float = _guide_falls(u, 0)
	assert_true(back < 0.01, "no front-rank man steps back (%.3f wu)" % back)


func test_a_dealt_block_holds_its_front_when_its_guide_falls() -> void:
	var u := _unit(32, 4, 12)
	u._sim_soldier_rank = SoldierKeepingPlan.ranks_in_index_order(u._sim_soldier_file)
	var back: float = _guide_falls(u, 30)
	assert_true(back < 0.01, "no front-rank man steps back (%.3f wu)" % back)


func test_a_marching_block_whose_guide_falls_halts_in_shape() -> void:
	var u := _unit(32, 4, 13)
	var guide: int = _guide(u, 32)
	var left: Vector2 = u._sim_soldier_pos[guide + 1 if guide < 3 else guide - 1]
	var interval: Vector2 = left - u._sim_soldier_pos[guide]
	var mark: Vector2 = u._sim_soldier_pos[guide] + Vector2(0.0, 200.0)
	u.guide_path = PackedVector2Array([mark])
	_guide_falls(u, 60)
	var g2: int = _guide(u, 31)
	assert_true(u._sim_soldier_pos[g2].distance_to(mark + interval) < 0.5,
			"the new guide halts on the old guide's mark, one interval to its left")


func test_a_file_head_dresses_on_his_own_rank_before_the_next_head() -> void:
	# File 1 has lost its leader; file 0's leader dresses on the rank-0 man of file 2, not on
	# file 1's head (a rank-1 man).
	var files := PackedInt32Array([0, 0, 1, 2, 2])
	var ranks := PackedInt32Array([0, 1, 1, 0, 1])
	var k: Dictionary = SoldierKeepingPlan.plan(files, ranks)
	assert_eq(k["dressers"][0], 3, "file 0's leader dresses on the rank-0 man of file 2")
	assert_eq(k["dressers"][2], 4, "file 1's head dresses on the rank-1 man of file 2")
	assert_eq(k["dressers"][1], 2, "file 0's rank-1 man dresses on file 1's head")


func test_files_right_of_a_passed_guide_dress_on_their_left() -> void:
	var files := PackedInt32Array([0, 1, 2, 2])
	var ranks := PackedInt32Array([0, 0, 1, 2])
	var k: Dictionary = SoldierKeepingPlan.plan(files, ranks, 1)
	assert_eq(k["guide"], 1, "file 1's leader is the guide")
	assert_eq(k["dressers"][0], 1, "file 0 dresses on him, to its right")
	assert_eq(k["dressers"][2], 1, "file 2's head, with no man of his rank to his left, on him")
	assert_eq(k["dressers"][3], NONE, "and the man behind him covers his file leader")


# --- the step's guards --------------------------------------------------------------------------

func test_a_block_with_no_men_steps_without_keeping() -> void:
	var u := _unit(4, 2, 14)
	for i in range(4):
		u._sim_soldier_hp[i] = 0.0
	SoldierMelee.reap(u, null)
	assert_eq(u._sim_soldier_pos.size(), 0, "every man has fallen")
	SoldierBodies.step(u, DT)
	u.relational_keeping = false
	SoldierBodies.step(u, DT)
	assert_true(u.guide_path.is_empty(), "and nothing was kept")


func test_a_guide_with_no_path_holds_by_his_own_body() -> void:
	var u := _unit(32, 4, 15)
	var guide: int = _guide(u, 32)
	SoldierBodies.step(u, DT)
	assert_true(u.guide_path.is_empty(), "no point is written for him")
	var shoved: Vector2 = u._sim_soldier_pos[guide] + Vector2(6.0, 0.0)
	u._sim_soldier_pos[guide] = shoved
	SoldierBodies.step(u, DT)
	assert_true(u._sim_soldier_pos[guide].distance_to(shoved) < 0.01,
			"shoved, he stands where he is rather than walking back to a remembered point")


func test_a_man_goes_round_his_halted_leader_to_his_place() -> void:
	# A file of two facing +y. The rear man stands off to the leader's left, a little ahead of him
	# and clear of touching him; his way back to his place behind passes beside the leader.
	var u := _unit(2, 1, 21)
	var guide: int = _guide(u, 2)
	var rear: int = 1 - guide
	var lead: Vector2 = u._sim_soldier_pos[guide]
	u._sim_soldier_pos[rear] = lead + Vector2(-8.8, 5.26)
	for _s in range(600):
		SoldierBodies.step(u, DT)
	var place: Vector2 = SoldierKeeping.targets(u, 2)["places"][rear]
	assert_true(u._sim_soldier_pos[rear].distance_to(place) < 0.45,
			"the rear man reaches his place (%.2f wu off)" % u._sim_soldier_pos[rear].distance_to(place))


func test_a_man_walked_into_is_not_pushed() -> void:
	# A man standing at the origin; the man behind him, touching, walks into him at 20 wu/s.
	var other := Vector2(0.0, -5.0)
	assert_eq(SoldierBodies.closing_on(Vector2.ZERO, Vector2.ZERO, other, Vector2(0.0, 20.0), 8.1),
			Vector2.ZERO, "the man standing is not moved")
	assert_eq(SoldierBodies.closing_on(Vector2.ZERO, Vector2(0.0, 3.0), other, Vector2(0.0, 20.0), 8.1),
			Vector2.ZERO, "nor is one already stepping away")
	assert_eq(SoldierBodies.closing_on(other, Vector2(0.0, 20.0), Vector2.ZERO, Vector2(0.0, 5.0), 8.1),
			Vector2(0.0, 15.0), "the walker loses only his speed into him beyond the man's own")


func test_targets_leave_the_guides_path_alone() -> void:
	var u := _unit(32, 4, 16)
	var g: Vector2 = u._sim_soldier_pos[_guide(u, 32)]
	u.guide_path = PackedVector2Array([g, g + Vector2(0.0, 50.0)])
	var k: Dictionary = SoldierKeeping.targets(u, 32)
	assert_eq(k["passed"], 1, "the guide stands on his first point, so he has passed it")
	assert_eq(u.guide_path.size(), 2, "but targets() does not drop it")
	SoldierBodies.step(u, DT)
	assert_eq(u.guide_path.size(), 1, "the step does")


func test_a_turning_or_turned_block_keeps_to_its_slots() -> void:
	var u := _unit(32, 4, 17)
	assert_true(u.keeps_relationally(32), "the halted block keeps on its men")
	u._engage_turn_target = Vector2.RIGHT   # turning to face an enemy on its flank
	assert_false(u.keeps_relationally(32), "its men take their slots while it turns")
	u._engage_turn_target = Vector2.ZERO
	u._formation_mirror_x = true   # after an about-face its files run right to left
	assert_false(u.keeps_relationally(32), "and after an about-face")
	u._formation_mirror_x = false
	u._formation_angle = PI / 2.0   # after a quarter-turn its files run front to back
	assert_true(u.keeps_relationally(32), "standing after a quarter-turn it keeps on the same men")
	u.current_order = Order.new_move(u.position + Vector2(200.0, 0.0), 0, Unit.GAIT_WALK)
	u.move_target = u.position + Vector2(200.0, 0.0)
	u.has_move_target = true
	assert_true(u.keeps_relationally(32), "and marching off so")
	u.current_order.children = [Order.new_quarter_turn(1), Order.new_move(u.move_target)]
	u.current_order._active_child = 1
	assert_true(u.keeps_relationally(32), "or on a march whose order turned them itself")
	u.current_order.children = [Order.new_wheel(1), Order.new_move(u.move_target)]
	assert_false(u.keeps_relationally(32), "but not once its order wheeled them on the slot grid")
	u.current_order = null
	u.has_move_target = false
	u._formation_angle = 0.0
	u._grid_lag = PI / 4.0   # a resquaring grid unwinding an eighth-turn fold
	u._grid_lag_resquare = true
	assert_false(u.keeps_relationally(32), "and while its grid unwinds a resquaring fold")


## Whoever stood before a man and beside him still does once each has turned where he stands: so the
## guide, who stands `off` from where the grid has him, stays there, and the others come to their
## distances from him, not back to the grid.
func test_men_who_turned_in_their_places_keep_on_the_same_men() -> void:
	var off := Vector2(5.0, 0.0)
	var turns: Dictionary = {"to the left": func(b: Unit) -> void: b.quarter_turn(-1),
			"to the right": func(b: Unit) -> void: b.quarter_turn(1),
			"about": func(b: Unit) -> void: b.conversio()}
	for turn: String in turns:
		var u := _unit(32, 4, 40)
		var guide: int = _guide(u, 32)
		var stood: PackedVector2Array = u._sim_soldier_pos.duplicate()
		for i in range(32):
			u._sim_soldier_pos[i] += off   # they all stand off their places, so none has to go anywhere
		turns[turn].call(u)
		var farthest: float = 0.0
		for _s in range(300):
			u._physics_process(DT)
			SoldierBodies.step(u, DT)
			for i in range(32):
				farthest = maxf(farthest, u._sim_soldier_pos[i].distance_to(stood[i] + off))
		assert_false(u.is_maneuver_turning(), "%s: the turn is made" % turn)
		assert_true(u.keeps_relationally(32), "%s: they keep on each other" % turn)
		assert_lt(farthest, 0.05, "%s: turning moves no man (%.3f wu)" % [turn, farthest])
		u._sim_soldier_pos[guide] += off
		for _s in range(900):
			SoldierBodies.step(u, DT)
		var worst: float = 0.0
		for i in range(32):
			worst = maxf(worst, u._sim_soldier_pos[i].distance_to(stood[i] + 2.0 * off))
		assert_lt(worst, 0.5, "%s: they come to their distances from the guide (%.3f wu off)" % [turn, worst])


func test_an_about_face_baked_into_the_files_relabels_the_guides_file() -> void:
	var u := _unit(32, 4, 22)
	u.keep_guide_file = 1
	u._formation_mirror_x = true
	u._bake_formation_mirror()
	assert_eq(u.keep_guide_file, u._file_assignment_files - 2, "the guide's file is counted from the other flank")


func test_the_guides_file_is_relabelled_though_the_files_wait_to_be_filled_afresh() -> void:
	var u := _unit(32, 4, 22)
	u.keep_guide_file = 1
	u._formation_mirror_x = true
	u._sim_soldier_file.resize(31)   # a man lost whom no query has closed up yet
	u._bake_formation_mirror()
	assert_eq(u.keep_guide_file, u._file_assignment_files - 2, "the guide's file is counted from the other flank")


func test_a_guide_stopped_on_his_mark_by_the_man_behind_him_is_not_sent_back() -> void:
	var u := _unit(32, 4, 23)
	var guide: int = _guide(u, 32)
	var behind: int = SoldierKeeping.targets(u, 32)["followers"][guide]
	var back: Vector2 = -u.facing
	# He stands just clear of touching that man and backs onto a mark within the touch.
	u._sim_soldier_pos[guide] = u._sim_soldier_pos[behind] \
			- back * (SoldierBodies.standoff_min_sep(u) - 0.05)
	u.guide_path = PackedVector2Array([u._sim_soldier_pos[guide] + back * 0.02])
	u._sim_body_vel[guide] = back * 5.0
	SoldierBodies.step(u, DT)
	var kept: float = u._sim_body_vel[guide].dot(back)
	assert_gt(kept, -0.01, "he stops, and is not thrown forward (%.3f wu/s)" % kept)


func test_a_rank_array_longer_than_the_men_is_read_for_them() -> void:
	var u := _unit(32, 4, 18)
	var dealt: PackedInt32Array = SoldierKeepingPlan.ranks_in_index_order(u._sim_soldier_file)
	dealt.append(9)
	u._sim_soldier_rank = dealt
	assert_eq(u.soldier_ranks(32), dealt.slice(0, 32), "the first 32 ranks are the men's")
	assert_true(u.keeps_relationally(31), "and a count under the arrays still keeps")


func test_a_guide_gait_above_the_jog_is_walked() -> void:
	var u := _unit(32, 4, 19)
	var guide: int = _guide(u, 32)
	u.guide_gait = u.jog_speed + 10.0
	u.guide_path = PackedVector2Array([u._sim_soldier_pos[guide] + Vector2(0.0, 400.0)])
	var peak: float = 0.0
	for _s in range(300):
		SoldierBodies.step(u, DT)
		peak = maxf(peak, u._sim_body_vel[guide].length())
	assert_eq(u.state, Unit.State.IDLE, "the block reads IDLE")
	assert_almost_eq(peak, u.guide_gait, 0.05, "and its guide still reaches his gait")


# --- places and what a man carries --------------------------------------------------------------

func test_a_man_carries_his_leaders_motion_across_and_his_dressers_along() -> void:
	# Two files by two ranks facing up (-y), the right being +x. The rear man of file 0 covers his
	# leader (man 0) and dresses on the rear man of file 1 (man 3).
	var files := PackedInt32Array([0, 1, 0, 1])
	var ranks := PackedInt32Array([0, 0, 1, 1])
	var k: Dictionary = SoldierKeepingPlan.plan(files, ranks)
	var vels := PackedVector2Array([Vector2(3, 7), Vector2.ZERO, Vector2.ZERO, Vector2(11, -13)])
	var facings := PackedVector2Array([Vector2.UP, Vector2.UP, Vector2.UP, Vector2.UP])
	var carried: PackedVector2Array = SoldierKeeping.places(vels, facings, files, ranks, k, 0.0, 0.0)
	assert_eq(carried[2], Vector2(3, -13), "across from his leader, along from his dressing man")


func test_a_man_with_no_facing_keeps_his_ground() -> void:
	var files := PackedInt32Array([0, 1])
	var ranks := PackedInt32Array([0, 0])
	var k: Dictionary = SoldierKeepingPlan.plan(files, ranks)
	var bodies := PackedVector2Array([Vector2(3, 4), Vector2(20, 0)])
	var places: PackedVector2Array = SoldierKeeping.places(bodies,
			PackedVector2Array([Vector2.UP, Vector2.ZERO]), files, ranks, k, 10.0, 9.0)
	assert_eq(places[0], Vector2(3, 4), "dressing on a man with no facing, he stands where he is")


func test_keeping_fields_round_trip_and_default_on_an_old_snapshot() -> void:
	var u := _unit(32, 4, 20)
	u.guide_path = PackedVector2Array([Vector2(1, 2), Vector2(3, 4)])
	u.guide_gait = 30.0
	u.keep_close_rate = 3.5
	u.keep_guide_file = 2
	u._guide_held_route = PackedVector2Array([Vector2(7, 8)])
	u._guide_held_pace = 12.5
	u._forming_on_new_front = true
	u._kept_on_men = true
	var d: Dictionary = u.to_snapshot_dict()
	u._guide_held_route[0] = Vector2(9, 9)
	assert_eq(d["guide_held_route"], PackedVector2Array([Vector2(7, 8)]),
			"an edit after the snapshot leaves the held route in it as it was")
	var back: Unit = Unit.new()
	add_child_autofree(back)
	back.apply_snapshot_dict(d)
	assert_eq(back._guide_held_route, PackedVector2Array([Vector2(7, 8)]), "the held route round-trips")
	assert_eq(back._guide_held_pace, 12.5, "the held pace round-trips")
	assert_true(back._forming_on_new_front, "forming on a new front round-trips")
	assert_true(back._kept_on_men, "whether the men kept on each other round-trips")
	assert_true(back.relational_keeping, "relational_keeping round-trips")
	assert_eq(back.guide_path, u.guide_path, "guide_path round-trips")
	assert_eq(back.guide_gait, 30.0, "guide_gait round-trips")
	assert_eq(back.keep_close_rate, 3.5, "keep_close_rate round-trips")
	assert_eq(back.keep_guide_file, 2, "keep_guide_file round-trips")
	var legacy: Dictionary = d.duplicate()
	for key in ["relational_keeping", "guide_path", "guide_gait", "keep_close_rate", "keep_guide_file",
			"guide_held_route", "guide_held_pace", "forming_on_new_front", "kept_on_men"]:
		legacy.erase(key)
	var old: Unit = Unit.new()
	add_child_autofree(old)
	old.apply_snapshot_dict(legacy)
	assert_false(old.relational_keeping, "an old snapshot keeps to its slots")
	assert_true(old.guide_path.is_empty(), "with no guide path")
	assert_eq(old.guide_gait, -1.0, "the guide at his walk")
	assert_eq(old.keep_close_rate, Unit.KEEP_CLOSE_RATE, "the default closing rate")
	assert_eq(old.keep_guide_file, -1, "and the right-hand file's leader as guide")
	assert_true(old._guide_held_route.is_empty() and old._guide_held_pace == 0.0,
			"the guide holding nothing")
	assert_false(old._forming_on_new_front, "not forming on a new front")
	assert_false(old._kept_on_men, "and its men not yet keeping on each other")
	legacy["guide_path"] = [Vector2(5, 6)]
	old.apply_snapshot_dict(legacy)
	assert_eq(old.guide_path, PackedVector2Array([Vector2(5, 6)]), "a plain array is coerced")


func test_a_snapshot_keeps_the_path_it_was_taken_with() -> void:
	var u := _unit(32, 4, 23)
	var guide: int = _guide(u, 32)
	u.guide_path = PackedVector2Array([u._sim_soldier_pos[guide] + Vector2(0.0, 200.0)])
	var taken := PackedVector2Array(u.guide_path)
	var d: Dictionary = u.to_snapshot_dict()
	u.guide_path[0] = Vector2.ZERO   # an in-place edit of the live path
	assert_eq(PackedVector2Array(d["guide_path"]), taken, "an edit of the live path is not the snapshot's")
	u.guide_path[0] = taken[0]
	var held: PackedVector2Array = u.guide_path   # a reference, as a caller may hold one
	u._sim_soldier_hp[guide] = 0.0
	SoldierMelee.reap(u, null)
	assert_ne(u.guide_path, taken, "the path moves with the guide's role")
	assert_eq(PackedVector2Array(d["guide_path"]), taken, "but not the snapshot's")
	assert_eq(held, taken, "nor the array the unit held before")


## Every man has fallen while the guide waited for a reserve's file: there is no role left to give.
func test_a_block_with_no_men_left_gives_no_role_to_the_right() -> void:
	var u := _unit(8, 4, 31)
	u.guide_awaits_right = true
	u.keep_guide_file = 2
	u.soldiers = 0
	SoldierKeepingGuide.give_to_the_right(u, DT)
	assert_true(u.guide_awaits_right, "nobody takes it")
	assert_eq(u.keep_guide_file, 2, "and the file it is pinned to stands")
