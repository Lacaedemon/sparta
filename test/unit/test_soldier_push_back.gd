extends GutTest
## Body contact between soldiers (SoldierPushBack): a man stops short of his comrades of his own
## accord, no two bodies overlap whatever either man steers for, a pressed man pushes back with his
## own strength, and each man's compression (the force pressed on him, rock included) is noted.

const DELTA := 1.0 / 60.0
const R := 4.5            # a foot soldier's body radius, wu
const TOUCH := 2.0 * R
const MASS := 1.0
const ACCEL := 30.0       # a foot soldier's body acceleration, wu/s^2
const STRENGTH := MASS * ACCEL
const PACE := 45.0        # a foot soldier's walking speed, wu/s
const RUN := 90.0         # a foot soldier's sprint (Unit.move_speed), wu/s
const TICKS := 240
## What the solver's last pass may leave of an overlap in a press several men deep, wu (0.5 mm):
## its passes are a convergence count, so a deep press settles to within this, not to zero.
const SLACK := 0.01

var _iterations: int = SoldierPushBack.ITERATIONS


func before_each() -> void:
	_iterations = SoldierPushBack.iterations
	SoldierPushBack.iterations = SoldierPushBack.ITERATIONS


func after_each() -> void:
	SoldierPushBack.iterations = _iterations


## A man of the crowd: where he stands, and how he drives (`drive`, a velocity he walks at).
class Man:
	var pos: Vector2
	var vel: Vector2 = Vector2.ZERO
	var drive: Vector2 = Vector2.ZERO
	var stops: bool = true
	var strength: float = STRENGTH
	var team: int = 0
	var group: int = 0
	var down: bool = false
	var mass: float = MASS
	## The file of his place in his unit's order (SoldierPushBack.Crowd.file): -1, none dealt.
	var file: int = -1
	## The points he walks to in turn, the last his place (none: he walks at `drive`).
	var goals: Array[Vector2] = []
	## With no goals, the place he waits to walk to while he stands at `drive` (Vector2.INF: none),
	## as a man of a file waiting his turn in a drill knows his place before he steps off.
	var waits_for: Vector2 = Vector2.INF
	var pressed: bool = false   # whether he was held fast last tick (Crowd.in_press)
	var held := PackedInt32Array()   # the men he felt held fast against him last tick (Crowd.held_last)
	var ways := PackedVector2Array()   # the way he felt each held (Crowd.held_last_way)

	func _init(p: Vector2, d: Vector2 = Vector2.ZERO, s: bool = true) -> void:
		pos = p
		drive = d
		stops = s


## One tick for `men`: each steps his own velocity toward his drive at ACCEL, as a body step does,
## then the crowd resolves contact, each man remembering whom he felt held fast last tick. `rocks`, the drawn block rects, grown by R for the backstop.
## Returns the crowd as resolved (its compression read off it).
## `ground`, the ground the men may be pushed about on (no area: none).
func _tick(men: Array, rocks: Array[Rect2] = [], ground: Rect2 = Rect2()) -> SoldierPushBack.Crowd:
	var c := SoldierPushBack.Crowd.new()
	var grown: Array[Rect2] = []
	for r in rocks:
		grown.append(r.grow(R))
	c.add_group(TOUCH, grown, ground)
	c.add_group(TOUCH, grown, ground)
	for m: Man in men:
		var place := Vector2.ZERO   # his way to his place, the last of his goals
		if not m.goals.is_empty():
			if m.goals.size() > 1 and m.pos.distance_to(m.goals[0]) < 0.5:
				m.goals.pop_front()
			var to: Vector2 = m.goals[0] - m.pos
			m.drive = to.limit_length(minf(PACE, sqrt(2.0 * ACCEL * to.length())))
			place = m.goals[m.goals.size() - 1] - m.pos
		elif m.waits_for.is_finite():
			place = m.waits_for - m.pos
		var v: Vector2 = m.vel.move_toward(m.drive, ACCEL * DELTA)
		var held: bool = not rocks.is_empty() and not PathField.inside_any_rect(m.pos, rocks)
		var k: int = c.add(m.pos, m.pos + v * DELTA, v, m.mass, R, m.strength, m.team, m.group,
				m.stops, held, m.down, PACE, place, ACCEL, m.file, false, 0.0, m.pressed)
		c.held_last[k] = m.held
		c.held_last_way[k] = m.ways
	PushBackSettle.settle(c, DELTA)
	for k in range(men.size()):
		men[k].pos = c.pos[k]
		men[k].vel = c.vel[k]
		men[k].pressed = not c.held_fast.is_empty() and c.held_fast[k] == 1
		men[k].held = PackedInt32Array()
		men[k].ways = PackedVector2Array()
	for q in range(0, c.held_by.size(), 2):
		var mine: PackedInt32Array = men[c.held_by[q]].held
		var ways: PackedVector2Array = men[c.held_by[q]].ways
		if not mine.has(c.held_by[q + 1]):
			mine.append(c.held_by[q + 1])
			ways.append(c.held_way[q >> 1])
			men[c.held_by[q]].held = mine
			men[c.held_by[q]].ways = ways
	return c


func _closest(men: Array) -> float:
	var best: float = INF
	for a in range(men.size()):
		for b in range(a + 1, men.size()):
			best = minf(best, men[a].pos.distance_to(men[b].pos))
	return best


# --- stopping short ---------------------------------------------------------------------------

func test_a_man_walking_at_a_standing_comrade_stops_short_of_his_body() -> void:
	var walker := Man.new(Vector2(0, 0), Vector2(40, 0))
	var stander := Man.new(Vector2(30, 0))
	var men := [walker, stander]
	var most := 0.0
	var closest := INF
	# TICKS covers the walk up and the stop (he halts by tick 90); going round adds a step aside
	# of a body's width from rest and a walk past him, about as long again, so 2 x TICKS (he
	# clears the man's far side at about tick 240).
	for _t in range(2 * TICKS):
		var c := _tick(men)
		closest = minf(closest, _closest(men))
		most = maxf(most, maxf(c.compression[0], c.compression[1]))
	assert_almost_eq(closest, TOUCH, 1e-3, "he walks up to the man and stops at his body")
	assert_almost_eq(stander.pos.x, 30.0, 1e-4, "the man he stopped short of was never pushed")
	assert_eq(most, 0.0, "a man who stops short of another presses on no one")
	# A walker stopped short goes around; the man standing holds (the rule of the road). The two
	# here deal no files; a walker behind a man of his own file waits on him instead, so the file
	# keeps its order (test_a_man_keeps_behind_the_man_of_his_file_between_him_and_his_place).
	assert_gt(walker.pos.x, stander.pos.x + TOUCH, "he goes round the man and on past him")


## Whether the first of two men at x `at` (y = 0), of files `files`, making for places at x `to`,
## keeps behind the second rather than going round him (PushBackLanes._keeps_behind).
func _keeps_behind(at: Array, to: Array, files: Array, groups: Array = [0, 0]) -> bool:
	var c := SoldierPushBack.Crowd.new()
	c.add_group(TOUCH, [])
	c.add_group(TOUCH, [])
	for k in range(2):
		var p := Vector2(at[k], 0)
		c.add(p, p, Vector2.ZERO, MASS, R, 1.0, 0, groups[k], true, false, false, PACE,
				Vector2(to[k], 0) - p, ACCEL, files[k])
	return PushBackLanes._keeps_behind(c, 0, 1)


## A walker stopped short of a man of his own file between him and his place waits on him rather
## than going round, whichever way the file walks; a man out of his order in it, or of another
## file, or of a unit that deals no files, goes round as any comrade does: a file keeps its order.
func test_a_man_keeps_behind_the_man_of_his_file_between_him_and_his_place() -> void:
	assert_true(_keeps_behind([0.0, 10.0], [25.0, 35.0], [3, 3]),
			"walking forward, behind the man ahead of him in his file: he waits on him")
	assert_true(_keeps_behind([0.0, -10.0], [-20.0, -30.0], [3, 3]),
			"stepping back, the rear rank leading: he waits on the man ahead of him in the walk")
	assert_false(_keeps_behind([0.0, 10.0], [35.0, 25.0], [3, 3]),
			"his place is past the other man's: out of his order, he passes him")
	assert_false(_keeps_behind([0.0, 10.0], [25.0, 35.0], [3, 4]),
			"a man of another file: he goes round him")
	assert_false(_keeps_behind([0.0, 10.0], [25.0, 35.0], [3, 3], [0, 1]),
			"a man of another unit with the same file number: he goes round him")
	assert_false(_keeps_behind([0.0, 10.0], [25.0, 35.0], [-1, -1]),
			"a unit that deals no files: he goes round him")


## A man who stands on his place when a blow sets him moving has nowhere to go, so he does not leave
## it to go round a man of his file, on whichever side of him that man stands. He does make way for
## one whose own place lies past him.
func test_a_man_knocked_on_his_own_place_does_not_leave_it_to_go_round_his_file_mate() -> void:
	assert_true(_keeps_behind([0.0, 10.0], [0.0, 10.0], [3, 3]), "the man before him in the file")
	assert_true(_keeps_behind([0.0, -10.0], [0.0, -10.0], [3, 3]), "the man behind him in the file")
	assert_true(_keeps_behind([0.0, 10.0], [0.0, 12.0], [3, 3]), "a man still on his way to his place")
	assert_false(_keeps_behind([0.0, 10.0], [0.0, -10.0], [3, 3]),
			"a man who has to pass him to reach his place: he steps aside for him")


## A man coming into his file from beside it, level with the man he is to stand next to and a little
## ahead of him on the way to his place, has nobody before him to wait on: he goes round that man's
## shoulder. The man a pace behind him in the file still waits.
func test_a_man_at_his_file_mates_shoulder_does_not_wait_on_him() -> void:
	var at: Array[Vector2] = [Vector2(9, 0), Vector2(0, -0.5)]
	var to: Array[Vector2] = [Vector2(0.8, 17.3), Vector2(0.8, -0.7)]
	var c := SoldierPushBack.Crowd.new()
	c.add_group(TOUCH, [])
	for k in range(2):
		c.add(at[k], at[k], Vector2.ZERO, MASS, R, 1.0, 0, 0, true, false, false, PACE, to[k] - at[k],
				ACCEL, 3)
	assert_false(PushBackLanes._keeps_behind(c, 0, 1), "his way leads on past the man at his shoulder")
	assert_true(_keeps_behind([0.0, 10.0], [25.0, 35.0], [3, 3]), "a man behind another waits on him")


## A file leader standing at x 30, waiting his turn to step off to his place at x 100, and a man of
## file `files[1]` walking up on him along the file to his own place at x `to`, as
## test_a_man_walking_at_a_standing_comrade_stops_short_of_his_body stages two men of no file.
## Returns the leader (index 0) and the walker (index 1) after `ticks`, and the most the walker
## came off the file's line.
func _held_file(files: Array, to: float, ticks: int) -> Array:
	var leader := Man.new(Vector2(30, 0))
	leader.file = files[0]
	leader.waits_for = Vector2(100, 0)
	var behind := Man.new(Vector2(0, 0))
	behind.file = files[1]
	behind.goals = [Vector2(to, 0)]
	var men := [leader, behind]
	var off: float = 0.0
	for _t in range(ticks):
		_tick(men)
		off = maxf(off, absf(behind.pos.y))
	return [leader, behind, off]


## A walker stopped short behind a man of his own file whose place is beyond his own waits
## on him (PushBackLanes._keeps_behind), and the file keeps its order: he never comes up beside
## him. A man of the same file whose place is past the leader's is out of his order and goes round
## him, as does a man of another file (the controls: the leader held short is in his way); the
## places, not only where the two stand, decide it.
func test_a_walker_stopped_short_behind_his_file_leader_waits_on_him() -> void:
	var same: Array = _held_file([3, 3], 70.0, 2 * TICKS)
	var past: Array = _held_file([3, 3], 130.0, 2 * TICKS)
	var other: Array = _held_file([3, 4], 70.0, 2 * TICKS)
	for run: Array in [same, past, other]:
		gut.p("leader %s, walker %s, off %.2f" % [run[0].pos, run[1].pos, run[2]])
	assert_gt(other[2], R, "control: a man of another file stopped short of him goes round him")
	assert_gt(past[2], R, "control: his place past the leader's, he goes round him")
	assert_lt(same[2], R, "he waits on his file leader in the file, never going round him")
	assert_lt(same[1].pos.x, same[0].pos.x - R, "the man behind stays behind his leader")


## A man running flat out sheds speed at no more than his brake, so he needs RUN^2 / (2 ACCEL) wu
## to pull up. Runs him at a comrade standing `gap` wu of room ahead (body edge to body edge);
## returns the closest they came and the most compression on each.
func _run_at(gap: float) -> Dictionary:
	var runner := Man.new(Vector2(0, 0), Vector2(RUN, 0))
	runner.vel = Vector2(RUN, 0)
	var stander := Man.new(Vector2(TOUCH + gap, 0))
	var men := [runner, stander]
	var closest := INF
	var pressed := [0.0, 0.0]
	for _t in range(600):
		var c := _tick(men)
		closest = minf(closest, _closest(men))
		for k in range(2):
			pressed[k] = maxf(pressed[k], c.compression[k])
	return {"closest": closest, "pressed": pressed, "runner": runner}


## A comrade cut across a running man's path inside his stopping distance: he cannot stop short,
## so he runs into him, as if shoved; their bodies never overlap, and the blow presses on both.
func test_a_runner_blocked_inside_his_stopping_distance_collides() -> void:
	var seen := _run_at(0.25 * RUN * RUN / (2.0 * ACCEL))
	assert_gte(seen["closest"], TOUCH - SLACK, "their bodies never overlap")
	assert_gt(seen["pressed"][0], 0.0, "the runner feels the blow")
	assert_gt(seen["pressed"][1], 0.0, "and so does the man he runs into")


## The same comrade standing beyond the runner's stopping distance: he pulls up short of him, and,
## stopped short, goes round him.
func test_a_runner_blocked_beyond_his_stopping_distance_stops_short() -> void:
	var gap: float = 1.5 * RUN * RUN / (2.0 * ACCEL)
	var seen := _run_at(gap)
	assert_almost_eq(seen["closest"], TOUCH, 1e-3, "he pulls up at the man's body")
	assert_eq(seen["pressed"], [0.0, 0.0], "pressing on no one")
	assert_gt(seen["runner"].pos.x, 2.0 * TOUCH + gap, "and goes round him and on past")


## A man driven into a standing comrade (he does not stop short) is held off him, and the blow, too
## hard for the stander's grip on the ground, carries both on together along the line between them
## at the speed their momentum gives them; each keeps his speed along the other's body, and a man
## touching nobody keeps the velocity his own step gave him.
func test_contact_trims_only_the_speed_into_the_body_and_only_of_men_touching() -> void:
	var runner := Man.new(Vector2(0, 0), Vector2(60, 20), false)
	runner.vel = Vector2(60, 20)
	var stander := Man.new(Vector2(TOUCH + 0.5, 0))
	var free := Man.new(Vector2(0, 200), Vector2(60, 20))
	free.vel = Vector2(59, 20)
	var men := [runner, stander, free]
	_tick(men)
	assert_gte(_closest(men), TOUCH - SLACK, "his body is held off the man's")
	var n: Vector2 = (runner.pos - stander.pos).normalized()
	var came: Vector2 = Vector2(60, 20)   # at his drive already, so his step leaves his speed as it was
	var blow: float = -came.dot(n) * MASS / 2.0   # the momentum passing between two equal weights
	assert_gt(blow, SoldierCombat.STATIC_FRICTION_THRESHOLD * MASS, "precondition: it beats his grip")
	assert_almost_eq(runner.vel, came + n * blow / MASS, Vector2(1e-4, 1e-4),
			"he loses the blow's momentum along the line between them, and nothing across it")
	assert_almost_eq(stander.vel, -n * blow / MASS, Vector2(1e-4, 1e-4), "the man he ran into gains it")
	assert_eq(free.vel, Vector2(59.5, 20), "a man touching nobody keeps his own step's velocity")


