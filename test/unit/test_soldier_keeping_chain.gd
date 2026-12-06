extends GutTest
## The keeping chain under load: a 16-wide front, a 16-deep file and a 16 by 16 block through a
## start, an oblique leg and a halt. Each man carries his kept men's start-of-tick velocity less the
## share s of his offset he actually takes up this tick, so his step is a blend of repeating the
## kept man's last step and stepping onto his place, and his lag behind the kept man's track
## shrinks by 1 - s each tick whatever clamp sets s (transfer z^-1 where none binds). The derived
## bounds: no man outruns the guide; once the guide halts none steps back faster than the guide
## settles on his mark plus one tick of body acceleration (the most a bounded-acceleration body can
## carry past a desired velocity of zero); none overshoots his final place by more than one tick of
## the guide's march (the one-tick lag); and the block stands in shape at the end.

const DT := 1.0 / 60.0
const NONE := SoldierKeepingPlan.NONE
## Float slack on the speed bounds (wu/s): far under any gait.
const SPEED_EPS := 0.05
## How far a halted man may stand off his place (wu): a fortieth of the 18 wu rank pitch.
const SHAPE_TOL := 0.45
## Steps for a leg of 120 wu ahead then 80 wu on the oblique at a walk (about 5 s, 300 steps), the
## halt, and every link of a 16-man chain coming to rest.
const CHAIN_STEPS := 1500


func _unit(count: int, frontage: int, uid: int) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = count
	u.frontage_override = frontage
	add_child_autofree(u)
	u.uid = uid
	u.facing = Vector2.DOWN
	u.position = Vector2(300.0, 200.0)
	u.seed_sim_soldiers()
	u.relational_keeping = true
	return u


func _guide(u: Unit, count: int) -> int:
	return SoldierKeepingPlan.plan(u._sim_soldier_file.slice(0, count), u.soldier_ranks(count))["guide"]


## Marches `u` ahead and then on `oblique` and halts, and checks the derived bounds.
func _check_chain(u: Unit, count: int, oblique: Vector2, what: String) -> void:
	assert_true(u.keeps_relationally(count), "the %s keeps on its men" % what)
	var guide: int = _guide(u, count)
	var g: Vector2 = u._sim_soldier_pos[guide]
	var mark: Vector2 = g + Vector2(0.0, 120.0) + oblique
	u.guide_path = PackedVector2Array([g + Vector2(0.0, 120.0), mark])
	var dir: Vector2 = oblique.normalized()
	var peak: float = 0.0
	var reverse: float = 0.0
	var guide_peak: float = 0.0
	var guide_reverse: float = 0.0
	var worst: float = 0.0
	var furthest := PackedFloat32Array()
	furthest.resize(count)
	furthest.fill(-INF)
	var halted := false
	for _s in range(CHAIN_STEPS):
		var places: PackedVector2Array = SoldierKeeping.targets(u, count)["places"]
		for i in range(count):
			if i != guide:
				worst = maxf(worst, u._sim_soldier_pos[i].distance_to(places[i]))
		SoldierBodies.step(u, DT)
		halted = halted or u._sim_soldier_pos[guide].distance_to(mark) < 0.01
		for i in range(count):
			var speed: float = u._sim_body_vel[i].length()
			var back: float = -u._sim_body_vel[i].dot(dir) if halted else 0.0
			furthest[i] = maxf(furthest[i], u._sim_soldier_pos[i].dot(dir))
			if i == guide:
				guide_peak = maxf(guide_peak, speed)
				guide_reverse = maxf(guide_reverse, back)
			else:
				peak = maxf(peak, speed)
				reverse = maxf(reverse, back)
	assert_true(halted, "the guide halts on his mark")
	assert_true(peak <= u.move_speed * u.superphysical_speed_frac,
			"no man of the %s passes the superphysical cap (peak %.2f)" % [what, peak])
	assert_true(guide_peak <= u.guide_speed() + SPEED_EPS, "the guide walks at his gait")
	assert_true(peak <= guide_peak + SPEED_EPS,
			"no man of the %s outruns the guide's %.2f wu/s (peak %.2f)" % [what, guide_peak, peak])
	var settle: float = maxf(u.accel, SoldierBodies.BODY_ACCEL_FLOOR) * DT
	assert_true(reverse <= guide_reverse + settle,
			"no man of the %s steps back after the halt (%.3f wu/s against %.3f + %.3f)" % [what,
			reverse, guide_reverse, settle])
	assert_true(worst < 0.5 * u.rank_pitch_wu(),
			"no man of the %s falls half a pitch off his place (worst %.3f wu)" % [what, worst])
	var places: PackedVector2Array = SoldierKeeping.targets(u, count)["places"]
	var overshoot: float = 0.0
	var off: float = 0.0
	for i in range(count):
		overshoot = maxf(overshoot, furthest[i] - u._sim_soldier_pos[i].dot(dir))
		off = maxf(off, u._sim_soldier_pos[i].distance_to(places[i]))
	assert_true(overshoot <= u.guide_speed() * DT,
			"no man of the %s overshoots his final place by more than one tick's march (%.3f wu)"
			% [what, overshoot])
	assert_true(off < SHAPE_TOL, "the %s stands in shape (worst %.3f wu off)" % [what, off])


