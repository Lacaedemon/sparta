extends GutTest
## A block comes to a gap between friends too narrow for its front (NarrowWay): its outer files fall back
## behind the middle ones (FilesFallBack), each man by his own lane (FallBackLanes), it goes through, and
## they come up again (GapPassage). And one behind a friend on the march does not walk into its rear
## (KeepBehind).

const SEED := 2137

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## A drill with a foot block of `counts[i]` men at `places[i]`, all facing south; the first of type `first`,
## the others as `others` says.
func _start(places: Array, counts: Array, first: String = "Infantry",
		others: Dictionary = {"type": "Infantry"}) -> Array[Unit]:
	Replay.forced_seed = SEED
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.scenario = range(places.size()).map(func(i: int) -> Dictionary:
			return {"team": 0, "x": places[i].x, "y": places[i].y,
					"count": counts[i], "facing": [0, 1]}.merged({"type": first} if i == 0 else others))
	add_child(_battle)
	await _ticks(8)
	var out: Array[Unit] = []
	for child in _battle._units.get_children():
		if child is Unit:
			out.append(child)
	out.sort_custom(func(a: Unit, b: Unit) -> bool: return a.uid < b.uid)
	return out


func _ticks(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame


## A 60-man block, 11 files wide, and two friends ahead of it with a gap of 7 files' width between them.
func _at_a_gap() -> Array[Unit]:
	return await _start([Vector2(700, 200), Vector2(544, 520), Vector2(856, 520)], [60, 60, 60])


func _furthest_off(u: Unit) -> float:
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	return range(u.soldiers).map(func(i: int) -> float:
			return u._sim_soldier_pos[i].distance_to(slots[i])).max()


## The least distance between the bodies of any two men of `units`.
func _nearest(units: Array[Unit]) -> float:
	var men := PackedVector2Array()
	for u in units:
		men.append_array(u._sim_soldier_pos)
	var out: float = INF
	for i in range(men.size()):
		for j in range(i):
			out = minf(out, men[i].distance_squared_to(men[j]))
	return sqrt(out)


## Run until the files of `u` stand on their new front, or `ticks` have passed.
func _until_done(u: Unit, ticks: int) -> int:
	for t in range(ticks):
		await get_tree().physics_frame
		if not FallBackLanes.under_way(u):
			return t
	return ticks


func test_a_block_goes_through_a_gap_narrower_than_its_front_and_forms_up_again() -> void:
	const TICKS := 2400
	const MARK := Vector2(700, 900)
	var units: Array[Unit] = await _at_a_gap()
	var u: Unit = units[0]
	var files: int = u.formation_files(u.soldiers)
	var file_of: PackedInt32Array = u._sim_soldier_file.duplicate()
	var stood := units.slice(1).map(func(f: Unit) -> Vector2: return f.position)
	_battle.enqueue_order([u.uid], MARK, -1)
	var least: int = files
	var aside: float = 0.0
	var nearest: float = INF
	var took: int = TICKS
	for t in range(TICKS):
		await get_tree().physics_frame
		least = mini(least, u.formation_files(u.soldiers))
		aside = maxf(aside, absf(u.position.x - MARK.x))
		if t % 10 == 0:
			nearest = minf(nearest, _nearest(units))
		if u.current_order == null and not u.has_move_target and u._fronts_before.is_empty() \
				and not FallBackLanes.under_way(u) and t > 10:
			took = t
			break
	gut.p("gap: took %d, least front %d, aside %.1f, nearest %.2f, at %s" % [took, least, aside, nearest, u.position])
	assert_lt(took, TICKS, "its order ended and its files came up")
	assert_eq(least, FilesFallBack.middle(files), "it went through on half its front")
	assert_lt(aside, 60.0, "straight through the gap, not round the friends")
	assert_gt(nearest, 2.0 * u.soldier_body_radius() - 0.1, "no two bodies ever overlapped")
	assert_eq(u.formation_files(u.soldiers), files, "on its own front again")
	assert_lt(u.position.distance_to(MARK), 2.0 * u.soldier_body_radius(), "at its mark")
	assert_lt(_furthest_off(u), u.file_pitch_wu(), "its men on their places")
	var same: int = range(60).filter(func(i: int) -> bool: return u._sim_soldier_file[i] == file_of[i]).size()
	assert_gt(same, 50, "the men in the files they marched off in, but for a few who changed places as they met")
	for i in range(stood.size()):
		assert_lt(units[i + 1].position.distance_to(stood[i]), 1.0, "the friends kept their ground")


## The files come up while the men behind are still in the gap, so some have friends ahead of their own files.
## Spearmen stand shoulder to shoulder: no man slips through between them.
func test_no_man_steps_out_short_of_the_friends_and_is_left_behind_them() -> void:
	const TICKS := 2400
	const MARK := Vector2(960, 1120)
	var units: Array[Unit] = await _start([Vector2(960, 640), Vector2(750, 860), Vector2(1170, 860)], [72, 90, 90],
			"Infantry", {"type": "Spearmen", "frontage": 30})
	var u: Unit = units[0]
	u.relational_keeping = false   # a test of the slot grid
	_battle.enqueue_order([u.uid], MARK, -1)
	var least: int = u.formation_files(u.soldiers)
	var beside: bool = false   # its files came up with friends still beside the men behind
	for t in range(TICKS):
		await get_tree().physics_frame
		least = mini(least, u.formation_files(u.soldiers))
		beside = beside or u._coming_up_from > 0 and Array(u._sim_soldier_pos).any(
				func(p: Vector2) -> bool: return p.y < units[1].position.y)
		if u.current_order == null and t > 10 and not FallBackLanes.under_way(u):
			break
	gut.p("least front %d, beside %s, furthest off %.1f, at %s" % [least, beside, _furthest_off(u), u.position])
	assert_eq(least, 6, "precondition: it went through on half its front")
	assert_true(beside, "precondition: its files came up while men were still in the gap")
	assert_lt(_furthest_off(u), u.file_pitch_wu(), "every man is on his place, none held up at the friends")


## Archers close behind their line have to turn along it to make for the gap, and turn again to go in.
func test_archers_close_behind_their_line_turn_and_go_out_through_the_gap() -> void:
	const TICKS := 4800
	const MARK := Vector2(709, 661)
	var units: Array[Unit] = await _start([Vector2(700, 320), Vector2(340, 500), Vector2(760, 500), Vector2(1180, 500)],
			[45, 120, 120, 120], "Archers")
	var u: Unit = units[0]
	u.relational_keeping = false   # a test of the slot grid
	_battle.enqueue_order([u.uid], MARK, -1)
	var least: int = u.formation_files(u.soldiers)
	var turned: float = 0.0   # while its files changed places
	var furthest: float = 0.0   # its front rank, out past the line
	var took: int = TICKS
	for t in range(TICKS):
		var faced: Vector2 = u.facing
		var changing: bool = FallBackLanes.under_way(u)
		await get_tree().physics_frame
		least = mini(least, u.formation_files(u.soldiers))
		furthest = maxf(furthest, u.position.y + NarrowWay.extents(u, 0).y)
		if changing and FallBackLanes.under_way(u):
			turned = maxf(turned, absf(faced.angle_to(u.facing)))
		if u.current_order == null and not u.has_move_target and t > 10:
			took = t
			break
	gut.p("behind the line: took %d, least front %d, turned %.4f, furthest %.0f, at %s" % [took, least, turned, furthest, u.position])
	assert_lt(took, TICKS, "their march ended")
	assert_eq(least, 5, "they went on half their front")
	assert_almost_eq(turned, 0.0, 0.0001, "they did not turn while their files changed places")
	assert_lt(furthest, MARK.y + 5.5 * u.file_pitch_wu(), "their files came up as they left the gap, not once all were out")
	assert_lt(u.position.distance_to(MARK), 4.0 * u.soldier_body_radius(), "they are out in front, at their mark")


func test_the_files_that_stay_keep_their_ground_as_the_others_fall_back_and_come_up() -> void:
	for count: int in [60, 64, 49]:
		var units: Array[Unit] = await _start([Vector2(700, 500)], [count])
		var u: Unit = units[0]
		u.relational_keeping = false   # a test of the slot grid
		var files: int = u.formation_files(count)
		u._ensure_file_assignment(count, files)
		var file_of := u._sim_soldier_file.duplicate()
		var ranks: PackedInt32Array = u.soldier_ranks(count)
		var places: PackedVector2Array = u.soldier_world_slots(count, false)
		var override: int = u.frontage_override
		FilesFallBack.fall_back(u)
		var on: int = u.formation_files(count)
		assert_eq(on, FilesFallBack.middle(files), "%d men: half the front" % count)
		var narrow: PackedVector2Array = u.soldier_world_slots(count, false)
		for i in range(count):
			if u._sim_soldier_fell_back[i] == 0 and narrow[i].distance_to(places[i]) > 0.01:
				fail_test("%d men: man %d, whose file stays, was moved %s" % [count, i, narrow[i] - places[i]])
				break
		var off: Vector2 = ComingOut.off_centre(u)
		var narrow_at: Vector2 = u.position
		assert_lt(await _until_done(u, 900), 900, "%d men: they fell back" % count)
		FilesFallBack.come_up(u)
		assert_almost_eq((u.position + off).x, narrow_at.x, 1.0, "%d men: the centre lies where it was read to" % count)
		assert_almost_eq((u.position + off).y, narrow_at.y, 1.0, "%d men: along the march too" % count)
		assert_lt(await _until_done(u, 900), 900, "%d men: they came up" % count)
		GapPassage.done(u)
		assert_eq(u._sim_soldier_file, file_of, "%d men: each in his own file" % count)
		assert_eq(u.soldier_ranks(count), ranks, "%d men: and rank" % count)
		assert_eq(u.frontage_override, override, "%d men: the front it was ordered" % count)
		assert_true(u._sim_soldier_fell_back.is_empty(), "%d men: and no mark is left" % count)
		_battle.free()


func test_files_fall_back_twice_for_a_gap_narrower_still() -> void:
	var units: Array[Unit] = await _start([Vector2(700, 500)], [64])
	var u: Unit = units[0]
	u._ensure_file_assignment(64, u.formation_files(64))
	var file_of := u._sim_soldier_file.duplicate()
	var fronts := PackedInt32Array([u.formation_files(64)])
	for _i in range(2):
		FilesFallBack.fall_back(u)
		fronts.append(u.formation_files(64))
		await _until_done(u, 900)
	assert_eq(fronts[2], FilesFallBack.middle(FilesFallBack.middle(fronts[0])), "a quarter of its front")
	assert_eq(u._fronts_before, fronts.slice(0, 2), "it knows the fronts to come up to")
	for i in [1, 0]:
		FilesFallBack.come_up(u)
		assert_eq(u.formation_files(64), fronts[i], "it comes up by the same steps")
		await _until_done(u, 900)
	assert_eq(u._sim_soldier_file, file_of, "each in his own file")


func test_a_file_comes_up_whole_after_losing_a_man_behind() -> void:
	var units: Array[Unit] = await _start([Vector2(700, 500)], [60])
	var u: Unit = units[0]
	var files: int = u.formation_files(60)
	FilesFallBack.fall_back(u)
	await _until_done(u, 900)
	var fell: int = Array(u._sim_soldier_fell_back).find(1)
	var stayed: int = Array(u._sim_soldier_fell_back).find(0)
	for i in [maxi(fell, stayed), mini(fell, stayed)]:
		u._sim_soldier_hp[i] = 0.0
		SoldierMelee.reap(u, null)
	await _ticks(2)
	assert_eq(u.soldiers, 58, "precondition: two men fell")
	assert_true(u._sim_soldier_fell_back.is_empty() or u._sim_soldier_fell_back.size() == 58, "the marks go with the men")
	for _t in range(1200):
		await get_tree().physics_frame
		if u._fronts_before.is_empty() and not FallBackLanes.under_way(u):
			break
	await _ticks(300)
	assert_gte(u.formation_files(58), files - 1, "its own front, but for the men it lost")
	assert_lt(_furthest_off(u), u.file_pitch_wu(), "and every man on his place")


func test_an_order_for_its_front_overtakes_the_drill() -> void:
	var units: Array[Unit] = await _start([Vector2(700, 500)], [60])
	var u: Unit = units[0]
	FilesFallBack.fall_back(u)
	await _ticks(20)
	u.set_frontage(15)
	assert_true(u._fronts_before.is_empty() and u._sim_soldier_fell_back.is_empty(), "no files are to come up")
	await _ticks(900)
	assert_eq(u.formation_files(60), 15, "it stands on the front it was given")
	assert_lt(_furthest_off(u), u.file_pitch_wu(), "its men on their places")


func test_a_block_goes_on_the_same_from_a_snapshot_taken_in_the_gap() -> void:
	const TICKS := 300
	var units: Array[Unit] = await _at_a_gap()
	var uid: int = units[0].uid
	_battle.enqueue_order([uid], Vector2(700, 900), -1)
	for _t in range(1200):
		await get_tree().physics_frame
		if FallBackLanes.under_way(units[0]):
			break
	await _ticks(30)
	assert_true(FallBackLanes.under_way(units[0]), "precondition: its files are falling back")
	var saved: Dictionary = _battle.capture_snapshot()
	var runs: Array[PackedVector2Array] = []
	for _run in range(2):
		await _ticks(TICKS)
		var u: Unit = _battle._units.get_children().filter(func(c: Node) -> bool:
				return c is Unit and c.uid == uid)[0]
		runs.append(u._sim_soldier_pos.duplicate())
		_battle.restore_snapshot(saved)
	assert_eq(runs[1], runs[0], "every man where he was the first time")


## Friends stand so close on either hand of where it halts that its files have no room to come up.
func test_files_stay_back_until_there_is_room_beside_them() -> void:
	var units: Array[Unit] = await _start([Vector2(700, 500), Vector2(530, 500)], [60, 60])
	var u: Unit = units[0]
	FilesFallBack.fall_back(u)
	await _until_done(u, 2400)
	units[1].position.x += 20.0   # beside the middle files, clear of their men
	for i in range(60):
		units[1]._sim_soldier_pos[i].x += 20.0
	await _ticks(120)
	assert_eq(u._fronts_before.size(), 1, "with no room they stay behind")
	units[1].position.x -= 180.0
	for i in range(60):
		units[1]._sim_soldier_pos[i].x -= 180.0
	await _ticks(20)
	assert_true(u._fronts_before.is_empty(), "with room they come up")


func test_which_blocks_can_do_it_and_how_narrow_they_go() -> void:
	var units: Array[Unit] = await _start([Vector2(700, 500)], [64])
	var u: Unit = units[0]
	var files: int = u.formation_files(64)
	assert_eq(u.least_gap_files, Unit.LEAST_GAP_FILES, "the default")
	assert_eq(NarrowWay.fronts(u)[0], files, "its own front first")
	assert_gte(NarrowWay.fronts(u)[-1], u.least_gap_files, "no narrower than the least")
	u.least_gap_files = files
	assert_eq(NarrowWay.fronts(u), PackedInt32Array([files]), "none, where the least is its own front")
	u.least_gap_files = Unit.LEAST_GAP_FILES
	assert_true(FilesFallBack.can(u), "a drilled block in line can")
	u.march_front = Vector2.DOWN
	assert_false(FilesFallBack.can(u), "not one told to hold its front on the march")


## Of two ways, the shorter on the narrower front is worth it only where it saves more ground than the
## drill costs: Unit.gap_drill_price times what the block's half-depth grows by.
func test_the_drill_is_weighed_against_the_way_round() -> void:
	var units: Array[Unit] = await _start([Vector2(700, 500)], [64])
	var u: Unit = units[0]
	var fronts: PackedInt32Array = NarrowWay.fronts(u).slice(0, 2)
	var deeper: float = NarrowWay.extents(u, fronts[1]).y - NarrowWay.extents(u, fronts[0]).y
	assert_gt(deeper, 0.0, "precondition: the narrower front is deeper")
	assert_eq(u.gap_drill_price, Unit.GAP_DRILL_PRICE, "the default")
	for price: float in [Unit.GAP_DRILL_PRICE, 2.0 * Unit.GAP_DRILL_PRICE]:
		u.gap_drill_price = price
		var costs: float = price * deeper
		for saves: float in [costs - 1.0, costs + 1.0]:
			var found: Dictionary = NarrowWay.best(u, fronts, func(n: int) -> Dictionary:
					return {"points": PackedVector2Array([u.position + Vector2(0, 1000.0 - (saves if n == fronts[1] else 0.0))])})
			assert_eq(found["files"], fronts[1] if saves > costs else 0, "saving %.0f for %.0f" % [saves, costs])
	var none: Dictionary = NarrowWay.best(u, fronts, func(_n: int) -> Dictionary: return {"points": PackedVector2Array()})
	assert_eq(none["files"], 0, "with no way on any front it keeps its own")


func test_a_block_keeps_a_rank_behind_a_friend_marching_ahead() -> void:
	var units: Array[Unit] = await _start([Vector2(700, 320), Vector2(700, 500)], [60, 60])
	_battle.enqueue_order([units[1].uid], Vector2(700, 1100), -1)
	_battle.enqueue_order([units[0].uid], Vector2(700, 960), -1, _battle.OrderMode.NORMAL,
			_battle.GroupAttackMode.FOCUSED, Unit.GAIT_JOG)
	var nearest: float = INF
	for t in range(1500):
		await get_tree().physics_frame
		if t % 10 == 0:
			var back: float = Array(units[1]._sim_soldier_pos).map(func(p: Vector2) -> float: return p.y).min()
			var front: float = Array(units[0]._sim_soldier_pos).map(func(p: Vector2) -> float: return p.y).max()
			nearest = minf(nearest, back - front)
	gut.p("behind a friend: nearest %.1f" % nearest)
	assert_gt(nearest, 2.0 * units[0].soldier_body_radius(), "its front rank never came up against their rear")


func test_the_room_behind_a_friend_ahead_is_read_along_the_march() -> void:
	var units: Array[Unit] = await _start([Vector2(700, 300), Vector2(700, 600)], [60, 60])
	var u: Unit = units[0]
	var f: Unit = units[1]
	f._march_box = f._ground_box
	var half: Vector2 = u._formation_local_half_extents()
	var back: float = Array(f._sim_soldier_pos).map(func(p: Vector2) -> float: return p.y).min()
	assert_almost_eq(KeepBehind.room_behind(u, f, Vector2.DOWN, half, f._march_box),
			back - (u.position.y + half.y) - u.rank_pitch_wu(), 0.5, "to a rank's distance behind them")
	assert_eq(KeepBehind.room_behind(u, f, Vector2.UP, half, f._march_box), INF, "none of them is ahead that way")
	assert_eq(KeepBehind.room_behind(u, f, Vector2.RIGHT, half, f._march_box), INF, "nor on the ground beside")


## A 60-man block whose files have fallen back, alone on the field, held as it is until the caller lets go.
func _narrowed() -> Unit:
	var units: Array[Unit] = await _start([Vector2(700, 500)], [60])
	FilesFallBack.fall_back(units[0])
	return units[0]


## Rock beside `u`, its near side a world unit or two inside the ground its files come up on, `aside` files
## off its middle.
func _rock_beside(u: Unit, aside: float) -> void:
	var wide: int = u._fronts_before[-1]
	var reach: float = NarrowWay.extents(u, wide).x + u.soldier_body_radius() \
			+ aside * u.file_pitch_wu()
	var right: Vector2 = Vector2.RIGHT.rotated(u.soldier_block_world_angle())
	var near: float = u.position.x + right.x * (reach - 2.0)
	PathField.active.block_rect(Rect2(near if right.x > 0.0 else near - 40.0, u.position.y - 200.0, 40.0, 400.0))


func test_files_stay_back_beside_rock_on_the_flank_where_more_come_up() -> void:
	var u: Unit = await _narrowed()
	var aside: float = FilesFallBack.aside(u._fronts_before[-1], u.formation_files(60))
	assert_gt(aside, 0.0, "precondition: uneven flanks")
	_rock_beside(u, aside)
	await _until_done(u, 900)
	await _ticks(60)
	assert_eq(u._fronts_before.size(), 1, "rock stands where the outermost file would come up")


func test_files_come_up_on_a_march_with_no_friends_about() -> void:
	var u: Unit = await _narrowed()
	_battle.enqueue_order([u.uid], Vector2(700, 1200), -1)
	for _t in range(900):
		await get_tree().physics_frame
		if u._fronts_before.is_empty():
			break
	assert_true(u._fronts_before.is_empty(), "they came up")
	assert_true(u.has_move_target, "on the march, not only once it halted")


func test_a_block_that_starts_near_the_gap_does_not_go_in_before_its_files_are_back() -> void:
	var units: Array[Unit] = await _start([Vector2(700, 390), Vector2(544, 520), Vector2(856, 520)], [60, 60, 60])
	var u: Unit = units[0]
	var theirs: float = Array(units[1]._sim_soldier_pos).map(func(p: Vector2) -> float: return p.y).min()
	_battle.enqueue_order([u.uid], Vector2(700, 900), -1)
	var fell: bool = false
	var furthest: float = -INF
	var nearest: float = INF
	for _t in range(1500):
		await get_tree().physics_frame
		if u._coming_up_from == 0 and FallBackLanes.under_way(u):
			fell = true
			furthest = maxf(furthest, u.position.y + NarrowWay.extents(u, 0).y)
			nearest = minf(nearest, _nearest(units))
		elif fell:
			break
	gut.p("near the gap: front rank %.1f, theirs %.1f, nearest %.2f" % [furthest, theirs, nearest])
	assert_true(fell, "precondition: its files fell back")
	assert_lt(furthest, theirs, "its front rank waits short of the friends' line")
	assert_gt(nearest, 2.0 * u.soldier_body_radius() - 0.1, "no two bodies overlapped")


## A man wide of the front would be caught behind the friends' corner. One behind it would not, whatever
## bars him from his place.
func test_a_block_waits_at_a_gap_for_the_men_out_to_its_side_alone() -> void:
	var u: Unit = await _narrowed()
	assert_false(FilesLostPlaces.in_column(u), "its outer files have yet to fall back")
	u._sim_soldier_pos.fill(u.position)
	assert_true(FilesLostPlaces.in_column(u), "every man behind its front")
	var aside := Vector2(NarrowWay.extents(u, 0).x + 2.0 * u.file_pitch_wu(), 0.0)
	var man: Vector2 = u._sim_soldier_pos[0]
	u._sim_soldier_pos[0] = u.position + Vector2(0.0, 6.0 * u.rank_pitch_wu()).rotated(u.soldier_block_world_angle())
	assert_true(FilesLostPlaces.in_column(u), "one far behind it is no matter")
	for side in [-1.0, 1.0]:
		u._sim_soldier_pos[0] = u.position + (side * aside).rotated(u.soldier_block_world_angle())
		assert_false(FilesLostPlaces.in_column(u), "one out on a flank is")
	u._sim_soldier_pos[0] = man


func test_a_block_that_turns_about_stays_narrow_till_there_is_room_and_forms_afresh() -> void:
	var u: Unit = await _narrowed()
	var files: int = u._fronts_before[0]
	var on: int = u.formation_files(60)
	var open: PathField = PathField.active
	PathField.active = PathField.new(open.field_bounds())   # the same field, to put the rock on
	for rect in open.block_rects():
		PathField.active.block_rect(rect)
	_rock_beside(u, 0.0)   # it forms afresh about its own middle
	await _until_done(u, 900)
	u._formation_angle = PI
	u.reform_ranks()
	await _ticks(60)
	assert_eq(u.formation_files(60), on, "it does not widen onto the rock beside it")
	assert_gte(Array(u.soldier_ranks(60)).min(), 0, "no man ahead of the front rank")
	PathField.active = open
	await _ticks(1500)
	assert_true(u._fronts_before.is_empty(), "with room it forms on its own front")
	assert_eq(u.formation_files(60), files, "the one it had")
	assert_gte(Array(u.soldier_ranks(60)).min(), 0, "no man ahead of the front rank then either")
	assert_lt(_furthest_off(u), u.file_pitch_wu(), "its men on their places")


func test_the_drill_ends_where_none_of_the_middle_files_is_left() -> void:
	var u: Unit = await _narrowed()
	u._sim_soldier_fell_back.fill(1)
	FilesFallBack.come_up(u)
	assert_true(u._fronts_before.is_empty() and u._sim_soldier_fell_back.is_empty(), "nobody to come up beside")
	assert_eq(u._coming_up_from, 0, "and none under way")


func test_coming_up_gives_no_march_end_to_a_block_that_made_no_march() -> void:
	var u: Unit = await _narrowed()
	assert_false(u.march_ended_at.is_finite(), "precondition: it has not marched")
	FilesFallBack.come_up(u)
	assert_false(u.march_ended_at.is_finite(), "nor has it since")


func test_files_do_not_come_up_while_the_block_turns_in_place() -> void:
	var u: Unit = await _narrowed()
	u.clear_couple_transit()
	u._engage_turn_target = Vector2.LEFT
	GapPassage.tend_clear(u)
	assert_eq(u._fronts_before.size(), 1, "one evolution at a time")
	u._engage_turn_target = Vector2.ZERO
	GapPassage.tend_clear(u)
	assert_true(u._fronts_before.is_empty(), "then they come up")


func test_an_order_to_narrow_never_widens_a_block_in_a_gap() -> void:
	var u: Unit = await _narrowed()
	var on: int = u.formation_files(60)
	_battle.enqueue_frontage([u.uid], -1)
	assert_eq(UnitFormation.frontage(u), on - 1, "one file fewer than it stands on, as the player sees it")
	assert_true(u._fronts_before.is_empty(), "and that is its front from now on")


func test_files_do_not_come_up_at_a_run() -> void:
	var u: Unit = await _narrowed()
	u.clear_couple_transit()
	for pace: float in [u.jog_speed, u.walk_speed]:
		u._current_speed = pace
		GapPassage.tend_clear(u)
		assert_eq(u._fronts_before.is_empty(), pace == u.walk_speed, "at %.0f" % pace)


func test_files_stay_back_for_a_gap_in_the_rock_round_the_next_corner() -> void:
	var u: Unit = await _narrowed()
	var on: int = u.formation_files(60)
	PathField.active.block_rect(Rect2(300, 700, 475, 160))
	PathField.active.block_rect(Rect2(925, 700, 475, 160))
	_battle.enqueue_order([u.uid], Vector2(850, 1200), -1)
	var widest: int = 0
	for _t in range(2400):
		await get_tree().physics_frame
		if u.position.y > 700.0 and u.position.y < 860.0:
			widest = maxi(widest, u.formation_files(60))
		if u.position.y > 860.0 and u._fronts_before.is_empty():
			break
	assert_eq(widest, on, "it went through the gap in the rock on its narrow front")
	assert_true(u._fronts_before.is_empty(), "and its files came up beyond")
