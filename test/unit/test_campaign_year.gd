extends GutTest
## The time of year on the campaign map: the date, what the land grows in it, and the day a map's war
## begins on.

const State = preload("res://scripts/campaign/CampaignState.gd")
const Year = preload("res://scripts/campaign/CampaignYear.gd")
const Loader = preload("res://scripts/campaign/CampaignLoader.gd")
const Army = preload("res://scripts/campaign/CampaignArmy.gd")
const CampaignScene = preload("res://scenes/Campaign.tscn")
const CampaignBattle = preload("res://scripts/campaign/CampaignBattle.gd")


func after_each() -> void:
	CampaignBattle.clear()
	CampaignBattle.armies_eat = false


func _after(year: Year, days: int) -> String:
	for _day in range(days):
		year.pass_day()
	return year.label()


func test_the_days_go_by_from_month_to_month_and_year_to_year() -> void:
	var year := Year.new([3, 28])
	assert_eq(year.label(), "28 March")
	assert_eq(_after(year, 4), "1 April")
	assert_eq(_after(year, 274), "31 December")
	assert_eq(_after(year, 1), "1 January")
	assert_eq(_after(year, 58), "28 February")
	assert_eq(_after(year, 1), "1 March")


func test_the_months_make_an_average_year() -> void:
	var year := Year.new()
	assert_almost_eq(float(year.by_month.reduce(func(sum: float, n: float) -> float: return sum + n, 0.0)), 12.0, 1e-9)
	assert_eq(year.growth(), 0.7, "a war without a date begins in April")
	assert_eq(Year.new([7, 1]).growth(), 2.2, "the harvest")


func test_what_is_a_date() -> void:
	for date: Variant in [[1, 1], [12, 31], [2.0, 28.0]]:
		assert_true(Year.is_a_date(date), str(date))
	for date: Variant in [[0, 1], [13, 1], [2, 29], [4], "28 March", ["4", "1"], null]:
		assert_false(Year.is_a_date(date), str(date))


func test_a_map_gives_the_day_its_war_begins_on() -> void:
	assert_eq(State.new(Loader.load_map("res://data/campaigns/gallic_war.json")).year.label(), "28 March")
	assert_eq(State.new(Loader.load_map("res://data/campaigns/four_kingdoms.json")).year.label(), "1 April")
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/campaigns/gallic_war.json"))
	raw["begins"] = [2, 30]
	assert_eq(Loader.parse_map(raw), {}, "no such day")


## One province, with the army it began the war with and as many regiments again.
func _home(regiments: int, more: int, date: Array) -> State:
	var state := State.new({"faction_names": ["Us"], "begins": date, "provinces": [
			{"id": 0, "name": "Home", "owner": 0, "regiments": Army.raise(regiments, ["Infantry"]), "adj": []}]}, 1)
	state.regiments_of(0).append_array(Army.raise(more, ["Infantry"]))
	state.food.on = true
	return state


func _men_after(state: State, days: int) -> int:
	for _day in range(days):
		state.food.day(state)
	return Army.men(state.regiments_of(0))


func test_an_army_at_home_lives_through_the_winter() -> void:
	assert_eq(_men_after(_home(5, 0, [4, 1]), 730), 600)


func test_twice_as_many_live_off_the_harvest_but_not_through_the_spring() -> void:
	assert_eq(_men_after(_home(5, 5, [7, 1]), 90), 1200)
	assert_lt(_men_after(_home(5, 5, [3, 1]), 90), 1100)


func test_time_stands_still_while_armies_need_no_food() -> void:
	var state := _home(5, 0, [4, 1])
	state.food.on = false
	_men_after(state, 10)
	assert_eq(state.year.label(), "1 April")


func test_the_date_is_kept_through_a_battle() -> void:
	var state := _home(5, 0, [4, 1])
	_men_after(state, 40)
	var back := _home(5, 0, [4, 1])
	back.restore(state.snapshot())
	assert_eq(back.year.label(), "11 May")


func test_the_map_shows_the_date_while_armies_need_food() -> void:
	var scene: Node = CampaignScene.instantiate()
	add_child_autofree(scene)
	await get_tree().process_frame
	var hud: Node = scene.get_node("CampaignHUD")
	assert_eq(hud._turn_label.text.find("March"), -1)
	hud.get_node("ArmiesEat").button_pressed = true
	assert_string_ends_with(hud._turn_label.text, ", 28 March")
