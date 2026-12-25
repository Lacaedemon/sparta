extends GutTest
## The standalone reform primitive (Unit.reform_ranks) and its wiring into the rear-move
## composite: after an about-face, a depleted unit's short/partial rank -- previously the
## safe REAR rank -- sits at the NEW front purely by the facing flip. The reform re-squares
## the slot grid to the new heading so a full rank fronts it again (a countermarch: the
## bodies march themselves onto the re-squared slots; no index-aligned array is relabelled).
## Isolated-unit tests: _think() plus SoldierBodies.step() driven tick by tick, no Battle
## scene -- see test_reform_battle.gd for the full-scene proof.

const TICK: float = 1.0 / 60.0


## A seeded unit whose grid has a PARTIAL last rank: 60 men at 8 files = 7 full ranks + 4.
func _make_partial_unit() -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = 60
	add_child_autofree(u)
	u.position = Vector2.ZERO
	u.facing = Vector2.DOWN
	u.frontage_override = 8
	u.seed_sim_soldiers()
	return u


## A seeded unit whose grid is FULL: 24 men at 8 files = exactly 3 ranks.
func _make_full_unit() -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = 24
	add_child_autofree(u)
	u.position = Vector2.ZERO
	u.facing = Vector2.DOWN
	u.frontage_override = 8
	u.seed_sim_soldiers()
	return u


## How many bodies stand in the unit's FRONT row: within half a rank spacing of the
## front-most body, measured by projection onto the unit's facing.
func _front_row_count(u: Unit) -> int:
	var best: float = -INF
	var proj: PackedFloat32Array = PackedFloat32Array()
	for p in u._sim_soldier_pos:
		var d: float = (p - u.position).dot(u.facing)
		proj.push_back(d)
		best = maxf(best, d)
	var count: int = 0
	for d in proj:
		if best - d < Unit.FORMATION_SPACING * 0.5:
			count += 1
	return count


## True when body `index` stands in the unit's FRONT row (within half a spacing of the
## front-most body's projection onto facing) -- the mirror of _in_rear_row below.
func _in_front_row(u: Unit, index: int) -> bool:
	var best: float = -INF
	for p in u._sim_soldier_pos:
		best = maxf(best, (p - u.position).dot(u.facing))
	var d: float = (u._sim_soldier_pos[index] - u.position).dot(u.facing)
	return best - d < Unit.FORMATION_SPACING * 0.5


## True when body `index` stands in the unit's REAR row (within half a spacing of the
## rear-most body's projection onto facing).
func _in_rear_row(u: Unit, index: int) -> bool:
	var worst: float = INF
	for p in u._sim_soldier_pos:
		worst = minf(worst, (p - u.position).dot(u.facing))
	var d: float = (u._sim_soldier_pos[index] - u.position).dot(u.facing)
	return d - worst < Unit.FORMATION_SPACING * 0.5


## One sim tick of the isolated unit: the full unit layer (thinking, movement, and the
## stale-momentum reset an idle unit relies on -- _think alone would leave a phantom
## _approach_velocity feeding forward into the bodies after a march arrives) plus the
## soldier-body arrival, the same two layers Battle drives each physics tick.
func _tick(u: Unit) -> void:
	u._physics_process(TICK)
	SoldierBodies.step(u, TICK)


# --- the primitive ----------------------------------------------------------

func test_reform_noops_on_a_grid_already_square_to_the_heading() -> void:
	var u := _make_partial_unit()
	assert_false(u.reform_ranks(), "nothing to reform: the front rank is already full")
	assert_eq(u._formation_angle, 0.0)


func test_reform_resquares_a_flipped_partial_grid() -> void:
	var u := _make_partial_unit()
	# Exactly what a settled about-face leaves: facing reversed, the turn absorbed into
	# _formation_angle so the slots still reproduce every body's held position -- which
	# puts the partial rank at the NEW front.
	u.facing = Vector2.UP
	u._formation_angle = PI
	assert_true(u._reform_bodies_settled(), "the settled flip reproduces the held positions")
	assert_true(u.reform_ranks(), "a flipped partial grid has a short rank leading: reform")
	assert_eq(u._formation_angle, 0.0, "the grid is re-squared to the current heading")
	assert_false(u._reform_bodies_settled(),
		"the re-squared slots moved out from under the bodies: the countermarch has to run")


func test_reform_noops_on_a_flipped_full_grid() -> void:
	var u := _make_full_unit()
	u.facing = Vector2.UP   # a settled about-face: facing reversed, turn absorbed
	u._formation_angle = PI
	assert_false(u.reform_ranks(),
		"a full grid is centre-symmetric: the flip already fronts a full rank")
	assert_eq(u._formation_angle, PI, "the folded flip is left alone")


func test_reform_noops_on_a_single_rank() -> void:
	var u: Unit = Unit.new()
	u.max_soldiers = 6
	add_child_autofree(u)
	u.facing = Vector2.DOWN
	u.frontage_override = 8   # clamped to max_soldiers: 6 men in one single rank
	u.seed_sim_soldiers()
	u.facing = Vector2.UP   # a settled about-face: facing reversed, turn absorbed
	u._formation_angle = PI
	assert_false(u.reform_ranks(), "one rank IS the fullest rank; a flip only mirrors it")


## Regression: the single-rank early return above is scoped to the ABOUT-FACE (+-PI) fold
## specifically -- it used to fire for ANY fold angle, so a single-rank grid folded by a
## quarter-turn (e.g. a maneuver's own in-place pivot) never re-squared: reform_ranks()
## returned false and left _formation_angle standing, instead of dropping the fold like
## any other shape at a non-PI angle.
func test_reform_resquares_a_single_rank_folded_by_a_quarter_turn() -> void:
	var u: Unit = Unit.new()
	u.max_soldiers = 6
	add_child_autofree(u)
	u.facing = Vector2.DOWN
	u.frontage_override = 8   # clamped to max_soldiers: 6 men in one single rank
	u.seed_sim_soldiers()
	u.facing = Vector2.RIGHT   # a settled 90-degree turn: facing rotated, turn absorbed
	u._formation_angle = -PI * 0.5
	assert_true(u.reform_ranks(),
		"a quarter-turn genuinely rotates the grid axis, even for a single rank -- unlike " +
		"the about-face's point-reflection no-op, this fold is not a mirror of the same row")
	assert_eq(u._formation_angle, 0.0, "the grid is re-squared to the current heading")


func test_bodies_settle_check_is_true_right_after_seeding() -> void:
	var u := _make_partial_unit()
	assert_true(u._reform_bodies_settled(), "seeded bodies stand exactly on their slots")


# --- the rear-move composite ------------------------------------------------

## Arm a rear-move composite as Battle._apply_order_cmd does: a MOVE order carrying the
## reform choice, made current, with the about-face TURN phase armed on it.
func _arm_rear_move(u: Unit, dest: Vector2, reform: bool) -> Order:
	var o := Order.new_move(dest)
	o.reform = reform
	u.set_current_order(o)
	u.has_move_target = false
	assert_true(u.begin_about_face(o), "the about-face armed")
	return o


func test_rear_move_with_reform_holds_the_march_until_the_ranks_re_form() -> void:
	var u := _make_partial_unit()
	var dest := Vector2(0, -200)   # straight behind a DOWN-facing unit
	_arm_rear_move(u, dest, true)   # the drilled variant: reform before stepping off

	# Run the turn out; the march must not start, and the reform hold must arm instead.
	var turn_budget: int = int(ceil(PI / Unit.CONVERSIO_TURN_RATE / TICK)) + 10
	for _i in range(turn_budget):
		_tick(u)
		if not u.is_order_turning():
			break
	assert_false(u.is_order_turning(), "the about-face completed within its budget")
	assert_false(u.has_move_target, "no march yet: the reform phase holds it")
	assert_gt(u.active_leaf().reform_timer, 0.0, "the reform hold armed on conversio completion")
	assert_true(u.active_leaf().reform_until_settled, "the hold ends on settle, not a fixed countdown")

	# Run the reform out: the march commits once every body stands on its re-squared slot,
	# within the timeout the unit derived from its own depth and pace.
	var reform_budget: int = int(ceil(u._reform_timeout() / TICK)) + 10
	var held_ticks: int = 0
	for _i in range(reform_budget):
		if u.has_move_target:
			break
		held_ticks += 1
		_tick(u)
	assert_true(u.has_move_target, "the parked march commits after the reform")
	assert_eq(u.move_target, dest, "to the parked rear destination")
	assert_gt(held_ticks, 5, "an actual hold happened (the reform takes real time)")
	assert_true(u._reform_bodies_settled(), "the march waited for the ranks, not a timer")
	assert_eq(_front_row_count(u), 8,
		"a FULL rank fronts the new heading at step-off (files = 8), not the 4-man partial")
	# Under hold-ground reform, bodies in full-depth files hold their ground and the short rear rank stays leading at the new front
	for i in range(56, 60):
		assert_true(_in_front_row(u, i),
			"partial-rank body %d holds ground and remains at the new FRONT" % i)


