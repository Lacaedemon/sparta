extends GutTest
## Rivers on a map: the channel's cross-section (River), the map block (RiverMap, BattleMap), and
## where deep water stops men (RiverCrossing, NoWayAcross).

const ManSightRef = preload("res://scripts/ManSight.gd")
const WU: float = preload("res://scripts/WorldScale.gd").WU_PER_M

# 12 m across, flowing along x: 1.5 m of bank, 4 m of shelf and 1 m of flat bed.
var _entry: Dictionary = {"rect": [0, 400, 1000, 240], "flow": "x", "depth_m": 1.8,
		"bank_rise_m": 0.5, "bank_run_m": 1.5, "shelf_m": 4.0,
		"fords": [{"from": 600, "to": 800, "depth_m": 0.8}]}


func after_each() -> void:
	PathField.active = null
	PathField.active_mounted = null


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


func test_banks_climb_away_from_the_water() -> void:
	var r: River = _river()
	assert_almost_eq(r.slope_at(Vector2(100, 420)).y, -1.0 / 3.0, 0.0001, "near bank climbs up the page")
	assert_eq(r.slope_at(Vector2(100, 420)).x, 0.0, "and not along the stream")
	assert_almost_eq(r.slope_at(Vector2(100, 630)).y, 1.0 / 3.0, 0.0001, "far bank climbs down it")
	assert_almost_eq(r.slope_at(Vector2(100, 470)).y, -0.45, 0.0001, "the shelf climbs too")
	assert_eq(r.slope_at(Vector2(100, 520)), Vector2.ZERO, "the bed is flat")


func test_a_river_can_flow_down_the_page() -> void:
	var r: River = _river({"rect": [400, 0, 240, 1000], "flow": "y"})
	assert_almost_eq(r.depth_at(Vector2(520, 100)), 1.8 * WU, 0.001, "on the bed")
	assert_almost_eq(r.depth_at(Vector2(520, 700)), 0.8 * WU, 0.001, "at the ford")
	assert_almost_eq(r.slope_at(Vector2(420, 100)).x, -1.0 / 3.0, 0.0001, "banks climb sideways")


func test_deep_water_is_closed_except_at_the_ford() -> void:
	var deep: Array[Rect2] = _river().too_deep(1.2 * WU)
	assert_eq(deep.size(), 2, "either side of the ford")
	for spot in [Vector2(100, 520), Vector2(900, 520)]:
		assert_true(deep.any(func(d: Rect2) -> bool: return d.has_point(spot)), "%s is closed" % spot)
	assert_false(deep.any(func(d: Rect2) -> bool: return d.has_point(Vector2(700, 520))), "the ford is open")
	var edge: float = deep[0].position.y
	assert_almost_eq(_river().depth_at(Vector2(100, edge)), 1.2 * WU, 0.001, "closed from the limit's own depth")


func test_a_map_block_carries_its_rivers() -> void:
	var parsed: Dictionary = BattleMap.parse({"rivers": [_entry], "wading_limit": "heads_clear"})
	assert_eq(parsed["wading_limit"], "heads_clear", "the named limit")
	assert_eq_deep(RiverMap.serialize(parsed["rivers"]), [_entry])
	assert_false(BattleMap.parse({}).has("rivers"), "no key, no rivers")


func test_malformed_rivers_are_refused() -> void:
	assert_true(BattleMap.parse({"rivers": 3}).has("error"), "not a list")
	assert_true(BattleMap.parse({"wading_limit": "nose_deep"}).has("error"), "no such limit")
	for bad in [{"rect": [0, 0, 5]}, {"rect": [0, 0, 100, 0]}, {"flow": "z"}, {"depth_m": -1}, {"shelf_m": "wide"},
			{"fords": 2}, {"fords": [{"from": 9, "to": 5, "depth_m": 1}]}, {"fords": [{"from": 1, "to": 5}]},
			{"bank_rise_m": 1.5}, {"depth_m": 3.0}, {"rect": [0, 400, 1000, 200]}]:
		assert_true(RiverMap.parse([_entry.merged(bad, true)]).has("error"), "%s is refused" % bad)


func test_deep_water_stops_men_but_not_sight_or_blows() -> void:
	_lay(_river())
	assert_true(PathField.active.is_blocked(Vector2(100, 520)), "a man cannot stand there")
	assert_eq(PathField.active.solid_rects().size(), 0, "it is not rock")
	assert_eq(GrownRock.bare_rock().size(), 0, "a blow passes over it")
	assert_eq((ManSightRef.compile([], null)["blocks"] as Array).size(), 0, "and so does his sight")


