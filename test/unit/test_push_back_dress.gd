extends GutTest
## The touch of the elbow (PushBackDress): a man pressed by the comrade he dresses on steps off with
## him the tick after he feels it, and gives nothing to one pressing from his other side.

const DELTA := 1.0 / 60.0
const R := 4.5
const TOUCH := 2.0 * R
const ACCEL := 30.0
const PACE := 45.0
const MEN := 6
const TICKS := 600        # ten seconds: the rank is at its pace in under half a one


## A rank of MEN standing elbow to elbow along x, man 0 at the right end, each dressing on the man
## to his right (man k on k - 1, man 0 on nobody). Man `driven` steers for `drive`, the others for the
## speed the man on their right went at last tick, as men keeping on him do (SoldierKeeping), and
## yield to the press they felt from him then (SoldierBodies.step) unless `yields` is false, for TICKS
## ticks. The push-back is told whom each dresses on unless `told` is false.
## Returns {"pos", "vel", "closest", "felt" (the first tick each man felt a press, -1 for never)}.
func _rank(driven: int, drive: Vector2, told: bool = true, yields: bool = true) -> Dictionary:
	var pos: Array[Vector2] = []
	var vel: Array[Vector2] = []
	for k in range(MEN):
		pos.append(Vector2(500.0 - k * TOUCH, 300.0))
		vel.append(Vector2.ZERO)
	var closest: float = INF
	var press := PackedVector2Array()
	press.resize(MEN)
	var felt: Array[int] = [-1, -1, -1, -1, -1, -1]
	for t in range(TICKS):
		var c := SoldierPushBack.Crowd.new()
		c.add_group(TOUCH, [])
		var vel_was: Array[Vector2] = vel.duplicate()
		for k in range(MEN):
			var way: Vector2 = drive if k == driven else (vel_was[k - 1] if k > 0 else Vector2.ZERO)
			if yields:
				way = PushBackDress._yield_to(way, press[k])
			var v: Vector2 = vel[k].move_toward(way, ACCEL * DELTA)
			c.add(pos[k], pos[k] + v * DELTA, v, 1.0, R, ACCEL, 0, 0, true, false, false, PACE,
					Vector2.ZERO, ACCEL, k)
			c.dresses[k] = k - 1 if told else -1
		PushBackSettle.settle(c, DELTA)
		press = c.felt
		for k in range(MEN):
			pos[k] = c.pos[k]
			vel[k] = c.vel[k]
			if felt[k] < 0 and press[k] != Vector2.ZERO:
				felt[k] = t
			if k > 0:
				closest = minf(closest, pos[k].distance_to(pos[k - 1]))
	return {"pos": pos, "vel": vel, "closest": closest, "felt": felt}


## The guide bears along his rank, toward the men who dress on him. Each man feels him, or the man
## he moves, and the whole rank steps off with him, elbow to elbow, and is still going with him
## long after it is at his pace. The controls are the same rank told of no dressing, which shuts him
## in, and the same rank moved by his weight alone, no man stepping off with what he felt, which he
## loses more ground getting under way.
func test_a_rank_steps_off_with_the_guide_who_presses_it() -> void:
	var drive := Vector2(-12, 0)
	var seen := _rank(0, drive)
	var shut := _rank(0, drive, false)
	var dragged := _rank(0, drive, true, false)
	gut.p("guide went %.2f, dragging them %.2f, shut in %.2f; closest %.4f; felt %s" % [
			500.0 - seen["pos"][0].x, 500.0 - dragged["pos"][0].x, 500.0 - shut["pos"][0].x,
			seen["closest"], seen["felt"]])
	assert_lt(500.0 - dragged["pos"][0].x, 500.0 - seen["pos"][0].x - 1.0,
			"control: men who do not step off with the press cost him more ground")
	# At ACCEL he is at his pace in 24 ticks, having gone 2.4 wu of the 4.8 he would at pace.
	var due: float = 12.0 * TICKS * DELTA - 12.0 * 12.0 / (2.0 * ACCEL)
	assert_lt(500.0 - shut["pos"][0].x, 0.25 * due, "control: men who do not yield shut him in")
	assert_gt(500.0 - seen["pos"][0].x, 0.95 * due, "the guide goes on at his own pace")
	for k in range(1, MEN):
		assert_almost_eq(seen["vel"][k].x, drive.x, 0.6, "man %d is still going with him" % k)
	assert_gt(float(seen["closest"]), TOUCH - 0.01, "and no man comes into another")


