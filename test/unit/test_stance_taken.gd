extends GutTest
## A unit told in the middle of a fight to hold or to brace stays where it is when its foe leaves, and
## one ordered to attack him still goes after him (StanceTaken).

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## Forty infantry and the forty foes they fight, near enough to be at blows at once.
func _fighting(attack: bool = false) -> Array[Unit]:
	Replay.forced_seed = 2060
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.all_teams_control = true
	_battle.terrain = []
	_battle.scenario = [
		{"team": 0, "type": "Infantry", "x": 500, "y": 500, "count": 40, "facing": [0, -1]},
		{"team": 1, "type": "Infantry", "x": 500, "y": 400, "count": 40, "facing": [0, 1]}]
	add_child(_battle)
	await _ticks(4)
	var both: Array[Unit] = [null, null]
	for child in _battle._units.get_children():
		if child is Unit:
			both[child.uid] = child
	if attack:
		_battle.enqueue_order([0], both[1].position, 1)
	_battle.enqueue_order([1], both[0].position, 0)
	for _i in range(400):
		await get_tree().physics_frame
		if both[0].state == Unit.State.FIGHTING and both[0].target_enemy == both[1]:
			break
	assert_eq(both[0].target_enemy, both[1], "precondition: they fight him")
	return both


func _ticks(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame


## How far the first unit has gone some time after its foe has left it, told `stance` in the fight.
func _gone(both: Array[Unit], stance: int) -> float:
	_battle.enqueue_stance([0], stance)
	await _ticks(20)
	assert_eq(both[0].order_mode, stance, "precondition: the stance is taken")
	assert_eq(both[0].state, Unit.State.FIGHTING, "they fight on where they stand")
	var from: Vector2 = both[0].position
	_battle.enqueue_order([1], Vector2(500, 60), -1)
	await _ticks(500)
	assert_gt(both[1].position.distance_to(from), 200.0, "precondition: he has gone")
	return both[0].position.distance_to(from)


func test_braced_they_let_him_go() -> void:
	assert_lt(await _gone(await _fighting(), Unit.ORDER_BRACE), 30.0)


func test_holding_they_let_him_go() -> void:
	assert_lt(await _gone(await _fighting(), Unit.ORDER_HOLD), 30.0)


func test_sent_against_him_they_go_after_him() -> void:
	var both: Array[Unit] = await _fighting(true)
	assert_gt(await _gone(both, Unit.ORDER_BRACE), 100.0)
	assert_eq(both[0].target_enemy, both[1])
