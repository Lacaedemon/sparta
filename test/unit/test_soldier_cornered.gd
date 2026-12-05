extends GutTest
## SoldierCornered and SoldierBreakOut: a routed man with no way to run cuts his way out where the
## foes stand thinnest (CUT) or stands and fights (STAND), and runs freely again once a way opens.
## Bare units outside a battle, with bodies placed by hand.

const TICK := 1.0 / 60.0
const AT := Vector2(500, 500)


func after_each() -> void:
	SoldierFlight.perceive_threats = true


func _unit(team: int, count: int) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = count
	u.team = team
	add_child_autofree(u)
	u.position = AT
	u.facing = Vector2.UP
	u.seed_sim_soldiers()
	return u


## A lone router at AT, and an enemy of `offsets.size()` men standing at AT + each offset.
func _router_and_foes(offsets: Array[Vector2]) -> Array:
	var r := _unit(0, 1)
	r._sim_soldier_pos[0] = AT
	var f := _unit(1, offsets.size())
	for k in range(offsets.size()):
		f._sim_soldier_pos[k] = AT + offsets[k]
	f.position = AT
	return [r, f]


func _seen(r: Unit, f: Unit, k: int) -> Dictionary:
	return {"threat": Vector2.ZERO, "nearest_unit": f, "nearest_index": k,
			"nearest_distance": AT.distance_to(f._sim_soldier_pos[k])}


func test_a_man_with_foes_ahead_and_to_each_side_within_reach_is_cornered() -> void:
	var d: float = 20.0
	var pair: Array = _router_and_foes([Vector2(0, -d), Vector2(-d, 0), Vector2(d, 0)])
	var r: Unit = pair[0]
	var f: Unit = pair[1]
	assert_lt(d, r.soldier_reach(), "setup: every foe is within his reach")
	var none: Array[Rect2] = []
	assert_true(SoldierCornered.is_cornered(r, 0, Vector2.UP, _seen(r, f, 0), none),
			"ahead, left and right are shut")
	f._sim_soldier_pos[2] = AT + Vector2(r.soldier_reach() * 3.0, 0)   # the right opens
	assert_false(SoldierCornered.is_cornered(r, 0, Vector2.UP, _seen(r, f, 0), none),
			"a way to one side is a way to run")


func test_ground_shuts_a_way_as_a_foe_does() -> void:
	var pair: Array = _router_and_foes([Vector2(-20, 0)])
	var r: Unit = pair[0]
	var f: Unit = pair[1]
	var reach: float = r.soldier_reach()
	var walls: Array[Rect2] = [Rect2(AT + Vector2(-50, -reach - 5), Vector2(100, 10)),
			Rect2(AT + Vector2(reach - 5, -50), Vector2(10, 100))]
	var seen: Dictionary = _seen(r, f, 0)
	assert_true(SoldierCornered.is_cornered(r, 0, Vector2.UP, seen, walls),
			"rock ahead and to his right, a foe to his left")
	var ahead_only: Array[Rect2] = [walls[0]]
	assert_false(SoldierCornered.is_cornered(r, 0, Vector2.UP, seen, ahead_only),
			"with the right open he can still run")


func test_a_man_with_nothing_within_reach_is_not_cornered() -> void:
	var pair: Array = _router_and_foes([Vector2(0, -200)])
	var none: Array[Rect2] = []
	assert_false(SoldierCornered.is_cornered(pair[0], 0, Vector2.UP, _seen(pair[0], pair[1], 0),
			none),
			"a foe beyond his reach does not corner him")


func test_cornered_men_strike_the_foes_within_reach() -> void:
	var pair: Array = _router_and_foes([Vector2(0, -20), Vector2(-20, 0), Vector2(20, 0)])
	var r: Unit = pair[0]
	var f: Unit = pair[1]
	r._rout()
	r.cornered = SoldierBreakOut.Mode.STAND
	r._sim_flight_dir = PackedVector2Array([Vector2.UP])
	assert_false(SoldierBreakOut.fight(r),
			"standing his ground, a man still running does not fight")
	r._sim_flight_dir[0] = Vector2.ZERO
	var before: float = 0.0
	for hp in f._sim_soldier_hp:
		before += hp
	var struck: bool = false
	for _k in range(40):
		struck = SoldierBreakOut.fight(r) or struck
	var after: float = 0.0
	for hp in f._sim_soldier_hp:
		after += hp
	assert_true(struck, "a cornered man stands and fights")
	assert_lt(after, before, "and his blows land on the foes around him")


