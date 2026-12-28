extends GutTest
## A deep troop of horse that fights one square and is ordered on to the square beside it wheels onto
## it. Snapped round, its places were thrown aside, the riders went after them, the troop's middle went
## with the riders, and the bearing to the square swung on: the heading ran round past the square.

## The furthest the heading may turn in one tick of the fight, in degrees: the few degrees
## combat_reface_snap_turn lets through at once, and one more.
const MOST_TURN: float = 4.0
## Ticks from the first contact to the second order, and from that order to the end.
const FIRST_FIGHT: int = 270
const SECOND_FIGHT: int = 320


func after_each() -> void:
	Replay.forced_seed = -1


## The most the troop's heading turns in one tick with the enemy in reach, in degrees, from the order
## onto the second square on.
func _most_turn(at_seed: int) -> float:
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
		{"team": 1, "type": "Cavalry", "x": 880, "y": 640, "count": 64, "facing": [0, 1]},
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
	var most: float = 0.0
	var fought: int = 0
	for i in SECOND_FIGHT:
		var heading: float = horse.facing.angle()
		await get_tree().physics_frame
		if horse._in_enemy_contact and horse.target_enemy == units[1]:
			fought += 1
			most = maxf(most, absf(rad_to_deg(angle_difference(heading, horse.facing.angle()))))
	gut.p("seed %d: %.1f degrees at most, %d ticks" % [at_seed, most, fought])
	assert_gt(fought, 30, "sanity: seed %d: it fights the second square" % at_seed)
	battle.free()
	return most


func test_horse_sent_to_the_next_square_wheel_onto_it() -> void:
	for at_seed: int in [0, 1, 2]:
		var most: float = await _most_turn(at_seed)
		assert_lt(most, MOST_TURN, "seed %d: the most the heading turns in a tick" % at_seed)
