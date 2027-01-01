extends GutTest
## LooksForFoes: under fog of war a side's idle officers go and look where a foe was last seen, one for each
## foe, and only once for each time he was seen.

const Perception = preload("res://scripts/Perception.gd")

const PLACE := Vector2(800, 700)
const OUT_OF_SIGHT := Vector2(100, 100)

var _battle: Node


func before_each() -> void:
	Settings.set_fog_of_war_session(true)
	Replay.forced_seed = 1626


func after_each() -> void:
	Settings.set_fog_of_war_session(false)
	Replay.forced_seed = -1
	Replay.reset()
	await get_tree().physics_frame


func _unit(uid: int, at: Vector2) -> Unit:
	var u: Unit = autofree(Unit.new())
	u.uid = uid
	u.position = at
	return u


func _table(uid: int = 9, at: Vector2 = PLACE) -> Dictionary:
	return {uid: {"position": at, "tick": 5}}


## What LooksForFoes orders of `units`, every one of whom knows of every foe.
func _sent(units: Array, table: Dictionary, seen: Dictionary = {}) -> Array:
	return LooksForFoes.sent(units, table, seen, func(_u: Unit, _foe: int) -> bool: return true, _find.bind(units))


func _find(uid: int, units: Array) -> Unit:
	for u: Unit in units:
		if u.uid == uid:
			return u
	return null


func test_the_nearest_goes_and_no_other() -> void:
	var near := _unit(1, PLACE + Vector2(0, 400))
	var far := _unit(2, PLACE + Vector2(0, 700))
	var table := _table()
	var looks: Array = _sent([far, near], table)
	assert_eq(looks.size(), 1)
	assert_eq(looks[0]["unit"], near)
	assert_eq(looks[0]["foe"], 9)
	assert_eq(looks[0]["place"], PLACE)
	assert_eq(table[9]["sent"], 1)


func test_each_foe_is_looked_for_by_a_unit_of_its_own() -> void:
	var table := _table()
	table.merge(_table(8, PLACE + Vector2(300, 0)))
	var looks: Array = _sent([_unit(1, PLACE + Vector2(100, 400)), _unit(2, PLACE + Vector2(900, 400))], table)
	assert_eq(looks.map(func(l: Dictionary) -> int: return l["unit"].uid), [1, 2])


func test_nobody_looks_for_a_foe_in_view_or_one_he_has_not_heard_of() -> void:
	var u := _unit(1, PLACE + Vector2(0, 400))
	assert_eq(_sent([u], _table(), {9: true}), [], "he is in view")
	assert_eq(LooksForFoes.sent([u], _table(), {}, func(_u: Unit, _foe: int) -> bool: return false,
			_find.bind([u])), [], "no word of him has come")


func test_a_place_found_empty_is_not_looked_at_again() -> void:
	var u := _unit(1, PLACE + Vector2(0, 400))
	var table := _table()
	_sent([u], table)
	var march: Order = Order.new_move(PLACE)
	march.target_uid = 9
	u.current_order = march
	u.state = Unit.State.MOVING
	assert_eq(_sent([u], table), [], "he is on his way")
	assert_false(table[9].has("empty"))
	u.current_order = null
	u.state = Unit.State.IDLE
	assert_eq(_sent([u], table), [], "he has been there")
	assert_true(table[9].has("empty"))
	assert_eq(_sent([u], table), [])


func test_another_goes_when_the_first_is_called_off_or_lost() -> void:
	var first := _unit(1, PLACE + Vector2(0, 400))
	var second := _unit(2, PLACE + Vector2(0, 500))
	var table := _table()
	_sent([first, second], table)
	first.state = Unit.State.FIGHTING
	assert_eq(_sent([second], table)[0]["unit"], second, "the first has met others on the way")
	assert_eq(_sent([first], table)[0]["unit"], first, "the second is gone from the field")


