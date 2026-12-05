extends GutTest
## A routed man boxed in by rock with no foe in his reach is not cornered: he backs out of the
## dead end, the one way open (SoldierLookRound), and his unit gets away, whether he sees no foe
## or a distant one.

const POCKET := Rect2(600, 1180, 220, 220)   # the walls' outer box; open to the south
const WATCH_TICKS := 1500

var _battle: Node = null


func after_each() -> void:
	SoldierFlight.perceive_threats = true
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## A U of rock round the router, its mouth to the south, his refuge to the north.
func _walls() -> Array:
	return [
		{"rect": Rect2(600, 1180, 220, 20), "type": "hill", "kind": "block"},
		{"rect": Rect2(600, 1180, 20, 220), "type": "hill", "kind": "block"},
		{"rect": Rect2(800, 1180, 20, 220), "type": "hill", "kind": "block"},
	]


func _spawn(foe_at: Vector2) -> Array:
	Replay.forced_seed = 12345
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.all_teams_control = true
	_battle.terrain = _walls()
	_battle.scenario = [
		{"team": 0, "type": "Infantry", "count": 4, "x": 710.0, "y": 1290.0, "facing": [0, -1]},
		{"team": 1, "type": "Infantry", "count": 12, "x": foe_at.x, "y": foe_at.y, "facing": [0,
				-1]},
	]
	add_child(_battle)
	await get_tree().physics_frame
	var out: Array = [null, null]
	for u in get_tree().get_nodes_in_group("units"):
		if u is Unit:
			out[(u as Unit).team] = u
	return out


func _advance(n: int) -> void:
	var target: int = _battle.current_tick() + n
	var safety: int = n * 20 + 200
	while _battle.current_tick() < target and safety > 0:
		safety -= 1
		await get_tree().physics_frame


## Whether every man of `router`, routed in the U, gets out of it alive. A unit gone from the field
## or with no men left (dead, or moved to the far tier) has not been seen to get away.
func _gets_away(router: Unit) -> bool:
	var men: int = router._sim_soldier_pos.size()
	if men == 0:
		return false
	router.rally_morale_threshold = 1000.0
	router.rout_time = 1000.0
	router.morale = 0.0
	router._rout()
	for _t in range(WATCH_TICKS):
		await _advance(1)
		if not is_instance_valid(router) or router._sim_soldier_pos.size() != men:
			return false
		var inside := false
		for p in router._sim_soldier_pos:
			if POCKET.has_point(p):
				inside = true
		if not inside:
			return true
	return false


func test_a_man_boxed_by_rock_alone_is_not_cornered() -> void:
	var u: Unit = Unit.new()
	u.max_soldiers = 1
	add_child_autofree(u)
	u.position = Vector2(710, 1290)
	u.seed_sim_soldiers()
	u._sim_soldier_pos[0] = Vector2(710, 1215)   # against the north wall, inside the U
	var grown: Array[Rect2] = [Rect2(595.5, 1175.5, 229, 29), Rect2(595.5, 1175.5, 29, 229),
			Rect2(795.5, 1175.5, 29, 229)]   # the walls grown by a body radius
	var seen: Dictionary = {"threat": Vector2.ZERO, "nearest_unit": null, "nearest_index": -1,
			"nearest_distance": INF}
	assert_false(SoldierCornered.is_cornered(u, 0, Vector2.UP, seen, grown), "no foe, no corner")
	var way: Vector2 = SoldierLookRound.way_round_rock(u, 0, Vector2.UP, grown)
	assert_almost_eq(way, Vector2.DOWN, Vector2(0.0001, 0.0001), "he backs out the way he came")
	# Rock within his reach ahead and to either side, as tight as a slot in the rock.
	var reach: float = u.soldier_reach()
	var p: Vector2 = u._sim_soldier_pos[0]
	var slot: Array[Rect2] = [Rect2(p + Vector2(-2.0 * reach, -1.5 * reach), Vector2(4.0 * reach,
			reach)),
			Rect2(p + Vector2(-1.5 * reach, -2.0 * reach), Vector2(reach, 2.5 * reach)),
			Rect2(p + Vector2(0.5 * reach, -2.0 * reach), Vector2(reach, 2.5 * reach))]
	assert_false(SoldierCornered.is_cornered(u, 0, Vector2.UP, seen, slot),
			"rock within his reach on three sides, but no foe: still no corner")
	SoldierFlight.perceive_threats = false   # he perceives no foe at all
	u._sim_flight_dir = PackedVector2Array([Vector2.UP])
	SoldierLookRound.look(u, 0, Engine.get_physics_frames(), slot)
	assert_ne(u._sim_flight_dir[0], Vector2.ZERO, "he looks round with no foe and runs, not stands")
	assert_eq(u._sim_is_cornered[0], 0, "his way round the rock is no forcing out: not cornered")


