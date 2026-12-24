extends GutTest
## A man on foot ridden into from behind by a horse: by a comrade's (PushBackComrades._go_together) or,
## as he runs, by an enemy's that comes up on him with no hard blow (PushBackStruck). Neither carries
## him off faster than his own legs or a blow drives him.

const DELTA := 1.0 / 60.0
const FOOT_R := 4.5
const HORSE_R := 10.0
const TOUCH := FOOT_R + HORSE_R
## The fastest the footman's own steps take him.
const LEGS := 104.0
## The horse's mass to his, and its speed: faster than his legs and than a blow drives a man.
const HORSE := 6.0
const GALLOP := 170.0
const TICKS := 30


## A man on foot (man 0) going south at `pace`, a horse (man 1) touching him from behind, a little to
## one side, at GALLOP: its rider spurs it back to that speed each tick at 100 wu/s^2. `team`: the
## horse's. Returns the man's mean speed over the ground, the fastest he was left going, and the
## slowest the horse was left going.
func _ridden_into(pace: float, team: int, runs: bool) -> Dictionary:
	var pos: Array = [Vector2.ZERO, Vector2(-0.3, -1.0).normalized() * TOUCH]
	var want: Array = [Vector2(0, pace), Vector2(0, GALLOP)]
	var vel: Array = want.duplicate()
	var left: float = 0.0
	var horse: float = INF
	for _t in range(TICKS):
		var c := SoldierPushBack.Crowd.new()
		c.add_group(2.0 * FOOT_R, [], Rect2(), INF, LEGS)
		c.add_group(2.0 * HORSE_R, [], Rect2(), INF, 2.0 * GALLOP)
		for k in range(2):
			vel[k] = vel[k].move_toward(want[k], 100.0 * DELTA)
			c.add(pos[k], pos[k] + vel[k] * DELTA, vel[k], HORSE if k == 1 else 1.0,
					HORSE_R if k == 1 else FOOT_R, 0.0, team if k == 1 else 0, k, false, false,
					false, INF, Vector2.ZERO, INF, -1, runs and k == 0, 100.0)
		PushBackSettle.settle(c, DELTA)
		for k in range(2):
			pos[k] = c.pos[k]
			vel[k] = c.vel[k]
		left = maxf(left, vel[0].length())
		horse = minf(horse, vel[1].length())
	var seen := {"mean": pos[0].length() / (TICKS * DELTA), "left": left, "horse": horse}
	gut.p("pace %s team %d runs %s: %s" % [pace, team, runs, seen])
	return seen


func test_the_cap_binds() -> void:
	assert_gt(GALLOP, maxf(LEGS, SoldierCombat.KNOCKBACK_SPEED_MAX), "the horse outgoes both")
	assert_false(SoldierCombat.is_hard_collision(GALLOP - LEGS), "and strikes a runner no hard blow")


## A comrade on a horse rides into a man already going as fast as his legs take him, and into one
## walking: the horse hurries the man walking, and neither leaves at the horse's pace.
func test_a_comrades_horse_does_not_carry_a_man_off_faster_than_his_legs() -> void:
	for pace: float in [LEGS, 0.4 * LEGS]:
		var seen := _ridden_into(pace, 0, false)
		assert_lt(float(seen["left"]), LEGS + 0.01, "he goes no faster than his legs go (%s)" % pace)
		assert_lt(float(seen["mean"]), 1.05 * LEGS, "nor is he pushed along faster (%s)" % pace)
	assert_gt(float(_ridden_into(0.4 * LEGS, 0, false)["mean"]), 0.5 * LEGS,
			"control: the horse met him, and hurried him on")


## An enemy rider comes up on a runner, no faster than a hard blow asks: he does not drive the man
## along before him at the horse's pace, tick after tick.
func test_an_enemys_horse_does_not_push_a_runner_along_at_its_own_pace() -> void:
	var seen := _ridden_into(LEGS, 1, true)
	assert_lt(float(seen["left"]), LEGS + 0.01, "he is left no faster than he ran")
	assert_lt(float(seen["mean"]), 1.05 * LEGS, "nor is he pushed along faster")
	assert_lt(float(seen["horse"]), GALLOP - 1.0, "control: the horse met him, and was checked")
