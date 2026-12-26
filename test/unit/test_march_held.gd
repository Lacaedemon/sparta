extends GutTest
## A march is over once the block has come as far as its men can (MarchHeld): one man at least on
## his place at the mark, and every man stopped, some of them short of their places by the bodies in
## their way.

const BattleScript = preload("res://scripts/Battle.gd")
const FAR := Vector2(0, 300)

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## A drill with two 120-man blocks facing south, 400 wu apart along the line, by uid, whose men keep on
## each other or, unless they `keep`, on their slots.
func _two_blocks(keep: bool = true) -> Array[Unit]:
	Replay.forced_seed = 2103
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.scenario = [
		{"team": 0, "type": "Infantry", "x": 400, "y": 600, "count": 120, "facing": [0, 1],
			"relational_keeping": keep},
		{"team": 0, "type": "Infantry", "x": 800, "y": 600, "count": 120, "facing": [0, 1],
			"relational_keeping": keep}]
	add_child(_battle)
	for _i in range(8):
		await get_tree().physics_frame
	var out: Array[Unit] = []
	for child in _battle._units.get_children():
		if child is Unit:
			out.append(child)
	out.sort_custom(func(a: Unit, b: Unit) -> bool: return a.uid < b.uid)
	return out


## Order `u` to `dest` and run until its order ends; the ticks it took, `ticks` when it did not.
func _march(u: Unit, dest: Vector2, ticks: int) -> int:
	_battle.enqueue_order([u.uid], dest, -1)
	for t in range(ticks):
		await get_tree().physics_frame
		if u.current_order == null and not u.has_move_target:
			return t
	return ticks


func _furthest_off(u: Unit) -> float:
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var out: float = 0.0
	for i in range(u.soldiers):
		out = maxf(out, u._sim_soldier_pos[i].distance_to(slots[i]))
	return out


func test_a_block_some_of_whose_places_a_neighbour_holds_ends_its_march_and_leans_on_nobody() -> void:
	for keep in [false, true]:
		await _held_by_a_neighbour(keep)
		await after_each()


func _held_by_a_neighbour(keep: bool) -> void:
	const TICKS := 1200
	const OVER := 8.0
	var units: Array[Unit] = await _two_blocks(keep)
	var u: Unit = units[0]
	var neighbour: Unit = units[1]
	var stood: Vector2 = neighbour.position
	# Shoulder to shoulder with its neighbour, less OVER: its end file cannot come up on its places.
	var apart: float = u._formation_local_half_extents().x \
			+ neighbour._formation_local_half_extents().x + 2.0 * u.soldier_body_radius()
	var dest: Vector2 = neighbour.position - Vector2(apart - OVER, 0)
	u.position = dest - Vector2(30, 50)
	u.seed_sim_soldiers()
	await get_tree().physics_frame
	var took: int = await _march(u, dest, TICKS)
	var off: float = _furthest_off(u)
	assert_lt(took, TICKS, "its order ended")
	assert_gt(off, 0.5 * OVER, "with men held short of their places")
	for _t in range(600):
		await get_tree().physics_frame
	var pressed: int = 0
	for f in u._sim_compression:
		pressed += 1 if f > 0.0 else 0
	gut.p("held: took %d, furthest off %.1f, then %.1f and %d pressed, at %s of %s, neighbour moved %.1f"
			% [took, off, _furthest_off(u), pressed, u.position, dest, neighbour.position.distance_to(stood)])
	if keep:   # the rest stand by their guide, on the far side, and only the end file closes in
		assert_lt(_furthest_off(u), OVER, "no man stands further off than the room is short")
	else:
		assert_lt(_furthest_off(u), u.soldier_body_radius(), "they then stand on their places again")
	assert_eq(pressed, 0, "and press on nobody")
	assert_lt(neighbour.position.distance_to(stood), neighbour.soldier_body_radius(),
			"the neighbour kept its ground")


func test_a_block_with_its_way_clear_still_marches_all_the_way() -> void:
	const TICKS := 2400
	var units: Array[Unit] = await _two_blocks()
	var u: Unit = units[0]
	var dest: Vector2 = u.position + FAR
	assert_lt(await _march(u, dest, TICKS), TICKS, "its order ended")
	assert_lt(u.position.distance_to(dest), 1.5, "at its mark, not short of it")


## A block standing on its places at its own position, as if it had been marching.
func _standing() -> Unit:
	var u := Unit.new()
	u.max_soldiers = 20
	add_child_autofree(u)
	u.seed_sim_soldiers()
	u._sim_compression.resize(u.soldiers)
	u._sim_compression.fill(0.0)
	u._pos_at_step = u._sim_soldier_pos.duplicate()
	u._stepped_off = true
	return u


func test_the_march_is_over_when_some_have_arrived_and_the_rest_have_stopped() -> void:
	var u: Unit = _standing()
	assert_false(MarchHeld.arrived(u, u.position), "nobody held back: the block's centre ends it")
	assert_false(MarchHeld.arrived(u, u.position + FAR), "halted short, nobody on his place")
	u._sim_soldier_pos[0] += Vector2(0, 30)
	u._pos_at_step[0] = u._sim_soldier_pos[0]
	assert_true(MarchHeld.arrived(u, u.position), "one man at rest short of his")
	u._pos_at_step[0] = u._sim_soldier_pos[0] + Vector2(0, 0.5)
	assert_false(MarchHeld.arrived(u, u.position), "one man still walking to his")
	u._pos_at_step[0] = u._sim_soldier_pos[0] + Vector2(0.5, 0)
	assert_false(MarchHeld.arrived(u, u.position), "one man walking round, nobody pressing him")
	u._sim_compression[0] = 1.0
	assert_true(MarchHeld.arrived(u, u.position), "jostled where he is held, no nearer his place")