func test_a_unit_routed_in_a_dead_end_with_no_foe_in_sight_gets_away() -> void:
	SoldierFlight.perceive_threats = false
	# As near as the distant foe below, so the router is spawned at the close tier with its men.
	var pair: Array = await _spawn(Vector2(1150, 1600))
	assert_true(await _gets_away(pair[0]), "its men back out of the U and away")


func test_a_unit_routed_in_a_dead_end_with_a_distant_foe_gets_away() -> void:
	var pair: Array = await _spawn(Vector2(1150, 1600))
	assert_true(await _gets_away(pair[0]), "its men back out of the U and away")


func test_a_man_pushed_onto_the_rock_s_face_turns_away_from_it() -> void:
	var u: Unit = Unit.new()
	u.max_soldiers = 1
	add_child_autofree(u)
	u.position = Vector2(710, 1290)
	u.seed_sim_soldiers()
	var grown: Array[Rect2] = [Rect2(595.5, 1175.5, 229, 29), Rect2(595.5, 1175.5, 29, 229),
			Rect2(795.5, 1175.5, 29, 229)]   # the walls grown by a body radius
	u._sim_soldier_pos[0] = Vector2(710, grown[0].end.y)   # exactly on the north wall's face
	var way: Vector2 = SoldierLookRound.way_round_rock(u, 0, Vector2.UP, grown)
	assert_almost_eq(way, Vector2.DOWN, Vector2(0.0001, 0.0001),
			"standing on the face, he backs out the way he came, not into the rock")
	assert_false(GrownRock.rock_between(u._sim_soldier_pos[0],
			u._sim_soldier_pos[0] + Vector2(50, 0), grown), "running along the face is open")
	assert_true(GrownRock.rock_between(u._sim_soldier_pos[0],
			u._sim_soldier_pos[0] + Vector2(0, -1), grown), "a step into it is not")


func test_a_man_turns_round_rock_on_the_side_away_from_his_comrades() -> void:
	SoldierFlight.perceive_threats = false   # he goes by the mate standing at his elbow
	var u: Unit = Unit.new()
	u.max_soldiers = 2
	add_child_autofree(u)
	u.position = Vector2(420, 600)
	u.seed_sim_soldiers()
	u.sight_range = 400.0
	u._sim_soldier_pos[0] = Vector2(400, 600)   # the west flank
	u._sim_soldier_pos[1] = Vector2(440, 600)   # the east flank
	var grown: Array[Rect2] = [Rect2(380, 300, 80, 100)]   # a hill straight ahead of both
	var west: Vector2 = SoldierLookRound.way_round_rock(u, 0, Vector2.UP, grown)
	assert_lt(west.x, 0.0, "the west man, his mate east of him, goes round to the west")
	assert_lt(west.y, 0.0, "still running north")
	var east: Vector2 = SoldierLookRound.way_round_rock(u, 1, Vector2.UP, grown)
	assert_gt(east.x, 0.0, "the east man, his mate west of him, goes round to the east")
	assert_lt(east.y, 0.0, "still running north")
