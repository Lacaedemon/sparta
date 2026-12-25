extends GutTest
## A new order given to a block that is marching by the flank (FlankMarch): the men turn where they stand to
## the block's face nearest the new mark, and none leaves his place in file and rank.

const START := Vector2(420, 700)
const FIRST_MARK := Vector2(1300, 700)
const REACH := 300.0   # how far off the new marks lie (wu)
const FIRST_ORDER_TICKS := 216
const TURN_TICKS := 120   # time enough for an about-face
const FORM_TICKS := 300   # and for the short files to step up after it
const MARCH_TICKS := 1400
const COUNT := 24

var _battle: Node2D


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.queue_free()
	_battle = null
	await get_tree().physics_frame


## A block that fronts down the field (+y) and has been marching east by its left flank for `ticks`.
func _on_the_way(type: String = "Cavalry", ticks: int = FIRST_ORDER_TICKS, count: int = COUNT) -> Unit:
	Replay.forced_seed = 2144
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.scenario = [{"team": 0, "type": type, "x": START.x, "y": START.y, "count": count,
			"facing": [0, 1], "reform_before_move": true}]
	_battle.field = Rect2(0, 0, 1600, 1400)
	_battle.terrain = []
	add_child(_battle)
	await _let_pass(4)
	var u: Unit = _battle._unit_by_uid(0)
	_battle.enqueue_order([0], FIRST_MARK, -1)
	await _let_pass(ticks)
	return u


func _let_pass(ticks: int) -> void:
	for _i in range(ticks):
		await get_tree().physics_frame


## Send `u` to a mark `degrees` off its heading. Returns the mark.
func _send(u: Unit, degrees: float) -> Vector2:
	var mark: Vector2 = u.position + u.facing.rotated(deg_to_rad(degrees)) * REACH
	_battle.enqueue_order([u.uid], mark, -1)
	return mark


## The farthest any man stands from his place (wu). While the men turn where they stand the grid swings
## with the heading and they wait for it to come round, so there is nothing to read then: 0.
func _farthest_off(u: Unit) -> float:
	if u.is_order_turning():
		return 0.0
	var places: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var most := 0.0
	for i in range(u.soldiers):
		most = maxf(most, u._sim_soldier_pos[i].distance_to(places[i]))
	return most


func _assert_front(u: Unit, looks: Vector2, what: String) -> void:
	assert_almost_eq(u.facing.x, looks.x, 0.05, what + " (x)")
	assert_almost_eq(u.facing.y, looks.y, 0.05, what + " (y)")


func _assert_there(u: Unit, mark: Vector2) -> void:
	assert_eq(u.state, Unit.State.IDLE, "the march is over")
	assert_lt(u.position.distance_to(mark), 5.0, "the block stands on its mark")
	assert_lt(_farthest_off(u), 2.0, "every man stands on his place")


func test_a_troop_sent_farther_the_same_way_goes_on_by_the_flank() -> void:
	var u: Unit = await _on_the_way()
	assert_true(FlankMarch.goes(u), "the first order has the block march by the flank")
	var mark: Vector2 = _send(u, 0.0)
	var most := 0.0
	for _i in range(MARCH_TICKS):
		await get_tree().physics_frame
		most = maxf(most, _farthest_off(u))
	assert_lt(most, 10.0, "nobody walks to another place on the way")
	_assert_there(u, mark)
	_assert_front(u, Vector2.DOWN, "the men turn back to the front they had at the start")


func test_a_troop_sent_back_turns_about_and_comes_back_to_its_front() -> void:
	var u: Unit = await _on_the_way()
	var mark: Vector2 = _send(u, 180.0)
	await _let_pass(TURN_TICKS)
	_assert_front(u, Vector2.LEFT, "the men have turned about where they stood")
	assert_lt(_farthest_off(u), 10.0, "and stand on their places")
	assert_true(FlankMarch.goes(u), "the block still marches by the flank")
	await _let_pass(MARCH_TICKS)
	_assert_there(u, mark)
	_assert_front(u, Vector2.DOWN, "the men turn back to the front they had at the start")


func test_a_troop_sent_to_its_front_or_rear_goes_off_in_line() -> void:
	for degrees: float in [90.0, -90.0]:
		var u: Unit = await _on_the_way()
		var mark: Vector2 = _send(u, degrees)
		await _let_pass(TURN_TICKS + FORM_TICKS)
		assert_false(FlankMarch.goes(u), "%d: the block goes off in line" % degrees)
		assert_false(u._holds_quarter_fold(), "%d: its ranks run across the way" % degrees)
		assert_lt(_farthest_off(u), 20.0, "%d: the men stand on their places" % degrees)
		await _let_pass(MARCH_TICKS)
		_assert_there(u, mark)
		await after_each()


func test_a_mark_between_the_side_and_the_rear_scatters_nobody() -> void:
	var u: Unit = await _on_the_way()
	var mark: Vector2 = _send(u, -120.0)
	var most := 0.0
	for _i in range(TURN_TICKS + FORM_TICKS):
		await get_tree().physics_frame
		most = maxf(most, _farthest_off(u))
	assert_lt(most, 1.5 * u.rank_pitch_wu(), "no man is sent farther than to the place ahead of his")
	await _let_pass(MARCH_TICKS)
	_assert_there(u, mark)


func test_an_order_that_comes_while_the_men_still_turn_is_taken_from_where_they_look() -> void:
	var u: Unit = await _on_the_way("Cavalry", 1)
	for _i in range(200):
		if u.is_order_turning() and absf(u.facing.angle_to(Vector2.DOWN)) > deg_to_rad(30.0):
			break
		await get_tree().physics_frame
	assert_true(u.is_order_turning(), "the men are part of the way round")
	_battle.enqueue_order([0], START + Vector2(-REACH, 0), -1)
	var most := 0.0
	for _i in range(TURN_TICKS):
		await get_tree().physics_frame
		most = maxf(most, _farthest_off(u))
	_assert_front(u, Vector2.LEFT, "they end their turn looking the new way")
	assert_lt(most, 10.0, "and nobody has walked to another place")
	await _let_pass(MARCH_TICKS)
	_assert_there(u, START + Vector2(-REACH, 0))
	_assert_front(u, Vector2.DOWN, "and they turn back to their front there")


func test_a_short_rear_rank_is_brought_to_the_rear_when_the_block_goes_off_rear_first() -> void:
	var u: Unit = await _on_the_way("Infantry", FIRST_ORDER_TICKS, 30)
	var mark: Vector2 = _send(u, -90.0)
	await _let_pass(TURN_TICKS + MARCH_TICKS)
	_assert_there(u, mark)


func test_where_a_block_told_its_ranks_will_run_is_where_they_do() -> void:
	for degrees: float in [0.0, 90.0, 180.0]:
		var u: Unit = await _on_the_way()
		var told: float = u.ranks_on_arrival(u.position + u.facing.rotated(deg_to_rad(degrees)) * REACH, false)
		var mark: Vector2 = _send(u, degrees)
		await _let_pass(10)
		var under_way: float = u.ranks_on_arrival(mark, true)
		await _let_pass(MARCH_TICKS)
		var ranks: Vector2 = u.facing.rotated(PI * 0.5 + u.grid_fold())
		for said: float in [told, under_way]:
			assert_gt(absf(ranks.dot(Vector2.from_angle(said))), 0.99,
					"%d: the ranks run the way foretold" % degrees)
		await after_each()