func test_a_cornered_man_stands_faces_his_foe_and_runs_again_once_a_way_opens() -> void:
	# Foes all round him, whichever way he would choose to run.
	var ring: Array[Vector2] = []
	for k in range(8):
		ring.append(Vector2.UP.rotated(k * PI / 4.0) * (20.0 if k == 0 else 22.0))
	var pair: Array = _router_and_foes(ring)
	var r: Unit = pair[0]
	var f: Unit = pair[1]
	r._rout()
	r.cornered = SoldierBreakOut.Mode.STAND
	var frame: int = Engine.get_physics_frames()
	SoldierFlight.prepare(frame, [r, f], [], null)
	var period: int = r.rout_reaction_ticks()
	r._sim_flight_dir = PackedVector2Array([Vector2.UP])
	# Step until his own look-round tick comes up (the step reads the engine's frame counter).
	SoldierLookRound.look(r, 0, frame, [] as Array[Rect2])
	assert_eq(r._sim_flight_dir[0], Vector2.ZERO, "hemmed in, he stands to fight")
	assert_gt(r.soldier_facing(0).dot((f._sim_soldier_pos[0] - AT).normalized()), 0.99,
			"facing the foe nearest him")
	SoldierFlightStep.step(r, 1, {}, TICK)
	assert_almost_eq(r._sim_body_vel[0].length(), 0.0, 0.001, "and does not run")
	for k in range(1, 8):   # all but the nearest foe draw off
		f._sim_soldier_pos[k] = AT + Vector2.UP.rotated(k * PI / 4.0) * 400.0
	SoldierLookRound.look(r, 0, frame, [] as Array[Rect2])
	assert_ne(r._sim_flight_dir[0], Vector2.ZERO, "when he next looks round he runs again")
	assert_gt(period, 0, "sanity: he looks round every %d ticks" % period)


func test_a_cornered_man_cuts_his_way_out_where_the_foes_stand_thinnest() -> void:
	# Foes all round him, two deep but for one thin stretch to his south-east.
	var ring: Array[Vector2] = []
	for k in range(8):
		ring.append(Vector2.UP.rotated(k * PI / 4.0) * 20.0)
		if k != 3:
			ring.append(Vector2.UP.rotated(k * PI / 4.0) * 30.0)
	var pair: Array = _router_and_foes(ring)
	var r: Unit = pair[0]
	r._rout()
	assert_eq(r.cornered, SoldierBreakOut.Mode.STAND, "standing is the default")
	r.cornered = SoldierBreakOut.Mode.CUT
	var frame: int = Engine.get_physics_frames()
	SoldierFlight.prepare(frame, [r, pair[1]], [], null)
	r._sim_flight_dir = PackedVector2Array([Vector2.UP])
	SoldierLookRound.look(r, 0, frame, [] as Array[Rect2])
	var way: Vector2 = r._sim_flight_dir[0]
	assert_ne(way, Vector2.ZERO, "hemmed in, he does not stand")
	assert_eq(r._sim_is_cornered[0], 1, "and his look round records him cornered")
	assert_gt(way.dot(Vector2.UP.rotated(3.0 * PI / 4.0)), 0.9, "he makes for the thinnest stretch")
	var lone := _unit(0, 1)
	lone._sim_soldier_pos[0] = AT + Vector2(5000, 5000)
	var none: Array[Rect2] = []
	var even := SoldierBreakOut.way_out(lone, 0, Vector2.LEFT, none)
	assert_gt(even.dot(Vector2.LEFT), 0.99, "with no foe about, the way he wants")
	# Rock across the way he wants shuts it, as it shuts a way for SoldierCornered.
	var at: Vector2 = lone._sim_soldier_pos[0]
	var rock: Array[Rect2] = [Rect2(at + Vector2.LEFT * lone.soldier_reach() - Vector2(15, 15),
			Vector2(30, 30))]
	var round_rock := SoldierBreakOut.way_out(lone, 0, Vector2.LEFT, rock)
	assert_lt(round_rock.dot(Vector2.LEFT), 0.9, "he does not make for a way the rock shuts")
	var walled: Array[Rect2] = [Rect2(at - Vector2(100, 100), Vector2(200, 200))]
	assert_eq(SoldierBreakOut.way_out(lone, 0, Vector2.LEFT, walled), Vector2.ZERO,
		"with rock every way he has no way out, and stands")


func test_a_man_cutting_out_strikes_only_the_foe_in_his_way() -> void:
	var pair: Array = _router_and_foes([Vector2(0, 20)])   # one foe, behind him
	var r: Unit = pair[0]
	r._rout()
	r.cornered = SoldierBreakOut.Mode.CUT
	r._sim_flight_dir = PackedVector2Array([Vector2.UP])
	r._sim_is_cornered = PackedByteArray([1])   # forcing his way out
	assert_false(SoldierBreakOut.has_foe_to_strike(r, 0, Vector2.UP, []),
			"a foe behind is not in his way")
	assert_false(SoldierBreakOut.fight(r), "so he does not stop to strike him")
	assert_true(SoldierBreakOut.has_foe_to_strike(r, 0, Vector2.DOWN, []), "running at him, he is")
	r._sim_flight_dir[0] = Vector2.DOWN
	assert_true(SoldierBreakOut.fight(r), "and he strikes the foe in his way")
	r.cornered = SoldierBreakOut.Mode.STAND
	assert_false(SoldierBreakOut.fight(r),
			"standing his ground instead, a running man strikes nobody")