## A blow too light for the stander's grip on the ground does not move him: the man who came into him
## is stopped along the line between them and keeps only his speed along his body, and the stander is
## still at rest long after, the man still leaning on him.
func test_a_light_blow_does_not_move_a_man_with_his_feet_planted() -> void:
	var runner := Man.new(Vector2(0, 0), Vector2(30, 0), false)
	runner.vel = Vector2(30, 5)
	var stander := Man.new(Vector2(TOUCH + 0.25, 0))
	var men := [runner, stander]
	assert_lt(30.0 * MASS / 2.0, SoldierCombat.STATIC_FRICTION_THRESHOLD * MASS,
			"precondition: the blow is under his grip")
	for t in range(TICKS):
		_tick(men)
		var n: Vector2 = (runner.pos - stander.pos).normalized()
		if t == 0:
			assert_gte(runner.vel.dot(n), -1e-4, "he keeps no speed into the man")
			assert_gt(runner.vel.length(), 4.0, "but keeps his speed along him")
		if stander.vel.length() > 1e-4:
			fail_test("tick %d: the blow set him moving at %s" % [t, stander.vel])
			return
	assert_gte(_closest(men), TOUCH - SLACK, "nor does the man come into him")


## A man lying felled is under the press: a comrade walking over him neither stops short of him
## nor is held off him, and nobody is pressed by him.
func test_nobody_stops_short_of_or_is_held_off_a_fallen_man() -> void:
	var walker := Man.new(Vector2(0, 0), Vector2(30, 0))
	walker.vel = Vector2(30, 0)
	var fallen := Man.new(Vector2(TOUCH, 0))
	fallen.down = true
	var men := [walker, fallen]
	var c: SoldierPushBack.Crowd
	for _t in range(30):
		c = _tick(men)
	assert_gt(walker.pos.x, TOUCH, "he walks on over the fallen man")
	assert_eq(fallen.pos, Vector2(TOUCH, 0), "the fallen man is not shoved")
	assert_eq(c.compression[0], 0.0, "and nobody is pressed")


## A man who gets up under a comrade standing on him steps out at walking pace, never thrown clear
## in one tick; within a few steps they stand touching.
func test_a_man_getting_up_under_a_comrade_steps_out_at_walking_pace() -> void:
	var stander := Man.new(Vector2(0, 0))
	var riser := Man.new(Vector2(2, 0))
	var men := [stander, riser]
	var fastest := 0.0
	for _t in range(60):
		var before: float = riser.pos.x - stander.pos.x
		_tick(men)
		fastest = maxf(fastest, (riser.pos.x - stander.pos.x - before) / DELTA)
	assert_lte(fastest, PACE + 1e-3, "they part no faster than a man walks")
	assert_almost_eq(_closest(men), TOUCH, 1e-3, "and end standing touching")


func test_a_man_follows_a_comrade_walking_away_without_stopping() -> void:
	var leader := Man.new(Vector2(TOUCH, 0), Vector2(30, 0))
	leader.vel = Vector2(30, 0)
	var follower := Man.new(Vector2(0, 0), Vector2(30, 0))
	follower.vel = Vector2(30, 0)
	var men := [leader, follower]
	for _t in range(60):
		_tick(men)
	assert_almost_eq(follower.pos.x, 30.0, 1e-3, "he keeps step behind a man drawing away as fast")
	assert_almost_eq(leader.pos.x - follower.pos.x, TOUCH, 1e-3, "touching, never inside him")


func test_a_man_goes_round_a_comrade_across_his_way() -> void:
	var walker := Man.new(Vector2(0, 0), Vector2(30, 10))
	var stander := Man.new(Vector2(TOUCH, 0))
	var men := [walker, stander]
	for _t in range(120):
		_tick(men)
	assert_gt(walker.pos.y, 10.0, "he slides along the man's body instead of standing stuck")
	assert_gte(_closest(men), TOUCH - SLACK, "and never into it")


## Two comrades stand a body's width either side of a walker's line, out on the field as men of
## a block do (500 wu from the origin), one of them a hair inside it, within the roundoff of where
## he stands: their bodies leave him a lane his width. He walks on between them at his pace: his
## way only grazes them, so he has no speed into either to shed, and sliding along the one is
## sliding along the other, so he is not wedged. Read at the grazing body, braking for it, or
## halting as wedged, stood him still between them once a rank, as a column came up an interval
## in the explicatio.
func test_a_man_passes_at_his_pace_between_two_comrades_a_body_either_side_of_his_way() -> void:
	var at := Vector2(500, 300)
	var hair: float = 0.25 * SoldierPushBack.ROUNDOFF * at.length()
	var walker := Man.new(at, Vector2(PACE, 0))
	walker.vel = Vector2(PACE, 0)
	var left := Man.new(at + Vector2(30, -TOUCH + hair))
	var right := Man.new(at + Vector2(30, TOUCH))
	var men := [walker, left, right]
	var slowest := INF
	var closest := INF
	for _t in range(60):
		_tick(men)
		slowest = minf(slowest, walker.vel.x)
		closest = minf(closest, minf(walker.pos.distance_to(left.pos), walker.pos.distance_to(right.pos)))
	assert_gt(walker.pos.x, at.x + 30.0 + TOUCH, "he is through")
	assert_almost_eq(slowest, PACE, 1e-3, "at his pace all the way, never braking or halted")
	# Bodies are stored as 32-bit floats. The walker's y (300) is exact; the left man's placed y
	# rounds by up to half an ulp of it, which is all the lane can lose.
	var half_ulp: float = 0.5 * pow(2.0, floorf(log(absf(left.pos.y)) / log(2.0)) - 23.0)
	assert_gte(closest, TOUCH - hair - half_ulp,
			"and no nearer either than the lane they leave him")
	assert_eq(left.pos, at + Vector2(30, -TOUCH + hair), "nobody was pushed")
	assert_eq(right.pos, at + Vector2(30, TOUCH), "nobody was pushed")


func test_a_man_does_not_stop_short_of_a_foe() -> void:
	var walker := Man.new(Vector2(0, 0), Vector2(30, 0))
	var foe := Man.new(Vector2(30, 0))
	foe.team = 1
	foe.group = 1
	var men := [walker, foe]
	var most := 0.0
	for _t in range(TICKS):
		var c := _tick(men)
		most = maxf(most, c.compression[1])
	assert_gt(most, 0.0, "he closes on a foe until their bodies meet, and presses him")
	assert_gte(_closest(men), TOUCH - SLACK, "yet no body goes into the other")


## A horseman riding at 35 wu/s into a standing foe touching his horse's chest is not stopped dead,
## as against rock: they collide. Their momentum carries them on together, the rider's and horse's
## mass (SoldierCombat.profile_for with LoadoutRegistry.MOUNT_WARHORSE, in units of the 80 kg foot
## soldier) against the foot soldier's 1, and the foe's legs take back no more than his strength
## for the tick. Together that is 35 m / (m + 1) wu/s, less at most STRENGTH * DELTA / (m + 1).
func test_a_horseman_riding_into_a_foe_carries_him_back_by_their_masses() -> void:
	var horse: float = SoldierCombat.profile_for(true, false, false, 1.0, 0,
			LoadoutRegistry.MOUNT_WARHORSE)["mass"]
	var rider := Man.new(Vector2(0, 0), Vector2(35, 0), false)
	rider.vel = Vector2(35, 0)
	rider.mass = horse
	var foe := Man.new(Vector2(TOUCH, 0))
	foe.team = 1
	foe.group = 1
	var men := [rider, foe]
	var c := _tick(men)
	var together: float = 35.0 * horse / (horse + 1.0)
	var legs: float = STRENGTH * DELTA / (horse + 1.0)
	assert_between(rider.vel.x, together - legs - 1e-4, together + 1e-4,
			"the rider goes on at the pair's shared speed, slowed only by the foe's mass and legs")
	assert_almost_eq(foe.vel.x, rider.vel.x, 1e-4, "the foe is carried back at that speed")
	assert_gt(c.compression[0], 0.0, "the blow presses on the rider (SoldierSqueeze)")
	assert_gt(c.compression[1], 0.0, "and on the foe")
	assert_gte(_closest(men), TOUCH - SLACK, "and no body goes into the other")


## Two foes running head-on into each other at 30 wu/s, one three times the other's mass: the heavier
## drives the lighter back. Their shared speed is (1 * 30 - 3 * 30) / (1 + 3) = -15 wu/s. Neither
## came at the other further than he stepped himself, so parting their bodies (_part) presses
## neither and spends none of the lighter man's strength: his legs take back all of it,
## STRENGTH * DELTA / (1 + 3) = 0.125 wu/s, and the pair goes on at -14.875 wu/s.
func test_a_heavier_foe_meeting_a_lighter_head_on_drives_him_back() -> void:
	var light := Man.new(Vector2(0, 0), Vector2(30, 0), false)
	light.vel = Vector2(30, 0)
	var heavy := Man.new(Vector2(TOUCH, 0), Vector2(-30, 0), false)
	heavy.vel = Vector2(-30, 0)
	heavy.mass = 3.0
	heavy.team = 1
	heavy.group = 1
	var men := [light, heavy]
	_tick(men)
	var legs: float = STRENGTH * DELTA / 4.0
	assert_almost_eq(light.vel.x, -15.0 + legs, 1e-4,
			"the lighter man is driven back at the pair's shared speed, less what his legs take back")
	assert_almost_eq(heavy.vel.x, light.vel.x, 1e-4, "and the heavier goes on with him")


## A foe running east at RUN, overtaken by a foe touching his back who runs a hair faster: CLOSE,
## a few units in the last place of RUN and under ROUNDOFF * RUN. However little faster, the man
## behind is coming on at him, so they collide (no legs left to push back with, no ground to keep
## to): the man ahead is carried on faster than he ran and the man behind is slowed, to the one
## speed they share. Read against a roundoff, a closing speed that small would count as none, and
## no blow would pass between them though one is coming on at the other.
func test_a_foe_overtaking_another_by_a_hair_still_collides_with_him() -> void:
	const CLOSE := 5e-5
	assert_lt(CLOSE, SoldierPushBack.ROUNDOFF * RUN, "precondition: within a roundoff of RUN")
	var c := SoldierPushBack.Crowd.new()
	c.add_group(TOUCH, [])
	c.add_group(TOUCH, [])
	c.add(Vector2(TOUCH, 0), Vector2(TOUCH, 0), Vector2(RUN, 0), MASS, R, 0.0, 0, 0, false, false)
	c.add(Vector2.ZERO, Vector2.ZERO, Vector2(RUN + CLOSE, 0), MASS, R, 0.0, 1, 1, false, false)
	var ahead: float = c.vel[0].x
	var behind: float = c.vel[1].x
	assert_gt(behind, ahead, "setup: the man behind runs faster, as stored")
	var left := PackedFloat32Array()
	left.resize(2)
	var blow := PackedByteArray()
	blow.resize(1)
	var met: bool = PushBackCollide._collide(c, 0, 1, left, c.vel.duplicate(), DELTA, blow, 0)
	assert_true(met, "they collide")
	assert_gt(c.vel[0].x, ahead, "the man ahead is carried on faster than he ran")
	assert_lt(c.vel[1].x, behind, "and the man behind is slowed")
	assert_eq(c.vel[0].x, c.vel[1].x, "to the one speed they share")


## Two foes touching on a slant, 6 degrees off the x axis: one standing, strength enough left to
## stop the pair, and one running into him at RUN. Along a slant the two speeds a blow makes one
## read back a few units in the last place apart, the runner still a hair the faster. Nothing else
## touches either man, so that is no closing of his doing: the passes after the first find them as
## the first left them and pass them by. Four passes leave both men's speeds and the standing
## man's strength bit for bit as one pass leaves them, so his legs are not spent a second time.
func test_a_lone_foe_pair_on_a_slant_meets_once_however_many_passes() -> void:
	var one: Array = _slant_pair_after(1)
	var four: Array = _slant_pair_after(SoldierPushBack.ITERATIONS)
	var c: SoldierPushBack.Crowd = one[0]
	assert_ne(c.vel[1], _slant * RUN, "setup: they met, and the runner is slowed")
	assert_lt(one[1][0], _SLANT_LEFT, "setup: the standing man's legs pushed back")
	assert_gt(c.vel[1].dot(_slant), c.vel[0].dot(_slant), "setup: the runner still reads a hair faster")
	assert_eq(four[0].vel[0], c.vel[0], "the standing man's speed is one meeting's")
	assert_eq(four[0].vel[1], c.vel[1], "and so is the runner's")
	assert_eq(four[1][0], one[1][0], "and the standing man's strength is spent once")


const _SLANT_LEFT := 100.0
var _slant := Vector2.from_angle(deg_to_rad(6.0))   # the line between them


## The slanted pair of the test above, through _contact_speeds at `passes`: [crowd, left].
func _slant_pair_after(passes: int) -> Array:
	SoldierPushBack.iterations = passes
	var c := SoldierPushBack.Crowd.new()
	c.add_group(TOUCH, [])
	c.add_group(TOUCH, [])
	c.add(_slant * TOUCH, _slant * TOUCH, Vector2.ZERO, MASS, R, 0.0, 0, 0, false, false)
	c.add(Vector2.ZERO, Vector2.ZERO, _slant * RUN, MASS, R, 0.0, 1, 1, false, false)
	var left := PackedFloat32Array([_SLANT_LEFT, 0.0])
	PushBackSpeeds._contact_speeds(c, PackedInt32Array([0, 1]), PackedFloat32Array(), left, DELTA)
	return [c, left]


## Three men in a line along x, all of one mass, with no legs left to push back: j in the middle,
## a foe i ahead of him and a foe k behind. j at 4 wu/s runs onto i standing: both go on at 2. Then
## k at 10 runs onto j, later in the pass: both go on at 6, so j now comes on at i again. A second
## pass brings i and j together at 4, as a fresh meeting of the two would, and then k, at 6, onto j
## at 4: both at 5. The pair of i and j is listed both ways round, so k's blow changes the speed of
## the pair's first man in one listing and of its second in the other.
func test_a_blow_from_a_third_man_brings_a_met_pair_to_meet_again() -> void:
	for pairs in [PackedInt32Array([0, 1, 2, 1]), PackedInt32Array([1, 0, 2, 1])]:
		var way: String = " (pairs %s)" % [pairs]
		var one: SoldierPushBack.Crowd = _chain_after(1, pairs)
		assert_eq(one.vel[0].x, 2.0, "setup: the one pass leaves i as his meeting with j left him" + way)
		assert_eq(one.vel[1].x, 6.0, "setup: k's blow then changed j" + way)
		var two: SoldierPushBack.Crowd = _chain_after(2, pairs)
		var fresh: float = (one.vel[0].x + one.vel[1].x) / 2.0
		assert_eq(two.vel[0].x, fresh, "i and j meet again, as a fresh meeting" + way)
		assert_eq(two.vel[1].x, 5.0, "and k then comes onto j once more" + way)
		assert_eq(two.vel[2].x, 5.0, "to the one speed they share" + way)


## The chain of the test above, through _contact_speeds at `passes`, its touching pairs `pairs`.
func _chain_after(passes: int, pairs: PackedInt32Array) -> SoldierPushBack.Crowd:
	SoldierPushBack.iterations = passes
	var c := SoldierPushBack.Crowd.new()
	for _g in range(3):
		c.add_group(TOUCH, [])
	var ahead := Vector2(TOUCH, 0)
	var back := Vector2(-TOUCH, 0)
	c.add(ahead, ahead, Vector2.ZERO, MASS, R, 0.0, 0, 0, false, false)
	c.add(Vector2.ZERO, Vector2.ZERO, Vector2(4, 0), MASS, R, 0.0, 1, 1, false, false)
	c.add(back, back, Vector2(10, 0), MASS, R, 0.0, 0, 2, false, false)
	var left := PackedFloat32Array([0.0, 0.0, 0.0])
	PushBackSpeeds._contact_speeds(c, pairs, PackedFloat32Array(), left, DELTA)
	return c


