extends GutTest
## The C++ library's push-back passes give, bit for bit, what the scripts' own give (native/README.md):
## the same crowd, settled by each, ends the same. Where the library is not built there is nothing to
## compare, and these tests are pending; the "C++ library" workflow builds it and runs them.

## What tools/native/build.sh leaves for Godot to load.
const BUILT := "res://addons/sparta_native/sparta_native.gdextension"

const DELTA := 1.0 / 60.0
const R := 4.5            # a foot soldier's body radius, wu
const PACE := 45.0        # a foot soldier's walking speed, wu/s
const CROWDS := 60

var _was_enabled: bool = NativeSim.enabled
var _was_iterations: int = SoldierPushBack.iterations


func after_each() -> void:
	NativeSim.enabled = _was_enabled
	NativeSim._current = null
	SoldierPushBack.iterations = _was_iterations
	SimOps.enabled = false
	SimOps.reset()


## A crowd made up from `seed_value`: a few blocks of two sides, close or open, walking across or at
## each other or standing, some men down, running, chasing, off their places or dressing on a comrade.
func _crowd(seed_value: int) -> PushBackCrowd:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var c := PushBackCrowd.new()
	var at := Vector2(rng.randf_range(-500.0, 5000.0), rng.randf_range(-500.0, 5000.0))
	var rocks: Array[Rect2] = []
	if rng.randf() < 0.5:
		rocks.append(Rect2(at + Vector2(rng.randf_range(-40.0, 40.0), 20.0), Vector2(30.0, 25.0)))
	for g in range(rng.randi_range(2, 5)):
		_add_block(c, rng, at, rocks)
	if rng.randf() < 0.3:
		c.group_free[Vector2i(0, 1)] = true
	return c


func _add_block(c: PushBackCrowd, rng: RandomNumberGenerator, at: Vector2, rocks: Array[Rect2]) -> void:
	var radius: float = R if rng.randf() < 0.7 else R * 1.8
	var touch: float = radius * rng.randf_range(1.6, 2.0)
	var g: int = c.add_group(touch, rocks)
	var pitch: float = touch * rng.randf_range(0.97, 1.7)
	var origin: Vector2 = at + Vector2(rng.randf_range(-60.0, 60.0), rng.randf_range(-60.0, 60.0))
	var heading: Vector2 = Vector2.RIGHT.rotated(rng.randi_range(0, 7) * TAU / 8.0)
	var walks: float = 0.0 if rng.randf() < 0.35 else rng.randf_range(0.2, 1.5) * PACE
	var loose: float = 0.0 if rng.randf() < 0.4 else pitch * 0.3   # square ranks, or a loose crowd
	var bounded: bool = rng.randf() < 0.9   # a man given a walking pace and a brake
	var files: int = rng.randi_range(3, 7)
	var team: int = 0 if rng.randf() < 0.75 else 1
	var first: int = c.pos.size()
	for i in range(rng.randi_range(8, 40)):
		var row: int = i / files
		var cell := Vector2(i % files, row) * pitch
		var start: Vector2 = origin + cell \
				+ Vector2(rng.randf_range(-loose, loose), rng.randf_range(-loose, loose))
		if i > 0 and rng.randf() < 0.03:
			start = c.start[c.start.size() - 1]   # on the very spot of the man before him
		var vel: Vector2 = heading * walks
		var place: Vector2 = heading * rng.randf_range(0.0, 60.0)
		if rng.randf() < 0.25:   # a man with a way of his own
			vel = Vector2.RIGHT.rotated(rng.randf_range(0.0, TAU)) * rng.randf_range(0.0, 2.0) * PACE
			place = vel * rng.randf_range(0.0, 1.0)
		if rng.randf() < 0.1:
			place = vel * DELTA   # a man stepping onto his place
		if rng.randf() < 0.05:
			place = Vector2.ZERO
		var k: int = c.add(start, start + vel * DELTA, vel, 1.0, radius, 30.0, team, g,
				rng.randf() < 0.93, rng.randf() < 0.9, rng.randf() < 0.04, PACE if bounded else INF, place,
				rng.randf_range(20.0, 70.0) if bounded else INF, i % files if rng.randf() < 0.95 else -1)
		if rng.randf() < 0.4:   # seen going otherwise than he goes now
			c.seen[k] = Vector2.ZERO if rng.randf() < 0.5 else vel.rotated(rng.randf_range(-1.0, 1.0))
		if row > 0:
			c.leader[k] = k - files
		if i > 0 and rng.randf() < 0.1:
			c.dresses[k] = first + rng.randi_range(0, i - 1)


