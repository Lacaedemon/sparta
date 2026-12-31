extends GutTest
## RunnerAhead: the leader of a unit after a rout goes after one runner he sees, not the middle of them all.
## Foot follow him at a pace at which they keep their ranks, and a troop of horse at the canter.

const AT := Vector2(600, 700)
## Rock dead ahead of the block, and a runner on either side of it.
const ROCK := Rect2(520, 440, 160, 120)
const LEFT := Vector2(440, 500)
const RIGHT := Vector2(780, 500)


func _unit(team: int, count: int, at: Vector2) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = count
	u.team = team
	u.uid = team
	u.facing = Vector2.UP if team == 0 else Vector2.DOWN
	add_child_autofree(u)
	u.position = at
	u.seed_sim_soldiers()
	return u


## Twelve men sent after two routed ones, who stand at `runners`; the rock is `rock`.
func _after(runners: Array, rock: Array = []) -> Array:
	var block := _unit(0, 12, AT)
	var rout := _unit(1, runners.size(), (runners[0] + runners[-1]) * 0.5)
	rout._rout()
	_stand(rout, runners)
	block.target_enemy = rout
	_look(block, rout, rock)
	return [block, rout]


func _stand(rout: Unit, runners: Array) -> void:
	rout._sim_soldier_pos = PackedVector2Array(runners)


## The leader looks, on a tick that is his.
func _look(block: Unit, rout: Unit, rock: Array = []) -> void:
	RunnerAhead.mark(block, rout)
	SoldierFlight.tick = block.rout_reaction_ticks()
	RouterSight.perception().prepare(Engine.get_physics_frames(), [block, rout],
			rock.map(func(r: Rect2) -> Dictionary: return {"rect": r, "kind": "block", "type": "hill"}),
			null)
	RunnerAhead.look([block, rout])


func test_he_goes_after_the_nearest_runner_and_not_the_middle_of_them() -> void:
	var pair: Array = _after([LEFT, RIGHT], [ROCK])
	assert_true(ROCK.has_point(pair[1].position), "setup: the middle of the rout lies in the rock")
	assert_eq(RunnerAhead.mark(pair[0], pair[1]), LEFT, "he goes after the nearer man")


func test_he_keeps_after_his_man_when_another_comes_nearer() -> void:
	var pair: Array = _after([LEFT, RIGHT], [ROCK])
	var on := LEFT + Vector2(-5, -10)
	_stand(pair[1], [RIGHT + Vector2(-20, 90), on])   # a man has gone, and the men behind him moved up one
	_look(pair[0], pair[1], [ROCK])
	assert_eq(RunnerAhead.mark(pair[0], pair[1]), on, "he follows the man he picked")


func test_he_goes_on_to_where_his_man_went_out_of_sight() -> void:
	var pair: Array = _after([LEFT, RIGHT], [ROCK])
	var corner := Vector2(530, 430)   # behind the rock
	pair[0]._runner_at = corner
	_stand(pair[1], [corner + Vector2(60, -40), RIGHT])
	_look(pair[0], pair[1], [ROCK])
	assert_eq(RunnerAhead.mark(pair[0], pair[1]), corner, "he makes for where he saw him last")
	_look(pair[0], pair[1])   # now nothing hides that place, and nobody is there
	assert_eq(RunnerAhead.mark(pair[0], pair[1]), RIGHT, "so he takes up the nearest man he sees")


func test_he_goes_after_men_he_cannot_see_the_way_the_nearest_ran() -> void:
	var hidden := Vector2(600, 420)
	var pair: Array = _after([hidden, hidden + Vector2(0, -60)], [ROCK])
	assert_eq(RunnerAhead.mark(pair[0], pair[1]), hidden)


func test_foot_go_after_a_rout_in_their_ranks() -> void:
	var pair: Array = _after([LEFT, RIGHT])
	var block: Unit = pair[0]
	assert_eq(RunnerAhead.pace(block, pair[1], block.move_speed), block.jog_speed, "in ranks they jog")
	block.foot_chase_pace = 20.0
	assert_eq(RunnerAhead.pace(block, pair[1], block.move_speed), 20.0, "or as fast as they are told")
	pair[1].state = Unit.State.IDLE
	assert_eq(RunnerAhead.mark(block, pair[1]), pair[1].position, "a foe who stands is met as a block")
	assert_eq(RunnerAhead.pace(block, pair[1], block.move_speed), block.move_speed, "and charged at a run")


## The pace (wu/s) at which `u` goes for `at`, a place too far off to charge at.
func _pace(u: Unit, at: Vector2, foe: Unit, orderly: bool = false) -> float:
	return u._order_pace(u.position, at, orderly, foe)