## A horseman at 35 wu/s and the foe he strikes toward the edge of the foe's ground.
func _strike_toward_edge(foe_x: float) -> Array:
	var horse: float = SoldierCombat.profile_for(true, false, false, 1.0, 0,
			LoadoutRegistry.MOUNT_WARHORSE)["mass"]
	var rider := Man.new(Vector2(foe_x - TOUCH, 0), Vector2(35, 0), false)
	rider.vel = Vector2(35, 0)
	rider.mass = horse
	var foe := Man.new(Vector2(foe_x, 0))
	foe.team = 1
	foe.group = 1
	return [rider, foe]


## A foe standing on the edge of his ground, struck toward it by a horseman, is carried no faster
## than he can pull up from within no room at all, braking with his legs (STRENGTH / MASS): that
## is _pull_up(STRENGTH / MASS, DELTA, 0) = STRENGTH / MASS * DELTA = 0.5 wu/s. The edge holds him,
## and the rider with him, as the rock holds a body.
func test_a_foe_struck_at_the_edge_of_his_ground_is_held_on_it() -> void:
	var men: Array = _strike_toward_edge(TOUCH)
	_tick(men, [], Rect2(-100.0, -100.0, 100.0 + TOUCH, 200.0))
	var held: float = STRENGTH / MASS * DELTA
	assert_lte(men[1].vel.x, held + 1e-4, "the blow carries him off his ground no faster than he can stop")
	assert_almost_eq(men[0].vel.x, men[1].vel.x, 1e-4, "and the rider is held with him")
	assert_lte(men[1].pos.x, TOUCH + 1e-4, "and he stands on it")


## A foe a few paces inside the edge of his ground, driven at by a horseman tick after tick, is
## carried back, but each tick no faster than the larger of his own step's speed (his speed
## braked at ACCEL toward his stand) and what he can pull up from within his room to the edge of
## his ground (none once off it), braking at ACCEL (_pull_up). The rider pressing on shoves him
## a little further each tick than his speed takes him (_part), so his own step, still braking,
## takes him off his ground, by no more than it and his braking steps after it take him; no blow
## adds to it once he is off.
## Before the edge capped the carry he left the 5 wu inside it at 30 wu/s.
func test_a_foe_driven_toward_the_edge_of_his_ground_is_carried_no_faster_than_he_can_stop() -> void:
	var edge := 5.0 + TOUCH
	var men: Array = _strike_toward_edge(TOUCH)
	var farthest := -INF
	var crossing := -1.0   # his own step's speed the tick he first stands off his ground
	for t in range(120):
		var stepped: float = men[1].vel.move_toward(Vector2.ZERO, ACCEL * DELTA).x
		_tick(men, [], Rect2(-200.0, -100.0, 200.0 + edge, 200.0))
		var room: float = edge - men[1].pos.x
		var stop: float = PushBackBrake._pull_up(ACCEL, DELTA, room) if room >= 0.0 else 0.0
		assert_lte(men[1].vel.x, maxf(stepped, stop) + 1e-4,
				"tick %d: carried no faster than he can stop" % t)
		if men[1].pos.x > edge and crossing < 0.0:
			crossing = stepped
		farthest = maxf(farthest, men[1].pos.x)
	assert_gt(farthest, TOUCH + 1.0, "he is carried back")
	# His own step the tick he crosses, then his own braking steps, shedding ACCEL * DELTA a tick.
	var own_run: float = 0.0
	var s: float = maxf(crossing, 0.0)
	while s > 0.0:
		own_run += s * DELTA
		s -= ACCEL * DELTA
	assert_lte(farthest, edge + own_run + SLACK,
			"and goes off his ground no further than his own steps take him from the tick he crosses")


## A foe struck by a second foe after a first already carries him, the same tick: his legs and
## the edge read his speed as his own step left it (a stand), not as the first blow left it. He
## stands on the edge of his ground, which runs along x = 0; the first foe drives him along the
## edge (+y, room enough), the second at him from 30 degrees below +x, partly off the edge.
## One collision pass, in which the grid walks the first foe's pair before the second's (fixed
## positions, so a fixed order): the second blow, which leads off his ground with no room, carries
## him along its line no faster than _pull_up(ACCEL, DELTA, 0) = ACCEL * DELTA = 0.5 wu/s. Read
## as the first blow left him (about 15 wu/s along the edge, less what his legs took back), his
## speed along the second line would floor its carry at about 7 wu/s (15 * sin 30, less the legs).
## (Later passes let the first foe, pressing on along the edge, raise that speed again: that is
## his blow, along a line with room.)
func test_a_foe_struck_twice_resists_the_second_blow_from_his_own_stand() -> void:
	SoldierPushBack.iterations = 1
	var way := Vector2(cos(PI / 6.0), sin(PI / 6.0))
	var man := Man.new(Vector2.ZERO)
	# Each foe comes just to touching him in his step, so parting moves nobody.
	var along := Man.new(Vector2(0, -TOUCH - 30.0 * DELTA), Vector2(0, 30), false)
	along.vel = Vector2(0, 30)
	along.team = 1
	along.group = 1
	var across := Man.new(-way * (TOUCH + 30.0 * DELTA), way * 30.0, false)
	across.vel = way * 30.0
	across.team = 1
	across.group = 1
	var men := [man, along, across]
	_tick(men, [], Rect2(-200.0, -200.0, 200.0, 400.0))
	assert_lte(man.vel.dot(way), ACCEL * DELTA + 1e-3,
			"the second blow carries him no faster than he can stop")
	assert_lte(man.vel.x, ACCEL * DELTA + 1e-3, "nor off his ground")


## Two foes strike a man standing on the edge of his ground (x = 0) along lines neither of which
## leads straight off it: one from above, driving him along the edge (-y), the other from 30
## degrees below +x. Each blow's cap holds only its own line, so the first's carry across the
## second's line would turn him off his ground at about 6.8 wu/s. The edge holds that off
## (_keep_on_ground): he goes off his ground no faster than _pull_up(ACCEL, DELTA, 0) = 0.5 wu/s.
func test_two_blows_along_the_edge_do_not_throw_a_man_off_his_ground() -> void:
	var way := Vector2(cos(PI / 6.0), sin(PI / 6.0))
	var man := Man.new(Vector2.ZERO)
	var above := Man.new(Vector2(0, TOUCH + 30.0 * DELTA), Vector2(0, -30), false)
	above.vel = Vector2(0, -30)
	above.team = 1
	above.group = 1
	var across := Man.new(-way * (TOUCH + 30.0 * DELTA), way * 30.0, false)
	across.vel = way * 30.0
	across.team = 1
	across.group = 1
	var men := [man, above, across]
	_tick(men, [], Rect2(-200.0, -200.0, 200.0, 400.0))
	assert_lte(man.vel.x, ACCEL * DELTA + 1e-3, "off his ground no faster than he can stop")


## A man standing on the edge of his ground, ridden into from behind by a comrade on a horse who
## does not stop short (a rider riding at a runner), is carried off it no faster than a foe's blow
## would carry him: no faster than he can pull up from within no room at all, braking with his legs
## (STRENGTH / MASS * DELTA = 0.5 wu/s). A comrade's blow is a blow.
func test_a_comrade_rides_a_man_off_his_ground_no_faster_than_he_can_stop() -> void:
	var men: Array = _strike_toward_edge(TOUCH)
	men[0].stops = false
	men[1].team = 0
	men[1].group = 0
	var c := _tick(men, [], Rect2(-100.0, -100.0, 100.0 + TOUCH, 200.0))
	assert_eq(c.stops[0], 0, "precondition: the rider does not stop short of him")
	assert_gt(men[1].vel.x, 0.0, "precondition: the rider carries him on")
	assert_lte(men[1].vel.x, STRENGTH / MASS * DELTA + 1e-4,
			"his comrade carries him off his ground no faster than he can stop")


## The work census counts each look at a pair. Two foes standing just touching (one pair): parting
## looks once (nothing overlaps); the velocity stage twice (finding it touching, and the enemy
## collisions, unchanged); the comrades' pass not at all; the press stop once (nothing to trim);
## the squeeze (SoldierSqueeze) once: 1 + 2 + 1 + 1 = 5.
func test_the_census_counts_each_look_at_a_pair() -> void:
	var a := Man.new(Vector2.ZERO)
	var b := Man.new(Vector2(TOUCH, 0))
	b.team = 1
	b.group = 1
	SimOps.enabled = true
	SimOps.reset()
	_tick([a, b])
	var counted: int = SimOps.peek(SimOps.CONTACT_PAIR)
	SimOps.enabled = false
	SimOps.reset()
	assert_eq(counted, 5)


## A man stopped against a man held fast (PushBackStopInto.stop_into) loses whatever speed he would
## carry into him, and the stop counts as a change however little it takes off; a man going no
## faster than the other draws away counts nothing. From 1e-7 wu/s to 30, at 0 and 1000 wu out.
func test_every_stop_counts_as_a_change_however_small() -> void:
	for at: Vector2 in [Vector2.ZERO, Vector2(1000, 0)]:
		for into: float in [1e-7, 1e-3, 30.0, -1.0]:
			var c := SoldierPushBack.Crowd.new()
			c.add_group(TOUCH, [])
			c.add(at, at, Vector2(into, 0), MASS, R, STRENGTH, 0, 0, true, false)
			var ahead: Vector2 = at + Vector2(TOUCH, 0)
			c.add(ahead, ahead, Vector2.ZERO, MASS, R, STRENGTH, 0, 0, true, false)
			var counted: bool = PushBackStopInto.stop_into(c, 0, 1, Vector2.RIGHT)
			assert_almost_eq(c.vel[0].x, minf(into, 0.0), 1e-9,
					"at %s, %s wu/s: his speed into him is taken off, and only that" % [at, into])
			assert_eq(counted, into > 0.0, "at %s, %s wu/s: counted when it stopped him" % [at, into])


## Two comrades running at 30 wu/s along `way` into one standing at `at`, a tick on `ground`.
func _file_into_stander(at: Vector2, way: Vector2, ground: Rect2) -> SoldierPushBack.Crowd:
	var men := [Man.new(at)]
	for k in [1, 2]:
		var runner := Man.new(at - way * TOUCH * k, way * 30.0, false)
		runner.vel = way * 30.0
		men.append(runner)
	return _tick(men, [], ground)


## The edge of a man's ground holds him fast only where it held him off it (PushBackHold._fence),
## never against his own running: a man off his ground pressed back toward it, and one on its edge
## pressed along it, hold nobody up, the two running into him going on as with no ground at all.
func test_the_edge_holds_no_man_fast_where_it_did_not_hold_him() -> void:
	var ground := Rect2(-200, -100, 200, 200)   # its east edge on x = 0
	for case: Array in [[Vector2(20, 0), Vector2.LEFT, "off his ground"],
			[Vector2.ZERO, Vector2.DOWN, "on its edge"]]:
		var c := _file_into_stander(case[0], case[1], ground)
		var free := _file_into_stander(case[0], case[1], Rect2())
		for k in range(3):
			assert_eq(c.fence_n[k], Vector2.ZERO,
					"%s: setup: the fence holds man %d off nothing" % [case[2], k])
		for k in range(3):
			assert_eq(c.vel[k], free.vel[k], "%s: man %d goes as with no ground" % [case[2], k])
			assert_eq(c.pos[k], free.pos[k], "%s: and stands as with no ground" % case[2])
		assert_eq(c.held_fast, PackedByteArray([0, 0, 0]), "%s: and nobody is held fast" % case[2])


## Where the fence holds a man off the edge, he is held fast once the passes are done
## (PressHolds.of reads Crowd.fence_n): two comrades run into a man on it from behind; the
## near runner, whose step bears on him, is held fast in turn, and the rear keeps no speed into him
## beyond what he goes away at. With no ground the rear runner comes on at 30 wu/s.
func test_the_edge_holds_a_man_fast_where_it_held_him() -> void:
	var c := _file_into_stander(Vector2.ZERO, Vector2.RIGHT, Rect2(-200, -100, 200, 200))
	var free := _file_into_stander(Vector2.ZERO, Vector2.RIGHT, Rect2())
	assert_eq(c.fence_n[0], Vector2.LEFT, "setup: the fence holds him off its edge")
	assert_gt(free.vel[2].x, free.vel[1].x, "setup: with no ground the rear runner comes on")
	for k in [1, 2]:
		assert_lte(c.vel[k].x, c.vel[k - 1].x,
				"runner %d keeps no speed into the man before him, held fast" % k)


## Three men 20 wu apart on an edge of FIELD at `at`, carried a unit off it along `out`, fenced back.
func _held_on_edge(at: Vector2, out: Vector2) -> SoldierPushBack.Crowd:
	var c := SoldierPushBack.Crowd.new()
	c.add_group(TOUCH, [], FIELD)
	for k in range(3):
		var p: Vector2 = at + out.orthogonal() * 20.0 * k
		c.add(p, p, Vector2.ZERO, MASS, R, STRENGTH, 0, 0, true, false)
	PushBackHold._lay_fence(c)
	for k in range(3):
		c.pos[k] += out
	PushBackHold._fence(c, PackedByteArray([1, 1, 1]))
	return c


## The fence holds a man (PushBackHold.fence_holds) only while he stands on the edge it held him off,
## and only from going out past it, on each of FIELD's edges: of three held there, one carried back
## inside is let go, one moved along it and one not moved stay held.
func test_the_fence_holds_a_man_only_while_he_stands_on_its_edge() -> void:
	for edge: Array in [[Vector2(0, 0), Vector2.RIGHT, "east"], [Vector2(-200, 0), Vector2.LEFT,
			"west"], [Vector2(-100, -100), Vector2.UP, "north"], [Vector2(-100, 100), Vector2.DOWN,
			"south"]]:
		var out: Vector2 = edge[1]
		var c := _held_on_edge(edge[0], out)
		for k in range(3):
			assert_eq(c.fence_n[k], -out, "%s: setup: the fence holds man %d off it" % [edge[2], k])
			assert_eq(PushBackHold.fence_holds(c, k), out, "%s: and holds man %d there" % [edge[2], k])
		c.pos[0] -= out   # back inside
		c.pos[1] += out.orthogonal()   # along the edge
		assert_eq(PushBackHold.fence_holds(c, 0), Vector2.ZERO, "%s: back inside, let go" % edge[2])
		assert_eq(PushBackHold.fence_holds(c, 1), out, "%s: moved along the edge, still held" % edge[2])
		assert_eq(PushBackHold.fence_holds(c, 2), out, "%s: not moved since, still held" % edge[2])


## A man the fence held off the east edge of FIELD, then in a later pass off the south edge at the
## corner, is still held by the east edge: a clamp on one axis keeps the other's (Crowd.fence_n).
## Moved back up along the east edge he stays held; moved inside off both, he is let go.
func test_a_hold_on_one_edge_survives_a_hold_on_the_other() -> void:
	var c := _held_on_edge(Vector2(0, 90), Vector2.RIGHT)
	c.pos[0] = Vector2(0, 101)   # carried past the south edge, along the east
	PushBackHold._fence(c, PackedByteArray([1, 0, 0]))
	assert_eq(c.fence_n[0], Vector2(-1, -1), "setup: the fence holds him off both edges")
	c.pos[0] = Vector2(0, 95)   # back up along the east edge, off the south
	assert_eq(PushBackHold.fence_holds(c, 0), Vector2.RIGHT, "the east edge alone still holds him")
	c.pos[0] = Vector2(-1, 95)
	assert_eq(PushBackHold.fence_holds(c, 0), Vector2.ZERO, "inside off both edges, he is let go")