func test_a_16_wide_front_keeps_through_a_half_left_leg() -> void:
	# The block faces +y, so its left is +x.
	_check_chain(_unit(32, 16, 1), 32, Vector2(80.0, 80.0), "16-wide front")


func test_a_16_wide_front_keeps_through_a_half_right_leg() -> void:
	_check_chain(_unit(32, 16, 2), 32, Vector2(-80.0, 80.0), "16-wide front")


func test_a_16_deep_file_keeps_through_a_half_left_leg() -> void:
	_check_chain(_unit(16, 1, 3), 16, Vector2(80.0, 80.0), "16-deep file")


func test_a_16_deep_file_keeps_through_a_half_right_leg() -> void:
	_check_chain(_unit(16, 1, 4), 16, Vector2(-80.0, 80.0), "16-deep file")


func test_a_16_by_16_block_keeps_through_a_half_left_leg() -> void:
	_check_chain(_unit(256, 16, 5), 256, Vector2(80.0, 80.0), "16 by 16 block")


func test_a_fast_closing_rate_does_not_outrun_the_guide() -> void:
	# At 10/s the stopping-distance cap (sqrt(2 a d)) binds on the march; the carried share shrinks
	# with the share taken, so no man outruns the guide.
	var u := _unit(256, 16, 6)
	u.keep_close_rate = 10.0
	_check_chain(u, 256, Vector2(80.0, 80.0), "16 by 16 block closing at 10/s")


func test_a_closing_rate_at_or_below_zero_is_refused() -> void:
	var u := _unit(4, 2, 7)
	u.keep_close_rate = 0.0
	assert_eq(u.keep_close_rate, Unit.KEEP_CLOSE_RATE, "a man who never closed would never recover")
	u.keep_close_rate = -3.0
	assert_eq(u.keep_close_rate, Unit.KEEP_CLOSE_RATE, "nor one who walked away from his place")


## How far each man of `u` falls off his place after the guide is knocked back at `kick` mid-march;
## returns {"near", "far"}: the worst over the men nearer the guide than half the chain's depth in
## links, and over the rest, and checks the block recovers its shape.
func _knock(u: Unit, count: int, kick: Vector2) -> Dictionary:
	var guide: int = _guide(u, count)
	var k: Dictionary = SoldierKeeping.targets(u, count)
	var depth := PackedInt32Array()
	depth.resize(count)
	var deepest: int = 0
	for i in range(count):
		var j: int = i
		while j != guide:
			j = SoldierKeepingPlan.keeps_on(j, k["leaders"], k["dressers"])
			depth[i] += 1
		deepest = maxi(deepest, depth[i])
	u.guide_path = PackedVector2Array([u._sim_soldier_pos[guide] + Vector2(0.0, 200.0)])
	var near: float = 0.0
	var far: float = 0.0
	for s in range(1500):
		if s == 120:
			u._sim_body_vel[guide] = kick
		var places: PackedVector2Array = SoldierKeeping.targets(u, count)["places"]
		for i in range(count):
			var off: float = u._sim_soldier_pos[i].distance_to(places[i]) if i != guide else 0.0
			if 2 * depth[i] <= deepest:
				near = maxf(near, off)
			else:
				far = maxf(far, off)
		SoldierBodies.step(u, DT)
	var places: PackedVector2Array = SoldierKeeping.targets(u, count)["places"]
	for i in range(count):
		assert_true(u._sim_soldier_pos[i].distance_to(places[i]) < SHAPE_TOL,
				"man %d stands on his place again" % i)
	return {"near": near, "far": far}


func test_a_knock_to_the_guide_does_not_grow_down_a_file() -> void:
	# The guide, marching at a walk, is knocked back to 20 wu/s against the march.
	var r: Dictionary = _knock(_unit(16, 1, 8), 16, Vector2(0.0, -20.0))
	assert_true(r["far"] <= r["near"],
			"the rear half of the file falls no further off than the front half (%.2f, %.2f wu)"
			% [r["far"], r["near"]])
