extends GutTest
## A unit holding to re-form before a march fights a foe who comes up to it, then finishes forming and
## sets off (MetWhileForming).

const MARK := Vector2(600, 760)

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## 120 infantry facing south, told to form on another front and march to MARK, and `foes` facing them.
func _forming(foes: Array) -> Unit:
	Replay.forced_seed = 2147
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.all_teams_control = true
	_battle.terrain = []
	_battle.scenario = [{"team": 0, "type": "Infantry", "x": 600, "y": 300, "count": 120, "frontage": 8,
			"facing": [0, 1]}] + foes.map(func(at: Vector2) -> Dictionary: return {"team": 1,
			"type": "Infantry", "x": at.x, "y": at.y, "count": 16, "facing": [0, -1]})
	add_child(_battle)
	await _ticks(8)
	var u: Unit = _unit(0)
	_battle.enqueue_form_up([u.uid], MARK, PI * 0.5, 30)
	for _i in range(120):
		await get_tree().physics_frame
		if u._order_response_timer <= 0.0 and u._reform_holding():
			break
	assert_true(u._reform_holding(), "precondition: they hold to form")
	return u


func _ticks(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame


func _unit(uid: int) -> Unit:
	for child in _battle._units.get_children():
		if child is Unit and child.uid == uid:
			return child
	return null


## Stand `foe` a pace before the foremost man of `u` (`side` 1), or behind the rearmost (-1).
func _bring_up(foe: Unit, u: Unit, side: float = 1.0) -> void:
	var end: Vector2 = u._sim_soldier_pos[0]
	for p: Vector2 in u._sim_soldier_pos:
		if (p.y - end.y) * side > 0.0:
			end = p
	foe.position = end + Vector2(0, side * (foe._formation_local_half_extents().y + 14.0))
	SoldierBodies.seed(foe)


func test_they_fight_a_foe_who_comes_up_then_form_and_go() -> void:
	var u: Unit = await _forming([Vector2(600, 640)])
	var foe: Unit = _unit(1)
	_bring_up(foe, u)
	await _ticks(3)
	assert_eq(u.state, Unit.State.FIGHTING, "they fight him")
	assert_eq(u.target_enemy, foe, "whoever came up")
	assert_true(u._reform_holding(), "the march waits")
	var waited: bool = true
	for _i in range(1500):
		if foe.state in [Unit.State.ROUTING, Unit.State.DEAD]:
			break
		var timer: float = u.active_leaf().reform_timer
		var fought: bool = u.state == Unit.State.FIGHTING
		await get_tree().physics_frame
		if fought and u.state == Unit.State.FIGHTING:
			waited = waited and u.active_leaf().reform_timer == timer
	assert_true(waited, "forming waits for as long as they fight")
	assert_lt(foe.soldiers, 16, "men of his fall")
	assert_true(u._reform_holding(), "and the march still waits")
	await _ticks(3)
	assert_eq(u.state, Unit.State.IDLE, "with him beaten they go on forming")
	assert_null(u.target_enemy, "and do not follow him")
	for _i in range(1200):
		await get_tree().physics_frame
		if u.has_move_target:
			break
	assert_eq(u.move_target, MARK, "then they set off")


func test_ordered_off_in_a_fight_they_break_it_off() -> void:
	var u: Unit = await _forming([Vector2(600, 640)])
	_bring_up(_unit(1), u)
	await _ticks(3)
	assert_eq(u.state, Unit.State.FIGHTING, "precondition: they fight")
	_battle.enqueue_form_up([u.uid], Vector2(600, 120), PI * 0.5, 12)
	for _i in range(120):
		await get_tree().physics_frame
		if u.has_move_target:
			break
	assert_true(u.has_move_target, "a fresh order takes them out of it")


func test_on_their_way_out_of_a_fight_they_go_when_followed() -> void:
	var u: Unit = await _forming([Vector2(600, 640)])
	u.current_order.breaking_off = true
	await _ticks(3)
	assert_true(u._reform_holding(), "precondition: with nobody near they form first")
	_bring_up(_unit(1), u)
	await _ticks(3)
	assert_true(u.has_move_target, "with a foe upon them they set off as they are")
	assert_null(u.target_enemy, "and fight nobody")


func test_they_keep_to_the_foe_they_fight_and_leave_one_who_runs() -> void:
	var u: Unit = await _forming([Vector2(500, 640), Vector2(700, 640)])
	var first: Unit = _unit(1)
	var second: Unit = _unit(2)
	_bring_up(first, u)
	_bring_up(second, u, -1.0)
	await _ticks(3)
	var met: Unit = u.target_enemy
	assert_not_null(met, "precondition: one of them is fought")
	var other: Unit = second if met == first else first
	u.target_enemy = other
	await _ticks(1)
	assert_eq(u.target_enemy, other, "the one they fight stays the one they fight")
	other.state = Unit.State.ROUTING
	await _ticks(1)
	assert_eq(u.target_enemy, met, "till he runs")
	met.state = Unit.State.ROUTING
	await _ticks(1)
	assert_null(u.target_enemy, "and nobody is fought who runs")
	assert_eq(u.state, Unit.State.IDLE)
