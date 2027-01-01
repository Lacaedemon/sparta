extends GutTest
## A unit far from every foe is moved as one mass, with no men of its own. Ordered to turn about, turn to a
## flank, wheel or countermarch, it has them back in their places, does the drill, and is one mass again.

const BattleRef := preload("res://scripts/Battle.gd")
const ABOUT := BattleRef.TurnInPlace.ABOUT


## A block of `count` foot at rest, the only foe far beyond the range at which men are called out.
func _far_block(count: int, formation: String = "Normal") -> Array:
	Replay.forced_seed = 25332
	var battle: Node2D = load("res://scenes/Battle.tscn").instantiate()
	battle.scenario = [
		{"team": 0, "type": "Infantry", "x": 700, "y": 500, "count": count, "facing": [0, 1],
				"formation": formation},
		{"team": 1, "type": "Archers", "x": 700, "y": 2300, "count": 20, "facing": [0, -1]},
	]
	battle.terrain = []
	battle.all_teams_control = true   # the archers stay where they are
	add_child_autofree(battle)
	for i in 5:
		await get_tree().physics_frame
	var u: Unit = battle.unit_by_uid(0)
	assert_eq(u.tier, FormationTier.FAR, "sanity check: it has no men")
	return [battle, u]


## Give the block of `made` the drill `order`, and run till it is one mass again. Returns the furthest any
## man went in one tick, from where he was drawn as one of the mass.
func _until_done(made: Array, order: Callable) -> float:
	var u: Unit = made[1]
	var most: float = 0.0
	var before: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	order.call(made[0])
	var had_men: bool = false
	for t in 2400:   # a countermarch opens out first, man by man
		await get_tree().physics_frame
		if u.tier == FormationTier.FAR:
			if had_men:
				break
			continue
		had_men = true
		for i in u._sim_soldier_pos.size():
			most = maxf(most, u._sim_soldier_pos[i].distance_to(before[i]))
		before = u._sim_soldier_pos.duplicate()
	assert_true(had_men, "it has its men for the drill")
	assert_eq(u.tier, FormationTier.FAR, "and is one mass again after it")
	assert_null(u.current_order, "the drill is over")
	assert_eq(u.state, Unit.State.IDLE)
	return most


func _drills(way: Vector2, order: Callable, count: int = 60) -> void:
	var made: Array = await _far_block(count)
	var u: Unit = made[1]
	var most: float = await _until_done(made, order)
	assert_lt(u.facing.distance_to(way), 0.01, "it faces the way it was told")
	assert_lt(most, u.jog_speed / 60.0 * 1.2, "and no man jumps, from first to last")


func test_it_faces_about() -> void:
	await _drills(Vector2.UP, func(b: Node) -> void: b.enqueue_turn_in_place([0], ABOUT))


func test_it_turns_to_a_flank() -> void:
	await _drills(Vector2.LEFT, func(b: Node) -> void: b.enqueue_turn_in_place([0], 1))


func test_it_wheels() -> void:
	await _drills(Vector2.LEFT, func(b: Node) -> void: b.enqueue_wheel([0], 1))


func test_it_countermarches() -> void:
	await _drills(Vector2.UP, func(b: Node) -> void:
		b.enqueue_countermarch([0], Unit.CountermarchVariant.CHORAL), 64)


func test_it_turns_and_widens() -> void:
	var made: Array = await _far_block(64)
	var u: Unit = made[1]
	var most: float = await _until_done(made,
			func(b: Node) -> void: b.enqueue_turn_explicatio([0], 1))
	assert_lt(u.facing.distance_to(Vector2.LEFT), 0.01)
	assert_lt(most, u.jog_speed / 60.0 * 1.2, "each man walks to his file")


func test_a_unit_on_the_march_goes_on_as_one_mass() -> void:
	var made: Array = await _far_block(60)
	var u: Unit = made[1]
	u.set_current_order(Order.new_move(Vector2(1400, 500)))
	u.move_target = Vector2(1400, 500)
	u.has_move_target = true
	made[0].enqueue_wheel([0], 1)
	for t in 5:
		await get_tree().physics_frame
	assert_eq(u.tier, FormationTier.FAR, "it is busy, and calls nobody out")
	assert_eq(DrillRefusal.why(u), "on the march")


func test_a_unit_gone_since_the_order_was_given_is_passed_over() -> void:
	await _drills(Vector2.UP, func(b: Node) -> void: b.enqueue_turn_in_place([77, 0], ABOUT))
