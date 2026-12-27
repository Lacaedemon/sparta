extends GutTest
## How one body wades and climbs (Wading), the figures it is built on (data/wading.json), and what a
## river does to the men in it (WaterUnderfoot).

const WU: float = preload("res://scripts/WorldScale.gd").WU_PER_M

var _unit: Unit
var _battle: Node = null


func before_each() -> void:
	_unit = add_child_autofree(Unit.new())


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
		await get_tree().physics_frame
	_battle = null
	GroundField.active = null
	PathField.active = null
	PathField.active_mounted = null


func _man(load_kg: float = 0.0) -> Dictionary:
	return Wading.body(false, 75.0, load_kg)


func test_dry_level_ground_costs_nothing() -> void:
	assert_eq(Wading.pace_share(_man(), 0.0, 0.0, 30.0), 1.0, "exactly his own pace")
	assert_eq(Wading.pace_share(_man(), 0.0, -0.3, 30.0), 1.0, "and no faster down a bank")
	assert_eq(Wading.grip(_man(), 0.0), 1.0, "his whole weight on his feet")


func test_a_walker_slows_as_measured_in_knee_deep_water() -> void:
	# Li et al. 2026: men walked 38.6% slower in 0.35 m of still water than on dry ground.
	var share: float = Wading.pace_share(_man(), 0.35 * WU, 0.0, 1.35 * WU)
	assert_almost_eq(1.0 - share, 0.386, 0.03, "slowing at 0.35 m")


func test_deeper_water_slows_more_but_by_less_each_step() -> void:
	var shares: Array = [0.0, 0.35, 0.60, 0.90].map(
			func(m: float) -> float: return Wading.pace_share(_man(), m * WU, 0.0, 1.35 * WU))
	for i in range(1, shares.size()):
		assert_lt(shares[i], shares[i - 1], "slower at step %d" % i)
	assert_gt(shares[0] - shares[1], shares[1] - shares[2], "the first step costs most")
	assert_gt(shares[0] - shares[1], shares[2] - shares[3], "and more than the last")


func test_the_pace_balances_effort() -> void:
	# carry * r + drag * r^3 = 1 is what the solver must close, at a gallop too.
	for pace_mps in [1.35, 3.0, 8.5]:
		var who: Dictionary = Wading.body(true, 450.0, 88.0)
		var depth: float = 1.1 * WU
		var r: float = Wading.pace_share(who, depth, 0.2, pace_mps * WU)
		var facing: float = 0.8 * WU * 0.38 * WU + 0.3 * WU * 0.4 * WU
		var drag: float = float(WadingTable.shipped()["drag"]) * facing * pow(pace_mps * WU, 2.0) / float(who["effort"])
		var carry: float = Wading.grip(who, depth) * Wading.climb_cost(0.2)
		assert_almost_eq(carry * r + drag * r * r * r, 1.0, 1e-6, "at %.2f m/s" % pace_mps)


func test_running_loses_more_than_walking() -> void:
	assert_lt(Wading.pace_share(_man(), 0.5 * WU, 0.0, 4.0 * WU),
			Wading.pace_share(_man(), 0.5 * WU, 0.0, 1.35 * WU), "a run is slowed more")


func test_grip_follows_the_weight_on_his_feet() -> void:
	# Schneider et al. 2007: 35.3% of a man's weight on his feet at the tip of the breastbone.
	assert_almost_eq(Wading.grip(_man(), 1.19 * WU), 0.353, 0.001, "breast deep, no armour")
	assert_almost_eq(Wading.grip(_man(25.0), 1.19 * WU), (0.353 * 75.0 + 25.0) / 100.0, 0.001,
			"armour the water does not bear holds him down")
	assert_almost_eq(Wading.grip(_man(), 3.0 * WU), 0.118, 0.001, "the last measured share holds beyond it")


func test_climbing_costs_what_was_measured() -> void:
	assert_eq(Wading.climb_cost(0.0), 1.0, "level")
	assert_eq(Wading.climb_cost(-0.2), 1.0, "downhill is never faster")
	# Minetti et al. 2002, the curve they fitted: at +0.45 a metre costs some seven times a level one.
	assert_between(Wading.climb_cost(0.45), 6.5, 7.5, "at the steepest slope measured")
	assert_eq(Wading.climb_cost(2.0), Wading.climb_cost(0.45), "held beyond what was measured")


