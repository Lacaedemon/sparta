extends "res://test/helpers/river_case.gd"
## Rivers cold enough to chill the men who wade them (ColdWater): how fast a man's muscles cool and warm again,
## what that costs him in a fight, and that each man carries his own cold with him.

const WU := 20.0   # world units in a metre
const MINUTE := 60.0


func _river(over: Dictionary = {}) -> Dictionary:
	return RiverMap.parse([{"rect": [0, 300, 1100, 200], "flow": "x", "depth_m": 1.0, "bank_rise_m": 0.2,
			"bank_run_m": 0.5, "shelf_m": 4.3}.merged(over, true)])


## A river 1 m deep at `water_c` under the live battle's men from now on.
func _make_cold(water_c: float) -> void:
	_battle.rivers[0].colder = ColdTable.shipped()["warm_c"] - water_c


func test_a_thigh_in_water_cools_as_fast_as_it_was_measured_to() -> void:
	assert_almost_eq(ColdWater.after(0.0, 1.0, 36.0 - 10.0, 10.0 * MINUTE), 4.5, 0.1, "10 minutes at 10 C")
	assert_almost_eq(ColdWater.after(0.0, 1.0, 36.0 - 8.0, 4.0 * MINUTE), 2.0, 0.1, "4 minutes at 8 C")


func test_a_man_never_gets_colder_than_the_water() -> void:
	assert_almost_eq(ColdWater.after(0.0, 1.0, 26.0, 1000.0 * MINUTE), 26.0, 0.01)


func test_the_time_may_be_cut_up_in_any_way() -> void:
	var in_steps: float = 0.0
	for _second in range(300):
		in_steps = ColdWater.after(in_steps, 0.5, 30.0, 1.0)
	assert_almost_eq(in_steps, ColdWater.after(0.0, 0.5, 30.0, 300.0), 0.0001)


func test_he_warms_again_slowly_on_dry_land() -> void:
	var lost: float = ColdWater.after(0.0, 0.5, 30.0, 10.0 * MINUTE)
	var later: float = ColdWater.after(lost, 0.0, 0.0, 15.0 * MINUTE)
	assert_between(later / lost, 0.6, 0.75, "most of it still there after a quarter of an hour")
	assert_lt(ColdWater.after(lost, 0.0, 0.0, 120.0 * MINUTE), 0.1 * lost, "gone in two hours")


func test_deeper_water_reaches_more_of_him() -> void:
	assert_eq(ColdWater.share_under(false, 0.0), 0.0, "dry")
	assert_almost_eq(ColdWater.share_under(false, 0.4 * WU), 0.18, 0.001, "half his legs")
	assert_almost_eq(ColdWater.share_under(false, 1.22 * WU), 0.616, 0.001, "to the breast")
	assert_almost_eq(ColdWater.share_under(false, 3.0 * WU), 0.72, 0.001, "to the neck")
	assert_eq(ColdWater.share_under(true, 0.5 * WU), 0.0, "a rider's feet are clear of it")
	assert_lt(ColdWater.share_under(true, 1.2 * WU), ColdWater.share_under(false, 1.2 * WU), "a rider sits above it")


func test_each_degree_costs_a_twentieth_of_his_strength() -> void:
	assert_eq(ColdWater.strength(0.0), 1.0)
	assert_almost_eq(ColdWater.strength(4.0), 0.8, 0.0001)
	assert_eq(ColdWater.strength(30.0), 0.0, "never below nothing")


func test_a_map_says_how_warm_its_water_is() -> void:
	assert_eq(_river()["rivers"][0].colder, 0.0, "left out, it chills nobody")
	assert_eq(_river({"water_c": 4.0})["rivers"][0].colder, 32.0)
	assert_eq(_river({"water_c": 40.0})["rivers"][0].colder, 0.0, "a hot spring")
	assert_true(_river({"water_c": -3.0}).has("error"), "ice")
	assert_true(_river({"water_c": "cold"}).has("error"), "no number")


func test_the_coldest_water_counts_where_rivers_meet() -> void:
	var ground := GroundField.new(GroundTypes.ground("open"))
	for river in [{}, {"water_c": 4.0}, {"water_c": 12.0}]:
		ground.rivers.append_array(_river(river)["rivers"])
	assert_eq(ground.river_cold_at(Vector2(300, 400)), Vector2(1.0 * WU, 32.0), "in the water")
	assert_eq(ground.river_cold_at(Vector2(300, 100)), Vector2.ZERO, "on dry land")


func test_a_table_with_a_hole_in_it_is_refused() -> void:
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ColdTable.TABLE_PATH))
	assert_false(ColdTable.parse_table(raw).has("error"), "the shipped one")
	assert_true(ColdTable.parse_table(raw.merged({"cools_over_min": 0}, true)).has("error"), "no time to cool in")
	for under in [null, [], [[0.0, 0.0], [0.0, 0.1]], [[0.0, 1.5]], [[0.0, "all"]]]:
		assert_true(ColdTable.parse_table(raw.merged({"bodies": {"foot": {"under_water": under},
				"mounted": {"under_water": [[0.0, 0.0]]}}}, true)).has("error"), str(under))


