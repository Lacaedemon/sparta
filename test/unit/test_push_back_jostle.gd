extends GutTest
## Two comrades on the move who jostle (PushBackComrades._go_together): the shove carries the one struck
## on as much as it checks the one who struck him, and no pass of the solver adds energy to a crowd.

const DELTA := 1.0 / 60.0
const R := 10.0           # a rider's body radius, wu
const TOUCH := 2.0 * R
const ACCEL := 30.0
const RUN := 100.0
const TICKS := 120


## A rider bears to his left toward the gap he runs for, and a comrade a little ahead at that
## shoulder bears the same way less sharply. He runs on him from his left rear. Returns the way
## across (wu, to the left) that each has gone after TICKS, and the closest they came. `runs`:
## whether both run from the enemy. `masses`: their weights.
func _jostle(runs: bool, masses: Array = [1.0, 1.0]) -> Dictionary:
	var pos: Array = [Vector2(0, 0), Vector2(-21.0, 7.0)]
	var vel: Array = [Vector2(-70, 70), Vector2(-20, 70)]
	var closest: float = INF
	for _t in range(TICKS):
		var c := SoldierPushBack.Crowd.new()
		c.add_group(TOUCH, [])
		for k in range(2):
			c.add(pos[k], pos[k] + vel[k] * DELTA, vel[k], masses[k], R, ACCEL, 0, 0, false, false,
					false, RUN, Vector2.ZERO, ACCEL, -1, runs)
		PushBackSettle.settle(c, DELTA)
		for k in range(2):
			pos[k] = c.pos[k]
			vel[k] = c.vel[k]
		closest = minf(closest, pos[0].distance_to(pos[1]))
	return {"left": [-pos[0].x, -21.0 - pos[1].x], "vel": vel, "closest": closest}


## Neither loses his way across to the other's body: together they carry all of it on, long after
## they have met, whether they run from the enemy or not: a man on the move has no feet planted.
func test_riders_who_jostle_keep_their_way_between_them() -> void:
	for runs: bool in [true, false]:
		var seen := _jostle(runs)
		gut.p("runs %s left %s vel %s closest %.3f" % [runs, seen["left"], seen["vel"], seen["closest"]])
		var total: Vector2 = seen["vel"][0] + seen["vel"][1]
		assert_almost_eq(total.x, -90.0, 0.01, "what the one loses across, the other gains (%s)" % runs)
		assert_almost_eq(total.y, 140.0, 0.01, "and along (%s)" % runs)
		assert_lt(seen["vel"][1].x, -20.0 - 5.0, "the man struck is carried on (%s)" % runs)
		assert_gt(float(seen["closest"]), TOUCH - 0.01, "and neither comes into the other (%s)" % runs)


## A packed crowd of both sides, men of two weights all coming on at its middle: however many passes
## the solver makes, the blows leave it no more energy than it came with.
func test_no_pass_adds_energy_to_a_crowd() -> void:
	var kept: int = SoldierPushBack.iterations
	for passes: int in [1, SoldierPushBack.ITERATIONS, 8 * SoldierPushBack.ITERATIONS]:
		SoldierPushBack.iterations = passes
		var c := SoldierPushBack.Crowd.new()
		c.add_group(TOUCH, [])
		c.add_group(TOUCH, [])
		for k in range(25):
			var at := Vector2(k % 5 - 2, k / 5 - 2) * TOUCH
			var v: Vector2 = -at.normalized() * (40.0 + 5.0 * (k % 7))
			c.add(at, at, v, 6.0 if k % 4 == 0 else 1.0, R, 0.0, k % 2, k % 2, false, false, false, INF,
					Vector2.ZERO, INF, -1, k % 3 == 0, 100.0)
		var had: float = _energy(c)
		PushBackSettle.settle(c, DELTA)
		gut.p("%d passes: energy %.0f of %.0f" % [passes, _energy(c), had])
		assert_lt(_energy(c), 0.9 * had, "%d passes: the crowd loses energy, coming together" % passes)
		assert_gt(_energy(c), 0.0, "control: it is still moving")
	SoldierPushBack.iterations = kept


func _energy(c: SoldierPushBack.Crowd) -> float:
	var sum: float = 0.0
	for k in range(c.vel.size()):
		sum += 0.5 * c.mass[k] * c.vel[k].length_squared()
	return sum


## They share the speed by weight: the heavier the man struck, the less he is carried on.
func test_a_heavier_man_struck_is_carried_on_less() -> void:
	var even := _jostle(true)
	var heavy := _jostle(true, [1.0, 4.0])
	assert_gt(heavy["vel"][1].x, even["vel"][1].x + 1.0, "the heavier man is carried on less")
	assert_almost_eq(heavy["vel"][0].x + 4.0 * heavy["vel"][1].x, -70.0 - 4.0 * 20.0, 0.05,
			"and their momentum across is kept")
