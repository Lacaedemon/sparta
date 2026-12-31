extends GutTest
## A model that plans for the enemy's general once before the battle: what he is told (GeneralsBrief), what
## is asked for (ModelPlan.question), how he is asked (ModelGeneral, CommandRun), and the battle that waits
## for him. test_plan_before_battle.gd has what a plan may hold and how it is fought by. No test calls a
## real model: a small shell script stands in for Claude Code.

const BattleScript = preload("res://scripts/Battle.gd")
const PlannedBattles = preload("res://test/helpers/planned_battles.gd")
const PLAN := PlannedBattles.PLAN
const SUBSCRIBED := '{"loggedIn": true, "authMethod": "claude.ai", "subscriptionType": "max"}'
const MOST_MS := 10000

var _got: Array = []


func before_each() -> void:
	_got = []


func after_each() -> void:
	get_tree().paused = false
	Replay.forced_seed = -1
	Replay.reset()
	Replay.general_plan = {}


func _answer(plan: Variant, before: String = "", after: String = "") -> String:
	return JSON.stringify({"is_error": false, "result": before + JSON.stringify(plan) + after})


## A stand-in for Claude Code: says `sign_in` when asked about the sign-in and `answer` when asked a
## question, and keeps a note of how it was called.
func _stand_in(sign_in: String, answer: String, before_answer: String = "") -> String:
	var dir: String = ProjectSettings.globalize_path("user://model_general_test")
	DirAccess.make_dir_recursive_absolute(dir)
	for said in {"sign_in": sign_in, "answer": answer, "called": ""}.keys():
		FileAccess.open(dir.path_join(said), FileAccess.WRITE).store_string(
				{"sign_in": sign_in, "answer": answer, "called": ""}[said])
	var path: String = dir.path_join("claude")
	FileAccess.open(path, FileAccess.WRITE).store_string("""#!/bin/sh
cd "%s"
echo "$1 key=$ANTHROPIC_API_KEY" >> called
if [ "$1" = auth ]; then cat sign_in; exit; fi
printf '%%s\\n' "$@" > asked
%s
cat answer
""" % [dir, before_answer])
	OS.execute("chmod", ["+x", path])
	return path


func _said_to(note: String) -> String:
	return FileAccess.get_file_as_string("user://model_general_test/" + note)


func _general(command: String) -> ModelGeneral:
	var general := ModelGeneral.new()
	general.command = command
	general.planned.connect(func(plan: Dictionary, why_not: String) -> void: _got.append([plan, why_not]))
	return general


func _asked(command: String) -> void:
	var general: ModelGeneral = _general(command)
	add_child_autofree(general)
	general.ask("What is your plan?")
	await _until_answered()


func _until_answered() -> void:
	var from: int = Time.get_ticks_msec()   # by the clock, as he counts it: a test run's frames go by faster
	while _got.is_empty() and Time.get_ticks_msec() - from < MOST_MS:
		await get_tree().create_timer(0.02).timeout


func _no_shell() -> bool:
	if OS.get_name() == "Windows":
		pending("the stand-in for Claude Code is a shell script")
		return true
	return false


# --- What he is told ---

func test_he_is_told_of_his_army_the_foe_and_the_ground_as_he_sees_them() -> void:
	var own: Array = PlannedBattles.line(self, 1, 3, 800.0)
	var foes: Array = PlannedBattles.line(self, 0, 3, 400.0)
	foes[2].is_cavalry = true
	var brief: String = GeneralsBrief.written(1, foes + own, [
			{"rect": Rect2(0, 700, 200, 200), "type": "forest", "kind": "slow"},
			{"rect": Rect2(600, 500, 200, 50), "type": "hill", "kind": "block"}], [])
	assert_string_contains(brief, "- Own 0: 60 foot, morale 100, to your left")
	assert_string_contains(brief, "- Own 1: 60 foot, morale 100, in the middle")
	assert_string_contains(brief, "- Own 2: 60 foot, morale 100, to your right")
	assert_string_contains(brief, "about 20 m off")
	assert_string_contains(brief, "- Foe 0: 60 foot, morale 100, ahead and to your left")
	assert_string_contains(brief, "- Foe 1: 60 foot, morale 100, ahead\n")
	assert_string_contains(brief, "- Foe 2: 60 horse, morale 100, ahead and to your right")
	assert_string_contains(brief, "- forest to your left.")
	assert_string_contains(brief, "- hill, which nobody can cross, ahead.")
	assert_lt(brief.find("Own 0"), brief.find("Own 1"), "in the order the reserve is taken from")