func test_hasty_rear_move_marches_at_once_and_reforms_on_arrival() -> void:
	var u := _make_partial_unit()
	var dest := Vector2(0, -60)   # short rear leg so the march fits a tight tick budget
	_arm_rear_move(u, dest, false)   # the hasty variant: reform is deferred, not skipped

	var turn_budget: int = int(ceil(PI / Unit.CONVERSIO_TURN_RATE / TICK)) + 10
	for _i in range(turn_budget):
		_tick(u)
		if u.has_move_target:
			break
	assert_true(u.has_move_target, "the march starts straight off the about-face")
	assert_false(u._reform_holding(), "no reform hold for a hasty order")
	assert_true(u._reform_on_arrival, "the reform is parked for arrival instead")
	assert_eq(_front_row_count(u), 4,
		"in haste the flipped grid marches as-is: the 4-man partial rank leads the transit")

	# March to arrival (~55 px at walk pace), then let the deferred reform settle.
	var march_budget: int = int(ceil(60.0 / maxf(u.walk_speed * 0.5, 1.0) / TICK)) + 60
	for _i in range(march_budget):
		_tick(u)
		if not u.has_move_target:
			break
	assert_false(u.has_move_target, "the march arrived within its budget")
	assert_false(u._reform_on_arrival, "the deferred reform fired on arrival")
	assert_eq(u._formation_angle, 0.0, "and re-squared the grid to the heading")
	var settle_budget: int = int(ceil(u._reform_timeout() / TICK)) + 10
	for _i in range(settle_budget):
		_tick(u)
		if u._reform_bodies_settled():
			break
	assert_true(u._reform_bodies_settled(), "the bodies re-formed at the destination")
	assert_eq(_front_row_count(u), 8, "a FULL rank fronts the heading at the destination")
	# Under hold-ground reform on arrival, bodies in full-depth files hold their ground and the short rear rank stays leading at the new front
	for i in range(56, 60):
		assert_true(_in_front_row(u, i), "partial-rank body %d holds ground and remains at the front" % i)


func test_interrupted_about_face_drops_the_parked_reform_with_the_march() -> void:
	var u := _make_partial_unit()
	var o := _arm_rear_move(u, Vector2(0, -200), true)
	var turn_leaf := o.active_leaf()   # captured before the interrupt settles it
	# A legacy march starts under the turn (an append-style pre-empt): the turn settles and
	# the order retires, taking the parked rear march AND its reform choice with it.
	u.has_move_target = true
	u.move_target = Vector2(300, 0)
	u._think(TICK)
	assert_eq(turn_leaf.turn_target, Vector2.ZERO, "the interrupting order cancels the about-face")
	assert_null(u.current_order, "the turning order retired, dropping its parked march")
	assert_false(u._reform_holding(), "and no reform hold survives it")


# --- regression: engage-turn / face-snap folds must not disturb an active mirror ------------
# _settle_engage_turn() and _face_dir()'s snap-absorb branch each fold a rotation into
# _formation_angle specifically to hold `ang` (soldier_world_slots' rotation) INVARIANT across
# the facing change so bodies don't surge. _formation_mirror_x has no bearing on whether `ang`
# is invariant, so clearing it inside either fold -- forcing it to a new value in the SAME tick
# `ang` is held constant -- flips every off-centre soldier's sign for that tick even though the
# rotation itself didn't change, reproducing the exact point-reflection/flank-swap bug this
# file's countermarch fix exists to eliminate, just triggered by a combat re-face instead of a
# reform (reachable whenever a unit engages combat, or gets a fresh chase target, while still
# marching off a countermarched reform -- the mirror flag stays true through that whole march).

## After reform_ranks() arms the mirror (the exact settled-about-face state
## test_reform_resquares_a_flipped_partial_grid stages), completing an unrelated engage-turn
## must not change ANY soldier's computed world slot -- that's the whole point of the fold. If
## _formation_mirror_x is wrongly cleared inside _settle_engage_turn(), the mirrored bodies'
## slots flip sign in this same tick even though nothing about the rotation changed.
func test_engage_turn_settle_does_not_disturb_an_active_countermarch_mirror() -> void:
	var u := _make_partial_unit()
	u.facing = Vector2.UP
	u._formation_angle = PI
	assert_true(u.reform_ranks(), "arms the countermarch mirror")
	assert_true(u._formation_mirror_x, "precondition: the mirror is active")
	var before: PackedVector2Array = u.soldier_world_slots(u.soldiers)

	# Arm and complete a small engage-turn in one step (facing already at the target, so
	# _settle_engage_turn's own fold turned angle is zero -- ang is trivially unchanged, which
	# is exactly the case that must leave every slot untouched).
	u._engage_turn_start_facing = u.facing
	u._engage_turn_target = u.facing
	u._settle_engage_turn()

	assert_true(u._formation_mirror_x,
		"the mirror survives an engage-turn settle: it doesn't affect ang invariance")
	var after: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	for i in range(before.size()):
		assert_true(before[i].is_equal_approx(after[i]),
			"soldier %d's slot must not move: _settle_engage_turn holds ang constant" % i)


## Same regression, via _face_dir's large-snap fold instead of _settle_engage_turn.
func test_face_dir_snap_absorb_does_not_disturb_an_active_countermarch_mirror() -> void:
	var u := _make_partial_unit()
	u.facing = Vector2.UP
	u._formation_angle = PI
	assert_true(u.reform_ranks(), "arms the countermarch mirror")
	assert_true(u._formation_mirror_x, "precondition: the mirror is active")
	var before: PackedVector2Array = u.soldier_world_slots(u.soldiers)

	# A large snap (well past FACING_SNAP_ABSORB_THRESHOLD) folds into _formation_angle instead
	# of just rotating facing directly -- the branch under test.
	var large_snap: Vector2 = u.facing.rotated(PI * 0.9)
	u._face_dir(large_snap)

	assert_true(u._formation_mirror_x,
		"the mirror survives a face_dir snap-absorb: it doesn't affect ang invariance")
	var after: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	for i in range(before.size()):
		assert_true(before[i].is_equal_approx(after[i]),
			"soldier %d's slot must not move: the snap-absorb fold holds ang constant" % i)


# --- hold-ground reform (a rally, not an ordered drill) ---------------------
# reform_ranks(true) owes the same re-squared FOOTPRINT as the drill without marching the
# block through itself to reach it: re-squaring is a depth reflection, and reversing each
# file's own rank order cancels it. A rally takes this variant -- nothing ordered a
# countermarch there, the fold is only bookkeeping the flight left behind.


## Men in a file the partial rear rank reached are already standing where the re-squared
## grid wants them, so their slots must not move at all.
func test_hold_ground_reform_leaves_the_full_depth_files_standing_still() -> void:
	var u := _make_partial_unit()   # 60 at 8 files: files 2-5 are 8 deep, 0/1/6/7 are 7
	assert_true(u._effective_file_major_reform(),
		"precondition: units default to the file-major layout this reform reverses")
	u.facing = Vector2.UP
	u._formation_angle = PI
	var before: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	assert_true(u.reform_ranks(true), "a flipped partial grid reforms")

	var after: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var pitch: float = u.rank_pitch_wu()
	var still: int = 0
	var stepped: int = 0
	for i in range(before.size()):
		var moved: float = before[i].distance_to(after[i])
		if moved < 0.001:
			still += 1
		else:
			stepped += 1
			assert_almost_eq(moved, pitch, 0.001,
				"soldier %d closes up by exactly one rank pitch, not the block's depth" % i)
	assert_eq(still, 32, "the four 8-deep files (32 men) hold the ground they are on")
	assert_eq(stepped, 28, "only the four short files close up behind them")


## The reversal must not cost the reform its purpose: a FULL rank still ends up leading,
## which is the shape change the short files step forward to produce.
func test_hold_ground_reform_still_brings_a_full_rank_to_the_front() -> void:
	var u := _make_partial_unit()
	u.facing = Vector2.UP
	u._formation_angle = PI
	assert_eq(_front_slot_count(u), 4,
		"precondition: the flip leaves the 4-man partial rank leading")
	assert_true(u.reform_ranks(true), "a flipped partial grid reforms")
	assert_eq(_front_slot_count(u), 8, "a full 8-man rank fronts the re-squared grid")


## The two variants must reach the SAME footprint -- only which man holds which slot
## differs. Anything else would make this a shape change rather than a relabel.
func test_hold_ground_reform_reaches_the_same_footprint_as_the_drill() -> void:
	var drill := _make_partial_unit()
	drill.facing = Vector2.UP
	drill._formation_angle = PI
	assert_true(drill.reform_ranks(), "the ordered drill reforms")
	var held := _make_partial_unit()
	held.facing = Vector2.UP
	held._formation_angle = PI
	assert_true(held.reform_ranks(true), "so does the hold-ground variant")

	assert_eq(_sorted_slot_keys(drill), _sorted_slot_keys(held),
		"identical set of occupied slots; the men holding them are what differs")


## Default false: an ORDERED rear-move or countermarch still performs the drill, marching
## the men through the block. Scoping the reversal to the rally is the whole point -- an
## exelismos the player asked for is meant to move the files.
func test_plain_reform_still_marches_the_block_through_itself() -> void:
	var u := _make_partial_unit()
	u.facing = Vector2.UP
	u._formation_angle = PI
	var before: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	assert_true(u.reform_ranks(), "a flipped partial grid reforms")

	var after: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var farthest: float = 0.0
	for i in range(before.size()):
		farthest = maxf(farthest, before[i].distance_to(after[i]))
	assert_gt(farthest, u.rank_pitch_wu() * 5.0,
		"the drill still carries men most of the block's depth, unlike hold-ground")


## A rally re-forms the unit where its men stand: its grid squares to the heading, dropping any
## fold it carried into the rout, and each man is dealt the place nearest where he stands
## (Unit.deal_slots_where_men_stand). A block whose men stand on a half-turned grid with a short
## rank re-forms with no man sent more than a rank pitch, as a hold-ground re-square would.
func test_rally_reforms_where_the_men_stand() -> void:
	var u := _make_partial_unit()
	u.facing = Vector2.UP
	u._rout()
	u._formation_angle = PI
	u._sim_soldier_pos = u.soldier_world_slots(u.soldiers)   # the men stand on the folded grid
	var before: PackedVector2Array = u._sim_soldier_pos.duplicate()

	u._rally()
	u.step_sim_soldiers(1.0 / 60.0)   # nobody is running, so the grid is laid out at once

	assert_eq(u.state, Unit.State.IDLE, "the unit rallied")
	assert_eq(u._formation_angle, 0.0, "and squared the grid to its heading")
	var after: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var farthest: float = 0.0
	for i in range(before.size()):
		farthest = maxf(farthest, before[i].distance_to(after[i]))
	assert_lt(farthest, u.rank_pitch_wu() + 0.001,
		"no man is sent further than one rank pitch (farthest %.2f wu)" % farthest)


