extends GutTest
## The scripted-input demo recorder's step → per-tick event expansion (tools/demo/
## DemoInputRecorder.gd). The live recording itself is integration-only, but the schedule
## that turns a demo input script into timed InputEvents is pure logic and worth pinning.

const RecorderScript = preload("res://tools/demo/DemoInputRecorder.gd")


func _rec():
	# new() (not add_child) so _ready — which would load the Battle scene — doesn't run; we
	# only exercise _schedule(), which populates _by_tick from the steps.
	var r = RecorderScript.new()
	autofree(r)
	return r


func test_click_expands_to_a_press_then_release_on_one_tick() -> void:
	var r = _rec()
	r._schedule([{"tick": 8, "click": [500, 300]}])
	var evs: Array = r._by_tick.get(8, [])
	assert_eq(evs.size(), 2, "a click is a press + a release")
	assert_eq(evs[0]["button"], MOUSE_BUTTON_LEFT, "left button")
	assert_true(evs[0]["pressed"], "press first")
	assert_false(evs[1]["pressed"], "then release")


func test_shift_click_sets_the_shift_modifier() -> void:
	var r = _rec()
	r._schedule([{"tick": 3, "shift_click": [500, 300]}])
	assert_true(r._by_tick[3][0]["shift"], "shift_click marks the event shifted")


func test_rmb_drag_expands_to_press_motions_release_across_ticks() -> void:
	var r = _rec()
	r._schedule([{"tick": 24, "rmb_drag": {"from": [800, 470], "to": [300, 470]}}])
	var span: int = RecorderScript.DRAG_TICKS
	# Press on the start tick.
	assert_eq(r._by_tick[24][0]["kind"], "mb", "press at the drag start tick")
	assert_eq(r._by_tick[24][0]["button"], MOUSE_BUTTON_RIGHT, "right button")
	assert_true(r._by_tick[24][0]["pressed"], "pressed")
	# A motion on an intermediate tick (so the drag passes the click threshold + animates).
	assert_eq(r._by_tick[25][0]["kind"], "motion", "motion follows the press")
	# Release on the final tick.
	var rel: Array = r._by_tick[24 + span]
	assert_eq(rel[0]["kind"], "mb", "release at start + DRAG_TICKS")
	assert_false(rel[0]["pressed"], "released")
	assert_eq(rel[0]["pos"], Vector2(300, 470), "release lands at the drag's end point")


func test_rmb_drag_shift_propagates_to_press_and_release() -> void:
	var r = _rec()
	r._schedule([{"tick": 5, "rmb_drag": {"from": [800, 470], "to": [300, 470], "shift": true}}])
	assert_true(r._by_tick[5][0]["shift"], "shift on the press")
	assert_true(r._by_tick[5 + RecorderScript.DRAG_TICKS][0]["shift"], "shift on the release")


func test_key_step_maps_to_a_keycode() -> void:
	var r = _rec()
	r._schedule([{"tick": 10, "key": "Y"}])
	assert_eq(r._by_tick[10][0]["kind"], "key", "a key step is a key event")
	assert_eq(r._by_tick[10][0]["keycode"], KEY_Y, "the key string resolves to its keycode")
	assert_false(r._by_tick[10][0]["ctrl"], "ctrl defaults off")
	assert_false(r._by_tick[10][0]["shift"], "shift defaults off")


func test_key_step_ctrl_sets_the_ctrl_modifier() -> void:
	# Ctrl+<stance key> drives the in-place stance gesture.
	var r = _rec()
	r._schedule([{"tick": 6, "key": "H", "ctrl": true}])
	assert_true(r._by_tick[6][0]["ctrl"], "ctrl: true marks the event ctrl-chorded")


func test_key_step_shift_sets_the_shift_modifier() -> void:
	# Shift+O drives the schiltron toggle, sharing O's key with orbis.
	var r = _rec()
	r._schedule([{"tick": 6, "key": "O", "shift": true}])
	assert_true(r._by_tick[6][0]["shift"], "shift: true marks the event shift-chorded")


func test_box_expands_to_a_left_drag() -> void:
	var r = _rec()
	r._schedule([{"tick": 5, "box": {"from": [100, 200], "to": [400, 500]}}])
	assert_eq(r._by_tick[5][0]["button"], MOUSE_BUTTON_LEFT, "box-select uses the left button")
	assert_true(r._by_tick[5][0]["pressed"], "press at the start tick")
	var rel: Array = r._by_tick[5 + RecorderScript.DRAG_TICKS]
	assert_false(rel[0]["pressed"], "release after DRAG_TICKS")
	assert_eq(rel[0]["pos"], Vector2(400, 500), "release lands at the box's end corner")