## Each man acts on what he himself felt: in the tick the guide first comes on, the man beside him
## feels him, and nobody else feels anything, since no other man has yet been come at.
func test_only_the_man_beside_him_feels_the_guide_come_on() -> void:
	var felt: Array = _rank(0, Vector2(-12, 0))["felt"]
	assert_eq(felt[0], -1, "the guide dresses on nobody, and feels none")
	assert_eq(felt[1], 0, "the man beside him feels him come at once")
	for k in range(2, MEN):
		assert_gt(felt[k], 0, "man %d feels the man beside him only once that man comes on" % k)


## The man at the far end presses in toward the guide. Nobody yields to him: the man he comes on at
## dresses the other way, so he stops at that man's body and the rank stands.
func test_a_rank_resists_a_man_pressing_toward_the_guide() -> void:
	var seen := _rank(MEN - 1, Vector2(12, 0))
	for k in range(MEN - 1):
		assert_almost_eq(seen["pos"][k].x, 500.0 - k * TOUCH, 1e-3, "man %d holds his ground" % k)
		assert_eq(seen["felt"][k], -1, "man %d feels no press he yields to" % k)


## A block of men keeps what each felt for his next step: the push-back writes it, the step reads
## it, a snapshot carries it, and once the men dress on nobody the push-back keeps none.
func test_a_man_steps_off_with_the_press_he_felt_last_tick() -> void:
	var seen: Array[Vector2] = []
	for pressed: bool in [false, true]:
		var u := _block()
		SoldierBodies.step(u, DELTA)
		var dressed: int = -1
		for i in range(8):
			if u._sim_dresses_on[i] >= 0:
				dressed = i
		u._sim_pressed.resize(8)
		u._sim_pressed.fill(Vector2.ZERO)
		if pressed:
			u._sim_pressed[dressed] = Vector2(-12, 0)
		var v := Unit.new()
		v.max_soldiers = 8
		add_child_autofree(v)
		v.apply_snapshot_dict(u.to_snapshot_dict())
		assert_eq(v._sim_pressed, u._sim_pressed, "a snapshot carries the press")
		var was: Vector2 = u._sim_body_vel[dressed]
		SoldierBodies.step(u, DELTA)
		seen.append(u._sim_body_vel[dressed] - was)
	assert_almost_eq((seen[1] - seen[0]).x, -ACCEL * DELTA, 0.1, "he steps off, on his own legs")
	var rout := _block()
	SoldierBodies.step(rout, DELTA)
	PushBackUnits.resolve([rout], DELTA)
	assert_eq(rout._sim_pressed.size(), 8, "the push-back writes each man's press")
	rout.relational_keeping = false
	SoldierBodies.step(rout, DELTA)
	PushBackUnits.resolve([rout], DELTA)
	assert_eq(rout._sim_pressed.size(), 0, "men who dress on nobody keep no press")


## A comrade falls between the push-back and the next step. The others keep what each felt, so a man
## still steps off with his own press, and nobody takes over the fallen man's or a neighbour's.
func test_a_man_steps_off_with_his_own_press_though_a_comrade_fell() -> void:
	var seen: Array = []
	for pressed: bool in [false, true]:
		var u := _block()
		SoldierBodies.step(u, DELTA)
		assert_true(u._sim_dresses_on[6] >= 0, "setup: the man dresses on a comrade")
		u._sim_pressed.resize(8)
		u._sim_pressed.fill(Vector2.ZERO)
		if pressed:
			u._sim_pressed[6] = Vector2(-12, 0)
			u._sim_pressed[4] = Vector2(0, 12)
		u._sim_soldier_hp[4] = 0.0
		SoldierMelee.reap(u, null)
		assert_eq(u._sim_pressed.size(), 7, "the fallen man's press goes with him")
		SoldierBodies.step(u, DELTA)
		seen.append(u._sim_body_vel.duplicate())
	assert_almost_eq(seen[1][5].x - seen[0][5].x, -ACCEL * DELTA, 0.1, "he steps off")
	for i in [0, 1, 2, 3, 4, 6]:
		assert_eq(seen[1][i], seen[0][i], "man %d felt nothing, and goes as he would" % i)


func _block() -> Unit:
	var u := Unit.new()
	u.max_soldiers = 8
	u.frontage_override = 4
	add_child_autofree(u)
	u.seed_sim_soldiers()
	u.relational_keeping = true
	return u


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
