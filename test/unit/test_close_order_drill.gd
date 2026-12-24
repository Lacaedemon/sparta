extends GutTest
## What a drill does when it is ordered to a block standing closer than open order
## (CloseOrderDrill.Reading; Bingham's note on Aelian 29.3 says the doubling "must be done in open
## order", and no source says what a commander does with a closer block, so each reading is the
## sim's own; docs/historical-reshaping-maneuvers.md, "The explicatio drills"):
## - OPEN_FIRST, the default: the block opens out to open order, each man keeping his file and
##   rank, and then does the drill from open order.
## - REFUSE: the order is refused, said out loud, and the block stands as it was.

const SPAWN := Vector2(500, 300)
const SPEARMEN := 140
const HALF_FILE := UnitFormation.ExplicatioDrill.HALF_FILE
const OUTWARD := UnitFormation.ExplicatioSide.OUTWARD
const LENGTHEN := UnitFormation.ExplicatioGround.LENGTHEN
const SAME_GROUND := UnitFormation.ExplicatioGround.SAME_GROUND
const CENTRE := UnitFormation.Anchor.CENTRE
const WALK := DuplicatioMarch.Reading.WALK
const TOGETHER := ExplicatioOpening.Reading.TOGETHER
const OPEN_FIRST := CloseOrderDrill.Reading.OPEN_FIRST
const REFUSE := CloseOrderDrill.Reading.REFUSE
# Enough for 140 Spearmen to open out from locked shields and then do the half-file drill.
const OPEN_AND_DRILL_TICKS := 6000
# The quarter-turn the combo makes before its widen arms, as test_explicatio_drill's combo tests
# wait for it.
const TURN_TICKS := 600
# A cap on the wait for the doubled block to close from open order to locked shields; the test
# goes on as soon as the men settle, and reads nothing from where they stand.
const CLOSE_TICKS := 3000

var _battle: Node = null


## Stand-in for the HUD: keeps every message flashed, so a test reads what the player was told.
class HudStub:
	var messages: Array = []

	func flash_message(text: String) -> void:
		messages.append(text)


## Put a HudStub in the battle's HUD slot and return it.
func _stub_hud() -> HudStub:
	var hud := HudStub.new()
	_battle._hud = hud
	return hud


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


func _stage(count: int = SPEARMEN) -> Unit:
	Replay.forced_seed = 1971
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true   # set before add_child so Battle._ready reads it
	_battle.scenario = [{"team": 0, "type": "Spearmen", "x": SPAWN.x, "y": SPAWN.y,
			"count": count, "facing": [0, 1]}]
	add_child(_battle)
	for _i in range(40):
		await get_tree().physics_frame
	for child in _battle._units.get_children():
		if child is Unit:
			return child
	return null


## The orders closer than open order are the close orders; open order is not.
func test_every_order_closer_than_open_order_is_close() -> void:
	for mode in [Unit.FORMATION_NORMAL, Unit.FORMATION_TIGHT, Unit.FORMATION_SHIELD_WALL,
			Unit.FORMATION_TESTUDO]:
		assert_true(Unit.in_close_order(mode), "mode %d stands closer than open order" % mode)
	assert_false(Unit.in_close_order(Unit.FORMATION_LOOSE), "open order")


## Refused in close order: the widen handed to the block directly is refused, said out loud, and
## the B order is not issued; the block keeps its width and its order, and does no drill.
func test_a_drill_refused_in_close_order_leaves_the_block_as_it_was() -> void:
	var u: Unit = await _stage()
	assert_eq(u.formation_mode, Unit.FORMATION_TIGHT, "precondition: Spearmen at locked shields")
	var files: int = UnitFormation.frontage(u)
	watch_signals(u)
	u.set_frontage(2 * files, 0.0, HALF_FILE, CENTRE, OUTWARD, LENGTHEN, WALK, TOGETHER, REFUSE)
	assert_signal_emitted_with_parameters(u, "close_order_refused",
			[CloseOrderDrill.refusal("The explicatio")])   # the refusal is said
	assert_push_error_count(0, "a refusal is an expected outcome, said through the signal, not an error")
	assert_eq(UnitFormation.frontage(u), files, "the width stays")
	assert_eq(u.formation_mode, Unit.FORMATION_TIGHT, "the order stays")
	assert_false(u.explicatio_drill_active(), "no drill and no opening")
	var hud: HudStub = _stub_hud()
	_battle.enqueue_file_double([u.uid], 1, CENTRE, HALF_FILE, OUTWARD, LENGTHEN, WALK, TOGETHER,
			REFUSE)
	assert_eq(UnitFormation.frontage(u), files, "the B order is not issued")
	assert_false(u.explicatio_drill_active(), "no drill from the B order")
	assert_eq(hud.messages, [CloseOrderDrill.refusal("The explicatio")], "the player is told why")


