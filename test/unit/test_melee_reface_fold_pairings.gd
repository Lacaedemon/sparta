extends GutTest
## Who folds a small re-face in a fight, so that no man's place moves (Unit._turns_man_by_man): every
## foot block, archers included, whoever the foe among its ranks is. Cavalry hosting foot or cavalry
## folds nothing: it wheels its heading and grid together (test_combat_reface_wheel.gd). The fold
## itself is covered in test_melee_reface_inside_block.gd.

const DT := 1.0 / 60.0
# 39.8 degrees off the block's DOWN heading; each test checks it lies inside the footprint.
const INSIDE_OFFSET := Vector2(-20.0, 24.0)
# As in test_melee_reface_inside_block.gd: float rounding against a turn of tens of degrees.
const SLOT_KEEP_TOL := 0.01


func _make_unit(max_soldiers: int, cavalry: bool, ranged: bool) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = max_soldiers
	add_child_autofree(u)   # _ready() sets soldiers = max_soldiers and joins groups
	u.is_cavalry = cavalry
	u.is_ranged = ranged
	u.facing = Vector2.DOWN
	u.position = Vector2.ZERO
	return u


## Re-face a block of the given kind once onto an enemy of the given kind whose centre stands
## at INSIDE_OFFSET in `enemy_state` and `enemy_order_mode`, in melee contact, and return how
## far the farthest slot moved.
func _slot_shift(host_cav: bool, host_ranged: bool, enemy_cav: bool, enemy_ranged: bool,
		enemy_state: int = Unit.State.FIGHTING, enemy_order_mode: int = 0) -> float:
	return _reface(host_cav, host_ranged, enemy_cav, enemy_ranged, enemy_state,
			enemy_order_mode)["shift"]


## The re-face _slot_shift makes, returning the host and the farthest slot's move.
func _reface(host_cav: bool, host_ranged: bool, enemy_cav: bool, enemy_ranged: bool,
		enemy_state: int = Unit.State.FIGHTING, enemy_order_mode: int = 0) -> Dictionary:
	var u := _make_unit(60, host_cav, host_ranged)
	u.uid = 1
	u._in_enemy_contact = true
	var e := _make_unit(20, enemy_cav, enemy_ranged)
	e.uid = 2
	e.team = 1
	e.position = INSIDE_OFFSET
	e.state = enemy_state
	e.order_mode = enemy_order_mode
	var local: Vector2 = INSIDE_OFFSET.rotated(-u.soldier_block_world_angle())
	var half: Vector2 = u.soldier_block_half_extents()
	assert_true(absf(local.x) <= half.x and absf(local.y) <= half.y,
		"sanity: the enemy's centre is inside the host's footprint")
	var before: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	u._face_for_action(e.position, DT, e)
	var after: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var worst := 0.0
	for i in range(before.size()):
		worst = maxf(worst, before[i].distance_to(after[i]))
	return {"unit": u, "shift": worst}


func test_infantry_hosting_cavalry_holds_the_grid() -> void:
	assert_lt(_slot_shift(false, false, true, false), SLOT_KEEP_TOL, "riders inside a foot block hold its grid")


func test_archers_hosting_cavalry_hold_the_grid() -> void:
	assert_lt(_slot_shift(false, true, true, false), SLOT_KEEP_TOL, "archers are a foot block too")


func test_archers_against_archers_hold_the_grid() -> void:
	assert_lt(_slot_shift(false, true, false, true), SLOT_KEEP_TOL, "each archer turns where he stands")


func test_cavalry_hosting_infantry_turns_the_grid() -> void:
	_assert_not_folded(_reface(true, false, false, false)["unit"],
		"a troop riding through foot keeps its own front to follow")


func test_cavalry_hosting_cavalry_turns_the_grid() -> void:
	_assert_not_folded(_reface(true, false, true, false)["unit"],
		"horse against horse turns its grid with its heading")


## A cavalry host wheels rather than snapping, so its first tick moves its grid only a
## little; what the pairing decides is that the turn goes with the heading, not into the fold.
func _assert_not_folded(u: Unit, msg: String) -> void:
	assert_ne(u.facing, Vector2.DOWN, msg + ": the heading turns toward the enemy")
	assert_eq(u._formation_angle, 0.0, msg + ": nothing is folded into the grid")
	assert_eq(u._absorbed_fold, 0.0, msg + ": and nothing is counted as absorbed")


func test_infantry_hosting_infantry_holds_the_grid() -> void:
	assert_lt(_slot_shift(false, false, false, false), SLOT_KEEP_TOL, "a foot squad among the ranks is no different")


func test_infantry_hosting_a_caracole_holds_the_grid() -> void:
	assert_lt(_slot_shift(false, false, true, false, Unit.State.MOVING, Unit.ORDER_CYCLE_CHARGE),
		SLOT_KEEP_TOL, "nor are riders who will ride out again")


func test_infantry_hosting_charging_cavalry_holds_the_grid() -> void:
	assert_lt(_slot_shift(false, false, true, false, Unit.State.MOVING), SLOT_KEEP_TOL,
		"riders still moving in a plain charge are held, as fighting ones are")
