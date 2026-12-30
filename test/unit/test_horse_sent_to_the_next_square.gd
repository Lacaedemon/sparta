extends GutTest
## A deep troop of horse that fights one square and is ordered on to the square beside it wheels onto
## it. Snapped round, its places were thrown aside, the riders went after them, the troop's middle went
## with the riders, and the bearing to the square swung on: the heading ran round past the square.
## Contact comes and goes in the press, and the wheel carries on through the ticks without it.

## The furthest the heading may turn in one tick of the fight, in degrees: the few degrees
## combat_reface_snap_turn lets through at once, and one more.
const MOST_TURN: float = 4.0
## The least the heading must have come round toward the second square by the end, in degrees.
const LEAST_ROUND: float = 10.0
## Ticks from the first contact to the second order, and from that order to the end.
const FIRST_FIGHT: int = 270
const SECOND_FIGHT: int = 320


func after_each() -> void:
	Replay.forced_seed = -1


## From the order onto the second square on, in degrees: `x` is the most the troop's heading turns in
## one tick, `y` how far the heading has come round toward it by the end. The troop starts at `from_x`.
func _turns(at_seed: int, from_x: float) -> Vector2:
	Replay.forced_seed = at_seed
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.terrain = []
	battle.field = Rect2(0, 0, 2000, 1900)
	battle.all_teams_control = true   # no enemy general to send the horse elsewhere
	battle.scenario = [
		{"team": 0, "type": "Spearmen", "x": 880, "y": 1200, "count": 54, "formation": 3,
				"facing": [0, -1]},
		{"team": 0, "type": "Spearmen", "x": 1170, "y": 1200, "count": 54, "formation": 3,
				"facing": [0, -1]},
		{"team": 1, "type": "Cavalry", "x": from_x, "y": 640, "count": 64, "facing": [0, 1]},
	]
	add_child(battle)
	await get_tree().physics_frame
	var units: Array[Unit] = [null, null, null]
	for u: Unit in get_tree().get_nodes_in_group("units"):
		if battle.is_ancestor_of(u):
			units[u.uid] = u
	var horse: Unit = units[2]
	battle.enqueue_order([horse.uid], units[0].position, units[0].uid)
	while battle.current_tick() < 400 and not horse._in_enemy_contact:
		await get_tree().physics_frame
	assert_true(horse._in_enemy_contact, "sanity: seed %d: it fights the first square" % at_seed)
	for i in FIRST_FIGHT:
		await get_tree().physics_frame
	battle.enqueue_order([horse.uid], units[1].position, units[1].uid)
	var at_order: float = horse.facing.angle()
	var side: float = signf(angle_difference(at_order, (units[1].position - horse.position).angle()))
	var most: float = 0.0
	var fought: int = 0
	for i in SECOND_FIGHT:
		var heading: float = horse.facing.angle()
		await get_tree().physics_frame
		if horse.state == Unit.State.FIGHTING and horse.target_enemy == units[1]:
			fought += 1
		most = maxf(most, absf(rad_to_deg(angle_difference(heading, horse.facing.angle()))))
	var round_to_it: float = side * rad_to_deg(angle_difference(at_order, horse.facing.angle()))
	gut.p("seed %d: %.1f degrees at most, %d ticks, %.1f round" % [at_seed, most, fought, round_to_it])
	assert_gt(fought, 30, "sanity: seed %d: it fights the second square" % at_seed)
	battle.free()
	return Vector2(most, round_to_it)


func test_horse_sent_to_the_next_square_wheel_onto_it() -> void:
	# On seeds 6 and 9 the troop loses contact while the square stands far off its front. The
	# others up to 12 go like 0 and 1, so two of them stand for the rest.
	# From 881 on seed 6 most of the riders come on well behind the first ranks: a troop that stood on the
	# few in front ran past the square without them, and its front swung round after it.
	for start: Array in [[0, 880.0], [1, 880.0], [6, 880.0], [6, 881.0], [9, 880.0]]:
		var at_seed: int = start[0]
		var turns: Vector2 = await _turns(at_seed, start[1])
		assert_lt(turns.x, MOST_TURN, "seed %d: the most the heading turns in a tick" % at_seed)
		assert_between(turns.y, LEAST_ROUND, 90.0, "seed %d: it has come round toward the square" % at_seed)
