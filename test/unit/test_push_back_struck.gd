extends GutTest
## PushBackStruck: a running man an enemy runs into takes one blow a tick, which hurts him by the
## capped change in speed it makes and may fell him, as ManContact (SoldierEnemyContact) hurts and
## fells a man, and never carries him faster than a blow drives a man.

const DELTA := 1.0 / 60.0
const R := 4.5
const TOUCH := 2.0 * R
## The striker, a horse: six times the runner's mass.
const HORSE := 6.0
## The striker's speed: twice the hard-blow speed and twice the knockback cap, so the blow is hard
## and would carry the runner past the cap (HORSE / (1 + HORSE) of it, over 1.7 times the cap).
const CHARGE := 2.0 * maxf(SoldierCombat.COLLISION_DAMAGE_MIN_SPEED,
		SoldierCombat.KNOCKBACK_SPEED_MAX)
## A bracing past any fall: the blow's impulse stays under the runner's tipping threshold.
const BRACED := 100.0
## A runner's speed (wu/s) in flight, for a foe closing on him at a crawl.
const FLEE := 20.0

var _iterations: int = SoldierPushBack.ITERATIONS
var _rng_state: int = 0
var _rng_seed: int = 0


func before_each() -> void:
	_iterations = SoldierPushBack.iterations
	SoldierPushBack.iterations = SoldierPushBack.ITERATIONS
	_rng_seed = Replay.rng.seed
	_rng_state = Replay.rng.state


func after_each() -> void:
	GroundField.active = null
	SoldierPushBack.iterations = _iterations
	Replay.rng.seed = _rng_seed
	Replay.rng.state = _rng_state


## A runner (man 0) standing at the origin with `brace`, `run` his speed west (as his own step left
## him), struck from the east by a horseman (man 1) touching him and riding west at CHARGE. Neither
## has strength left to push back, so the blow alone moves them.
func _scene(brace: float, run: float = 0.0) -> SoldierPushBack.Crowd:
	var c := SoldierPushBack.Crowd.new()
	c.add_group(TOUCH, [])
	c.add_group(TOUCH, [])
	var v := Vector2(-run, 0)
	c.add(Vector2.ZERO, Vector2.ZERO, v, 1.0, R, 0.0, 0, 0, false, false, false, INF,
			Vector2.ZERO, INF, -1, true, brace)
	var w := Vector2(-CHARGE, 0)
	c.add(Vector2(TOUCH, 0), Vector2(TOUCH, 0), w, HORSE, R, 0.0, 1, 1, false, false)
	return c


## The contact speeds of `c`'s one pair, over the solver's passes.
func _speeds(c: SoldierPushBack.Crowd) -> void:
	var left := PackedFloat32Array()
	left.resize(c.pos.size())
	PushBackSpeeds._contact_speeds(c, PackedInt32Array([0, 1]), PackedFloat32Array(), left, DELTA)


## How many draws Replay.rng made since it stood at `state`: the draws a probe at that state makes
## before it stands where Replay.rng does (-1 past ten).
func _draws_since(state: int) -> int:
	var probe := RandomNumberGenerator.new()
	probe.seed = Replay.rng.seed
	probe.state = state
	for k in range(11):
		if probe.state == Replay.rng.state:
			return k
		probe.randf()
	return -1


## The pair's speed together, as the blow would carry them uncapped.
func _together(run: float) -> float:
	return (run + HORSE * CHARGE) / (1.0 + HORSE)


## A hard blow on a braced runner, who stays on his feet: he is carried at the knockback cap, hurt by
## that change in speed alone, and the fall is drawn once, however many passes the solver makes.
func test_one_hard_blow_on_a_standing_runner_hurts_him_by_his_capped_change_once() -> void:
	var c := _scene(BRACED)
	assert_gt(_together(0.0), SoldierCombat.KNOCKBACK_SPEED_MAX, "precondition: the cap binds")
	assert_gt(SoldierPushBack.iterations, 1, "precondition: the solver makes several passes")
	var state: int = Replay.rng.state
	_speeds(c)
	assert_eq(c.fell[0], 0, "braced, he stays on his feet")
	assert_almost_eq(-c.vel[0].x, SoldierCombat.KNOCKBACK_SPEED_MAX, 1e-3, "carried at the cap")
	var hurt: float = SoldierCombat.collision_damage(Vector2(SoldierCombat.KNOCKBACK_SPEED_MAX, 0))
	assert_almost_eq(c.hurt[0], hurt, 1e-3, "hurt by the change in speed the blow made, once")
	assert_eq(_draws_since(state), 1, "one fall drawn for the one blow")
	assert_eq(c.struck_by[0], 1, "struck by the horseman's unit")