func test_a_block_yet_to_step_off_has_not_arrived() -> void:
	var u: Unit = _standing()
	u._stepped_off = false
	assert_false(MarchHeld.arrived(u, u.position), "at rest because its march has not begun")
	u._pos_at_step[0] += Vector2(0, 0.5)
	MarchHeld.arrived(u, u.position)
	assert_true(u._stepped_off, "a man has moved off")


## A block held short on a live order, and sent on before that one ended: the man held furthest
## forward already stands on his place at the new mark, and nobody has moved off for it.
func test_an_order_that_replaces_a_live_one_waits_for_the_men_to_step_off() -> void:
	const ON := Vector2(0, 30)
	var units: Array[Unit] = await _two_blocks()
	for queued in [false, true]:
		var u: Unit = units[1 if queued else 0]
		u.reform_before_move = false   # the new march follows the old with no hold between
		var mark: Vector2 = u.position + ON
		u.set_current_order(Order.new_move(u.position))
		if queued:
			u.append_order(Order.new_move(mark))
		u.move_target = u.position
		u.has_move_target = true
		u._sim_soldier_pos[0] += ON
		u._pos_at_step = u._sim_soldier_pos.duplicate()
		u._sim_compression.resize(u.soldiers)
		u._sim_compression.fill(0.0)
		u._stepped_off = true
		assert_true(MarchHeld.arrived(u, mark), "precondition: the old order's word would end the new")
		if queued:
			u.has_move_target = false   # as a march that ends, its next leg starting the same tick
			u.retire_current_order()
		else:
			_battle._apply_order_cmd({"units": [u.uid], "x": mark.x, "y": mark.y, "target": -1})
		assert_true(u.has_move_target, "the new march is on")
		assert_false(MarchHeld.arrived(u, mark), "and not over before anyone has moved (%s)"
				% ["a queued leg" if queued else "a fresh order"])


## `u` halted on a live march, at rest, its first man standing `on` ahead of his place.
func _halt_with_one_man_on(u: Unit, on: Vector2) -> void:
	u.move_target = u.position
	u.has_move_target = true
	u._sim_soldier_pos[0] += on
	u._pos_at_step = u._sim_soldier_pos.duplicate()
	u._sim_compression.resize(u.soldiers)
	u._sim_compression.fill(0.0)
	u._stepped_off = true


func test_a_nudge_waits_for_the_men_to_step_off() -> void:
	var units: Array[Unit] = await _two_blocks()
	var u: Unit = units[0]
	var on: Vector2 = BattleScript.nudge_offset(u.facing, BattleScript.NudgeDir.FORWARD)
	u.set_current_order(Order.new_move(u.position))
	_halt_with_one_man_on(u, on)
	assert_true(MarchHeld.arrived(u, u.position + on), "precondition: the old word would end it")
	_battle._apply_order_cmd({"units": [u.uid], "x": 0.0, "y": 0.0,
			"target": BattleScript.ORDER_NUDGE, "frontage": BattleScript.NudgeDir.FORWARD})
	assert_true(u.has_move_target, "the step is on")
	assert_false(MarchHeld.arrived(u, u.move_target), "and not over before anyone has moved")


## A reserve halted behind its host when the host moves on, one of its men standing where his new
## place will be: it comes up to the new rendezvous before its men file in.
func test_a_reserve_whose_host_moves_on_steps_off_before_it_files_in() -> void:
	const ON := Vector2(30, 0)
	var units: Array[Unit] = await _two_blocks()
	var host: Unit = units[0]
	var u: Unit = units[1]
	var order := Order.new_reinforce(host.uid, BattleScript.ReinforceAxis.FILES)
	u.set_current_order(order)
	order.friendly_target = host
	u.position = ReinforceApproach.rendezvous_point(host, u)
	u.seed_sim_soldiers()
	UnitReinforce._aim(u, host)
	_halt_with_one_man_on(u, ON)
	host.position += ON
	for i in range(host.soldiers):
		host._sim_soldier_pos[i] += ON
	assert_true(MarchHeld.arrived(u, u.position + ON), "precondition: the old word would end it")
	u._stepped_off = true
	UnitReinforce.update(u)
	assert_eq(host.soldiers, 120, "nobody files in before anyone has moved")
	assert_true(u.has_move_target, "and the reserve marches after its host")


func test_what_the_men_did_last_tick_is_kept_in_the_snapshot() -> void:
	var u: Unit = _standing()
	var saved: Dictionary = u.to_snapshot_dict()
	var was: PackedVector2Array = u._pos_at_step.duplicate()
	u._stepped_off = false
	u._pos_at_step = PackedVector2Array()
	u.apply_snapshot_dict(saved)
	assert_true(u._stepped_off, "that they had stepped off")
	assert_eq(u._pos_at_step, was, "and where each stood")