## The OWN rally keeps each man on his own place in his file: the grid squares the same way, but
## nobody is dealt afresh, so a half-turned block's men walk the depth of the block.
func test_an_own_place_rally_keeps_the_pairing() -> void:
	var u := _make_partial_unit()
	u.rally_deal = Unit.RallyDeal.OWN
	u.facing = Vector2.UP
	u._rout()
	u._formation_angle = PI
	u._sim_soldier_pos = u.soldier_world_slots(u.soldiers)
	var held: PackedInt32Array = u._sim_soldier_row_slot.duplicate()
	u._rally()
	u.step_sim_soldiers(1.0 / 60.0)   # nobody is running, so the grid is laid out at once
	assert_eq(u._formation_angle, 0.0, "the grid is squared")
	assert_eq(u._sim_soldier_row_slot, held, "and no man was dealt a new place")


## A squared block takes the square slot branch, which never reads the per-soldier file
## arrays -- so the hold-ground reversal must not touch them either. Calling
## _ensure_file_assignment here would commit a file count derived from square_files(), and
## nothing invalidates that when the unit later leaves square, so the stale count would
## force a lateral re-deal on the next ordinary layout.
func test_hold_ground_reform_leaves_a_squared_units_file_assignment_untouched() -> void:
	# 50 at 10 files: square_files(50) is 8, so the square count can't coincide with the
	# line's and hide a stale commit behind a matching number.
	var u: Unit = Unit.new()
	u.max_soldiers = 50
	add_child_autofree(u)
	u.position = Vector2.ZERO
	u.facing = Vector2.DOWN
	u.frontage_override = 10
	u.seed_sim_soldiers()
	var line_files: int = u._file_assignment_files
	assert_eq(line_files, 10, "precondition: the line layout dealt a 10-file assignment")

	u.set_formation(Unit.FORMATION_SQUARE)
	assert_true(u.in_square(), "precondition: the unit is squared")
	assert_eq(u.formation_files(u.soldiers), 8,
		"precondition: square derives a different file count than the line did")
	assert_eq(u._file_assignment_files, line_files,
		"precondition: squaring alone leaves the line's assignment in place")
	assert_true(u._effective_file_major_reform(),
		"precondition: the file-major mode the guard sits beside is otherwise on")
	u.facing = Vector2.UP
	u._formation_angle = PI

	assert_true(u.reform_ranks(true), "a squared block still re-squares its folded grid")

	assert_eq(u._formation_angle, 0.0, "the fold is dropped as usual")
	assert_eq(u._file_assignment_files, line_files,
		"no square-derived file count is committed for a later layout to inherit")


## How many SLOTS (not bodies) sit in the unit's front row: within half a rank pitch of the
## front-most slot, measured by projection onto facing. The slot-side counterpart of
## _front_row_count, so the grid can be checked before the bodies have marched onto it.
func _front_slot_count(u: Unit) -> int:
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var best: float = -INF
	for p in slots:
		best = maxf(best, (p - u.position).dot(u.facing))
	var count: int = 0
	for p in slots:
		if best - (p - u.position).dot(u.facing) < u.rank_pitch_wu() * 0.5:
			count += 1
	return count


## The unit's occupied slots as an order-independent, rounded key list, so two layouts can
## be compared on FOOTPRINT alone without caring which soldier index holds which cell.
func _sorted_slot_keys(u: Unit) -> Array:
	var keys: Array = []
	for p in u.soldier_world_slots(u.soldiers):
		keys.append("%.2f,%.2f" % [p.x, p.y])
	keys.sort()
	return keys


# --- Row-major hold-ground reform -------------------------------------------------------
# The file-major branch cancels the hold-ground depth reflection by reversing each file's own
# rank order. Row major carries no per-soldier depth to reverse, so it cancels the same
# reflection with a slot pairing instead. Reachable in real play two ways: the unit-settings
# panel's own cycle, and AUTO on an undisciplined unit.


## A seeded ROW-MAJOR unit with a PARTIAL last rank: 60 men at 8 files = 7 full ranks + 4.
func _make_row_major_unit() -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = 60
	add_child_autofree(u)
	u.position = Vector2.ZERO
	u.facing = Vector2.DOWN
	u.frontage_override = 8
	u.file_major_reform_mode = Unit.ReformMode.ROW_MAJOR
	u.seed_sim_soldiers()
	return u


## How far the FARTHEST man's slot moves, and how many move at all -- the two numbers that
## separate "re-squared where it stands" from "marched the block through itself".
func _slot_travel(before: PackedVector2Array, after: PackedVector2Array,
		pitch: float) -> Dictionary:
	var moved: int = 0
	var farthest: float = 0.0
	var total: float = 0.0
	for i in range(before.size()):
		var d: float = before[i].distance_to(after[i])
		total += d
		farthest = maxf(farthest, d)
		if d > pitch * 0.5:
			moved += 1
	return {"moved": moved, "farthest": farthest, "mean": total / maxf(1.0, before.size())}


## 60 men on 8 files turned about: the 4 middle files, 8 deep, stand fast, and the 28 men of the 4
## outer files, which the short rank never reached, each step up to the place ahead of theirs.
func _assert_short_files_step_up(travel: Dictionary, pitch: float) -> void:
	assert_eq(int(travel["moved"]), 28, "the four short files step up; the other 32 men stand fast")
	assert_almost_eq(float(travel["farthest"]), pitch, 0.01, "and nobody goes farther than one place")


## The bug this fixes: under raw index-order assignment the depth reflection relabelled the
## whole block, so every man walked the block's full depth through the oncoming half.
func test_row_major_hold_ground_reform_leaves_the_block_where_it_stands() -> void:
	var u := _make_row_major_unit()
	assert_false(u._effective_file_major_reform(),
		"precondition: this fixture really is on the row-major branch")
	u.facing = Vector2.UP
	u._formation_angle = PI
	var before: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	assert_true(u.reform_ranks(true), "a flipped partial grid reforms")

	var t: Dictionary = _slot_travel(before, u.soldier_world_slots(u.soldiers), u.rank_pitch_wu())
	_assert_short_files_step_up(t, u.rank_pitch_wu())


## The reversal must not cost the reform its purpose: a FULL rank still ends up leading.
func test_row_major_hold_ground_reform_still_brings_a_full_rank_to_the_front() -> void:
	var u := _make_row_major_unit()
	u.facing = Vector2.UP
	u._formation_angle = PI
	assert_eq(_front_slot_count(u), 4,
		"precondition: the flip leaves the 4-man partial rank leading")
	assert_true(u.reform_ranks(true), "a flipped partial grid reforms")
	assert_eq(_front_slot_count(u), 8, "a full 8-man rank fronts the re-squared grid")


## Same footprint as the drill -- only WHICH man holds which cell differs. Anything else
## would make the hold-ground variant a shape change rather than a relabel.
func test_row_major_hold_ground_reform_reaches_the_same_footprint_as_the_drill() -> void:
	var drill := _make_row_major_unit()
	drill.facing = Vector2.UP
	drill._formation_angle = PI
	assert_true(drill.reform_ranks(), "the ordered drill reforms")
	var held := _make_row_major_unit()
	held.facing = Vector2.UP
	held._formation_angle = PI
	assert_true(held.reform_ranks(true), "so does the hold-ground variant")

	assert_eq(_sorted_slot_keys(drill), _sorted_slot_keys(held),
		"identical set of occupied slots; the men holding them are what differs")


## Default false is unchanged: an ORDERED rear-move or countermarch still means the drill,
## and still marches the men through the block. Scoping the pairing to the rally is the point.
func test_row_major_plain_reform_still_marches_the_block_through_itself() -> void:
	var u := _make_row_major_unit()
	u.facing = Vector2.UP
	u._formation_angle = PI
	var before: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	assert_true(u.reform_ranks(), "a flipped partial grid reforms")

	var t: Dictionary = _slot_travel(before, u.soldier_world_slots(u.soldiers), u.rank_pitch_wu())
	assert_eq(int(t["moved"]), 60, "the drill still relabels the whole block")
	assert_gt(float(t["farthest"]), u.rank_pitch_wu() * 5.0,
		"and still carries men most of the block's depth, unlike hold-ground")


## The pairing is an involution, so a second hold-ground reform returns every man to the cell
## he started on rather than compounding into a third layout.
func test_row_major_hold_ground_reform_twice_returns_every_man_to_his_own_cell() -> void:
	var u := _make_row_major_unit()
	u.facing = Vector2.UP
	u._formation_angle = PI
	assert_true(u.reform_ranks(true), "first hold-ground reform")
	var once: PackedInt32Array = u._sim_soldier_row_slot.duplicate()
	assert_eq(once.size(), 60, "the pairing is held after the first reform")

	u._formation_angle = PI
	assert_true(u.reform_ranks(true), "second hold-ground reform")
	for i in range(u._sim_soldier_row_slot.size()):
		assert_eq(u._sim_soldier_row_slot[i], i,
			"soldier %d is back on his own cell" % i)