## A man's legs brace against the man behind him or not by what he felt last tick: the first tick
## the rock holds a file fast, no man's legs answer it; the next, each answers his own hold. On
## the first tick the file, setting off from standing, does not yet drive its head into the rock.
func test_a_mans_bracing_reads_only_whether_he_was_held_fast_last_tick() -> void:
	var rock: Array[Rect2] = [Rect2(R, -50, 40, 100)]   # its margin on x = 0
	var men := []
	for k in [3, 2, 1]:
		men.append(Man.new(Vector2(-TOUCH * k, 0), Vector2(30, 0), false))
	men.append(Man.new(Vector2.ZERO))
	assert_eq(_tick(men, rock).held_fast.count(1), 0, "setup: standing on the rock holds nobody")
	var c := _tick(men, rock)
	assert_eq(c.held_fast.count(1), 4, "setup: the rock holds the file fast this tick")
	assert_eq(c.in_press.count(1), 0, "and no man's legs answered that this tick")
	var held: PackedByteArray = c.held_fast
	assert_eq(_tick(men, rock).in_press, held, "the next tick each answers his own last tick")


## Far from the origin, where the roundoff of a position is wider than the contact passes' margin
## (PushBackSpeeds), who is held fast is read by PushBackTouch.touching alone. Two pairs of foes
## 10000 wu out, all marching south: one touching but outside the margin, held fast with the
## comrade stepping into its man; one just apart, holding nobody, its comrade going on.
func test_far_out_only_men_touching_are_held_fast() -> void:
	var c := SoldierPushBack.Crowd.new()
	c.add_group(TOUCH, [])
	c.add_group(TOUCH, [])
	var o := Vector2(10000, 0)
	var south := Vector2(0, 18)
	for row: Vector2 in [o, o + Vector2(0, 60)]:
		var gap: float = 0.01 if row == o else 0.03   # roundoff each: 0.01 wu
		for man: Array in [[row, south, 0], [row + Vector2(TOUCH + gap, 0), south, 1],
				[row - Vector2(TOUCH + 0.03, 0), south + Vector2(0.9, 0), 0]]:
			var v: Vector2 = man[1]
			c.add(man[0], man[0] + v * DELTA, v, MASS, R, STRENGTH, man[2], man[2], true, false)
	PushBackSettle.settle(c, DELTA)
	assert_true(PushBackTouch.touching(c, 0, 1), "setup: the first foes touch")
	assert_gt(c.pos[0].distance_to(c.pos[1]), TOUCH * (1.0 + 1e-4), "setup: outside the margin")
	assert_true(PushBackTouch.touching(c, 0, 2), "setup: the comrade behind steps into touch")
	assert_false(PushBackTouch.touching(c, 3, 4), "setup: the second foes are apart")
	assert_eq(c.held_fast, PackedByteArray([1, 1, 1, 0, 0, 0]),
			"only the touching foes, and the comrade stepping into one, are held fast")
	assert_eq(c.vel[2].x, 0.0, "and he keeps no speed into him")
	assert_almost_eq(c.vel[5].x, 0.9, 1e-6, "the comrade behind the foes apart goes on")


## 1000 wu out, two men a few float steps apart stand on one point: within the roundoff of where
## each stands (0.001 wu each), so PushBackTouch.touching finds no line between them. Two men
## farther apart than that roundoff, but within touching, touch.
func test_far_out_two_men_a_few_float_steps_apart_stand_on_one_point() -> void:
	var c := SoldierPushBack.Crowd.new()
	c.add_group(TOUCH, [])
	var o := Vector2(1000, 0)
	var ulp: float = pow(2.0, -14)   # one float32 step between 512 and 1024
	for p: Vector2 in [o, o + Vector2(2.0 * ulp, 0), o + Vector2(0, 60), o + Vector2(0.003, 60)]:
		c.add(p, p, Vector2.ZERO, MASS, R, STRENGTH, 0, 0, true, false)
	assert_gt(c.pos[0].distance_to(c.pos[1]), 0.0, "setup: the first two do not stand on one float")
	assert_lt(c.pos[0].distance_to(c.pos[1]), 0.001, "setup: a few float steps apart")
	assert_false(PushBackTouch.touching(c, 0, 1), "a few float steps apart: one point, no touch")
	assert_false(PushBackTouch.touching(c, 1, 0), "either way round")
	assert_true(PushBackTouch.touching(c, 2, 3), "past the roundoff, within touching: they touch")


## A man running east into a man held fast from going east (PushBackStopInto.stop_into) keeps no
## more speed east than that man goes east; when that man comes back west against him, none: he
## stops on him and is not carried back by him. Across the hold he goes on.
func test_a_man_stopped_on_a_man_held_fast_keeps_his_pace_or_none() -> void:
	for case: Array in [[Vector2(5, 0), 5.0, "going east at 5 wu/s, he keeps 5"],
			[Vector2(-10, 0), 0.0, "coming back west, he keeps none, not his way back"]]:
		var c := SoldierPushBack.Crowd.new()
		c.add_group(TOUCH, [])
		c.add(Vector2.ZERO, Vector2.ZERO, Vector2(30, 7), MASS, R, STRENGTH, 0, 0, true, false)
		var held: Vector2 = case[0]
		c.add(Vector2(TOUCH, 0), Vector2(TOUCH, 0), held, MASS, R, STRENGTH, 0, 0, true, false)
		assert_true(PushBackStopInto.stop_into(c, 0, 1, Vector2.RIGHT), "%s: trimmed" % case[2])
		assert_eq(c.vel[0], Vector2(case[1], 7), case[2] + ", and across the hold goes on")


## A man at the origin held fast from going east `by` the rock he was held off, the edge of his
## ground he was held off, or a foe touching him; a comrade from the west stepping `west_step` (wu
## per tick) to end touching him, and one from the south going north at 30 wu/s, settled by the press
## stop alone (SoldierPressStop.settle).
func _held_east(by: String, west_step: float) -> SoldierPushBack.Crowd:
	var c := SoldierPushBack.Crowd.new()
	var rocks: Array[Rect2] = []
	if by == "rock":
		rocks.append(Rect2(0, -50, 40, 100))   # its margin on x = 0
	c.add_group(TOUCH, rocks, Rect2(-200, -100, 200, 200))   # the ground's east edge on x = 0
	c.add_group(TOUCH, [])
	var west := Vector2(west_step / DELTA, 0)
	var behind := Vector2(-TOUCH - minf(0.0, west_step), 0)   # stepping back, he ends touching
	for man: Array in [[Vector2.ZERO, Vector2.ZERO, 0], [behind, west, 0],
			[Vector2(0, TOUCH + 0.5), Vector2(0, -30), 0], [Vector2(TOUCH, 0), Vector2.ZERO, 1]]:
		var v: Vector2 = man[1]
		c.add(man[0], man[0] + v * DELTA, v, MASS, R, STRENGTH, man[2], man[2], false, false)
	PushBackHold._lay_fence(c)
	if by == "rock":
		c.rock_n[0] = Vector2.LEFT
	elif by == "edge":
		c.fence_n[0] = Vector2.LEFT
	var pairs := PackedInt32Array([0, 1, 0, 2])
	if by == "foe":
		pairs.append_array([0, 3])
	var none := PackedByteArray([0, 0, 0])
	SoldierPressStop.settle(c, pairs, PackedInt32Array(range(pairs.size() / 2)), none, none)
	return c


## A man held fast one way stops a comrade only that way (SoldierPressStop._against): by the rock
## or the edge of his ground on his east, a comrade coming on at him from the west keeps no speed
## east and is held fast in turn, and one going north past him along the rock face or the edge, his
## body bearing on him only across the way he is held, goes on as he was, not held.
func test_a_man_held_one_way_stops_a_comrade_only_that_way() -> void:
	for by: String in ["rock", "edge"]:
		var c := _held_east(by, 0.5)
		assert_true(PushBackTouch.touching(c, 0, 1) and PushBackTouch.touching(c, 0, 2),
				"%s: setup: both comrades touch him" % by)
		assert_eq(c.vel[1], Vector2.ZERO, "%s: the comrade from the west keeps no speed east" % by)
		assert_eq(c.vel[2], Vector2(0, -30), "%s: the one going north past him goes on" % by)
		assert_eq(c.held_fast.slice(0, 3), PackedByteArray([1, 1, 0]),
				"%s: he and the comrade from the west are held fast, the other not" % by)


## A foe touching a man holds him fast every way (PressHolds.ANY_WAY): the comrade from the
## west and the one going north past him both keep no speed into him, and both are held in turn.
func test_a_foe_holds_a_man_fast_every_way() -> void:
	var c := _held_east("foe", 0.5)
	assert_true(PushBackTouch.touching(c, 0, 1) and PushBackTouch.touching(c, 0, 2),
			"setup: both comrades touch him")
	assert_eq(c.vel[1], Vector2.ZERO, "the comrade from the west keeps no speed east")
	assert_eq(c.vel[2], Vector2.ZERO, "nor the one going north, into him")
	assert_eq(c.held_fast, PackedByteArray([1, 1, 1, 1]), "all are held fast")


## A comrade whose body bears on a man held fast is held in turn only when his own step goes the
## way that man is held: stepping east into him he is; standing, or stepping back west, he is not,
## and stepping back he keeps his speed.
func test_a_comrade_is_held_only_when_his_own_step_bears_on_the_man_held() -> void:
	for case: Array in [[0.5, 1, "stepping into him"], [0.0, 0, "standing"],
			[-0.5, 0, "stepping back"]]:
		var c := _held_east("rock", case[0])
		assert_true(PushBackTouch.touching(c, 0, 1), "%s: setup: he touches the man held" % case[2])
		assert_eq(c.held_fast[1], case[1], "%s: held fast or not" % case[2])
	assert_eq(_held_east("rock", -0.5).vel[1], Vector2(-30, 0), "stepping back he keeps his speed")


## A man touching a man held fast from going east (SoldierPressStop._against) whose body does not
## bear on him that way goes on as he was, not held: one on his east going away east, and one
## beside him on his south going east along him.
func test_a_man_whose_body_does_not_bear_on_a_man_held_goes_on() -> void:
	for at: Vector2 in [Vector2(TOUCH, 0), Vector2(0, TOUCH)]:
		var c := _beside_held(Vector2.ZERO, at, 0.5)
		var holds := PressHolds.new(2)
		holds.add(0, Vector2.RIGHT)
		assert_true(PushBackTouch.touching(c, 0, 1), "setup: he touches the man held (%s)" % at)
		assert_false(SoldierPressStop._against(c, holds, 1, 0, true), "nothing changed (%s)" % at)
		assert_eq(c.vel[1], Vector2(0.5 / DELTA, 0), "he keeps his speed (%s)" % at)
		assert_eq(holds.first[1], -1, "and is not held (%s)" % at)


## Far out (1000 wu), a man stepping into a man held fast by less than the roundoff of where he
## stands (PushBackRoundoff.at, 0.001 wu there) is not stepping at all and is not held; one
## stepping twice the roundoff is.
func test_far_out_a_step_shorter_than_roundoff_holds_nobody() -> void:
	var o := Vector2(1000, 0)
	for case: Array in [[0.0005, false, "half the roundoff"], [0.002, true, "twice the roundoff"]]:
		var c := _beside_held(o, o - Vector2(TOUCH, 0), case[0])
		var holds := PressHolds.new(2)
		holds.add(0, Vector2.RIGHT)
		assert_true(PushBackTouch.touching(c, 0, 1), "setup: he touches the man held (%s)" % case[2])
		SoldierPressStop._against(c, holds, 1, 0, true)
		assert_eq(holds.first[1] >= 0, case[1], "held or not, stepping %s" % case[2])


## A man standing at `held_at` and one ending at `at` after stepping `step` wu east this tick, one
## group.
func _beside_held(held_at: Vector2, at: Vector2, step: float) -> SoldierPushBack.Crowd:
	var c := SoldierPushBack.Crowd.new()
	c.add_group(TOUCH, [])
	c.add(held_at, held_at, Vector2.ZERO, MASS, R, STRENGTH, 0, 0, false, false)
	var v := Vector2(step / DELTA, 0)
	c.add(at - Vector2(step, 0), at, v, MASS, R, STRENGTH, 0, 0, false, false)
	return c


## The rock holds a man (PushBackHold.rock_holds) as the fence does: only where it held him off it
## this tick (Crowd.rock_n), from going back into it, and only while he still stands on the margin
## it set him on. One carried off the margin is let go; one merely standing on it is not held.
func test_the_rock_holds_a_man_only_while_he_stands_where_it_held_him() -> void:
	var c := SoldierPushBack.Crowd.new()
	var rocks: Array[Rect2] = [Rect2(0, -50, 40, 100)]   # its margin on x = 0
	c.add_group(TOUCH, rocks)
	for y: float in [0.0, 20.0, 40.0]:
		c.add(Vector2(0, y), Vector2(0, y), Vector2.ZERO, MASS, R, STRENGTH, 0, 0, true, true)
	c.rock_n[0] = Vector2.LEFT
	c.rock_n[1] = Vector2.LEFT
	assert_eq(PushBackHold.rock_holds(c, 0), Vector2.RIGHT, "held off it, he is held from going in")
	c.pos[1] = Vector2(-1, 20)
	assert_eq(PushBackHold.rock_holds(c, 1), Vector2.ZERO, "carried off the margin, let go")
	assert_eq(PushBackHold.rock_holds(c, 2), Vector2.ZERO, "merely standing on it, not held")


## The rock holds a man only on a face that stops him going back the way it held him off: held off
## the west face of one rect, he stays held moved down that face onto the west face of the rect
## below it, but is let go carried round the corner onto its north face, onto the east face of
## another rock to his west, or down the line of those west faces past the end of every rect. Held
## off the north or south face, the same: held on it, let go past its end.
func test_the_rock_lets_a_man_go_round_a_corner_onto_another_face() -> void:
	var c := SoldierPushBack.Crowd.new()
	var rocks: Array[Rect2] = [Rect2(0, -50, 40, 100), Rect2(0, 50, 40, 100), Rect2(-60, -50, 40, 40)]
	c.add_group(TOUCH, rocks)   # the first two rects' west faces on x = 0, the third's east on x = -20
	var cases: Array = [   # where he stands, the way it held him off, the way it holds him now, why
		[Vector2(0, 0), Vector2.LEFT, Vector2.RIGHT, "on the west face, held from going in"],
		[Vector2(0, 80), Vector2.LEFT, Vector2.RIGHT, "down onto the next rect's west face, held"],
		[Vector2(20, -50), Vector2.LEFT, Vector2.ZERO, "round the corner on the north face, let go"],
		[Vector2(-20, -30), Vector2.LEFT, Vector2.ZERO, "on another rock's east face, let go"],
		[Vector2(0, 200), Vector2.LEFT, Vector2.ZERO, "on x = 0 past every rect's end, let go"],
		[Vector2(20, -50), Vector2.UP, Vector2.DOWN, "on the north face, held from going in"],
		[Vector2(60, -50), Vector2.UP, Vector2.ZERO, "on y = -50 past the north face's end, let go"],
		[Vector2(20, 150), Vector2.DOWN, Vector2.UP, "on the south face, held from going in"],
	]
	for case: Array in cases:
		c.add(case[0], case[0], Vector2.ZERO, MASS, R, STRENGTH, 0, 0, true, true)
		c.rock_n[c.pos.size() - 1] = case[1]
		assert_eq(PushBackHold.rock_holds(c, c.pos.size() - 1), case[2], case[3])