## The same blow struck over more passes adds nothing: the pair's speeds are left as the blow left
## them, though the horseman still comes on at him.
func test_more_passes_add_no_blow() -> void:
	var c := _scene(BRACED)
	_speeds(c)
	var hurt: float = c.hurt[0]
	var vel: PackedVector2Array = c.vel.duplicate()
	SoldierPushBack.iterations = 4 * SoldierPushBack.ITERATIONS
	var d := _scene(BRACED)
	var state: int = Replay.rng.state
	_speeds(d)
	assert_almost_eq(d.hurt[0], hurt, 1e-6, "no more hurt for more passes")
	assert_eq(d.vel, vel, "nor any other speed")
	assert_eq(_draws_since(state), 1, "nor another fall drawn")
	assert_gt(-d.vel[1].x, -d.vel[0].x, "precondition: the horseman still comes on at him")


## A runner felled by the blow goes down where he is struck and is not carried, but is hurt as the
## blow's capped change in speed hurts a man, as ManContact hurts a man it fells; the horseman rides
## on at his own speed.
func test_a_felled_runner_is_not_carried_but_is_hurt() -> void:
	var c := _scene(0.0)
	var impulse: float = CHARGE * HORSE / (1.0 + HORSE)
	var chance: float = SoldierCombat.prone_chance(impulse, 1.0, 0.0, false)
	assert_gt(chance, 0.0, "precondition: the blow can fell him")
	var probe := RandomNumberGenerator.new()
	var found: int = -1
	for s in range(1, 10001):   # a seed whose first draw fells him
		probe.seed = s
		if probe.randf() < chance:
			found = s
			break
	assert_gt(found, 0, "precondition: some seed of the first 10000 fells him")
	if found < 0:
		return
	Replay.rng.seed = found
	_speeds(c)
	assert_eq(c.fell[0], 1, "he is felled")
	assert_eq(c.down[0], 1, "and lies down")
	assert_eq(c.vel[0], Vector2.ZERO, "where he was struck: not carried")
	var hurt: float = SoldierCombat.collision_damage(Vector2(SoldierCombat.KNOCKBACK_SPEED_MAX, 0))
	assert_almost_eq(c.hurt[0], hurt, 1e-3, "hurt by the blow's capped change, felled or not")
	assert_eq(c.struck_by[0], 1, "struck by the horseman's unit")
	assert_eq(c.vel[1], Vector2(-CHARGE, 0), "the horseman keeps all his speed")


## His footing is the ground under him, as ManContact reads it: the draw that fells him on firm
## ground leaves him standing on ground of far firmer footing laid under him alone, not under the
## horseman who strikes him.
func test_the_ground_under_the_runner_holds_his_footing() -> void:
	var impulse: float = CHARGE * HORSE / (1.0 + HORSE)
	var chance: float = SoldierCombat.prone_chance(impulse, 1.0, 0.0, false)
	var probe := RandomNumberGenerator.new()
	var fells: int = -1
	for s in range(1, 10001):   # a seed whose first draw fells him on firm ground
		probe.seed = s
		if probe.randf() < chance:
			fells = s
			break
	assert_gt(fells, 0, "precondition: some seed of the first 10000 fells him")
	if fells < 0:
		return
	var gripped := GroundField.new(GroundTypes.default_ground())
	gripped.add_rect(Rect2(-R, -R, 2.0 * R, 2.0 * R), {"id": "grip", "name": "grip",
			"terrain_factor": 1.0, "water_depth": 0.0, "obstacle_spacing": 0.0, "foot_friction": 100.0})
	GroundField.active = gripped
	assert_eq(GroundField.foot_friction_at(Vector2.ZERO), 100.0,
			"precondition: the runner stands on the gripping ground")
	assert_eq(GroundField.foot_friction_at(Vector2(TOUCH, 0)), 1.0,
			"precondition: the horseman stands on firm ground")
	var c := _scene(0.0)
	Replay.rng.seed = fells
	_speeds(c)
	assert_eq(c.fell[0], 0, "on firmer footing the same blow leaves him standing")
	GroundField.active = null
	c = _scene(0.0)
	c.grip = PackedFloat32Array([100.0, 1.0])
	Replay.rng.seed = fells
	_speeds(c)
	assert_eq(c.fell[0], 0, "and so does more weight on his feet (WaterUnderfoot.grip_at)")


