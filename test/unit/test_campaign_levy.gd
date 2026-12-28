extends GutTest
## How the provinces of the campaign map raise new men.

const Army = preload("res://scripts/campaign/CampaignArmy.gd")
const Levy = preload("res://scripts/campaign/CampaignLevy.gd")
const State = preload("res://scripts/campaign/CampaignState.gd")

const US := 0
const FOE := 1


## Two provinces beside each other: ours with 2 regiments, the foe's with 4.
func _state() -> State:
	return State.new({"faction_names": ["Us", "Foe"], "provinces": [
			{"id": 0, "owner": US, "army": 2, "adj": [1]}, {"id": 1, "owner": FOE, "army": 4, "adj": [0]}]}, 1)


func _counts(regiments: Array) -> Array:
	return regiments.map(func(r: Dictionary) -> int: return r["count"])


func test_a_province_raises_a_share_of_its_first_army_and_a_conqueror_gets_less() -> void:
	assert_almost_eq(Levy.raised(Army.raise(4), true, 0.1), 0.4, 0.0001)
	assert_almost_eq(Levy.raised(Army.raise(4), false, 0.1), 0.2, 0.0001)
	assert_almost_eq(Levy.raised(Army.raise(4), false, 0.5, 0.1), 0.2, 0.0001, "both shares can be set")
	assert_eq(Levy.raised([], true), 0.0, "one that began with no army raises none")


func test_new_men_fill_worn_regiments_and_make_veterans_rawer() -> void:
	var worn: Array = [Army.regiment("Infantry", 60, 40.0, 0.9), Army.regiment("Archers", 45)]
	var after: Dictionary = Levy.join(worn, 0.75, Army.raise(1))
	assert_eq(_counts(after["regiments"]), [120, 67], "60 infantry are half a regiment, 22 archers a quarter")
	assert_almost_eq(after["regiments"][0]["morale"], 70.0, 0.0001, "half of them are in good heart")
	assert_almost_eq(after["regiments"][0]["training"], 0.7, 0.0001, "and half have an infantryman's first training")
	assert_lt(after["waiting"], 1.0 / 90, "less than one archer is left over")
	assert_eq(_counts(worn), [60, 45], "the army handed in is left as it was")


func test_men_wait_until_there_are_enough_for_a_regiment() -> void:
	var waiting := 0.0
	var army: Array = []
	var turns := 0
	while army.is_empty() and turns < 20:
		var after: Dictionary = Levy.join(army, waiting + 0.1, Army.raise(1))
		army = after["regiments"]
		waiting = after["waiting"]
		turns += 1
	assert_eq(turns, 10, "ten tenths")
	assert_eq(army, [Army.regiment("Spearmen")], "a full regiment of the type the province began with")
	assert_almost_eq(waiting, 0.0, 0.0001)


func test_new_regiments_take_the_types_of_the_first_army_in_turn() -> void:
	var s := State.new({"faction_names": ["Us", "Foe"], "provinces": [{"id": 0, "owner": US, "adj": [],
			"regiments": [Army.regiment("Infantry"), Army.regiment("Cavalry")]}]}, 1)
	s.levy_rate = 0.5
	var types: Array = []
	for i in range(3):
		s.provinces[0]["regiments"] = []   # each new one marches off
		s.end_turn()
		types.append(s.regiments_of(0)[0]["type"])
		s.end_turn()
		var back := State.new({"faction_names": ["Us", "Foe"], "provinces": [{"id": 0, "owner": US, "adj": [],
				"regiments": [Army.regiment("Infantry"), Army.regiment("Cavalry")]}]}, 1)
		back.restore(s.snapshot())
		s = back
	assert_eq(types, ["Infantry", "Cavalry", "Infantry"], "through a battle too")


func test_each_side_raises_its_men_at_the_end_of_its_own_turn() -> void:
	var s := _state()
	s.levy_rate = 0.1
	s.provinces[0]["regiments"] = [Army.regiment("Spearmen", 100)]
	s.provinces[1]["regiments"] = [Army.regiment("Spearmen", 100)]
	assert_eq(s.end_turn(), 28, "a fifth of a regiment of 140 joins")
	assert_eq([s.army_of(0), _counts(s.regiments_of(0)), _counts(s.regiments_of(1))], [1, [128], [100]])


func test_a_conquered_province_raises_men_for_its_new_holder_at_half_the_rate() -> void:
	var s := _state()
	s.levy_rate = 0.1
	s.provinces[1].merge({"owner": US, "regiments": [Army.regiment("Spearmen", 70)]}, true)
	s.end_turn()
	assert_eq(_counts(s.regiments_of(1)), [98], "half of two fifths of 140")


func test_men_still_waiting_and_the_rates_come_through_a_battle() -> void:
	var s := _state()
	s.provinces[0]["regiments"] = []
	s.levy_rate = 0.45
	s.levy_conquered = 0.2
	assert_eq(s.end_turn(), 0, "nobody joins yet")
	s.end_turn()
	var back := _state()
	back.restore(s.snapshot())
	assert_eq([back.levy_rate, back.levy_conquered], [0.45, 0.2])
	back.end_turn()
	assert_eq(back.army_of(0), 1, "nine tenths waited, and nine more tenths make one")
	assert_eq(s.army_of(0), 0, "the state it was taken from is its own")


func test_the_map_tells_the_player_how_many_men_joined() -> void:
	var scene: Node = load("res://scenes/Campaign.tscn").instantiate()
	add_child_autofree(scene)
	await get_tree().process_frame
	var map := scene.get_node("CampaignMap")
	map._state.levy_rate = 0.0
	map._on_end_turn()
	assert_false(map._hud._selection_label.text.contains("joined"), "nothing to tell")
	map._state.levy_rate = 1.0
	map._on_end_turn()
	assert_string_contains(map._hud._selection_label.text, "men joined your armies. Click one of your armies")
