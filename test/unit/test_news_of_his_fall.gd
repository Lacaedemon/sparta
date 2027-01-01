extends GutTest
## The news of a general's death, as it goes about among his men (NewsOfHisFall).

const BattleScene = preload("res://scenes/Battle.tscn")
const BattleMapRef = preload("res://scripts/BattleMap.gd")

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


## Blue blocks of 24 at `xs`, all facing down the screen, the general in the one on the right (the lowest x).
func _deploy(xs: Array, orders: Dictionary = {}) -> Array:
	_battle = BattleScene.instantiate()
	_battle.drill_mode = true
	var block: Dictionary = {"carried_by": "rider", "general_stands": "right"}
	block.merge(orders)
	var map: Dictionary = BattleMapRef.parse({"field": [0, 0, 3600, 1600], "terrain": [], "orders": block})
	_battle.field = map["field"]
	_battle.terrain = map["terrain"]
	_battle.order_carriage = map["orders"]
	_battle.scenario = xs.map(func(x: float) -> Dictionary:
			return {"team": 0, "type": "Infantry", "x": x, "y": 500.0, "facing": [0, 1], "count": 24, "morale": 60})
	add_child(_battle)
	return range(xs.size()).map(func(uid: int) -> Unit: return _battle.unit_by_uid(uid))


func _ticks(n: int) -> void:
	for i in range(n):
		await get_tree().physics_frame


func _kill_the_general(unit: Unit) -> void:
	unit._sim_soldier_hp[unit.general_man] = 0.0
	SoldierMelee.reap(unit, null)


func _told() -> Array:
	return _battle._news_of_fall.falls.get(0, {"told": {}})["told"].keys()


func test_his_comrades_have_it_at_once_and_the_rest_by_word_of_mouth() -> void:
	var units: Array = _deploy([500.0, 900.0, 1300.0, 3200.0])
	await _ticks(2)
	var before: Array = units.map(func(u: Unit) -> float: return u.morale)
	_kill_the_general(units[0])
	await _ticks(2)
	assert_eq(_told(), [0])
	assert_between(before[0] - units[0].morale, 25.0, 30.0, "they lose heart, for him and for a comrade lost")
	assert_gte(units[1].morale, before[1], "the next unit does not know yet")
	await _ticks(180)
	assert_eq(_told(), [0, 1], "a shout away from the first")
	await _ticks(200)
	assert_eq(_told(), [0, 1, 2], "and so on down the line")
	await _ticks(400)
	assert_eq(_told(), [0, 1, 2], "the last stands out of earshot")
	units[3].position = Vector2(1700, 500)
	_battle._carry_orders(0.016)
	assert_false(_battle._news_of_fall.falls.has(0), "once it comes near it is told, and nobody is left to tell")


func test_where_his_guard_died_with_him_the_nearest_hear_a_shout() -> void:
	var units: Array = _deploy([500.0, 900.0])
	await _ticks(2)
	var news := NewsOfHisFall.new()
	news.begin(0, Vector2(300, 500))
	assert_eq(news.step(0, units, _battle.order_carriage, 0.5), [], "nobody stands beside the place")
	assert_eq(news.step(0, units, _battle.order_carriage, 2.0), [])
	assert_eq(news.step(0, units, _battle.order_carriage, 0.5), [units[0]])


func test_men_in_flight_tell_it_too_and_lose_no_more_heart() -> void:
	var units: Array = _deploy([500.0, 900.0])
	await _ticks(2)
	units[0].state = Unit.State.ROUTING
	units[0].morale = 5.0
	var news := NewsOfHisFall.new()
	news.begin(0, units[0].position)
	assert_eq(news.step(0, units, _battle.order_carriage, 0.1), [units[0]])
	assert_eq(units[0].morale, 5.0)
	assert_eq(news.step(0, units, _battle.order_carriage, 5.0), [units[1]])
	assert_eq(news.step(0, units, _battle.order_carriage, 5.0), [], "the news is out")


func test_a_rewound_battle_has_the_news_where_it_was() -> void:
	var units: Array = _deploy([500.0, 900.0])
	await _ticks(2)
	_kill_the_general(units[0])
	await _ticks(2)
	var snap: Dictionary = _battle.capture_snapshot()
	var falls: Dictionary = _battle._news_of_fall.falls.duplicate(true)
	_battle._news_of_fall.falls.clear()
	_battle.restore_snapshot(snap)
	assert_eq(_battle._news_of_fall.falls, falls)


func test_how_much_heart_it_costs_is_set_by_the_map() -> void:
	var units: Array = _deploy([500.0], {"fall_shakes": 0.0})
	await _ticks(2)
	var before: float = units[0].morale
	_kill_the_general(units[0])
	await _ticks(2)
	assert_gt(units[0].morale, before - 5.0, "they lose a comrade and no more")