## Pushed out of the corner where rects of the rock meet, a man is moved on both axes
## (PathField.push_out_of_rects) and held off both faces, each alone, as the fence holds each edge:
## held from going back into either face, not along the line he was moved on. Moved on along one
## face, off the other, he is still held from going into the face he stands on, and only that way.
func test_the_rock_holds_a_man_off_each_face_of_a_corner_alone() -> void:
	var c := SoldierPushBack.Crowd.new()
	var rocks: Array[Rect2] = [Rect2(0, 0, 10, 10), Rect2(4, -20, 2, 40), Rect2(-20, 5, 40, 2)]
	c.add_group(TOUCH, rocks)   # the first rect's south face on y = 10, the second's west on x = 4
	c.add(Vector2(4.5, 6), Vector2(4.5, 6), Vector2.ZERO, MASS, R, STRENGTH, 0, 0, true, true)
	var heat := PackedByteArray([1])
	PushBackHold._rock(c, heat)
	assert_eq(c.pos[0], Vector2(4, 10), "pushed out south, then west")
	assert_eq(c.rock_n[0], Vector2(-1, 1), "moved on both axes, held off west and south")
	assert_eq(PushBackHold.rock_holds(c, 0), Vector2(1, -1), "held from going into either face")
	var holds := PressHolds.of(c, PackedInt32Array(), PackedInt32Array())
	var ways: Array = []
	var e: int = holds.first[0]
	while e >= 0:
		ways.append(holds.way[e])
		e = holds.next[e]
	ways.sort()
	assert_eq(ways, [Vector2(0, -1), Vector2(1, 0)], "two holds, one per face")
	c.pos[0] = Vector2(8, 10)
	assert_eq(PushBackHold.rock_holds(c, 0), Vector2(0, -1), "on along the south face, held from it")


## Held off one face of the rock in one pass and off the other face of a corner in a later pass of
## the same tick, a man is held off both: the later push, on one axis, keeps the way the earlier
## one held him on the other, as the fence's holds do (PushBackHold._fence).
func test_a_later_push_off_the_rock_keeps_the_earlier_one_on_the_other_axis() -> void:
	var c := SoldierPushBack.Crowd.new()
	var rocks: Array[Rect2] = [Rect2(0, 0, 40, 40), Rect2(-40, -40, 80, 40)]
	c.add_group(TOUCH, rocks)   # the first rect's west face on x = 0, the second's south on y = 0
	c.add(Vector2(0.5, 10), Vector2(0.5, 10), Vector2.ZERO, MASS, R, STRENGTH, 0, 0, true, true)
	PushBackHold._rock(c, PackedByteArray([1]))
	assert_eq(c.pos[0], Vector2(0, 10), "first pass: pushed out west")
	assert_eq(c.rock_n[0], Vector2(-1, 0), "first pass: held off the west face")
	c.pos[0] = Vector2(0, -0.5)   # contact carries him up into the second rect
	PushBackHold._rock(c, PackedByteArray([1]))
	assert_eq(c.pos[0], Vector2(0, 0), "later pass: pushed out south, onto the corner")
	assert_eq(c.rock_n[0], Vector2(-1, 1), "held off the west face and the south face")
	assert_eq(PushBackHold.rock_holds(c, 0), Vector2(1, -1), "held from going into either face")


## Held off the east face of one rock and then, carried across the gap into the rock beside it,
## off that rock's west face in a later pass of the same tick, a man is held the way the later push
## held him: from going back into the rock he stands against, not the one he left.
func test_a_later_push_off_the_rock_the_other_way_turns_his_hold() -> void:
	var c := SoldierPushBack.Crowd.new()
	var rocks: Array[Rect2] = [Rect2(0, 0, 10, 40), Rect2(12, 0, 10, 40)]
	c.add_group(TOUCH, rocks)   # the first rect's east face on x = 10, the second's west on x = 12
	c.add(Vector2(9.5, 20), Vector2(9.5, 20), Vector2.ZERO, MASS, R, STRENGTH, 0, 0, true, true)
	PushBackHold._rock(c, PackedByteArray([1]))
	assert_eq(c.pos[0], Vector2(10, 20), "first pass: pushed out east")
	assert_eq(c.rock_n[0], Vector2(1, 0), "first pass: held off the first rock's east face")
	c.pos[0] = Vector2(12.5, 20)   # contact carries him across the gap into the second rock
	PushBackHold._rock(c, PackedByteArray([1]))
	assert_eq(c.pos[0], Vector2(12, 20), "later pass: pushed out west")
	assert_eq(c.rock_n[0], Vector2(-1, 0), "held off the second rock's west face")
	assert_eq(PushBackHold.rock_holds(c, 0), Vector2(1, 0), "held from going back into it")


## A fallen man lies under the feet of the press (SoldierPushBack): a fallen foe touching a standing
## man holds him fast no way, so the comrade stepping into him from behind keeps his speed and
## nobody is held; a standing foe there holds all three. The pair with the foe is listed either way
## round. A fallen man the rock and his ground's edge held off them is held by neither.
func test_a_fallen_man_holds_nobody_and_is_held_by_nothing() -> void:
	for case: Array in [[false, [0, 1, 0, 2]], [true, [0, 1, 0, 2]], [false, [0, 1, 2, 0]],
			[true, [0, 1, 2, 0]]]:   # whether the foe is fallen; the pairs, the foe second or first
		var fallen: bool = case[0]
		var pairs := PackedInt32Array(case[1])
		var c := SoldierPushBack.Crowd.new()
		c.add_group(TOUCH, [])
		c.add_group(TOUCH, [])
		var step := Vector2(0.5 / DELTA, 0)
		c.add(Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, MASS, R, STRENGTH, 0, 0, false, false)
		c.add(Vector2(-TOUCH - 0.5, 0), Vector2(-TOUCH, 0), step, MASS, R, STRENGTH, 0, 0, false,
				false)
		c.add(Vector2(TOUCH, 0), Vector2(TOUCH, 0), Vector2.ZERO, MASS, R, STRENGTH, 1, 1, false,
				false, fallen)
		var none := PackedByteArray([0, 0])
		SoldierPressStop.settle(c, pairs, PackedInt32Array([0, 1]), none, none)
		var held := PackedByteArray([0, 0, 0]) if fallen else PackedByteArray([1, 1, 1])
		assert_eq(c.held_fast, held, "foe fallen %s, pairs %s: who is held fast" % [fallen, pairs])
		assert_eq(c.vel[1], step if fallen else Vector2.ZERO,
				"foe fallen %s, pairs %s: the comrade's speed into the man before him" % [fallen, pairs])
	var d := SoldierPushBack.Crowd.new()
	var rock: Array[Rect2] = [Rect2(0, -50, 40, 100)]   # its west face on x = 0
	d.add_group(TOUCH, rock, Rect2(-200, -100, 200, 200))   # the ground's east edge on x = 0
	d.add(Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, MASS, R, STRENGTH, 0, 0, true, true, true)
	PushBackHold._lay_fence(d)
	d.rock_n[0] = Vector2.LEFT
	d.fence_n[0] = Vector2.LEFT
	assert_eq(PressHolds.of(d, PackedInt32Array(), PackedInt32Array()).flags(), PackedByteArray([0]),
			"fallen, neither the rock nor the edge holds him")


## Two men standing on one point do not touch (PushBackTouch.touching): no line runs between them
## for a stop to read, and the parting (PushBackSameSpot) parts them.
func test_two_men_on_one_point_do_not_touch() -> void:
	for at: Vector2 in [Vector2.ZERO, Vector2(1000, 0)]:
		var c := SoldierPushBack.Crowd.new()
		c.add_group(TOUCH, [])
		for k in range(2):
			c.add(at, at, Vector2.ZERO, MASS, R, STRENGTH, 0, 0, true, false)
		assert_false(PushBackTouch.touching(c, 0, 1), "at %s: on one point they do not touch" % at)


## A man pressed from behind while stepping away from the man pressing him braces against him on
## his legs unless he was held fast last tick (Crowd.in_press, PushBackPart._part): braced, he
## gives less ground and the man behind is pushed back more; stepping out of a press he goes with
## the push. One parting pass, the man behind come on 1 wu into him, the pair listed either way
## round, so the pressed man is its first man in one listing and its second in the other.
func test_a_man_stepping_out_of_a_press_does_not_brace() -> void:
	for pairs: PackedInt32Array in [PackedInt32Array([0, 1]), PackedInt32Array([1, 0])]:
		var at: Array = []
		for pressed: bool in [false, true]:
			var c := SoldierPushBack.Crowd.new()
			c.add_group(TOUCH, [])
			c.add(Vector2(-0.2, 0), Vector2.ZERO, Vector2(12, 0), MASS, R, STRENGTH, 0, 0, false,
					false, false, PACE, Vector2.ZERO, ACCEL, -1, false, 0.0, pressed)
			c.add(Vector2(-TOUCH - 0.5, 0), Vector2(-TOUCH + 0.5, 0), Vector2(60, 0), MASS, R,
					STRENGTH, 0, 0, false, false)
			var touch_sq := PackedFloat32Array()
			PushBackTouch._touch_sq(c, pairs, touch_sq)
			var left := PackedFloat32Array([STRENGTH * DELTA, STRENGTH * DELTA])
			var heat := PackedByteArray([0, 0])
			PushBackPart._part(c, pairs, touch_sq, PackedByteArray([1, 1]), false, DELTA, left, heat)
			at.append([c.pos[0].x, c.pos[1].x])
		var way: String = " (pairs %s)" % [pairs]
		assert_gt(at[1][0], at[0][0], "stepping out of a press he gives more ground" + way)
		assert_gt(at[1][1], at[0][1], "and the man behind is pushed back less" + way)


## Far out (1000 wu), a man held fast last tick stepping away from the man pressing him by less
## than the roundoff of where he stands (PushBackRoundoff.at, 0.001 wu there) is not stepping at
## all, so he braces as a man not held fast does; one stepping away twice the roundoff goes with
## the push and gives more ground. The pair listed either way round, as above.
func test_far_out_a_step_away_shorter_than_roundoff_still_braces() -> void:
	var o := Vector2(1000, 0)
	for pairs: PackedInt32Array in [PackedInt32Array([0, 1]), PackedInt32Array([1, 0])]:
		for case: Array in [[0.0005, false, "half the roundoff"], [0.002, true, "twice the roundoff"]]:
			var at: Array = []
			for pressed: bool in [false, true]:
				var c := SoldierPushBack.Crowd.new()
				c.add_group(TOUCH, [])
				c.add(o - Vector2(case[0], 0), o, Vector2(case[0] / DELTA, 0), MASS, R, STRENGTH, 0, 0,
						false, false, false, PACE, Vector2.ZERO, ACCEL, -1, false, 0.0, pressed)
				c.add(o - Vector2(TOUCH + 0.5, 0), o - Vector2(TOUCH - 0.5, 0), Vector2(60, 0), MASS, R,
						STRENGTH, 0, 0, false, false)
				var touch_sq := PackedFloat32Array()
				PushBackTouch._touch_sq(c, pairs, touch_sq)
				var left := PackedFloat32Array([STRENGTH * DELTA, STRENGTH * DELTA])
				var heat := PackedByteArray([0, 0])
				PushBackPart._part(c, pairs, touch_sq, PackedByteArray([1, 1]), false, DELTA, left, heat)
				at.append(c.pos[0].x)
			var way: String = "stepping away %s (pairs %s)" % [case[2], pairs]
			if case[1]:
				assert_gt(at[1], at[0], "out of a press he gives more ground, " + way)
			else:
				assert_eq(at[1], at[0], "he braces as a man not held fast does, " + way)


## A man running for the edge of his ground himself, touched from behind by a foe running a
## hair faster, runs on: the edge caps only what he is carried at beyond his own speed, and his
## legs take back only the hair (0.01 / 2 of the pair's speed, within his strength). He is not
## braked to what he could pull up from within his 50 wu of room (about 55 wu/s).
func test_a_man_running_for_the_edge_caught_from_behind_runs_on() -> void:
	var runner := Man.new(Vector2(0, 0), Vector2(RUN, 0), false)
	runner.vel = Vector2(RUN, 0)
	var chaser := Man.new(Vector2(-TOUCH, 0), Vector2(RUN + 0.01, 0), false)
	chaser.vel = Vector2(RUN + 0.01, 0)
	chaser.team = 1
	chaser.group = 1
	var men := [runner, chaser]
	_tick(men, [], Rect2(-200.0, -100.0, 200.0 + RUN * DELTA + 50.0, 200.0))
	assert_almost_eq(runner.vel.x, RUN, 1e-3, "he runs on at his own speed")


## A foe running a man down from behind at a little more than his speed carries him on, but his
## legs never brake him below the speed he was running at himself.
func test_a_man_caught_from_behind_running_is_not_braked_by_his_own_legs() -> void:
	var runner := Man.new(Vector2(TOUCH, 0), Vector2(10, 0), false)
	runner.vel = Vector2(10, 0)
	var chaser := Man.new(Vector2(0, 0), Vector2(10.2, 0), false)
	chaser.vel = Vector2(10.2, 0)
	chaser.team = 1
	chaser.group = 1
	var men := [runner, chaser]
	_tick(men)
	assert_gte(runner.vel.x, 10.0 - 1e-4, "he runs on at least as fast as he was running")
	assert_lte(runner.vel.x, 10.1 + 1e-4, "and no faster than the pair's shared speed")


# --- no overlap, whatever a man steers for -----------------------------------------------------

func test_a_man_driven_into_another_never_enters_his_body() -> void:
	var driven := Man.new(Vector2(0, 0), Vector2(60, 0), false)
	var stander := Man.new(Vector2(TOUCH + 1.0, 0))
	var men := [driven, stander]
	var closest := INF
	for _t in range(TICKS):
		_tick(men)
		closest = minf(closest, _closest(men))
	assert_gte(closest, TOUCH - SLACK, "his body stops at the other man's")


func test_coincident_bodies_are_parted() -> void:
	var a := Man.new(Vector2(5, 5))
	var b := Man.new(Vector2(5, 5))
	var men := [a, b]
	for _t in range(30):
		_tick(men)
	assert_almost_eq(_closest(men), TOUCH, 1e-3, "two bodies on one point step apart to touching")


# --- push back ---------------------------------------------------------------------------------

## Men standing touching in close order, rounding leaving each pair a hair inside touching, press
## on nobody: push-back answers a push, and nobody pushes.
func test_men_standing_touching_press_on_nobody() -> void:
	var men := []
	for k in range(9):
		men.append(Man.new(Vector2(float(k % 3), float(k / 3)) * (TOUCH - 1e-5)))
	var most := 0.0
	for _t in range(60):
		var c := _tick(men)
		for f in c.compression:
			most = maxf(most, f)
	assert_lt(most, 1.0, "no man of the standing block is pressed with a thirtieth of one man's push")

## A man standing is shoved by one comrade driven at him who does not stop short (a man running from
## the enemy): of equal strength, he holds his ground.
func test_a_man_holds_his_ground_against_a_push_no_stronger_than_his_own() -> void:
	var pusher := Man.new(Vector2(-TOUCH, 0), Vector2(30, 0), false)
	var stander := Man.new(Vector2(0, 0))
	var men := [pusher, stander]
	var c: SoldierPushBack.Crowd
	for _t in range(TICKS):
		c = _tick(men)
	assert_almost_eq(stander.pos.x, 0.0, 1e-3, "he does not give ground")
	assert_almost_eq(c.compression[1], STRENGTH, STRENGTH * 0.05,
			"pressed with the force the pusher drives with")


## A file of three driven men presses one standing man: his push back holds one of them, not all
## three, so he gives ground, and he is pressed with more than any one man of the file drives with.
func test_a_file_pressing_a_man_piles_up_and_he_gives_ground() -> void:
	var men := []
	for k in range(3):
		men.append(Man.new(Vector2(-TOUCH * (3 - k), 0), Vector2(30, 0), false))
	var stander := Man.new(Vector2(0, 0))
	men.append(stander)
	var c: SoldierPushBack.Crowd
	var closest := INF
	for _t in range(TICKS):
		c = _tick(men)
		closest = minf(closest, _closest(men))
	# TODO(#2107): he is shoved by position only, so he gives ground at the file's creep (about 1 wu
	# in these 4 s) rather than under its net push; raise this once the shove carries his speed.
	assert_gt(stander.pos.x, 1.0, "he is pushed back by a file stronger than he is")
	assert_gt(c.compression[3], 1.5 * STRENGTH, "the file's push piles up on him")
	assert_gte(closest, TOUCH - SLACK, "and no body of the file goes into another")


