extends GutTest
## The C++ library ends a tick's contact as the scripts do, bit for bit (native/README.md): comrades who
## touch go on together, men held fast stop the men behind them, and the edge of a man's ground holds off
## what blows left him. Where the library is not built there is nothing to compare, and these tests are
## pending; the "C++ library" workflow runs them. The scripts' own answers are tested elsewhere.

const CROWDS := 80
const DELTA := 1.0 / 60.0
const TOUCH := 9.0
const PACE := 45.0

var _was_enabled: bool = NativeSim.enabled


func after_each() -> void:
	NativeSim.enabled = _was_enabled


## Two or three blocks in square ranks, back to back, their men touching and going every way: some down,
## some running, some dressing on a comrade, and here and there one held by rock, the edge of his ground
## or a trunk.
func _crowd(rng: RandomNumberGenerator) -> PushBackCrowd:
	var c := PushBackCrowd.new()
	var at := Vector2(rng.randf_range(-900.0, 5000.0), rng.randf_range(-900.0, 5000.0))
	var files: int = rng.randi_range(2, 6)
	var pitch: float = TOUCH * (1.0 if rng.randf() < 0.7 else rng.randf_range(0.99, 1.02))
	var heading: Vector2 = Vector2.RIGHT.rotated(rng.randi_range(0, 7) * TAU / 8.0)
	var slant: float = 0.0 if rng.randf() < 0.7 else rng.randf_range(0.0, TAU)
	# Rock whose faces are the west men's line and the north men's, each ending somewhere along them.
	var west := Rect2(at.x - 200.0, at.y - 300.0, 200.0, 300.0 + rng.randf_range(0.0, 5.0) * pitch)
	var north := Rect2(at.x - 200.0, at.y - 300.0, 200.0 + rng.randf_range(0.0, 5.0) * pitch, 300.0)
	var ground := Rect2(at - Vector2(500.0, 500.0), Vector2(500.0 + pitch * rng.randf_range(0.0, 4.0), 520.0))
	var row: int = 0
	for g in range(rng.randi_range(2, 3)):
		var rocks: Array[Rect2] = []
		if rng.randf() < 0.7:
			rocks.assign([west, north])
		var given: bool = rng.randf() < 0.7
		c.add_group(TOUCH, rocks, ground if rng.randf() < 0.7 else Rect2(),
				rng.randf_range(20.0, 60.0) if given else INF, rng.randf_range(40.0, 160.0) if given else INF)
		var mass: float = [0.0, 1.0, 1.3, 5.0][rng.randi_range(0, 3)]
		for i in range(files * rng.randi_range(1, 7)):
			var start: Vector2 = at + (Vector2(i % files, row + i / files) * pitch).rotated(slant)
			var v: Vector2 = heading * rng.randf_range(0.0, 2.0) * PACE
			if rng.randf() < 0.3:
				v = Vector2.RIGHT.rotated(rng.randf_range(0.0, TAU)) * rng.randf_range(0.0, 3.0) * PACE
			if rng.randf() < 0.2:
				v = Vector2.ZERO
			var k: int = c.add(start, start + v * DELTA, v, mass, TOUCH / 2.0, 30.0, g % 2, g, true, true,
					rng.randf() < 0.04, PACE, Vector2.ZERO, INF, -1, rng.randf() < 0.1, rng.randf())
			c.pos[k] = start   # contact put him back where he stood
			if k > 0 and rng.randf() < 0.1:
				c.dresses[k] = k - 1
			_hold(c, rng, k)
		row = ceili((c.pos.size() as float) / files)
	return c


## Have what stands round man `k` have held him off it this tick, or not.
func _hold(c: PushBackCrowd, rng: RandomNumberGenerator, k: int) -> void:
	var p: Vector2 = c.pos[k]
	var off: float = 0.0 if rng.randf() < 0.7 else rng.randf_range(0.0, 0.02)   # since let go, or not
	c.fence.append(Rect2(p - Vector2(50.0, 50.0), Vector2(50.0 + off, 50.0 + off)))
	c.rock_n[k] = [Vector2(1, 0), Vector2(0, 1), Vector2(1, 1), Vector2.ZERO][rng.randi_range(0, 3)]
	if rng.randf() < 0.05:
		c.fence_n[k] = Vector2(-1, [0, -1][rng.randi_range(0, 1)])
	if rng.randf() < 0.05:
		c.rock_n[k] = Vector2([-1, 0, 1][rng.randi_range(0, 2)], [-1, 1][rng.randi_range(0, 1)])
	if rng.randf() < 0.05:
		for _t in range(rng.randi_range(1, 2)):
			var trunk: Vector2 = p + Vector2.RIGHT.rotated(rng.randf_range(0.0, TAU)) * 12.0
			c.trunk_by[k].append(Vector3(trunk.x, trunk.y, p.distance_to(trunk) + off))


