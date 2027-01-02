extends GutTest
## How an AI faction's armies move on the campaign map: attack what they expect to beat, or march
## to join their strongest army.

const Command = preload("res://scripts/campaign/CampaignCommand.gd")
const State = preload("res://scripts/campaign/CampaignState.gd")

const US := 0
const FOE := 1
const NEUTRAL := 2


## A state of the given provinces: id -> [owner, full regiments of foot, the ids beside it].
func _state(provinces: Dictionary, peace: Array = []) -> State:
	var list: Array = []
	for id: int in provinces:
		list.append({"id": id, "owner": provinces[id][0], "army": provinces[id][1], "adj": provinces[id][2]})
	return State.new({"faction_names": ["Us", "Foe", "Neutral"], "provinces": list, "peace": peace}, 1)


func test_attacks_the_weakest_foe_it_expects_to_beat() -> void:
	var state := _state({0: [US, 6, [1, 2]], 1: [FOE, 3, [0]], 2: [FOE, 2, [0]]})
	assert_true(state.expects_to_take(0, 1), "precondition: it could take either")
	assert_eq(Command.attack(state, 0), 2)


func test_does_not_attack_a_stronger_foe_or_a_faction_at_peace() -> void:
	var state := _state({0: [US, 2, [1, 2]], 1: [FOE, 6, [0]], 2: [NEUTRAL, 0, [0]]}, [[US, NEUTRAL]])
	assert_eq(Command.attack(state, 0), Command.STAY)


func test_marches_by_the_shortest_way_to_the_strongest_army_that_faces_a_foe() -> void:
	# 0 reaches the front at 3 by 1, or the long way round by 4 and 5.
	var state := _state({0: [US, 1, [4, 1]], 1: [US, 0, [0, 3]], 3: [US, 4, [1, 5, 9]],
			4: [US, 0, [0, 5]], 5: [US, 0, [4, 3]], 9: [FOE, 8, [3]]})
	assert_eq(Command.gather(state, 0), 1)
	assert_eq(Command.gather(state, 1), 3, "and from there it joins the army")


func test_the_army_that_the_others_join_waits_for_them() -> void:
	var state := _state({0: [US, 1, [1]], 1: [US, 4, [0, 9]], 9: [FOE, 8, [1]]})
	assert_eq(Command.gather(state, 1), Command.STAY)


func test_a_stronger_army_with_no_foe_beside_it_comes_to_the_front() -> void:
	var state := _state({0: [US, 5, [1]], 1: [US, 1, [0, 9]], 9: [FOE, 20, [1]]})
	assert_eq(Command.gather(state, 0), 1)


func test_does_not_march_through_the_country_of_others() -> void:
	var state := _state({0: [US, 1, [1]], 1: [NEUTRAL, 0, [0, 2]], 2: [US, 4, [1, 9]], 9: [FOE, 8, [2]]},
			[[US, NEUTRAL]])
	assert_eq(Command.gather(state, 0), Command.STAY)


func test_stays_when_no_army_of_its_faction_faces_a_foe() -> void:
	var state := _state({0: [US, 1, [1]], 1: [US, 4, [0, 2]], 2: [NEUTRAL, 1, [1]]}, [[US, NEUTRAL]])
	assert_eq(Command.gather(state, 0), Command.STAY)


func test_on_the_map_two_armies_too_weak_alone_join_and_then_attack() -> void:
	var scene: Node = load("res://scenes/Campaign.tscn").instantiate()
	add_child_autofree(scene)
	await get_tree().process_frame
	var map := scene.get_node("CampaignMap")
	map._state = _state({0: [US, 3, [1]], 1: [US, 3, [0, 9]], 9: [FOE, 4, [1]]})
	var state: State = map._state
	assert_false(state.expects_to_take(1, 9), "precondition: one army alone would lose")
	map._run_enemy_ai()
	assert_eq([state.army_of(0), state.army_of(1), state.owner_of(9)], [0, 6, FOE], "they join")
	state.end_turn()
	state.end_turn()
	state.end_turn()
	map._run_enemy_ai()
	assert_eq(state.owner_of(9), US, "and take the province together")


## Two provinces with a river between them, `ours` and `theirs` full regiments of foot in them.
func _over_a_river(ours: int, theirs: int, attack_seed: int = 1) -> State:
	return State.new({"faction_names": ["Us", "Foe"], "provinces": [
			{"id": 0, "owner": US, "army": ours, "adj": [1, 2]}, {"id": 1, "owner": FOE, "army": theirs, "adj": [0]},
			{"id": 2, "owner": FOE, "army": theirs, "adj": [0]}],
			"rivers": [{"name": "Rhine", "between": [[1, 0]], "course": []}]}, attack_seed)


func test_an_army_that_would_win_on_open_ground_does_not_attack_over_a_river() -> void:
	var state := _over_a_river(5, 4)
	assert_true(state.expects_to_take(0, 2), "on open ground")
	assert_false(state.expects_to_take(0, 1), "over the river")
	assert_eq(Command.attack(state, 0), 2)
	assert_true(_over_a_river(12, 4).expects_to_take(0, 1), "enough men win the fords all the same")


func test_a_battle_over_a_river_costs_the_attacker_more_and_the_defender_less() -> void:
	var open: Dictionary = _over_a_river(4, 4).move_or_attack(0, 2)
	var river: Dictionary = _over_a_river(4, 4).move_or_attack(0, 1)
	assert_lt(river["attacker_men"], open["attacker_men"], "with the same luck")
	assert_gt(river["defender_men"], open["defender_men"])


func test_what_a_river_is_worth_can_be_set() -> void:
	var state := _over_a_river(5, 4)
	state.quick_battle_figures.over_a_river = 1.0
	assert_true(state.expects_to_take(0, 1))