## A casualty trims the pairing at the dead man's own index, exactly like every other
## per-soldier array, so the survivors keep the cells they already held.
func test_row_major_pairing_survives_a_casualty_index_aligned() -> void:
	var u := _make_row_major_unit()
	u.facing = Vector2.UP
	u._formation_angle = PI
	assert_true(u.reform_ranks(true), "a flipped partial grid reforms")
	var before: PackedInt32Array = u._sim_soldier_row_slot.duplicate()

	var dropped: int = 3
	var trimmed: PackedInt32Array = UnitFormation.drop_slot_assignment(before, dropped)
	assert_eq(trimmed.size(), before.size() - 1, "one entry leaves with the dead man")
	var seen := {}
	for c in trimmed:
		assert_false(seen.has(c), "still a permutation after the trim")
		seen[c] = true
	assert_eq(trimmed.size(), seen.size(), "every remaining cell claimed exactly once")


## A genuine reshape changes what the cells MEAN, so a pairing computed against the old
## frontage is never reinterpreted against the new one: the new cells are dealt from where the
## men stand, or, with no bodies to read, the block falls back to the identity layout.
func test_row_major_pairing_is_re_dealt_when_the_frontage_reshapes() -> void:
	for has_bodies in [true, false]:
		var u := _make_row_major_unit()
		u.facing = Vector2.UP
		u._formation_angle = PI
		assert_true(u.reform_ranks(true), "a flipped partial grid reforms")
		assert_eq(u._row_slot_files, 8, "the pairing records the frontage it was computed for")
		var old_pairing: PackedInt32Array = u._sim_soldier_row_slot.duplicate()
		if not has_bodies:
			u._sim_soldier_pos = PackedVector2Array()

		# Compared at formation_slots(), which is where the guard lives -- soldier_world_slots()
		# would additionally apply the still-armed _formation_mirror_x and rotate into world
		# space, neither of which is what this test is about.
		var live: PackedVector2Array = u._slot_frame_positions(u.soldiers)
		u.frontage_override = 10
		assert_eq(u.formation_files(u.soldiers), 10, "precondition: the grid really did reshape")
		var reshaped: PackedVector2Array = u.formation_slots(u.soldiers)
		var plain: PackedVector2Array = UnitFormation.slots(u, u.soldiers)
		assert_eq(reshaped.size(), plain.size(), "same soldier count either way")
		assert_ne(reshaped, UnitFormation.permute_slots(plain, old_pairing),
			"bodies %s: the old pairing is not reinterpreted on the new grid" % has_bodies)
		if not has_bodies:
			assert_eq(u._sim_soldier_row_slot.size(), 0, "with no bodies, no pairing is held")
			assert_eq(reshaped, plain, "with no bodies, soldier i takes cell i")
			continue
		assert_eq(u._row_slot_files, 10, "the new pairing records the new frontage")
		var cells := {}
		for c in u._sim_soldier_row_slot:
			cells[c] = true
		assert_eq(cells.size(), u.soldiers, "the new pairing gives every man a cell of his own")
		# Both read in the slot frame, so a sign change is a man sent across the block.
		var half: float = u.file_pitch_wu() * 0.5
		for i in range(reshaped.size()):
			var crosses: bool = live[i].x * reshaped[i].x < 0.0 \
					and absf(live[i].x) > half and absf(reshaped[i].x) > half
			assert_false(crosses, "soldier %d is dealt a cell on his own side (%.1f -> %.1f)"
					% [i, live[i].x, reshaped[i].x])


## The row-major pairing must not leak into the file-major branch, which cancels the same
## reflection its own way and would otherwise have the mirror applied twice.
func test_file_major_hold_ground_reform_holds_no_row_pairing() -> void:
	var u := _make_partial_unit()
	assert_true(u._effective_file_major_reform(),
		"precondition: the default fixture is file-major")
	u.facing = Vector2.UP
	u._formation_angle = PI
	assert_true(u.reform_ranks(true), "a flipped partial grid reforms")
	assert_eq(u._sim_soldier_row_slot.size(), 0,
		"the file-major branch leaves the row-major pairing untouched")


## --- The SQUARE layout -------------------------------------------------------
## A squared block folds to +/-PI on a rout and re-squares on rally exactly as a line does,
## but its slots come from _sim_soldier_square_slot rather than the row-major array. The
## grid is still block_slots, so the same cell pairing cancels the same reflection -- only
## which array carries it differs.


## A seeded SQUARED unit with a PARTIAL last rank. square_files(60) is 8, so this grid is
## 7 full ranks of 8 plus a 4-man rear rank -- deliberately the same 60/8 shape the
## row-major fixture builds, so the two layouts are directly comparable.
func _make_square_unit(count: int = 60, mode: int = Unit.FORMATION_SQUARE) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = count
	add_child_autofree(u)
	u.position = Vector2.ZERO
	u.facing = Vector2.DOWN
	u.seed_sim_soldiers()
	u.set_formation(mode)
	return u


## Fold the grid the way a rout does: _face_dir's snap-absorb reverses facing AND folds
## _formation_angle together, which leaves the rendered grid invariant, so the men do not
## move while fleeing. Anything the reform then does is the reform's own doing.
func _fold_half_turn(u: Unit) -> PackedVector2Array:
	var before: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	u.facing = Vector2.UP
	u._formation_angle = PI
	var after: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	for i in range(before.size()):
		assert_almost_eq(before[i].x, after[i].x, 0.01,
			"precondition: the absorbed fold does not move body %d laterally" % i)
		assert_almost_eq(before[i].y, after[i].y, 0.01,
			"precondition: the absorbed fold does not move body %d in depth" % i)
	return after


## The bug this fixes. The square branch armed _formation_mirror_x with nothing cancelling
## it, so every man's slot reflected in depth and the whole block walked through itself.
func test_square_hold_ground_reform_leaves_the_block_where_it_stands() -> void:
	var u := _make_square_unit()
	assert_true(u.in_square(), "precondition: the fixture really is squared")
	assert_eq(u.formation_files(u.soldiers), 8, "precondition: square derives 8 files")
	var before: PackedVector2Array = _fold_half_turn(u)

	assert_true(u.reform_ranks(true), "a flipped partial square reforms")
	assert_true(u._formation_mirror_x, "the depth reflection is armed, as for any about-face")

	var t: Dictionary = _slot_travel(before, u.soldier_world_slots(u.soldiers),
			u.file_pitch_wu())
	_assert_short_files_step_up(t, u.file_pitch_wu())


## The cancellation must not cost the reform its purpose: a FULL rank still ends up leading.
func test_square_hold_ground_reform_still_brings_a_full_rank_to_the_front() -> void:
	var u := _make_square_unit()
	_fold_half_turn(u)
	assert_true(u.reform_ranks(true), "a flipped partial square reforms")
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var best: float = -INF
	for p in slots:
		best = maxf(best, (p - u.position).dot(u.facing))
	var front: int = 0
	for p in slots:
		if best - (p - u.position).dot(u.facing) < u.file_pitch_wu() * 0.5:
			front += 1
	assert_eq(front, 8, "a full 8-man rank fronts the re-squared grid")


## Same footprint as the DRILL reaches -- only WHICH man holds which cell differs. Anything
## else would make the hold-ground variant a shape change rather than a relabel.
##
## Deliberately not compared against the pre-reform footprint, which genuinely does change:
## bringing a full rank forward moves the partial rank from the block's front to its rear,
## and that is the reform doing its job rather than a defect.
func test_square_hold_ground_reform_reaches_the_same_footprint_as_the_drill() -> void:
	var drill := _make_square_unit()
	_fold_half_turn(drill)
	assert_true(drill.reform_ranks(), "the ordered drill reforms")
	var held := _make_square_unit()
	_fold_half_turn(held)
	assert_true(held.reform_ranks(true), "so does the hold-ground variant")

	assert_eq(_sorted_slot_keys(drill), _sorted_slot_keys(held),
		"identical set of occupied slots; the men holding them are what differs")


## The pairing is an involution, so a second hold-ground reform undoes the first exactly.
## This is what makes composing onto the held assignment correct rather than overwriting it.
func test_square_hold_ground_reform_twice_returns_every_man_to_his_own_cell() -> void:
	var u := _make_square_unit()
	_fold_half_turn(u)
	var first: PackedInt32Array = u._sim_soldier_square_slot.duplicate()
	assert_true(u.reform_ranks(true), "the first reform runs")
	var once: PackedInt32Array = u._sim_soldier_square_slot.duplicate()
	assert_ne(once, first, "precondition: the first reform actually changed the assignment")

	u.facing = Vector2.DOWN
	u._formation_angle = PI
	assert_true(u.reform_ranks(true), "the second reform runs")
	assert_eq(u._sim_soldier_square_slot, first,
		"a second hold-ground reform returns every man to the cell he started on")


## SCHILTRON is the other in_square() variant and must behave identically -- the guard keys
## off in_square(), not off the orbis specifically.
func test_schiltron_hold_ground_reform_holds_its_ground_like_the_orbis() -> void:
	var u := _make_square_unit(60, Unit.FORMATION_SCHILTRON)
	assert_true(u.in_square(), "precondition: schiltron counts as squared")
	var before: PackedVector2Array = _fold_half_turn(u)
	assert_true(u.reform_ranks(true), "a flipped partial schiltron reforms")
	var t: Dictionary = _slot_travel(before, u.soldier_world_slots(u.soldiers),
			u.file_pitch_wu())
	_assert_short_files_step_up(t, u.file_pitch_wu())


