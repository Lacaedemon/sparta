extends GutTest
## A reserve coming up to file into its host with one of its men held short of his place
## (UnitReinforce.update, MarchHeld): it files in once it has come up as far as its men can.

const BattleScript = preload("res://scripts/Battle.gd")
const HOST := Vector2(600, 520)
const RESERVE := Vector2(600, 340)
const TICKS := 900
## How often the host turns.
const SWING_TICKS := 20

var _battle: Node = null
## The tick the reserve filed in, TICKS if it never did, and the most ticks on end it was off its
## host's heading.
var _took: int = TICKS
var _off_heading: int = 0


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
	var host: Unit = await _reserve_comes_up()
	assert_lt(_took, TICKS, "it files in")
	assert_eq(host.soldiers, 80, "with every man, the one held short too")


## The host turns a little one way and the other as the reserve comes up, further than the commit
## allows the two headings to differ, and its men stir, which has the reserve wait to step off again
## (UnitReinforce._aim). A reserve on its way takes its host's heading on the next tick, and one just
## come to its mark within a few, so it never stays at rest off it.
func test_a_reserve_whose_host_turns_about_as_it_comes_up_files_in() -> void:
	var host: Unit = await _reserve_comes_up(25.0)
	assert_lt(_took, TICKS, "it files in")
	assert_between(_off_heading, 1, SWING_TICKS - 1, "back on its host's heading before the host turns again")
	assert_eq(host.soldiers, 80, "with every man, the one held short too")


## A reserve ordered to file into its host with the last man of its rear rank stopped 40 wu short of
## his place, until it has filed in. The host turns by `swing_deg` and back every SWING_TICKS from
## tick 150 on, its men stirring 0.02 wu each time. Returns the host.
func _reserve_comes_up(swing_deg: float = 0.0) -> Unit:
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
	var last: int = reserve.soldiers - 1
	var stop: Vector2 = reserve._sim_soldier_pos[last] - reserve.position - Vector2(0, 40) \
			+ ReinforceApproach.rendezvous_point(host, reserve)
	var front: Vector2 = host.facing
	_took = TICKS
	_off_heading = 0
	var off: int = 0
	for t in range(TICKS):
		await get_tree().physics_frame
		if not is_instance_valid(reserve) or reserve.state == Unit.State.DEAD:
			_took = t
			break
		var apart: float = absf(reserve.facing.angle_to(host.facing))
		off = off + 1 if t > 60 and apart > UnitReinforce.HEADING_TOLERANCE_RAD else 0
		_off_heading = maxi(_off_heading, off)
		if reserve._sim_soldier_pos[last].y >= stop.y:
			reserve._sim_soldier_pos[last] = stop
			reserve._sim_body_vel[last] = Vector2.ZERO
		if swing_deg != 0.0 and t >= 150 and t % SWING_TICKS == 10:
			host.facing = front.rotated(deg_to_rad(swing_deg)) if t % (2 * SWING_TICKS) == 10 else front
			for i in range(host.soldiers):
				host._sim_soldier_pos[i] += Vector2(0.02, 0)
	gut.p("held reserve, host turning %.0f: filed in at %d" % [swing_deg, _took])
	return host


## A reserve drawn up `short` wu behind the rendezvous already, near enough that its march is over
## before anyone steps off: it files in from where it stands. Nothing would bring it any nearer.
func _drawn_up_behind(short: float) -> void:
	Replay.forced_seed = 12345
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.scenario = [
		{"team": 0, "type": "Infantry", "count": 40, "x": HOST.x, "y": HOST.y},
		{"team": 0, "type": "Infantry", "count": 60, "x": RESERVE.x, "y": RESERVE.y}]
	add_child(_battle)
	await get_tree().physics_frame
	var host: Unit = _unit_at(HOST)
	var reserve: Unit = _unit_at(RESERVE)
	var by: Vector2 = ReinforceApproach.rendezvous_point(host, reserve) - Vector2(0, short) - reserve.position
	reserve.position += by
	for i in range(reserve.soldiers):
		reserve._sim_soldier_pos[i] += by
	_battle._apply_order_cmd({"units": [reserve.uid], "x": HOST.x, "y": HOST.y, "target": host.uid,
			"mode": BattleScript.OrderMode.NORMAL, "reinforce": BattleScript.ReinforceAxis.FILES})
	_took = TICKS
	for t in range(300):
		await get_tree().physics_frame
		if not is_instance_valid(reserve) or reserve.state == Unit.State.DEAD:
			_took = t
			break
	assert_lt(_took, 300, "drawn up %.0f wu short, it files in" % short)
	assert_eq(host.soldiers, 100, "with every man")


func test_a_reserve_drawn_up_a_step_short_of_its_host_files_in() -> void:
	await _drawn_up_behind(3.0)


func test_a_reserve_drawn_up_further_off_marches_up_and_files_in() -> void:
	await _drawn_up_behind(12.0)
	assert_gt(_took, 20, "it marches up first")
