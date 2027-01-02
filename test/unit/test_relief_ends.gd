extends GutTest
## A relief is over when the reliever's men are through the relieved unit's (PassThrough): its order
## ends, and so does the other's, falling back, from wherever the two began.

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## A drill with a block of `count` men of `type` facing south at (900, 900), and one like it `from` there.
func _pair(from: Vector2, count: int = 60, type: String = "Infantry") -> Array[Unit]:
	Replay.forced_seed = 2154
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.scenario = [Vector2.ZERO, from].map(func(off: Vector2) -> Dictionary:
			return {"team": 0, "type": type, "x": 900.0 + off.x, "y": 900.0 + off.y, "count": count,
					"facing": [0, 1]})
	add_child(_battle)
	for _i in range(8):
		await get_tree().physics_frame
	var out: Array[Unit] = []
	for child in _battle._units.get_children():
		if child is Unit:
			out.append(child)
	out.sort_custom(func(a: Unit, b: Unit) -> bool: return a.uid < b.uid)
	return out


func _relieve(tired: Unit, fresh: Unit) -> Order:
	var order := Order.new_relief(tired.uid)
	fresh.set_current_order(order)
	UnitRelief.begin(fresh, tired, order)
	return order


## Relieve one block by another that starts `from` it, and see that both orders end within `ticks`, the
## men of the two apart and on their places.
func _relief_ends(from: Vector2, ticks: int, type: String = "Infantry") -> void:
	var units: Array[Unit] = await _pair(from, 60, type)
	var tired: Unit = units[0]
	var fresh: Unit = units[1]
	var ground: Vector2 = tired.position
	var order: Order = _relieve(tired, fresh)
	var level: bool = false   # whether the two ever stood in among each other
	var through: float = -INF
	var took: int = 0
	while took < ticks and (fresh.current_order != null or tired.current_order != null):
		var linked: bool = order.friendly_target != null
		await get_tree().physics_frame
		took += 1
		level = level or not PassThrough.clear(fresh, tired)
		if linked and order.friendly_target == null:
			through = PassThrough.room_ahead(fresh, tired, tired.facing)
	gut.p("from %s: took %d, through with %.1f to spare" % [from, took, through])
	assert_lt(took, ticks, "both orders ended")
	assert_true(level, "the men went through each other's ranks")
	# A body goes on for a tick after it is read.
	assert_gt(through, -1.0, "and turned solid again only once they were through")
	assert_lt(fresh.position.distance_to(ground), 2.0 * fresh.soldier_body_radius(), "the reliever has the ground")
	assert_gt(PassThrough.room_ahead(fresh, tired, tired.facing), 0.0, "the relieved unit is behind it")
	for _i in range(120):   # the last men dress after the block has halted
		await get_tree().physics_frame
	for u: Unit in units:
		var places: PackedVector2Array = u.soldier_world_slots(u.soldiers)
		var off: float = range(u.soldiers).map(func(i: int) -> float:
				return u._sim_soldier_pos[i].distance_to(places[i])).max()
		assert_lt(off, u.file_pitch_wu(), "the men of %d are on their places" % u.uid)


func test_a_relief_from_close_behind_ends() -> void:
	await _relief_ends(Vector2(0, -250), 1200)


func test_a_relief_from_behind_and_aside_ends() -> void:
	await _relief_ends(Vector2(30, -520), 2400)


func test_a_relief_by_archers_from_well_aside_ends() -> void:
	await _relief_ends(Vector2(60, -400), 2000, "Archers")


## The relieved unit falls back past the last man of the block that comes up, however deep.
func test_a_deep_block_falls_back_clear_of_the_one_relieving_it() -> void:
	var units: Array[Unit] = await _pair(Vector2(0, -900), 200)
	var tired: Unit = units[0]
	var fresh: Unit = units[1]
	var deep: float = tired.soldier_block_half_extents().y + fresh.soldier_block_half_extents().y
	assert_gt(deep, UnitRelief.RETREAT_WU, "deep enough that the least is too little")
	var back: float = tired.position.y - UnitRelief._rear_point(tired, fresh).y
	assert_gte(back, deep + fresh.rank_pitch_wu() - 0.01, "a rank's space behind its last man")
	assert_almost_eq(tired.position.y - UnitRelief._rear_point(tired, fresh, 2.0 * back).y, 2.0 * back, 0.01,
			"and no less than the least asked")