func test_left_and_right_are_his_own_whichever_way_he_faces() -> void:
	var foes: Array = PlannedBattles.line(self, 0, 2, 300.0)
	var brief: String = GeneralsBrief.written(0, foes, [], [])
	assert_string_contains(brief, "- Foe 0: 60 foot, morale 100, to your right")
	assert_string_contains(brief, "You cannot see the enemy yet.")
	assert_string_contains(brief, "- open everywhere.")


func test_what_lies_behind_him_and_a_river_are_told_too() -> void:
	var river := River.new()
	river.rect = Rect2(0, 1100, 2000, 100)
	river.fords = [{"from": 1.0, "to": 2.0, "depth": 0.5}]
	var shooters: Array = PlannedBattles.line(self, 1, 1, 800.0)
	shooters[0].is_ranged = true
	var riders: Array = PlannedBattles.line(self, 1, 1, 800.0)
	riders[0].is_ranged = true
	riders[0].is_cavalry = true
	var brief: String = GeneralsBrief.written(1, shooters + riders, [], [river])
	assert_string_contains(brief, "60 horse who shoot")
	assert_string_contains(brief, "60 foot who shoot")
	assert_string_contains(brief, "- a river behind you and to your right, with 1 ford(s).")


func test_the_question_holds_the_brief_and_every_word_he_may_use() -> void:
	var question: String = ModelPlan.question("THE BRIEF")
	for word: String in ["THE BRIEF"] + ModelPlan.PLANS + ModelPlan.KEYS + FoeComeRound.EVENTS \
			+ StandingInstructions.WAYS:
		assert_string_contains(question, word)
	assert_false(question.contains("%"), "every blank is filled in")
	assert_false(question.contains(ModelPlan.LINES_FIRST), "his army is in one line")


func test_a_general_with_his_army_in_lines_is_told_so_and_asked_how_many_go_in() -> void:
	var question: String = ModelPlan.question("THE BRIEF", 3)
	assert_string_contains(question, "how many of your 3 lines go in from the start, 1 to 3")
	assert_false(question.contains("reserve_fraction"))
	assert_false(question.contains("%"))
	var army: Array = PlannedBattles.line(self, 1, 2, 800.0)
	assert_false(GeneralsBrief.written(1, army, [], []).contains("in line"), "one line needs no telling")
	army[1].line_index = 1
	assert_string_contains(GeneralsBrief.written(1, army, [], []), "to your right, in line 2 from the front")


# --- How he is asked ---

func test_a_subscribers_claude_code_is_asked_and_its_plan_taken() -> void:
	if _no_shell():
		return
	await _asked(_stand_in(SUBSCRIBED, _answer(PLAN, "```json\n", "\n```")))
	assert_eq(_got, [[PLAN, ""]])
	var asked: String = _said_to("asked")
	assert_string_contains(asked, "What is your plan?")
	assert_string_contains(asked, "--tools\n\n", "he is given no tools")
	assert_string_contains(asked, "--safe-mode")
	assert_false(asked.contains("--model"), "the player's own choice of model stands")


func test_the_caller_may_name_the_model() -> void:
	if _no_shell():
		return
	var general: ModelGeneral = _general(_stand_in(SUBSCRIBED, _answer(PLAN)))
	general.model = "haiku"
	add_child_autofree(general)
	general.ask("?")
	await _until_answered()
	assert_string_contains(_said_to("asked"), "--model\nhaiku")


