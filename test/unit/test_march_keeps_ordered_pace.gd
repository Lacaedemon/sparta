extends GutTest
## A block on open ground covers the pace it was ordered, no more and no less. Its men step before
## the unit does, so at the moment the unit looks to its men they stand one step of the march ahead
## of their places: that step is the march itself and must not carry the block on faster.

const SPEED_TOLERANCE: float = 0.01   # share of the ordered pace
const SETTLED_TICK: int = 240
## A block that wheels onto its way first is at its pace later.
const WHEELED_TICK: int = 600
const MEASURED_TICKS: int = 120
const DELTA: float = 1.0 / 60.0
const MARCH: Vector2 = Vector2(0.0, 30.0)

var _battle: Node = null


func before_each() -> void:
	Replay.forced_seed = 5207
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.field = Rect2(0, 0, 3200, 2400)
	_battle.terrain = []
	_battle.scenario = [
		{"team": 0, "type": "Cavalry", "x": 700, "y": 1200, "count": 40, "facing": [0, 1]},
		{"team": 0, "type": "Infantry", "x": 1600, "y": 1200, "count": 50, "facing": [0, 1]},
		{"team": 0, "type": "Archers", "x": 2400, "y": 1200, "count": 45, "facing": [0, 1]},
	]
	add_child_autofree(_battle)
	await get_tree().physics_frame


func after_each() -> void:
	Replay.reset()
	Replay.forced_seed = -1


func _men_at(u: Unit) -> Vector2:
	var sum := Vector2.ZERO
	for p in u._sim_soldier_pos:
		sum += p
	return sum / float(u._sim_soldier_pos.size())


func _run_to(tick: int) -> void:
	while _battle.current_tick() < tick:
		await get_tree().physics_frame


## Send every block `way` and check what its men and it cover against the pace each was ordered.
func _march(way: Vector2, settled: int = SETTLED_TICK) -> void:
	var units: Array = DemoStateHash.units_by_uid(get_tree())
	assert_eq(units.size(), 3, "the three blocks are drawn up")
	for u in units:
		_battle.enqueue_order([u.uid], u.position + way, -1)
	await _run_to(settled)
	var men: Array = units.map(_men_at)
	var stood: Array = units.map(func(u: Unit) -> Vector2: return u.position)
	var seconds: float = float(MEASURED_TICKS) / Engine.physics_ticks_per_second
	await _run_to(settled + MEASURED_TICKS)
	for i in range(units.size()):
		var u: Unit = units[i]
		var pace: float = u._current_speed
		assert_gt(pace, 0.0, "%s is on the march" % u.unit_name)
		assert_almost_eq(men[i].distance_to(_men_at(u)) / seconds, pace, pace * SPEED_TOLERANCE,
				"the men of %s cover the pace ordered" % u.unit_name)
		assert_almost_eq(stood[i].distance_to(u.position) / seconds, pace, pace * SPEED_TOLERANCE,
				"%s covers the pace ordered" % u.unit_name)


func test_a_block_sent_forward_covers_the_pace_ordered() -> void:
	await _march(Vector2(0, 700))


func test_a_block_sent_off_at_a_slant_covers_the_pace_ordered() -> void:
	await _march(Vector2(300, 700), WHEELED_TICK)


## A lone block whose `led` men have just taken one step of a march at MARCH and the rest have not.
func _block_a_step_on(led: Callable) -> Unit:
	var u: Unit = Unit.new()
	u.relational_keeping = false   # a test of the slot grid
	u.max_soldiers = 40
	add_child_autofree(u)
	u.position = Vector2(400, 400)
	u.seed_sim_soldiers()
	u._body_march_ff_prev = MARCH
	for i in range(u._sim_soldier_pos.size()):
		if led.call(i):
			u._sim_soldier_pos[i] += MARCH * DELTA
	return u


func _moved_by_couple(u: Unit) -> float:
	var stood: Vector2 = u.position
	SoldierBodies.couple(u, DELTA)
	return stood.distance_to(u.position)


func test_the_step_of_the_march_moves_no_block() -> void:
	var all := func(_i: int) -> bool: return true
	assert_almost_eq(_moved_by_couple(_block_a_step_on(all)), 0.0, 0.001, "clear of any foe")
	var passing: Unit = _block_a_step_on(all)
	passing._in_enemy_contact = true
	assert_false(passing.position_anchor_indices(40).is_empty(), "it is read off its front men")
	assert_almost_eq(_moved_by_couple(passing), 0.0, 0.001, "marching past a foe in reach")


func test_the_front_men_of_a_fight_hold_their_block_where_they_stand() -> void:
	var u: Unit = _block_a_step_on(func(_i: int) -> bool: return false)
	u._engaged_linger = Unit.ENGAGED_LINGER
	assert_true(u.is_engaged(), "it is in the fight")
	assert_almost_eq(_moved_by_couple(u), 0.0, 0.001, "its front men stand on their places")


func test_a_push_on_the_march_still_moves_the_block() -> void:
	var u: Unit = _block_a_step_on(func(_i: int) -> bool: return true)
	for i in range(u._sim_soldier_pos.size()):
		u._sim_soldier_pos[i] += Vector2(5.0, 0.0)
	var stood: Vector2 = u.position
	SoldierBodies.couple(u, DELTA)
	assert_almost_eq(u.position.x - stood.x, 5.0 * Unit.FOLLOW_RATE * DELTA, 0.001, "aside, after its men")
	assert_almost_eq(u.position.y, stood.y, 0.001, "and no farther on")
