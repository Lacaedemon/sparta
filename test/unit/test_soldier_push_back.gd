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
	## The points he walks to in turn, the last his place (none: he walks at `drive`).
	var goals: Array[Vector2] = []

	func _init(p: Vector2, d: Vector2 = Vector2.ZERO, s: bool = true) -> void:
		pos = p
		drive = d
		stops = s


## One tick for `men`: each steps his own velocity toward his drive at ACCEL, as a body step does,
## then the crowd resolves contact. `rocks`, the drawn block rects, grown by R for the backstop.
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
		var v: Vector2 = m.vel.move_toward(m.drive, ACCEL * DELTA)
		var held: bool = not rocks.is_empty() and not PathField.inside_any_rect(m.pos, rocks)
		c.add(m.pos, m.pos + v * DELTA, v, m.mass, R, m.strength, m.team, m.group, m.stops, held,
				m.down, PACE, place, ACCEL)
	SoldierPushBack.settle(c, DELTA)
	for k in range(men.size()):
		men[k].pos = c.pos[k]
		men[k].vel = c.vel[k]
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
	for _t in range(TICKS):
		var c := _tick(men)
		closest = minf(closest, _closest(men))
		most = maxf(most, maxf(c.compression[0], c.compression[1]))
	assert_almost_eq(closest, TOUCH, 1e-3, "he walks up to the man and stops at his body")
	assert_almost_eq(stander.pos.x, 30.0, 1e-4, "the man he stopped short of was never pushed")
	assert_eq(most, 0.0, "a man who stops short of another presses on no one")
	assert_almost_eq(walker.vel.x, 0.0, 1e-4, "he stands, not walking on into the man")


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


## The same comrade standing beyond the runner's stopping distance: he pulls up short of him.
func test_a_runner_blocked_beyond_his_stopping_distance_stops_short() -> void:
	var seen := _run_at(1.5 * RUN * RUN / (2.0 * ACCEL))
	assert_almost_eq(seen["closest"], TOUCH, 1e-3, "he pulls up at the man's body")
	assert_eq(seen["pressed"], [0.0, 0.0], "pressing on no one")
	assert_almost_eq(seen["runner"].vel.x, 0.0, 1e-4, "and stands")


## A body stops against a body: a man driven into another (he does not stop short) is held off
## him and loses the speed carrying him into him, keeping the speed along him; a man touching
## nobody keeps the velocity his own step gave him.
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
	assert_gte(runner.vel.dot(n), -1e-4, "he keeps no speed into the man")
	assert_gt(runner.vel.length(), 10.0, "but keeps his speed along him")
	assert_eq(free.vel, Vector2(59.5, 20), "a man touching nobody keeps his own step's velocity")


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
	assert_gt(c.compression[0], 0.0, "the blow presses on the rider (_part parts their bodies)")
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
		var stop: float = SoldierPushBack._pull_up(ACCEL, DELTA, room) if room >= 0.0 else 0.0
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


## The work census counts each walk over the pairs once per pair. Two foes standing just touching
## (one pair): finding the men in a press walks it to find it touching and once more (the foes
## hold each other fast, and no one else is newly held, so no second pass); parting walks it once
## and stops, as nothing overlaps; the velocity stage walks it to find it touching, once for the
## enemy collisions (no change, so no second pass), once for the comrades' stop, and once to stop
## the men down the press (SoldierPressStop: nothing to trim, so no second pass); the squeeze
## (SoldierSqueeze) walks it once more to read the force on each man: 2 + 1 + 4 + 1 = 8.
func test_the_census_counts_each_walk_once_per_pair() -> void:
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
	assert_eq(counted, 8)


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

## A man standing is shoved by one comrade driven at him who does not stop short (a man of a block
## in the press): of equal strength, he holds his ground.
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
	assert_gt(c.compression[1], 0.0, "the edge and the man behind press him between them")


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
## of times his sideways (y) step reversed while he and `other[k]` (an index into `men`, -1: none)
## met. They meet, read from the man's own heading (his drive) at the start of the tick, while the
## other is ahead of him or beside him (not yet past: his body not wholly behind the man's along
## that heading) and within his lane (his body overlaps the strip the man's body sweeps going on
## along it: nearer across the heading than their bodies' touching distance), and they are closing
## or level (the tick did not carry them apart). The meeting ends once the other is past him, out
## of his lane, or they are separating.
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
			var dy: float = men[k].pos.y - before[k].y
			if past or not in_lane or apart or absf(dy) <= 1e-6:
				continue
			if last[k] != 0.0 and signf(dy) != signf(last[k]):
				flips[k] += 1
			last[k] = dy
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
	var found: PackedInt32Array = SoldierPushBack.pairs_within(points, reach)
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
