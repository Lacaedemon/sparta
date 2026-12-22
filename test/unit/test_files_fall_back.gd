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


## A drill with a foot block of `counts[i]` men at `places[i]`, all facing south.
func _start(places: Array, counts: Array) -> Array[Unit]:
	Replay.forced_seed = SEED
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.scenario = range(places.size()).map(func(i: int) -> Dictionary:
			return {"team": 0, "type": "Infantry", "x": places[i].x, "y": places[i].y,
					"count": counts[i], "facing": [0, 1]})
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


func test_the_files_that_stay_keep_their_ground_as_the_others_fall_back_and_come_up() -> void:
	for count: int in [60, 64, 49]:
		var units: Array[Unit] = await _start([Vector2(700, 500)], [count])
		var u: Unit = units[0]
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
		var off: Vector2 = FallBackLanes.off_centre(u)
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
	await _until_done(u, 900)
	units[1].position.x += 40.0
	for i in range(60):
		units[1]._sim_soldier_pos[i].x += 40.0
	await _ticks(120)
	assert_eq(u._fronts_before.size(), 1, "with no room they stay behind")
	units[1].position.x -= 200.0
	for i in range(60):
		units[1]._sim_soldier_pos[i].x -= 200.0
	await _ticks(20)
	assert_true(u._fronts_before.is_empty(), "with room they come up")
