extends GutTest
## A regiment that a foe falls upon while it marches turns on him, then marches on (CaughtOnTheMarch).

const BattleScene := preload("res://scenes/Battle.tscn")
const FIELD := Rect2(0, 0, 1600, 1400)

var _battle: Node2D


func after_each() -> void:
	Replay.map = {}
	get_tree().paused = false


## Ours facing east in the west of the field, and a foe to the south of its road, facing north. Nobody gives orders
## but the test.
func _start(foe_at: Vector2) -> Array:
	Replay.forced_seed = 2598
	_battle = BattleScene.instantiate()
	_battle.all_teams_control = true
	_battle.field = FIELD
	_battle.terrain = [] as Array[Dictionary]
	_battle.scenario = [
		{"team": 0, "type": "Infantry", "x": 300, "y": 400, "count": 40, "frontage": 10, "facing": [1, 0]},
		{"team": 1, "type": "Infantry", "x": foe_at.x, "y": foe_at.y, "count": 40, "frontage": 10, "facing": [0, -1]}]
	add_child_autofree(_battle)
	return [_battle.unit_by_uid(0), _battle.unit_by_uid(1)]


func _step_until(done: Callable, most: int) -> bool:
	for i in most:
		if done.call():
			return true
		await get_tree().physics_frame
	return done.call()


func test_attacked_on_the_march_it_fights_and_then_marches_on() -> void:
	var units: Array = _start(Vector2(560, 560))
	var ours: Unit = units[0]
	var foe: Unit = units[1]
	_battle.enqueue_order([0], Vector2(1300, 400), -1)
	_battle.enqueue_order([1], Vector2.ZERO, 0)
	assert_true(await _step_until(func() -> bool: return ours.state == Unit.State.FIGHTING, 900), "it fights")
	assert_true(ours.has_move_target, "and keeps its order to march")
	assert_true(await _step_until(func() -> bool: return foe.soldiers < 36, 900), "the foe loses men too")
	foe._shattered = true   # he never rallies to come back
	foe._rout()
	var at: float = ours.position.x
	assert_true(await _step_until(func() -> bool: return ours.position.x > at + 200.0, 1500), "then it marches on")


func test_ordered_out_of_a_fight_it_goes() -> void:
	var units: Array = _start(Vector2(400, 440))
	var ours: Unit = units[0]
	_battle.enqueue_order([0], Vector2.ZERO, 1)
	_battle.enqueue_order([1], Vector2.ZERO, 0)
	assert_true(await _step_until(func() -> bool: return ours.is_engaged(), 900), "setup: they fight")
	_battle.enqueue_order([0], Vector2(300, 80), -1)
	await _step_until(func() -> bool: return ours.state == Unit.State.MOVING, 60)
	assert_eq(ours.state, Unit.State.MOVING)
	assert_false(CaughtOnTheMarch.turns_on_him(ours), "it does not turn back on the foe it leaves")
	var kept: Dictionary = ours.to_snapshot_dict()
	ours._leaves_a_foe = false
	ours.apply_snapshot_dict(kept)
	assert_false(CaughtOnTheMarch.turns_on_him(ours), "a snapshot keeps it")


func test_each_order_to_march_is_looked_at_afresh() -> void:
	var ours: Unit = _start(Vector2(1200, 1200))[0]
	ours.move_target = Vector2(900, 400)
	ours.has_move_target = true
	ours._in_enemy_contact = true
	CaughtOnTheMarch.note(ours)
	assert_false(CaughtOnTheMarch.turns_on_him(ours), "a foe was at him as he set out")
	ours._in_enemy_contact = false
	CaughtOnTheMarch.note(ours)
	assert_false(CaughtOnTheMarch.turns_on_him(ours), "for the whole of that march")
	ours.move_target = Vector2(900, 500)
	CaughtOnTheMarch.note(ours)
	assert_true(CaughtOnTheMarch.turns_on_him(ours), "a new one begins with nobody at him")


func test_sent_away_from_a_foe_in_sight_it_keeps_going() -> void:
	var ours: Unit = _start(Vector2(400, 560))[0]
	ours.has_move_target = true
	ours.move_target = Vector2(300, 80)
	CaughtOnTheMarch.note(ours)
	assert_false(CaughtOnTheMarch.turns_on_him(ours), "the foe to the south is what it is to get away from")
	ours.move_target = Vector2(1300, 400)
	CaughtOnTheMarch.note(ours)
	assert_true(CaughtOnTheMarch.turns_on_him(ours), "a march past him is no withdrawal")
	ours.sight_range = 100.0
	ours.move_target = Vector2(300, 90)
	CaughtOnTheMarch.note(ours)
	assert_true(CaughtOnTheMarch.turns_on_him(ours), "nor is one from a foe it does not see")
