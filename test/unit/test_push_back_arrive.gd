extends GutTest
## A man held at a comrade's shoulder within one step of his own place is on it: he stands there, in
## no doubt, and does not step off after his file leader (PushBackDoubt._on_place, PushBackFollow).

const DELTA := 1.0 / 60.0
const R := 4.5
const TOUCH := 2.0 * R
const ACCEL := 30.0
const PACE := 22.0          # a Spearman's walk
const STEP := PACE * DELTA  # one tick's step at it
const TICKS := 600          # ten seconds: he is at rest in well under one
const STILL := 0.5          # SoldierBodies.REST_SPEED


## Man 0 makes for the origin under his own legs (the arrival of SoldierBodies: the speed he can still
## stop from, reached at ACCEL), from `at` at `vel`. Man 1, his file leader, stands 36 wu ahead of his
## place, and man 2 stands at his shoulder, a hair nearer his place than touching. Returns the
## farthest he was from his place over the second half of TICKS, the fastest he went then, and how
## close he came to man 2.
func _come_to(at: Vector2, vel: Vector2) -> Dictionary:
	var shoulder := Vector2(8.89, -1.38).normalized() * (TOUCH - 0.01)
	var men: Array = [at, Vector2(0, 36), shoulder]
	var v: Vector2 = vel
	var out := {"far": 0.0, "fast": 0.0, "closest": INF}
	for t in range(TICKS):
		var to: Vector2 = -men[0]
		var want: Vector2 = to.normalized() * minf(sqrt(2.0 * ACCEL * to.length()), to.length() / DELTA)
		v = v.move_toward(want, ACCEL * DELTA)
		var c := SoldierPushBack.Crowd.new()
		c.add_group(TOUCH, [])
		c.add(men[0], men[0] + v * DELTA, v, 1.0, R, ACCEL, 0, 0, true, false, false, PACE, to, ACCEL, 0)
		for k in [1, 2]:
			c.add(men[k], men[k], Vector2.ZERO, 1.0, R, ACCEL, 0, 0, true, false, false, PACE,
					Vector2.ZERO, ACCEL, k - 1)
		c.leader[0] = 1
		PushBackSettle.settle(c, DELTA)
		men = [c.pos[0], c.pos[1], c.pos[2]]
		v = c.vel[0]
		out["closest"] = minf(out["closest"], men[0].distance_to(men[2]))
		if t >= TICKS / 2:
			out["far"] = maxf(out["far"], men[0].length())
			out["fast"] = maxf(out["fast"], v.length())
	return out


## The man comes onto his place with a little speed left, a comrade standing at that shoulder, as a
## man of the drill does in the rock's lee. He stops there, and stays: long after he has come to it he
## is at rest and within a step of it, where following his leader took him off it again and again.
func test_a_man_on_his_place_at_a_comrades_shoulder_stands() -> void:
	for start: Array in [[Vector2(-0.005, 0.025), Vector2(0.235, 1.508)], [Vector2(0, 3), Vector2.ZERO],
			[Vector2(-0.4, -2), Vector2(0.5, 8)]]:
		var seen := _come_to(start[0], start[1])
		gut.p("from %s at %s: %s" % [start[0], start[1], seen])
		assert_lte(float(seen["far"]), STEP, "he stays within a step of his place, from %s" % start[0])
		assert_lte(float(seen["fast"]), STILL, "and is at rest, from %s" % start[0])
		assert_gt(float(seen["closest"]), TOUCH - 0.01, "and comes into nobody, from %s" % start[0])


## The rule reaches no farther than that step. A man stopped short with his place a hair beyond it is
## in doubt and follows his leader as ever, and one with it a hair within it stands.
func test_a_man_farther_than_a_step_from_his_place_still_follows_his_leader() -> void:
	for far: float in [1.001, 2.0, 50.0]:
		assert_almost_eq(_held(far * STEP), Vector2(0, STEP), Vector2(1e-4, 1e-4),
				"%.3f steps off: he steps after his leader" % far)
	assert_eq(_held(0.999 * STEP), Vector2.ZERO, "within a step of it: he stands")


## Where man 0, stopped short of man 2 with his place `far` past him, ends his tick; his file leader,
## man 1, stands ahead of him.
func _held(far: float) -> Vector2:
	var c := SoldierPushBack.Crowd.new()
	c.add_group(TOUCH, [])
	for at: Vector2 in [Vector2.ZERO, Vector2(0, 36), Vector2(TOUCH, 0)]:
		c.add(at, at, Vector2.ZERO, 1.0, R, ACCEL, 0, 0, true, false, false, PACE,
				Vector2(far, 0) if at == Vector2.ZERO else Vector2.ZERO, ACCEL, 0)
	c.leader[0] = 1
	PushBackFollow._follow(c, PackedInt32Array([0, 2]), PackedByteArray([1, 0]), DELTA)
	return c.pos[0]


## His place moves when the block marches. A man within a step of it who brushes a comrade is in no
## doubt, and goes on as his own stopping short left him: he is not halted on the march.
func test_a_man_on_a_moving_place_is_not_halted() -> void:
	var c := SoldierPushBack.Crowd.new()
	c.add_group(TOUCH, [])
	var left := Vector2(-0.1, -0.7)   # what stopping short of man 2 left of his step
	c.add(Vector2.ZERO, left, left / DELTA, 1.0, R, ACCEL, 0, 0, true, false, false, PACE,
			Vector2(0.5 * STEP, 0), ACCEL, 0)
	c.add(Vector2(0, -36), Vector2(0, -36.7), Vector2(0, -42), 1.0, R, ACCEL, 0, 0, true, false,
			false, PACE, Vector2.ZERO, ACCEL, 0)
	c.add(Vector2(TOUCH, 0), Vector2(TOUCH, -0.7), Vector2(0, -42), 1.0, R, ACCEL, 0, 0, true,
			false, false, PACE, Vector2.ZERO, ACCEL, 1)
	c.leader[0] = 1
	PushBackFollow._follow(c, PackedInt32Array([0, 2]), PackedByteArray([1, 0]), DELTA)
	assert_almost_eq(c.pos[0], left, Vector2(1e-5, 1e-5), "he takes the step he had left")
	assert_almost_eq(c.vel[0], left / DELTA, Vector2(1e-3, 1e-3), "at the speed he had left")
