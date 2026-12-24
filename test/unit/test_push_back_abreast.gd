extends GutTest
## Comrades marching abreast: a man at another's shoulder, or coming up on his back, gives up only
## the part of his step that goes into him, and marches on (PushBackTouch, PushBackWedge._clear_share,
## PushBackGiveWay).

const DELTA := 1.0 / 60.0
const R := 4.5
const TOUCH := 2.0 * R
const ACCEL := 30.0
const PACE := 45.0
const FAR_ON := Vector2(0, -400)   # a man's place: straight on up the field, past the march
const TICKS := 360


## March men standing at `at`, each steering for his velocity in `drive`, for TICKS ticks, starting
## at it. Returns the slowest any man ever went up the field ("slowest", one per man), and the
## closest any two came ("closest"). Each man's own place lies `place` from him throughout.
func _march(at: Array, drive: Array, place: Vector2 = FAR_ON) -> Dictionary:
	var pos: Array = at.duplicate()
	var vel: Array = drive.duplicate()
	var slowest: Array = drive.map(func(_d: Vector2) -> float: return INF)
	var closest: float = INF
	for _t in range(TICKS):
		var c := SoldierPushBack.Crowd.new()
		c.add_group(TOUCH, [])
		for k in range(pos.size()):
			var v: Vector2 = vel[k].move_toward(drive[k], ACCEL * DELTA)
			c.add(pos[k], pos[k] + v * DELTA, v, 1.0, R, ACCEL, 0, 0, true, false, false, PACE,
					place, ACCEL, k)
		PushBackSettle.settle(c, DELTA)
		for k in range(pos.size()):
			slowest[k] = minf(slowest[k], (pos[k].y - c.pos[k].y) / DELTA)
			pos[k] = c.pos[k]
			vel[k] = c.vel[k]
			for j in range(k):
				closest = minf(closest, pos[k].distance_to(pos[j]))
	return {"slowest": slowest, "closest": closest}


## A man marches a little behind the two at his shoulders, who close in on him across the front as
## they go, until there is no longer room for him between them. He falls back a little at a time,
## and marches on at close to their pace; nobody is brought to a stand. He never loses half his pace
## to them, and they never lose a tenth of theirs.
func test_a_man_between_two_closing_in_on_his_shoulders_marches_on() -> void:
	var seen := _march([Vector2(-8.8, -2.3), Vector2(0, 0), Vector2(8.98, -0.62)],
			[Vector2(2.3, -40), Vector2(0, -40), Vector2(0, -40)])
	gut.p("slowest %s closest %.4f" % [seen["slowest"], seen["closest"]])
	assert_gt(float(seen["slowest"][1]), 0.5 * 40.0, "he never loses half his pace to them")
	assert_gt(float(seen["slowest"][0]), 0.9 * 40.0, "nor does the man on his left")
	assert_gt(float(seen["slowest"][2]), 0.9 * 40.0, "nor the man on his right")
	assert_gt(float(seen["closest"]), TOUCH - 0.01, "and no man comes into another")


## A man comes up on the back of a slower comrade, with a third marching at his shoulder: he
## touches both. He shortens his step to the slower man's and marches on behind him, rather than
## halting or stepping aside as he would for a man coming the other way.
func test_a_man_behind_a_slower_comrade_with_one_at_his_shoulder_keeps_marching() -> void:
	var seen := _march([Vector2(0, -TOUCH - 1.0), Vector2(0, 0), Vector2(TOUCH, 0)],
			[Vector2(0, -34), Vector2(1.0, -40), Vector2(0, -40)])
	gut.p("slowest %s closest %.4f" % [seen["slowest"], seen["closest"]])
	assert_gt(float(seen["slowest"][1]), 0.9 * 34.0, "he keeps to the slower man's pace")
	assert_gt(float(seen["closest"]), TOUCH - 0.01, "and no man comes into another")


## A man marches touching the one ahead of him, a little to his left, and the one at his right
## shoulder, both a shade slower than he, his place moving on just behind him. Stopped short of
## both, he still gets on, so he is in nobody's way: he steps neither aside nor back.
func test_a_man_stopped_by_two_who_still_gets_on_does_not_step_aside() -> void:
	var seen := _march([Vector2(-2.42, -8.67), Vector2(0, 0), Vector2(8.975, -0.62)],
			[Vector2(1.2, -24), Vector2(1.4, -25), Vector2(1.0, -24)], Vector2(0.2, 3.9))
	gut.p("slowest %s closest %.4f" % [seen["slowest"], seen["closest"]])
	assert_gt(float(seen["slowest"][1]), 0.5 * 24.0, "he marches on behind the slower man")


## Two men touch, the one a little behind the other's shoulder, and step off together at one
## velocity. They end as far apart as they began, so neither has come a hair nearer, however far
## the step: measured to where the other stood, the man behind would seem to have walked into him.
func test_men_stepping_together_come_no_nearer() -> void:
	for pace: float in [10.0, PACE, 4.0 * PACE]:
		var c := SoldierPushBack.Crowd.new()
		c.add_group(TOUCH, [])
		var step := Vector2(0, -pace * DELTA)
		for at: Vector2 in [Vector2.ZERO, TOUCH * Vector2(0.9, -sqrt(1.0 - 0.81))]:
			c.add(at, at + step, step / DELTA, 1.0, R, ACCEL, 0, 0, true, false)
		assert_lt(PushBackTouch._excess(c, 0, 1), 1e-5, "the man behind at %.0f wu/s" % pace)
		assert_lt(PushBackTouch._excess(c, 1, 0), 1e-5, "the man ahead at %.0f wu/s" % pace)