func test_table_rejects_what_it_cannot_use() -> void:
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(WadingTable.TABLE_PATH))
	assert_false(WadingTable.parse_table(raw).has("error"), "the shipped table parses")
	var breaks: Array = [
		func(t: Dictionary) -> void: t["muscle_efficiency"] = 0,
		func(t: Dictionary) -> void: t.erase("bodies"),
		func(t: Dictionary) -> void: t["bodies"]["foot"]["trunk_height_m"] = "tall",
		func(t: Dictionary) -> void: t["bodies"]["foot"]["weight_on_feet"] = [[0.0, 1.0], [0.0, 0.5]],
		func(t: Dictionary) -> void: t["bodies"]["foot"]["weight_on_feet"] = [[0.5, 1.0]],
		func(t: Dictionary) -> void: t["limits"]["breast_deep"].erase("foot_m"),
		func(t: Dictionary) -> void: t["default_limit"] = "nose_deep",
	]
	for i in range(breaks.size()):
		var t: Dictionary = raw.duplicate(true)
		breaks[i].call(t)
		assert_true(WadingTable.parse_table(t).has("error"), "break %d is refused" % i)


## A river along x, 1.8 m deep, with a ford 0.8 m deep from x = 600 to 800, under the live battle's men.
func _on_a_river() -> Dictionary:
	GroundField.active = GroundField.from_terrain([])
	GroundField.active.rivers.assign(RiverMap.parse([{"rect": [0, 400, 1000, 240], "flow": "x", "depth_m": 1.8,
			"bank_rise_m": 0.5, "bank_run_m": 1.5, "shelf_m": 4.0,
			"fords": [{"from": 600, "to": 800, "depth_m": 0.8}]}])["rivers"])
	return WaterUnderfoot.wader(_unit)


func test_the_ground_slopes_down_to_the_bed_and_up_again() -> void:
	_on_a_river()
	var field: GroundField = GroundField.active
	assert_almost_eq(field.slope_at(Vector2(100, 420)).y, -1.0 / 3.0, 0.0001, "the near bank climbs up the page")
	assert_almost_eq(field.slope_at(Vector2(100, 630)).y, 1.0 / 3.0, 0.0001, "the far bank down it")
	assert_almost_eq(field.slope_at(Vector2(100, 470)).y, -0.45, 0.0001, "the shelf climbs too")
	assert_eq(field.slope_at(Vector2(100, 520)), Vector2.ZERO, "the bed is flat")
	assert_eq(field.slope_at(Vector2(100, 700)), Vector2.ZERO, "and so is the field")


func test_a_block_goes_at_its_slowest_mans_pace() -> void:
	_unit._sim_soldier_pos = PackedVector2Array([Vector2(700, 100), Vector2(700, 520)])
	assert_eq(WaterUnderfoot.block_pace(_unit, Vector2.DOWN, 30.0), 1.0, "no river")
	var who: Dictionary = _on_a_river()
	assert_eq(WaterUnderfoot.block_pace(_unit, Vector2.DOWN, 30.0),
			Wading.pace_share(who, 0.8 * WU, 0.0, 30.0), "the man in the ford sets it")
	_unit._sim_soldier_pos[1] = Vector2(700, 200)
	assert_eq(WaterUnderfoot.block_pace(_unit, Vector2.DOWN, 30.0), 1.0, "every man on dry ground")


func test_the_way_out_is_slower_than_the_way_in() -> void:
	var who: Dictionary = _on_a_river()
	var on_far_bank := Vector2(700, 630)
	assert_lt(WaterUnderfoot.pace_at(who, on_far_bank, Vector2.DOWN, 30.0), 0.5, "climbing out")
	assert_eq(WaterUnderfoot.pace_at(who, on_far_bank, Vector2.UP, 30.0), 1.0, "going down it")


func test_a_shove_fells_a_man_in_the_ford_sooner() -> void:
	var who: Dictionary = _on_a_river()
	var in_ford: float = WaterUnderfoot.grip_at(who, Vector2(700, 520))
	assert_lt(in_ford, 1.0, "the water lightens his tread")
	assert_eq(WaterUnderfoot.grip_at(who, Vector2(700, 100)), 1.0, "not the man on the bank's")
	assert_eq(WaterUnderfoot.grip_of(_unit, Vector2(700, 520)), in_ford, "asked for one man")
	assert_eq(WaterUnderfoot.grip_of(_unit, Vector2(700, 100)), 1.0, "one man on the bank")
	assert_gt(SoldierCombat.prone_chance(30.0, 1.0, 0.0, false, in_ford),
			SoldierCombat.prone_chance(30.0, 1.0, 0.0, false, 1.0), "so he goes down more easily")


