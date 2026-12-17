extends GutTest
## A battle restored from a snapshot taken in the middle of a cavalry chase replays bit for bit:
## every man's body (place, speed, health, fall, wind, chase) and the seeded stream match the live
## run tick for tick. Guards the per-man state the bottom-up chase and push-back carry from one
## tick to the next (Unit.to_snapshot_dict), and the order the units act in (Battle.capture_snapshot
## saves them in tree order): a field read across ticks and left out of the snapshot, or a unit
## respawned out of turn, makes the replay drift soon after the restore.

const SEEDS: Array[int] = [2, 5, 10, 12345]
const SNAP_TICK: int = 150
const END_TICK: int = 330


func _units() -> Array:
	var out: Array = []
	for g in ["units", "routers"]:
		for u in get_tree().get_nodes_in_group(g):
			if u is Unit and not out.has(u):
				out.append(u)
	out.sort_custom(func(a: Unit, b: Unit) -> bool: return a.uid < b.uid)
	return out


## Every man of every unit, and the seeded stream, as one hash.
func _state() -> String:
	var parts: Array = []
	for u in _units():
		parts.append([u.uid, u.state, u._sim_soldier_pos, u._sim_body_vel, u._sim_soldier_hp,
				u._sim_prone, u._sim_soldier_stamina, u._sim_chase_dir, u._sim_riding_back])
	parts.append(Replay.rng.state)
	return var_to_bytes(parts).hex_encode().sha256_text()


## Whether any rider is riding a runner down.
func _chasing() -> bool:
	for u in _units():
		if SoldierPursuitStep.is_pursuing(u):
			return true
	return false


## The rout demo's matchup: a shaken company, a steady block of spearmen, two troops of horse.
func _spawn(seed: int) -> Node:
	Replay.forced_seed = seed
	Replay.start_recording()
	Replay.mode = Replay.Mode.PLAYBACK
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.field = Rect2(0, 0, 1600, 2400)
	battle.terrain = []
	battle.scenario = [
		{"team": 0, "type": "Infantry", "x": 800, "y": 1630, "count": 12, "morale": 1.0},
		{"team": 0, "type": "Spearmen", "x": 300, "y": 1500, "count": 140, "morale": 100.0},
		{"team": 1, "type": "Cavalry", "x": 740, "y": 1700, "count": 12},
		{"team": 1, "type": "Cavalry", "x": 860, "y": 1700, "count": 12},
	]
	add_child_autofree(battle)
	return battle


func test_a_chase_replays_bit_for_bit_from_a_snapshot() -> void:
	var prev_mode: int = Replay.mode
	for seed in SEEDS:
		var battle: Node = _spawn(seed)
		while battle.current_tick() < SNAP_TICK:
			await get_tree().physics_frame
		assert_true(_chasing(), "seed %d: the horse is riding the runners down at tick %d" % [
				seed, SNAP_TICK])
		await get_tree().process_frame   # between ticks, as a seek (Battle.seek_to_tick) restores
		var snap: Dictionary = battle.capture_snapshot()
		var live: Dictionary = {}
		while battle.current_tick() < END_TICK:
			await get_tree().physics_frame
			live[battle.current_tick()] = _state()
		await get_tree().process_frame
		battle.restore_snapshot(snap)
		var first_drift: int = -1
		while battle.current_tick() < END_TICK:
			await get_tree().physics_frame
			if first_drift < 0 and live.get(battle.current_tick(), "") != _state():
				first_drift = battle.current_tick()
		assert_eq(first_drift, -1,
				"seed %d: the replay from tick %d drifts from the live run first at tick %d" % [
					seed, SNAP_TICK, first_drift])
		battle.queue_free()
		await get_tree().physics_frame
	Replay.mode = prev_mode
	Replay.forced_seed = -1