## The crowd of `seed_value`, and the pairs its passes are asked about: every pair, those touching, and
## those of comrades, with the blows that fell.
func _asked(seed_value: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var c: PushBackCrowd = _crowd(rng)
	var out: Dictionary = {"c": c, "pairs": PackedInt32Array(), "touching": PackedInt32Array(),
			"comrades": PackedInt32Array(), "blow": PackedByteArray(), "met": PackedByteArray(),
			"before": c.vel.duplicate()}
	for i in range(c.pos.size()):
		for j in range(i + 1, c.pos.size()):
			if c.pos[i].distance_to(c.pos[j]) > TOUCH * 1.6:
				continue
			var q: int = out["blow"].size()
			out["pairs"].append_array([i, j])
			out["blow"].append(1 if rng.randf() < 0.05 else 0)
			out["met"].append(1 if rng.randf() < 0.2 else 0)
			if PushBackTouch.touching(c, i, j):
				out["touching"].append(q)
			if c.team[i] == c.team[j]:
				out["comrades"].append(q)
	return out


## What each pass leaves of the crowd of `seed_value`, one pass after the other.
func _ended(seed_value: int, native: bool) -> Dictionary:
	NativeSim.enabled = native
	var a: Dictionary = _asked(seed_value)
	var c: PushBackCrowd = a["c"]
	var out: Dictionary = {"vel": a["before"]}
	PushBackComrades._meet(c, a["pairs"], a["comrades"], a["before"])
	out["go_together"] = c.vel.duplicate()
	out["looks"] = SoldierPressStop.settle(c, a["pairs"], a["touching"], a["blow"], a["met"])
	out["press_stop"] = c.vel.duplicate()
	out["held_fast"] = c.held_fast
	PushBackGround._keep_on_ground(c, a["before"], DELTA)
	out["keep_on_ground"] = c.vel.duplicate()
	return out


func _runs() -> Dictionary:
	NativeSim.enabled = true
	return NativeSim.push_back().stop_runs()


func test_contact_ends_the_same_for_every_crowd() -> void:
	if not NativeSim.is_built():
		pending("the C++ library is not built here")
		return
	var began: Dictionary = _runs()
	for seed_value in range(CROWDS):
		var ours: Dictionary = _ended(seed_value, false)
		var theirs: Dictionary = _ended(seed_value, true)
		for key: String in ours:
			assert_true(var_to_bytes(ours[key]) == var_to_bytes(theirs[key]),
					"crowd %d: the same %s" % [seed_value, key])
	var now: Dictionary = _runs()
	for what: String in began:
		assert_gt(now[what], began[what], "the script had the library do its %s" % what)


## The made-up crowds put each pass to work: one that changed nobody would agree about nothing.
func test_the_crowds_give_each_pass_something_to_do() -> void:
	var changed: Dictionary = {"go_together": 0, "press_stop": 0, "keep_on_ground": 0}
	var held: int = 0
	var deep: int = 0
	for seed_value in range(CROWDS):
		var out: Dictionary = _ended(seed_value, false)
		var was: PackedVector2Array = out["vel"]
		for what: String in changed:
			for m in range(was.size()):
				changed[what] += 1 if out[what][m] != was[m] else 0
			was = out[what]
		held += out["held_fast"].count(1)
		deep += 1 if out["looks"] > 3 * _asked(seed_value)["touching"].size() else 0
	for what: String in changed:
		assert_gt(changed[what], CROWDS, "men whose speed %s changed" % what)
	assert_gt(held, CROWDS, "men held fast")
	assert_gt(deep, CROWDS / 8, "crowds where a stop is carried on for more than three passes")


## With no library the three passes still run, on the scripts.
func test_the_scripts_end_contact_alone_when_the_library_is_turned_off() -> void:
	NativeSim.enabled = false
	assert_null(NativeSim.push_back())
	assert_gt(_ended(1, false)["looks"], 0)