func test_every_other_step_of_a_block_is_slowed_too() -> void:
	_unit.position = Vector2(700, 520)
	_unit.retreat_bounds = Rect2(-5000, -5000, 10000, 10000)
	_unit.field_bounds = _unit.retreat_bounds
	var steps: Dictionary[String, Callable] = {
		"giving ground": func() -> float:
			_unit._current_speed = 0.0
			return GivingGround.pace_back(_unit, 1000.0).length(),
		"pressing into a foe": func() -> float:
			_unit._press_into(Vector2(700, 900), 0.1)
			return _unit.position.distance_to(Vector2(700, 520)),
		"fleeing with no men out": func() -> float:
			_unit._far_flee_pace = _unit.flee_speed()
			_unit._far_flight(0.1)
			return _unit.position.distance_to(Vector2(700, 520)),
	}
	for step in steps:
		GroundField.active = null
		_unit.position = Vector2(700, 520)
		var dry: float = steps[step].call()
		_on_a_river()
		_unit.position = Vector2(700, 520)
		assert_gt(dry, 0.0, step + ", dry")
		assert_lt(steps[step].call(), 0.9 * dry, step)


func test_a_rider_or_a_runner_with_an_order_wades_and_is_slowed() -> void:
	_unit.position = Vector2(700, 900)
	var rules: Dictionary = OrderCarriage.parse(OrderCarriage.block_of(OrderCarriage.Reading.RIDER))
	for on_foot in [false, true]:
		var gone: Array[float] = []
		for wet in [false, true]:
			GroundField.active = null
			if wet:
				_on_a_river()
			var bearer: Dictionary = OrderBearer.make(_unit.uid, OrderCarriage.Reading.RIDER, Vector2(700, 520))
			bearer["on_foot"] = on_foot
			OrderBearer.step(bearer, _unit, [_unit], rules, 0.1)
			gone.append(bearer["at"].distance_to(Vector2(700, 520)))
		assert_gt(gone[0], 0.0, "he goes on dry ground")
		assert_between(gone[1], 0.05 * gone[0], 0.95 * gone[0], "and slower in the river")


func test_a_rider_with_news_for_the_general_wades_and_is_slowed() -> void:
	var from := Vector2(700, 520)
	var dry: float = OrderBearer.ride(from, Vector2(700, 900), 100.0, 0.0, 0.1).distance_to(from)
	_on_a_river()
	assert_between(OrderBearer.ride(from, Vector2(700, 900), 100.0, 0.0, 0.1).distance_to(from),
			0.05 * dry, 0.95 * dry)


func test_men_in_the_water_strike_with_less_behind_the_blow() -> void:
	var shoves: Array[float] = []
	for wet in [false, true]:
		Replay.rng.seed = 12345
		GroundField.active = null
		var men: Array[Unit] = []
		for i in range(2):   # the second faces the first, who strikes
			var u: Unit = add_child_autofree(Unit.new())
			u.max_soldiers = 12
			u.soldiers = 12
			u.position = Vector2(700, 515 + 10 * i)
			u.facing = Vector2.UP if i == 1 else Vector2.DOWN
			u.set_formation(Unit.FORMATION_TIGHT)
			u.state = Unit.State.FIGHTING
			u.tick_engaged(0.1)
			u.seed_sim_soldiers()
			men.append(u)
		men[1].order_mode = Unit.ORDER_SKIRMISH   # not braced
		men[1]._sim_soldier_hp.fill(9999.0)
		if wet:
			_on_a_river()
		SoldierMelee.resolve(men[0], [men[1]])
		shoves.append(Array(men[1]._sim_body_vel).map(func(v: Vector2) -> float: return v.length()).max())
	assert_gt(shoves[0], 0.0, "the blow shoves him on dry ground")
	assert_lt(shoves[1], shoves[0], "and less in the water")


