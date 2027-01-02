extends GutTest
## The fog of war on the campaign map: what a faction sees, what it remembers, and what it has
## never known (CampaignSight), and what the map shows the player of it.

const State = preload("res://scripts/campaign/CampaignState.gd")
const Sight = preload("res://scripts/campaign/CampaignSight.gd")
const Command = preload("res://scripts/campaign/CampaignCommand.gd")
const CampaignBattle = preload("res://scripts/campaign/CampaignBattle.gd")
const CampaignScene = preload("res://scenes/Campaign.tscn")

const US := 0
const FOE := 1

var _fog: bool


func before_each() -> void:
	CampaignBattle.clear()
	_fog = Settings.fog_of_war


func after_each() -> void:
	CampaignBattle.clear()
	Settings.set_fog_of_war_session(_fog)


## Five provinces in a row, 0 to 4, each [owner, full regiments of foot].
func _row(held: Array) -> State:
	var list: Array = []
	for id: int in held.size():
		list.append({"id": id, "owner": held[id][0], "army": held[id][1],
				"adj": [id - 1, id + 1].filter(func(n: int) -> bool: return n >= 0 and n < held.size())})
	return State.new({"faction_names": ["Us", "Foe"], "provinces": list}, 1)


func test_a_faction_sees_its_own_land_and_what_lies_beside_its_armies() -> void:
	var state := _row([[US, 0], [US, 2], [FOE, 3], [FOE, 4], [FOE, 5]])
	assert_true(Sight.sees(state, US, 0), "its own, with no army there")
	assert_true(Sight.sees(state, US, 2), "beside its army")
	assert_false(Sight.sees(state, US, 3), "two away")
	assert_true(Sight.sees(state, FOE, 1))
	assert_false(Sight.sees(state, FOE, 0))


func test_land_without_an_army_sees_nothing_beside_it() -> void:
	assert_false(Sight.sees(_row([[US, 0], [FOE, 3]]), US, 1))


func test_an_unseen_province_gives_away_neither_its_owner_nor_its_army() -> void:
	var state := _row([[US, 0], [US, 2], [FOE, 3], [FOE, 4], [FOE, 5]])
	assert_eq(state.sight.of(state, US, 4),
			{"seen": Sight.Seen.NEVER, "owner": Sight.NOBODY, "army": 0, "turn": 0})


func test_a_province_out_of_sight_is_remembered_as_it_was() -> void:
	var state := _row([[US, 0], [US, 2], [FOE, 3], [FOE, 4], [FOE, 5]])
	state.move_or_attack(1, 0)
	state.end_turn()
	state.move_or_attack(3, 2)
	var known: Dictionary = state.sight.of(state, US, 2)
	assert_eq(known, {"seen": Sight.Seen.BEFORE, "owner": FOE, "army": 3, "turn": 1})
	assert_eq(state.army_of(2), 7, "though another army has joined it since")


func test_who_loses_a_province_out_of_sight_learns_who_took_it() -> void:
	var state := _row([[US, 2], [US, 0], [US, 0], [US, 0], [FOE, 5]])
	state.end_turn()
	state.move_or_attack(4, 3)
	var known: Dictionary = state.sight.of(state, US, 3)
	assert_eq(known["owner"], FOE)
	assert_eq(known["seen"], Sight.Seen.BEFORE)


func test_an_army_lost_in_an_attack_leaves_word_of_the_foe() -> void:
	var state := _row([[US, 1], [FOE, 8], [FOE, 0]])
	state.resolve_attack(0, 1, {"attacker_won": false, "attacker": [],
			"defender": state.regiments_of(1).slice(0, 5)})
	assert_eq(state.sight.of(state, US, 1),
			{"seen": Sight.Seen.BEFORE, "owner": FOE, "army": 5, "turn": 1})


func test_a_battle_fought_out_does_not_wipe_the_memory() -> void:
	var held: Array = [[US, 0], [US, 2], [FOE, 3], [FOE, 4], [FOE, 5]]
	var state := _row(held)
	state.move_or_attack(1, 0)
	var back := _row([[US, 2], [US, 0], [FOE, 9], [FOE, 9], [FOE, 9]])
	back.restore(state.snapshot())
	assert_eq(back.sight.of(back, US, 2), state.sight.of(state, US, 2))
	assert_eq(back.sight.of(back, US, 2)["army"], 3)


func test_the_same_war_is_seen_the_same_way_twice() -> void:
	assert_eq(_twenty_turns(), _twenty_turns())


func _twenty_turns() -> Dictionary:
	var state := _row([[US, 3], [US, 2], [FOE, 1], [FOE, 2], [FOE, 3]])
	for turn in 20:
		for id: int in state.movable_provinces(state.current_faction):
			var to: int = Command.attack(state, id)
			if to != Command.STAY and state.can_move(id, to):
				state.move_or_attack(id, to)
		state.end_turn()
	return state.sight.snapshot()


func _scene(fog: bool) -> Node:
	Settings.set_fog_of_war_session(fog)
	var scene: Node = CampaignScene.instantiate()
	add_child_autofree(scene)
	await get_tree().process_frame
	return scene


func test_the_map_counts_the_provinces_that_the_player_has_never_seen() -> void:
	var map: Node = (await _scene(true)).get_node("CampaignMap")
	assert_string_contains(map._standings(), "unseen: ")
	Settings.set_fog_of_war_session(false)
	assert_false("unseen" in map._standings(), "with the fog off he knows them all")


func test_the_switch_on_the_map_turns_the_fog_on() -> void:
	var scene: Node = await _scene(false)
	var toggle: CheckButton = scene.get_node("CampaignHUD/FogOfWar")
	assert_false(toggle.button_pressed)
	watch_signals(scene.get_node("CampaignHUD"))
	toggle.button_pressed = true
	assert_true(Settings.fog_of_war)
	assert_signal_emitted(scene.get_node("CampaignHUD"), "fog_toggled")
	assert_string_contains(scene.get_node("CampaignMap")._standings(), "unseen: ")
	toggle.button_pressed = false


func test_the_map_marks_what_is_remembered_and_what_is_unknown() -> void:
	var map: GDScript = load("res://scripts/campaign/CampaignMap.gd")
	var red: Array = [Color.BLUE, Color.RED]
	var now := {"seen": Sight.Seen.NOW, "owner": FOE, "army": 3, "turn": 4}
	var before := now.merged({"seen": Sight.Seen.BEFORE}, true)
	var never := {"seen": Sight.Seen.NEVER, "owner": Sight.NOBODY, "army": 0, "turn": 0}
	assert_string_ends_with(map.army_text(now), " 3")
	assert_string_ends_with(map.army_text(before), " 3 (turn 4)")
	assert_string_ends_with(map.army_text(never), " ?")
	assert_eq(map.known_color(now, red), Color.RED)
	assert_eq(map.known_color(never, red, Color.GRAY), Color.GRAY)
	assert_eq(map.known_color(before, red, Color.GRAY, 0.5), Color.RED.lerp(Color.GRAY, 0.5))
