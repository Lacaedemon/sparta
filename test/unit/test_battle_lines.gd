extends GutTest
## Where the regiments of a large army form up (BattleLines), and the field that takes (RoomForLines).


func _foot(half_width: float = 100.0, depth: float = 80.0) -> Dictionary:
	return {"half_width": half_width, "depth": depth, "horse": false, "light": false}


func _light() -> Dictionary:
	return _foot().merged({"light": true}, true)


func _horse() -> Dictionary:
	return _foot(100.0, 300.0).merged({"horse": true}, true)


func _times(block: Dictionary, count: int) -> Array:
	return range(count).map(func(_i: int) -> Dictionary: return block)


## The numbers in `places` of the blocks that stand in line `line`.
func _in_line(places: Array, line: int) -> Array:
	return range(places.size()).filter(func(i: int) -> bool: return places[i]["line"] == line)


## Whether any two blocks stand on the same ground.
func _any_overlap(places: Array, blocks: Array) -> bool:
	for i in range(places.size()):
		for j in range(i + 1, places.size()):
			var beside: bool = absf(places[i]["x"] - places[j]["x"]) >= blocks[i]["half_width"] + blocks[j]["half_width"]
			var behind: bool = (places[i]["back"] >= places[j]["back"] + blocks[j]["depth"]
					or places[j]["back"] >= places[i]["back"] + blocks[i]["depth"])
			if not beside and not behind:
				return true
	return false


func test_an_army_that_fits_keeps_its_one_line() -> void:
	assert_eq(BattleLines.places([]), [])
	assert_eq(BattleLines.places(_times(_foot(), 7)), [], "7 blocks 200 wide with 6 files between are under 1600")
	assert_ne(BattleLines.places(_times(_foot(), 8)), [], "8 are over it")


func test_the_heavy_foot_fill_three_lines_in_the_armys_order() -> void:
	var places: Array = BattleLines.places(_times(_foot(), 30))
	assert_eq(_in_line(places, 0), range(0, 10))
	assert_eq(_in_line(places, 1), range(10, 20))
	assert_eq(_in_line(places, 2), range(20, 30))
	assert_eq(places[0]["back"], 0.0, "the front line stands on the spawn line")
	assert_almost_eq(places[10]["back"], 80.0 + BattleLines.BETWEEN_LINES, 0.001)
	assert_almost_eq(places[20]["back"], 2.0 * (80.0 + BattleLines.BETWEEN_LINES), 0.001)
	assert_almost_eq(places[0]["x"], -places[9]["x"], 0.001, "a line is centred")


func test_an_army_just_too_wide_forms_two_lines() -> void:
	var places: Array = BattleLines.places(_times(_foot(), 9))
	assert_eq(_in_line(places, 0).size(), 5)
	assert_eq(_in_line(places, 1).size(), 4)


func test_the_light_foot_are_shared_among_the_lines_and_spread_along_them() -> void:
	var places: Array = BattleLines.places(_times(_foot(), 24) + _times(_light(), 6))
	for line in range(3):
		var stands: Array = _in_line(places, line)
		stands.sort_custom(func(a: int, b: int) -> bool: return places[a]["x"] < places[b]["x"])
		var light_at: Array = range(stands.size()).filter(func(at: int) -> bool: return stands[at] >= 24)
		assert_eq(light_at, [2, 7], "line %d" % line)


func test_the_horse_stand_on_both_wings_in_two_lines() -> void:
	var blocks: Array = _times(_foot(), 20) + _times(_horse(), 10)
	var places: Array = BattleLines.places(blocks)
	var foot_end: float = 0.0
	for i in range(20):
		foot_end = maxf(foot_end, absf(places[i]["x"]) + 100.0)
	for line in range(2):
		var riders: Array = _in_line(places, line).filter(func(i: int) -> bool: return i >= 20)
		assert_eq(riders.size(), 5)
		assert_eq(riders.filter(func(i: int) -> bool: return places[i]["x"] > 0.0).size(), 3)
		for i: int in riders:
			assert_gte(absf(places[i]["x"]) - 100.0, foot_end + BattleLines.TO_WINGS - 0.001, "clear of the foot")
	assert_false(_any_overlap(places, blocks))


func test_a_third_line_of_horse_is_numbered_as_the_third() -> void:
	var places: Array = BattleLines.places(_times(_horse(), 30), BattleLines.ONE_LINE, 3, 3)
	for line in range(3):
		assert_eq(_in_line(places, line).size(), 10)


func test_a_legion_of_forty_stands_clear_of_itself() -> void:
	var blocks: Array = _times(_foot(), 26) + _times(_light(), 6) + _times(_horse(), 8)
	assert_false(_any_overlap(BattleLines.places(blocks), blocks))


func test_a_field_with_room_enough_is_left_alone() -> void:
	var field := Rect2(0, 0, 1600, 2000)
	assert_eq(RoomForLines.on(field, [800, 1200], [[], []], [[_foot()], [_foot()]]), field)


func test_the_field_grows_alike_to_both_sides_and_behind_the_army_that_needs_it() -> void:
	var field := Rect2(0, 0, 1600, 2000)
	var blocks: Array = _times(_foot(), 40)
	var places: Array = BattleLines.places(blocks)
	var grown: Rect2 = RoomForLines.on(field, [800, 1200], [places, []], [blocks, []])
	assert_eq(grown.end.y, field.end.y, "the army of the lower side needs no more ground")
	assert_lt(grown.position.y, field.position.y)
	assert_almost_eq(grown.get_center().x, field.get_center().x, 0.001)
	assert_eq(fmod(grown.size.x - field.size.x, RoomForLines.STEP), 0.0, "in whole steps")
	for i in range(places.size()):
		assert_lte(absf(places[i]["x"]) + 100.0 + RoomForLines.TO_SPARE, grown.size.x * 0.5)
		assert_gte(800.0 - places[i]["back"] - 80.0 - RoomForLines.TO_SPARE, grown.position.y)