## A standing man pushes back on a body shoved into him as on a man stepping into him: a man spent
## (no push left in him) is driven by a comrade into the stander, who holds his ground and is
## pressed with the shove passed through the spent man.
func test_a_man_holds_off_a_body_shoved_into_him() -> void:
	var pusher := Man.new(Vector2(-2.0 * TOUCH, 0), Vector2(30, 0), false)
	var spent := Man.new(Vector2(-TOUCH, 0))
	spent.strength = 0.0
	var stander := Man.new(Vector2(0, 0))
	var men := [pusher, spent, stander]
	var c: SoldierPushBack.Crowd = _tick(men)
	# The pair the shove brings into touch is parted the same tick: what is left is the solver's
	# last-pass residual (1.0e-3 wu measured), not the 4.2e-3 wu of a pair never looked at.
	assert_gte(_closest(men), TOUCH - 2e-3, "on the first shove no body is pushed into another")
	var closest := INF
	for _t in range(TICKS):
		c = _tick(men)
		closest = minf(closest, _closest(men))
	assert_almost_eq(stander.pos.x, 0.0, 1e-2, "he does not give ground to a push his own size")
	assert_almost_eq(c.compression[2], STRENGTH, STRENGTH * 0.05, "and is pressed with it")
	assert_gte(closest, TOUCH - SLACK, "and no body enters another")


## A man who has stopped short still pushes back: stopping does not switch his push off. He
## steers toward the man shoving him (to keep his place) and has stopped short of him; he holds
## his ground as a man standing does, and is pressed with the shove.
func test_a_man_stopped_short_still_pushes_back() -> void:
	var pusher := Man.new(Vector2(-TOUCH, 0), Vector2(30, 0), false)
	var stopped := Man.new(Vector2(0, 0), Vector2(-30, 0))
	var men := [pusher, stopped]
	var c: SoldierPushBack.Crowd
	for _t in range(TICKS):
		c = _tick(men)
	assert_almost_eq(stopped.pos.x, 0.0, 1e-3, "he holds his ground against a push his own size")
	assert_almost_eq(c.compression[1], STRENGTH, STRENGTH * 0.05, "and is pressed with it")


## A man between a foe pressing him and comrades standing behind him: pressed between men, with no
## rock, none of the three bodies overlaps and the man in the middle is pressed from both sides.
func test_a_man_pressed_between_a_foe_and_his_comrades_is_compressed_not_overlapped() -> void:
	var foe := Man.new(Vector2(-TOUCH, 0), Vector2(30, 0), false)
	foe.team = 1
	foe.group = 1
	var foe2 := Man.new(Vector2(-2.0 * TOUCH, 0), Vector2(30, 0), false)
	foe2.team = 1
	foe2.group = 1
	var middle := Man.new(Vector2(0, 0))
	var behind := Man.new(Vector2(TOUCH, 0))
	var men := [foe2, foe, middle, behind]
	var c: SoldierPushBack.Crowd
	var closest := INF
	for _t in range(TICKS):
		c = _tick(men)
		closest = minf(closest, _closest(men))
	assert_gte(closest, TOUCH - SLACK, "no body overlaps another")
	assert_gt(c.compression[2], 1.5 * STRENGTH, "the man in the middle carries the two foes' push")
	assert_gt(c.compression[3], 0.0, "and the comrade behind him takes it too")


# --- rock --------------------------------------------------------------------------------------

func test_a_man_pressed_against_rock_stays_out_of_it_and_feels_it() -> void:
	var rock: Array[Rect2] = [Rect2(TOUCH, -50, 40, 100)]
	var pusher := Man.new(Vector2(-TOUCH, 0), Vector2(30, 0), false)
	var pinned := Man.new(Vector2(0, 0))
	var men := [pusher, pinned]
	var c: SoldierPushBack.Crowd
	for _t in range(TICKS):
		c = _tick(men, rock)
	assert_lte(pinned.pos.x, TOUCH - R + 1e-3, "his body stops at the rock's face")
	assert_gte(_closest(men), TOUCH - SLACK, "and the man behind does not go into him")
	assert_gt(c.compression[1], 0.0, "the rock and the man behind press him between them")


func test_a_man_inside_the_drawn_rock_when_the_tick_began_is_left_alone() -> void:
	var rock: Array[Rect2] = [Rect2(-10, -10, 20, 20)]
	var inside := Man.new(Vector2(0, 0))
	var men := [inside]
	var c := _tick(men, rock)
	assert_eq(inside.pos, Vector2(0, 0), "a body the rock already holds inside is not ejected")
	assert_eq(c.compression[0], 0.0)


# --- the field edge ----------------------------------------------------------------------------

## The field ends at x = 0; the men stand to its left.
const FIELD := Rect2(-200, -100, 200, 200)


func test_a_man_pressed_against_the_field_edge_is_not_pushed_off_it() -> void:
	var pusher := Man.new(Vector2(-TOUCH, 0), Vector2(30, 0), false)
	var pinned := Man.new(Vector2(0, 0))
	var men := [pusher, pinned]
	var c: SoldierPushBack.Crowd
	for _t in range(TICKS):
		c = _tick(men, [], FIELD)
	assert_lte(pinned.pos.x, 0.0, "contact never moves him off the field")
	assert_gte(_closest(men), TOUCH - SLACK, "and the man behind does not go into him")
	assert_gt(c.compression[1], 0.0, "the man behind presses him; the edge, no body, bears nothing")


func test_a_man_whose_own_step_takes_him_off_the_field_is_not_pulled_back() -> void:
	var walker := Man.new(Vector2(-1, 0), Vector2(RUN, 0))
	walker.vel = Vector2(RUN, 0)
	var men := [walker]
	_tick(men, [], FIELD)
	assert_almost_eq(walker.pos.x, -1.0 + RUN * DELTA, 1e-4,
			"contact bounds only what contact does: his own step stands")


# --- the grid ----------------------------------------------------------------------------------

# --- giving way ---------------------------------------------------------------------------------

## Runs `men` for `ticks` ticks. Returns the closest any two came, and for each man the number
## of times his sideways step (across his own heading) reversed while he and `other[k]` (an
## index into `men`, -1: none) met. They meet, read from the man's own heading (his drive) at
## the start of the tick, while the other is ahead of him or beside him (not yet past: his body
## not wholly behind the man's along that heading) and within his lane (his body overlaps the
## strip the man's body sweeps going on along it: nearer across the heading than their bodies'
## touching distance), and they are closing or level (the tick did not carry them apart). The
## meeting ends once the other is past him, out of his lane, or they are separating.
func _encounter(men: Array, other: Array, ticks: int, rocks: Array[Rect2] = []) -> Dictionary:
	var closest := INF
	var flips: Array[int] = []
	var last: Array[float] = []
	for k in range(men.size()):
		flips.append(0)
		last.append(0.0)
	for _t in range(ticks):
		var before: Array[Vector2] = []
		var heading: Array[Vector2] = []
		for m: Man in men:
			before.append(m.pos)
			heading.append(m.drive.normalized())
		_tick(men, rocks)
		closest = minf(closest, _closest(men))
		for k in range(men.size()):
			var o: int = other[k]
			if o < 0 or heading[k] == Vector2.ZERO:
				continue
			var ahead: Vector2 = before[o] - before[k]
			var past: bool = ahead.dot(heading[k]) <= -TOUCH
			var in_lane: bool = absf(ahead.cross(heading[k])) < TOUCH
			var apart: bool = men[o].pos.distance_to(men[k].pos) > ahead.length() + 1e-6
			var side: float = (men[k].pos - before[k]).cross(heading[k])   # across his heading
			if past or not in_lane or apart or absf(side) <= 1e-6:
				continue
			if last[k] != 0.0 and signf(side) != signf(last[k]):
				flips[k] += 1
			last[k] = side
	return {"closest": closest, "flips": flips}


## Two men meeting head on along one line: the farther from his place sidesteps to his right, in
## one move, and both get by to their places.
func test_head_on_the_farther_man_sidesteps_right_and_both_get_by() -> void:
	var far_man := Man.new(Vector2(0, 0))
	far_man.goals = [Vector2(60, 0)]
	var near_man := Man.new(Vector2(14, 0))
	near_man.goals = [Vector2(-20, 0)]
	var men := [far_man, near_man]
	var seen := _encounter(men, [1, 0], 600)
	assert_almost_eq(far_man.pos.distance_to(Vector2(60, 0)), 0.0, 0.5, "he got by to his place")
	assert_almost_eq(near_man.pos.distance_to(Vector2(-20, 0)), 0.0, 0.5, "and so did the other")
	assert_gte(seen["closest"], TOUCH - SLACK, "never inside each other")
	assert_eq(seen["flips"], [0, 0], "nobody's sideways step reversed while they met")


## The same meeting with rock on the farther man's right: he sidesteps left, never into the rock.
func test_with_rock_on_his_right_he_sidesteps_left() -> void:
	var rock := Rect2(Vector2(-50, R), Vector2(150, 40))   # its grown margin runs along y = 0
	var far_man := Man.new(Vector2(0, 0))
	far_man.goals = [Vector2(60, 0)]
	var near_man := Man.new(Vector2(14, 0))
	near_man.goals = [Vector2(-20, 0)]
	var men := [far_man, near_man]
	var deepest := 0.0
	var left := 0.0
	for _t in range(600):
		_tick(men, [rock])
		deepest = maxf(deepest, far_man.pos.y)
		left = minf(left, far_man.pos.y)
	assert_lte(deepest, 1e-4, "he never stepped into the rock")
	assert_lt(left, -1.0, "he stepped aside to his left")
	assert_almost_eq(far_man.pos.distance_to(Vector2(60, 0)), 0.0, 0.5, "and both got by")
	assert_almost_eq(near_man.pos.distance_to(Vector2(-20, 0)), 0.0, 0.5, "to their places")


## A man boxed in on both sides holds; the other, also heading in, sidesteps instead, and nobody
## enters another's body.
func test_a_man_boxed_in_holds_and_the_other_sidesteps() -> void:
	var boxed := Man.new(Vector2(0, 0))
	boxed.goals = [Vector2(100, 0)]
	var above := Man.new(Vector2(0, -TOUCH))
	var below := Man.new(Vector2(0, TOUCH))
	var other := Man.new(Vector2(TOUCH, 0))
	other.goals = [Vector2(-10, 0)]
	var men := [boxed, above, below, other]
	var seen := _encounter(men, [3, -1, -1, 0], 120)
	assert_almost_eq(boxed.pos.y, 0.0, 1e-4, "the boxed man never stepped aside")
	assert_gt(absf(other.pos.y), 1.0, "the other man stepped aside")
	assert_eq(seen["flips"][3], 0, "in one move")
	assert_gte(seen["closest"], TOUCH - SLACK, "and nobody entered another's body")


## The jam of the half-file explicatio: a file head (`head`) must reach the gap between two
## standing men of the rank ahead and go on through it; a rear-rank man (`rear`) walks along the
## row the other way to the head's old spot; the head has a comrade at his back. The head, farther
## from his place, is boxed by that comrade and the gap's post, so the rear man sidesteps out of
## his way; the head gets through, and the rear man goes on to his place. Each man is given his
## real place, as in the drill; no one's sideways step reverses while they meet (_encounter).
func test_a_file_head_and_a_rear_rank_man_blocking_each_other_both_get_through() -> void:
	var left_post := Man.new(Vector2(-TOUCH, 8.56))
	var right_post := Man.new(Vector2(TOUCH, 8.56))
	var head := Man.new(Vector2(3.9, 0))
	head.goals = [Vector2(0, 60)]
	var at_his_back := Man.new(Vector2(3.9, -TOUCH))
	var rear := Man.new(Vector2(-9.0, 0))
	rear.goals = [Vector2(3.9, 0)]
	var men := [left_post, right_post, head, at_his_back, rear]
	var seen := _encounter(men, [-1, -1, 4, -1, 2], 900)
	assert_almost_eq(head.pos.distance_to(Vector2(0, 60)), 0.0, 0.5, "the head got through the gap")
	assert_almost_eq(rear.pos.distance_to(Vector2(3.9, 0)), 0.0, 0.5, "the rear man reached his place")
	assert_gte(seen["closest"], TOUCH - SLACK, "nobody ever entered another's body")
	assert_eq(seen["flips"], [0, 0, 0, 0, 0], "nobody's sideways step reversed while they met")


func test_pairs_within_finds_every_close_pair_once() -> void:
	var points := PackedVector2Array()
	for k in range(40):
		points.append(Vector2(float(k % 7) * 6.0 - 20.0, float(k / 7) * 6.0 - 20.0))
	var reach := 9.0
	var found: PackedInt32Array = PushBackGrid.pairs_within(points, reach)
	var want: Dictionary = {}
	for a in range(points.size()):
		for b in range(a + 1, points.size()):
			if points[a].distance_to(points[b]) < reach:
				want[Vector2i(a, b)] = true
	var got: Dictionary = {}
	for k in range(0, found.size(), 2):
		var key := Vector2i(found[k], found[k + 1])
		assert_false(got.has(key), "pair %s found once" % key)
		got[key] = true
	assert_eq(got.size(), want.size(), "every close pair is found")
	for key in want:
		assert_true(got.has(key), "pair %s" % key)


# --- passing, following the file leader, and who stops short --------------------------------

## A crowd of men standing at `at`, each making for the place at `to` (none for Vector2.ZERO), all
## of one group.
func _crowd_of(at: Array, to: Array) -> SoldierPushBack.Crowd:
	var c := SoldierPushBack.Crowd.new()
	c.add_group(TOUCH, [])
	for k in range(at.size()):
		var p: Vector2 = at[k]
		var place: Vector2 = Vector2.ZERO if to[k] == Vector2.ZERO else to[k] - p
		c.add(p, p, Vector2.ZERO, MASS, R, 1.0, 0, 0, true, false, false, PACE, place, ACCEL, -1)
	return c


## A man held up who cannot tell which way to get round: man 1, making for a place past man 2 who
## stands in his way, stopped short of him this tick and is left with no step toward his place.
## Man 0, at `leader_at`, is his file leader.
func _in_doubt(leader_at: Vector2) -> SoldierPushBack.Crowd:
	var c := _crowd_of([leader_at, Vector2(0, 0), Vector2(TOUCH, 0)],
			[Vector2.ZERO, Vector2(30, 0), Vector2.ZERO])
	c.leader[1] = 0
	return c


## When in doubt, a soldier follows his leader: he steps toward his file leader's body at his pace.
func test_a_man_in_doubt_steps_after_his_file_leader() -> void:
	var c := _in_doubt(Vector2(0, -20))
	PushBackFollow._follow(c, PackedInt32Array([1, 2]), PackedByteArray([1, 0]), DELTA)
	assert_almost_eq(c.pos[1], Vector2(0, -PACE * DELTA), Vector2(1e-4, 1e-4),
			"he steps toward his leader at his walking pace")
	assert_almost_eq(c.vel[1], Vector2(0, -PACE), Vector2(1e-3, 1e-3), "and walks on at it")


## A man still stepping toward his own place is in no doubt, and a man with no file leader has no
## one to follow: neither steps after anyone.
func test_a_man_with_a_way_on_or_no_leader_does_not_follow() -> void:
	var c := _in_doubt(Vector2(0, -20))
	c.pos[1] = Vector2(0.3, 0)   # stopping short left him part of his step toward his place
	PushBackFollow._follow(c, PackedInt32Array([1, 2]), PackedByteArray([1, 0]), DELTA)
	assert_almost_eq(c.pos[1], Vector2(0.3, 0), Vector2(1e-6, 1e-6), "he keeps his own step")
	c = _in_doubt(Vector2(0, -20))
	c.leader[1] = -1
	PushBackFollow._follow(c, PackedInt32Array([1, 2]), PackedByteArray([1, 0]), DELTA)
	assert_almost_eq(c.pos[1], Vector2(0, 0), Vector2(1e-6, 1e-6), "the head of a file follows no one")
	c = _in_doubt(Vector2(0, -20))
	PushBackFollow._follow(c, PackedInt32Array([1, 2]), PackedByteArray([0, 0]), DELTA)
	assert_almost_eq(c.pos[1], Vector2(0, 0), Vector2(1e-6, 1e-6), "a man who was not held up keeps his step")


