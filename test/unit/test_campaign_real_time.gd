extends GutTest
## The campaign map in real time: the switch, orders by mouse, the clock that moves the armies, and a
## fight of a marching army that is fought out. CampaignMarches and RealTime have their own tests.

const CampaignScene = preload("res://scenes/Campaign.tscn")
const CampaignBattle = preload("res://scripts/campaign/CampaignBattle.gd")
const Army = preload("res://scripts/campaign/CampaignArmy.gd")
const MarchNews = preload("res://scripts/campaign/MarchNews.gd")

# Of the Gallic War: two Roman provinces side by side, and a Gallic one beside both.
const NARBONENSIS := 0
const CISALPINA := 5
const HELVETIA := 6


func before_each() -> void:
	CampaignBattle.clear()
	CampaignBattle.real_time = true


func after_each() -> void:
	CampaignBattle.clear()
	CampaignBattle.real_time = false
	Settings.set_fog_of_war_session(false)


func _scene() -> Node:
	var scene: Node = CampaignScene.instantiate()
	add_child_autofree(scene)
	await get_tree().process_frame
	return scene


func _said(scene: Node) -> String:
	return scene.get_node("CampaignHUD")._flash_label.text


## The player's only column, sent from Cisalpina to `to` by two clicks.
func _sent(map: Node, to: int) -> Dictionary:
	map._on_click(map._geo.centre(CISALPINA))
	map._on_click(map._geo.centre(to))
	return map._state.marches[0]


## Let `days` of the campaign go by, `a_day` seconds of ours each.
func _go_on(map: Node, days: float, a_day: float = 12.0) -> void:
	map._clock.set_paused(false)
	map._process(days * a_day)


func test_the_switch_changes_between_turns_and_real_time() -> void:
	CampaignBattle.real_time = false
	var scene: Node = await _scene()
	var hud: Node = scene.get_node("CampaignHUD")
	assert_true(hud._end_turn_button.visible)
	assert_string_starts_with(hud._turn_label.text, "Turn 1")
	hud.get_node("RealTime").button_pressed = true
	assert_true(CampaignBattle.real_time)
	assert_false(hud._end_turn_button.visible)
	assert_string_starts_with(hud._turn_label.text, "Rome")


func test_an_army_sets_out_and_arrives_as_the_clock_runs() -> void:
	var scene: Node = await _scene()
	var map: Node = scene.get_node("CampaignMap")
	map._state.make_peace(0, 1)
	var column: Dictionary = _sent(map, NARBONENSIS)
	assert_string_contains(_said(scene), "Your army sets out for Narbonensis")
	map._refresh_hud()
	assert_true(scene.get_node("CampaignHUD/RealTime").disabled, "no change while an army is on the march")
	map._process(60.0)
	assert_eq(column["gone_m"], 0.0, "the clock is paused")
	map._state.levy_rate = 0.0
	var before: int = map._state.army_of(NARBONENSIS)
	_go_on(map, MarchNews.days_left(column))
	assert_eq(map._state.army_of(NARBONENSIS), before + Army.strength(column["regiments"]))
	assert_eq(_said(scene), "Your army has joined the others in Narbonensis.")


func test_a_click_on_a_column_turns_it_back() -> void:
	var scene: Node = await _scene()
	var map: Node = scene.get_node("CampaignMap")
	map._state.make_peace(0, 1)
	var column: Dictionary = _sent(map, NARBONENSIS)
	_go_on(map, 2.0)
	map._on_click(MarchNews.place_of(column, map._geo.centre))
	assert_eq(column["to"], CISALPINA)
	assert_eq(_said(scene), "Your army turns back to Cisalpina, 2 day(s) away.")