func test_a_foe_who_fell_in_full_view_is_forgotten() -> void:
	var table := _table()
	LooksForFoes.forget_fallen(table, 6, [_unit(9, PLACE)])
	assert_true(table.has(9), "he is on the field")
	LooksForFoes.forget_fallen(table, 7, [])
	assert_true(table.has(9), "nobody saw him fall")
	LooksForFoes.forget_fallen(table, 6, [])
	assert_false(table.has(9), "he was seen to the last")


func test_a_unit_shot_down_in_full_view_is_not_looked_for() -> void:
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.terrain = []
	_battle.scenario = [
		{"team": 0, "type": "Infantry", "x": PLACE.x, "y": PLACE.y, "count": 24},
		{"team": 0, "type": "Infantry", "x": 100, "y": 100, "count": 24},   # so that the battle goes on
		{"team": 1, "type": "Archers", "x": PLACE.x, "y": PLACE.y + 200, "count": 24, "facing": [0, -1]},
	]
	add_child_autofree(_battle)
	for i in 3:
		await get_tree().physics_frame
	assert_true(_battle.contacts_of(1).has(0), "the archers see him")
	_battle.unit_by_uid(0)._die()
	for i in 3:
		await get_tree().physics_frame
	assert_false(_battle.contacts_of(1).has(0), "and saw him fall")


## Two red blocks, in a battle where the general has just lost sight of a blue one.
func _battle_with_a_lost_foe() -> void:
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.terrain = []
	_battle.ai_period = 10
	_battle.scenario = [
		{"team": 0, "type": "Infantry", "x": PLACE.x, "y": PLACE.y, "count": 24},
		{"team": 1, "type": "Infantry", "x": PLACE.x, "y": PLACE.y + 390, "count": 24, "facing": [0, -1]},
		{"team": 1, "type": "Infantry", "x": PLACE.x + 300, "y": PLACE.y + 390, "count": 24, "facing": [0, -1]},
	]
	add_child_autofree(_battle)
	await get_tree().physics_frame
	var foe: Unit = _battle.unit_by_uid(0)
	Perception.record_contacts(_battle.contacts_of(1), [foe], {0: true}, 0)
	foe.position = OUT_OF_SIGHT


func _orders() -> Array:
	return [1, 2].map(func(uid: int) -> bool: return SoughtFoe.is_looking(_battle.unit_by_uid(uid)))


func test_the_enemys_officer_goes_where_the_foe_was_last_seen() -> void:
	await _battle_with_a_lost_foe()
	for i in 12:
		await get_tree().physics_frame
	assert_eq(_orders(), [true, false], "one of them, the nearer")
	assert_eq(_battle.unit_by_uid(1).current_order.target_pos, PLACE)


func test_without_fog_nobody_looks() -> void:
	Settings.set_fog_of_war_session(false)
	await _battle_with_a_lost_foe()
	_battle._look_for_foes(1, [_battle.unit_by_uid(1)])
	assert_eq(_orders(), [false, false])


func test_a_group_handed_over_looks_too() -> void:
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.terrain = []
	_battle.ai_period = 10
	_battle.scenario = [
		{"team": 0, "type": "Infantry", "x": PLACE.x, "y": PLACE.y + 390, "count": 24, "facing": [0, -1]},
		{"team": 1, "type": "Infantry", "x": PLACE.x, "y": PLACE.y, "count": 24},
	]
	add_child_autofree(_battle)
	await get_tree().physics_frame
	var ours: Unit = _battle.unit_by_uid(0)
	var foe: Unit = _battle.unit_by_uid(1)
	Perception.record_contacts(_battle.contacts_of(0), [foe], {1: true}, 0)
	foe.position = OUT_OF_SIGHT
	for i in 12:
		await get_tree().physics_frame
	assert_null(ours.current_order, "a unit in the player's own hand waits for him")
	ours.player_group_id = 1
	for i in 12:
		await get_tree().physics_frame
	assert_true(SoughtFoe.is_looking(ours))