## Scope pin. A square whose count divides its own file count is centre-symmetric, so the
## half-turn already fronts a full rank and reform_ranks declines before arming anything.
## Such a block was never affected, and must not start being reformed by this change.
func test_a_full_square_declines_the_reform_entirely() -> void:
	var u := _make_square_unit(64)
	assert_eq(u.formation_files(u.soldiers), 8, "precondition: 64 men lay out at 8 files")
	assert_eq(u.soldiers % u.formation_files(u.soldiers), 0,
		"precondition: the grid is full, with no partial rank")
	var before: PackedVector2Array = _fold_half_turn(u)

	assert_false(u.reform_ranks(true), "a full square has nothing to bring forward")
	assert_false(u._formation_mirror_x, "no reflection is armed")
	var t: Dictionary = _slot_travel(before, u.soldier_world_slots(u.soldiers),
			u.file_pitch_wu())
	assert_eq(int(t["moved"]), 0, "not one man moves")


## The square branch must keep its cancellation on its OWN array. Writing the row-major one
## would commit a square-derived file count for a later line layout to inherit, which is the
## contamination the branch has always been kept clear of.
func test_square_hold_ground_reform_holds_no_row_pairing() -> void:
	var u := _make_square_unit()
	_fold_half_turn(u)
	assert_true(u.reform_ranks(true), "a flipped partial square reforms")
	assert_eq(u._sim_soldier_row_slot.size(), 0,
		"the square branch leaves the row-major pairing untouched")
	assert_eq(u._row_slot_files, -1, "and commits no file count for the line layout")


## The placeholder guard. _ensure_square_slot_assignment leaves the file count invalid on a
## tick whose bodies cannot be read, precisely so the placeholder never satisfies its own
## early-out forever after. The reflection must respect that rather than composing onto it
## and committing a count, which would make the placeholder permanent.
func test_square_reflection_declines_to_commit_a_placeholder_assignment() -> void:
	var u: Unit = Unit.new()
	u.max_soldiers = 60
	add_child_autofree(u)
	u.position = Vector2.ZERO
	u.facing = Vector2.DOWN
	u.set_formation(Unit.FORMATION_SQUARE)
	assert_true(u._sim_soldier_pos.is_empty(),
		"precondition: no bodies seeded, so the body layer cannot be read")

	u.facing = Vector2.UP
	u._formation_angle = PI
	assert_true(u.reform_ranks(true), "the reform still drops the fold and arms the mirror")
	assert_eq(u._square_slot_files, -1,
		"no file count is committed, so the next in-sync query re-pairs properly")
	# The file count alone cannot discriminate: it starts at -1 and the placeholder guard leaves
	# it there, so a build with no square branch at all reads -1 too and the assertion above
	# passes against the very bug it is meant to catch. The assignment array separates them --
	# only a build that reaches the square branch has a placeholder to decline to compose onto.
	assert_eq(u._sim_soldier_square_slot.size(), u.soldiers,
		"the square branch really was reached, so the -1 above is the guard and not its absence")


## The merged guard's two ways in. depth_reflection_pairing returns an empty array for a
## non-positive count or file count and an exactly-count-sized one otherwise, so a
## non-positive count trips the first half of the condition and a non-positive file count
## trips the size comparison. Both reach the same return, and neither may disturb an
## assignment already in hand. Kept as two tests rather than one because they enter the
## guard by different halves, and a single case would leave the other permanently uncovered
## -- which is exactly the dead-branch problem that merged the two guards in the first place.
func test_square_reflection_declines_a_non_positive_count() -> void:
	var u: Unit = Unit.new()
	add_child_autofree(u)
	u._sim_soldier_square_slot = PackedInt32Array([3, 1, 2, 0])
	u._square_slot_files = 2

	u._apply_square_slot_reflection(0, 2)

	assert_eq(u._sim_soldier_square_slot, PackedInt32Array([3, 1, 2, 0]),
		"a non-positive count leaves the assignment exactly as it stood")
	assert_eq(u._square_slot_files, 2, "and leaves its committed file count alone")


func test_square_reflection_declines_a_non_positive_file_count() -> void:
	var u: Unit = Unit.new()
	add_child_autofree(u)
	u._sim_soldier_square_slot = PackedInt32Array([3, 1, 2, 0])
	u._square_slot_files = 2

	u._apply_square_slot_reflection(4, 0)

	assert_eq(u._sim_soldier_square_slot, PackedInt32Array([3, 1, 2, 0]),
		"a non-positive file count yields an empty pairing, so the size check returns")
	assert_eq(u._square_slot_files, 2, "and leaves its committed file count alone")


## The out-of-sync rebuild path. When the square assignment is not in sync with the bodies,
## _apply_square_slot_reflection's own _ensure_square_slot_assignment call re-pairs from live
## positions first -- and _slot_frame_positions reads the mirror the reform armed a moment
## earlier, so that rebuild already lands the men in the frame the render will use. Composing
## the depth reflection on top of it applies the reflection a second time and marches the
## block through itself.
##
## The bound is on MEAN travel rather than the moved count, because a rebuild re-pairs by
## proximity rather than preserving identity: a plain rebuild with no reform at all already
## moves 51 of these 60 men by more than half a pitch, so the count cannot separate the two
## builds. Measured on this fixture (60 men, 8 files, 9.0 pitch, so a 63.0 wu depth span):
## composing gives mean 30.74 and a farthest of 68.5 -- a man crossing more than the whole
## block -- against mean 13.44 and a farthest of 28.5 once the composition is skipped. The
## no-reform rebuild's own churn is mean 10.19, so what is left here is the pairing
## function's fidelity on a partial-rank square, not this reflection.
func test_square_hold_ground_reform_holds_its_ground_from_an_out_of_sync_assignment() -> void:
	var u := _make_square_unit()
	var before: PackedVector2Array = _fold_half_turn(u)
	# Drop the freshness key without touching the pairing: what a formation change or a
	# non-casualty count jump leaves behind, so the next query has to rebuild rather than
	# early-out on an assignment it already holds.
	u._square_slot_files = -1

	assert_true(u.reform_ranks(true), "a flipped partial square reforms")

	var t: Dictionary = _slot_travel(before, u.soldier_world_slots(u.soldiers),
			u.file_pitch_wu())
	var depth_span: float = float(UnitFormation.ranks_for(u.soldiers, 8) - 1) * u.file_pitch_wu()
	assert_lt(float(t["mean"]), depth_span / 3.0,
		"the rebuild does not double-apply the reflection and march the block through itself")


func test_traverse_flank_arcs_offsets_unpaired_traversing_soldiers() -> void:
	var slots := PackedVector2Array([Vector2(0, -10), Vector2(0, 10)])
	var positions := PackedVector2Array([Vector2(0, 0), Vector2(0, 10)])
	var perm := PackedInt32Array([0, 1])
	var result: PackedVector2Array = UnitFormation.apply_traverse_flank_arcs(
		slots, positions, Vector2.ZERO, 0.0, perm, 1, 9.0, PackedByteArray([1, 0]))
	assert_eq(result.size(), 2, "returns slot array of same size")
	assert_ne(result[0].x, slots[0].x, "traversing soldier at mid-traverse receives lateral flank arc")


## Regression test: 40-soldier block at frontage 3 (files = 3) after an about-face
## with reform on holds ground for full-depth files and steps short files forward.
func test_rear_move_partial_rank_holds_ground_and_steps_short_files() -> void:
	var u: Unit = Unit.new()
	u.max_soldiers = 40
	add_child_autofree(u)
	u.position = Vector2.ZERO
	u.facing = Vector2.DOWN
	u.frontage_override = 3
	u.seed_sim_soldiers()

	assert_true(u._effective_file_major_reform(),
		"precondition: file-major reform is effective")
	var initial_slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var dest := Vector2(0, -200)
	_arm_rear_move(u, dest, true)

	var turn_budget: int = int(ceil(PI / Unit.CONVERSIO_TURN_RATE / TICK)) + 10
	for _i in range(turn_budget):
		_tick(u)
		if not u.is_order_turning():
			break
	assert_false(u.is_order_turning(), "about-face completed")
	assert_false(u.has_move_target, "march is held while REFORM leaf is active")
	assert_true(u._reform_holding(), "REFORM leaf is active")

	var after_slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var pitch: float = u.rank_pitch_wu()
	var step_vector: Vector2 = u.facing * pitch
	var file_ids: PackedInt32Array = u._sim_soldier_file
	var file_counts: Dictionary = {}
	for fid in file_ids:
		file_counts[fid] = file_counts.get(fid, 0) + 1

	var full_depth_file: int = -1
	for fid in file_counts:
		if file_counts[fid] == 14:
			full_depth_file = fid
			break
	assert_ne(full_depth_file, -1, "found a full-depth file with 14 soldiers")

	var still_count: int = 0
	var stepped_count: int = 0

	for i in range(u.soldiers):
		var file_id: int = file_ids[i]
		var initial: Vector2 = initial_slots[i]
		var current: Vector2 = after_slots[i]
		if file_id == full_depth_file:
			still_count += 1
			assert_almost_eq(current.x, initial.x, 0.01,
				"soldier %d in full-depth file has zero x displacement" % i)
			assert_almost_eq(current.y, initial.y, 0.01,
				"soldier %d in full-depth file has zero y displacement" % i)
		else:
			stepped_count += 1
			var expected: Vector2 = initial + step_vector
			assert_almost_eq(current.x, expected.x, 0.01,
				"soldier %d in short file matches expected stepped x" % i)
			assert_almost_eq(current.y, expected.y, 0.01,
				"soldier %d in short file matches expected stepped y" % i)

	assert_eq(still_count, 14, "full-depth file holds all 14 soldiers still")
	assert_eq(stepped_count, 26, "short files step exactly 26 soldiers forward")


