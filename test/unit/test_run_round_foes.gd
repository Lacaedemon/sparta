extends GutTest
## A routed man goes round a foe standing in the way he wants to run, not into him.

const NO_ROCK: Array[Rect2] = []


## A runner at the centre, wanting to run up the field, and foes standing at `at`.
func _runner(at: Array[Vector2]) -> Unit:
	var u := Unit.new()
	u.max_soldiers = 1
	add_child_autofree(u)
	u.position = Vector2.ZERO
	u.seed_sim_soldiers()
	u._sim_soldier_pos[0] = Vector2.ZERO
	if at.is_empty():
		return u
	var foe := Unit.new()
	foe.team = 1
	foe.max_soldiers = at.size()
	add_child_autofree(foe)
	foe.position = Vector2.ZERO
	foe.seed_sim_soldiers()
	for k in range(at.size()):
		foe._sim_soldier_pos[k] = at[k]
	return u


func _way(u: Unit, grown: Array[Rect2] = NO_ROCK) -> Vector2:
	return RunRoundFoes.way(u, 0, Vector2.UP, grown)


func test_with_nobody_in_his_way_he_runs_as_he_wants() -> void:
	assert_eq(_way(_runner([])), Vector2.UP)
	var beside: Array[Vector2] = [Vector2(40.0, -10.0), Vector2(0.0, 20.0)]
	assert_eq(_way(_runner(beside)), Vector2.UP, "a foe beside him or behind him is not in it")


func test_he_goes_round_to_the_left_of_a_foe_on_his_right() -> void:
	var ahead: Array[Vector2] = [Vector2(3.0, -30.0)]
	var way: Vector2 = _way(_runner(ahead))
	assert_lt(way.x, 0.0, "away from him")
	assert_lt(way.y, 0.0, "and still the way he wants to go")


func test_he_goes_round_to_the_right_of_a_foe_on_his_left() -> void:
	var ahead: Array[Vector2] = [Vector2(-3.0, -30.0)]
	var way: Vector2 = _way(_runner(ahead))
	assert_gt(way.x, 0.0, "away from him")
	assert_lt(way.y, 0.0, "and still the way he wants to go")


func test_rock_on_that_side_sends_him_round_the_other() -> void:
	var ahead: Array[Vector2] = [Vector2(3.0, -30.0)]
	var u := _runner(ahead)
	var rock: Array[Rect2] = [Rect2(-200.0, -200.0, 185.0, 400.0)]
	assert_gt(_way(u, rock).x, 0.0)


func test_with_foes_all_round_him_he_keeps_to_his_way() -> void:
	var ring: Array[Vector2] = []
	for k in range(24):
		ring.push_back(Vector2(30.0, 0.0).rotated(TAU * k / 24.0))
	assert_eq(_way(_runner(ring)), Vector2.UP)


func test_a_man_standing_to_fight_has_no_way_to_change() -> void:
	var ahead: Array[Vector2] = [Vector2(3.0, -30.0)]
	assert_eq(RunRoundFoes.way(_runner(ahead), 0, Vector2.ZERO, NO_ROCK), Vector2.ZERO)


func test_he_takes_it_when_he_looks_round() -> void:
	var ahead: Array[Vector2] = [Vector2(3.0, -30.0)]
	var u := _runner(ahead)
	u.state = Unit.State.ROUTING
	u._sim_flight_dir = PackedVector2Array([Vector2.UP])
	assert_eq(SoldierFlight.refuge_direction(u, Vector2.ZERO), Vector2.UP, "his camp lies up the field")
	SoldierLookRound.look(u, 0, 0, NO_ROCK)
	assert_lt(u._sim_flight_dir[0].x, 0.0)
