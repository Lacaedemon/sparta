extends GutTest
## The C++ library reads each man's place on the men he keeps on, and whom he felt, as the scripts do, bit
## for bit (native/README.md). Where the library is not built there is nothing to compare, and these tests
## are pending; the "C++ library" workflow runs them. The scripts' own answers are tested elsewhere.

const BLOCKS := 80
const DT := 1.0 / 60.0

var _was_enabled: bool = NativeSim.enabled


func after_each() -> void:
	NativeSim.enabled = _was_enabled


## What `ask` answers of the scripts and of the library, as bytes.
func _both(ask: Callable) -> Array[PackedByteArray]:
	var out: Array[PackedByteArray] = []
	for native: bool in [false, true]:
		NativeSim.enabled = native
		out.append(var_to_bytes(ask.call()))
	return out


## How often the library has done each of its passes since it was loaded.
func _runs() -> Dictionary:
	NativeSim.enabled = true
	var out: Dictionary = NativeSim.keeping().runs()
	out.merge(NativeSim.push_back().felt_runs())
	return out


## The scripts had the library do each of `passes` since it had done `before`.
func _assert_ran(before: Dictionary, passes: Array[String]) -> void:
	var now: Dictionary = _runs()
	for what: String in passes:
		assert_gt(now[what], before[what], "the script had the library do its %s" % what)


## A block's men made up from `rng`: in ranks and files that are not all full, a little or a long way off
## their places, here and there one with no facing.
func _men(rng: RandomNumberGenerator) -> Dictionary:
	var files := PackedInt32Array()
	var ranks := PackedInt32Array()
	var bodies := PackedVector2Array()
	var facings := PackedVector2Array()
	var vels := PackedVector2Array()
	var wide: int = rng.randi_range(1, 9)
	var front: Vector2 = Vector2.RIGHT.rotated(rng.randf_range(0.0, TAU))
	var at := Vector2(rng.randf_range(-900.0, 5000.0), rng.randf_range(-900.0, 5000.0))
	var off: float = [0.0, 2.0, 9.0, 40.0][rng.randi_range(0, 3)]
	for i in range(rng.randi_range(1, 50)):
		if rng.randf() < 0.1:
			continue   # an empty place
		files.append(i % wide)
		ranks.append(i / wide)
		bodies.append(at + front.orthogonal() * 18.0 * (i % wide) - front * 20.0 * (i / wide)
				+ Vector2(rng.randf_range(-off, off), rng.randf_range(-off, off)))
		facings.append(Vector2.ZERO if rng.randf() < 0.04 else front.rotated(rng.randf_range(-0.2, 0.2)) * 1.1)
		vels.append(front * rng.randf_range(0.0, 60.0))
	var plan: Dictionary = SoldierKeepingPlan.plan(files, ranks, rng.randi_range(-1, wide - 1), rng.randf() < 0.2)
	return {"files": files, "ranks": ranks, "bodies": bodies, "facings": facings, "vels": vels, "plan": plan}


func test_every_man_finds_the_same_place() -> void:
	if not NativeSim.is_built():
		pending("the C++ library is not built here")
		return
	var before: Dictionary = _runs()
	var rng := RandomNumberGenerator.new()
	rng.seed = 2207
	var kinds: Dictionary = {}
	for block in range(BLOCKS):
		var m: Dictionary = _men(rng)
		var men: Array = [m["facings"], m["files"], m["ranks"], m["plan"]]
		var past: float = rng.randf_range(2.0, 10.0)
		var asks: Dictionary = {
			"places": SoldierKeeping.places.callv.bind([m["bodies"]] + men + [18.0, 20.3]),
			"carried": SoldierKeeping.carried.callv.bind([m["vels"]] + men),
			"dressing": DressOnTheLine.read.callv.bind([m["bodies"]] + men + [18.0, 20.3, past]),
		}
		for what: String in asks:
			var answers: Array[PackedByteArray] = _both(asks[what])
			assert_eq(answers[1], answers[0], "%s of block %d" % [what, block])
		for how: int in DressOnTheLine.read.callv([m["bodies"]] + men + [18.0, 20.3, past])["stands"]:
			kinds[how] = true
	assert_eq(kinds.size(), 3, "men in their places, in line and out of it: %s" % [kinds.keys()])
	_assert_ran(before, ["places", "carried", "dressing"])