func test_a_horse_wades_where_a_man_cannot() -> void:
	_lay(_river({"depth_m": 1.4}))
	assert_true(PathField.active.is_blocked(Vector2(100, 520)), "1.4 m stops a man on foot")
	assert_not_null(PathField.active_mounted, "horsemen have their own field")
	assert_false(PathField.active_mounted.is_blocked(Vector2(100, 520)), "and it is open to them")
	_lay(_river({"depth_m": 1.4}), "heads_clear")
	assert_false(PathField.active.is_blocked(Vector2(100, 520)), "open to men willing to go in to the neck")
	_lay(_river({"depth_m": 1.0}))
	assert_null(PathField.active_mounted, "one field serves both where nothing stops either")


func test_a_block_with_no_ford_halts_on_the_near_side() -> void:
	var half := Vector2(90, 45)
	_lay(_river({"fords": []}))
	var from := Vector2(500, 240)
	var beyond := Vector2(500, 850)
	assert_false(PathField.active.can_reach(from, beyond), "no way over")
	var halt: Vector2 = NoWayAcross.halt_short(PathField.active, from, beyond, Vector2.RIGHT, half, 8.0)
	assert_eq(halt.x, 500.0, "on the straight way")
	assert_between(halt.y + half.y, 470.0, 485.0, "its front rank stands where the water closes")
	assert_eq(NoWayAcross.halt_short(PathField.active, from, Vector2(700, 240), Vector2.RIGHT, half, 8.0),
			Vector2(700, 240), "an order on its own side stands")
	_lay(_river())
	assert_eq(NoWayAcross.halt_short(PathField.active, from, beyond, Vector2.RIGHT, half, 8.0), beyond,
			"with a ford it goes over")
	assert_true(PathField.active.can_reach(from, Vector2(200, 570)), "a spot on the far shelf is reached too")


func test_men_stop_at_the_brink_only_where_nothing_leads_round() -> void:
	var unit := Unit.new()
	add_child_autofree(unit)
	unit.position = Vector2(500, 430)
	unit._sim_soldier_pos = PackedVector2Array([Vector2(500, 400), Vector2(500, 478)])
	var beyond := Vector2(500, 850)
	assert_false(NoWayAcross.at_the_brink(unit, beyond, Vector2.DOWN), "no river")
	_lay(_river({"fords": []}))
	assert_true(NoWayAcross.at_the_brink(unit, beyond, Vector2.DOWN), "the front man is at the depth he can wade")
	unit._sim_soldier_pos[1] = Vector2(500, 420)
	assert_false(NoWayAcross.at_the_brink(unit, beyond, Vector2.DOWN), "nobody there yet")
	unit._sim_soldier_pos[1] = Vector2(500, 478)
	_lay(_river())
	assert_false(NoWayAcross.at_the_brink(unit, beyond, Vector2.DOWN), "a ford leads round")


func test_a_replay_lays_the_same_river() -> void:
	var saved: Dictionary = Replay.map
	var battle = load("res://scenes/Battle.tscn").instantiate()
	battle.drill_mode = true
	battle.rivers.assign([_river()])
	battle.wading_limit = "heads_clear"
	add_child(battle)
	var recorded: Dictionary = JSON.parse_string(JSON.stringify(Replay.map))
	battle.free()
	Replay.map = saved
	var parsed: Dictionary = BattleMap.parse(recorded)
	assert_eq(parsed["wading_limit"], "heads_clear", "the limit is recorded")
	var spot := Vector2(700, 470)
	assert_eq((parsed["rivers"][0] as River).depth_at(spot), _river().depth_at(spot), "and the same water")


func test_the_picture_pales_at_the_ford() -> void:
	var img: Image = RiverArt.image(_river(), 7)
	var s: float = TerrainArt.RESOLUTION_SCALE
	assert_gt(img.get_pixel(int(700 * s), int(120 * s)).v, img.get_pixel(int(100 * s), int(120 * s)).v,
			"shallow water is paler than deep")


func test_wading_limits_reject_what_they_cannot_use() -> void:
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(WadingTable.TABLE_PATH))
	assert_false(WadingTable.parse_table(raw).has("error"), "the shipped table parses")
	raw["default_limit"] = "nose_deep"
	assert_true(WadingTable.parse_table(raw).has("error"), "a default nobody named")
	raw["limits"]["breast_deep"].erase("foot_m")
	assert_true(WadingTable.parse_table(raw).has("error"), "a limit with no depth on foot")
	assert_true(WadingTable.load_table("user://no_such_table.json").has("error"), "a missing file")