## A runner already running the way the blow carries him faster than the knockback cap is carried no
## faster than his own speed, and hurt only by what the blow added to it.
func test_a_runner_faster_than_the_cap_is_carried_at_his_own_speed() -> void:
	var run: float = 1.25 * SoldierCombat.KNOCKBACK_SPEED_MAX
	var c := _scene(BRACED, run)
	assert_gt(_together(run), run, "precondition: the blow would carry him faster still")
	var state: int = Replay.rng.state
	_speeds(c)
	assert_almost_eq(-c.vel[0].x, run, 1e-3, "carried at his own speed")
	assert_almost_eq(c.hurt[0], 0.0, 1e-6, "and his speed is unchanged, so he is not hurt")
	assert_eq(_draws_since(state), 0, "nor is a fall drawn, as ManContact draws none for him")
	assert_eq(c.fell[0], 0, "so he stays on his feet")


## A runner ridden on from behind is struck tick after tick, the line of the blow turning as he is
## driven. Each blow turns him, but the lot of them never carry him faster than he ran: what caps a
## blow is his whole speed, not the part of it along that blow's line.
func test_blows_from_turning_lines_never_ratchet_a_runner_faster() -> void:
	var run: float = 1.5 * SoldierCombat.KNOCKBACK_SPEED_MAX
	var v := Vector2(-run, 0)
	var fastest: float = 0.0
	for t in range(120):
		var c := _scene(BRACED, run)
		c.vel[0] = v
		c.own[0] = v
		var from := Vector2.RIGHT.rotated((1.0 if t % 2 == 0 else -1.0) * PI / 3.0)
		c.start[1] = from * TOUCH
		c.pos[1] = from * TOUCH
		c.vel[1] = -from * CHARGE
		_speeds(c)
		v = c.vel[0]
		fastest = maxf(fastest, v.length())
		if t == 0:
			assert_gt(absf(v.y), 10.0, "precondition: a blow from his flank turns him")
	assert_lte(fastest, run + 0.01, "he goes no faster than he ran")


## The horseman keeps the momentum the runner did not take: the pair's momentum along the blow is
## what it was, felled or standing. Braced, he stands; unbraced, the first draw of a seed found to
## fell him fells him, as in test_a_felled_runner_is_not_carried_but_is_hurt.
func test_the_striker_keeps_the_momentum_the_runner_did_not_take() -> void:
	var impulse: float = CHARGE * HORSE / (1.0 + HORSE)
	var chance: float = SoldierCombat.prone_chance(impulse, 1.0, 0.0, false)
	var probe := RandomNumberGenerator.new()
	var fells: int = -1
	for s in range(1, 10001):   # a seed whose first draw fells him
		probe.seed = s
		if probe.randf() < chance:
			fells = s
			break
	assert_gt(fells, 0, "precondition: some seed of the first 10000 fells him")
	if fells < 0:
		return
	for felled in [false, true]:
		var c := _scene(0.0 if felled else BRACED)
		Replay.rng.seed = fells
		var before: float = c.mass[0] * c.vel[0].x + c.mass[1] * c.vel[1].x
		_speeds(c)
		assert_eq(c.fell[0], 1 if felled else 0, "precondition: felled %s" % felled)
		var after: float = c.mass[0] * c.vel[0].x + c.mass[1] * c.vel[1].x
		assert_almost_eq(after, before, 1e-3, "momentum along the blow is kept (felled %s)" % felled)


