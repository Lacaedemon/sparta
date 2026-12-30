extends "res://test/helpers/river_case.gd"
## Rivers on a map: the channel's cross-section (River), the map block (RiverMap, BattleMap),
## where deep water stops men (RiverCrossing), and how a block goes over (FordPassage).

const ManSightRef = preload("res://scripts/ManSight.gd")
const WU: float = preload("res://scripts/WorldScale.gd").WU_PER_M

# 12 m across, flowing along x: 1.5 m of bank, 4 m of shelf and 1 m of flat bed.
var _entry: Dictionary = {"rect": [0, 400, 1000, 240], "flow": "x", "depth_m": 1.8,
		"bank_rise_m": 0.5, "bank_run_m": 1.5, "shelf_m": 4.0,
		"fords": [{"from": 600, "to": 800, "depth_m": 0.8}]}


func _river(changes: Dictionary = {}) -> River:
	return RiverMap.parse([_entry.merged(changes, true)])["rivers"][0]


func _lay(river: River, limit: String = "") -> void:
	var field := Rect2(0, 0, 1000, 1000)
	var rivers: Array[River] = [river]
	PathField.active = PathField.new(field)
	RiverCrossing.lay(rivers, [], field, limit)


func test_cross_section_from_bank_to_bank() -> void:
	var r: River = _river()
	assert_eq(r.depth_at(Vector2(100, 399)), 0.0, "outside")
	assert_eq(r.depth_at(Vector2(100, 420)), 0.0, "on the dry bank")
	assert_almost_eq(r.depth_at(Vector2(100, 470)), 0.9 * WU, 0.001, "half way down the shelf")
	assert_almost_eq(r.depth_at(Vector2(100, 520)), 1.8 * WU, 0.001, "on the bed")
	assert_almost_eq(r.depth_at(Vector2(100, 570)), 0.9 * WU, 0.001, "and out the same way")
	assert_almost_eq(r.depth_at(Vector2(700, 520)), 0.8 * WU, 0.001, "the ford is shallower")
	r = _river({"rect": [400, 0, 240, 1000], "flow": "y"})
	assert_almost_eq(r.depth_at(Vector2(520, 100)), 1.8 * WU, 0.001, "on the bed of one that flows down the page")
	assert_almost_eq(r.depth_at(Vector2(520, 700)), 0.8 * WU, 0.001, "at the ford")


func test_deep_water_is_closed_except_at_the_ford() -> void:
	var deep: Array[Rect2] = _river().too_deep(1.2 * WU)
	assert_eq(deep.size(), 2, "either side of the ford")
	for spot in [Vector2(100, 520), Vector2(900, 520)]:
		assert_true(deep.any(func(d: Rect2) -> bool: return d.has_point(spot)), "%s is closed" % spot)
	assert_false(deep.any(func(d: Rect2) -> bool: return d.has_point(Vector2(700, 520))), "the ford is open")
	assert_almost_eq(_river().depth_at(Vector2(100, deep[0].position.y)), 1.2 * WU, 0.001, "closed from the limit's own depth")


func test_a_map_block_carries_its_rivers_and_refuses_malformed_ones() -> void:
	var parsed: Dictionary = BattleMap.parse({"rivers": [_entry], "wading_limit": "heads_clear"})
	assert_eq(parsed["wading_limit"], "heads_clear", "the named limit")
	assert_eq_deep(RiverMap.serialize(parsed["rivers"]), [_entry])
	assert_false(BattleMap.parse({}).has("rivers"), "no key, no rivers")
	assert_true(BattleMap.parse({"rivers": 3}).has("error"), "not a list")
	assert_true(BattleMap.parse({"wading_limit": "nose_deep"}).has("error"), "no such limit")
	for bad in [{"rect": [0, 0, 5]}, {"rect": [0, 0, 100, 0]}, {"flow": "z"}, {"depth_m": -1}, {"shelf_m": "wide"},
			{"fords": 2}, {"fords": [{"from": 9, "to": 5, "depth_m": 1}]}, {"fords": [{"from": 1, "to": 5}]},
			{"bank_rise_m": 1.5}, {"depth_m": 3.0}, {"rect": [0, 400, 1000, 200]}]:
		assert_true(RiverMap.parse([_entry.merged(bad, true)]).has("error"), "%s is refused" % bad)


