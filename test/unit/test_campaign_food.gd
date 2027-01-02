extends GutTest
## Armies on the campaign map that need food: what the land gives, what they carry, what becomes of them
## without, what the computer's armies do about it, and what the player sees.

const State = preload("res://scripts/campaign/CampaignState.gd")
const Army = preload("res://scripts/campaign/CampaignArmy.gd")
const Command = preload("res://scripts/campaign/CampaignCommand.gd")
const Marches = preload("res://scripts/campaign/CampaignMarches.gd")
const QuickBattle = preload("res://scripts/campaign/CampaignQuickBattle.gd")
const FoodNews = preload("res://scripts/campaign/FoodNews.gd")
const RealTime = preload("res://scripts/campaign/RealTime.gd")
const CampaignScene = preload("res://scenes/Campaign.tscn")
const CampaignBattle = preload("res://scripts/campaign/CampaignBattle.gd")

const US := 0
const FOE := 1


func after_each() -> void:
	CampaignBattle.clear()
	CampaignBattle.armies_eat = false


## Provinces in a row, 0 up, each [owner, full regiments of foot]. Each grows 300 rations a day.
func _row(held: Array) -> State:
	var list: Array = []
	for id: int in held.size():
		list.append({"id": id, "name": "P%d" % id, "owner": held[id][0], "regiments": _foot(held[id][1]),
				"adj": [id - 1, id + 1].filter(func(n: int) -> bool: return n >= 0 and n < held.size())})
	var state := State.new({"faction_names": ["Us", "Foe"], "provinces": list}, 1)
	state.food.on = true
	state.food.feeds = 0.0
	state.food.arrives = 0.0   # nothing from home (test_campaign_supply)
	state.year.by_month = range(12).map(func(_m: int) -> float: return 1.0)   # no seasons
	return state


func _foot(n: int) -> Array:
	return Army.raise(n, ["Infantry"])


func _days(state: State, n: int) -> void:
	for _day in range(n):
		state.food.day(state)


func test_a_horse_eats_more_than_its_rider() -> void:
	var food := _row([[US, 1]]).food
	assert_eq(food.eaten([Army.regiment("Infantry")]), 120.0)
	assert_almost_eq(food.eaten([Army.regiment("Cavalry")]), 80.0 + 800.0 / 3.0, 0.01)


func test_nobody_eats_while_armies_need_no_food() -> void:
	var state := _row([[US, 20]])
	state.food.on = false
	_days(state, 100)
	assert_eq(Army.men(state.regiments_of(0)), 2400)
	assert_eq(FoodNews.of_an_army(state, 0), "")
	assert_eq(FoodNews.of_a_province(state, 0), "")


func test_the_land_feeds_a_small_army_for_good() -> void:
	var state := _row([[US, 2]])
	_days(state, 200)
	assert_eq(Army.men(state.regiments_of(0)), 240)
	assert_eq(state.food.lies_in(state, 0), 9000.0, "and stays full")
	assert_eq(FoodNews.of_an_army(state, 0), ", fed by the land")
	assert_eq(FoodNews.of_a_province(state, 0), "food 100%")


func test_a_large_army_eats_the_land_bare_then_its_packs_and_then_starves() -> void:
	var state := _row([[US, 10]])   # 1200 rations a day, 300 of them new
	assert_eq(state.food.lasts(state, state.regiments_of(0), 0), (9000.0 + 12000.0) / 900.0)
	_days(state, 9)
	assert_eq(state.food.lies_in(state, 0), 900.0)
	assert_eq(state.food.in_packs(state.regiments_of(0)), 10.0, "its packs still full")
	assert_eq(FoodNews.of_an_army(state, 0), ", food here for 14 days")
	_days(state, 14)
	assert_eq(Army.men(state.regiments_of(0)), 1200, "still whole")
	assert_eq(FoodNews.of_an_army(state, 0), ", no food left")
	_days(state, 2)
	assert_lt(Army.men(state.regiments_of(0)), 1200, "men leave")
	assert_lt(float(state.regiments_of(0)[0]["morale"]), 100.0, "and lose heart")
	assert_eq(FoodNews.of_the_hungry(state, FOE), "", "the foe's hunger is not told")
	assert_eq(state.food.ran_out, [], "and what is told of is forgotten")


func test_the_player_is_told_once_that_his_army_has_no_food_left() -> void:
	var state := _row([[US, 10]])
	_days(state, 30)
	assert_eq(FoodNews.of_the_hungry(state, US), "Your army at P0 has no food left. Its men lose heart and go home.")
	_days(state, 5)
	assert_eq(FoodNews.of_the_hungry(state, US), "")


