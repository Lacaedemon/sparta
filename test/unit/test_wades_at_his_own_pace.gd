extends GutTest
## Each man of a formed block wades at the pace the water at his own feet leaves him, and pays for the effort
## (WaterUnderfoot): a block draws out as its first men climb out of a river, and closes up beyond it.

const DT := 1.0 / 60.0
const WU: float = preload("res://scripts/WorldScale.gd").WU_PER_M

var _u: Unit


func before_each() -> void:
	PathField.active = PathField.new(Rect2(0.0, 0.0, 1200.0, 2400.0))


func after_each() -> void:
	PathField.active = null
	GroundField.active = null


## Eight files of swordsmen facing down in water 0.8 m deep, all of it to be waded, from y = 300 to `to`.
func _block(at: float, to: float) -> void:
	GroundField.active = GroundField.from_terrain([])
	GroundField.active.rivers.assign(RiverMap.parse([{"rect": [0, 300, 1200, to - 300.0], "flow": "x",
			"depth_m": 0.8, "bank_rise_m": 0.2, "bank_run_m": 1.0, "shelf_m": 2.0, "fords": []}])["rivers"])
	_u = Unit.new()
	_u.max_soldiers = 64
	_u.frontage_override = 8
	add_child_autofree(_u)
	_u.uid = 1
	_u.facing = Vector2.DOWN
	_u.position = Vector2(600.0, at)
	_u.reform_before_move = false
	_u.relational_keeping = true
	_u.seed_sim_soldiers()
	_tick()


func _tick() -> void:
	_u._physics_process(DT)
	SoldierBodies.step(_u, DT)
	SoldierBodies.couple(_u, DT)


## How deep the block is now, from its first man to its last.
func _depth() -> float:
	var ys: Array = Array(_u._sim_soldier_pos).map(func(p: Vector2) -> float: return p.y)
	return ys.max() - ys.min()


func test_a_block_draws_out_as_it_climbs_out_and_closes_up_beyond() -> void:
	_block(430.0, 600.0)
	var stood: float = _depth()
	var dest := Vector2(600.0, 830.0)
	_u.orders.assign([Order.new_move(dest, 0, Unit.GAIT_WALK)])
	_u.current_order = _u.orders[0]
	_u.move_target = dest
	_u.has_move_target = true
	_u.state = Unit.State.MOVING
	var longest: float = 0.0
	var tired: float = _u.max_stamina
	for _i in range(2400):
		_tick()
		longest = maxf(longest, _depth())
		tired = minf(tired, Array(_u._sim_soldier_stamina).min())
	assert_gt(longest, 1.5 * stood, "the first out stride on while the last still wade")
	assert_almost_eq(_depth(), stood, 5.0, "and the last come up again")
	assert_eq(WaterUnderfoot.wading(_u._sim_soldier_pos), 0, "all of them over")
	assert_lt(tired, _u.max_stamina - 1.0, "wading up behind the others tired some")


func test_the_effort_of_a_waders_pace_is_the_pace_it_would_buy_on_dry_ground() -> void:
	_block(430.0, 600.0)
	var who: Dictionary = WaterUnderfoot.wader(_u)
	for grade in [0.0, 0.3]:
		var r: float = Wading.pace_share(who, 0.8 * WU, grade, 40.0)
		assert_almost_eq(Wading.dry_pace(who, 0.8 * WU, grade, 40.0 * r), 40.0, 0.001, "at a slope of %.1f" % grade)
	assert_eq(Wading.dry_pace(who, 0.0, 0.0, 40.0), 40.0, "the same on dry level ground")
	assert_lt(WaterUnderfoot.effort_share(who, Vector2(600, 450), Vector2(0, 20)), 1.0, "in the water")
	assert_eq(WaterUnderfoot.effort_share(who, Vector2(600, 450), Vector2.ZERO), 1.0, "standing in it costs no pace")
	assert_eq(WaterUnderfoot.effort_share(who, Vector2(600, 100), Vector2(0, 20)), 1.0, "on dry ground")


func test_the_guide_goes_by_the_water_at_his_own_feet() -> void:
	_block(430.0, 600.0)
	assert_eq(WaterUnderfoot.lead_pace(_u, Vector2(600, 700), Vector2.DOWN, 30.0), 1.0, "he is out, whoever still wades")
	assert_lt(WaterUnderfoot.lead_pace(_u, Vector2(600, 450), Vector2.DOWN, 30.0), 1.0, "he wades")
	assert_eq(WaterUnderfoot.lead_pace(_u, Vector2(600, 450), Vector2.DOWN, 0.0), 1.0, "he stands")


func test_wading_counts_the_men_in_the_water_and_on_its_banks() -> void:
	_block(430.0, 600.0)
	assert_eq(WaterUnderfoot.wading(PackedVector2Array([Vector2(5, 100), Vector2(5, 305), Vector2(5, 450)])), 2)
	GroundField.active = null
	assert_eq(WaterUnderfoot.wading(_u._sim_soldier_pos), 0, "no river")


func test_the_straying_check_waits_for_men_a_river_has_strung_out() -> void:
	var s: Dictionary = {"ticks": [600, 660, 720, 780, 840], "follow_far": [90.0, 90.0, 90.0, 90.0, 90.0],
			"wading": [0, 4, 0, 0, 0]}
	var waits: Array = range(5).map(func(i: int) -> bool: return DemoDefects.closing_up_from_water(s, i, 90.0))
	assert_eq(waits, [false, true, true, true, true], "while they wade, and 3 s for the walk up after it")
	s["follow_far"] = [30.0, 30.0, 30.0, 30.0, 30.0]
	assert_false(DemoDefects.closing_up_from_water(s, 4, 90.0), "a nearer man has less time")
	assert_false(DemoDefects.closing_up_from_water({"ticks": [1], "follow_far": [9.0]}, 0, 90.0), "an older dump")
