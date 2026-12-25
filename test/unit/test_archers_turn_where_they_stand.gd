extends GutTest
## Archers who shoot at a foe marching across their front turn each on his own spot: the block does
## not wheel after its mark, and squares its ranks to the new front once the shooting is over.

const BattleScript = preload("res://scenes/Battle.tscn")

var _steps_before: int


func before_each() -> void:
	Replay.forced_seed = 1881
	_steps_before = Engine.max_physics_steps_per_frame
	Engine.max_physics_steps_per_frame = 1


func after_each() -> void:
	Replay.forced_seed = -1
	Engine.max_physics_steps_per_frame = _steps_before
	get_tree().paused = false


## Farthest any man stands from where he stood in `before`.
func _farthest_moved(u: Unit, before: PackedVector2Array) -> float:
	var worst: float = 0.0
	for i in range(before.size()):
		worst = maxf(worst, u._sim_soldier_pos[i].distance_to(before[i]))
	return worst


## Archers on Hold facing up the field and Spearmen who march across their front, out of touch.
## Some Infantry far off keep the battle going when the Spearmen are gone.
func _stage(battle: Node) -> Dictionary:
	battle.all_teams_control = true
	battle.field = Rect2(0, 0, 1600, 1000)
	battle.terrain = []
	battle.scenario = [
		{"team": 0, "type": "Archers", "x": 800, "y": 640, "count": 40, "facing": [0, -1]},
		{"team": 1, "type": "Spearmen", "x": 640, "y": 420, "count": 40, "facing": [1, 0]},
		{"team": 1, "type": "Infantry", "x": 1450, "y": 900, "count": 20, "facing": [-1, 0]}]
	add_child_autofree(battle)
	await get_tree().physics_frame
	var staged: Dictionary = {}
	for u: Unit in get_tree().get_nodes_in_group("units"):
		if u.team == 0:
			staged["archers"] = u
		elif u.max_soldiers == 40:
			staged["foe"] = u
	var foe: Unit = staged["foe"]
	staged["archers"].order_mode = Unit.ORDER_HOLD
	foe.move_target = Vector2(1500, 420)
	foe.has_move_target = true
	return staged


func test_archers_turn_after_a_passing_foe_without_leaving_their_places() -> void:
	var battle: Node = BattleScript.instantiate()
	var staged: Dictionary = await _stage(battle)
	var archers: Unit = staged["archers"]
	var foe: Unit = staged["foe"]
	var before: PackedVector2Array = archers._sim_soldier_pos.duplicate()
	var shot: bool = false
	var turned: float = 0.0
	for i in range(720):
		await get_tree().physics_frame
		if archers._loosing:
			shot = true
			turned = maxf(turned, absf(Vector2.UP.angle_to(archers.facing)))
	assert_true(shot, "sanity: the archers shot")
	assert_lt(foe.morale, 100.0, "sanity: the foe feels the arrows")
	assert_false(archers._in_enemy_contact, "sanity: the foe passes out of touch")
	assert_gt(turned, deg_to_rad(20.0), "sanity: the archers' front came round after him")
	assert_eq(archers._sim_soldier_pos.size(), before.size(), "sanity: nobody has fallen")
	assert_lt(_farthest_moved(archers, before), 2.0, "no man walked while the block shot")


func test_the_ranks_are_squared_once_the_shooting_is_over() -> void:
	var battle: Node = BattleScript.instantiate()
	var staged: Dictionary = await _stage(battle)
	var archers: Unit = staged["archers"]
	for i in range(240):
		await get_tree().physics_frame
	assert_true(archers._loosing, "sanity: the archers are shooting")
	assert_gt(absf(archers._formation_angle), 0.1, "sanity: they face aslant of their ranks")
	staged["foe"].free()
	await get_tree().physics_frame
	assert_false(archers._loosing, "with nobody to shoot at, they stop")
	for i in range(600):
		await get_tree().physics_frame
	assert_almost_eq(archers._formation_angle, 0.0, 0.01, "the ranks stand square to the front again")
	assert_eq(archers._absorbed_fold, 0.0, "nothing is left to square")


func test_archers_who_guard_another_unit_turn_on_the_spot_too() -> void:
	var battle: Node = BattleScript.instantiate()
	var staged: Dictionary = await _stage(battle)
	var archers: Unit = staged["archers"]
	var ward: Unit = Unit.new()
	ward.team = 0
	ward.max_soldiers = 10
	add_child_autofree(ward)
	ward.position = archers.position + Vector2(-100, -90)
	ward.set_physics_process(false)
	archers.support_target = ward
	archers.order_mode = Unit.ORDER_SUPPORT
	archers.state = Unit.State.IDLE
	var facing: Vector2 = archers.facing
	var ranks: float = archers.soldier_block_world_angle()
	var foe: Unit = staged["foe"]
	var nearer := Vector2(80, 50)
	foe.position += nearer
	for i in range(foe._sim_soldier_pos.size()):
		foe._sim_soldier_pos[i] += nearer
	archers._think(1.0 / 60.0)
	assert_true(archers._loosing, "sanity: they shoot to guard the unit before them")
	assert_gt(absf(facing.angle_to(archers.facing)), 0.1, "sanity: they turned after the foe")
	assert_almost_eq(archers.soldier_block_world_angle(), ranks, 0.001, "their ranks lie as before")
