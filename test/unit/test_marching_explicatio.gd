extends GutTest
## A block ordered to double its files as it marches (MarchingExplicatio): the files open out from the
## guide, who marches on, the men dealt to the intervals step up them once they are open, nobody brushes
## past anybody, and the block ends in good order on twice the files.

const HALF := UnitFormation.ExplicatioDrill.HALF_FILE
const ALTERNATE := UnitFormation.ExplicatioDrill.ALTERNATE_RANK
const TOGETHER := ExplicatioOpening.Reading.TOGETHER
const FIRST := ExplicatioOpening.Reading.FILES_FIRST
const CENTRE := UnitFormation.Anchor.CENTRE
const OUTWARD := UnitFormation.ExplicatioSide.OUTWARD
const INWARD := UnitFormation.ExplicatioSide.INWARD
const LENGTHEN := UnitFormation.ExplicatioGround.LENGTHEN

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## A block of `count` men, spearmen unless `type` says otherwise, on `files` files, marching south for a second and a half.
func _marching(count: int, files: int, formation: int = Unit.FORMATION_LOOSE, way: float = 1500.0,
		type: String = "Spearmen") -> Unit:
	if is_instance_valid(_battle):
		_battle.free()
	Replay.forced_seed = 1967
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.field = Rect2(0, 0, 2400, 2600)
	_battle.terrain = []
	_battle.scenario = [{"team": 0, "type": type, "x": 1200, "y": 400, "count": count,
			"frontage": files, "formation": formation, "facing": [0, 1]}]
	add_child(_battle)
	await wait_physics_frames(8)
	var u: Unit = _battle._units.get_child(0)
	_battle.enqueue_order([u.uid], Vector2(1200, 400 + way), -1)
	await wait_physics_frames(90)
	return u


func _double(u: Unit, drill: int = HALF, opening: int = TOGETHER, held: int = CENTRE, side: int = OUTWARD,
		ground: int = LENGTHEN, close: int = CloseOrderDrill.Reading.OPEN_FIRST) -> void:
	_battle.enqueue_file_double([u.uid], 1, held, drill, side, ground, DuplicatioMarch.Reading.WALK,
			opening, close)
	await wait_physics_frames(2)


## Run `ticks`, and return the least distance there was between two of the men.
func _run(u: Unit, ticks: int) -> float:
	var least: float = INF
	for t in range(ticks):
		await get_tree().physics_frame
		if t % 15 == 0:
			for i in range(u.soldiers):
				for j in range(i):
					least = minf(least, u._sim_soldier_pos[i].distance_to(u._sim_soldier_pos[j]))
	return least


## Every man of `u` stands one interval from the man beside him and one rank behind the man ahead, on
## `files` files, the front man of the first file at the west end if the block faces south.
func _in_order(u: Unit, files: int, what: String) -> void:
	assert_eq(u._file_assignment_files, files, "%s: the files are doubled" % what)
	u.write_down_ranks()
	var at: Dictionary = {}
	for i in range(u.soldiers):
		at[Vector2i(u._sim_soldier_file[i], u._sim_soldier_rank[i])] = u._sim_soldier_pos[i]
	assert_eq(at.size(), u.soldiers, "%s: a place for each man" % what)
	var off: float = 0.0
	var right := Vector2(-u.facing.y, u.facing.x)
	for place: Vector2i in at:
		var here: Vector2 = at[place]
		var beside := place + Vector2i(1, 0)
		var ahead := place - Vector2i(0, 1)
		if at.has(beside):
			off = maxf(off, here.distance_to(at[beside] - right * u.file_pitch_wu()))
		if place.y > 0:
			assert_true(at.has(ahead), "%s: nobody stands behind a gap" % what)
			off = maxf(off, here.distance_to(at.get(ahead, here) - u.facing * u.rank_pitch_wu()))
	assert_lt(off, 3.0, "%s: every man has his place by his neighbours (%.1f wu)" % [what, off])


func test_each_reading_of_the_drill_ends_in_order_and_nobody_brushes_past() -> void:
	for case: Array in [[64, 8, HALF, TOGETHER, CENTRE, OUTWARD], [64, 8, HALF, FIRST, CENTRE, INWARD],
			[60, 7, ALTERNATE, TOGETHER, CENTRE, OUTWARD], [40, 5, HALF, TOGETHER, -1, INWARD],
			[45, 6, ALTERNATE, FIRST, 1, OUTWARD], [30, 10, HALF, TOGETHER, 1, OUTWARD]]:
		var u: Unit = await _marching(case[0], case[1])
		await _double(u, case[2], case[3], case[4], case[5])
		var least: float = await _run(u, 1600)
		assert_true(u.has_move_target, "%s: it is still marching" % [case])
		_in_order(u, case[1] * 2, str(case))
		assert_gt(least, 20.0, "%s: every man has room to pass" % [case])
		assert_true(u._widens_when_square.is_empty(), "%s: the drill is over" % [case])


func test_a_close_block_opens_out_first() -> void:
	var u: Unit = await _marching(48, 6, Unit.FORMATION_NORMAL)
	await _double(u)
	assert_eq(u._file_assignment_files, 6, "it has its old files until it is open")
	assert_eq(u.formation_mode, Unit.FORMATION_LOOSE, "it opens out")
	var least: float = await _run(u, 2100)
	assert_true(u.has_move_target, "it is still marching")
	_in_order(u, 12, "from close order")
	assert_gt(least, 15.0, "nobody is crowded")