## A runner whose legs push back against the blow takes that push out of the striker too: what his
## legs give the ground is momentum the pair no longer has. With push enough left in him to hold the
## pair under the knockback cap, the horseman goes on at the runner's speed, not faster, and the
## pair's momentum along the blow changes by just the push his legs spent.
func test_the_runners_legs_check_the_striker_too() -> void:
	var c := _scene(BRACED)
	var held: float = 0.5 * SoldierCombat.KNOCKBACK_SPEED_MAX   # under the cap
	var push: float = (_together(0.0) - held) * (1.0 + HORSE)   # what holds the pair at `held`
	var left := PackedFloat32Array([push, 0.0])
	var before: float = c.mass[0] * c.vel[0].x + c.mass[1] * c.vel[1].x
	PushBackSpeeds._contact_speeds(c, PackedInt32Array([0, 1]), PackedFloat32Array(), left, DELTA)
	assert_eq(c.fell[0], 0, "precondition: braced, he stays on his feet")
	assert_almost_eq(-c.vel[0].x, held, 1e-3, "his legs hold him to the speed they leave the pair")
	assert_almost_eq(c.vel[1].x, c.vel[0].x, 1e-3, "and the horseman goes on with him, no faster")
	var after: float = c.mass[0] * c.vel[0].x + c.mass[1] * c.vel[1].x
	assert_almost_eq(after - before, push - left[0], 1e-2, "the pair lost what his legs spent")


## Two men of equal mass running at each other at one speed, the one running from the enemy and the
## other not, stop each other dead: neither is carried. Whether the runner is struck does not hang
## on which of the two the crowd holds first.
func test_a_dead_stop_strikes_the_runner_alike_whichever_man_comes_first() -> void:
	var v: float = SoldierCombat.COLLISION_DAMAGE_MIN_SPEED
	var got: Array = []
	for runner_first in [true, false]:
		var c := SoldierPushBack.Crowd.new()
		c.add_group(TOUCH, [])
		c.add_group(TOUCH, [])
		for k in range(2):
			if (k == 0) == runner_first:   # the runner, running east from the origin
				c.add(Vector2.ZERO, Vector2.ZERO, Vector2(v, 0), 1.0, R, 0.0, 0, 0, false, false,
						false, INF, Vector2.ZERO, INF, -1, true, BRACED)
			else:   # his foe, touching him from the east and coming west
				c.add(Vector2(TOUCH, 0), Vector2(TOUCH, 0), Vector2(-v, 0), 1.0, R, 0.0, 1, 1,
						false, false)
		var left := PackedFloat32Array([0.0, 0.0])
		PushBackSpeeds._contact_speeds(c, PackedInt32Array([0, 1]), PackedFloat32Array(), left,
				DELTA)
		var m: int = 0 if runner_first else 1
		assert_eq(c.vel[m], Vector2.ZERO, "precondition: the two stop each other dead")
		got.append([c.hurt[m], c.struck_by[m], c.fell[m]])
	assert_eq(got[0], got[1], "the runner is struck alike whichever man comes first")


## A runner and a foe of his mass, touching and running at each other: the foe at 0.9, 1 and 1.1
## times the runner's speed, so that the runner drives him back, the two stop each other dead, or
## the foe drives the runner back. In all three the runner is struck, and hurt by his own change in
## speed, as ManContact hurts each man of a pair by his own; alike whichever man comes first.
func test_a_runner_meeting_a_foe_is_struck_whichever_of_them_is_carried() -> void:
	var v: float = 2.0 * SoldierCombat.COLLISION_DAMAGE_MIN_SPEED
	for k in [0.9, 1.0, 1.1]:
		var got: Array = []
		for runner_first in [true, false]:
			var c := SoldierPushBack.Crowd.new()
			c.add_group(TOUCH, [])
			c.add_group(TOUCH, [])
			for slot in range(2):
				if (slot == 0) == runner_first:   # the runner, running east from the origin
					c.add(Vector2.ZERO, Vector2.ZERO, Vector2(v, 0), 1.0, R, 0.0, 0, 0, false,
							false, false, INF, Vector2.ZERO, INF, -1, true, BRACED)
				else:   # his foe, touching him from the east and coming west
					c.add(Vector2(TOUCH, 0), Vector2(TOUCH, 0), Vector2(-k * v, 0), 1.0, R, 0.0, 1,
							1, false, false)
			var left := PackedFloat32Array([0.0, 0.0])
			PushBackSpeeds._contact_speeds(c, PackedInt32Array([0, 1]), PackedFloat32Array(), left,
					DELTA)
			var m: int = 0 if runner_first else 1
			var change: float = 0.5 * (v + k * v)   # equal masses: each meets their speed together
			var hurt: float = SoldierCombat.collision_damage(Vector2(change, 0))
			assert_gt(hurt, 0.0, "precondition: a change of %s hurts a man" % change)
			assert_almost_eq(c.hurt[m], hurt, 1e-4, "foe at %s: the runner is hurt by his change" % k)
			assert_eq(c.struck_by[m], 1, "foe at %s: struck by the foe's unit" % k)
			got.append([c.hurt[m], c.struck_by[m], c.fell[m], c.vel[m]])
		assert_eq(got[0], got[1], "foe at %s: alike whichever man comes first" % k)