## The crowd of `seed_value` settled by the library (`native`) or by the scripts alone: every array the
## settling writes, as bytes, and the men it read off the grid.
func _settled(seed_value: int, native: bool) -> Dictionary:
	NativeSim.enabled = native
	SimOps.enabled = true
	SimOps.reset()
	var c: PushBackCrowd = _crowd(seed_value)
	PushBackSettle.settle(c, DELTA)
	return {
		"pos": c.pos.to_byte_array(), "vel": c.vel.to_byte_array(), "step": c.step.to_byte_array(),
		"felt_by": c.felt_by, "felt": c.felt.to_byte_array(),
		"compression": c.compression.to_byte_array(), "ops": SimOps.take_tick(),
	}


func test_a_library_that_was_built_is_loaded() -> void:
	if not FileAccess.file_exists(BUILT):
		pending("the C++ library is not built here")
		return
	assert_true(NativeSim.is_built(), "the library is in addons/ but Godot did not load it")
	assert_true(NativeSim.is_current(), "it is out of date: run tools/native/build.sh")


func test_a_library_built_from_other_sources_is_not_used() -> void:
	NativeSim._current = false   # as is_current finds it where the note and the sources differ
	NativeSim.enabled = true
	assert_null(NativeSim.push_back(), "the scripts' own passes run")


func test_an_out_of_date_library_is_warned_of_and_not_used() -> void:
	assert_true(NativeSim._use(true))
	assert_false(NativeSim._use(false))
	assert_push_warning("out of date")


func test_an_exported_game_takes_its_library_as_it_is() -> void:
	assert_true(NativeSources.match_the_build("user://no_note.txt", "res://no_sources_here"))
	assert_false(NativeSources.match_the_build("user://no_note.txt"), "a checkout has its sources")


func test_the_note_of_what_was_built_matches_these_sources_and_no_others() -> void:
	var paths: PackedStringArray = NativeSources.paths()
	for path: String in ["res://native/src/stop_short.cpp", "res://native/CMakeLists.txt",
			"res://native/build_profile.json",
			"res://scripts/PushBackSidestep.gd", "res://scripts/PathField.gd"]:
		assert_has(paths, path)
	var now: String = NativeSources.fingerprint()
	var sidestep: String = FileAccess.get_sha256("res://scripts/PushBackSidestep.gd")
	assert_string_contains(now, sidestep)
	var note := "user://built_from.txt"
	assert_false(NativeSources.match_the_build(note), "no note at all")
	_write(note, now)
	assert_true(NativeSources.match_the_build(note))
	_write(note, now.replace(sidestep, "0".repeat(64)))
	assert_false(NativeSources.match_the_build(note), "one script has changed since")
	DirAccess.remove_absolute(note)


## A script that the library copies says so beside the copied part. One missing from the note could
## change while the game went on with the old copy.
func test_every_script_that_says_it_is_copied_is_in_the_note() -> void:
	var paths: PackedStringArray = NativeSources.paths()
	var found: int = 0
	for file: String in DirAccess.get_files_at(NativeSources.SCRIPTS):
		var path: String = NativeSources.SCRIPTS.path_join(file)
		if file.ends_with(".gd") and "native/src/ copies" in FileAccess.get_file_as_string(path):
			found += 1
			assert_has(paths, path)
	assert_gt(found, 20, "the comment is still worded so")


func _write(path: String, text: String) -> void:
	FileAccess.open(path, FileAccess.WRITE).store_string(text)


func test_the_library_settles_every_crowd_as_the_scripts_do() -> void:
	if not NativeSim.is_built():
		pending("the C++ library is not built here")
		return
	for seed_value in range(CROWDS):
		var ours: Dictionary = _settled(seed_value, false)
		var theirs: Dictionary = _settled(seed_value, true)
		for key: String in ours:
			assert_true(ours[key] == theirs[key], "crowd %d: the same %s" % [seed_value, key])


## The made-up crowds put the passes to work: were they all of men who never meet, the test above
## would agree about nothing.
func test_the_crowds_bring_men_into_each_others_way() -> void:
	NativeSim.enabled = false
	var moved: int = 0
	for seed_value in range(CROWDS):
		var c: PushBackCrowd = _crowd(seed_value)
		var steps: PackedVector2Array = c.step.duplicate()
		PushBackSettle.settle(c, DELTA)
		for m in range(steps.size()):
			moved += 1 if c.step[m] != steps[m] else 0
	assert_gt(moved, CROWDS * 10, "men who gave up some of their step")


func test_a_pass_count_set_by_a_test_reaches_the_library() -> void:
	if not NativeSim.is_built():
		pending("the C++ library is not built here")
		return
	SoldierPushBack.iterations = 1
	for seed_value in range(8):
		assert_true(_settled(seed_value, false) == _settled(seed_value, true), "crowd %d" % seed_value)


func test_the_scripts_run_alone_when_the_library_is_turned_off() -> void:
	NativeSim.enabled = false
	assert_null(NativeSim.push_back())