func test_deep_water_stops_men_but_not_sight_or_blows_nor_a_horse_so_soon() -> void:
	_lay(_river())
	assert_true(PathField.active.is_blocked(Vector2(100, 520)), "a man cannot stand there")
	assert_eq(PathField.active.solid_rects.size(), 0, "it is not rock")
	assert_eq(GrownRock.bare_rock().size(), 0, "a blow passes over it")
	assert_eq((ManSightRef.compile([], null)["blocks"] as Array).size(), 0, "and so does his sight")
	_lay(_river({"depth_m": 1.4}))
	assert_true(PathField.active.is_blocked(Vector2(100, 520)), "1.4 m stops a man on foot")
	assert_not_null(PathField.active_mounted, "horsemen have their own field")
	assert_false(PathField.active_mounted.is_blocked(Vector2(100, 520)), "and it is open to them")
	_lay(_river({"depth_m": 1.4}), "heads_clear")
	assert_false(PathField.active.is_blocked(Vector2(100, 520)), "open to men willing to go in to the neck")
	_lay(_river({"depth_m": 1.0}))
	assert_null(PathField.active_mounted, "one field serves both where nothing stops either")


func test_a_replay_lays_the_same_river() -> void:
	var saved: Dictionary = Replay.map
	var battle = load("res://scenes/Battle.tscn").instantiate()
	battle.drill_mode = true
	battle.rivers.assign([_river()])
	battle.wading_limit = "heads_clear"
	add_child(battle)
	Replay.map = JSON.parse_string(JSON.stringify(Replay.map))
	battle.free()
	Replay.mode = Replay.Mode.PLAYBACK
	battle = load("res://scenes/Battle.tscn").instantiate()
	add_child(battle)
	assert_eq([battle.wading_limit, battle.rivers.size(), PathField.active.closed_water.size()], ["heads_clear", 1, 2],
			"the limit is played back, and the river, closed to men either side of the ford")
	assert_eq(battle.rivers[0].depth_at(Vector2(700, 470)), _river().depth_at(Vector2(700, 470)), "with the same water")
	battle.free()
	Replay.reset()
	Replay.map = saved


func test_the_picture_pales_at_the_ford_and_the_wading_table_is_checked() -> void:
	var img: Image = RiverArt.image(_river(), 7)
	var at: Array = [700, 100].map(func(x: int) -> float: return img.get_pixelv(Vector2(x, 120) * TerrainArt.RESOLUTION_SCALE).v)
	assert_gt(at[0], at[1], "shallow water is paler than deep")
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(WadingTable.TABLE_PATH))
	assert_false(WadingTable.parse_table(raw).has("error"), "the shipped table parses")
	raw["default_limit"] = "nose_deep"
	assert_true(WadingTable.parse_table(raw).has("error"), "a default nobody named")
	raw["limits"]["breast_deep"].erase("foot_m")
	assert_true(WadingTable.parse_table(raw).has("error"), "a limit with no depth on foot")


func test_a_block_wider_than_the_ford_goes_over_by_it() -> void:
	# 60 men, 11 files wide, need 9.5 m; the ford is 6 m wide. They go though turned about, or far from any foe.
	for stands: Array in [[1, false], [-1, false], [1, true]]:
		var u: Unit = (await _start(FORD, [_foot(60, Vector2(480, 160)).merged({"facing": [0, stands[0]]}, true)]))[0]
		var files: int = u.formation_files(u.soldiers)
		if stands[1]:
			TierTransition.demote(u)
		assert_true(await _goes_over(u, Vector2(520, 720)), "it gets there, and none goes through the deep")
		assert_eq(_over(u), 60, "every man of it")
		assert_lt(_fewest_files, files, "its outer files fell back to pass")
		await after_each()


## Send a block over the river at a foe, by order or, `on_the_march`, once it is on its way elsewhere.
func _go_at_a_foe(on_the_march: bool) -> void:
	var units: Array[Unit] = await _start(FORD, [_foot(40, Vector2(480, 200)), _foot(40, Vector2(480, 640), 1)])
	units[1].order_mode = Unit.ORDER_HOLD
	_battle.enqueue_order([units[0].uid], units[1].position, -1 if on_the_march else units[1].uid)
	var in_the_deep: int = 0
	for t in range(6000):
		await get_tree().physics_frame
		if on_the_march and t == 200:
			units[0].target_enemy = units[1]
		in_the_deep = maxi(in_the_deep, _drowning(units[0]) if t % 20 == 0 else 0)
		if _over(units[0]) >= 30:
			break
	assert_gte(_over(units[0]), 30, "its men are over")
	assert_eq(in_the_deep, 0, "and none went through the deep")