## An about-face-folded partial-rank unit that gets re-ordered must hold ground
## rather than countermarching through the block.
func test_reorder_about_face_folded_partial_unit_holds_ground() -> void:
	var u := _make_partial_unit()
	u.facing = Vector2.UP
	u._formation_angle = PI
	var before_slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)

	# Identify the 4 partial-rank bodies standing in the front row of the flipped grid
	var front_bodies: Array[int] = []
	for i in range(u.soldiers):
		if _in_front_row(u, i):
			front_bodies.push_back(i)
	assert_eq(front_bodies.size(), 4, "precondition: 4 partial-rank bodies lead the flipped grid")

	# Re-order the unit: start_order_response re-squares the ranks
	var order := Order.new_move(Vector2(0, -200))
	u.set_current_order(order)
	u.start_order_response()

	# Assert slot displacement for the partial-rank bodies: with hold ground they do not traverse
	var after_slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	for idx in front_bodies:
		assert_almost_eq(before_slots[idx].distance_to(after_slots[idx]), 0.0, 0.001,
			"partial-rank body %d slot holds ground" % idx)

	# Tick through the response delay so bodies track their reform slots
	var response_ticks: int = int(ceil(u.order_response_delay / TICK)) + 5
	for _i in range(response_ticks):
		_tick(u)

	# Assert the partial-rank bodies held ground and remained in the front row
	for idx in front_bodies:
		assert_true(_in_front_row(u, idx),
			"partial-rank body %d holds ground and remains in the front row" % idx)


## --- Re-squaring a QUARTER-turn fold ------------------------------------------
## A fresh order drops a +/-PI/2 fold to 0 (start_order_response -> reform_ranks). The grid
## swings a quarter-turn under the men, so keeping the old pairing sends them through the
## block; pairing from where they stand keeps each man near his new cell.


## Fold `u`'s grid a quarter-turn the way _face_dir's snap-absorb does -- facing rotated,
## fold compensating, so the drawn block does not move -- and settle every body on its slot.
func _fold_quarter_turn(u: Unit) -> void:
	u.facing = Vector2.RIGHT
	u._formation_angle = -PI * 0.5
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	for i in range(slots.size()):
		u._sim_soldier_pos[i] = slots[i]


## Re-square `u` after the fold and measure its men against their new slots: the mean and
## farthest walk, and how many new slots lie across the block's centreline from their man.
func _resquare_and_measure(u: Unit) -> Dictionary:
	_fold_quarter_turn(u)
	var bodies: PackedVector2Array = u._sim_soldier_pos.duplicate()
	assert_true(u.reform_ranks(true), "a quarter fold re-squares")
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var local_bodies: PackedVector2Array = u.to_slot_frame(bodies)
	var local_slots: PackedVector2Array = u.to_slot_frame(slots)
	var half: float = u.file_pitch_wu() * 0.5
	var crossed: int = 0
	var total: float = 0.0
	var farthest: float = 0.0
	for i in range(bodies.size()):
		var d: float = bodies[i].distance_to(slots[i])
		total += d
		farthest = maxf(farthest, d)
		var a: float = local_bodies[i].x
		var b: float = local_slots[i].x
		if a * b < 0.0 and absf(a) > half and absf(b) > half:
			crossed += 1
	return {"mean": total / bodies.size(), "farthest": farthest, "crossed": crossed}


func test_row_major_quarter_fold_resquares_without_crossing_the_block() -> void:
	var u := _make_row_major_unit()
	assert_false(u._effective_file_major_reform(), "precondition: row-major fixture")
	var m := _resquare_and_measure(u)
	# Measured: with soldier i kept on cell i, 22 of 60 new cells lay across the centreline
	# from their man and the mean walk was 74.8 wu.
	assert_eq(int(m["crossed"]), 0, "no man is sent across the block's centreline")
	assert_lt(float(m["mean"]), u.file_pitch_wu(), "the average man walks less than a file pitch")


func test_file_major_quarter_fold_resquares_without_crossing_the_block() -> void:
	var u := _make_partial_unit()
	assert_true(u._effective_file_major_reform(), "precondition: file-major fixture")
	var m := _resquare_and_measure(u)
	assert_eq(int(m["crossed"]), 0, "no man is sent across the block's centreline")
	assert_lt(float(m["mean"]), u.file_pitch_wu(), "the average man walks less than a file pitch")


## A FILE_GROUP block's subunit files are re-dealt from where the men stand too: after a
## quarter-turn its old file groups run along the new heading, so carrying them over by
## subunit would send men across the block just as soldier-i-in-cell-i did.
func test_file_group_quarter_fold_resquares_without_crossing_the_block() -> void:
	var u := _make_partial_unit()
	u.subunit_structure = Unit.SubunitStructure.FILE_GROUP
	u.subunit_size = 8
	assert_true(u._effective_file_major_reform(), "precondition: file-major fixture")
	var m := _resquare_and_measure(u)
	assert_eq(int(m["crossed"]), 0, "no man is sent across the block's centreline")
	assert_lt(float(m["mean"]), u.file_pitch_wu(), "the average man walks less than a file pitch")


## A squared block keeps its own square assignment through a quarter-fold re-square: the
## row-major pairing is not written for it, so no square-derived file count leaks into it.
func test_squared_block_quarter_fold_writes_no_row_pairing() -> void:
	var u := _make_square_unit()
	# Row major, so that pairing it as a line would write the row-major array this checks.
	u.file_major_reform_mode = Unit.ReformMode.ROW_MAJOR
	u.facing = Vector2.RIGHT
	u._formation_angle = -PI * 0.5
	var held: PackedInt32Array = u._sim_soldier_square_slot.duplicate()
	assert_true(u.reform_ranks(true), "a quarter fold re-squares")
	assert_eq(u._sim_soldier_row_slot.size(), 0, "no row-major pairing is written")
	assert_eq(u._sim_soldier_square_slot, held, "the square assignment is left as it was")


## A row-major unit with no bodies to read (far tier, or not yet seeded) has no positions to
## pair from, so it keeps the pairing it has rather than inventing one.
func test_row_major_quarter_fold_with_no_bodies_keeps_its_pairing() -> void:
	var u: Unit = Unit.new()
	u.max_soldiers = 60
	add_child_autofree(u)
	u.frontage_override = 8
	u.file_major_reform_mode = Unit.ReformMode.ROW_MAJOR
	assert_eq(u._sim_soldier_pos.size(), 0, "precondition: no bodies")
	u.facing = Vector2.RIGHT
	u._formation_angle = -PI * 0.5
	assert_true(u.reform_ranks(true), "a quarter fold re-squares")
	assert_eq(u._sim_soldier_row_slot.size(), 0, "no pairing is made without bodies to read")


## Only a quarter fold is re-paired. A fold of another angle (the snap-absorb leaves any angle)
## re-squares on the pairing it already holds, as before.
func test_a_fold_that_is_not_a_quarter_turn_keeps_its_pairing() -> void:
	var u := _make_row_major_unit()
	u.facing = Vector2.RIGHT
	u._formation_angle = deg_to_rad(-68.0)
	assert_true(u.reform_ranks(true), "a 68 degree fold re-squares")
	assert_eq(u._sim_soldier_row_slot.size(), 0, "no proximity pairing is written for it")


## Settle a quarter-turn drill on `u` the way a completed QUARTER_TURN leaf does: the leaf's turn
## (facing rotated by `turn`) is folded into the grid by _settle_order_turn, then every body is
## put on its slot so the re-square that follows starts from a formed block.
func _settle_quarter_turn_drill(u: Unit, turn: float) -> void:
	_settle_drill(u, Order.new_quarter_turn(int(signf(turn))), turn)


## A quarter-turn drill composed onto a leftover snap-absorb fold lands off a quarter (a -25
## degree residue plus a 90 degree turn folds to -115), which an angle gate alone skips. The
## re-square still has to re-pair it, because the drill swung the grid a quarter under the men.
func test_a_quarter_turn_onto_a_residue_fold_is_re_paired() -> void:
	var u := _make_row_major_unit()
	u._formation_angle = deg_to_rad(-25.0)   # a snap-absorb residue
	_settle_quarter_turn_drill(u, PI * 0.5)
	assert_almost_eq(rad_to_deg(u._formation_angle), -115.0, 0.01,
		"precondition: the drill composed onto the residue, off a quarter")
	var bodies: PackedVector2Array = u._sim_soldier_pos.duplicate()
	assert_true(u.reform_ranks(true), "the composed fold re-squares")
	assert_eq(u._sim_soldier_row_slot.size(), u.soldiers, "and is re-paired from where the men stand")
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var total: float = 0.0
	for i in range(bodies.size()):
		total += bodies[i].distance_to(slots[i])
	assert_lt(total / bodies.size(), u.file_pitch_wu() * 2.0,
		"so the average man walks a short way, not across the block")


## The drill's record is cleared when the fold is dropped, so a later fold that is only a
## snap-absorb residue is not mistaken for a drilled quarter-turn.
func test_the_drilled_quarter_record_does_not_outlive_its_re_square() -> void:
	var u := _make_row_major_unit()
	_settle_quarter_turn_drill(u, PI * 0.5)
	assert_true(u.reform_ranks(true), "the drilled quarter re-squares")
	u._sim_soldier_row_slot = PackedInt32Array()
	u._formation_angle = deg_to_rad(-68.0)   # a later snap-absorb fold, no drill
	assert_true(u.reform_ranks(true), "the later fold re-squares")
	assert_eq(u._sim_soldier_row_slot.size(), 0, "on the pairing it holds, with no re-pair")