## The relieved unit goes back through the men who relieve it, and round any other friend.
func test_the_relieved_unit_is_not_led_round_its_reliever() -> void:
	var units: Array[Unit] = await _pair(Vector2(0, -300))
	assert_has(FriendsGround.standing(units[0]), units[1], "a friend behind it is in its way")
	var order: Order = _relieve(units[0], units[1])
	assert_false(FriendsGround.standing(units[0]).has(units[1]), "one relieving it is not")
	assert_has(FriendsGround.standing(units[0], true), units[1], "but his men do take up room beside it")
	order.friendly_target = null
	assert_has(FriendsGround.standing(units[0]), units[1], "nor is he exempt once he is through")


## Come to a stand short of the rear, as when an enemy follows it, the relieved unit gives way again to
## the men who come up into its ranks; but not before they do, nor in place of an order it has been given.
func test_a_relieved_unit_brought_to_a_stand_gives_way_again() -> void:
	for behind: float in [400.0, 80.0]:
		var units: Array[Unit] = await _pair(Vector2(0, -behind))
		var tired: Unit = units[0]
		_relieve(tired, units[1])
		tired.retire_current_order()
		tired.has_move_target = false
		UnitRelief.update(units[1])
		if behind > 100.0:
			assert_null(tired.current_order, "it stands while they are still on their way")
		else:
			assert_not_null(tired.current_order, "it falls back again")
			assert_lt(tired.move_target.y, tired.position.y - UnitRelief.RETREAT_WU + 0.01, "to the rear")
			var given := Order.new_move(Vector2(1200, 900))
			tired.set_current_order(given)
			UnitRelief.update(units[1])
			assert_eq(tired.current_order, given, "an order it was given stands")
		await after_each()


func test_when_a_march_through_a_friend_is_over() -> void:
	var units: Array[Unit] = await _pair(Vector2(0, -400))
	var friend: Unit = units[0]
	var u: Unit = units[1]
	u.has_move_target = true
	assert_true(PassThrough.clear(u, friend), "they stand apart")
	assert_false(PassThrough.over(u, friend), "but he has yet to go through")
	u.has_move_target = false
	assert_true(PassThrough.over(u, friend), "unless he goes no farther")
	u.position = friend.position   # his men still stand behind: only the block's own point has moved
	for bodies in [true, false]:
		if not bodies:   # far off, a block keeps no bodies, and its places are read
			for one: Unit in units:
				one._sim_soldier_pos = PackedVector2Array()
		u.position = friend.position
		assert_eq(PassThrough.clear(u, friend), bodies, "in among them, or his men still behind")
	assert_false(PassThrough.over(u, friend), "never over in among them")
	u.has_move_target = true
	u.position = friend.position + friend.facing * 400.0
	assert_true(PassThrough.over(u, friend), "over once he is out in front")
	u.position = friend.position - friend.facing * 400.0
	assert_false(PassThrough.over(u, friend), "and not while he is behind")
	friend.state = Unit.State.ROUTING
	assert_true(PassThrough.over(u, friend), "a friend who runs has left the line")


## It falls back from the foe it faces, whichever edge of the field its army came on from.
func test_the_relieved_unit_backs_straight_away_from_its_front() -> void:
	var units: Array[Unit] = await _pair(Vector2(0, -300))
	for way: Vector2 in [Vector2.DOWN, Vector2.UP, Vector2.RIGHT, Vector2(0.6, 0.8)]:
		units[0].facing = way
		var goes: Vector2 = UnitRelief._rear_point(units[0], units[1]) - units[0].position
		assert_gt(goes.length(), UnitRelief.RETREAT_WU - 0.01, "far enough")
		assert_lt(goes.normalized().distance_to(-way), 0.001, "facing %s" % way)