func test_no_question_is_put_unless_a_subscription_pays() -> void:
	if _no_shell():
		return
	for sign_in: String in ['{"loggedIn": false, "authMethod": "none"}',
			'{"loggedIn": true, "authMethod": "api_key"}', '{"loggedIn": true, "authMethod": "oauth_token"}',
			'{"loggedIn": true, "authMethod": "claude.ai", "subscriptionType": null}',
			'{"loggedIn": true, "authMethod": "claude.ai"}', '{"loggedIn": true, "authMethod": "third_party"}',
			"unknown command"]:
		_got = []
		await _asked(_stand_in(sign_in, _answer(PLAN)))
		assert_eq(_got, [[{}, "Claude Code is not signed in with a Claude subscription"]], sign_in)
		assert_eq(_said_to("called").count("\n"), 1, "it was asked how it is signed in, and no more")


func test_a_key_that_is_paid_by_use_is_kept_from_it_and_put_back() -> void:
	if _no_shell():
		return
	var had: String = OS.get_environment("ANTHROPIC_API_KEY")
	OS.set_environment("ANTHROPIC_API_KEY", "a-key")
	await _asked(_stand_in(SUBSCRIBED, _answer(PLAN)))
	assert_eq(_said_to("called"), "auth key=\n-p key=\n")
	assert_eq(OS.get_environment("ANTHROPIC_API_KEY"), "a-key")
	if had == "":
		OS.unset_environment("ANTHROPIC_API_KEY")
	else:
		OS.set_environment("ANTHROPIC_API_KEY", had)


func test_an_answer_that_is_no_plan_leaves_him_without_one() -> void:
	if _no_shell():
		return
	for case: Array in [[_answer("I would rather not."), "the answer was not a plan"],
			[_answer(PLAN.merged({"plan": "flee"}, true)), "the answer was not a plan"],
			['{"is_error": true, "result": "limit reached"}', "Claude Code gave no answer"],
			["", "Claude Code gave no answer"]]:
		_got = []
		await _asked(_stand_in(SUBSCRIBED, case[0]))
		assert_eq(_got, [[{}, case[1]]], str(case[0]))


func test_a_machine_without_claude_code_goes_without() -> void:
	await _asked("/nowhere/claude")
	assert_eq(_got, [[{}, "Claude Code was not found on this computer, or could not be started"]])


func test_a_claude_code_that_fails_without_a_word_is_not_called_missing() -> void:
	if _no_shell():
		return
	await _asked(_stand_in("", ""))
	assert_eq(_got, [[{}, "Claude Code did not say how it is signed in"]])


func test_he_is_not_waited_for_beyond_the_players_patience() -> void:
	if _no_shell():
		return
	var general: ModelGeneral = _general(_stand_in(SUBSCRIBED, _answer(PLAN), "exec sleep 60"))
	general.patience_s = 0.5
	add_child_autofree(general)
	general.ask("?")
	await _until_answered()
	assert_eq(_got, [[{}, "no plan came in time"]])
	await get_tree().create_timer(0.2).timeout
	assert_eq(_got.size(), 1, "and nothing more is heard")


func test_slow_motion_does_not_stretch_the_wait() -> void:
	if _no_shell():
		return
	var general: ModelGeneral = _general(_stand_in(SUBSCRIBED, _answer(PLAN), "exec sleep 60"))
	general.patience_s = 0.5
	add_child_autofree(general)
	Engine.time_scale = 0.05
	var from: int = Time.get_ticks_msec()
	general.ask("?")
	while _got.is_empty() and Time.get_ticks_msec() - from < MOST_MS:
		await get_tree().process_frame
	Engine.time_scale = 1.0
	assert_eq(_got, [[{}, "no plan came in time"]])


func test_a_player_who_has_claude_code_say_all_it_does_is_answered_too() -> void:
	if _no_shell():
		return
	await _asked(_stand_in(SUBSCRIBED, '[{"type": "system", "subtype": "init"}, %s]' % _answer(PLAN)))
	assert_eq(_got, [[PLAN, ""]])


func test_a_program_that_never_stops_talking_is_stopped() -> void:
	if _no_shell():
		return
	var run := CommandRun.new()
	run.most_said = 3000000
	assert_true(run.start(_stand_in("", "", "exec yes"), ["-p"]))
	var pid: int = run._pid
	var from: int = Time.get_ticks_msec()
	while not run.finished() and Time.get_ticks_msec() - from < MOST_MS:
		await get_tree().process_frame
	assert_between(run._said.size(), run.most_said, run.most_said + CommandRun.CHUNK * CommandRun.CHUNKS_A_LOOK)
	assert_eq(run._pid, -1)
	assert_ne(OS.execute("sh", ["-c", "kill -0 %d 2>/dev/null" % pid]), 0, "it is gone")


