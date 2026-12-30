extends GutTest
## SoldierFlightOwn: each routed man makes up his own mind how he runs and where to, when his unit
## leaves it to him; a unit with a fixed reading draws nothing.

const HERD: int = SoldierFlight.Follow.HERD
const COLUMN: int = SoldierFlight.Follow.COLUMN
const ALONE: int = SoldierFlight.Follow.ALONE
const EDGE: int = SoldierFlight.Refuge.EDGE
const LINES: int = SoldierFlight.Refuge.LINES


func before_each() -> void:
	# Several tests can run in one frame, and the men's sight is prepared once a frame: without
	# this a test would look over the last one's units, which are gone.
	SoldierFlight._frame = -1


func _unit(at: Vector2, count: int) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = count
	u.team = 0
	add_child_autofree(u)
	u.position = at
	u.facing = Vector2.UP
	u.frontage_override = 6
	u.seed_sim_soldiers()
	return u


func _leave_it_to_the_men(u: Unit) -> void:
	u.rout_follow = SoldierFlight.Follow.EACH
	u.rout_refuge = SoldierFlight.Refuge.EACH


func _mind(follow: int, refuge: int) -> int:
	return refuge * SoldierFlightOwn.REFUGE_STEP + follow


func test_a_roll_falls_on_each_reading_by_its_share() -> void:
	var shares := PackedFloat64Array([1.0, 2.0, 1.0])
	assert_eq(SoldierFlightOwn.pick(SoldierFlightOwn.FOLLOWS, shares, 0.0), HERD, "the first quarter")
	assert_eq(SoldierFlightOwn.pick(SoldierFlightOwn.FOLLOWS, shares, 0.24), HERD, "to its end")
	assert_eq(SoldierFlightOwn.pick(SoldierFlightOwn.FOLLOWS, shares, 0.26), COLUMN, "then half")
	assert_eq(SoldierFlightOwn.pick(SoldierFlightOwn.FOLLOWS, shares, 0.74), COLUMN, "to its end")
	assert_eq(SoldierFlightOwn.pick(SoldierFlightOwn.FOLLOWS, shares, 0.76), ALONE, "then the last")
	assert_eq(SoldierFlightOwn.pick(SoldierFlightOwn.FOLLOWS, shares, 1.0), ALONE, "to the top")


func test_a_reading_with_no_share_is_never_drawn() -> void:
	var only_column := PackedFloat64Array([0.0, 1.0, 0.0])
	for roll: float in [0.0, 0.5, 1.0]:
		assert_eq(SoldierFlightOwn.pick(SoldierFlightOwn.FOLLOWS, only_column, roll), COLUMN, "at %s" % roll)
	assert_eq(SoldierFlightOwn.pick(SoldierFlightOwn.FOLLOWS, PackedFloat64Array(), 0.5), HERD,
			"no shares at all leave the first")


func test_a_unit_leaves_its_flight_to_its_men_unless_told_otherwise() -> void:
	assert_true(SoldierFlightOwn.each_draws(_unit(Vector2(500, 500), 3)), "as it comes")


func test_a_unit_with_fixed_readings_draws_nothing() -> void:
	var u := _unit(Vector2(500, 500), 12)
	u.rout_follow = HERD
	u.rout_refuge = EDGE
	var before: int = Replay.rng.state
	SoldierFlightOwn.make_up_minds(u, 12)
	assert_eq(Replay.rng.state, before, "the battle's stream is untouched")
	assert_eq(u._sim_flight_own.size(), 0, "and no man holds a mind of his own")
	assert_eq(SoldierFlightOwn.follow(u, 3), HERD, "he runs as his unit does")
	assert_eq(SoldierFlightOwn.refuge(u, 3), EDGE, "and where it does")


