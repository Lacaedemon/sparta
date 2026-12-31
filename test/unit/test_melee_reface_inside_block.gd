extends GutTest
## A foot block in enemy contact folds a small re-face into _formation_angle in _face_for_action: the
## heading turns onto the foe, but the slot grid stays where the men stand. Before, a correction up
## to ENGAGE_TURN_THRESHOLD (75 degrees) turned the whole grid about the anchor unabsorbed, so
## riders among the ranks wound the grid round after their bearing tick by tick. The heading is
## not held back, so there is no stored turn to give back; the fold
## left behind is squared a bounded turn at a time once the block is clear, unless a later turn
## folded on top of it leaves it for an order (test_absorbed_fold_squares_when_clear.gd).
## Who folds is covered in test_melee_reface_fold_pairings.gd.

const DT := 1.0 / 60.0
# Inside a 60-man block's footprint (sanity-checked in each test that uses it) but well off its
# middle, where the block turns to nobody: 39.8 degrees off the block's DOWN heading.
const INSIDE_OFFSET := Vector2(-40.0, 48.0)
# Two slot sets computed from the same unit state agree to float rounding, so any slot moving
# more than this has been moved by an unabsorbed facing change. An unabsorbed turn of theta
# moves the farthest slot by 2 * R * sin(theta / 2); _unabsorbed_shift_floor takes half of
# that, and each test checks the floor is at least 100 times this tolerance.
const SLOT_KEEP_TOL := 0.01
# A facing written from a normalised direction reads back to float rounding.
const FACING_TOL := 1e-5


func _make_unit(max_soldiers: int = 60) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = max_soldiers
	add_child_autofree(u)   # _ready() sets soldiers = max_soldiers and joins groups
	u.facing = Vector2.DOWN
	u.position = Vector2.ZERO
	return u


## The block under test, in melee contact as the fold requires.
func _make_block() -> Unit:
	var u := _make_unit()
	u.uid = 1
	u._in_enemy_contact = true
	return u


func _make_enemy(pos: Vector2) -> Unit:
	var e := _make_unit(20)
	e.uid = 2
	e.team = 1
	e.position = pos
	e.state = Unit.State.FIGHTING
	e.is_cavalry = true
	return e


func _max_slot_shift(a: PackedVector2Array, b: PackedVector2Array) -> float:
	var worst := 0.0
	for i in range(a.size()):
		worst = maxf(worst, a[i].distance_to(b[i]))
	return worst


## Whether `p` lies inside `u`'s slot footprint: the half extents in the grid's own frame.
## Computed here from accessors that predate the change, so the file runs on either side of it.
func _inside_footprint(u: Unit, p: Vector2) -> bool:
	var local: Vector2 = (p - u.position).rotated(-u.soldier_block_world_angle())
	var half: Vector2 = u.soldier_block_half_extents()
	return absf(local.x) <= half.x and absf(local.y) <= half.y


## A lower bound on how far an unabsorbed turn of `theta` moves the farthest slot of `u`:
## half the chord 2 * R * sin(theta / 2) at the block's circumradius R, so the bound holds for
## a block whose farthest slot is anywhere past half that radius.
func _unabsorbed_shift_floor(u: Unit, theta: float) -> float:
	return 0.5 * 2.0 * u.soldier_block_extent() * sin(absf(theta) * 0.5)


## How far (rad) the heading of `u` is off the bearing to `e`.
func _off_bearing(u: Unit, e: Unit) -> float:
	return absf(angle_difference(u.facing.angle(), (e.position - u.position).angle()))


func _assert_facing(u: Unit, want: Vector2, msg: String) -> void:
	var w: Vector2 = want.normalized()
	assert_almost_eq(u.facing.x, w.x, FACING_TOL, msg + " (x)")
	assert_almost_eq(u.facing.y, w.y, FACING_TOL, msg + " (y)")


func test_an_enemy_inside_the_footprint_turns_the_heading_but_not_the_grid() -> void:
	var u := _make_block()
	var e := _make_enemy(u.position + INSIDE_OFFSET)
	var turn: float = Vector2.DOWN.angle_to(INSIDE_OFFSET)
	assert_true(_inside_footprint(u, e.position), "sanity: the enemy's centre is inside the footprint")
	assert_gt(_unabsorbed_shift_floor(u, turn), 100.0 * SLOT_KEEP_TOL,
		"sanity: an unabsorbed turn would move a slot far past the tolerance")
	var before: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	assert_true(u._face_for_action(e.position, DT, e), "the block reports itself faced and fights on")
	_assert_facing(u, INSIDE_OFFSET, "the heading is on the riders")
	assert_almost_eq(u._formation_angle, -turn, FACING_TOL, "the turn is folded into the grid")
	assert_lt(_max_slot_shift(before, u.soldier_world_slots(u.soldiers)), SLOT_KEEP_TOL,
		"no slot moves in the world")
	assert_eq(u._engage_turn_target, Vector2.ZERO, "no turn-in-place is armed")