func test_on_windows_an_empty_argument_and_quote_marks_come_through() -> void:
	assert_eq(CommandRun.for_windows(["--tools", "", 'say "defend" now']),
			PackedStringArray(["--tools", '""', 'say \\"defend\\" now']))


func test_a_long_answer_is_read_to_its_end() -> void:
	if _no_shell():
		return
	await _asked(_stand_in(SUBSCRIBED, _answer(PLAN, "x".repeat(300000))))
	assert_eq(_got, [[PLAN, ""]])


# --- The battle ---

func _battle(planner: ModelGeneral) -> Node:
	Replay.forced_seed = 4711
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.model_general = planner != null
	battle.planner = planner
	add_child_autofree(battle)
	return battle


func _steps(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


func test_no_model_is_asked_unless_the_player_chose_it() -> void:
	assert_false(Settings.model_general, "off as shipped")
	assert_false(BattleScript.model_is_wanted(false, "x11"))
	assert_true(BattleScript.model_is_wanted(true, "x11"))
	assert_false(BattleScript.model_is_wanted(true, "headless"), "nobody is there to wait")
	assert_false(BattleScript.model_is_wanted(false, "headless"))


func test_a_battle_nobody_set_up_goes_by_the_setting_and_not_without_a_screen() -> void:
	var before: bool = Settings.model_general
	Settings.model_general = true
	Replay.forced_seed = 4711
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	Settings.model_general = before
	assert_eq(battle.model_general, DisplayServer.get_name() != "headless")
	battle.free()


func test_a_program_is_found_where_it_is_usually_put() -> void:
	if _no_shell():
		return
	var path: String = _stand_in(SUBSCRIBED, _answer(PLAN))
	var other: String = path.get_base_dir().path_join("general_of_no_other_name")
	OS.execute("cp", [path, other])
	assert_eq(CommandRun.where("general_of_no_other_name", ["/nowhere", path.get_base_dir()]), other)
	assert_eq(CommandRun.where("general_of_no_other_name", []), "", "it is nowhere")
	assert_true(CommandRun.where("sh", []).ends_with("/sh"), "in the PATH first")
	assert_eq(CommandRun.where(path, []), path)
	DirAccess.remove_absolute(other)


func test_the_model_is_not_told_of_the_players_folder() -> void:
	if _no_shell():
		return
	await _asked(_stand_in(SUBSCRIBED, _answer(PLAN)))
	assert_string_contains(_said_to("asked"), "--system-prompt\n" + ModelGeneral.ROLE)


func test_the_battle_waits_for_the_plan_and_fights_by_it() -> void:
	if _no_shell():
		return
	var battle: Node = _battle(_general(_stand_in(SUBSCRIBED, _answer(PLAN))))
	assert_true(get_tree().paused)
	await _until_answered()
	assert_false(get_tree().paused)
	assert_eq(battle._planned_doctrine["plans"], ["defend"] as Array[String])
	assert_eq(Replay.general_plan, PLAN)
	assert_string_contains(_said_to("asked"), "Your army, in order:")
	await _steps(5)
	assert_gt(battle._tick, 0)
	assert_eq(battle._standing_instructions.told.size(), 2, "his two reserves have been told what to watch for")


func test_a_battle_that_waited_runs_as_one_given_the_same_plan() -> void:
	if _no_shell():
		return
	var plan: Dictionary = PLAN.merged({"plan": "advance_line"}, true)
	var states: Array = []
	for waits: bool in [true, false]:
		_got = []
		Replay.forced_seed = 4711
		var battle: Node = load("res://scenes/Battle.tscn").instantiate()
		battle.model_general = waits
		if waits:
			battle.planner = _general(_stand_in(SUBSCRIBED, _answer(plan)))
		else:
			battle.general_plan = plan
		add_child(battle)
		if waits:
			assert_eq(battle.get_children().filter(func(c: Node) -> bool: return c is MenInWaiting).size(), 1)
			await _until_answered()
		while battle._tick < 90:
			await get_tree().physics_frame
		assert_eq(battle._tick, 90)
		assert_eq(battle.get_children().filter(func(c: Node) -> bool: return c is MenInWaiting).size(), 0)
		states.append(PlannedBattles.state(battle))
		battle.free()
	assert_true(states[0] == states[1], "to the last man")


func test_a_battle_without_a_plan_is_the_built_in_generals() -> void:
	var battle: Node = _battle(_general("/nowhere/claude"))
	await _until_answered()
	assert_false(get_tree().paused)
	assert_eq(battle._planned_doctrine, {})
	assert_eq(Replay.general_plan, {})
	assert_string_contains(battle._hud._flash_label.text, "makes his own plan")


func test_the_player_can_begin_without_waiting() -> void:
	if _no_shell():
		return
	var battle: Node = _battle(_general(_stand_in(SUBSCRIBED, _answer(PLAN), "exec sleep 60")))
	var screen: PlanningScreen = battle.get_children().filter(
			func(c: Node) -> bool: return c is PlanningScreen)[0]
	var button: Button = screen.find_children("*", "Button", true, false)[0]
	button.pressed.emit()
	assert_eq(_got, [[{}, ""]])
	assert_false(get_tree().paused)
	assert_eq(battle._planned_doctrine, {})


func test_a_battle_set_going_by_the_pause_key_goes_on_without_the_plan() -> void:
	if _no_shell():
		return
	var battle: Node = _battle(_general(_stand_in(SUBSCRIBED, _answer(PLAN), "exec sleep 60")))
	get_tree().paused = false
	await _steps(10)
	assert_eq(_got, [[{}, "the battle began before his plan came"]])
	assert_eq(battle._planned_doctrine, {})


func test_a_plan_that_comes_after_the_battle_has_begun_is_not_taken_up() -> void:
	var battle: Node = _battle(null)
	await _steps(3)
	battle._on_planned(PLAN, "", [])
	assert_eq(battle._planned_doctrine, {})
	assert_eq(Replay.general_plan, {})


func test_the_wait_shows_no_foe_that_the_fog_of_war_hides() -> void:
	if _no_shell():
		return
	Settings.set_fog_of_war_session(true)
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.model_general = true
	battle.planner = _general(_stand_in(SUBSCRIBED, _answer(PLAN), "exec sleep 60"))
	battle.spawn_line_ys = [300.0, 1300.0]
	add_child_autofree(battle)
	assert_true(get_tree().paused)
	var shown: Array = battle._by_uid.values().filter(func(u: Unit) -> bool: return u.visible)
	Settings.set_fog_of_war_session(false)
	assert_gt(shown.size(), 0)
	assert_true(shown.all(func(u: Unit) -> bool: return u.team == 0), "his own men only")
	assert_string_contains(_said_to_question(battle), "You cannot see the enemy yet.")


func _said_to_question(battle: Node) -> String:
	return battle.planner._question


func test_the_menu_turns_it_on_and_off() -> void:
	var battle: Node = _battle(null)
	Settings._loading = true   # so that the machine's own settings file is not written
	battle._hud._on_menu_id(battle._hud.MENU_MODEL_GENERAL)
	battle._hud._sync_setting_toggles()
	var popup: PopupMenu = battle._hud._menu_button.get_popup()
	assert_true(Settings.model_general)
	assert_true(popup.is_item_checked(popup.get_item_index(battle._hud.MENU_MODEL_GENERAL)))
	battle._hud._on_menu_id(battle._hud.MENU_MODEL_GENERAL)
	Settings._loading = false
	assert_false(Settings.model_general)


func test_a_replay_asks_no_one() -> void:
	Replay.general_plan = PLAN.duplicate(true)
	Replay.mode = Replay.Mode.PLAYBACK
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.model_general = true
	add_child_autofree(battle)
	assert_null(battle.planner)
	assert_eq(battle._planned_doctrine["plans"], ["defend"] as Array[String])