## A snap-absorb that turns the block back square after a quarter-turn drill clears the drill's
## record too, so a later snap-absorb fold is not taken for a drilled quarter.
func test_a_snap_back_to_square_clears_the_drilled_quarter_record() -> void:
	var u := _make_row_major_unit()
	_settle_quarter_turn_drill(u, PI * 0.5)
	u._face_dir(u.facing.rotated(-PI * 0.5))   # a snap back onto the old heading
	assert_almost_eq(u._formation_angle, 0.0, 0.001, "precondition: the grid is square again")
	u._formation_angle = deg_to_rad(-68.0)   # a later snap-absorb fold, no drill
	assert_true(u.reform_ranks(true), "the later fold re-squares")
	assert_eq(u._sim_soldier_row_slot.size(), 0, "on the pairing it holds, with no re-pair")


## A snap-absorb after the drill drops its record even when it does not land on square: here it
## turns the block back to the residue it had before the drill, which alone is not re-paired.
func test_a_snap_after_the_drill_drops_its_record_off_square_too() -> void:
	var u := _make_row_major_unit()
	u._formation_angle = deg_to_rad(-25.0)   # a residue from before the drill
	_settle_quarter_turn_drill(u, PI * 0.5)
	u._face_dir(u.facing.rotated(-PI * 0.5))   # snapped back onto the old heading
	assert_almost_eq(rad_to_deg(u._formation_angle), -25.0, 0.01, "precondition: only the residue is left")
	assert_true(u.reform_ranks(true), "the residue re-squares")
	assert_eq(u._sim_soldier_row_slot.size(), 0, "on the pairing it holds, with no re-pair")


## A rear move's about-face is armed through begin_pivot as an ABOUT_FACE turn child, so its
## settle adds to the drill record like the V drill's: after a quarter-turn drill the record
## nets both turns, matching the fold they made.
func test_a_rear_moves_about_face_adds_to_the_drill_record() -> void:
	var u := _make_row_major_unit()
	_settle_quarter_turn_drill(u, PI * 0.5)
	var order := Order.new_move(u.position - u.facing * 300.0)
	u.set_current_order(order)
	assert_true(u.begin_about_face(order), "precondition: the rear move arms its about-face")
	var leaf: Order = u.active_leaf()
	assert_eq(leaf.type, Order.Type.ABOUT_FACE, "its turn is an ABOUT_FACE leaf")
	u.facing = leaf.turn_target
	u._settle_order_turn()
	assert_almost_eq(absf(u._drill_turn_fold), PI * 0.5, 0.001, "the record nets both turns")
	assert_almost_eq(u._drill_turn_fold, u._formation_angle, 0.001, "matching the fold they made")


## An about-face drill settled after a quarter-turn is a drill too, so the record nets both:
## a quarter plus a half-turn is a quarter the other way, matching the fold they made.
func test_an_about_face_drill_after_a_quarter_turn_adds_to_its_record() -> void:
	var u := _make_row_major_unit()
	_settle_quarter_turn_drill(u, PI * 0.5)
	_settle_about_face_drill(u)
	assert_almost_eq(u._drill_turn_fold, PI * 0.5, 0.001, "the record nets both drills")
	assert_almost_eq(u._formation_angle, PI * 0.5, 0.001, "and so does the fold they made")


## A drilled quarter-turn on top of a quarter of snap-absorb lands on an about-face fold. That
## fold is reflected exactly as one with no drill in it, never proximity-paired first.
func test_a_drilled_quarter_that_completes_an_about_face_is_reflected_like_any_about_face() -> void:
	var drilled := _make_row_major_unit()
	drilled._formation_angle = -PI * 0.5   # a quarter of snap-absorb
	_settle_quarter_turn_drill(drilled, PI * 0.5)
	assert_almost_eq(absf(drilled._formation_angle), PI, 0.001, "precondition: an about-face fold")
	var plain := _make_row_major_unit()
	plain.facing = drilled.facing
	plain._formation_angle = drilled._formation_angle
	for i in range(plain.soldiers):
		plain._sim_soldier_pos[i] = drilled._sim_soldier_pos[i]
	assert_true(drilled.reform_ranks(true), "the drilled about-face re-squares")
	assert_true(plain.reform_ranks(true), "and so does the plain one")
	assert_eq(plain._sim_soldier_row_slot.size(), plain.soldiers,
		"precondition: the hold-ground reflection ran, so the comparison is not of two empty arrays")
	assert_eq(drilled._sim_soldier_row_slot, plain._sim_soldier_row_slot,
		"the drill in the fold changes nothing about how an about-face re-squares")


## A rout and a quarter-fold file double each drop the fold to 0, and must drop the record with it.
func test_a_rout_clears_the_drilled_quarter_record() -> void:
	var u := _make_row_major_unit()
	_settle_quarter_turn_drill(u, PI * 0.5)
	u._rout()
	assert_eq(u._drill_turn_fold, 0.0, "a routed unit carries no drill record into its rally")


func test_a_quarter_fold_file_double_clears_the_drilled_quarter_record() -> void:
	var u := _make_row_major_unit()
	_settle_quarter_turn_drill(u, PI * 0.5)
	u._apply_file_double_step(Order.new_file_double(1))
	assert_eq(u._formation_angle, 0.0, "precondition: the file double transposed the fold away")
	assert_eq(u._drill_turn_fold, 0.0, "and dropped the drill record with it")


## The gate's edge: a fold 0.005 rad off a quarter is still a quarter fold and is re-paired;
## one 0.02 rad off is not.
func test_the_quarter_fold_gate_tolerates_float_error_but_not_a_real_offset() -> void:
	var near := _make_row_major_unit()
	near.facing = Vector2.RIGHT
	near._formation_angle = -PI * 0.5 + 0.005
	assert_true(near.reform_ranks(true), "a near-quarter fold re-squares")
	assert_eq(near._sim_soldier_row_slot.size(), near.soldiers, "and is re-paired")
	var off := _make_row_major_unit()
	off.facing = Vector2.RIGHT
	off._formation_angle = -PI * 0.5 + 0.02
	assert_true(off.reform_ranks(true), "a fold 0.02 rad off a quarter re-squares")
	assert_eq(off._sim_soldier_row_slot.size(), 0, "but is not re-paired")


## Settle an about-face drill on `u` the way a completed ABOUT_FACE leaf does, then put every
## body on its slot, as _settle_quarter_turn_drill does for a quarter-turn.
func _settle_about_face_drill(u: Unit) -> void:
	_settle_drill(u, Order.new_about_face(), PI)


## Fold `leaf`'s turn (facing rotated by `turn`) into the grid through _settle_order_turn, then
## stand every body on its slot so the re-square that follows starts from a formed block.
func _settle_drill(u: Unit, leaf: Order, turn: float) -> void:
	u.set_current_order(leaf)
	leaf.turn_start_facing = u.facing
	u.facing = u.facing.rotated(turn)
	u._settle_order_turn()
	_stand_on_slots(u)


func _stand_on_slots(u: Unit) -> void:
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	for i in range(slots.size()):
		u._sim_soldier_pos[i] = slots[i]


## Re-square `u` (reform_ranks(hold_ground) must start a reform) and measure every man against his
## new slot: the farthest walk, and how many men's new slot lies across the block's lateral
## centreline from where they stand (each more than half a file pitch off it). The re-square
## does not change the heading, so one lateral axis serves both sides.
func _resquare_travel(u: Unit, hold_ground: bool) -> Dictionary:
	var bodies: PackedVector2Array = u._sim_soldier_pos.duplicate()
	assert_true(u.reform_ranks(hold_ground), "the fold re-squares")
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var t: Dictionary = _slot_travel(bodies, slots, u.rank_pitch_wu())
	var lateral: Vector2 = u.facing.orthogonal()
	var half: float = u.file_pitch_wu() * 0.5
	var crossed: int = 0
	for i in range(bodies.size()):
		var a: float = (bodies[i] - u.position).dot(lateral)
		var b: float = (slots[i] - u.position).dot(lateral)
		if a * b < 0.0 and absf(a) > half and absf(b) > half:
			crossed += 1
	t["crossed"] = crossed
	return t


## The same measures for a block that squares a -25 degree snap-absorb residue alone, with no
## drill on it: the yardstick the drilled half-turns below are held to.
func _residue_only_travel(u: Unit, hold_ground: bool = true) -> Dictionary:
	u._formation_angle = deg_to_rad(-25.0)
	_stand_on_slots(u)
	return _resquare_travel(u, hold_ground)


## The same measures for the hold-ground re-square of an exact about-face (no residue) of a
## fresh unit from `make`: the other yardstick, since a partial grid's exact re-square already
## walks some men a long way (row major sends the corner men the short rank never reached the
## block's depth to the empty front corners).
func _exact_about_face_travel(u: Unit) -> Dictionary:
	_settle_about_face_drill(u)
	return _resquare_travel(u, true)


## Hold a drilled re-square to its two parts: nobody crosses the centreline that squaring the
## residue alone would not take across, and no man walks farther than the exact about-face's
## farthest walk plus the residue's own farthest turn (each man's walk is at most the sum of
## the two, so a swing of the grid under the men shows up in the crossings instead).
func _assert_within_residue_turn(t: Dictionary, residue: Dictionary, exact: Dictionary,
		what: String) -> void:
	assert_true(int(t["crossed"]) <= int(residue["crossed"]),
		"%s: %d men cross the centreline, against %d squaring the residue alone"
		% [what, int(t["crossed"]), int(residue["crossed"])])
	var bound: float = float(exact["farthest"]) + float(residue["farthest"])
	assert_lt(float(t["farthest"]), bound + 0.01,
		"%s: the farthest man walks %.1f, against %.1f for the exact about-face plus the residue"
		% [what, float(t["farthest"]), bound])