## Open then drill, the default: the block takes open order at its old width and its men open
## out, each keeping his file and rank, while the drill waits; once every man has taken his place
## the drill begins and doubles the files from open order, and ends.
func test_a_drill_ordered_in_close_order_opens_the_block_first() -> void:
	var u: Unit = await _stage()
	var files: int = UnitFormation.frontage(u)
	var file_of: PackedInt32Array = u._sim_soldier_file.duplicate()
	_battle.enqueue_file_double([u.uid], 1, CENTRE, HALF_FILE, OUTWARD, LENGTHEN)
	assert_eq(u.formation_mode, Unit.FORMATION_LOOSE, "the block takes open order")
	assert_eq(UnitFormation.frontage(u), files, "at its old width while it opens")
	assert_true(u._drill_opening, "the men open out first")
	assert_eq(u._sim_soldier_file, file_of, "each man keeps his file as it opens")
	var opened_at: int = -1
	var ended_at: int = -1
	for t in range(OPEN_AND_DRILL_TICKS):
		await get_tree().physics_frame
		if opened_at < 0 and not u._drill_opening:
			opened_at = t
			assert_eq(UnitFormation.frontage(u), 2 * files, "the drill begins once opened")
			assert_true(u.explicatio_drill_active(), "the drill is under way")
		if opened_at >= 0 and not u.explicatio_drill_active():
			ended_at = t
			break
	assert_gte(opened_at, 0, "the block opened out")
	assert_gte(ended_at, 0, "the drill ended")
	assert_eq(UnitFormation.frontage(u), 2 * files, "the files doubled")
	assert_eq(u.formation_mode, Unit.FORMATION_LOOSE, "in open order")


## A formation ordered while the block opens out is the newer order: the opening ends, the drill
## that waited on it is dropped, and the block closes to the order the player chose and stays there
## at its old width.
func test_a_formation_ordered_while_the_block_opens_drops_the_drill() -> void:
	var u: Unit = await _stage()
	var files: int = UnitFormation.frontage(u)
	_battle.enqueue_file_double([u.uid], 1, CENTRE, HALF_FILE, OUTWARD, LENGTHEN)
	for _t in range(30):
		await get_tree().physics_frame
	assert_true(u._drill_opening, "precondition: the block is still opening out")
	_battle.enqueue_formation([u.uid], Unit.FORMATION_TIGHT)
	for _t in range(CLOSE_TICKS):
		await get_tree().physics_frame
		if u.formation_mode == Unit.FORMATION_TIGHT and u._reform_bodies_settled():
			break
	assert_true(u._reform_bodies_settled(), "the men closed up")
	for _t in range(600):   # ten seconds more: the dropped drill does not come back
		await get_tree().physics_frame
	assert_eq(u.formation_mode, Unit.FORMATION_TIGHT, "the block keeps the order the player chose")
	assert_false(u.explicatio_drill_active(), "no opening and no drill")
	assert_eq(UnitFormation.frontage(u), files, "the files never doubled")


## A widen on the same ground from locked shields is issued under the default: the block opens
## out to open order first, which has a closer order to take.
func test_a_same_ground_drill_from_locked_shields_opens_first() -> void:
	var u: Unit = await _stage()
	var files: int = UnitFormation.frontage(u)
	_battle.enqueue_file_double([u.uid], 1, CENTRE, HALF_FILE, OUTWARD, SAME_GROUND)
	assert_true(u._drill_opening, "the order is issued, and the block opens first")
	assert_eq(UnitFormation.frontage(u), files, "at its old width while it opens")
	assert_eq(u._opening_then.get("ground", -1), SAME_GROUND, "the drill keeps its ground")


