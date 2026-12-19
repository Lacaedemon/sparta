extends GutTest
## A reserve coming up to file into its host with one of its men held short of his place
## (UnitReinforce.update, MarchHeld): it files in once it has come up as far as its men can.

const BattleScript = preload("res://scripts/Battle.gd")
const HOST := Vector2(600, 520)
const RESERVE := Vector2(600, 340)
const TICKS := 900

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


func _unit_at(pos: Vector2) -> Unit:
	for node in get_tree().get_nodes_in_group("units"):
		if (node as Unit).position.is_equal_approx(pos):
			return node
	return null


func test_a_reserve_with_one_man_held_short_files_in() -> void:
	Replay.forced_seed = 12345
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.scenario = [
		{"team": 0, "type": "Infantry", "count": 40, "x": HOST.x, "y": HOST.y},
		{"team": 0, "type": "Infantry", "count": 40, "x": RESERVE.x, "y": RESERVE.y}]
	add_child(_battle)
	await get_tree().physics_frame
	var host: Unit = _unit_at(HOST)
	var reserve: Unit = _unit_at(RESERVE)
	_battle._apply_order_cmd({"units": [reserve.uid], "x": HOST.x, "y": HOST.y, "target": host.uid,
			"mode": BattleScript.OrderMode.NORMAL, "reinforce": BattleScript.ReinforceAxis.FILES})
	# The last man of the rear rank is stopped 40 wu short of his place behind the host.
	var last: int = reserve.soldiers - 1
	var stop: Vector2 = reserve._sim_soldier_pos[last] - reserve.position - Vector2(0, 40) \
			+ ReinforceApproach.rendezvous_point(host, reserve)
	var took: int = TICKS
	for t in range(TICKS):
		await get_tree().physics_frame
		if not is_instance_valid(reserve) or reserve.state == Unit.State.DEAD:
			took = t
			break
		if reserve._sim_soldier_pos[last].y >= stop.y:
			reserve._sim_soldier_pos[last] = stop
			reserve._sim_body_vel[last] = Vector2.ZERO
	gut.p("held reserve: filed in at %d" % took)
	assert_lt(took, TICKS, "it files in")
	assert_eq(host.soldiers, 80, "with every man, the one held short too")
