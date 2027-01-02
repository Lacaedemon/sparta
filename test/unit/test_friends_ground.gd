extends GutTest
## The ground a block holds as the guide of a friendly block behind it sees it (FriendsGround.box):
## where its men stand on its places, and in a fight where the men themselves are, once the foe has
## cut so many of them off that the places cover only a part of the block.

var _battle: Node = null


func after_each() -> void:
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## Sixty swordsmen standing in their ranks, with a foe far enough off to leave them alone.
func _block() -> Unit:
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.all_teams_control = true
	_battle.terrain = []
	_battle.field = Rect2(0, 0, 1400, 1700)
	_battle.scenario = [
		{"team": 0, "type": "Infantry", "x": 500, "y": 500, "count": 60, "facing": [0, 1]},
		{"team": 1, "type": "Spearmen", "x": 500, "y": 900, "count": 60, "facing": [0, -1]}]
	add_child(_battle)
	for _t in 3:
		await get_tree().physics_frame
	return _battle.unit_by_uid(0)


## The ground of `u` with every `each`-th of its men carried `off` along the field's width.
func _ground_with(u: Unit, each: int, off: float) -> Rect2:
	var men: PackedVector2Array = u._sim_soldier_pos.duplicate()
	for i in range(0, men.size(), each):
		men[i].x += off
	u._sim_soldier_pos = men
	return FriendsGround.box(u)


func test_both_halves_of_a_block_cut_in_two_hold_ground_while_it_fights() -> void:
	var u: Unit = await _block()
	var whole: Rect2 = FriendsGround.box(u)
	u._engaged_linger = 1.0
	assert_true(u.is_engaged(), "it fights")
	assert_eq(FriendsGround.box(u), whole, "with its men in their places, its places tell its ground")
	var cut: Rect2 = _ground_with(u, 2, 400.0)
	assert_gt(cut.size.x, 380.0, "the half that is cut off holds ground too")
	assert_almost_eq(cut.size.y, whole.size.y, 1.0, "no deeper than before")


func test_men_off_their_places_add_no_ground_out_of_a_fight() -> void:
	var u: Unit = await _block()
	var whole: Rect2 = FriendsGround.box(u)
	assert_false(u.is_engaged(), "nobody fights")
	assert_lt(_ground_with(u, 2, 400.0).size.x, whole.size.x + 1.0, "its places tell its ground")


func test_a_few_men_far_from_a_block_in_a_fight_add_no_ground() -> void:
	var u: Unit = await _block()
	var whole: Rect2 = FriendsGround.box(u)
	u._engaged_linger = 1.0
	assert_lt(_ground_with(u, 10, 400.0).size.x, whole.size.x + 1.0, "one man in ten is no half")
	var men: PackedVector2Array = u._sim_soldier_pos.duplicate()
	for i in range(1, men.size(), 2):
		men[i].x += 400.0
	men[3].x += 900.0
	u._sim_soldier_pos = men
	assert_lt(FriendsGround.box(u).size.x, 700.0, "one man beyond the half cut off adds none")