func test_only_the_men_in_the_water_are_chilled_and_they_stay_so_when_they_are_out() -> void:
	var units: Array[Unit] = await _start([], [_foot(24, Vector2(500, 300)), _foot(24, Vector2(900, 100))], 1.0)
	assert_true(units[0]._sim_soldier_cold.is_empty(), "a river whose map names no temperature")
	_make_cold(4.0)
	for _t in range(60):
		await get_tree().physics_frame
	var wet: int = 0
	for i in range(units[0].soldiers):
		if GroundField.active.river_depth_at(units[0]._sim_soldier_pos[i]) > 0.0:
			wet += 1
			assert_gt(units[0]._sim_soldier_cold[i], 0.0, "man %d stands in it" % i)
	assert_between(wet, 1, 23, "the block stands across the water's edge")
	assert_eq(ColdWater.mean(units[1]), 0.0, "nobody in the other block is wet")
	var cold: float = ColdWater.mean(units[0])
	_battle.rivers[0].colder = 0.0
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_almost_eq(ColdWater.mean(units[0]), cold, 0.01, "and he does not warm at once")
	assert_lt(ColdWater.mean(units[0]), cold, "but he begins to")


func test_a_man_takes_his_cold_with_him() -> void:
	var units: Array[Unit] = await _start([], [_foot(6, Vector2(300, 100)), _foot(6, Vector2(700, 100))], 1.0)
	var a: Unit = units[0]
	var b: Unit = units[1]
	a._sim_soldier_cold = PackedFloat32Array([1, 2, 3, 4, 5, 6])
	a._sim_soldier_hp[1] = 0.0
	SoldierMelee.reap(a, b)
	assert_eq(a._sim_soldier_cold, PackedFloat32Array([1, 3, 4, 5, 6]), "when a comrade falls")
	b.append_soldier_bodies(a)
	assert_eq(b._sim_soldier_cold, PackedFloat32Array([0, 0, 0, 0, 0, 0, 1, 3, 4, 5, 6]), "into another block")
	a.append_soldier_bodies(units[1])
	assert_eq(a._sim_soldier_cold.size(), a._sim_soldier_pos.size(), "and the other way about")


func test_a_block_far_from_any_foe_keeps_its_cold_and_gets_colder_in_the_water() -> void:
	var units: Array[Unit] = await _start([], [_foot(24, Vector2(500, 400))], 1.0)
	var u: Unit = units[0]
	ColdWater.has_waded(u, {"water_c": 4.0, "depth_m": 1.2, "minutes": 10.0})
	var cold: float = ColdWater.mean(u)
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_almost_eq(u._sim_soldier_cold[7], cold, 0.01, "every man alike")
	cold = ColdWater.mean(u)
	TierTransition.demote(u)
	assert_true(u._sim_soldier_cold.is_empty(), "no men to keep it")
	assert_almost_eq(ColdWater.mean(u), cold, 0.0001, "the block has it")
	_make_cold(4.0)
	ColdWater.step_far(u, MINUTE)
	assert_gt(ColdWater.mean(u), cold, "it stands in the river")
	cold = ColdWater.mean(u)
	TierTransition.promote(u, 0, 77)
	assert_almost_eq(ColdWater.mean(u), cold, 0.0001, "and its men step out with it")
	assert_eq(u._sim_soldier_cold.size(), u.soldiers, "each of them at once, before the next step of the cold")
	assert_lt(ColdWater.strength_of(u, 3), 1.0, "so a blow on that very tick is a cold man's")


func test_the_longer_since_he_waded_the_warmer_he_is() -> void:
	var units: Array[Unit] = await _start([], [_foot(6, Vector2(300, 100)),
			_foot(6, Vector2(600, 100)).merged({"waded": {"water_c": 4, "depth_m": 1.2, "minutes": 10}})], 1.0)
	var fresh: float = ColdWater.mean(units[1])
	assert_between(fresh, 3.0, 4.0, "from the map's own staging")
	assert_eq(ColdWater.mean(units[0]), 0.0, "and only the block it names")
	ColdWater.has_waded(units[0], {"water_c": 4.0, "depth_m": 1.2, "minutes": 10.0, "minutes_since": 20.0})
	assert_between(ColdWater.mean(units[0]), 0.5 * fresh, 0.7 * fresh)


func test_cold_men_lose_to_warm_ones() -> void:
	var men: int = 30
	var units: Array[Unit] = await _start([], [_foot(men, Vector2(500, 100)),
			_foot(men, Vector2(500, 215), 1)], 1.0)
	for u in units:
		u.morale = 1000.0   # they fight on, so only the blows tell
	ColdWater.has_waded(units[0], {"water_c": 2.0, "depth_m": 1.22, "minutes": 30.0})
	_battle.enqueue_order([units[0].uid], units[1].position, units[1].uid)
	for _t in range(2400):
		await get_tree().physics_frame
		if mini(units[0].soldiers, units[1].soldiers) < men / 2:
			break
	assert_lt(units[0].soldiers, units[1].soldiers, "the block that waded the river")
	assert_lt(units[1].soldiers, men, "they did fight")


func test_the_panel_tells_the_player_how_much_weaker_a_cold_unit_is() -> void:
	var units: Array[Unit] = await _start([], [_foot(6, Vector2(300, 100))], 1.0)
	var hud: Node = _battle.get_node("HUD")
	assert_false(hud._dynamic_stats(units[0]).contains("Cold"), "a warm one says nothing")
	units[0]._sim_soldier_cold.resize(6)
	units[0]._sim_soldier_cold.fill(4.0)
	assert_string_contains(hud._dynamic_stats(units[0]), "Cold: 20% weaker")