func test_the_men_of_one_unit_differ_and_the_same_seed_gives_the_same_men() -> void:
	var u := _unit(Vector2(500, 500), 60)
	_leave_it_to_the_men(u)
	Replay.rng.seed = 41
	SoldierFlightOwn.make_up_minds(u, 60)
	var follows := {}
	var refuges := {}
	for i in range(60):
		follows[SoldierFlightOwn.follow(u, i)] = true
		refuges[SoldierFlightOwn.refuge(u, i)] = true
	assert_eq(follows.size(), 3, "some of each way with the crowd")
	assert_eq(refuges.size(), 2, "and some for each refuge")
	var minds: PackedByteArray = u._sim_flight_own.duplicate()
	SoldierFlightOwn.make_up_minds(u, 60)
	assert_eq(u._sim_flight_own, minds, "a man makes up his mind once")
	u._sim_flight_own = PackedByteArray()
	Replay.rng.seed = 41
	SoldierFlightOwn.make_up_minds(u, 60)
	assert_eq(u._sim_flight_own, minds, "the same battle gives the same men the same minds")


func test_a_fixed_reading_holds_for_every_man_beside_the_one_left_to_him() -> void:
	var u := _unit(Vector2(500, 500), 2)
	u.rout_follow = COLUMN
	u.rout_refuge = SoldierFlight.Refuge.EACH
	u._sim_flight_own = PackedByteArray([_mind(ALONE, LINES), _mind(HERD, EDGE)])
	assert_eq(SoldierFlightOwn.follow(u, 0), COLUMN, "the unit fixes how he follows")
	assert_eq(SoldierFlightOwn.refuge(u, 0), LINES, "he picks where to")
	assert_eq(SoldierFlightOwn.refuge(u, 1), EDGE, "and so does the next man")
	assert_eq(SoldierFlightOwn.refuge(u, -1), EDGE, "no one man: the camp")


func test_two_men_in_the_same_place_run_their_own_ways() -> void:
	var u := _unit(Vector2(500, 500), 3)
	_leave_it_to_the_men(u)
	u._sim_flight_own = PackedByteArray([_mind(ALONE, EDGE), _mind(HERD, LINES), _mind(HERD, EDGE)])
	u._sim_soldier_pos = PackedVector2Array([Vector2(500, 500), Vector2(500, 500), Vector2(500, 400)])
	u._sim_body_vel[2] = Vector2(80, 0)   # a comrade ahead of both, running east
	var ahead := PackedInt32Array([2])
	assert_eq(SoldierComrades.line(u, 0, Vector2.UP, ahead, 50.0), Vector2.UP,
			"the man on his own takes no line from him")
	assert_gt(SoldierComrades.line(u, 1, Vector2.UP, ahead, 50.0).x, 0.1,
			"the man with the crowd goes some of his way")
	_unit(Vector2(800, 200), 6)   # friends, north-east
	assert_eq(SoldierFlight.way_of(u, 0), Vector2.UP, "the first makes for his camp")
	assert_gt(SoldierFlight.way_of(u, 1).x, 0.5, "the second for his friends")


func test_a_broken_unit_s_men_make_up_their_minds_as_they_run_and_drop_them_when_it_rallies() -> void:
	var u := _unit(Vector2(500, 500), 12)
	_leave_it_to_the_men(u)
	u._rout()
	SoldierFlightStep.step(u, 12, {}, 1.0 / 60.0)
	assert_eq(u._sim_flight_own.size(), 12, "one mind for each man")
	u._sim_flight_own = PackedByteArray([0, 1, 2, 8, 9, 10, 0, 1, 2, 8, 9, 10])
	u._sim_soldier_hp[1] = 0.0
	SoldierMelee.reap(u, null)
	assert_eq(u._sim_flight_own, PackedByteArray([0, 2, 8, 9, 10, 0, 1, 2, 8, 9, 10]),
			"a dead man's goes with him")
	u._rally()
	assert_eq(u._sim_flight_own.size(), 0, "a rallied man no longer runs")


func test_a_staged_unit_takes_its_flight_readings_from_the_script() -> void:
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.drill_mode = true
	battle.scenario = [{"team": 0, "type": "Infantry", "x": 500, "y": 300, "count": 12,
			"rout_follow": SoldierFlight.Follow.EACH, "rout_refuge": LINES}]
	add_child_autofree(battle)
	var u: Unit = get_tree().get_nodes_in_group("units")[0]
	assert_eq(u.rout_follow, SoldierFlight.Follow.EACH, "how its men follow")
	assert_eq(u.rout_refuge, LINES, "and where they make for")