func test_under_cut_a_man_who_is_not_cornered_runs_past_a_foe_in_his_way() -> void:
	var pair: Array = _router_and_foes([Vector2(0, 20)])   # one foe, within reach on his way
	var r: Unit = pair[0]
	r._rout()
	r.cornered = SoldierBreakOut.Mode.CUT
	r._sim_flight_dir = PackedVector2Array([Vector2.DOWN])
	r._sim_is_cornered = PackedByteArray([0])   # his way is open: he only runs
	var none: Array[Rect2] = []
	assert_true(SoldierBreakOut.has_foe_to_strike(r, 0, Vector2.DOWN, none), "setup: foe in his way")
	assert_false(SoldierBreakOut.fights(r, 0, Vector2.DOWN, none), "not cornered, he does not fight")
	assert_false(SoldierBreakOut.fight(r), "so he strikes nobody")
	r._sim_is_cornered[0] = 1   # cornered, forcing his way out past the same foe
	assert_true(SoldierBreakOut.fights(r, 0, Vector2.DOWN, none), "cornered, he fights his way out")


func test_a_dead_man_s_chosen_way_goes_with_him() -> void:
	var r := _unit(0, 3)
	r._rout()
	r._sim_flight_dir = PackedVector2Array([Vector2.UP, Vector2.ZERO, Vector2.LEFT])
	r._sim_is_cornered = PackedByteArray([0, 1, 1])
	r._sim_soldier_hp[1] = 0.0
	SoldierMelee.reap(r, null)
	assert_eq(r._sim_flight_dir, PackedVector2Array([Vector2.UP, Vector2.LEFT]),
			"each survivor keeps his own way")
	assert_eq(r._sim_is_cornered, PackedByteArray([0, 1]), "and whether he was cornered")


func test_a_newly_broken_man_runs_for_his_refuge_until_he_looks_round() -> void:
	var r := _unit(0, 6)
	r._rout()
	SoldierFlight.perceive_threats = false
	SoldierFlightStep.step(r, 6, {}, TICK)
	for i in range(6):
		assert_eq(r._sim_flight_dir[i], Vector2.UP, "man %d heads for his rear edge" % i)


func test_a_foe_that_gains_a_body_in_the_frame_is_measured_again() -> void:
	var pair: Array = _router_and_foes([Vector2(0, -20)])
	var r: Unit = pair[0]
	var f: Unit = pair[1]
	var far := AT + Vector2(0, 600)
	assert_false(SoldierCornered.foes_near(r, far, 10.0).has(f),
			"setup: nothing of the foe is near")
	f._sim_soldier_pos.append(far)   # a newcomer standing there, in the same frame
	assert_true(SoldierCornered.foes_near(r, far, 10.0).has(f), "his new body is counted")


func test_a_foe_body_carried_farther_than_a_walk_in_the_frame_is_still_found() -> void:
	var pair: Array = _router_and_foes([Vector2.ZERO])
	var r: Unit = pair[0]
	var f: Unit = pair[1]
	assert_true(SoldierCornered.foes_near(r, AT, 1.0).has(f), "setup: read with its body at home")
	# A routed foe's man runs at up to his flee cap, past the march ceiling, and a wedge charges
	# at more than its march pace: carry the body well past one tick at the march ceiling.
	var march_tick: float = f.move_speed * f.superphysical_speed_frac \
			/ float(Engine.physics_ticks_per_second)
	var far: Vector2 = AT + Vector2(3.0 * march_tick + 5.0, 0)
	f._sim_soldier_pos[0] = far
	assert_true(SoldierCornered.foes_near(r, far, 1.0).has(f),
			"in the same frame, the foe is found where his body now stands")


func test_mid_step_the_enemy_proximity_grid_files_the_men_where_they_stood() -> void:
	var pair: Array = _router_and_foes([Vector2(0, -20)])
	var r: Unit = pair[0]
	var f: Unit = pair[1]
	BodyStep.begin([r, f])
	f._sim_soldier_pos[0] += Vector2(1000, 0)   # the foe stepped first this tick
	SoldierEnemyProximity.rebuild([r, f], -424242)   # first built mid-step, by a square's pick
	var near: bool = SoldierEnemyProximity.has_enemy_within(AT, r.team, r.soldier_body_radius(),
			r.soldier_reach())
	BodyStep.end()
	assert_true(near, "the grid holds the foe where he stood when the step began, beside the man")


