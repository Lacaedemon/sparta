extends GutTest
## After a fight the men who kept their places stand fast, and those who left them go back to their own
## files (FormsAgain). The leader of the middle file is guide till the right-hand file is in its place.

const DT := 1.0 / 60.0
const COUNT := 28   # seven files of four


## A block at rest after a fight, facing down the field, its men in their places.
func _block() -> Unit:
	var u := Unit.new()
	u.max_soldiers = COUNT
	u.frontage_override = 7
	add_child_autofree(u)
	u.uid = 61
	u.facing = Vector2.DOWN
	u.position = Vector2(300.0, 200.0)
	u.seed_sim_soldiers()
	u.relational_keeping = true
	u._off_his_place.resize(COUNT)
	return u


## Man `i` of `u` has gone in on a foe `by` his place.
func _gone_in(u: Unit, i: int, by: Vector2) -> void:
	u._sim_soldier_pos[i] += by
	u._off_his_place[i] = 1


## The men of file `f` of `u`, front to rear.
func _file(u: Unit, f: int) -> Array:
	var men: Array = range(COUNT).filter(func(i: int) -> bool: return u._sim_soldier_file[i] == f)
	var ranks: PackedInt32Array = u.soldier_ranks(COUNT)
	men.sort_custom(func(a: int, b: int) -> bool: return ranks[a] < ranks[b])
	return men


## The farthest any man of `men` stands from where he stood in `was`.
func _farthest(u: Unit, men: Array, was: PackedVector2Array) -> float:
	var far: float = 0.0
	for i: int in men:
		far = maxf(far, u._sim_soldier_pos[i].distance_to(was[i]))
	return far


## The farthest any place of the block as it stood in `was` is from the nearest man now: two men on
## their way back may have changed places.
func _emptiest(u: Unit, was: PackedVector2Array) -> float:
	var far: float = 0.0
	for spot in was:
		var near: float = INF
		for at in u._sim_soldier_pos:
			near = minf(near, at.distance_to(spot))
		far = maxf(far, near)
	return far


func test_the_men_who_left_go_back_and_the_rest_stand_fast() -> void:
	var u := _block()
	var was: PackedVector2Array = u._sim_soldier_pos.duplicate()
	var gone: Array = [_file(u, 6)[0], _file(u, 6)[1], _file(u, 5)[0], _file(u, 0)[0]]
	# The right-hand man and those by him crowd in toward the middle of the front.
	for i: int in gone:
		_gone_in(u, i, Vector2(signf(300.0 - was[i].x) * 25.0, 30.0))
	var rest: Array = range(COUNT).filter(func(i: int) -> bool: return not gone.has(i))
	var moved: float = 0.0
	for _t in range(600):
		SoldierBodies.step(u, DT)
		if not u._off_his_place.is_empty():
			moved = maxf(moved, _farthest(u, rest, was))
	assert_lt(moved, u.soldier_body_radius(), "nobody who stood gives way to follow them")
	assert_lt(_emptiest(u, was), DressOnTheLine.PAST, "and all stand as before")
	assert_true(u._off_his_place.is_empty(), "nobody is off his place any more")
	assert_eq(u.keep_guide_file, -1, "the right-hand man is guide again")
	assert_false(u.guide_awaits_right)


func test_a_file_that_left_whole_forms_beside_the_next() -> void:
	var u := _block()
	var was: PackedVector2Array = u._sim_soldier_pos.duplicate()
	for i: int in _file(u, 6):
		_gone_in(u, i, Vector2(-20.0, 40.0))
	for _t in range(600):
		SoldierBodies.step(u, DT)
	assert_lt(_emptiest(u, was), DressOnTheLine.PAST)


func test_with_nobody_left_who_stood_they_form_on_the_middle_file() -> void:
	var u := _block()
	for i in range(COUNT):
		_gone_in(u, i, Vector2.ZERO)
	var right: int = _file(u, 6)[0]
	u._sim_soldier_pos[right] += Vector2(30.0, 0.0)
	var middle: int = WhoStrayed.middle_leader(u, COUNT)
	assert_eq(u._sim_soldier_file[middle], 3, "the fourth file of seven")
	var at: Vector2 = u._sim_soldier_pos[middle]
	SoldierBodies.step(u, DT)
	assert_eq(SoldierKeepingGuide.guide_of(u), middle)
	assert_true(u._off_his_place.is_empty(), "so they keep on each other at once")
	for _t in range(600):
		SoldierBodies.step(u, DT)
	assert_lt(u._sim_soldier_pos[middle].distance_to(at), u.soldier_body_radius(), "he stands fast")


func test_with_the_rule_off_they_dress_on_the_right_hand_man() -> void:
	var u := _block()
	u.forms_on_standard = false
	var right: int = _file(u, 6)[0]
	_gone_in(u, right, Vector2(-25.0, 0.0))
	SoldierBodies.step(u, DT)
	assert_eq(SoldierKeepingGuide.guide_of(u), right)
	assert_true(u._off_his_place.is_empty())


func test_one_who_makes_no_headway_gives_up() -> void:
	var u := _block()
	var gone: int = _file(u, 2)[0]
	_gone_in(u, gone, Vector2(0.0, 60.0))
	for _t in range(FormsAgain.GIVES_UP + 1):
		u._sim_body_vel[gone] = Vector2.ZERO   # held where he is
		FormsAgain.back_to_their_files(u, SoldierKeeping.targets(u, COUNT))
	assert_true(u._off_his_place.is_empty(), "the rest do not wait for him for ever")


func test_men_who_change_places_are_both_on_their_way() -> void:
	var u := _block()
	var a: int = _file(u, 2)[1]
	var b: int = _file(u, 3)[1]
	var at: Vector2 = u._sim_soldier_pos[a]
	u._sim_soldier_pos[a] = u._sim_soldier_pos[b]
	u._sim_soldier_pos[b] = at
	_gone_in(u, a, Vector2.ZERO)
	NeighboursTrade.step(u, DT)
	assert_eq(u._sim_soldier_file[a], 3, "setup: they change places")
	assert_eq([u._off_his_place[a], u._off_his_place[b]], [1, 1])


func test_men_thrown_out_of_their_places_are_on_their_way_too() -> void:
	var u := _block()
	var was: PackedVector2Array = u._sim_soldier_pos.duplicate()
	# The middle files are thrown to the left on those beside them, and the fight kept no count of it.
	for f in [3, 4]:
		for i: int in _file(u, f):
			u._sim_soldier_pos[i] += Vector2(27.0, 12.0)
	WhoStrayed.mark(u)
	assert_eq(u._off_his_place.count(1), 8, "two files of four")
	assert_eq(u._sim_soldier_file[WhoStrayed.middle_leader(u, COUNT)], 2,
			"the nearest file whose leader stood, not the middle one")
	for _t in range(900):
		SoldierBodies.step(u, DT)
	assert_lt(_emptiest(u, was), DressOnTheLine.PAST, "and all stand as before")


func test_a_block_the_press_moved_whole_has_nobody_astray() -> void:
	var u := _block()
	for i in range(COUNT):
		u._sim_soldier_pos[i] += Vector2(40.0, -15.0)
	WhoStrayed.mark(u)
	assert_false(u._off_his_place.has(1))
