extends GutTest
## A plan made for the enemy's general before the battle: what it may hold (ModelPlan), and the battle that
## is fought by it, live and in the replay.

const PlannedBattles = preload("res://test/helpers/planned_battles.gd")
const PLAN := PlannedBattles.PLAN


func after_each() -> void:
	get_tree().paused = false
	Replay.forced_seed = -1
	Replay.reset()
	Replay.general_plan = {}


## The replay file must give back the very numbers the battle was fought by.
func test_every_number_he_may_name_comes_back_the_same_from_a_replay() -> void:
	var changed: Array = []
	for i in 1501:
		var fraction: float = 0.5 * i / 1500.0
		var plan: Dictionary = ModelPlan.checked(PLAN.merged(
				{"reserve_fraction": fraction, "reserve_commit_morale": fraction * 200.0}, true))
		var back: Dictionary = ModelPlan.checked(JSON.parse_string(JSON.stringify(plan)))
		if back["reserve_fraction"] != plan["reserve_fraction"] \
				or back["reserve_commit_morale"] != plan["reserve_commit_morale"]:
			changed.append(fraction)
	assert_eq(changed, [])


func test_a_whole_plan_is_taken_as_it_stands() -> void:
	assert_eq(ModelPlan.checked(PLAN.duplicate(true)), PLAN)
	assert_eq(ModelPlan.checked(JSON.parse_string(JSON.stringify(PLAN))), PLAN, "and back from a replay")


func test_a_plan_with_anything_wrong_in_it_is_refused_whole() -> void:
	for wrong: Dictionary in [{"plan": "ambush"}, {"plan": 3}, {"reserve_fraction": 0.9},
			{"reserve_fraction": -0.1}, {"reserve_fraction": "half"}, {"reserve_commit_morale": 101},
			{"pursue_routers": "no"}, {"skirmisher_screen": 1}, {"reserve_instructions": "none"},
			{"reserve_instructions": [{"when": "friends_surrounded", "go": "at_once"}]},
			{"reserve_instructions": [{"when": "it_rains", "go": "signal"}]},
			{"reserve_instructions": ["signal"]}, {"reason": 7}]:
		assert_eq(ModelPlan.checked(PLAN.merged(wrong, true)), {}, str(wrong))
	var told: Dictionary = PLAN["reserve_instructions"][0]
	assert_eq(ModelPlan.checked(PLAN.merged({"reserve_instructions": [told, told, told, told]}, true)), {})
	for key: String in ModelPlan.KEYS:
		var short: Dictionary = PLAN.duplicate(true)
		short.erase(key)
		assert_eq(ModelPlan.checked(short), {}, "without " + key)
	for nothing: Variant in [null, [], "defend", 4]:
		assert_eq(ModelPlan.checked(nothing), {})


func test_what_he_adds_of_his_own_is_dropped_and_a_long_reason_cut() -> void:
	var said: Dictionary = PLAN.merged({"march_to": [4, 5], "reason": "x".repeat(2000)}, true)
	var plan: Dictionary = ModelPlan.checked(said)
	assert_false(plan.has("march_to"))
	assert_eq(plan["reason"].length(), ModelPlan.LONGEST_REASON)


func test_his_plan_becomes_the_doctrine_the_general_fights_by() -> void:
	var defend: Dictionary = ModelPlan.doctrine(ModelPlan.checked(PLAN))
	assert_eq(defend["plans"], ["defend"] as Array[String])
	assert_almost_eq(defend["reserve_fraction"], 0.4, 0.0001)
	assert_almost_eq(defend["reserve_commit_morale_threshold"], 35.0, 0.0001)
	assert_false(defend["pursue_routers"])
	assert_true(defend["skirmisher_screen"])
	assert_eq(defend["reserve_instructions"], PLAN["reserve_instructions"])
	assert_eq(ModelPlan.doctrine({}), {}, "no plan, no doctrine")