func test_the_grid_stays_while_an_enemy_works_round_inside_the_block() -> void:
	# The feedback loop the issue measured: the bearing to an enemy among the ranks walks
	# round the anchor in steps far under the snap threshold, well off the middle of the block. The
	# heading follows all 100 one-degree steps; the grid follows none.
	var u := _make_block()
	var e := _make_enemy(u.position + INSIDE_OFFSET)
	var before: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	for step in range(40, 141):
		e.position = u.position + Vector2(0.0, 55.0).rotated(deg_to_rad(float(step)))
		assert_true(_inside_footprint(u, e.position), "sanity: the walk stays inside the footprint")
		u._face_for_action(e.position, DT, e)
	_assert_facing(u, Vector2.DOWN.rotated(deg_to_rad(140.0)), "the heading has followed the walk")
	assert_lt(_max_slot_shift(before, u.soldier_world_slots(u.soldiers)), SLOT_KEEP_TOL,
		"after 100 one-degree steps every slot is where it started")


func test_a_foe_riding_out_of_the_block_does_not_swing_it() -> void:
	var u := _make_block()
	var lag := deg_to_rad(40.0)
	var e := _make_enemy(u.position + Vector2(0.0, 30.0).rotated(lag))
	assert_true(_inside_footprint(u, e.position), "sanity: the rider starts inside the footprint")
	var before: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	u._face_for_action(e.position, DT, e)
	for off: float in [0.0, 5.0]:
		var bearing: float = lag + deg_to_rad(off)
		e.position = u.position + Vector2(0.0, 3.0 * u.soldier_block_extent()).rotated(bearing)
		assert_false(_inside_footprint(u, e.position), "sanity: the rider has left the footprint")
		u._face_for_action(e.position, DT, e)
		_assert_facing(u, Vector2.DOWN.rotated(bearing), "the men turn after him")
	assert_eq(u._engage_turn_target, Vector2.ZERO, "nothing is left to turn in place")
	assert_lt(_max_slot_shift(before, u.soldier_world_slots(u.soldiers)), SLOT_KEEP_TOL,
		"and every man stands where he stood")


func test_a_reissued_order_squares_the_fold_a_bounded_turn_at_a_time() -> void:
	# The fold the riders leave is squared by the next order: kept while the block is in the
	# fight, and once it is clear turned out no faster than the far slot can jog, never in one
	# tick.
	var u := _make_block()
	var e := _make_enemy(u.position + INSIDE_OFFSET)
	u._face_for_action(e.position, DT, e)
	var fold: float = u._formation_angle
	assert_gt(absf(fold), 0.5, "sanity: a fold of tens of degrees is left")
	var before: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	u.start_order_response()
	assert_eq(u._formation_angle, fold, "an order in the fight keeps the fold")
	assert_true(u._resquare_pending, "and squares it once the block is clear")
	assert_lt(_max_slot_shift(before, u.soldier_world_slots(u.soldiers)), SLOT_KEEP_TOL,
		"no slot moves on the order")
	u._in_enemy_contact = false
	u._contact_clear_time = Unit.RESQUARE_CONTACT_CLEAR_TIME
	var radius: float = u._formation_local_half_extents().length()
	var per_tick: float = u.bounded_turn_rate(radius) * DT * u.soldier_block_extent()
	var worst := 0.0
	for _i in range(600):
		var prev: PackedVector2Array = u.soldier_world_slots(u.soldiers)
		u._advance_grid_lag(DT)
		worst = maxf(worst, _max_slot_shift(prev, u.soldier_world_slots(u.soldiers)))
	assert_almost_eq(u.grid_fold(), 0.0, FACING_TOL, "the fold is squared out of the fight")
	assert_lt(worst, 1.01 * per_tick, "no tick moves a slot further than the bounded turn allows")


func test_a_foe_near_the_middle_far_off_the_front_is_fought_without_a_turn() -> void:
	# The bearing to a foe near the middle of the block flips from side to side as he shifts a step.
	# A turn-in-place onto it, blows held back, never comes to its end.
	var u := _make_block()
	var e := _make_enemy(u.position + Vector2(0.0, 3.0).rotated(deg_to_rad(170.0)))
	var before: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	for t in range(20):
		e.position = u.position + Vector2(0.0, 3.0).rotated(deg_to_rad(170.0 if t % 2 == 0 else -100.0))
		assert_true(u._face_for_action(e.position, DT, e), "the men beside him strike on tick %d" % t)
	assert_eq(u._engage_turn_target, Vector2.ZERO, "no turn-in-place is armed")
	assert_almost_eq(u.facing.angle_to(Vector2.DOWN), 0.0, FACING_TOL, "the block keeps its heading")
	assert_lt(_max_slot_shift(before, u.soldier_world_slots(u.soldiers)), SLOT_KEEP_TOL, "and its ground")


