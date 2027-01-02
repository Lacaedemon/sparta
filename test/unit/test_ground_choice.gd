extends GutTest
## The player picks where a custom battle is fought: the kind of country, and how far apart the
## armies draw up.

const CustomMatchup = preload("res://scripts/CustomMatchup.gd")
const Faction = preload("res://scripts/Faction.gd")
const Replay = preload("res://scripts/Replay.gd")
const WorldScale = preload("res://scripts/WorldScale.gd")


func before_each() -> void:
	CustomMatchup.clear()


func after_each() -> void:
	CustomMatchup.clear()
	get_tree().paused = false


func _menu() -> Control:
	var menu: Control = load("res://scripts/PrebattleMenu.gd").new()
	add_child_autofree(menu)
	return menu


func _screen_of(menu: Control) -> PrebattleScreen:
	return menu.find_children("*", "PanelContainer", true, false)[0]


func _battle() -> Node2D:
	CustomMatchup.pending_team_0 = ["Spartan Hoplites"]
	CustomMatchup.pending_team_1 = ["Hastati"]
	var battle: Node2D = load("res://scenes/Battle.tscn").instantiate()
	add_child_autofree(battle)
	return battle


func test_left_alone_it_asks_for_nothing() -> void:
	var choice := GroundChoice.new()
	add_child_autofree(choice)
	assert_eq(choice.picked(), {})
	assert_eq(choice._gap.get_item_text(0), "18 m apart", "the usual distance is named too")


func test_every_kind_of_country_is_offered_by_its_name() -> void:
	var choice := GroundChoice.new()
	add_child_autofree(choice)
	for kind: String in Country.table()["countries"]:
		choice.pick(kind, 0.0)
		assert_eq(choice._country.text, Country.display_name(kind))
		assert_eq(choice.picked()["country"], kind)
		assert_true(choice.picked().has("country_seed"))


func test_ground_that_is_not_offered_leaves_it_as_usual() -> void:
	var choice := GroundChoice.new()
	add_child_autofree(choice)
	choice.pick("the moon", 7.0)
	assert_eq(choice.picked(), {})


func test_what_is_picked_reaches_the_battle() -> void:
	var menu := _menu()
	var ground: GroundChoice = _screen_of(menu).ground
	ground.pick("woods", 80.0)
	menu._arm_custom_matchup(["Spartan Hoplites"], ["Hastati"], Faction.NONE, Faction.NONE, ground.picked())
	var battle := _battle()
	assert_eq(battle.country, "woods")
	assert_almost_eq(battle.spawn_line_ys[1] - battle.spawn_line_ys[0], 80.0 * WorldScale.WU_PER_M, 0.01)
	assert_true(battle.terrain.any(func(t: Dictionary) -> bool: return t.get("ground", "") == "woods"))


func test_a_battle_begun_again_is_fought_over_the_same_ground() -> void:
	CustomMatchup.pending_ground = {"country": "marsh", "country_seed": 11, "deployment_gap_m": 40.0}
	var first: Array = _battle().terrain
	assert_false(first.is_empty())
	assert_eq(_battle().terrain, first)


func test_ground_picked_for_no_matchup_changes_no_battle() -> void:
	CustomMatchup.pending_ground = {"country": "marsh", "country_seed": 11, "deployment_gap_m": 40.0}
	assert_eq(CustomMatchup.ground(), {})