# --- capture/dump completion gate ------------------------------------------
# _all_artifacts_done() drives the quit of a capture/dump run; a state-only dump
# (no frames armed) must report done once every state tick is written, so the run
# quits instead of stalling. (The quit path itself skips the frame_post_draw await
# when no frames were captured, so a --headless state dump never hangs on it.)

func test_all_artifacts_done_false_when_nothing_is_armed() -> void:
	var r = _rec()
	assert_false(r._all_artifacts_done(),
		"a movie recording arms neither list, so it must not report done (or it would quit at once)")


func test_state_only_dump_is_done_when_every_state_tick_is_written() -> void:
	var r = _rec()
	r._state_ticks = [0, 60, 120]
	r._state_dumped = {}
	assert_false(r._all_artifacts_done(), "not done until every armed state tick is dumped")
	r._state_dumped = {0: true, 60: true, 120: true}
	assert_true(r._all_artifacts_done(),
		"a state-only dump reports done once all snapshots land, with no frames armed")


func test_a_cancel_order_step_names_the_order_to_cancel() -> void:
	var r = _rec()
	r._schedule([{"tick": 40, "cancel_order": 1}])
	assert_eq(r._by_tick[40], [{"kind": "cancel_order", "index": 1}])


# --- slow-motion / time_scale options --------------------------------------

func test_time_scale_step_expands_to_time_scale_event() -> void:
	var r = _rec()
	r._schedule([{"tick": 50, "time_scale": 0.25}])
	var evs: Array = r._by_tick.get(50, [])
	assert_eq(evs.size(), 1, "schedules one time_scale event")
	assert_eq(evs[0]["kind"], "time_scale", "event kind is time_scale")
	assert_almost_eq(float(evs[0]["scale"]), 0.25, 0.001, "time_scale value preserved")


func test_slow_motion_step_expands_to_time_scale_event() -> void:
	var r = _rec()
	r._schedule([
		{"tick": 20, "slow_motion": true},
		{"tick": 80, "slow_motion": 0.1},
	])
	var evs20: Array = r._by_tick.get(20, [])
	assert_eq(evs20.size(), 1, "schedules slow_motion event at tick 20")
	assert_almost_eq(float(evs20[0]["scale"]), 0.5, 0.001, "slow_motion: true defaults to 0.5")
	var evs80: Array = r._by_tick.get(80, [])
	assert_eq(evs80.size(), 1, "schedules slow_motion event at tick 80")
	assert_almost_eq(float(evs80[0]["scale"]), 0.1, 0.001, "slow_motion float value preserved")


func test_time_scale_fire_updates_engine_time_scale() -> void:
	var r = _rec()
	var original: float = Engine.time_scale
	r._fire({"kind": "time_scale", "scale": 0.25})
	assert_almost_eq(Engine.time_scale, 0.25, 0.001, "firing time_scale updates Engine.time_scale")
	# Restore to prevent test bleed
	Engine.time_scale = original


# --- tier_ranges parsing -----------------------------------------------------------------

func test_a_well_formed_tier_band_parses_to_its_two_distances() -> void:
	var band: Dictionary = RecorderScript.parse_tier_band({"promote": 6.0, "demote": 95.0})
	assert_false(band.has("error"), "a well-formed band parses")
	assert_almost_eq(band["promote"], 6.0, 0.0001, "promote carries through")
	assert_almost_eq(band["demote"], 95.0, 0.0001, "demote carries through")


func test_a_malformed_tier_band_is_rejected() -> void:
	for bad in [42, [], {}, {"promote": 6.0}, {"demote": 95.0}]:
		assert_true(RecorderScript.parse_tier_band(bad).has("error"),
			"a band that is not a dict with both keys is rejected: %s" % [bad])


func test_a_tier_band_out_of_order_or_negative_is_rejected() -> void:
	for bad in [{"promote": 95.0, "demote": 6.0}, {"promote": 6.0, "demote": 6.0},
			{"promote": 0.0, "demote": 0.0}, {"promote": -5.0, "demote": 95.0}]:
		assert_true(RecorderScript.parse_tier_band(bad).has("error"),
			"0 <= promote < demote is enforced: %s" % [bad])


