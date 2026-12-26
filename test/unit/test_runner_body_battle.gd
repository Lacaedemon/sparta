extends GutTest
## Runners dashing blind into a standing enemy block, in a whole battle: a runner who only runs
## puts the block in no contact (ManContact), and still no man's body goes into another's, because
## the push-back takes in every man of every unit (PushBackUnits.resolve). A man knocked down is not
## in the press (SoldierPushBack): a horse may go over him, so he is left out while he lies there.

## What the push-back may leave of an overlap when eight horses ride into the block, wu: 2.5 cm, under
## 4% of the distance at which a horse and a man touch.
const SLACK := 0.5

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	SoldierFlight.perceive_threats = true
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


func test_runners_who_run_into_a_standing_block_go_through_nobody() -> void:
	Replay.forced_seed = 0
	SoldierFlight.perceive_threats = false   # they see no foe, so they run straight for their camp
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.scenario = [
		{"team": 0, "type": "Infantry", "x": 500, "y": 700, "count": 24, "frontage": 8, "facing": [0, -1]},
		{"team": 1, "type": "Cavalry", "x": 500, "y": 480, "count": 8, "frontage": 4,
				"facing": [0, 1], "morale": 1.0, "starting_state": 3}]
	add_child(_battle)
	await get_tree().physics_frame
	var block: Unit = null
	var rout: Unit = null
	for child in _battle._units.get_children():
		if child is Unit:
			if child.team == 0:
				block = child
			else:
				rout = child
	block.order_mode = Unit.ORDER_HOLD
	var touch: float = block.soldier_body_radius() + rout.soldier_body_radius()
	var touched: int = 0   # ticks on which a runner's body met one of theirs, the block in no contact
	var nearest: float = INF
	for t in range(240):
		await get_tree().physics_frame
		var tick_nearest: float = INF
		for i in range(rout.soldiers):
			for j in range(block.soldiers):
				if rout._sim_prone[i] <= 0.0 and block._sim_prone[j] <= 0.0:
					tick_nearest = minf(tick_nearest, rout._sim_soldier_pos[i].distance_to(block._sim_soldier_pos[j]))
		nearest = minf(nearest, tick_nearest)
		if tick_nearest < touch + SLACK and not block._in_enemy_contact and not block.is_engaged():
			touched += 1
	gut.p("touched on %d ticks, nearest %.2f of %.2f wu" % [touched, nearest, touch])
	assert_gt(touched, 0, "the runners ran into men who were in no fight with them")
	assert_gte(nearest, touch - SLACK, "and nobody's body went into another's")
