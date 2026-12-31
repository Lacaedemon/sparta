extends GutTest
## DemoSelection: a clip's check that names which units are selected.

const DefectsRef = preload("res://tools/demo/DemoDefects.gd")


## The recorder without its start-up, which would load a battle of its own.
class QuietRecorder extends "res://tools/demo/DemoInputRecorder.gd":
	func _ready() -> void:
		set_physics_process(false)


func _verdict(entry: Dictionary, snapshots: Array) -> Dictionary:
	return DefectsRef.check_expectations([entry], snapshots)[0]


func test_the_units_named_and_no_others_must_be_selected() -> void:
	var snaps: Array = [{"tick": 30, "selected": [0, 2], "units": []}]
	assert_true(_verdict({"tick": 30, "selected": [2, 0]}, snaps)["pass"],
			"the same two units, named in another order")
	var one: Dictionary = _verdict({"tick": 30, "selected": [0]}, snaps)
	assert_false(one["pass"], "unit 2 was caught as well")
	assert_eq(one["worst"], [0, 2], "the verdict says what was selected")
	assert_eq(one["threshold"], [0], "and what should have been")
	assert_eq(one["metric"], "expect:selected@30", "and at which tick")
	assert_false(_verdict({"tick": 30, "selected": [0, 1, 2]}, snaps)["pass"], "unit 1 was missed")
	assert_false(_verdict({"tick": 30, "selected": []}, snaps)["pass"], "something is selected")


func test_nothing_selected_can_be_asked_for() -> void:
	assert_true(_verdict({"tick": 30, "selected": []}, [{"tick": 30, "selected": []}])["pass"],
			"nothing is selected, as asked")


func test_a_range_of_ticks_takes_any_snapshot_in_it() -> void:
	var snaps: Array = [{"tick": 20, "selected": [1]}, {"tick": 40, "selected": []},
			{"tick": 50, "selected": [1]}, {"tick": 60, "selected": []}]
	assert_true(_verdict({"tick": [40, 60], "selected": [1]}, snaps)["pass"], "selected at 50")
	assert_false(_verdict({"tick": [55, 70], "selected": [1]}, snaps)["pass"],
			"selected only before the range")


func test_a_dump_that_does_not_say_what_is_selected_fails() -> void:
	var got: Dictionary = _verdict({"tick": 30, "selected": []}, [{"tick": 30, "units": []}])
	assert_false(got["pass"], "no reading is no pass, even when nothing should be selected")
	assert_string_contains(str(got["worst"]), "no snapshot")


func test_a_malformed_entry_says_what_is_wrong() -> void:
	assert_eq(DefectsRef.expect_entry_error({"tick": 30, "selected": [0, 1]}), "", "a usable entry")
	assert_eq(DefectsRef.expect_entry_error({"tick": 30, "selected": 1}),
			"selected must be an array of uids")
	assert_eq(DefectsRef.expect_entry_error({"tick": 30, "selected": ["Infantry 1"]}),
			"selected must be an array of uids")
	assert_eq(DefectsRef.expect_entry_error({"tick": 30, "selected": [0], "uid": 0}),
			"a selected entry takes no uid")
	assert_eq(DefectsRef.expect_ticks([{"tick": 30, "selected": [0]}]), [30],
			"the recorder takes a snapshot at the entry's tick")


func test_only_a_clip_that_asks_has_its_selection_in_the_dump() -> void:
	assert_true(DemoSelection.is_named_in([{"tick": 1, "uid": 0, "field": "state", "value": "IDLE"},
			{"tick": 30, "selected": [0]}]))
	assert_false(DemoSelection.is_named_in([{"tick": 1, "uid": 0, "field": "state", "value": "IDLE"}]))
	assert_false(DemoSelection.is_named_in("not a list"))


func test_the_recorder_writes_who_is_selected() -> void:
	var battle = load("res://scenes/Battle.tscn").instantiate()
	Replay.forced_seed = 1875
	battle.scenario = [{"team": 0, "type": "Infantry", "x": 600, "y": 300, "count": 20},
			{"team": 0, "type": "Infantry", "x": 900, "y": 300, "count": 20},
			{"team": 1, "type": "Infantry", "x": 600, "y": 1500, "count": 20}]
	add_child_autofree(battle)
	Replay.forced_seed = -1
	await get_tree().physics_frame
	var recorder = QuietRecorder.new()
	recorder._battle = battle
	recorder._sel = battle.get_node("SelectionManager")
	add_child_autofree(recorder)
	var units: Array = get_tree().get_nodes_in_group("units").filter(
			func(u): return u.team == 0)
	recorder._sel._selected = [units[1], units[0]]
	assert_false(recorder._build_snapshot(1).has("selected"), "no check of the clip asks for it")
	recorder._tells_selected = true
	var want: Array = [int(units[0].uid), int(units[1].uid)]
	want.sort()
	assert_eq(recorder._build_snapshot(1)["selected"], want, "both units, in rising order")
	recorder._sel._selected = []