func test_a_click_on_the_enemy_marches_on_him_and_settles_it_there() -> void:
	var scene: Node = await _scene()
	var map: Node = scene.get_node("CampaignMap")
	map._auto_resolve = true
	map._state.provinces[CISALPINA]["regiments"] = Army.raise(30)
	map._state.provinces[HELVETIA]["regiments"] = Army.raise(1)
	var column: Dictionary = _sent(map, HELVETIA)
	_go_on(map, MarchNews.days_left(column))
	assert_eq(map._state.owner_of(HELVETIA), 0)
	assert_string_contains(_said(scene), "Your army beat ")


func test_a_fight_of_ours_stops_the_clock_and_is_handed_to_the_battle() -> void:
	var map: Node = (await _scene()).get_node("CampaignMap")
	map._state.provinces[HELVETIA]["regiments"] = Army.raise(2)
	var column: Dictionary = _sent(map, HELVETIA)
	column["gone_m"] = column["length_m"]
	var due: Dictionary = map._settle_what_is_due()
	assert_same(due["column"], column, "it is the player's to fight")
	map._capture_clash(CISALPINA, HELVETIA, due)
	assert_eq(CampaignBattle.pending["attacker"], column["regiments"])
	assert_eq(CampaignBattle.pending["defender"], map._state.regiments_of(HELVETIA))
	assert_eq(CampaignBattle.pending["defender_name"], "Gallic Tribes")
	# The battle is won, and the campaign comes back.
	CampaignBattle.result = {"attacker_won": true, "attacker": Army.raise(3), "defender": [], "seconds": 300.0}
	var back: Node = await _scene()
	assert_eq(back.get_node("CampaignMap")._state.owner_of(HELVETIA), 0)
	assert_eq(back.get_node("CampaignMap")._state.marches, [])
	assert_string_contains(_said(back), "Your army beat Gallic Tribes at Helvetia")
	assert_false(CampaignBattle.active)


func test_a_foe_met_on_the_road_is_handed_to_the_battle_too() -> void:
	var map: Node = (await _scene()).get_node("CampaignMap")
	var ours: Dictionary = _sent(map, HELVETIA)
	var theirs: Dictionary = map._real_time.send(map._state, HELVETIA, CISALPINA)
	map._state.provinces[HELVETIA].merge({"country": "hills", "deployment_gap_m": 60.0}, true)
	ours["gone_m"] = ours["length_m"] * 0.6
	theirs["gone_m"] = theirs["length_m"] * 0.5
	map._capture_clash(CISALPINA, HELVETIA, map._settle_what_is_due())
	assert_eq(CampaignBattle.pending["defender"], theirs["regiments"])
	for of_the_province in ["river", "country", "deployment_gap_m"]:
		assert_false(CampaignBattle.pending.has(of_the_province), of_the_province)
	CampaignBattle.result = {"attacker_won": false, "attacker": Army.raise(1), "defender": Army.raise(2)}
	var back: Node = await _scene()
	assert_string_contains(_said(back), "Your army lost to Gallic Tribes on the road to Helvetia")
	assert_eq(back.get_node("CampaignMap")._state.marches[0]["to"], CISALPINA)


func test_a_war_declared_elsewhere_is_told_at_the_end_of_a_round() -> void:
	var scene: Node = await _scene()
	var map: Node = scene.get_node("CampaignMap")
	map._state.provinces[2]["regiments"] = Army.raise(60)
	map._state.make_peace(0, 1)
	map._on_click(map._geo.centre(CISALPINA))
	map._state.provinces[CISALPINA]["owner"] = 2
	_go_on(map, 10.0)
	assert_string_contains(_said(scene), "Gallic Tribes declares war on ")
	assert_eq(map._selected, -1, "what the player had chosen is no longer his")


func test_the_fog_hides_a_column_far_from_ours() -> void:
	var map: Node = (await _scene()).get_node("CampaignMap")
	Settings.set_fog_of_war_session(true)
	assert_false(map._is_in_sight({"faction": 1, "from": 3, "to": 4}))
	assert_true(map._is_in_sight({"faction": 1, "from": 2, "to": 3}), "it leaves a province in our sight")
	assert_string_ends_with(map.army_text({"seen": 1, "army": 3, "turn": 1}, false), "3 (earlier)")
