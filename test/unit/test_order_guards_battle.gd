extends GutTest
## Phase 4 of the unified orders-queue design (docs/orders-queue-design.md): the
## CONTACT_MADE guard in a LIVE battle -- instantiate the real Battle scene (the standard
## seed-12345 5v5 spawn) and step it tick by tick through a guarded "advance UNTIL contact
## THEN attack" order, exactly as a demo would. Guards two things a bare-Unit test (see
## test_orders_queue.gd) can't: that the guard stays unmet through ordinary steering/couple
## noise while the march is still closing, and that the SAME scripted run produces the SAME
## retirement tick on a second pass -- the design doc's determinism invariant, since every
## guard reads only serialized sim state with no RNG/wall-clock.

# Ten minutes of sim time: a march still under way then is hung.
const HANG_TICKS := 36000


func _spawn_battle() -> Node:
	Replay.forced_seed = 12345   # the standard 5v5 showcase spawn, before add_child
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	add_child_autofree(battle)
	return battle


## The melee pair the advance is staged on: the team-0 block whose melee front reads the men
## (MeleeFrontProfile.eligible: formed foot, no missiles, no cavalry) nearest a team-1 block
## that does too, and that block, as [unit, foe]; empty when the spawn has no such pair.
## TODO(#2023): contact between two deep missile blocks is read off regiment centres, not the
## men, so the missile-block advance returns when contact reads the men.
func _melee_pair(battle: Node) -> Array:
	var ours: Array[Unit] = []
	var theirs: Array[Unit] = []
	for u in battle.get_tree().get_nodes_in_group("units"):
		var unit: Unit = u as Unit
		if unit == null or not MeleeFrontProfile.of(unit).eligible:
			continue
		if unit.team == 0:
			ours.append(unit)
		else:
			theirs.append(unit)
	var best: Array = []
	var best_d := INF
	for a in ours:
		for b in theirs:
			var d: float = a.position.distance_to(b.position)
			if d < best_d:
				best_d = d
				best = [a, b]
	return best


## Run one pass: install a MOVE order guarded by CONTACT_MADE (target straight through `foe`,
## as far past him as the unit starts short of him, so well past the enemy line) with an
## appended unresolved ATTACK order, step until the queue promotes to ATTACK, and return the
## tick it happened on plus the resolved target's uid. The march ends the run: a unit that
## stops marching (it fights, or reaches the far target) without the guard having fired never
## will on this advance, so that returns tick -1. How long the blocks take to close is the sim's
## to say, so HANG_TICKS is no bound on it, only what makes a march that never ends fail by name.
func _run_guarded_advance(battle: Node, unit: Unit, foe: Unit) -> Dictionary:
	var through: Vector2 = foe.position * 2.0 - unit.position
	var order := Order.new_move(through).with_guard(Order.Guard.CONTACT_MADE)
	unit.set_current_order(order)
	unit.has_move_target = true
	unit.move_target = order.target_pos
	unit.append_order(Order.new_attack(-1))
	for _t in range(HANG_TICKS):
		await battle.get_tree().physics_frame
		if unit.current_order != null and unit.current_order.type == Order.Type.ATTACK:
			return {
				"tick": battle.current_tick(),
				"target_uid": unit.target_enemy.uid if unit.target_enemy != null else -1,
			}
		if unit.state != Unit.State.MOVING:
			return {"tick": -1, "target_uid": -1}
	fail_test("the march never ended: still marching after %d ticks" % HANG_TICKS)
	return {"tick": -1, "target_uid": -1}


func test_contact_made_guard_promotes_to_attack_on_real_contact() -> void:
	var battle := _spawn_battle()
	for _k in range(10):
		await get_tree().physics_frame
	var pair: Array = _melee_pair(battle)
	assert_eq(pair.size(), 2, "the spawn has a team-0 melee block and a team-1 one to advance on")
	if pair.size() != 2:
		return
	var unit: Unit = pair[0]
	var result: Dictionary = await _run_guarded_advance(battle, unit, pair[1])
	assert_gt(result["tick"], 0, "the guard fired and promoted the ATTACK order before the ceiling")
	assert_true(result["target_uid"] >= 0, "resolved to a live enemy actually in contact")
	assert_eq(unit.current_order.type, Order.Type.ATTACK)


func test_contact_made_guard_fires_on_the_same_tick_across_two_identical_runs() -> void:
	# Determinism invariant: the guard is a pure function of serialized sim state (position,
	# team, state -- no RNG, no wall-clock), so two runs from the same seed and the same
	# scripted order must retire on the identical tick.
	var battle_a := _spawn_battle()
	for _k in range(10):
		await get_tree().physics_frame
	var pair_a: Array = _melee_pair(battle_a)
	assert_eq(pair_a.size(), 2, "the spawn has a team-0 melee block and a team-1 one to advance on")
	if pair_a.size() != 2:
		return
	var result_a: Dictionary = await _run_guarded_advance(battle_a, pair_a[0], pair_a[1])
	battle_a.queue_free()
	await get_tree().process_frame

	var battle_b := _spawn_battle()
	for _k in range(10):
		await get_tree().physics_frame
	var pair_b: Array = _melee_pair(battle_b)
	assert_eq(pair_b.size(), 2, "the second spawn has the same melee pair")
	if pair_b.size() != 2:
		return
	var result_b: Dictionary = await _run_guarded_advance(battle_b, pair_b[0], pair_b[1])

	assert_gt(result_a["tick"], 0)
	assert_eq(result_a["tick"], result_b["tick"], "identical scripted runs retire on the identical tick")
