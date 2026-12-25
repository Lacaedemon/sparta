extends GutTest
## Archers open fire once their own men have foes in reach, and stand while they shoot. The reach is
## read off the men (MissileReach), wherever the two blocks' centres are.

const BattleScript = preload("res://scenes/Battle.tscn")


func before_each() -> void:
	Replay.forced_seed = 2242


func after_each() -> void:
	Replay.forced_seed = -1
	get_tree().paused = false


## A unit of `count` men in one file, 20 wu from man to man, the first man at `front` and the rest
## behind him along `back`.
func _file(team: int, count: int, front: Vector2, back: Vector2) -> Unit:
	var u := Unit.new()
	u.max_soldiers = count
	u.team = team
	u.frontage_override = 1
	add_child_autofree(u)
	var pos := PackedVector2Array()
	for i in range(count):
		pos.append(front + back * 20.0 * i)
	u._sim_soldier_pos = pos
	u._sim_soldier_hp = PackedFloat32Array()
	u._sim_soldier_hp.resize(count)
	u._sim_soldier_hp.fill(1.0)
	u.position = front + back * 10.0 * (count - 1)
	return u


func _archers(count: int, front: Vector2) -> Unit:
	var u: Unit = _file(0, count, front, Vector2.DOWN)
	u.is_ranged = true
	return u


func test_the_men_reach_a_foe_their_centres_are_too_far_from() -> void:
	var archers: Unit = _archers(10, Vector2(0, 0))
	var foe: Unit = _file(1, 10, Vector2(0, -130), Vector2.UP)
	assert_gt(archers.position.distance_to(foe.position), archers.missile_range,
			"the centres are out of bow reach")
	assert_true(MissileReach.within(archers, foe, archers.missile_range), "the front man is not")
	assert_eq(MissileReach.bearing(archers, foe, archers.missile_range, 10), 2,
			"and neither is the man 20 wu behind him")


func test_the_dead_neither_reach_nor_are_reached() -> void:
	var archers: Unit = _archers(3, Vector2(0, 0))
	var foe: Unit = _file(1, 3, Vector2(0, -130), Vector2.UP)
	archers._sim_soldier_hp[0] = 0.0
	assert_eq(MissileReach.bearing(archers, foe, archers.missile_range, 3), 1,
			"only the second man is alive and in reach")
	foe._sim_soldier_hp[0] = 0.0
	assert_eq(MissileReach.bearing(archers, foe, archers.missile_range, 3), 0,
			"the foe he reached is dead, and the next stands too far behind")


func test_a_block_far_off_has_nobody_in_reach() -> void:
	var archers: Unit = _archers(10, Vector2(0, 0))
	var foe: Unit = _file(1, 10, Vector2(0, -2000), Vector2.UP)
	assert_false(MissileReach.within(archers, foe, archers.missile_range), "nobody reaches 100 m")


func test_without_men_to_read_the_centres_stand_for_them() -> void:
	var archers: Unit = _archers(10, Vector2(0, 0))
	var foe: Unit = _file(1, 10, Vector2(0, -130), Vector2.UP)
	foe._sim_soldier_pos = PackedVector2Array()
	assert_eq(MissileReach.bearing(archers, foe, 100.0, 10), 0, "the centres are too far apart")
	assert_eq(MissileReach.bearing(archers, foe, 1000.0, 10), 10, "the centres are in reach")


func test_a_block_that_may_close_comes_on_until_enough_men_reach() -> void:
	var archers: Unit = _archers(10, Vector2(0, 0))
	var foe: Unit = _file(1, 10, Vector2(0, -130), Vector2.UP)
	archers.current_order = Order.new_attack(foe.uid)
	assert_false(MissileReach.opens_fire(archers, foe), "two men of ten are not enough")
	archers.order_mode = Unit.ORDER_HOLD
	assert_true(MissileReach.opens_fire(archers, foe), "held in place, two men shoot all the same")
	archers.order_mode = 0   # no stance
	archers.missile_bearing_share = 0.2
	assert_true(MissileReach.opens_fire(archers, foe), "two of ten are enough when a fifth is asked")


func test_a_block_nobody_sent_shoots_from_where_it_stands() -> void:
	# The skirmishers before a line who saw a foe come up: with one man in reach they walked out to
	# meet him instead of shooting from their place.
	var archers: Unit = _archers(10, Vector2(0, 0))
	var foe: Unit = _file(1, 10, Vector2(0, -150), Vector2.UP)
	assert_eq(MissileReach.bearing(archers, foe, archers.missile_range, 10), 1, "precondition: one man reaches")
	assert_true(MissileReach.opens_fire(archers, foe), "he shoots, and the block stands")
	archers.auto_advance_on_detect = true
	assert_true(MissileReach.opens_fire(archers, foe), "so does one that goes out to a foe it detects, not yet detected")
	archers.detection_range = 1000.0
	assert_false(MissileReach.opens_fire(archers, foe), "once detected, it is on its way to him")
	archers.auto_advance_on_detect = false
	for given: Order in [Order.new_attack(foe.uid), Order.new_support(foe.uid)]:
		archers.current_order = given
		assert_false(MissileReach.opens_fire(archers, foe), "sent, it comes on until more men reach")
	archers.current_order = null
	archers.order_mode = Unit.ORDER_CHASE
	assert_false(MissileReach.opens_fire(archers, foe), "and so when its stance is to chase")


func test_a_block_near_enough_shoots_with_the_men_it_has_in_reach() -> void:
	var archers: Unit = _archers(20, Vector2(0, 0))
	var foe: Unit = _file(1, 10, Vector2(0, -119), Vector2.UP)
	archers.current_order = Order.new_attack(foe.uid)
	assert_true(MissileReach.opens_fire(archers, foe), "the front man stands within 6 m of a foe")


func test_archers_sent_at_a_deep_block_stand_off_and_shoot_it() -> void:
	var battle: Node = BattleScript.instantiate()
	battle.all_teams_control = true
	battle.field = Rect2(0, 0, 1600, 1200)
	battle.terrain = []
	battle.scenario = [
		{"team": 0, "type": "Archers", "x": 800, "y": 780, "count": 90, "facing": [0, -1]},
		{"team": 1, "type": "Infantry", "x": 800, "y": 450, "count": 120, "facing": [0, 1]}]
	add_child_autofree(battle)
	await get_tree().physics_frame
	var archers: Unit
	var foe: Unit
	for u: Unit in get_tree().get_nodes_in_group("units"):
		if u.team == 0:
			archers = u
		else:
			foe = u
	foe.order_mode = Unit.ORDER_HOLD
	archers.target_enemy = foe
	for i in range(420):
		await get_tree().physics_frame
	assert_eq(archers.state, Unit.State.FIGHTING, "the archers are shooting")
	assert_false(archers._in_enemy_contact, "and nobody has walked into the foe")
	assert_eq(archers.soldiers, 90, "so none of them has fallen")
	assert_lt(foe.morale, 100.0, "the foe feels the arrows")
	var stood: Vector2 = archers.position
	for i in range(60):
		await get_tree().physics_frame
	assert_lt(archers.position.distance_to(stood), 1.0, "they stand while they shoot")