## Following never carries a man into a body: he steps no nearer his leader than touching him.
func test_a_man_following_his_leader_stops_at_his_body() -> void:
	var c := _in_doubt(Vector2(0, -TOUCH - 0.2))
	PushBackFollow._follow(c, PackedInt32Array([1, 2]), PackedByteArray([1, 0]), DELTA)
	assert_almost_eq(c.pos[1].distance_to(c.start[0]), TOUCH, 1e-4, "he closes up to touching and no nearer")
	c = _in_doubt(Vector2(0, -TOUCH))
	PushBackFollow._follow(c, PackedInt32Array([1, 2]), PackedByteArray([1, 0]), DELTA)
	assert_almost_eq(c.pos[1], Vector2(0, 0), Vector2(1e-6, 1e-6), "touching him already, he stays")


## A man in doubt touching his file leader, who stands beside him at his own place, with the man's
## place behind that leader along the file, steps along his leader's body toward the side his place
## lies, at his pace: he does not stand beside him for good. He steps no further than his place's
## own line square to the line between them, so a place 0.3 wu to that side takes a 0.3 wu step.
func test_a_man_in_doubt_beside_his_leader_comes_round_toward_his_place() -> void:
	var c := _crowd_of([Vector2(TOUCH, 0), Vector2(0, 0), Vector2(-TOUCH, 0)],
			[Vector2.ZERO, Vector2(TOUCH, -36), Vector2.ZERO])
	c.leader[1] = 0
	PushBackFollow._follow(c, PackedInt32Array([1, 2]), PackedByteArray([1, 0]), DELTA)
	assert_almost_eq(c.pos[1], Vector2(0, -PACE * DELTA), Vector2(1e-4, 1e-4),
			"he steps along his leader's body toward the side his place lies")
	assert_gt(c.pos[1].distance_to(c.start[0]), TOUCH, "no nearer his leader than touching")
	c = _crowd_of([Vector2(TOUCH, 0), Vector2(0, 0), Vector2(-TOUCH, 0)],
			[Vector2.ZERO, Vector2(TOUCH, -0.3), Vector2.ZERO])
	c.leader[1] = 0
	PushBackFollow._follow(c, PackedInt32Array([1, 2]), PackedByteArray([1, 0]), DELTA)
	assert_almost_eq(c.pos[1], Vector2(0, -0.3), Vector2(1e-4, 1e-4),
			"no further than his place's own line: a 0.3 wu step, not a whole pace")


## A man in doubt right behind his file leader, touching him, whose own place lies ahead of where
## that leader stands along the file, a little to one side, waits on him: he does not walk round his
## own file leader to get ahead of him, as a man of a file waits on the man of his file in his way
## (PushBackLanes._keeps_behind). With his place only just ahead of his leader along the file, he
## waits too. Stopping short left him a slide along the man in his way, back from his place: he
## keeps none of it, but stands where he began the tick.
func test_a_man_in_doubt_behind_his_leader_does_not_walk_round_him() -> void:
	for own in [Vector2(2, -20), Vector2(2, -TOUCH - 0.5)]:
		var c := _crowd_of([Vector2(0, -TOUCH), Vector2(0, 0), Vector2(0, TOUCH)],
				[Vector2(2, -56), own, Vector2.ZERO])
		c.leader[1] = 0
		c.pos[1] = Vector2(-0.3, 0)   # stopped short with a slide away from the side his place lies
		c.vel[1] = Vector2(-0.3, 0) / DELTA
		PushBackFollow._follow(c, PackedInt32Array([1, 2]), PackedByteArray([1, 0]), DELTA)
		assert_almost_eq(c.pos[1], Vector2(0, 0), Vector2(1e-6, 1e-6),
				"his place at %s, ahead of his leader or level: he stands behind him" % own)
		assert_almost_eq(c.vel[1], Vector2.ZERO, Vector2(1e-6, 1e-6), "and takes no step")


## A man in doubt does not go round a comrade to follow his leader: going round is what he is in
## doubt of. A comrade (man 3) touching him on his way to his leader, ahead and to his left, would
## take him nearer than touching: he gives the step up whole, stands where he began and sheds his
## speed, rather than slide along that man away from his leader's line. So too with a comrade 0.3
## wu short of touching straight ahead of him, whom his whole step would carry him into. Nothing
## stands on his way past the comrade, and he steps after his leader as before.
func test_a_man_in_doubt_does_not_go_round_a_comrade_to_follow_his_leader() -> void:
	var c := _in_doubt(Vector2(0, -40))
	c.add(Vector2(-0.6 * TOUCH, -0.8 * TOUCH), Vector2(-0.6 * TOUCH, -0.8 * TOUCH), Vector2.ZERO,
			MASS, R, 1.0, 0, 0, true, false, false, PACE, Vector2.ZERO, ACCEL, -1)
	c.vel[1] = Vector2(5, 0)
	var pairs := PackedInt32Array([1, 2, 1, 3])
	PushBackFollow._follow(c, pairs, PackedByteArray([1, 0, 0, 0]), DELTA)
	assert_almost_eq(c.pos[1], Vector2(0, 0), Vector2(1e-6, 1e-6),
			"a comrade in his way to his leader: he stands where he began")
	assert_almost_eq(c.vel[1], Vector2.ZERO, Vector2(1e-6, 1e-6), "and sheds his speed")
	c = _in_doubt(Vector2(0, -40))
	c.add(Vector2(0, -TOUCH - 0.3), Vector2(0, -TOUCH - 0.3), Vector2.ZERO,
			MASS, R, 1.0, 0, 0, true, false, false, PACE, Vector2.ZERO, ACCEL, -1)
	PushBackFollow._follow(c, pairs, PackedByteArray([1, 0, 0, 0]), DELTA)
	assert_almost_eq(c.pos[1], Vector2(0, 0), Vector2(1e-6, 1e-6),
			"a comrade 0.3 wu short of touching ahead: he gives the step up whole")
	assert_almost_eq(c.vel[1], Vector2.ZERO, Vector2(1e-6, 1e-6), "and sheds his speed")
	c = _in_doubt(Vector2(0, -40))
	c.add(Vector2(-1.5 * TOUCH, -TOUCH), Vector2(-1.5 * TOUCH, -TOUCH), Vector2.ZERO,
			MASS, R, 1.0, 0, 0, true, false, false, PACE, Vector2.ZERO, ACCEL, -1)
	PushBackFollow._follow(c, pairs, PackedByteArray([1, 0, 0, 0]), DELTA)
	assert_almost_eq(c.pos[1], Vector2(0, -PACE * DELTA), Vector2(1e-4, 1e-4),
			"the comrade clear of his step: he steps after his leader")


## Two men of a file whose places bring them together walk until they touch, and stand touching, from
## whatever distance they come: neither stops a part of a step short, where each would stand with a
## hair of air before him and feel nobody in his way. Neither comes into the other.
func test_two_men_who_meet_and_cannot_pass_come_to_touch() -> void:
	for gap: float in [0.002, 0.005, 0.3, 1.0, 2.77]:
		var men: Array[Vector2] = [Vector2(500, 500), Vector2(500 + TOUCH + gap, 500)]
		var mid: Vector2 = 0.5 * (men[0] + men[1])
		var vel: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
		var closest: float = INF
		var widest: float = 0.0   # over the last two seconds
		for t in range(600):
			var c := SoldierPushBack.Crowd.new()
			c.add_group(TOUCH, [])
			for k in range(2):
				var to: Vector2 = mid + Vector2(-2.0 + 4.0 * k, 0) - men[k]
				var pace: float = minf(22.0, sqrt(2.0 * ACCEL * to.length()))
				var v: Vector2 = vel[k].move_toward(to.normalized() * pace, ACCEL * DELTA)
				c.add(men[k], men[k] + v * DELTA, v, MASS, R, STRENGTH, 0, 0, true, false, false, 22.0, to, ACCEL, 0)
			PushBackSettle.settle(c, DELTA)
			for k in range(2):
				men[k] = c.pos[k]
				vel[k] = c.vel[k]
			closest = minf(closest, men[0].distance_to(men[1]))
			if t >= 480:
				widest = maxf(widest, men[0].distance_to(men[1]))
		gut.p("from %.3f apart: closest %.5f, standing at most %.5f" % [gap, closest, widest])
		assert_lt(widest, TOUCH + 1e-3, "from %.3f apart they stand touching" % gap)
		assert_gt(closest, TOUCH - 1e-3, "and neither comes into the other")


## A man within a step of his place stands on it while his own step leans toward it and goes no
## farther. One his speed carries off it, across it or past it is walking, however short the step, and
## so still keeps to his own side of a man he is passing; and so is one farther off than a step.
func test_a_man_carried_off_his_place_is_not_standing_on_it() -> void:
	var place := Vector2(0.19, 0.14)   # 0.24 off, within a step of 22 wu/s
	var steps := {place: 1, place * 0.1: 1, Vector2.ZERO: 1, -place * 0.5: 0, place * 1.2: 0,
			Vector2(-0.18, 0.015): 0, Vector2(0.05, -0.15): 0}
	var c := SoldierPushBack.Crowd.new()
	c.add_group(TOUCH, [])
	var want := PackedVector2Array()
	for step: Vector2 in steps:
		c.add(Vector2(500, 500), Vector2(500, 500) + step, step / DELTA, MASS, R, STRENGTH, 0, 0, true,
				false, false, 22.0, place, ACCEL, 0)
		want.append(step)
	c.add(Vector2(500, 500), Vector2(500, 500), Vector2.ZERO, MASS, R, STRENGTH, 0, 0, true, false,
			false, 22.0, place * 2.0, ACCEL, 0)
	want.append(Vector2.ZERO)
	var standing: PackedByteArray = PushBackDoubt._standing(c, want, DELTA)
	for k in range(steps.size()):
		assert_eq(standing[k], steps.values()[k], "his step %s, his place %s" % [want[k], place])
	assert_eq(standing[steps.size()], 0, "his place farther off than a step")


## A comrade who stands a hair off his place, leaning toward it, walks no lane: the way his own step
## points says nothing. A man touching him whose own place lies past his shoulder slides by, and comes
## to it, and is still on it long after; reading that lean as the comrade coming at him, or as a lane
## he must not cross, held him at that shoulder for good. (The three stand as men of a drill did: the
## man, the comrade, and the man's file leader at his back.)
func test_a_man_gets_by_a_comrade_standing_at_his_place() -> void:
	var men: Array[Vector2] = [Vector2.ZERO, Vector2(8.986664, -0.481171), Vector2(4.93, 7.56)]
	var places: Array[Vector2] = [Vector2(4.921478, -28.45158), men[1] + Vector2(-0.020416, 0.006668)]
	var vel: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]
	var came: int = -1
	var off: float = 0.0
	for t in range(900):
		var c := SoldierPushBack.Crowd.new()
		c.add_group(TOUCH, [])
		for k in range(3):
			var to: Vector2 = places[k] - men[k] if k < 2 else Vector2.ZERO
			var want: Vector2 = to.normalized() * minf(sqrt(2.0 * ACCEL * to.length()), to.length() / DELTA)
			var v: Vector2 = vel[k].move_toward(want.limit_length(22.0), ACCEL * DELTA)
			c.add(men[k], men[k] + v * DELTA, v, MASS, R, STRENGTH, 0, 0, true, false, false, 22.0, to, ACCEL, 0)
		c.leader[0] = 2
		PushBackSettle.settle(c, DELTA)
		for k in range(3):
			men[k] = c.pos[k]
			vel[k] = c.vel[k]
		var left: float = men[0].distance_to(places[0])
		if came < 0 and left < 0.1:
			came = t
		elif came >= 0:
			off = maxf(off, left)
	gut.p("came to his place at tick %d, ended at %s" % [came, men[0]])
	assert_between(came, 1, 300, "he goes on by the standing man to his own place")
	assert_lt(off, 22.0 * DELTA, "and stays on it")


## Two comrades stepping against each other whose ways to their places are opposed are passing
## each other (PushBackWedge._passing).
func test_two_men_stepping_against_each_other_to_opposed_places_are_passing() -> void:
	var c := _crowd_of([Vector2(0, 0), Vector2(TOUCH, 3)], [Vector2(30, 0), Vector2(-30, 3)])
	var want := PackedVector2Array([Vector2(1, 0), Vector2(-1, 0)])
	assert_true(PushBackWedge._passing(c, 0, 1, want), "opposed steps and opposed ways: passing")
	assert_true(PushBackWedge._passing(c, 1, 0, want), "and so from either side")
	want = PackedVector2Array([Vector2(1, 0), Vector2(1, 0)])
	assert_false(PushBackWedge._passing(c, 0, 1, want), "steps the same way: not passing")


## A man standing on a comrade's place and stepping toward him is passing him, though their ways
## are not opposed (the file head on the rear man's spot, PushBackWedge._coming_off_place).
func test_a_man_on_a_comrades_place_stepping_toward_him_is_passing_him() -> void:
	var c := _crowd_of([Vector2(0, 0), Vector2(TOUCH, 0)], [Vector2(TOUCH, 1), Vector2(TOUCH, 40)])
	var want := PackedVector2Array([Vector2(0.5, 0), Vector2(-0.5, 0.1)])
	assert_true(PushBackWedge._coming_off_place(c, want, 1, 0), "he stands on the place and steps at him")
	assert_true(PushBackWedge._passing(c, 0, 1, want), "so the two are passing")


## A man standing on the place of the comrade behind him who steps on along his own way, away
## from him, as a file closing up does, is not passing him, though the man behind creeps back a
## little and so steps against him.
func test_a_file_closing_up_is_not_passing() -> void:
	var c := _crowd_of([Vector2(0, 0), Vector2(TOUCH, 0)], [Vector2(TOUCH, 0), Vector2(30, 0)])
	var want := PackedVector2Array([Vector2(-0.1, 0), Vector2(0.5, 0)])
	assert_false(PushBackWedge._coming_off_place(c, want, 1, 0), "he steps away from the man behind")
	assert_false(PushBackWedge._passing(c, 0, 1, want), "so the two are not passing")


## A unit of `count` men for PushBackUnits.gather.
func _gather_unit(count: int) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = count
	add_child_autofree(u)
	u.position = Vector2(500, 500)
	u.seed_sim_soldiers()
	return u


## Each man of a unit answers for himself whether he stops short of his comrades
## (PushBackUnits.gather): a running man presses on, a rider riding at a runner presses on, and a
## man of a fighting regiment with no foe near him stops short.
func test_each_man_answers_for_himself_whether_he_stops_short() -> void:
	var u := _gather_unit(4)
	u.state = Unit.State.ROUTING
	var n: int = u._sim_soldier_pos.size()
	u._sim_flight_dir.resize(n)
	u._sim_flight_dir.fill(Vector2.UP)   # each running his own way
	u._sim_body_vel.resize(n)
	u._sim_body_vel.fill(Vector2.UP * 2.0 * SoldierCombat.STATIC_FRICTION_VELOCITY_GATE)
	var c := PushBackUnits.gather([u] as Array[Unit])
	assert_false(c.stops.has(1), "a running man presses on")
	u._sim_flight_dir = PackedVector2Array()   # rallied: no way of flight (Unit._reform_where_men_stand)
	u.state = Unit.State.FIGHTING
	c = PushBackUnits.gather([u] as Array[Unit])
	assert_eq(c.stops[1], 1, "a man of a fighting regiment with no foe near him stops short")
	u._sim_chase_dir = PackedVector2Array([Vector2.ZERO, Vector2.UP, Vector2.ZERO, Vector2.ZERO])
	c = PushBackUnits.gather([u] as Array[Unit])
	assert_eq(c.stops[1], 0, "a rider riding at a runner he sees presses on")
	assert_eq(c.stops[0], 1, "his comrade who rides at no one stops short")