## A widen on the same ground handed straight to a block at locked shields that cannot be given the
## drill, here because it is marching, does not open out first, and locked shields have no closer
## order to take: set_frontage reports it and leaves the width and the order as they were.
func test_a_same_ground_widen_of_a_marching_block_at_locked_shields_is_reported() -> void:
	var u: Unit = await _stage()
	assert_eq(u.formation_mode, Unit.FORMATION_TIGHT, "precondition: Spearmen at locked shields")
	var files: int = UnitFormation.frontage(u)
	u.move_target = u.global_position + Vector2(0, 200)
	u.has_move_target = true   # marching: the drill cannot be dealt to it
	u.set_frontage(2 * files, 0.0, HALF_FILE, CENTRE, OUTWARD, SAME_GROUND)
	assert_push_error("a widen on the same ground needs a closer order", "the impossible widen is reported")
	assert_false(u._drill_opening, "the block does not open out")
	assert_eq(UnitFormation.frontage(u), files, "the width stays")
	assert_eq(u.formation_mode, Unit.FORMATION_TIGHT, "the order stays")


## A countermarch that marches men through the block (its rear rank short) is refused in close
## order under REFUSE, and opens the block first under the default.
func test_a_countermarch_through_a_close_block_opens_first_or_is_refused() -> void:
	var u: Unit = await _stage()
	assert_true(u.countermarch_crosses(), "precondition: 140 men leave the rear rank short")
	var hud: HudStub = _stub_hud()
	u.countermarch(Unit.CountermarchVariant.CHORAL, REFUSE)
	assert_push_error_count(0, "a refusal is an expected outcome, said through the signal, not an error")
	assert_eq(hud.messages, [CloseOrderDrill.refusal("The countermarch")], "the player is told why")
	assert_eq(u.countermarch_variant(), -1, "no countermarch")
	assert_eq(u.formation_mode, Unit.FORMATION_TIGHT, "the order stays")
	u.countermarch(Unit.CountermarchVariant.CHORAL)
	assert_true(u._drill_opening, "the block opens out first")
	assert_eq(u.formation_mode, Unit.FORMATION_LOOSE, "to open order")
	assert_eq(u._opening_then.get("kind", ""), "countermarch", "the countermarch waits on it")


## While the block opens out it has no order yet, and the panel names the drill it opens for
## rather than "Holding position", which would tell the player nothing; a countermarch reads as
## the countermarch, variant and maneuver, from the order on.
func test_the_panel_names_the_drill_a_block_opens_for() -> void:
	var u: Unit = await _stage()
	u.countermarch(Unit.CountermarchVariant.CHORAL)
	assert_true(u._drill_opening, "precondition: the block opens out first")
	assert_null(u.current_order, "precondition: no order while it opens")
	assert_eq(u.order_summary(), "Opening order (countermarch, Choral)", "the panel")
	assert_eq(u.countermarch_variant(), Unit.CountermarchVariant.CHORAL, "the variant")
	assert_eq(u.current_maneuver(), Unit.Maneuver.COUNTERMARCH, "the maneuver")
	_battle.free()
	_battle = null
	await get_tree().physics_frame
	u = await _stage()
	_battle.enqueue_file_double([u.uid], 1, CENTRE, HALF_FILE, OUTWARD, LENGTHEN)
	assert_true(u._drill_opening, "precondition: the block opens out first")
	assert_eq(u.order_summary(), "Opening order (explicatio)", "the panel names the widen")
	assert_eq(u.countermarch_variant(), -1, "no countermarch")


## The turn-and-unfold combo's widen reads the close-order reading it was ordered with
## (Order.close_order), not a default: refused, said out loud, the turned block of 140 Spearmen
## stands on its 16 files at locked shields and does no drill. The player is told when the widen
## is refused, after the turn, not when the order is given: whether the widen is the drill is read
## off the turned block.
func test_a_combo_widen_in_close_order_is_refused_under_refuse() -> void:
	var u: Unit = await _stage()
	var hud: HudStub = _stub_hud()
	_battle.enqueue_turn_explicatio([u.uid], 1, REFUSE)
	assert_eq(hud.messages, [], "nothing is said before the turn")
	var waited: int = 0
	while UnitFormation.frontage(u) == 9 and waited < TURN_TICKS:
		await get_tree().physics_frame
		waited += 1
	assert_push_error_count(0, "a refusal is an expected outcome, said through the signal, not an error")
	assert_eq(hud.messages, [CloseOrderDrill.refusal("The explicatio")], "the player is told why")
	assert_eq(UnitFormation.frontage(u), 16, "the turned block stands on its 16 files")
	assert_eq(u.formation_mode, Unit.FORMATION_TIGHT, "the order stays")
	assert_false(u.explicatio_drill_active(), "no drill and no opening")
	var saved: Order = Order.from_dict(Order.new_file_double(1, HALF_FILE, OUTWARD, LENGTHEN,
			TOGETHER, REFUSE).to_dict())
	assert_eq(saved.close_order, REFUSE, "the reading survives a save")