func test_a_foe_whose_position_jumps_mid_step_is_still_found_by_a_later_reader() -> void:
	var pair: Array = _router_and_foes([Vector2.ZERO])
	var r: Unit = pair[0]
	var f: Unit = pair[1]
	BodyStep.hold()
	BodyStep.begin([r, f])
	assert_true(SoldierCornered.foes_near(r, AT, 1.0).has(f), "setup: read with the step begun")
	f.position = AT + Vector2(200, 0)   # his explicatio drill ends in his own step: the grid jumps
	var found: bool = SoldierCornered.foes_near(r, AT, 1.0).has(f)
	BodyStep.end()
	assert_true(found, "a man stepping after him still finds his body in reach")


func test_while_the_bodies_step_a_man_reads_the_foe_where_he_stood_when_the_step_began() -> void:
	var d: float = 20.0
	var pair: Array = _router_and_foes([Vector2(0, -d), Vector2(-d, 0), Vector2(d, 0)])
	var r: Unit = pair[0]
	var f: Unit = pair[1]
	var none: Array[Rect2] = []
	var seen: Dictionary = _seen(r, f, 0)   # what he perceived when the step began
	BodyStep.begin([r, f])
	for k in range(3):
		f._sim_soldier_pos[k] += Vector2(1000, 0)   # the foe's unit stepped first this tick
	assert_true(SoldierCornered.is_cornered(r, 0, Vector2.UP, seen, none),
			"he reads the foes where they stood when the step began, whichever unit stepped first")
	BodyStep.end()
	assert_false(SoldierCornered.is_cornered(r, 0, Vector2.UP, seen, none),
			"once the step is done he reads them where they stand")


func test_a_thin_wall_inside_his_reach_shuts_the_way_and_hides_the_foe_beyond() -> void:
	var d: float = 20.0
	var pair: Array = _router_and_foes([Vector2(-d, 0), Vector2(d, 0)])
	var r: Unit = pair[0]
	var f: Unit = pair[1]
	var reach: float = r.soldier_reach()
	# A wall 20 wu thick, 5 wu ahead of him: his reach ends past its far side.
	var wall: Array[Rect2] = [Rect2(AT + Vector2(-100, -25), Vector2(200, 20))]
	assert_gt(reach, 25.0, "setup: his reach runs past the wall's far face")
	assert_true(SoldierCornered.is_cornered(r, 0, Vector2.UP, _seen(r, f, 0), wall),
			"the wall across his way shuts it, though his reach ends beyond it")
	f._sim_soldier_pos[0] = AT + Vector2(0, -30)   # a foe on the wall's far side, within reach
	f._sim_soldier_pos[1] = AT + Vector2(0, -35)
	assert_false(SoldierBreakOut.has_foe_to_strike(r, 0, Vector2.ZERO, wall),
			"a foe beyond the wall is no foe to strike")


func test_a_man_cutting_out_strikes_the_foe_ahead_not_the_nearer_one_behind() -> void:
	var pair: Array = _router_and_foes([Vector2(0, -25), Vector2(0, 10)])
	var r: Unit = pair[0]
	var f: Unit = pair[1]
	r._rout()
	r.cornered = SoldierBreakOut.Mode.CUT
	r._sim_flight_dir = PackedVector2Array([Vector2.UP])
	r._sim_is_cornered = PackedByteArray([1])   # forcing his way out
	var behind_hp: float = f._sim_soldier_hp[1]
	var ahead_hp: float = f._sim_soldier_hp[0]
	for _k in range(80):
		SoldierBreakOut.fight(r)
	var behind_left := false
	var ahead_hurt := true
	for k in range(f._sim_soldier_pos.size()):
		if f._sim_soldier_pos[k] == AT + Vector2(0, 10):
			behind_left = f._sim_soldier_hp[k] == behind_hp
		if f._sim_soldier_pos[k] == AT + Vector2(0, -25):
			ahead_hurt = f._sim_soldier_hp[k] < ahead_hp
	assert_true(behind_left, "the nearer foe behind him is not struck")
	assert_true(ahead_hurt, "the foe in his way is (wounded or cut down)")


func test_a_cornered_man_with_no_foe_in_reach_strikes_no_blow() -> void:
	var pair: Array = _router_and_foes([Vector2(0, -300)])
	var r: Unit = pair[0]
	r._rout()
	r._sim_flight_dir = PackedVector2Array([Vector2.ZERO])   # he stands
	assert_false(SoldierBreakOut.fight(r), "no foe in reach: no blow, so no cooldown is armed")