## An about-face drill composed onto a leftover snap-absorb fold lands off a half-turn (a -25
## degree residue plus 180 folds to 155), which an angle gate alone does not read as an
## about-face. The re-square still reflects it in depth, so the men only make the residue's
## turn (and the short files their one rank step), instead of a rigid 155 degree swing of the
## grid under them that sends men across the block.
## Both hold-ground layouts are held to it: row major's slot pairing and file major's reversed
## ranks within each file (the demo's layout).
func test_an_about_face_onto_a_residue_fold_is_reflected_not_swung() -> void:
	for make in [_make_row_major_unit, _make_partial_unit]:
		var u: Unit = make.call()
		var layout: String = "file major" if u._effective_file_major_reform() else "row major"
		u._formation_angle = deg_to_rad(-25.0)   # a snap-absorb residue
		_settle_about_face_drill(u)
		assert_almost_eq(rad_to_deg(u._formation_angle), 155.0, 0.01,
			"precondition: the drill composed onto the residue, off a half-turn (%s)" % layout)
		var t: Dictionary = _resquare_travel(u, true)
		assert_true(u._formation_mirror_x, "the re-square is the about-face's depth reflection (%s)" % layout)
		_assert_within_residue_turn(t, _residue_only_travel(make.call()),
				_exact_about_face_travel(make.call()), "about-face, %s" % layout)


## Two quarter-turns the same way on a residue block net a half-turn of drill, and re-square the
## same way as an about-face drill does.
func test_two_quarter_turns_onto_a_residue_fold_are_reflected_like_an_about_face() -> void:
	var u := _make_row_major_unit()
	u._formation_angle = deg_to_rad(-25.0)
	_settle_quarter_turn_drill(u, PI * 0.5)
	_settle_quarter_turn_drill(u, PI * 0.5)
	assert_almost_eq(absf(u._drill_turn_fold), PI, 0.001, "precondition: the drills net a half-turn")
	assert_almost_eq(rad_to_deg(u._formation_angle), 155.0, 0.01, "precondition: off a half-turn")
	var t: Dictionary = _resquare_travel(u, true)
	assert_true(u._formation_mirror_x, "the re-square is the about-face's depth reflection")
	assert_eq(u._sim_soldier_row_slot.size(), u.soldiers, "with the hold-ground pairing written")
	_assert_within_residue_turn(t, _residue_only_travel(_make_row_major_unit()),
			_exact_about_face_travel(_make_row_major_unit()), "two quarters")


## A countermarch (hold_ground false) of a drilled half-turn on a residue is the about-face's
## countermarch too: each man keeps his own flank while the ranks trade ends, rather than the
## rigid swing that would carry men to the other flank.
func test_a_countermarch_of_an_about_face_onto_a_residue_keeps_each_man_on_his_flank() -> void:
	var u := _make_row_major_unit()
	u._formation_angle = deg_to_rad(-25.0)
	_settle_about_face_drill(u)
	var t: Dictionary = _resquare_travel(u, false)
	assert_true(u._formation_mirror_x, "the countermarch is the about-face's depth reflection")
	assert_eq(u._sim_soldier_row_slot.size(), 0, "no hold-ground pairing: the ranks trade ends")
	var yardstick: Dictionary = _residue_only_travel(_make_row_major_unit(), false)
	assert_true(int(t["crossed"]) <= int(yardstick["crossed"]),
		"%d men cross the centreline, against %d squaring the residue alone"
		% [int(t["crossed"]), int(yardstick["crossed"])])


## A drilled half-turn's hold-ground re-square arms no standoff window, like an exact one's:
## while its mirror is armed and the men are still moving, SoldierBodies stands the separation
## pass down as a deliberate pass-through, so a window could only ever watch the formed block.
## Its countermarch still arms one, as an exact about-face's countermarch does.
func test_a_drilled_half_turn_re_square_arms_a_window_only_for_a_countermarch() -> void:
	for hold_ground in [true, false]:
		var u := _make_row_major_unit()
		u._formation_angle = deg_to_rad(-25.0)
		_settle_about_face_drill(u)
		u._standoff_settle_until_tick = -1
		assert_true(u.reform_ranks(hold_ground), "the fold re-squares (hold_ground %s)" % hold_ground)
		if hold_ground:
			assert_eq(u._standoff_settle_until_tick, -1, "the hold-ground re-square arms no window")
		else:
			assert_gt(u._standoff_settle_until_tick, Engine.get_physics_frames(),
				"the countermarch arms the window")


## A full grid has nothing to bring forward, so an exact about-face fold is left in place. With a
## residue under the drill, the residue still has to be squared, and the drilled half-turn is
## reflected away rather than swung: each man walks exactly as far as squaring the residue alone
## moves him. A countermarch's full traversal (hold_ground false) is not run either, exactly as
## the exact about-face of a full grid runs none.
func test_a_full_grid_about_face_onto_a_residue_squares_only_the_residue() -> void:
	for hold_ground in [true, false]:
		var u := _make_full_unit()
		u._formation_angle = deg_to_rad(-25.0)
		_settle_about_face_drill(u)
		var t: Dictionary = _resquare_travel(u, hold_ground)
		assert_true(u._formation_mirror_x, "reflected, not swung (hold_ground %s)" % hold_ground)
		var yardstick: Dictionary = _residue_only_travel(_make_full_unit())
		assert_almost_eq(float(t["farthest"]), float(yardstick["farthest"]), 0.01,
			"the farthest man walks exactly the residue's turn (hold_ground %s)" % hold_ground)
		assert_eq(int(t["crossed"]), int(yardstick["crossed"]),
			"and no more men cross the centreline (hold_ground %s)" % hold_ground)


## A single rank is reflected the same way: with no depth to its slots, the reflection leaves
## each man on his own slot and he walks only the residue's turn, countermarch or not.
func test_a_single_rank_about_face_onto_a_residue_squares_only_the_residue() -> void:
	for hold_ground in [true, false]:
		var u := _make_single_rank_unit()
		assert_eq(UnitFormation.ranks_for(u.soldiers, u.formation_files(u.soldiers)), 1,
			"precondition: one rank")
		assert_true(u.soldiers % u.formation_files(u.soldiers) != 0, "precondition: a short one")
		u._formation_angle = deg_to_rad(-25.0)
		_settle_about_face_drill(u)
		var t: Dictionary = _resquare_travel(u, hold_ground)
		assert_true(u._formation_mirror_x, "reflected, not swung (hold_ground %s)" % hold_ground)
		var yardstick: Dictionary = _residue_only_travel(_make_single_rank_unit())
		assert_almost_eq(float(t["farthest"]), float(yardstick["farthest"]), 0.01,
			"the farthest man walks exactly the residue's turn (hold_ground %s)" % hold_ground)
		assert_eq(int(t["crossed"]), int(yardstick["crossed"]),
			"and no more men cross the centreline (hold_ground %s)" % hold_ground)


## A single, PARTIAL rank: eight files at full strength, down to six living men. The frontage
## is clamped to max_soldiers, not to the living count, so the six stand in one short rank of an
## eight-file grid.
func _make_single_rank_unit() -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = 8
	add_child_autofree(u)
	u.soldiers = 6
	u.position = Vector2.ZERO
	u.facing = Vector2.DOWN
	u.frontage_override = 8
	u.seed_sim_soldiers()
	return u


## A snap-absorb after the about-face drill drops its record, so the fold it leaves is squared as
## a plain residue, not reflected. The snap here leaves the fold at -125 degrees, nearer a
## half-turn than square, where a surviving half-turn record would have been reflected.
func test_a_snap_after_an_about_face_drill_drops_its_record() -> void:
	var u := _make_row_major_unit()
	u._formation_angle = deg_to_rad(-25.0)
	_settle_about_face_drill(u)
	u._face_dir(u.facing.rotated(deg_to_rad(-80.0)))   # past the snap-absorb threshold
	assert_almost_eq(rad_to_deg(u._formation_angle), -125.0, 0.01,
		"precondition: the fold is nearer a half-turn than square")
	assert_eq(u._drill_turn_fold, 0.0, "the record no longer describes the fold")
	assert_true(u.reform_ranks(true), "the fold re-squares")
	assert_false(u._formation_mirror_x, "as a plain rotation, with no reflection")


## A fold that measures a quarter keeps the quarter re-pair even when a half-turn of drill made
## it (a quarter of snap-absorb under an about-face): the angle test comes first, as before.
func test_a_drilled_half_turn_that_lands_on_a_quarter_is_re_paired() -> void:
	var u := _make_row_major_unit()
	u._formation_angle = -PI * 0.5   # a quarter of snap-absorb
	_settle_about_face_drill(u)
	assert_almost_eq(absf(u._formation_angle), PI * 0.5, 0.001, "precondition: a quarter fold")
	assert_true(u.reform_ranks(true), "the quarter fold re-squares")
	assert_false(u._formation_mirror_x, "it is not reflected")
	assert_eq(u._sim_soldier_row_slot.size(), u.soldiers, "it is re-paired from where the men stand")


## Past a 90 degree residue the plain drop is the shorter re-square: a 124 degree residue (what a
## levy's snap round onto an order behind its flank leaves) plus an about-face folds to 56, and
## dropping that swings the grid 56 degrees, where reflecting it would turn the men the residue's
## full 124. So that fold is dropped as before, not reflected.
func test_an_about_face_onto_a_residue_past_a_quarter_keeps_the_plain_drop() -> void:
	var u := _make_row_major_unit()
	u._formation_angle = deg_to_rad(-124.0)
	_settle_about_face_drill(u)
	assert_almost_eq(rad_to_deg(u._formation_angle), 56.0, 0.01, "precondition: nearer square")
	assert_true(u.reform_ranks(true), "the fold re-squares")
	assert_false(u._formation_mirror_x, "as a plain drop, with no reflection")
	assert_eq(u._sim_soldier_row_slot.size(), 0, "and no pairing written")
