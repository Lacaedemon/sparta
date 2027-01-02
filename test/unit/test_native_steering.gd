extends GutTest
## The C++ library steers men of friendly units apart, bit for bit, as the script does (native/README.md):
## the same units, crowded together, get the same steer from each. Where the library is not built there
## is nothing to compare, and these tests are pending.

const CROWDS := 60

var _was_enabled: bool = NativeSim.enabled


func after_each() -> void:
	NativeSim.enabled = _was_enabled
	SimOps.enabled = false
	SimOps.reset()
	SoldierSpatialHash.reset()


## A few units made up from `seed_value`, foot and horse of two sides, standing, marching and fighting
## in one another's ground, with here and there a man on another's very spot.
func _crowd(seed_value: int) -> Array[Unit]:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var at := Vector2(rng.randf_range(-500.0, 500.0), rng.randf_range(-500.0, 500.0))
	var units: Array[Unit] = []
	for k in range(rng.randi_range(2, 6)):
		var u := Unit.new()
		u.max_soldiers = rng.randi_range(4, 40)
		u.is_cavalry = rng.randf() < 0.3
		add_child_autofree(u)
		u.uid = 9 - k   # so the pass has to put them in order
		u.team = 0 if rng.randf() < 0.75 else 1
		u.facing = Vector2.RIGHT.rotated(rng.randf_range(0.0, TAU))
		u.position = at + Vector2(rng.randf_range(-60.0, 60.0), rng.randf_range(-60.0, 60.0))
		u.state = [Unit.State.IDLE, Unit.State.MOVING, Unit.State.FIGHTING][rng.randi_range(0, 2)]
		if u.state == Unit.State.FIGHTING:
			u.tick_engaged(0.1)
		u.seed_sim_soldiers()
		for i in range(u.soldiers):
			u._sim_soldier_pos[i] += Vector2(rng.randf_range(-6.0, 6.0), rng.randf_range(-6.0, 6.0))
			if k > 0 and rng.randf() < 0.1:
				var other: PackedVector2Array = units[rng.randi_range(0, k - 1)]._sim_soldier_pos
				u._sim_soldier_pos[i] = other[rng.randi_range(0, other.size() - 1)]
		units.append(u)
	return units


## What the men of `units` steer by, and the work counted, from the library (`native`) or the script.
func _steered(units: Array[Unit], native: bool) -> Dictionary:
	NativeSim.enabled = native
	SimOps.enabled = true
	SimOps.reset()
	SoldierSpatialHash.reset()
	SoldierSteering.accumulate(units, 1)
	var out: Dictionary = {"ops": SimOps.take_tick(), "steer": []}
	for u: Unit in units:
		out["steer"].append(u._sim_steer.to_byte_array())
	return out


func test_the_library_steers_every_crowd_as_the_script_does() -> void:
	if not NativeSim.is_built():
		pending("the C++ library is not built here")
		return
	var rules: Dictionary = {}
	for seed_value in range(CROWDS):
		var units: Array[Unit] = _crowd(seed_value)
		var ours: Dictionary = _steered(units, false)
		assert_eq(_steered(units, true), ours, "crowd %d" % seed_value)
		assert_true(SoldierSpatialHash._cells.is_empty(), "the library did it, and asked the script's grid nothing")
		for a in range(units.size()):
			for b in range(units.size()):
				if a != b and units[a].team == units[b].team:
					rules[NativeSteering._rule(a, b, units)] = true
	assert_eq(rules.size(), NativeSteering.Rule.size(), "units that share a push in every way there is")


## A second pass in one frame reads the grid of the first, with the library as without it. On a grid
## of its own it would steer the men otherwise.
func test_a_second_pass_of_a_frame_keeps_the_first_ones_grid() -> void:
	if not NativeSim.is_built():
		pending("the C++ library is not built here")
		return
	var units: Array[Unit] = _crowd(0)
	var out: Array = []
	for native: bool in [false, true]:
		var before: PackedVector2Array = units[0]._sim_soldier_pos.duplicate()
		_steered(units, native)
		for i in range(units[0].soldiers):
			units[0]._sim_soldier_pos[i] += Vector2(30.0, 0.0)
		SoldierSteering.accumulate(units, 1)
		out.append(_steers(units))
		_steered(units, native)
		assert_ne(_steers(units), out[-1], "a grid of its own gives another steer")
		units[0]._sim_soldier_pos = before
	assert_eq(out[1], out[0])


func _steers(units: Array[Unit]) -> Array:
	return units.map(func(u: Unit) -> PackedByteArray: return u._sim_steer.to_byte_array())
