extends GutTest
## Where in his army a general stands (GeneralInRanks), and who takes over when he falls.

const BattleScene = preload("res://scenes/Battle.tscn")
const BattleMapRef = preload("res://scripts/BattleMap.gd")
const RIGHT := GeneralInRanks.Stands.RIGHT
const CENTRE := GeneralInRanks.Stands.CENTRE

var _battle: Node = null


func before_each() -> void:
	Replay.reset()
	Replay.forced_seed = 12345


func after_each() -> void:
	get_tree().paused = false
	if _battle != null:
		_battle.free()
		_battle = null
	Replay.reset()
	Replay.forced_seed = -1


## Blue blocks at `xs`, all facing down the screen, and `foes`, with the map's orders block.
func _deploy(xs: Array, orders: Dictionary, foes: Array = [], count: int = 24) -> void:
	_battle = BattleScene.instantiate()
	_battle.drill_mode = foes.is_empty()
	var map: Dictionary = BattleMapRef.parse({"field": [0, 0, 2600, 2600], "terrain": [], "orders": orders})
	_battle.field = map["field"]
	_battle.terrain = map["terrain"]
	_battle.order_carriage = map["orders"]
	_battle.scenario = xs.map(func(x: float) -> Dictionary:
			return {"team": 0, "type": "Infantry", "x": x, "y": 500.0, "facing": [0, 1], "count": count}) + foes
	add_child(_battle)


func _ticks(n: int) -> void:
	for i in range(n):
		await get_tree().physics_frame


func _men(unit: Unit) -> PackedVector2Array:
	return unit._sim_soldier_pos


func test_on_the_right_he_is_the_last_man_of_the_front_rank() -> void:
	_deploy([500.0, 900.0, 1300.0], {"carried_by": "rider", "general_stands": "right"})
	await _ticks(2)
	var unit: Unit = _battle.unit_by_uid(0)   # facing down the screen, the right is to the left of it
	assert_true(unit.is_general)
	var him: Vector2 = _men(unit)[unit.general_man]
	for at in _men(unit):
		assert_lte(at.y, him.y + 1.0, "nobody stands before him")
		assert_gte(at.x, him.x - 1.0, "nor to the right of him")
	assert_lt(_battle._dispatch.posts[0].distance_to(him), 0.01, "his orders go out from there")


func test_in_the_centre_he_is_with_the_middle_unit() -> void:
	_deploy([500.0, 900.0, 1300.0], {"carried_by": "rider", "general_stands": "centre"})
	await _ticks(2)
	var unit: Unit = _battle.unit_by_uid(1)
	assert_true(unit.is_general)
	assert_lt(absf(_men(unit)[unit.general_man].x - 900.0), 10.0, "in the middle of its front")
	for at in _men(unit):
		assert_lte(at.y, _men(unit)[unit.general_man].y + 1.0)


func test_a_second_line_behind_him_does_not_count() -> void:
	_deploy([700.0, 1100.0], {"carried_by": "rider", "general_stands": "centre"}, [
			{"team": 0, "type": "Infantry", "x": 900, "y": 150, "facing": [0, 1], "count": 24}])
	assert_false(_battle.unit_by_uid(2).is_general, "it stands 17 m behind the line")


func test_behind_his_army_he_is_nobody_in_it() -> void:
	_deploy([500.0, 900.0], {"carried_by": "rider"})
	await _ticks(2)
	for uid in [0, 1]:
		assert_false(_battle.unit_by_uid(uid).is_general)
	assert_lt(_battle._dispatch.posts[0].y, 460.0)


func test_he_goes_with_his_men_and_keeps_his_number_as_they_fall() -> void:
	_deploy([500.0, 900.0], {"carried_by": "rider", "general_stands": "right", "pass_down_s": 0.0})
	await _ticks(2)
	var unit: Unit = _battle.unit_by_uid(0)
	var him: Vector2 = _men(unit)[unit.general_man]
	var others: Array = range(unit.general_man)
	assert_false(others.is_empty(), "there is a man before him in the roll")
	unit._sim_soldier_hp[0] = 0.0
	SoldierMelee.reap(unit, null)
	assert_lt(_men(unit)[unit.general_man].distance_to(him), 0.01, "he is the same man")
	_battle.enqueue_order([0], Vector2(500, 900), -1)
	await _ticks(360)
	assert_gt(_battle._dispatch.posts[0].y, him.y + 60.0, "he marched with them")


func test_when_he_falls_the_nearest_unit_finds_the_next() -> void:
	_deploy([500.0, 900.0, 1300.0], {"carried_by": "rider", "general_stands": "right"})
	await _ticks(2)
	watch_signals(_battle)
	var unit: Unit = _battle.unit_by_uid(0)
	unit._sim_soldier_hp[unit.general_man] = 0.0
	SoldierMelee.reap(unit, null)
	assert_false(unit.is_general, "he is dead")
	await _ticks(2)
	var general_units: Array = [0, 1, 2].filter(func(uid: int) -> bool: return _battle.unit_by_uid(uid).is_general)
	assert_eq(general_units, [0], "the comrades he fell among are the nearest")
	assert_signal_emit_count(_battle, "general_killed_or_routed", 1)
	assert_gte(unit.general_man, 0)


