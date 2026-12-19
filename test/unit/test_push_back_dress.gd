extends GutTest
## The touch of the elbow (PushBackDress): a man pressed by the comrade he dresses on steps off with
## him, and gives nothing to one pressing from his other side.

const DELTA := 1.0 / 60.0
const R := 4.5
const TOUCH := 2.0 * R
const ACCEL := 30.0
const PACE := 45.0
const MEN := 6
const TICKS := 600        # ten seconds: the rank is at its pace in under half a one


## A rank of MEN standing elbow to elbow along x, man 0 at the right end, each dressing on the man
## to his right (man k on k - 1, man 0 on nobody). Man `driven` steers for `drive`, the others for the
## speed the man on their right went at last tick, as men keeping on him do (SoldierKeeping), for
## TICKS ticks. The push-back is told whom each dresses on unless `told` is false.
## Returns {"pos", "vel", "closest"}.
func _rank(driven: int, drive: Vector2, told: bool = true) -> Dictionary:
	var pos: Array[Vector2] = []
	var vel: Array[Vector2] = []
	for k in range(MEN):
		pos.append(Vector2(500.0 - k * TOUCH, 300.0))
		vel.append(Vector2.ZERO)
	var closest: float = INF
	for _t in range(TICKS):
		var c := SoldierPushBack.Crowd.new()
		c.add_group(TOUCH, [])
		var vel_was: Array[Vector2] = vel.duplicate()
		for k in range(MEN):
			var way: Vector2 = drive if k == driven else (vel_was[k - 1] if k > 0 else Vector2.ZERO)
			var v: Vector2 = vel[k].move_toward(way, ACCEL * DELTA)
			c.add(pos[k], pos[k] + v * DELTA, v, 1.0, R, ACCEL, 0, 0, true, false, false, PACE,
					Vector2.ZERO, ACCEL, k)
			c.dresses[k] = k - 1 if told else -1
		PushBackSettle.settle(c, DELTA)
		for k in range(MEN):
			pos[k] = c.pos[k]
			vel[k] = c.vel[k]
			if k > 0:
				closest = minf(closest, pos[k].distance_to(pos[k - 1]))
	return {"pos": pos, "vel": vel, "closest": closest}


## The guide bears along his rank, toward the men who dress on him. Each man feels him, or the man
## he moves, and the whole rank steps off with him, elbow to elbow, and is still going with him
## long after it is at his pace. The control is the same rank, nobody yielding: it shuts him in.
func test_a_rank_steps_off_with_the_guide_who_presses_it() -> void:
	var drive := Vector2(-12, 0)
	var seen := _rank(0, drive)
	var shut := _rank(0, drive, false)
	gut.p("guide went %.2f, nobody yielding %.2f %s; closest %.4f" % [
			500.0 - seen["pos"][0].x, 500.0 - shut["pos"][0].x, shut["pos"], seen["closest"]])
	# At ACCEL he is at his pace in 24 ticks, having gone 2.4 wu of the 4.8 he would at pace.
	var due: float = 12.0 * TICKS * DELTA - 12.0 * 12.0 / (2.0 * ACCEL)
	assert_lt(500.0 - shut["pos"][0].x, 0.25 * due, "control: men who do not yield shut him in")
	assert_gt(500.0 - seen["pos"][0].x, 0.95 * due, "the guide goes on at his own pace")
	for k in range(1, MEN):
		assert_almost_eq(seen["vel"][k].x, drive.x, 0.6, "man %d is still going with him" % k)
	assert_gt(float(seen["closest"]), TOUCH - 0.01, "and no man comes into another")


## The man at the far end presses in toward the guide. Nobody yields to him: the man he comes on at
## dresses the other way, so he stops at that man's body and the rank stands.
func test_a_rank_resists_a_man_pressing_toward_the_guide() -> void:
	var seen := _rank(MEN - 1, Vector2(12, 0))
	for k in range(MEN - 1):
		assert_almost_eq(seen["pos"][k].x, 500.0 - k * TOUCH, 1e-3, "man %d holds his ground" % k)


## The steering tells the push-back whom each man dresses on while the block keeps on its men, and
## nobody once it does not.
func test_the_crowd_knows_whom_each_man_dresses_on() -> void:
	var u := Unit.new()
	u.max_soldiers = 8
	u.frontage_override = 4
	add_child_autofree(u)
	u.seed_sim_soldiers()
	u.relational_keeping = true
	assert_true(u.keeps_relationally(8), "setup: the block keeps on its men")
	var dressers: PackedInt32Array = SoldierKeeping.targets(u, 8)["dressers"]
	SoldierBodies.step(u, DELTA)
	var bodies: Array[Unit] = [u]
	assert_eq(PushBackUnits.gather(bodies).dresses, dressers, "each man's dressing man")
	assert_gt(8 - dressers.count(-1), 0, "setup: men do dress on each other")
	u.relational_keeping = false
	SoldierBodies.step(u, DELTA)
	assert_eq(PushBackUnits.gather(bodies).dresses.count(-1), 8, "on the slots, on nobody")
