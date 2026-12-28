extends GutTest
## A foot block in a fight turns to a foe at its corner man by man, each on his own ground: its heading
## comes round and no man's place moves (Unit._turns_man_by_man), ordered to hold or not. Horse turn
## as one body.

const DT := 1.0 / 60.0
# As in test_melee_reface_fold_pairings.gd: float rounding against a turn of tens of degrees.
const SLOT_KEEP_TOL := 0.01
# 45 degrees off the block's DOWN heading, and well outside its footprint.
const CORNER_FOE := Vector2(140.0, 140.0)


func _unit(uid: int, team: int, pos: Vector2, cavalry: bool) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = 60
	add_child_autofree(u)
	u.uid = uid
	u.team = team
	u.is_cavalry = cavalry
	u.facing = Vector2.DOWN
	u.position = pos
	return u


## Turn a block on `order` once to a foe at its corner: the block, and the farthest any place moved.
func _turn(order: int, host_cav: bool, foe_cav: bool, tier: int = FormationTier.CLOSE) -> Dictionary:
	var u := _unit(1, 0, Vector2.ZERO, host_cav)
	u.order_mode = order
	u.tier = tier
	u._in_enemy_contact = true
	var foe := _unit(2, 1, CORNER_FOE, foe_cav)
	foe.state = Unit.State.FIGHTING
	assert_gt(CORNER_FOE.length(), u.soldier_block_extent(), "sanity: the foe stands outside the block")
	var before: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	u._face_for_action(foe.position, DT, foe)
	var after: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var worst := 0.0
	for i in range(before.size()):
		worst = maxf(worst, before[i].distance_to(after[i]))
	return {"unit": u, "moved": worst}


func test_a_block_turns_to_a_foe_and_no_man_leaves_his_ground() -> void:
	for order: int in [0, Unit.ORDER_HOLD]:
		for foe_cav: bool in [false, true]:
			var run: Dictionary = _turn(order, false, foe_cav)
			var facing: Vector2 = run["unit"].facing
			var which: String = " (order %d, horse %s)" % [order, foe_cav]
			assert_almost_eq(facing.x, CORNER_FOE.normalized().x, 0.001, "the block faces the foe" + which)
			assert_almost_eq(facing.y, CORNER_FOE.normalized().y, 0.001, "the block faces the foe" + which)
			assert_lt(run["moved"], SLOT_KEEP_TOL, "and every man's place is where it was" + which)


func test_undrilled_men_stand_too() -> void:
	var u := _unit(1, 0, Vector2.ZERO, false)
	u.disciplined = false
	u._in_enemy_contact = true
	var before: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	u._face_for_action(CORNER_FOE, DT, null)
	var after: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	for i in range(before.size()):
		assert_lt(before[i].distance_to(after[i]), SLOT_KEEP_TOL, "man %d stands where he stood" % i)


func test_horse_on_hold_wheel_as_one() -> void:
	var u: Unit = _turn(Unit.ORDER_HOLD, true, false)["unit"]
	assert_ne(u.facing, Vector2.DOWN, "the troop turns toward the foe")
	assert_eq(u._formation_angle, 0.0, "and its grid goes with it")


func test_who_turns_on_his_own_ground() -> void:
	var u := _unit(1, 0, Vector2.ZERO, false)
	assert_true(u._turns_man_by_man(), "a foot block")
	u.tier = FormationTier.FAR
	assert_false(u._turns_man_by_man(), "not a block with no men of its own simulated")
	u.tier = FormationTier.CLOSE
	u.is_cavalry = true
	assert_false(u._turns_man_by_man(), "and not horse")