func test_a_zero_promote_range_is_a_valid_never_promote_band() -> void:
	# The tier pass judges the gap between block edges, which is exactly 0 once two blocks
	# touch or overlap, so no positive promote range can hold a melee fight at the far tier;
	# 0 (a gap is never below it) is the only value that does.
	var band: Dictionary = RecorderScript.parse_tier_band({"promote": 0.0, "demote": 20.0})
	assert_false(band.has("error"), "a zero promote range parses")
	assert_almost_eq(band["promote"], 0.0, 0.0001, "and carries through")


func test_a_non_finite_tier_band_is_rejected() -> void:
	# Every comparison against NaN is false, so NaN passes `promote <= 0.0` AND
	# `demote <= promote` -- without an explicit finiteness check it would reach Battle as a
	# trigger distance no formation can satisfy, freezing the tier silently. INF is the same
	# hazard one step less obvious: it satisfies the ordering rule outright.
	assert_true(RecorderScript.parse_tier_band({"promote": NAN, "demote": 95.0}).has("error"),
		"a NaN promote is rejected, not silently accepted")
	assert_true(RecorderScript.parse_tier_band({"promote": 6.0, "demote": NAN}).has("error"),
		"a NaN demote is rejected too")
	assert_true(RecorderScript.parse_tier_band({"promote": 6.0, "demote": INF}).has("error"),
		"an infinite demote is rejected, though it passes the ordering rule")
	assert_true(RecorderScript.parse_tier_band({"promote": INF, "demote": INF}).has("error"),
		"and so is an all-infinite band")
	# The negative control for the reasoning above: confirm NaN really does slip the ordering
	# rule, so this test guards a live hazard rather than a hypothetical one.
	assert_false(NAN <= 0.0, "NaN does not compare as non-positive")
	assert_false(95.0 <= NAN, "NaN does not compare as out-of-order")


# --- factions parsing --------------------------------------------------------------------

func test_an_empty_factions_list_is_not_an_error() -> void:
	# Omitting the field (or writing an empty list) means "no faction", which is what every
	# script written before this field says -- neither drill nor a normal battle require it.
	for is_drill in [false, true]:
		var result: Dictionary = RecorderScript.parse_factions([], is_drill)
		assert_false(result.has("error"), "an empty list is accepted, drill=%s" % is_drill)
		assert_eq(result["factions"], [] as Array[int])


func test_two_names_parse_for_a_normal_battle() -> void:
	var result: Dictionary = RecorderScript.parse_factions(["Sparta", "Rome"], false)
	assert_false(result.has("error"), "two names name both teams of a normal battle")
	assert_eq(result["factions"], [Faction.Type.SPARTA, Faction.Type.ROME] as Array[int])


func test_one_name_parses_for_a_drill() -> void:
	# Team 1 never spawns in a drill (Battle.drill_mode), so it has no faction to name.
	var result: Dictionary = RecorderScript.parse_factions(["Sparta"], true)
	assert_false(result.has("error"), "one name names the only team that spawns in a drill")
	assert_eq(result["factions"], [Faction.Type.SPARTA] as Array[int])


func test_one_name_is_rejected_for_a_normal_battle() -> void:
	# The bug this guards: a 1-entry list on a non-drill battle used to be accepted, silently
	# leaving team 1 with no faction while the script looked like it named both sides.
	var result: Dictionary = RecorderScript.parse_factions(["Sparta"], false)
	assert_true(result.has("error"),
			"a single name is not enough to name both teams of a normal battle")


func test_two_names_are_rejected_for_a_drill() -> void:
	# A drill only spawns team 0, so naming a second team is a script/scenario mismatch worth
	# failing loudly on, the same as any other malformed factions list.
	var result: Dictionary = RecorderScript.parse_factions(["Sparta", "Rome"], true)
	assert_true(result.has("error"), "a drill has only one team to name")


func test_an_unrecognized_faction_name_is_rejected() -> void:
	var result: Dictionary = RecorderScript.parse_factions(["Sparta", "Atlantis"], false)
	assert_true(result.has("error"), "a name no faction claims is rejected")


func test_a_non_array_factions_value_is_rejected() -> void:
	for bad in [42, "Sparta", {}]:
		assert_true(RecorderScript.parse_factions(bad, false).has("error"),
				"factions must be an array: %s" % [bad])



# --- deployment_gap_m parsing ----------------------------------------------------------