func test_each_plan_he_can_name_is_the_one_the_general_follows() -> void:
	# Outnumbered two to one.
	var units: Array = PlannedBattles.line(self, 1, 2, 700.0) + PlannedBattles.line(self, 0, 4, 300.0)
	for named: String in ModelPlan.PLANS:
		var doctrine: Dictionary = ModelPlan.doctrine(ModelPlan.checked(
				PLAN.merged({"plan": named, "reserve_fraction": 0}, true)))
		assert_eq(General.decide_army(units.slice(0, 2), units, doctrine)["plan"], named)


## What a planner of an army in several lines answers: how many go in, and no share held back.
func _in_lines(first: Variant) -> Dictionary:
	var said: Dictionary = PLAN.merged({"lines_first": first, "plan": "advance_line"}, true)
	said.erase("reserve_fraction")
	return ModelPlan.checked(said)


func test_the_plan_of_an_army_in_lines_says_how_many_go_in_from_the_start() -> void:
	var army: Array = PlannedBattles.line(self, 1, 3, 700.0)
	for i in 3:
		army[i].line_index = i
	for first: int in [1, 2, 3, 7]:
		var plan: Dictionary = _in_lines(first)
		assert_eq(ModelPlan.checked(JSON.parse_string(JSON.stringify(plan))), plan, "and back from a replay")
		var decision: Dictionary = General.decide_army(army, army, ModelPlan.doctrine(plan))
		assert_eq(decision["active_units"], army.slice(0, first))
		assert_eq(decision["reserve_units"], army.slice(first))
	var one_by_one: Dictionary = General.decide_army(army, army, ModelPlan.doctrine(ModelPlan.checked(PLAN)))
	assert_eq(one_by_one["active_units"], army.slice(0, 1), "a plan that says nothing of lines")


func test_a_number_of_lines_that_is_none_is_refused() -> void:
	for wrong: Variant in [0, -1, "two", null, true]:
		assert_eq(_in_lines(wrong), {}, str(wrong))


func test_a_replay_fights_by_the_recorded_plan() -> void:
	Replay.general_plan = PLAN.duplicate(true)
	var state: Dictionary = {"seed": 4711, "general_plan": Replay.general_plan}
	var file: Dictionary = JSON.parse_string(JSON.stringify(preload("res://scripts/ReplayCodec.gd").encode(state)))
	assert_eq(preload("res://scripts/ReplayDecoder.gd").decode(file)["general_plan"], PLAN)
	Replay.mode = Replay.Mode.PLAYBACK
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	add_child_autofree(battle)
	assert_eq(battle._planned_doctrine["plans"], ["defend"] as Array[String])


func test_a_saved_battle_plays_back_as_it_was_fought() -> void:
	var states: Array = []
	Replay.forced_seed = 4711
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.general_plan = ModelPlan.checked(PLAN.merged({"plan": "advance_line", "reserve_fraction": 1.0 / 3.0,
			"reserve_commit_morale": 200.0 / 3.0}, true))
	add_child(battle)
	for playing_back: bool in [false, true]:
		if playing_back:
			battle = load("res://scenes/Battle.tscn").instantiate()
			add_child(battle)
		while battle._tick < 150:
			await get_tree().physics_frame
		states.append(PlannedBattles.state(battle))
		if not playing_back:
			var path: String = Replay.save("test", battle._tick)
			battle.free()
			assert_true(Replay.start_playback(path))
			DirAccess.remove_absolute(path)
	battle.free()
	assert_true(states[0] == states[1], "to the last man")


func test_a_battle_without_a_plan_writes_nothing_of_it_in_its_replay() -> void:
	var file: Dictionary = preload("res://scripts/ReplayCodec.gd").encode({"seed": 1, "general_plan": {}})
	assert_false(file.has("general_plan"))
	assert_eq(preload("res://scripts/ReplayDecoder.gd").decode(file)["general_plan"], {})
	Replay.general_plan = PLAN.duplicate(true)
	Replay.start_recording()
	assert_eq(Replay.general_plan, {}, "nor does the last battle's plan stay on")