func test_the_slots_are_laid_out_alike() -> void:
	if not NativeSim.is_built():
		pending("the C++ library is not built here")
		return
	var before: Dictionary = _runs()
	var rng := RandomNumberGenerator.new()
	rng.seed = 918
	for block in range(BLOCKS):
		var u := Unit.new()
		u.max_soldiers = rng.randi_range(1, 60)
		add_child_autofree(u)
		u.facing = Vector2.RIGHT.rotated(rng.randf_range(0.0, TAU))
		u.position = Vector2(rng.randf_range(-900.0, 5000.0), rng.randf_range(-900.0, 5000.0))
		u._formation_mirror_x = rng.randf() < 0.3
		var slots: Array[PackedByteArray] = _both(u.soldier_world_slots.bind(u.max_soldiers))
		assert_eq(slots[1], slots[0], "block %d" % block)
	_assert_ran(before, ["laid_out"])


## The men get their breath back, or lose it, and those on the ground get up.
func test_the_men_recover_alike() -> void:
	if not NativeSim.is_built():
		pending("the C++ library is not built here")
		return
	var before: Dictionary = _runs()
	var rng := RandomNumberGenerator.new()
	rng.seed = 5150
	var rose: int = 0
	for block in range(BLOCKS / 4):
		var prone := PackedFloat32Array()
		var stamina := PackedFloat32Array()
		var after: Array[PackedByteArray] = []
		for native: bool in [false, true]:
			NativeSim.enabled = native
			var u := Unit.new()
			u.max_soldiers = 24
			add_child_autofree(u)
			u.state = [Unit.State.IDLE, Unit.State.MOVING][block % 2]
			u._current_speed = u.move_speed * (block % 3) * 0.5
			u.seed_sim_soldiers()
			if not native:
				for i in range(24):
					prone.append([0.0, 0.0, DT * 0.7, DT, DT * 1.4, 1.0][rng.randi_range(0, 5)])
					stamina.append([rng.randf_range(0.0, u.max_stamina), 0.0, u.max_stamina][rng.randi_range(0, 2)])
			u._sim_prone = prone.duplicate()
			u._sim_soldier_stamina = stamina.duplicate()
			SoldierBodies.step(u, DT)
			after.append(u._sim_prone.to_byte_array() + u._sim_soldier_stamina.to_byte_array())
			for i in range(24):
				rose += int(prone[i] > 0.0 and u._sim_prone[i] == 0.0)
		assert_eq(after[1], after[0], "block %d" % block)
	assert_gt(rose, 0)
	_assert_ran(before, ["recover"])


func test_every_man_felt_the_same_comrades() -> void:
	if not NativeSim.is_built():
		pending("the C++ library is not built here")
		return
	var before: Dictionary = _runs()
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for crowd in range(BLOCKS):
		var c := PushBackCrowd.new()
		var first := PackedInt32Array([0])
		var at := Vector2(rng.randf_range(0.0, 5000.0), rng.randf_range(0.0, 5000.0))
		for g in range(3):
			c.add_group(8.0, [] as Array[Rect2])
			for i in range(rng.randi_range(0, 9)):
				var p: Vector2 = at + Vector2(rng.randi_range(0, 4), rng.randi_range(0, 4)) * 8.0 \
						+ Vector2(rng.randf_range(0.0, 0.002), 0.0)   # touching, give or take the roundoff
				c.add(p, p, Vector2.ZERO, 1.0, 4.5, 30.0, g, g, true, true, rng.randf() < 0.1)
			first.append(c.pos.size())
		var pairs := PackedInt32Array()
		for i in range(c.pos.size()):
			for j in range(i + 1, c.pos.size()):
				pairs.append_array([i, j])
		var answers: Array[PackedByteArray] = _both(func() -> Array:
			c.felt_by = PackedInt32Array([first[1], first[1]]) if first[2] > first[1] else PackedInt32Array()
			PushBackFelt._touching(c, pairs)
			PushBackFelt._touching(c, pairs)   # what is felt twice is noted once
			var units: Array[Unit] = []
			for g in range(3):
				var u: Unit = autofree(Unit.new())
				u._sim_soldier_pos = c.pos.slice(first[g], first[g + 1])
				units.append(u)
			PushBackFelt._scatter(units, c)
			return [c.felt_by, units[0]._sim_felt, units[1]._sim_felt, units[2]._sim_felt])
		assert_eq(answers[1], answers[0], "crowd %d" % crowd)
	_assert_ran(before, ["touching", "felt_lists"])