func test_a_troop_canters_behind_its_leader_to_where_he_saw_his_man() -> void:
	var pair: Array = _after([LEFT, RIGHT], [ROCK])
	var troop: Unit = pair[0]
	troop.is_cavalry = true
	troop.canter_speed = 120.0   # tuned in wu
	troop.charge_distance = 10.0   # tuned in wu
	var corner := Vector2(530, 430)   # behind the rock
	troop._runner_at = corner
	_stand(pair[1], [corner + Vector2(60, -40), corner + Vector2(80, -60)])   # out of sight, both of them
	_look(troop, pair[1], [ROCK])
	assert_eq(RunnerAhead.mark(troop, pair[1]), corner, "he makes for where he saw him last")
	assert_eq(_pace(troop, corner, pair[1]), 120.0, "and his men canter after him")
	assert_eq(RunnerAhead.pace(troop, pair[1], 120.0), 120.0, "no foot soldier's jog holds them back")
	assert_eq(_pace(troop, corner, pair[1], true), troop.walk_speed, "an orderly march is walked")
	troop.canter_speed = 0.0
	assert_eq(_pace(troop, corner, pair[1]), troop.walk_speed, "so does a troop with no canter")


func test_a_troop_walks_when_its_leader_does_not_ride_on() -> void:
	var pair: Array = _after([LEFT, RIGHT])
	var troop: Unit = pair[0]
	troop.is_cavalry = true
	troop.canter_speed = 120.0   # tuned in wu
	troop.charge_distance = 10.0   # tuned in wu
	troop.leader_rides_on = false
	assert_false(RunnerAhead.rides_on(troop, pair[1]))
	assert_eq(RunnerAhead.mark(troop, pair[1]), pair[1].position, "it goes for the middle of them")
	assert_eq(_pace(troop, LEFT, pair[1]), troop.walk_speed)
	troop.leader_rides_on = true
	assert_false(RunnerAhead.rides_on(troop, null), "nobody to go after")
	troop.order_mode = Unit.ORDER_CHASE
	assert_eq(RunnerAhead.mark(troop, pair[1]), pair[1].position, "a stance to pursue in has its own way")
	assert_false(RunnerAhead.rides_on(troop, pair[1]))
	troop.order_mode = 0   # no stance
	pair[1].state = Unit.State.IDLE
	assert_eq(_pace(troop, LEFT, pair[1]), troop.walk_speed, "a foe who stands is walked up to")


func test_a_troop_too_far_off_to_have_men_canters_after_the_rout_itself() -> void:
	var pair: Array = _after([LEFT, RIGHT])
	for bare: int in 2:
		var troop := _unit(0, 12, AT)
		troop.is_cavalry = true
		troop.canter_speed = 120.0   # tuned in wu
		if bare == 0:
			troop._sim_soldier_pos = PackedVector2Array()
		else:
			_stand(pair[1], [])
		_look(troop, pair[1])
		assert_eq(RunnerAhead.mark(troop, pair[1]), pair[1].position)
		assert_true(RunnerAhead.rides_on(troop, pair[1]))


## A troop whose side sees only what is in its field `sees`.
class Fogged extends Unit:
	var sees: bool = false

	func _enemy_is_perceived(_foe: Unit) -> bool:
		return sees


func test_a_troop_that_has_not_seen_them_break_goes_after_nobody() -> void:
	var pair: Array = _after([LEFT, RIGHT])
	var troop := Fogged.new()
	troop.max_soldiers = 12
	troop.is_cavalry = true
	troop.facing = Vector2.UP
	add_child_autofree(troop)
	troop.position = AT
	troop.seed_sim_soldiers()
	_look(troop, pair[1])
	assert_false(RunnerAhead.rides_on(troop, pair[1]), "a rout nobody saw")
	troop.sees = true
	_look(troop, pair[1])
	assert_true(RunnerAhead.rides_on(troop, pair[1]), "now his side has seen it")
	troop.sees = false
	RunnerAhead.mark(troop, pair[1])
	assert_true(RunnerAhead.rides_on(troop, pair[1]), "and he rides on when they are out of sight again")


func test_he_lets_his_man_go_when_the_rout_rallies_or_is_gone() -> void:
	for gone: bool in [false, true]:
		var pair: Array = _after([LEFT, RIGHT])
		assert_eq(pair[0]._runner_at, LEFT, "setup: he is after a man")
		pair[1].state = Unit.State.IDLE
		RunnerAhead.look([pair[0]] if gone else pair)
		assert_eq(pair[0]._runner_uid, -1, "gone: %s" % gone)
		assert_eq(pair[0]._runner_at, RunnerAhead.NOBODY)


func test_a_block_with_no_leader_left_makes_for_the_rout_itself() -> void:
	var pair: Array = _after([LEFT, RIGHT])
	pair[0].soldiers = 0   # its last man has fallen, and it is not yet off the field
	_look(pair[0], pair[1])
	assert_eq(RunnerAhead.mark(pair[0], pair[1]), pair[1].position)


func test_whom_he_goes_after_is_saved_with_the_battle() -> void:
	var pair: Array = _after([LEFT, RIGHT])
	var other := _unit(0, 12, AT)
	other.apply_snapshot_dict(pair[0].to_snapshot_dict())
	assert_eq(other._runner_at, LEFT)
	assert_eq(other._runner_uid, 1)
