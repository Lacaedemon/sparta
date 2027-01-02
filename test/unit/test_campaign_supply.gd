extends GutTest
## Food that comes to an army from home: which provinces send it, what is lost on the road, what cuts it
## off, and how the map shows it.

const State = preload("res://scripts/campaign/CampaignState.gd")
const Army = preload("res://scripts/campaign/CampaignArmy.gd")
const Marches = preload("res://scripts/campaign/CampaignMarches.gd")
const Supply = preload("res://scripts/campaign/CampaignSupply.gd")
const FoodNews = preload("res://scripts/campaign/FoodNews.gd")
const CampaignScene = preload("res://scenes/Campaign.tscn")
const CampaignBattle = preload("res://scripts/campaign/CampaignBattle.gd")

const US := 0
const FOE := 1


func after_each() -> void:
	CampaignBattle.clear()
	CampaignBattle.armies_eat = false


## Provinces in a row, 0 up, each [owner, full regiments of foot, each 120 men]. Each grows 300 rations a
## day, and half a load is lost on a road.
func _row(held: Array) -> State:
	var list: Array = []
	for id: int in held.size():
		list.append({"id": id, "name": "P%d" % id, "owner": held[id][0], "regiments": _foot(held[id][1]),
				"adj": [id - 1, id + 1].filter(func(n: int) -> bool: return n >= 0 and n < held.size())})
	var state := State.new({"faction_names": ["Us", "Foe"], "provinces": list}, 1)
	state.food.on = true
	state.food.feeds = 0.0
	state.food.arrives = 0.5
	state.year.by_month = range(12).map(func(_m: int) -> float: return 1.0)
	return state


func _foot(n: int) -> Array:
	return Army.raise(n, ["Infantry"])


func _days(state: State, n: int) -> void:
	for _day in range(n):
		state.food.day(state)


func test_a_province_sends_what_its_own_army_leaves() -> void:
	var state := _row([[US, 0], [US, 1], [US, 5]])
	assert_eq(Supply.spare(state, 0), 300.0)
	assert_eq(Supply.spare(state, 1), 180.0)
	assert_eq(Supply.spare(state, 2), 0.0)
	assert_eq(Supply.inflow(state, US, 2), 0.5 * 180.0 + 0.25 * 300.0)


func test_what_comes_from_home_keeps_an_army_for_good() -> void:
	var state := _row([[US, 0], [US, 0], [US, 4]])   # 480 rations a day, of which 300 grow there
	assert_eq(FoodNews.of_an_army(state, 2), ", fed from home")
	_days(state, 100)
	assert_eq(Army.men(state.regiments_of(2)), 480)
	assert_eq(state.food.lies_in(state, 2), 9000.0, "and it draws nothing from the land's stock")
	assert_eq(FoodNews.of_an_army(_row([[US, 0], [US, 1]]), 1), ", fed by the land")


func test_the_days_that_food_lasts_hold_good() -> void:
	var state := _row([[US, 0], [US, 10]])   # 1200 a day, 300 grown and 150 sent
	assert_eq(state.food.lasts(state, state.regiments_of(1), 1), 21000.0 / 750.0)
	_days(state, 27)
	assert_eq(Army.men(state.regiments_of(1)), 1200)
	_days(state, 2)
	assert_lt(Army.men(state.regiments_of(1)), 1200)


func test_the_roads_that_carry_something() -> void:
	assert_eq(FoodNews.supply_roads(_row([[US, 0], [US, 4], [US, 4]]), 2), [[0, 1], [1, 2]], "through a province that sends nothing")
	assert_eq(FoodNews.supply_roads(_row([[US, 4], [US, 0], [US, 4]]), 2), [[1, 2]], "none from beyond the last that sends")
	assert_eq(FoodNews.supply_roads(_row([[US, 0], [US, 1]]), 1), [], "the land feeds it")


func test_two_armies_share_what_one_province_sends() -> void:
	var state := _row([[US, 10], [US, 0], [US, 10]])
	_days(state, 1)
	assert_eq(state.food.lies_in(state, 0), 9000.0 + 300.0 + 150.0 - 1200.0, "the first has all of it")
	assert_eq(state.food.lies_in(state, 2), 9000.0 + 300.0 - 1200.0, "and nothing is left for the other")


func test_a_foe_between_cuts_an_army_off() -> void:
	assert_eq(Supply.sources(_row([[US, 0], [FOE, 1], [US, 4]]), US, 2), [])
	var state := _row([[US, 0], [US, 0], [US, 4]])
	assert_eq(Supply.sources(state, US, 2).size(), 2)
	state.marches.append({"faction": FOE, "regiments": _foot(1), "from": 1, "to": 0, "length_m": 1.0e6, "gone_m": 0.0})
	assert_eq(Supply.sources(state, US, 2).size(), 1, "his army on a road closes that road")
	state.make_peace(US, FOE)
	assert_eq(Supply.sources(state, US, 2).size(), 2, "one at peace does not")


func test_an_army_on_the_road_into_a_foes_country_is_fed_from_behind() -> void:
	var state := _row([[US, 0], [US, 4], [FOE, 0]])
	var column: Dictionary = Marches.set_out(state, 1, 2, 1.0e6)
	column["gone_m"] = 0.6e6
	_days(state, 1)
	assert_eq(state.food.lies_in(state, 1), 8700.0)
	assert_eq(state.food.lies_in(state, 2), 9000.0 - 480.0 + 180.0)


func test_the_map_draws_the_roads_that_food_comes_by() -> void:
	CampaignBattle.armies_eat = true
	var scene: Node = CampaignScene.instantiate()
	add_child_autofree(scene)
	await get_tree().process_frame
	var map: Node = scene.get_node("CampaignMap")
	map._state.regiments_of(5).append_array(_foot(20))
	map._on_click(map._geo.centre(5))
	await get_tree().process_frame
	await get_tree().process_frame
	assert_string_contains(scene.get_node("CampaignHUD")._selection_label.text, "food here for")
