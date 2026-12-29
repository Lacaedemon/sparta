extends GutTest
## Blocks who stand abreast and march off together on a slant all step off together: none waits for the
## one beside it, whose men are not on the ground ahead of its own (KeepBehind), and none is walked into
## from the flank while it waits.

const SEED := 21402
const LINE: Array = [
	{"team": 0, "type": "Spearmen", "x": 420, "y": 520, "count": 140, "facing": [0, 1]},
	{"team": 0, "type": "Infantry", "x": 592, "y": 520, "count": 120, "facing": [0, 1]},
	{"team": 0, "type": "Archers", "x": 945, "y": 475, "count": 90, "facing": [0, 1]}]
const SLANT := Vector2(71, 119)   # too short a way for a block to wheel onto first

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


func _start() -> Array[Unit]:
	Replay.forced_seed = SEED
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.terrain = []
	_battle.scenario = LINE
	add_child(_battle)
	for _i in range(8):
		await get_tree().physics_frame
	var out: Array[Unit] = []
	for child in _battle._units.get_children():
		if child is Unit:
			out.append(child)
	out.sort_custom(func(a: Unit, b: Unit) -> bool: return a.uid < b.uid)
	return out


func test_blocks_abreast_step_off_together_on_a_slant() -> void:
	var units: Array[Unit] = await _start()
	var from: Array = units.map(func(u: Unit) -> Vector2: return u.position)
	for u in units:
		_battle.enqueue_order([u.uid], u.position + SLANT, -1)
	var astray: float = 0.0
	for t in range(260):
		await get_tree().physics_frame
		if t % 20 == 0:
			var places: PackedVector2Array = units[0].soldier_world_slots(units[0].soldiers)
			for i in range(places.size()):
				astray = maxf(astray, units[0]._sim_soldier_pos[i].distance_to(places[i]))
	var went: Array = range(3).map(func(i: int) -> float: return units[i].position.distance_to(from[i]))
	gut.p("went %s, astray %.1f" % [went, astray])
	assert_gt(went[0], 0.4 * SLANT.length(), "the block on the left is well on its way")
	assert_gt(went[1], 0.6 * SLANT.length(), "and so is the middle one, which does not wait for the archers")
	assert_lt(astray, units[0].rank_pitch_wu(), "so no man of it runs on past comrades held up on a flank")


func test_a_friend_beside_a_slanting_march_is_not_ahead_of_it() -> void:
	var units: Array[Unit] = await _start()
	var u: Unit = units[1]
	var f: Unit = units[2]
	f._march_box = f._ground_box
	var half: Vector2 = u._formation_local_half_extents()
	var gap: float = f.position.x - u.position.x - 0.5 * f._ground_box.size.x - half.x
	assert_gt(gap, 0.0, "they stand clear of each other")
	# Closing sideways as fast as he goes on, he comes up against their flank.
	assert_almost_eq(KeepBehind.room_behind(u, f, Vector2(1.0, 1.0).normalized(), half, f._march_box),
			gap * sqrt(2.0) - u.rank_pitch_wu() + f.soldier_body_radius(), 1.0, "to a rank's distance of it")
	assert_eq(KeepBehind.room_behind(u, f, Vector2(0.1, 1.0).normalized(), half, f._march_box), INF,
			"steeper than that he is past them before he has closed the gap")
	assert_eq(KeepBehind.room_behind(u, f, Vector2(-1.0, 1.0).normalized(), half, f._march_box), INF,
			"nor are they ahead of one who goes away from them")