func test_a_block_goes_at_a_foe_by_the_ford() -> void:
	await _go_at_a_foe(false)
	await after_each()
	await _go_at_a_foe(true)


func test_a_block_breaks_off_with_the_deep_behind_it_and_goes_by_the_ford() -> void:
	for go: Array in [[77, false], [1, true]]:   # by the last it comes to its last turn already on its narrower front
		var rolls: int = go[0]
		var units: Array[Unit] = await _start(FORD, [_foot(60, Vector2(420, 490)), _foot(40, Vector2(420, 650), 1)],
				1.9, [], rolls)
		units[0].relational_keeping = go[1]
		_battle.enqueue_order([units[1].uid], units[0].position, units[0].uid)
		while not units[0]._in_enemy_contact:
			await get_tree().physics_frame
		_battle.enqueue_order([units[0].uid], Vector2(620, 100), -1)
		var fought: bool = false
		for t in range(15000):
			await get_tree().physics_frame
			fought = fought or units[0].state == Unit.State.FIGHTING and units[0].has_move_target
			if fought and units[1].target_enemy != null:
				_battle.enqueue_order([units[1].uid], Vector2(420, 850), -1)
			if t > 120 and units[0].orders.is_empty():
				break
		assert_true(fought, "it turns to fight at the water's edge")
		assert_lt(await _off(units[0], Vector2(620, 100)), 10.0, "%d: and then goes over" % rolls)
		await after_each()


func test_a_march_by_the_flank_clear_of_the_water_keeps_its_column() -> void:
	var u: Unit = (await _start([{"from": 560, "to": 620, "depth_m": 0.7}],
			[_foot(60, Vector2(300, 120)).merged({"facing": [0, -1]}, true), _foot(40, Vector2(900, 700))]))[0]
	_battle.enqueue_order([u.uid], Vector2(560, 100), -1)
	for _i in range(400):
		await get_tree().physics_frame
	assert_almost_eq(absf(cos(u._formation_angle)), 0.0, 0.01, "though a friend stands over the river")


func test_a_block_whose_men_turned_to_a_foe_forms_for_the_ford_where_it_stands() -> void:
	var units: Array[Unit] = await _start(FORD, [_foot(48, Vector2(620, 180)).merged({"frontage": 3}, true)])
	var u: Unit = units[0]
	u.move_target = Vector2(620, 800)
	u.has_move_target = true
	for turn: float in [105.0, -75.0, 150.0]:
		u._formation_angle = deg_to_rad(turn)
		u._sim_soldier_pos = u.soldier_world_slots(u.soldiers)
		FordPassage.make_ready(u)
		assert_eq(u._formation_angle, 0.0, "it is square to its front")
		var places: PackedVector2Array = u.soldier_world_slots(u.soldiers)
		var farthest: float = 0.0
		for i in range(u.soldiers):
			farthest = maxf(farthest, places[i].distance_to(u._sim_soldier_pos[i]))
		assert_lt(farthest, 1.1 * u._formation_local_half_extents().y,
				"turned by %d degrees, no man has much farther to go than half the length of the block" % turn)


func test_a_block_under_way_halts_at_the_water_where_no_ford_is_left() -> void:
	var u: Unit = (await _start(FORD, [_foot(60, Vector2(480, 160))]))[0]
	_battle.enqueue_order([u.uid], Vector2(520, 720), -1)
	while not u.has_move_target:
		await get_tree().physics_frame
	var ford: Dictionary = PathField.active.crossings.pop_back()   # it turns out too deep
	PathField.active.block_rect(ford["ford"], false)
	for _i in range(1300):
		await get_tree().physics_frame
	assert_false(u.has_move_target, "its march is over")
	assert_eq(_over(u) + _drowning(u), 0, "on its own bank")


func test_rock_on_the_way_does_not_halt_a_block_short_of_the_water() -> void:
	var u: Unit = (await _start([], [_foot(60, Vector2(480, 60))], 1.9,
			[{"rect": Rect2(400, 140, 160, 20), "type": "hill", "kind": "block"}]))[0]
	assert_gt(u.clamp_order_destination(Vector2(480, 720)).y, 220.0, "it goes round the rock to the bank")


