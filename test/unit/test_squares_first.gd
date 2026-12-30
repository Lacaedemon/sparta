extends "res://test/helpers/explicatio_drill_case.gd"
## The explicatio of a block whose files do not run the way its men face (SquaresFirst): one that has
## turned about does the drill from its new front, and one whose ranks are still coming round dresses
## first and then does it.


## Turn `u` about where it stands and wait till every man has turned.
func _turn_about(u: Unit) -> void:
	u.conversio()
	await _run(90)
	assert_almost_eq(absf(u.grid_fold()), PI, 1e-3, "precondition: turned about on its files")


## A block that has turned about, its short rank now in front, does the drill: the men now in front hold
## their line while the files open, and every man of the old rear half steps up between them.
func test_a_block_that_has_turned_about_does_the_drill_from_its_new_front() -> void:
	for count: int in [60, 64]:   # a short rank, and none
		var spec: Dictionary = _spearmen([0, 1], SPAWN, count)
		spec["frontage"] = 8
		var units: Array = await _stage([spec])
		var u: Unit = units[0]
		await _turn_about(u)
		assert_eq(UnitFormation.frontage(u), 8, "precondition: 8 files")
		var stood: PackedVector2Array = u._sim_soldier_pos.duplicate()
		var front: float = _front(u, u.facing)
		_battle.enqueue_file_double([u.uid], 1)
		assert_true(u.explicatio_drill_active(), "%d men: the drill" % count)
		assert_almost_eq(u.grid_fold(), 0.0, 1e-4, "its files run the way it faces")
		var leaders: int = 0
		for i in range(count):
			if u._sim_soldier_rank[i] == 0 and _role(u, i) != UnitFormation.SoldierRole.HEMILOCHITES:
				leaders += 1
				assert_gt(stood[i].dot(u.facing), front - 1.1 * u.rank_pitch_wu(),
						"%d men: a file leader is one of the men now in front" % count)
		assert_eq(leaders, 8, "one for each file it stood on")
		var walk: Dictionary = await _walk(u, DRILL_TICKS)
		assert_gte(walk["ended"], 0, "%d men: the drill ended" % count)
		assert_eq(UnitFormation.frontage(u), 16)
		assert_lt(walk["overtake"], 0.25 * u.rank_pitch_wu(), "nobody passes the man ahead of him")
		await _free_battle()


## Widened with one flank held after it has turned about, the block holds the flank on the side its men
## call by that name now.
func test_a_turned_block_holds_the_flank_its_men_name() -> void:
	var spec: Dictionary = _spearmen([0, 1], SPAWN, 32)
	spec["frontage"] = 8
	var units: Array = await _stage([spec])
	var u: Unit = units[0]
	await _turn_about(u)
	var across: Vector2 = u.facing.rotated(PI * 0.5)   # to the men's right
	var was: Vector2 = _extent(u, across)
	_battle.enqueue_file_double([u.uid], 1, UnitFormation.Anchor.RIGHT)
	await _walk(u, DRILL_TICKS)
	var now: Vector2 = _extent(u, across)
	assert_almost_eq(now.y, was.y, 0.3 * u.file_pitch_wu(), "the right flank stands")
	assert_lt(now.x, was.x - 6.0 * u.file_pitch_wu(), "the left flank opens out")


## A block just halted, its ranks still coming round after its heading, dresses first and does the drill
## once they are square. The order waits, and is not done the other way.
func test_a_block_still_dressing_does_the_drill_once_its_ranks_are_square() -> void:
	var u: Unit = await _askew(0.98)
	_battle.enqueue_file_double([u.uid], 1)
	assert_false(u.explicatio_drill_active(), "not yet")
	assert_eq(UnitFormation.frontage(u), 8, "and not by the other way meanwhile")
	var waited: int = 0
	while not u.explicatio_drill_active() and waited < 600:
		await get_tree().physics_frame
		waited += 1
	assert_true(u.explicatio_drill_active(), "it does the drill (after %d ticks)" % waited)
	assert_eq(UnitFormation.frontage(u), 16)
	assert_true(SquaresFirst.is_square(u))


## The order that waits lapses when the block is marched off meanwhile.
func test_the_order_lapses_when_the_block_marches_off() -> void:
	var u: Unit = await _askew(0.98)
	_battle.enqueue_file_double([u.uid], 1)
	assert_false(u._widens_when_square.is_empty(), "precondition: it waits")
	_battle.enqueue_order([u.uid], u.position + Vector2(0, 200), -1)
	await _run(300)
	assert_true(u._widens_when_square.is_empty())
	assert_eq(UnitFormation.frontage(u), 8)


## A small block standing with its ranks `lag` (rad) behind its heading, its men in their places.
func _askew(lag: float) -> Unit:
	var spec: Dictionary = _spearmen([0, 1], SPAWN, 32)
	spec["frontage"] = 8
	var units: Array = await _stage([spec])
	var u: Unit = units[0]
	u._grid_lag = lag
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	for i in range(slots.size()):
		u._sim_soldier_pos[i] = slots[i]
	return u


## A block left standing askew, with nothing to bring its ranks round, is told to dress by the order, and
## the panel says what it is doing.
func test_a_block_left_askew_dresses_and_then_does_the_drill() -> void:
	var u: Unit = await _askew(0.0)
	u._formation_angle = 0.4
	_battle.enqueue_file_double([u.uid], 1)
	assert_false(u._widens_when_square.is_empty(), "it waits")
	assert_eq(u.order_summary(), "Dressing ranks (explicatio)")
	var waited: int = 0
	while not u.explicatio_drill_active() and waited < 600:
		await get_tree().physics_frame
		waited += 1
	assert_true(u.explicatio_drill_active(), "it does the drill (after %d ticks)" % waited)


## A block that has turned about in close order opens out first, as the drill does from close order, and
## a player who has such drills refused is refused here too.
func test_a_turned_block_in_close_order_opens_out_first() -> void:
	var spec: Dictionary = _spearmen([0, 1], SPAWN, 32)
	spec["frontage"] = 8
	spec["formation"] = Unit.FORMATION_NORMAL
	var units: Array = await _stage([spec])
	var u: Unit = units[0]
	await _turn_about(u)
	assert_true(u.drill_in_close_order(1), "the drill, from close order")
	_battle.enqueue_file_double([u.uid], 1)
	assert_true(u._drill_opening, "it opens out")
	assert_eq(u.order_summary(), "Opening order (explicatio)")
	assert_true(SquaresFirst.is_square(u))