## Each man knows his file leader (PushBackUnits.gather, Crowd.leader): the man of his file one rank
## ahead of him in his unit's order, in the line by its files and ranks and in the square by its
## cells; the head of a file has none.
func test_each_man_knows_the_man_ahead_of_him_in_his_file() -> void:
	var u := _gather_unit(12)
	var n: int = u._sim_soldier_pos.size()
	assert_eq(n, 12, "setup: twelve men")
	u._sim_soldier_file = PackedInt32Array()
	u._sim_soldier_rank = PackedInt32Array()
	for i in range(n):   # four files three deep, dealt out of array order
		var at: int = (i * 5) % n
		u._sim_soldier_file.append(at % 4)
		u._sim_soldier_rank.append(at / 4)
	var c := PushBackUnits.gather([u] as Array[Unit])
	var checked: int = 0
	for i in range(n):
		var l: int = c.leader[i]
		if u._sim_soldier_rank[i] == 0:
			assert_eq(l, -1, "the head of a file follows no one")
			continue
		assert_eq(u._sim_soldier_file[l], u._sim_soldier_file[i], "his leader is of his file")
		assert_eq(u._sim_soldier_rank[l], u._sim_soldier_rank[i] - 1, "one rank ahead of him")
		checked += 1
	assert_gt(checked, 0, "setup: some men stand behind another")
	u._sim_soldier_square_slot = PackedInt32Array()
	for i in range(n):
		u._sim_soldier_square_slot.append(i)
	u.formation_mode = Unit.FORMATION_SQUARE
	assert_true(u.in_square(), "setup: the unit stands in square")
	var files: int = UnitFormation.square_files(n)
	c = PushBackUnits.gather([u] as Array[Unit])
	assert_eq(c.leader[files], 0, "in the square, the man of the cell behind follows the man before him")
	assert_eq(c.leader[0], -1, "and the front cell's man follows no one")


## A unit that kept its files in the line and then formed square stands in the square's files: each
## man's file (Crowd.file) is his file leader's, read off the same cells, not the line's files his
## unit dealt before (Unit._sim_soldier_file, which the square leaves as it was).
func test_in_the_square_a_mans_file_is_his_file_leaders() -> void:
	var u := _gather_unit(24)
	u.file_major_reform_mode = Unit.ReformMode.FILE_MAJOR
	u.formation_slots(24, true, false)
	u.set_formation(Unit.FORMATION_SQUARE)
	u.formation_slots(24, true, false)
	assert_true(u.in_square(), "setup: the unit stands in square")
	assert_eq(u._sim_soldier_file.size(), 24, "setup: the line's files are still dealt")
	u._sim_to_place.resize(24)   # each man has read his way to his place, as his step does
	var c := PushBackUnits.gather([u] as Array[Unit])
	var led: int = 0
	for m in range(c.pos.size()):
		var l: int = c.leader[m]
		if l < 0:
			continue
		led += 1
		assert_gt(c.file[m], -1, "man %d has a file" % m)
		assert_eq(c.file[m], c.file[l], "man %d stands in his file leader's file" % m)
	assert_gt(led, 0, "setup: some men have a file leader")


## A line that does not keep its files deals none: though a pairing holds its men on cells of its
## row grid (Unit._sim_soldier_row_slot, as a hold-ground reflection holds them), no man of it
## stands in a file (Crowd.file) or follows a file leader (Crowd.leader).
func test_a_row_major_line_deals_no_files() -> void:
	var u := _gather_unit(12)
	u.file_major_reform_mode = Unit.ReformMode.ROW_MAJOR
	var n: int = u._sim_soldier_pos.size()
	u._sim_soldier_row_slot = PackedInt32Array()
	for i in range(n):   # each man on the cell of the man opposite him
		u._sim_soldier_row_slot.append(n - 1 - i)
	u._row_slot_files = u.formation_files(n)
	assert_false(u.in_square(), "setup: the unit stands in line")
	u._sim_to_place.resize(n)   # each man has read his way to his place, as his step does
	var c := PushBackUnits.gather([u] as Array[Unit])
	assert_eq(u._sim_soldier_row_slot.size(), n, "setup: the pairing still holds every man")
	for m in range(n):
		assert_eq(c.file[m], -1, "man %d stands in no file" % m)
		assert_eq(c.leader[m], -1, "man %d follows no file leader" % m)


# --- a place under another unit's man: in doubt, he follows his leader ------------------------

## Where man 0's place lies in the _under_foreign scene: past the comrade standing in his way, on
## the line to him. The rule of the road reads his side off the way to it: square on the line, he
## steps right (+y), and from there his way leans back left.
const UNDER_PLACE := Vector2(2.0 * TOUCH, 0.0)


## Man 0 of a unit, at `at`, making for his place at UNDER_PLACE; man 1, a comrade standing at
## (TOUCH, 0), in his way; man 2, a standing man of another unit, at `under`, by default with his
## body over that place; man 3, a comrade standing at (0, -20). Man 0 steps toward his place at his
## pace. `leader`, man 0's file leader (Crowd.leader), -1 for none (the head of his file).
func _under_foreign(at: Vector2, leader: int,
		under: Vector2 = UNDER_PLACE + Vector2(1, 0)) -> SoldierPushBack.Crowd:
	var c := SoldierPushBack.Crowd.new()
	c.add_group(TOUCH, [])
	c.add_group(TOUCH, [])
	var step: Vector2 = (UNDER_PLACE - at).limit_length(PACE * DELTA)
	c.add(at, at + step, step / DELTA, MASS, R, STRENGTH, 0, 0, true, false, false, PACE,
			UNDER_PLACE - at, INF, -1)   # he can always pull up short
	c.add(Vector2(TOUCH, 0), Vector2(TOUCH, 0), Vector2.ZERO, MASS, R, STRENGTH, 0, 0, true, false)
	c.add(under, under, Vector2.ZERO, MASS, R, STRENGTH, 0, 1, true, false)
	c.add(Vector2(0, -20), Vector2(0, -20), Vector2.ZERO, MASS, R, STRENGTH, 0, 0, true, false)
	c.leader[0] = leader
	return c


## Man 0 of the _under_foreign scene over `ticks` ticks, each from where the last left him: the
## y of each step he took.
func _under_foreign_steps(leader: int, ticks: int,
		under: Vector2 = UNDER_PLACE + Vector2(1, 0)) -> Array[float]:
	var at := Vector2.ZERO
	var dys: Array[float] = []
	for _t in range(ticks):
		var c := _under_foreign(at, leader, under)
		PushBackSettle.settle(c, DELTA)
		dys.append(c.pos[0].y - at.y)
		at = c.pos[0]
	return dys


## How many times the sideways steps `dys` turn back the other way.
func _turns(dys: Array[float]) -> int:
	var turns: int = 0
	var last: float = 0.0
	for dy in dys:
		if absf(dy) <= 1e-6:
			continue
		if last != 0.0 and signf(dy) != signf(last):
			turns += 1
		last = dy
	return turns


## The scene is what it says: man 0's place lies under the other unit's man (_place_taken), and
## not once that man stands clear of it, nor when a man of his own unit stands on it.
func test_setup_a_place_under_another_units_man_is_taken() -> void:
	var c := _under_foreign(Vector2.ZERO, -1)
	var grid := PushBackGrid.new(c.pos, TOUCH)
	assert_true(PushBackFollow._place_taken(c, grid, 2.0 * TOUCH, 0), "his place lies under him")
	c = _under_foreign(Vector2.ZERO, -1, UNDER_PLACE + Vector2(TOUCH + 1.0, 0))
	grid = PushBackGrid.new(c.pos, TOUCH)
	assert_false(PushBackFollow._place_taken(c, grid, 2.0 * TOUCH, 0), "clear of him, it is not")
	c = _under_foreign(Vector2.ZERO, -1)
	c.group[2] = 0
	grid = PushBackGrid.new(c.pos, TOUCH)
	assert_false(PushBackFollow._place_taken(c, grid, 2.0 * TOUCH, 0),
			"a comrade of his own unit on it takes no place from him")


## Control: with the man of another unit standing just clear of his place, the head of a file
## steps aside round the comrade in his way, as the rule of the road has him do.
func test_setup_with_his_place_free_he_steps_aside() -> void:
	var c := _under_foreign(Vector2.ZERO, -1, UNDER_PLACE + Vector2(TOUCH + 1.0, 0))
	PushBackSettle.settle(c, DELTA)
	assert_gt(c.pos[0].y, 0.0, "he steps aside to his right")


## A rear-rank man whose place lies under another unit's man is in doubt: he does not step aside,
## round a comrade, toward a place he cannot take; he steps after his file leader, the same way
## every tick, and never into a body.
func test_a_rear_rank_man_whose_place_is_taken_follows_his_file_leader() -> void:
	var dys := _under_foreign_steps(3, 20)
	assert_almost_eq(dys[0], -PACE * DELTA, 1e-4, "his first step is after his file leader")
	for dy in dys:
		assert_lte(dy, 1e-6, "he never steps aside, away from his leader")
	assert_eq(_turns(dys), 0, "he never turns back the other way")
	var c := _under_foreign(Vector2.ZERO, 3)
	PushBackSettle.settle(c, DELTA)
	assert_gte(c.pos[0].distance_to(c.pos[1]), TOUCH - SLACK, "and never into his comrade")


## A front-rank man, the head of his file, whose place lies under another unit's man has no one
## ahead of him in his file to follow, and no side to go round to: he does not step aside, back and
## forth, but waits where he stopped short of the comrade in his way.
func test_a_front_rank_man_whose_place_is_taken_waits_and_does_not_flip() -> void:
	var dys := _under_foreign_steps(-1, 20)
	for dy in dys:
		assert_almost_eq(dy, 0.0, 1e-6, "he never steps aside")
	var c := _under_foreign(Vector2.ZERO, -1)
	PushBackSettle.settle(c, DELTA)
	assert_almost_eq(c.pos[0], Vector2.ZERO, Vector2(1e-4, 1e-4), "he holds where he stopped short")


## The head of a file (man 0, no leader) at `y_at` making east for his place at MEET_Y_PLACE, which
## a standing man of another unit (man 2) covers; and a comrade (man 1) at `o_at` walking west for his
## own place at MEET_O_PLACE, nearer it than man 0 is to his. Each steps toward his place at his
## pace.
const MEET_Y_PLACE := Vector2(3.0 * TOUCH, 0.0)
const MEET_O_PLACE := Vector2(-TOUCH, 0.0)


func _meeting_under_foreign(y_at: Vector2, o_at: Vector2) -> SoldierPushBack.Crowd:
	var c := SoldierPushBack.Crowd.new()
	c.add_group(TOUCH, [])
	c.add_group(TOUCH, [])
	for m in [[y_at, MEET_Y_PLACE], [o_at, MEET_O_PLACE]]:
		var at: Vector2 = m[0]
		var step: Vector2 = (m[1] - at).limit_length(PACE * DELTA)
		c.add(at, at + step, step / DELTA, MASS, R, STRENGTH, 0, 0, true, false, false, PACE,
				m[1] - at, INF, -1)
	var under: Vector2 = MEET_Y_PLACE + Vector2(1, 0)
	c.add(under, under, Vector2.ZERO, MASS, R, STRENGTH, 0, 1, true, false)
	return c


## Two comrades walking at each other, the one farther from his place (man 0) bound to go round by
## the rule of the road, but his place lies under another unit's man, so he is in doubt and does not
## step aside. The comrade coming at him, still heading for him, goes round him instead, and gets by;
## they do not stand nose to nose tick after tick.
func test_a_moving_comrade_goes_round_a_man_in_doubt() -> void:
	var y_at := Vector2.ZERO
	var o_at := Vector2(TOUCH + 0.5, 0.0)
	var c := _meeting_under_foreign(y_at, o_at)
	var grid := PushBackGrid.new(c.pos, TOUCH)
	assert_true(PushBackFollow._place_taken(c, grid, 2.0 * TOUCH, 0), "precondition: his place is taken")
	assert_gt(c.place[0].length(), c.place[1].length(), "precondition: he is the farther from his place")
	var passed: bool = false
	var sidestepped: bool = false
	for _t in range(60):
		c = _meeting_under_foreign(y_at, o_at)
		PushBackSettle.settle(c, DELTA)
		sidestepped = sidestepped or absf(c.pos[1].y - o_at.y) > 1e-6
		assert_almost_eq(c.pos[0].y, y_at.y, 1e-6, "the man in doubt never steps aside")
		y_at = c.pos[0]
		o_at = c.pos[1]
		if o_at.x < y_at.x:
			passed = true
			break
	assert_true(sidestepped, "the comrade coming at him steps aside")
	assert_true(passed, "and gets by him")


## A man whose nearest comrades stand at one distance from him steps out toward none of them: no
## one of them is the nearest, and none is picked by the order the men are listed in
## (PushBackSameSpot._to_own). A comrade nearer than both is the one he steps toward.
func test_a_man_with_two_nearest_comrades_at_one_distance_picks_neither() -> void:
	var c := SoldierPushBack.Crowd.new()
	var no_rock: Array[Rect2] = []
	c.add_group(TOUCH, no_rock)
	for p in [Vector2(0, 0), Vector2(20, 0), Vector2(-20, 0)]:
		c.add(p, p, Vector2.ZERO, MASS, R, STRENGTH, 0, 0, true, false)
	assert_eq(PushBackSameSpot._to_own(c, 0), Vector2.ZERO, "two comrades at one distance: neither")
	c.add(Vector2(0, 15), Vector2(0, 15), Vector2.ZERO, MASS, R, STRENGTH, 0, 0, true, false)
	assert_eq(PushBackSameSpot._to_own(c, 0), Vector2(0, 1), "a nearer comrade: toward him")


## A man running from the enemy presses on into his comrades and steps aside for none
## (PushBackGiveWay), so he holds no lane beside a comrade he passes either
## (PushBackBeside._keep_beside): his step across the lane of a comrade walking the other way stands.
func test_a_runner_passing_a_comrade_keeps_his_own_step() -> void:
	var c := SoldierPushBack.Crowd.new()
	c.add_group(TOUCH, [])
	# The runner steps east and a little north; his comrade, 30 east and 12 north, walks west.
	c.add(Vector2.ZERO, Vector2(10, 2), Vector2(600, 120), MASS, R, 1.0, 0, 0, false, false, false,
			PACE, Vector2.ZERO, ACCEL, -1, true)
	c.add(Vector2(30, 12), Vector2(20, 12), Vector2(-600, 0), MASS, R, 1.0, 0, 0, true, false)
	var standing := PackedByteArray([0, 0])
	assert_true(PushBackWedge._passing(c, 0, 1, c.step), "precondition: the two pass each other")
	PushBackBeside._keep_beside(c, PackedInt32Array([0, 1]), c.step.duplicate(), standing)
	assert_eq(c.pos[0], Vector2(10, 2), "the runner keeps his step across his comrade's lane")
	assert_eq(c.vel[0], Vector2(600, 120), "and his speed")


## The rule is the runner's alone: a comrade who walks the other way still keeps his own lane beside him.
func test_a_comrade_keeps_his_lane_beside_a_runner_who_passes_him() -> void:
	var c := SoldierPushBack.Crowd.new()
	c.add_group(TOUCH, [])
	# The runner goes due east; his comrade, 30 east and 12 north, walks west and a little south.
	c.add(Vector2.ZERO, Vector2(10, 0), Vector2(600, 0), MASS, R, 1.0, 0, 0, false, false, false,
			PACE, Vector2.ZERO, ACCEL, -1, true)
	c.add(Vector2(30, 12), Vector2(20, 10), Vector2(-600, -120), MASS, R, 1.0, 0, 0, true, false)
	var standing := PackedByteArray([0, 0])
	assert_true(PushBackWedge._passing(c, 0, 1, c.step), "precondition: the two pass each other")
	PushBackBeside._keep_beside(c, PackedInt32Array([0, 1]), c.step.duplicate(), standing)
	assert_eq(c.pos[1], Vector2(20, 12), "he does not close on the runner's lane")
	assert_eq(c.pos[0], Vector2(10, 0), "and the runner runs on")