## A column of 139 men on 2 files at locked shields turns onto 70 files, and the widen from 70
## files cannot be dealt as the drill (139 men fill 139 files, not 140), so it is no drill and
## nothing refuses it under REFUSE: the player is told nothing, though the column stood where a
## widen of its own 2 files would have been the drill.
func test_a_combo_widen_that_is_not_the_drill_after_the_turn_is_not_said_refused() -> void:
	var u: Unit = await _stage(139)
	u.set_frontage(2)
	for _i in range(TURN_TICKS):
		await get_tree().physics_frame
	assert_eq(UnitFormation.frontage(u), 2, "precondition: a column on 2 files")
	assert_true(u.drill_in_close_order(1), "precondition: its own widen would be the drill")
	var hud: HudStub = _stub_hud()
	_battle.enqueue_turn_explicatio([u.uid], 1, REFUSE)
	# The quarter turn presents 70 files two deep; the widen then deals all 139 men in one rank.
	for _i in range(4 * TURN_TICKS):
		await get_tree().physics_frame
		if UnitFormation.frontage(u) == 139:
			break
	assert_eq(UnitFormation.frontage(u), 139, "the turn ran, and the widen after it")
	assert_eq(hud.messages, [], "nothing was refused, and nothing is said")


## By default the combo's widen opens the turned block out first, at its 16 files, and the drill
## to 32 files waits on it.
func test_a_combo_widen_in_close_order_opens_first_by_default() -> void:
	var u: Unit = await _stage()
	_battle.enqueue_turn_explicatio([u.uid], 1)
	var waited: int = 0
	while UnitFormation.frontage(u) == 9 and waited < TURN_TICKS:
		await get_tree().physics_frame
		waited += 1
	assert_true(u._drill_opening, "the block opens out first")
	assert_eq(u.formation_mode, Unit.FORMATION_LOOSE, "to open order")
	assert_eq(UnitFormation.frontage(u), 16, "at the turned block's 16 files while it opens")
	assert_eq(int(u._opening_then.get("files", -1)), 32, "the drill to 32 files waits on it")


## A lengthening explicatio done from close order (it opens out first) and closed up again after
## is undone from close order too: the block opens out first, still holding the files the
## explicatio dealt (explicatio_undoable after _begin_opening's deal), and then the duplicatio
## takes the men back, which ends at the old width. This covers undoing an explicatio from close
## order, an undo path no other test reaches.
func test_the_duplicatio_of_a_lengthening_explicatio_closed_up_opens_first() -> void:
	var u: Unit = await _stage()
	var files: int = UnitFormation.frontage(u)
	_battle.enqueue_file_double([u.uid], 1, CENTRE, HALF_FILE, OUTWARD, LENGTHEN)
	var ended: bool = false
	for _t in range(OPEN_AND_DRILL_TICKS):
		await get_tree().physics_frame
		if not u.explicatio_drill_active():
			ended = true
			break
	assert_true(ended, "precondition: the explicatio ended")
	assert_eq(UnitFormation.frontage(u), 2 * files, "precondition: the files doubled")
	u.set_formation(Unit.FORMATION_TIGHT)
	for _t in range(CLOSE_TICKS):
		await get_tree().physics_frame
		if u._reform_bodies_settled():
			break
	assert_true(u.explicatio_undoable(), "precondition: the block still holds the explicatio's files")
	_battle.enqueue_file_double([u.uid], -1, CENTRE, HALF_FILE, OUTWARD, LENGTHEN)
	assert_true(u._drill_opening, "the block opens out first")
	assert_eq(int(u._opening_then.get("files", -1)), files, "the duplicatio waits on it")
	assert_eq(u.order_summary(), "Opening order (duplicatio)", "the panel names the narrowing")
	var reversed: bool = false
	var undone: bool = false
	for _t in range(OPEN_AND_DRILL_TICKS):
		await get_tree().physics_frame
		if not u._drill_opening and u._explicatio_reverse:
			reversed = true
		if reversed and not u.explicatio_drill_active():
			undone = true
			break
	assert_true(reversed, "once opened, the duplicatio is the explicatio in reverse")
	assert_true(undone, "the duplicatio ended")
	assert_eq(UnitFormation.frontage(u), files, "at the old width")
