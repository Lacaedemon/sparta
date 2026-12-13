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

var _battle: Node = null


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
	u.set_frontage(2 * files, 0.0, HALF_FILE, CENTRE, OUTWARD, LENGTHEN, WALK, TOGETHER, REFUSE)
	assert_push_error("done in open order", "the refusal is reported")
	assert_eq(UnitFormation.frontage(u), files, "the width stays")
	assert_eq(u.formation_mode, Unit.FORMATION_TIGHT, "the order stays")
	assert_false(u.explicatio_drill_active(), "no drill and no opening")
	_battle.enqueue_file_double([u.uid], 1, CENTRE, HALF_FILE, OUTWARD, LENGTHEN, WALK, TOGETHER,
			REFUSE)
	assert_eq(UnitFormation.frontage(u), files, "the B order is not issued")
	assert_false(u.explicatio_drill_active(), "no drill from the B order")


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


## A widen on the same ground from locked shields is issued under the default: the block opens
## out to open order first, which has a closer order to take.
func test_a_same_ground_drill_from_locked_shields_opens_first() -> void:
	var u: Unit = await _stage()
	var files: int = UnitFormation.frontage(u)
	_battle.enqueue_file_double([u.uid], 1, CENTRE, HALF_FILE, OUTWARD, SAME_GROUND)
	assert_true(u._drill_opening, "the order is issued, and the block opens first")
	assert_eq(UnitFormation.frontage(u), files, "at its old width while it opens")
	assert_eq(u._opening_then.get("ground", -1), SAME_GROUND, "the drill keeps its ground")


## A countermarch that marches men through the block (its rear rank short) is refused in close
## order under REFUSE, and opens the block first under the default.
func test_a_countermarch_through_a_close_block_opens_first_or_is_refused() -> void:
	var u: Unit = await _stage()
	assert_true(u.countermarch_crosses(), "precondition: 140 men leave the rear rank short")
	u.countermarch(Unit.CountermarchVariant.CHORAL, REFUSE)
	assert_push_error("done in open order", "the refusal is reported")
	assert_eq(u.countermarch_variant(), -1, "no countermarch")
	assert_eq(u.formation_mode, Unit.FORMATION_TIGHT, "the order stays")
	u.countermarch(Unit.CountermarchVariant.CHORAL)
	assert_true(u._drill_opening, "the block opens out first")
	assert_eq(u.formation_mode, Unit.FORMATION_LOOSE, "to open order")
	assert_eq(u._opening_then.get("kind", ""), "countermarch", "the countermarch waits on it")