func test_the_heir_is_not_sought_among_men_in_flight() -> void:
	_deploy([500.0, 900.0, 1300.0], {"carried_by": "rider", "general_stands": "right"})
	await _ticks(2)
	var units: Array = [0, 1, 2].map(func(uid: int) -> Unit: return _battle.unit_by_uid(uid))
	units[0].is_general = false
	units[0].state = Unit.State.ROUTING
	assert_eq(GeneralInRanks.keep(units, RIGHT, units[0].position), units[1])
	units[1].is_general = false
	units[1].state = Unit.State.ROUTING
	units[2].state = Unit.State.ROUTING
	assert_null(GeneralInRanks.keep(units, RIGHT, units[0].position), "nobody is left to take over")
	assert_null(GeneralInRanks.keep([], CENTRE, Vector2.ZERO))


func test_he_goes_with_men_who_join_another_unit() -> void:
	_deploy([500.0, 900.0], {"carried_by": "rider", "general_stands": "right"})
	await _ticks(2)
	var from: Unit = _battle.unit_by_uid(0)
	var to: Unit = _battle.unit_by_uid(1)
	var him: Vector2 = _men(from)[from.general_man]
	to.append_soldier_bodies(from)
	to.pool_strength(from, 0.0)
	assert_true(to.is_general)
	assert_lt(_men(to)[to.general_man].distance_to(him), 0.01)


func test_an_order_from_the_centre_is_with_the_last_unit_sooner() -> void:
	var last: Dictionary = {}
	for stands in ["right", "centre"]:
		_deploy([300.0, 800.0, 1300.0, 1800.0, 2300.0], {"carried_by": "rider", "general_stands": stands,
				"pass_down_s": 0.0}, [], 12)
		await _ticks(2)
		_battle.enqueue_order([0, 1, 2, 3, 4], Vector2(1300, 1200), -1)
		await _ticks(1)
		var ticks: int = 0
		while not _battle._dispatch.carried.is_empty() and ticks < 900:
			await _ticks(1)
			ticks += 1
		last[stands] = ticks
		_battle.free()
		_battle = null
	gut.p("the last unit has it after %s ticks" % last)
	assert_between(float(last["centre"]) / last["right"], 0.4, 0.6, "in half the time, as Xenophon has it")


func test_the_choice_is_read_and_written_with_the_orders_block() -> void:
	var rules: Dictionary = OrderCarriage.parse({"carried_by": "flag", "general_stands": "centre"})
	assert_eq(rules["general_stands"], [CENTRE, CENTRE])
	assert_eq(OrderCarriage.serialize(rules), {"carried_by": "flag", "general_stands": "centre"})
	assert_eq(OrderCarriage.serialize(OrderCarriage.parse({"carried_by": "flag"})), {"carried_by": "flag"})
	for wrong in ["left", ["right"], ["right", "left"], ["right", "centre", "behind"], 1]:
		assert_has(OrderCarriage.parse({"carried_by": "flag", "general_stands": wrong}), "error", str(wrong))
	assert_eq(OrderCarriage.block_of(OrderCarriage.Reading.RIDER, [RIGHT, RIGHT]),
			{"carried_by": "rider", "general_stands": "right"})


func test_each_side_can_have_its_own() -> void:
	var block: Dictionary = {"carried_by": "rider", "general_stands": ["behind", "centre"]}
	assert_eq(OrderCarriage.serialize(OrderCarriage.parse(block)), block)
	_deploy([500.0, 900.0, 1300.0], block, [500.0, 900.0, 1300.0].map(func(x: float) -> Dictionary:
			return {"team": 1, "type": "Infantry", "x": x, "y": 2200.0, "facing": [0, -1], "count": 24}))
	await _ticks(2)
	var with: Array = []
	for u: Unit in _battle._team_units(0) + _battle._team_units(1):
		if u.is_general:
			with.append([u.team, u.position.x])
	assert_eq(with, [[1, 900.0]], "only the enemy's is in the ranks, with the middle unit")


func test_the_menu_sets_where_he_stands() -> void:
	var was: int = Settings.general_stands
	var enemy_was: int = Settings.enemy_general_stands
	_deploy([500.0], {"carried_by": "rider"})
	_battle._hud._on_menu_id(_battle._hud.MENU_GENERAL_STANDS + CENTRE)
	assert_eq(Settings.general_stands, CENTRE)
	_battle._hud._on_menu_id(_battle._hud.MENU_ENEMY_GENERAL_STANDS + RIGHT)
	assert_eq([Settings.general_stands, Settings.enemy_general_stands], [CENTRE, RIGHT], "each by itself")
	Settings.general_stands = was
	Settings.enemy_general_stands = enemy_was


func test_he_is_drawn_where_he_stands() -> void:
	_deploy([500.0, 900.0], {"carried_by": "rider", "general_stands": "right"})
	await _ticks(3)
	assert_almost_eq(_battle._messengers.generals()[0].x, _battle._dispatch.posts[0].x, 0.01)
	assert_false(_battle._messengers.generals().has(1), "a side with no men has no general to show")
