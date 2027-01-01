extends GutTest
## The front the dump carries (DemoState, motion_ref's slot_grid) while a live block turns in place:
## the men stand fast until the turn is done, so the front stays where their grid is, though the
## heading has gone more than a quarter round. The men read behind their own leaders throughout.

const COUNT := 48

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


func _block() -> Unit:
	Replay.forced_seed = 2036
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.scenario = [{"team": 0, "type": "Infantry", "x": 610.0, "y": 450.0, "count": COUNT,
			"facing": [0, 1], "formation": Unit.FORMATION_LOOSE}]
	add_child(_battle)
	for _i in range(12):
		await get_tree().physics_frame
	for child in _battle._units.get_children():
		if child is Unit:
			return child
	return null


## How many men of `u` read as standing behind another man than their leader with the way ahead
## given as `front`.
func _behind_wrong(u: Unit, front: Vector2) -> int:
	var pitch: float = float(DemoState.motion_ref(u)["formation_spacing"])
	return int(DemoRelational.read(DemoState.soldier_arrays(u)["pos"], DemoState.relations(u),
			pitch * 0.25, pitch * 0.5, front)["behind_wrong"])


func test_the_front_stays_with_the_men_through_a_turn_about() -> void:
	var u: Unit = await _block()
	_battle.enqueue_turn_in_place([u.uid], _battle.TurnInPlace.ABOUT)
	var past_a_quarter: int = 0
	for _i in range(600):
		await get_tree().physics_frame
		var pair: Array = DemoState.slot_grid_footprint(u)["front"]
		var front := Vector2(pair[0], pair[1])
		if u.is_order_turning() and front.dot(u.facing) < -0.1:
			past_a_quarter += 1
			assert_eq(_behind_wrong(u, front), 0, "read by the front, each man is behind his own leader")
			if past_a_quarter == 1:
				assert_gt(_behind_wrong(u, u.facing), 0, "read by the heading, they would not be")
		if past_a_quarter > 0 and not u.is_order_turning():
			break
	assert_gt(past_a_quarter, 0, "precondition: the heading went past a quarter turn while the men stood")
	assert_false(u.is_order_turning(), "the turn is done")
	var settled: Array = DemoState.slot_grid_footprint(u)["front"]
	assert_eq(_behind_wrong(u, Vector2(settled[0], settled[1])), 0, "and after it")