## A runner caught between two foes: he runs west into a standing footman, a hard blow that halves
## his speed, and a horseman riding west on his heels then strikes him hard and carries him on, up
## to the knockback cap. The two blows push him opposite ways. As ManContact hurts a man once a tick
## by his net change in speed, the two blows' changes are summed and he is hurt once by that sum,
## which here is his net change in speed: not by each blow's change in turn. Neither foe is hurt on
## this path (the sim's own reading).
func test_a_runner_between_two_foes_is_hurt_once_by_his_net_change() -> void:
	var v: float = 1.2 * SoldierCombat.COLLISION_DAMAGE_MIN_SPEED
	assert_lt(0.5 * v, SoldierCombat.KNOCKBACK_SPEED_MAX, "precondition: the horseman can carry him")
	assert_true(SoldierCombat.is_hard_collision(CHARGE - 0.5 * v),
			"precondition: the horseman strikes the stopped runner hard")
	for runner_first in [true, false]:
		var c := SoldierPushBack.Crowd.new()
		c.add_group(TOUCH, [])
		c.add_group(TOUCH, [])
		var m: int = 0 if runner_first else 2
		for slot in range(3):
			if slot == m:   # the runner, at the origin, running west
				c.add(Vector2.ZERO, Vector2.ZERO, Vector2(-v, 0), 1.0, R, 0.0, 0, 0, false, false,
						false, INF, Vector2.ZERO, INF, -1, true, BRACED)
			elif slot == 1:   # the footman, standing west of him
				c.add(Vector2(-TOUCH, 0), Vector2(-TOUCH, 0), Vector2.ZERO, 1.0, R, 0.0, 1, 1,
						false, false)
			else:   # the horseman, east of him, riding west
				c.add(Vector2(TOUCH, 0), Vector2(TOUCH, 0), Vector2(-CHARGE, 0), HORSE, R, 0.0, 1,
						1, false, false)
		var o: int = 2 - m
		var left := PackedFloat32Array([0.0, 0.0, 0.0])
		PushBackSpeeds._contact_speeds(c, PackedInt32Array([m, 1, m, o]), PackedFloat32Array(),
				left, DELTA)
		assert_eq(c.fell[m], 0, "precondition: braced, he stays on his feet")
		assert_lt(c.vel[1].x, 0.0, "precondition: the footman was struck, and carried west")
		assert_lt(c.vel[o].x, 0.0, "precondition: the horseman struck and rides on west")
		var net: Vector2 = c.vel[m] - Vector2(-v, 0)
		assert_almost_eq(c.hurt[m], SoldierCombat.collision_damage(net), 1e-4,
				"runner first %s: hurt once, by his net change in speed" % runner_first)
		assert_eq([c.hurt[1], c.hurt[o]], [0.0, 0.0], "neither foe is hurt")


## A runner felled by the blow is not carried, and his legs take back only what he is carried: so
## the push left in them, enough to have held the pair under the knockback cap, is not spent, nor
## does it check the horseman, who rides on at all his speed. Unbraced, the first draw of a seed
## found to fell him fells him, as in test_a_felled_runner_is_not_carried_but_is_hurt.
func test_a_felled_runners_legs_do_not_check_the_striker() -> void:
	var impulse: float = CHARGE * HORSE / (1.0 + HORSE)
	var chance: float = SoldierCombat.prone_chance(impulse, 1.0, 0.0, false)
	var probe := RandomNumberGenerator.new()
	var fells: int = -1
	for s in range(1, 10001):   # a seed whose first draw fells him
		probe.seed = s
		if probe.randf() < chance:
			fells = s
			break
	assert_gt(fells, 0, "precondition: some seed of the first 10000 fells him")
	if fells < 0:
		return
	var c := _scene(0.0)
	var push: float = (_together(0.0) - 0.5 * SoldierCombat.KNOCKBACK_SPEED_MAX) * (1.0 + HORSE)
	var left := PackedFloat32Array([push, 0.0])
	Replay.rng.seed = fells
	PushBackSpeeds._contact_speeds(c, PackedInt32Array([0, 1]), PackedFloat32Array(), left, DELTA)
	assert_eq(c.fell[0], 1, "precondition: he is felled")
	assert_eq(c.vel[0], Vector2.ZERO, "he is not carried")
	assert_eq(c.vel[1], Vector2(-CHARGE, 0), "the horseman keeps all his speed")
	assert_almost_eq(left[0], push, 1e-4, "his legs spent nothing")