func test_a_starving_army_is_gone_in_the_end_and_so_is_a_column() -> void:
	var state := _row([[US, 1], [US, 1]])
	state.food.least = 0.0
	Marches.set_out(state, 0, 1, 1000000.0)
	_days(state, 200)
	assert_eq(state.regiments_of(1), [])
	assert_eq(state.marches, [])


func test_an_army_fills_its_packs_again_where_there_is_food() -> void:
	var state := _row([[US, 2]])
	state.regiments_of(0)[0]["food"] = 0.0
	assert_eq(state.food.in_packs(state.regiments_of(0)), 5.0, "two regiments share")
	_days(state, 3)
	assert_eq(state.food.in_packs(state.regiments_of(0)), 8.0, "a day's food more each day")


func test_an_army_on_the_road_eats_first_of_the_one_province_then_of_the_other() -> void:
	var state := _row([[US, 10], [US, 0]])
	var column: Dictionary = Marches.set_out(state, 0, 1, 100000.0)
	_days(state, 1)
	assert_eq(state.food.lies_in(state, 0), 9000.0 - 1200.0)
	column["gone_m"] = 60000.0
	_days(state, 1)
	assert_eq(state.food.lies_in(state, 1), 9000.0 - 1200.0)


func test_a_fight_does_not_fill_the_packs() -> void:
	var army: Array = _foot(3)
	for r: Dictionary in army:
		r["food"] = 2.0
	var left: Dictionary = QuickBattle.fight(army, _foot(1), 1.0, 1.0)
	assert_eq(left["attacker"][0]["food"], 2.0)


func test_food_is_kept_through_a_battle() -> void:
	var state := _row([[US, 10]])
	_days(state, 5)
	var back := _row([[US, 10]])
	back.food.on = false
	back.restore(state.snapshot())
	assert_true(back.food.on)
	assert_eq(back.food.lies_in(back, 0), state.food.lies_in(state, 0))
	_days(state, 1)
	assert_ne(back.food.lies_in(back, 0), state.food.lies_in(state, 0), "a copy, not the same")


func test_a_computer_army_short_of_food_goes_where_there_is_more() -> void:
	var state := _row([[FOE, 0], [FOE, 10], [FOE, 1], [US, 1]])
	assert_eq(Command.seek_food(state, 1), Command.STAY, "there is enough yet")
	_days(state, 15)
	assert_eq(Command.seek_food(state, 1), 0, "to the province with nobody in it")
	state.food.on = false
	assert_eq(Command.seek_food(state, 1), Command.STAY)


func test_computer_armies_gather_only_where_they_can_live() -> void:
	var state := _row([[FOE, 10], [FOE, 11], [US, 1]])
	assert_eq(Command.gather(state, 0), Command.STAY, "21 regiments would eat that land bare in no time")
	state.food.on = false
	assert_eq(Command.gather(state, 0), 1)


func test_ten_days_go_by_in_a_turn_and_one_a_day_in_real_time() -> void:
	var state := _row([[US, 10], [FOE, 1]])
	state.end_turn()
	assert_eq(state.food.lies_in(state, 0), 9000.0, "not before all have had their turn")
	state.end_turn()
	assert_lt(state.food.lies_in(state, 0), 300.0)
	state = _row([[US, 10], [FOE, 1]])
	var real := RealTime.new(24, func(_a: int, _b: int) -> float: return 100000.0)
	for tick in range(1, 49):
		real.step(state, tick, US)
	assert_eq(state.food.lies_in(state, 0), 9000.0 - 2.0 * 900.0)


func test_the_switch_and_what_the_map_says() -> void:
	var scene: Node = CampaignScene.instantiate()
	add_child_autofree(scene)
	await get_tree().process_frame
	var map: Node = scene.get_node("CampaignMap")
	var hud: Node = scene.get_node("CampaignHUD")
	assert_false(map._state.food.on)
	hud.get_node("ArmiesEat").button_pressed = true
	assert_true(CampaignBattle.armies_eat)
	assert_true(map._state.food.on)
	map._on_click(map._geo.centre(0))
	assert_string_contains(hud._selection_label.text, "food here for" if map._state.food.lasts(map._state,
			map._state.regiments_of(0), 0) < INF else "fed by the land")
	map.queue_redraw()
	await get_tree().process_frame
	map._state.food.ran_out = [{"faction": 0, "id": 0}]
	map._tell_of_the_hungry()
	assert_string_contains(hud._flash_label.text, "has no food left")