func test_a_well_formed_deployment_gap_parses_to_metres() -> void:
	var gap: Dictionary = RecorderScript.parse_deployment_gap_m(60)
	assert_false(gap.has("error"), "a positive number parses")
	assert_almost_eq(gap["gap_m"], 60.0, 0.0001, "and carries through as metres")


func test_a_malformed_deployment_gap_is_rejected() -> void:
	# _ready quits on {"error"}, so a rejection here is the loud failure demos/README.md
	# promises for a bad deployment_gap_m; NAN and INF are floats that pass a plain sign
	# test, which is why they are listed by name.
	for bad in ["60", 0, -60.0, INF, NAN, [], {}]:
		assert_true(RecorderScript.parse_deployment_gap_m(bad).has("error"),
			"a deployment gap that is not a positive, finite number is rejected: %s" % [bad])


func test_recorder_clears_fog_session_when_omitted_by_script() -> void:
	Settings.set_fog_of_war_session(true)
	assert_true(Settings.fog_of_war, "fog starts on for the test")
	OS.set_environment("SPARTA_DEMO_INPUT", "demos/inputs/about-face.json")
	var recorder: Node = load("res://tools/demo/DemoInputRecorder.tscn").instantiate()
	add_child_autofree(recorder)
	assert_false(Settings.fog_of_war, "a script omitting fog_of_war unconditionally sets it false")
	OS.set_environment("SPARTA_DEMO_INPUT", "")
	Settings.set_fog_of_war_session(false)


func test_recorder_applies_map_sight_scale_and_fog_to_battle() -> void:
	var recorder: Node = load("res://tools/demo/DemoInputRecorder.tscn").instantiate()
	add_child_autofree(recorder)
	recorder._map = BattleMap.parse({"sight_scale": 450.0, "fog_of_war": true})
	recorder._drill = true
	recorder._start_battle()
	assert_almost_eq(recorder._battle.sight_scale, 450.0, 0.001,
			"demo battle inherits sight_scale from map block")
	assert_true(Settings.fog_of_war,
			"demo battle enables fog session from map block")
	Settings.set_fog_of_war_session(false)


class _HudFlashMock:
	extends Node
	var last_flash: String = ""
	func flash_message(text: String) -> void:
		last_flash = text


func test_recorder_f7_step_toggles_fog_session_only() -> void:
	Settings.set_fog_of_war_session(false)
	var r = _rec()
	var hud := _HudFlashMock.new()
	autofree(hud)
	r._hud = hud
	watch_signals(Settings)
	r._fire({"kind": "key", "keycode": KEY_F7})
	assert_true(Settings.fog_of_war, "F7 flips fog of war in-memory")
	assert_signal_emitted(Settings, "changed", "and emits Settings.changed")
	assert_eq(hud.last_flash, "Fog of war: on", "shows HUD flash message")
	r._fire({"kind": "key", "keycode": KEY_F7})
	assert_false(Settings.fog_of_war, "a second F7 flips it back")
	assert_eq(hud.last_flash, "Fog of war: off", "shows off message")
	Replay.mode = Replay.Mode.PLAYBACK
	r._fire({"kind": "key", "keycode": KEY_F7})
	assert_false(Settings.fog_of_war, "F7 is refused during replay playback")
	assert_eq(hud.last_flash, "Fog of war is fixed by the recording during playback",
			"and explains why in HUD message")
	Replay.mode = Replay.Mode.IDLE
	Settings.set_fog_of_war_session(false)





# --- Failing without ending a hosting test run --------------------------------------------
# A standalone recording quits the process with exit 2 or 4 on a malformed script or a stale
# spawn stamp. Hosted inside a test it must only record the failure, or the quit would end
# every later test in the GUT run. Reaching the assertions below is itself the proof that the
# process kept running.

## Write `script` as a temporary demo input and point SPARTA_DEMO_INPUT at it.
func _use_temp_script(script: Dictionary) -> String:
	var path := "user://test_hosted_demo_input.json"
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(script))
	f.close()
	OS.set_environment("SPARTA_DEMO_INPUT", path)
	return path


## Undo _use_temp_script, and the seed the recorder's _ready set without a battle consuming it.
func _drop_temp_script(path: String) -> void:
	OS.set_environment("SPARTA_DEMO_INPUT", "")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	Replay.forced_seed = -1