## The blows are laid on the units: a felled man lies prone, each man loses the health his blows
## cost him, and a man they kill is reaped from his unit.
func test_land_lays_the_blows_on_the_units() -> void:
	var a := _unit(0, 3)
	var b := _unit(1, 1)
	var c := PushBackUnits.gather([a, b] as Array[Unit])
	var hp: float = a._sim_soldier_hp[1]
	c.fell[0] = 1
	c.hurt[1] = 0.25 * hp
	c.struck_by[1] = 1
	c.hurt[2] = 2.0 * hp
	c.struck_by[2] = 1
	PushBackStruck._land([a, b] as Array[Unit], c)
	assert_almost_eq(a._sim_prone[0], SoldierCombat.PRONE_RISE_TIME, 1e-6, "the felled man lies prone")
	assert_eq(a._sim_soldier_pos.size(), 2, "the man the blow killed is reaped")
	assert_almost_eq(a._sim_soldier_hp[1], 0.75 * hp, 1e-4, "the hurt man lost what it cost him")
	assert_eq(b._sim_soldier_pos.size(), 1, "the striker's unit lost nobody")


## A man of a routed unit (team 0, one man at the origin) whose own way is `way` and whose own step
## left him moving at `run` west, met by a man of team 1 touching him from the east and coming on
## west at CHARGE; gathered (PushBackUnits.gather) and their contact speeds settled.
func _routed_pair(way: Vector2, run: float) -> SoldierPushBack.Crowd:
	var a := _unit(0, 1)
	var b := _unit(1, 1)
	a.state = Unit.State.ROUTING
	a._sim_flight_dir = PackedVector2Array([way])
	a._sim_soldier_pos[0] = Vector2.ZERO
	a._sim_body_vel.resize(1)
	a._sim_body_vel[0] = Vector2(-run, 0)
	var touch: float = a.soldier_body_radius() + b.soldier_body_radius()
	b._sim_soldier_pos[0] = Vector2(touch, 0)
	b._sim_body_vel.resize(1)
	b._sim_body_vel[0] = Vector2(-CHARGE, 0)
	var c := PushBackUnits.gather([a, b] as Array[Unit])
	_speeds(c)
	return c


## Whether a man is struck as a runner is his own doing, not his regiment's: of a routed unit, a man
## who stands (no way of flight: he stands to fight) is met as any man is, unhurt by the meeting, and
## stops short of his comrades; a man running his way is struck as a runner and hurt.
func test_a_standing_man_of_a_routed_unit_is_not_struck_as_a_runner() -> void:
	var run: float = 2.0 * SoldierCombat.STATIC_FRICTION_VELOCITY_GATE
	assert_gt(CHARGE - run, SoldierCombat.COLLISION_DAMAGE_MIN_SPEED,
			"precondition: the meeting is a hard blow either way")
	var stands := _routed_pair(Vector2.ZERO, 0.0)
	assert_eq(stands.runs[0], 0, "the man who stands does not run")
	assert_eq(stands.stops[0], 1, "so he stops short of his comrades")
	assert_eq(stands.hurt[0], 0.0, "and is not hurt as a struck runner")
	assert_eq(stands.struck_by[0], -1, "nor struck as one")
	var runs := _routed_pair(Vector2.LEFT, run)
	assert_eq(runs.runs[0], 1, "the man running his way runs")
	assert_eq(runs.stops[0], 0, "so he presses on")
	assert_gt(runs.hurt[0], 0.0, "and is hurt as a struck runner")
	assert_eq(runs.struck_by[0], 1, "struck by the other unit")


