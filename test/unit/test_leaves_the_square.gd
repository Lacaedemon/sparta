extends GutTest
## A leader of foot opens the square he called for against horse once none could catch his men at it
## (SquareInTime.may_open), and leaves alone a square he was ordered into.


func _block(count: int, team: int, at: Vector2, horse: bool) -> Unit:
	var u := Unit.new()
	u.max_soldiers = count
	u.soldiers = count
	u.team = team
	add_child_autofree(u)
	u.is_cavalry = horse
	u.anti_cavalry = not horse
	u.position = at
	return u


func _squared(from: int) -> Unit:
	var foot := _block(100, 1, Vector2.ZERO, false)
	foot.set_formation(Unit.FORMATION_SQUARE)
	foot.squared_up_from = from
	return foot


func _standing_horse(foot: Unit, gap: float) -> Unit:
	var horse := _block(24, 0, Vector2(0, -3000), true)
	horse.accel = 40.0
	horse.move_speed = 160.0
	horse.position.y += WordAlongLine.gap_between(foot, horse) - gap
	return horse


## Standing horse gather pace for 4 s and cover 320 wu, and then 160 a second.
func test_he_opens_out_once_no_horse_could_be_there_before_he_squared_up_again() -> void:
	var foot := _squared(Unit.FORMATION_TIGHT)
	assert_false(SquareInTime.may_open(foot, [foot, _standing_horse(foot, 600.0)], 3.0), "640 wu in 6 s")
	assert_true(SquareInTime.may_open(foot, [foot, _standing_horse(foot, 700.0)], 3.0), "too far off")


func test_horse_broken_or_at_blows_with_others_do_not_keep_him_in() -> void:
	var foot := _squared(Unit.FORMATION_TIGHT)
	var horse := _standing_horse(foot, 200.0)
	assert_false(SquareInTime.may_open(foot, [horse]), "free to ride")
	horse._in_enemy_contact = true
	assert_true(SquareInTime.may_open(foot, [horse]), "at blows with others")
	horse._in_enemy_contact = false
	horse.state = Unit.State.ROUTING
	assert_true(SquareInTime.may_open(foot, [horse]), "broken")


func test_he_stays_in_square_with_the_foe_among_his_men() -> void:
	var foot := _squared(Unit.FORMATION_TIGHT)
	foot._in_enemy_contact = true
	assert_false(SquareInTime.may_open(foot, []))


func test_a_square_he_was_ordered_into_is_not_his_to_open() -> void:
	assert_false(SquareInTime.may_open(_squared(Unit.NOT_HIS_SQUARE), []))


func test_he_goes_back_to_the_formation_he_stood_in() -> void:
	var foot := _squared(Unit.FORMATION_LOOSE)
	var cmd: Dictionary = UnitLeader.decide(foot, [foot])
	assert_eq(cmd.get("formation"), Unit.FORMATION_LOOSE)
	foot.set_formation(Unit.FORMATION_LOOSE)
	assert_eq(foot.squared_up_from, Unit.NOT_HIS_SQUARE, "and has no square left to open")


## In a battle: horse ride at spearmen, are called off when the square stands, and draw away.
func test_he_squares_up_and_marches_on_once_the_horse_have_gone() -> void:
	Replay.forced_seed = 23161
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.terrain = []
	battle.scenario = [
		{"team": 0, "type": "Cavalry", "x": 700, "y": 900, "count": 20, "facing": [0, -1]},
		{"team": 1, "type": "Spearmen", "x": 700, "y": 200, "count": 100, "facing": [0, 1]},
	]
	add_child(battle)
	await get_tree().physics_frame
	var horse: Unit
	var foot: Unit
	for u: Unit in get_tree().get_nodes_in_group("units"):
		if battle.is_ancestor_of(u):
			if u.team == 0:
				horse = u
			else:
				foot = u
	var before: int = foot.formation_mode
	battle.enqueue_order([horse.uid], foot.position, foot.uid)
	while battle.current_tick() < 900 and not foot.in_square():
		await get_tree().physics_frame
	assert_true(foot.in_square(), "he squares up")
	assert_eq(foot.squared_up_from, before, "and knows what from")
	battle.enqueue_order([horse.uid], Vector2(700, 2300), -1)
	var changes: int = 0
	var was: int = foot.formation_mode
	var until: int = battle.current_tick() + 1500
	while battle.current_tick() < until:
		await get_tree().physics_frame
		if foot.formation_mode != was:
			changes += 1
			was = foot.formation_mode
	assert_eq(foot.formation_mode, before, "he opens out again")
	assert_eq(changes, 1, "once")
	battle.free()