func test_a_foe_near_the_middle_does_not_turn_the_block_by_small_steps_either() -> void:
	# He shifts about ahead of the middle, never far enough off the front to begin a turn in place. A
	# heading that followed him would be left far off the ranks when he is dead, and the block would
	# wheel to square with it, though nobody had ordered it.
	var u := _make_block()
	var e := _make_enemy(u.position)
	for step in range(0, 121):
		e.position = u.position + Vector2(0.0, 30.0).rotated(deg_to_rad(float(step)))
		assert_true(u._face_for_action(e.position, DT, e), "the men beside him strike, step %d" % step)
	_assert_facing(u, Vector2.DOWN, "the block keeps its heading")
	assert_eq(u._formation_angle, 0.0, "and its ranks stand square to it")
	assert_eq(u._absorbed_fold, 0.0, "so nothing is left to square when he is dead")


func test_a_turn_under_way_ends_when_the_foe_gets_near_the_middle() -> void:
	var u := _make_block()
	var e := _make_enemy(u.position + Vector2(0.0, 300.0).rotated(deg_to_rad(120.0)))
	assert_false(_inside_footprint(u, e.position), "sanity: the enemy stands outside the block")
	assert_false(u._face_for_action(e.position, DT, e), "the block holds its blows as it turns")
	assert_ne(u._engage_turn_target, Vector2.ZERO, "a turn-in-place onto a foe outside is armed")
	# Most of the way round: so near his bearing that no turn would be begun, too far off to strike.
	for _t in range(60):
		if _off_bearing(u, e) < Unit.ENGAGE_TURN_THRESHOLD:
			break
		u._face_for_action(e.position, DT, e)
	assert_lt(_off_bearing(u, e), Unit.ENGAGE_TURN_THRESHOLD, "sanity: no turn would be begun from here")
	assert_gt(_off_bearing(u, e), Unit.ENGAGE_TURN_FIGHT_TOLERANCE + 0.2, "sanity: nor a blow struck")
	e.position = u.position + Vector2(0.0, 30.0).rotated(deg_to_rad(120.0))
	assert_true(_inside_footprint(u, e.position), "sanity: the enemy has got inside")
	assert_true(u._face_for_action(e.position, DT, e), "the men beside him strike")
	assert_eq(u._engage_turn_target, Vector2.ZERO, "and the turn is over")


func test_a_wide_line_turns_to_a_foe_among_its_ranks_who_stands_well_off_its_middle() -> void:
	# He stands on one side of the block, so the bearing to him names a front. A block that kept
	# its heading would have its back or its flank to him, and could not give ground before him.
	var u := _make_block()
	u.frontage_override = 20
	var half: Vector2 = u.soldier_block_half_extents()
	var shorter: float = minf(half.x, half.y)
	for out: float in [0.9, 1.1]:
		var e := _make_enemy(u.position + Vector2.RIGHT * shorter * out)
		assert_true(_inside_footprint(u, e.position), "sanity: he stands among the ranks")
		var strikes: bool = u._face_for_action(e.position, DT, e)
		if out < 1.0:
			assert_true(strikes, "near the middle the men beside him strike")
			assert_eq(u._engage_turn_target, Vector2.ZERO, "and no turn is armed")
		else:
			assert_false(strikes, "further out the block holds its blows")
			assert_ne(u._engage_turn_target, Vector2.ZERO, "and turns to him")


func test_out_of_contact_the_grid_turns_as_before() -> void:
	# A large block closing on a target its own footprint already takes in still has a front
	# to bring round: out of enemy contact the snap turns the grid with the heading.
	var u := _make_block()
	u.relational_keeping = false   # a test of the slot grid
	u._in_enemy_contact = false
	var e := _make_enemy(u.position + INSIDE_OFFSET)
	assert_true(_inside_footprint(u, e.position), "sanity: the enemy's centre is inside the footprint")
	var before: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	u._face_for_action(e.position, DT, e)
	assert_gt(absf(u.facing.angle_to(Vector2.DOWN)), 0.1, "the facing turns onto the enemy")
	assert_gt(_max_slot_shift(before, u.soldier_world_slots(u.soldiers)),
		_unabsorbed_shift_floor(u, Vector2.DOWN.angle_to(INSIDE_OFFSET)), "the grid turns with the heading")