func test_a_close_block_that_halts_as_it_opens_does_the_drill_where_it_stands() -> void:
	var u: Unit = await _marching(48, 6, Unit.FORMATION_NORMAL, 60.0)
	await _double(u)
	await _run(u, 2400)
	assert_false(u.has_move_target, "it has arrived")
	_in_order(u, 12, "after the halt")


func test_a_block_that_halts_with_its_intervals_still_shut_ends_in_order() -> void:
	for drill: int in [HALF, ALTERNATE]:
		var u: Unit = await _marching(48, 6, Unit.FORMATION_LOOSE, 80.0)
		await _double(u, drill, FIRST)
		assert_true(u._widens_when_square.has("shut"), "the men wait for room")
		await _run(u, 2000)
		assert_false(u.has_move_target, "it has arrived")
		_in_order(u, 12, "drill %d" % drill)


func test_the_drill_goes_on_when_men_fall_in_it() -> void:
	var u: Unit = await _marching(64, 8)
	await _double(u, ALTERNATE)
	await _run(u, 60)
	for i: int in [0, 9, 10, 40]:
		u._sim_soldier_hp[i] = 0.0
	SoldierMelee.reap(u, null)
	await _run(u, 1100)
	assert_eq(u.soldiers, 60, "four men fell")
	assert_eq(u._file_assignment_files, 16, "the files are doubled")
	assert_true(u._widens_when_square.is_empty(), "everybody has stepped in")


func test_a_front_is_doubled_twice_in_a_row() -> void:
	for opening: int in [TOGETHER, FIRST]:
		var u: Unit = await _marching(48, 6)
		await _double(u, HALF, opening)
		await _run(u, 30)
		await _double(u, HALF, opening)
		var least: float = await _run(u, 2300)
		assert_true(u.has_move_target, "it is still marching")
		_in_order(u, 24, "twice, opening %d" % opening)
		assert_gt(least, 20.0, "every man has room to pass")


func test_a_close_block_may_refuse_the_drill() -> void:
	var u: Unit = await _marching(48, 6, Unit.FORMATION_NORMAL)
	watch_signals(u)
	await _double(u, HALF, TOGETHER, CENTRE, OUTWARD, LENGTHEN, CloseOrderDrill.Reading.REFUSE)
	assert_signal_emitted(u, "drill_refused")
	assert_eq(UnitFormation.frontage(u), 6, "it keeps its front")
	assert_eq(u.formation_mode, Unit.FORMATION_NORMAL, "and its order")


func test_the_same_ground_is_not_doubled_on_the_march() -> void:
	var u: Unit = await _marching(48, 6)
	assert_false(MarchingExplicatio.can(u, 6, 12, UnitFormation.ExplicatioGround.SAME_GROUND))
	assert_false(MarchingExplicatio.can(u, 6, 9, LENGTHEN), "nor is a front widened by half")
	assert_true(MarchingExplicatio.can(u, 6, 12, LENGTHEN))


func test_a_block_that_opens_out_first_gives_the_drill_up_for_another_formation() -> void:
	var u: Unit = await _marching(48, 6, Unit.FORMATION_NORMAL)
	await _double(u)
	assert_string_contains(u.order_summary(), "Opening out")
	u.set_formation(Unit.FORMATION_NORMAL)
	await _run(u, 300)
	assert_true(u._widens_when_square.is_empty(), "nothing waits")
	assert_eq(UnitFormation.frontage(u), 6, "it keeps its front")


func test_the_men_who_wait_for_room_forget_it_when_the_front_is_changed() -> void:
	var u: Unit = await _marching(48, 6)
	await _double(u, HALF, FIRST)
	assert_true(u._widens_when_square.has("shut"), "the men wait for room")
	var copy: Dictionary = u.to_snapshot_dict()
	assert_eq(copy["widens_when_square"], u._widens_when_square, "a saved battle knows who waits")
	u.set_frontage(9)
	await _run(u, 60)
	assert_true(u._widens_when_square.is_empty(), "nobody waits")
	assert_eq(UnitFormation.frontage(u), 9, "it has the front it was given last")


func test_the_drill_is_undone_where_the_block_halts() -> void:
	var u: Unit = await _marching(48, 6, Unit.FORMATION_LOOSE, 500.0)
	await _double(u)
	await _run(u, 2400)
	assert_false(u.has_move_target, "it has arrived")
	assert_true(u.explicatio_undoable(), "its men know who stepped up")
	_battle.enqueue_file_double([u.uid], -1)
	await _run(u, 1200)
	_in_order(u, 6, "undone")


func test_horsemen_who_keep_no_files_do_no_such_drill() -> void:
	var u: Unit = await _marching(32, 4, Unit.FORMATION_LOOSE, 2000.0, "Cavalry")
	assert_false(MarchingExplicatio.can(u, 4, 8, LENGTHEN))
	await _double(u)
	assert_eq(UnitFormation.frontage(u), 8, "they widen as they always have")


func test_nobody_waits_once_the_men_have_been_dealt_other_files() -> void:
	var u: Unit = await _marching(48, 6)
	await _double(u, HALF, FIRST)
	u._sim_soldier_role = PackedByteArray()   # as a deal on new files leaves them
	await _run(u, 2)
	assert_true(u._widens_when_square.is_empty(), "the men keep the files they were dealt")