## The first of the blocks `specs` in a battle where water `depth` m deep (dry at 0), all of it to be waded,
## flows over the field from y = 300 to 900.
func _start(specs: Array, depth: float) -> Unit:
	Replay.forced_seed = 5
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.all_teams_control = true
	_battle.field = Rect2(0, 0, 1000, 1800)
	_battle.terrain = []
	if depth > 0.0:
		_battle.rivers.assign(RiverMap.parse([{"rect": [0, 300, 1000, 600], "flow": "x", "depth_m": depth,
				"bank_rise_m": 0.2, "bank_run_m": 1.0, "shelf_m": 3.0, "fords": []}])["rivers"])
	_battle.scenario = specs
	add_child(_battle)
	for _i in range(5):
		await get_tree().physics_frame
	return Array(_battle._units.get_children()).filter(func(u: Node) -> bool: return u is Unit and u.team == 0)[0]


func _block(team: int, y: float, count: int = 24, type: String = "Infantry") -> Dictionary:
	return {"team": team, "type": type, "x": 500, "y": y, "count": count, "facing": [0, 1 if team == 0 else -1]}


## How far the block goes in ten seconds on the march, with its foe `foe_y` away on the field.
func _marched(depth: float, foe_y: float, keeps: bool = false) -> float:
	var u: Unit = await _start([_block(0, 250), _block(1, foe_y)], depth)
	u.relational_keeping = keeps
	_battle.enqueue_order([u.uid], Vector2(500, 850), -1)
	for _i in range(600):
		await get_tree().physics_frame
	var gone: float = u.position.y - 250.0
	await after_each()
	return gone


func test_a_block_wades_slower_however_far_the_foe_is() -> void:
	assert_lt(await _marched(0.9, 1700.0), 0.75 * await _marched(0.0, 1700.0), "with no foe near")


## Near a foe its men are out and keep on each other behind their guide, who goes no faster than the slowest of
## them can. (Far from every foe a block's men are not out.)
func test_a_block_behind_its_guide_wades_slower_too() -> void:
	assert_lt(await _marched(0.9, 850.0, true), 0.75 * await _marched(0.0, 850.0, true), "with a foe near")


## How far the men of a block that breaks amid the water have run, on average, in two and a half seconds, and
## how far the riders of the other side sent after them have. These start far enough off to come up with them
## only at the end: among the runners some are held up, and how many has nothing to do with the water.
func _ran(depth: float) -> PackedFloat64Array:
	var u: Unit = await _start([_block(0, 600), _block(1, 860, 12, "Cavalry")], depth)
	var riders: Unit = Array(_battle._units.get_children()).filter(func(o: Node) -> bool: return o is Unit and o.team == 1)[0]
	u._rout()
	u.morale = -1000.0   # nor do they rally while the riders are still far off
	_battle.enqueue_order([riders.uid], u.position, u.uid)
	# The man in the middle of each: one rider caught among the runners does not tell for the rest.
	var middle := func(of: Unit) -> float:
		var ys: Array = Array(of._sim_soldier_pos).map(func(p: Vector2) -> float: return p.y)
		ys.sort()
		return ys[ys.size() / 2]
	var from: Array = [u, riders].map(middle)
	for _i in range(150):
		await get_tree().physics_frame
	var out := PackedFloat64Array([from[0] - middle.call(u), from[1] - middle.call(riders)])
	gut.p("ran %s in %.1f m of water" % [out, depth])
	await after_each()
	return out


func test_runners_and_the_riders_after_them_are_slowed_too() -> void:
	var dry: PackedFloat64Array = await _ran(0.0)
	var wet: PackedFloat64Array = await _ran(0.9)
	assert_lt(wet[0], 0.7 * dry[0], "the men who run")
	assert_lt(wet[1], 0.8 * dry[1], "and the riders")


func test_the_crowd_reads_each_mans_grip() -> void:
	var u: Unit = await _start([_block(0, 600), _block(1, 690)], 0.9)
	var crowd: SoldierPushBack.Crowd = PushBackUnits.gather([u] as Array[Unit])
	assert_eq(crowd.grip.size(), u._sim_soldier_pos.size(), "one for each man")
	assert_almost_eq(crowd.grip[0], WaterUnderfoot.grip_at(WaterUnderfoot.wader(u), u._sim_soldier_pos[0]), 0.0001, "his own")
	assert_lt(crowd.grip[0], 0.9, "and the water takes some")