func test_with_no_ford_a_block_after_a_foe_stops_at_the_brink() -> void:
	var units: Array[Unit] = await _start([], [_foot(40, Vector2(480, 230)), _foot(40, Vector2(480, 640), 1)])
	units[1].order_mode = Unit.ORDER_HOLD
	_battle.enqueue_order([units[0].uid], units[1].position, units[1].uid)
	for _i in range(500):
		await get_tree().physics_frame
	assert_eq(_drowning(units[0]), 0, "nobody is in the deep")
	assert_almost_eq(units[0].position.x, 480.0, 5.0, "nor off along the bank")
	assert_eq(units[0]._current_speed, 0.0, "and the block stands")


func test_horsemen_are_sent_over_where_they_can_wade_and_have_room() -> void:
	var horse: Dictionary = _foot(12, Vector2(800, 100)).merged({"type": "Cavalry"}, true)
	var units: Array[Unit] = await _start([], [_foot(40, Vector2(300, 120)), horse], 1.4)
	var halt: Vector2 = units[0].clamp_order_destination(Vector2(300, 720))
	assert_eq(halt.x, 300.0, "1.4 m stops men on foot, on the straight way")
	assert_between(halt.y, 240.0, 385.0, "by the water, not over it")
	assert_eq(units[1].clamp_order_destination(Vector2(800, 700)), Vector2(800, 700), "and not horses")
	await after_each()
	units = await _start([{"from": 735, "to": 865, "depth_m": 0.7}], [horse])
	assert_lt(units[0].clamp_order_destination(Vector2(800, 720)).y, 250.0, "nor over by a ford too narrow for them")


func test_a_block_as_wide_as_the_ford_does_not_try_it_on_its_own_front() -> void:
	# Its men just fit between the deep on either side, with no ground to stray in as they wheel into it.
	var units: Array[Unit] = await _start([{"from": 560, "to": 720, "depth_m": 0.7}], [_foot(44, Vector2(720, 120))])
	assert_true(await _goes_over(units[0], Vector2(620, 820)), "it is over")
	assert_lt(_fewest_files, 9, "its outer files fell back")


func test_a_block_with_friends_close_behind_marches_on_before_its_files_fall_back() -> void:
	# The other comes over first, and halts on the ground just behind it.
	var units: Array[Unit] = await _start([{"from": 560, "to": 720, "depth_m": 0.7}],
			[_foot(40, Vector2(720, 120)), _foot(60, Vector2(620, 760)).merged({"facing": [0, -1]}, true)])
	_battle.enqueue_order([units[0].uid], Vector2(620, 820), -1)
	_battle.enqueue_order([units[1].uid], Vector2(620, 100), -1)
	var among: int = 0   # its men with one of the friends' up against them as its files fall back
	var ticks: int = 0
	while ticks < 9000 and (ticks < 120 or units[1].has_move_target):
		await get_tree().physics_frame
		ticks += 1
		if ticks % 30 == 0 and not units[1]._fronts_before.is_empty():
			var near: float = 2.2 * units[1].soldier_body_radius()
			among = maxi(among, Array(units[1]._sim_soldier_pos).filter(func(p: Vector2) -> bool:
					return Array(units[0]._sim_soldier_pos).any(func(q: Vector2) -> bool: return p.distance_to(q) < near)).size())
	assert_eq(among, 0, "nobody falls back into their ranks")
	assert_lt(await _off(units[1], Vector2(620, 100)), 10.0, "and it gets over to its mark")


func test_the_way_over_is_the_middle_of_the_ford() -> void:
	var river: River = _river({"fords": FORD + [{"from": 900, "to": 960, "depth_m": 1.5}]})
	var ways: Array[Dictionary] = river.crossings(1.22 * WU)
	assert_eq(ways.size(), 1, "the second is too deep for men on foot")
	assert_almost_eq(ways[0]["near"].x, 620.0, 0.01, "in its middle")
	assert_lt(ways[0]["near"].y, ways[0]["far"].y, "from side to side")
	assert_eq([ways[0]["ford"].position.x, ways[0]["ford"].end.x], [560.0, 680.0], "between the deep on either side")
	assert_eq(river.crossings(1.6 * WU).size(), 2, "both are open to a taller limit")