## A man with a way of flight runs while his own step moves him, whichever way it carries him (round
## a foe, say); barely moving, or with no way of flight, he does not.
func test_runs_is_his_own_step_with_his_own_way() -> void:
	var gate: float = SoldierCombat.STATIC_FRICTION_VELOCITY_GATE
	assert_true(PushBackUnits._runs(Vector2(-2.0 * gate, 0), Vector2.LEFT), "running his way")
	assert_true(PushBackUnits._runs(Vector2(0, 2.0 * gate), Vector2.LEFT), "going round")
	assert_false(PushBackUnits._runs(Vector2(-0.5 * gate, 0), Vector2.LEFT), "barely moving")
	assert_false(PushBackUnits._runs(Vector2(-2.0 * gate, 0), Vector2.ZERO), "with no way of flight")


## A braced runner (man 0) running west at FLEE, a foe (man 1) touching his back and coming on at
## him by a few units in the last place of FLEE, under ROUNDOFF * FLEE, and the foe's enemy, a
## horseman (man 2), touching the foe's back and riding west at CHARGE. The runner and his foe meet
## first, in the first pass: no hard blow, so the foe is checked to the runner's speed, and that is
## the runner's blow from him this tick. The horseman then drives the foe on at him hard, but the
## runner has had his blow from this foe this tick: the foe's new speed is what the runner meets
## next tick, when the hard blow lands and hurts him. A foe not closing on him at all meets him
## not at all in the first pass, so the horseman's drive is the first blow he takes from him, and
## lands the same tick. Whether a meeting at a crawl should spend the runner's blow for the tick is
## an open question on the tracker, filed as the crawl meeting that holds off a hard blow a tick.
func test_a_runner_met_at_a_crawl_takes_a_drive_behind_his_foe_the_next_tick() -> void:
	const CLOSE := 8e-6
	assert_lt(CLOSE, SoldierPushBack.ROUNDOFF * FLEE, "precondition: within a roundoff of FLEE")
	var c := _drive_scene(CLOSE)
	assert_gt(-c.vel[1].x, -c.vel[0].x, "precondition: the foe comes on at him, as stored")
	_drive_speeds(c)
	assert_eq(c.hurt[0], 0.0, "met at a crawl first, he is not hurt this tick")
	assert_almost_eq(-c.vel[0].x, FLEE, 1e-4, "and runs on at his speed")
	assert_gt(-c.vel[1].x - FLEE, SoldierCombat.COLLISION_DAMAGE_MIN_SPEED,
			"precondition: the horseman drove the foe on at him hard")
	_drive_speeds(c)
	assert_gt(c.hurt[0], 0.0, "the next tick the foe's hard blow lands and hurts him")
	var still := _drive_scene(0.0)
	_drive_speeds(still)
	assert_gt(still.hurt[0], 0.0, "a foe not closing at all strikes him hard the same tick")


## The runner, his foe closing by `close` and the horseman behind the foe, of the test above.
func _drive_scene(close: float) -> SoldierPushBack.Crowd:
	var c := SoldierPushBack.Crowd.new()
	for _g in range(3):
		c.add_group(TOUCH, [])
	c.add(Vector2.ZERO, Vector2.ZERO, Vector2(-FLEE, 0), 1.0, R, 0.0, 0, 0, false, false, false,
			INF, Vector2.ZERO, INF, -1, true, BRACED)
	var foe := Vector2(TOUCH, 0)
	c.add(foe, foe, Vector2(-FLEE - close, 0), 1.0, R, 0.0, 1, 1, false, false)
	var horse := Vector2(2.0 * TOUCH, 0)
	c.add(horse, horse, Vector2(-CHARGE, 0), HORSE, R, 0.0, 0, 2, false, false)
	return c


## One tick's contact speeds of the runner and his foe, then the foe and the horseman.
func _drive_speeds(c: SoldierPushBack.Crowd) -> void:
	var left := PackedFloat32Array()
	left.resize(c.pos.size())
	PushBackSpeeds._contact_speeds(c, PackedInt32Array([0, 1, 1, 2]), PackedFloat32Array(), left,
			DELTA)


func _unit(team: int, count: int) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = count
	u.team = team
	add_child_autofree(u)
	u.uid = team + 1
	u.position = Vector2(500, 500 + 200 * team)
	u.seed_sim_soldiers()
	return u