func test_a_stale_spawn_stamp_in_a_hosted_recorder_fails_without_quitting() -> void:
	var path := _use_temp_script({"seed": "1", "drill": true,
			"spawn_fingerprint": "not-this-build's-layout"})
	var recorder: Node = load("res://tools/demo/DemoInputRecorder.tscn").instantiate()
	add_child_autofree(recorder)
	await get_tree().physics_frame   # the recorder starts its battle deferred
	_drop_temp_script(path)
	assert_push_error("spawn-layout mismatch")
	assert_eq(recorder.failure_code, 4, "the stale stamp is recorded with the tool's exit code")
	assert_string_contains(recorder.failure_message, "spawn-layout mismatch")
	assert_null(recorder._sel, "the recording stopped before wiring up the controls")


func test_a_malformed_script_in_a_hosted_recorder_fails_without_quitting() -> void:
	var path := _use_temp_script({"seed": "1", "drill": true,
			"tier_ranges": {"promote": 500.0, "demote": 100.0}})
	var recorder: Node = load("res://tools/demo/DemoInputRecorder.tscn").instantiate()
	add_child_autofree(recorder)
	_drop_temp_script(path)
	assert_push_error("tier_ranges")
	assert_eq(recorder.failure_code, 2, "a malformed script is recorded with the tool's exit code")
	assert_string_contains(recorder.failure_message, "tier_ranges")


func test_a_general_plan_that_is_no_plan_stops_the_recording() -> void:
	var path := _use_temp_script({"seed": "1", "general_plan": {"plan": "ambush"}})
	var recorder: Node = load("res://tools/demo/DemoInputRecorder.tscn").instantiate()
	add_child_autofree(recorder)
	await get_tree().physics_frame   # a battle would begin deferred
	_drop_temp_script(path)
	assert_push_error("general_plan is not a plan")
	assert_eq(recorder.failure_code, 2)
	assert_null(recorder._battle, "no clip of a general who fights some other way")


## A 40-man Infantry block facing south, named so the warning can be told apart.
func _block_at(pos: Vector2, label: String) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = 40
	add_child_autofree(u)
	u.unit_name = label
	u.facing = Vector2.DOWN
	u.position = pos
	return u


func test_units_staged_on_block_terrain_are_named_and_others_are_not() -> void:
	var field := PathField.new(Rect2(0, 0, 2000, 2000))
	field.block_rect(Rect2(1150, 380, 250, 200))
	var on_hill := _block_at(Vector2(1275, 480), "On the hill")
	var clear := _block_at(Vector2(400, 480), "In the open")
	var astride := _block_at(Vector2(1150, 480), "Astride the edge")
	var stray: Node = autofree(Node.new())
	assert_eq(RecorderScript.units_on_block_terrain([on_hill, clear, astride, stray], field),
			["On the hill", "Astride the edge"] as Array[String],
			"every block with a slot on the rock is named, in order; open ground and non-units are not")


func test_no_block_terrain_names_nobody() -> void:
	var on_hill := _block_at(Vector2(1275, 480), "Anywhere")
	assert_eq(RecorderScript.units_on_block_terrain([on_hill], null).size(), 0, "no field")
	var slow_only := PathField.new(Rect2(0, 0, 2000, 2000))
	assert_eq(RecorderScript.units_on_block_terrain([on_hill], slow_only).size(), 0,
			"a field with no block terrain")


# --- rosters parsing -------------------------------------------------------------------

func test_rosters_become_the_names_the_custom_battle_screen_would_hand_on() -> void:
	var result: Dictionary = RecorderScript.parse_rosters([{"Hastati": 2.0, "Velites": 1.0}, {"Hypaspists": 1.0}], [])
	assert_eq(result, {"rosters": [["Hastati", "Hastati", "Velites"], ["Hypaspists"]]})
	assert_true(RecorderScript.parse_rosters([{"Hastati": 1.0}, {"Hypaspists": 1.0}], [{"team": 0}]).has("error"),
			"a staged scenario would win over them")


func test_malformed_rosters_are_rejected() -> void:
	for bad in ["Hastati", [], [{"Hastati": 1.0}], [{"Hastati": 1.0}, {}], [{"Hastati": 1.0}, ["Hastati"]],
			[{"Hastati": 1.0}, {"Orcs": 1.0}], [{"Hastati": 1.0}, {"Hastati": 0.0}],
			[{"Hastati": 1.0}, {"Hastati": 1.5}], [{"Hastati": 1.0}, {"Hastati": "2"}]]:
		assert_true(RecorderScript.parse_rosters(bad, []).has("error"), "rejected: %s" % [bad])
