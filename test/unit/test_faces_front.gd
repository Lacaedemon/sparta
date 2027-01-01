extends GutTest
## A block of foot told to keep its ground, turned to a foe on its flank, faces its own front again once
## he is gone (FacesFront): each man turns where he stands, after the officer's wait, and any order that
## moves the block takes that front from it.

const DT := 1.0 / 60.0
const FLANK := Vector2(0.0, 60.0)


func _make(team: int, at: Vector2, horse: bool = false) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = 48
	u.is_cavalry = horse
	u.uid = 1 + team
	u.team = team
	add_child_autofree(u)
	u.position = at
	return u


## A held block that stood facing east and has turned to a foe on its right, who is gone again.
func _turned_to_the_flank(mode: int = Unit.ORDER_HOLD) -> Unit:
	var u := _make(0, Vector2.ZERO)
	u.order_mode = mode
	u.facing = Vector2.RIGHT
	_meet(u)
	return u


## The men of `u` turn to a foe who stands to the south, till they face him.
func _meet(u: Unit) -> void:
	var foe := _make(1, u.position + FLANK, true)
	for _i in range(120):
		if u._face_for_action(foe.position, DT, foe) and u._engage_turn_target == Vector2.ZERO:
			break
	assert_almost_eq(u.facing, Vector2.DOWN, Vector2(0.01, 0.01), "sanity: they face the foe")
	foe.free()


## Stands `u` for `seconds`; the ticks on which it was turning.
func _stand(u: Unit, seconds: float) -> int:
	var turning: int = 0
	for _i in range(roundi(seconds / DT)):
		turning += int(FacesFront.turns_back(u, DT))
	return turning


func test_a_held_block_faces_front_again() -> void:
	for mode: int in [Unit.ORDER_HOLD, Unit.ORDER_BRACE]:
		var u := _turned_to_the_flank(mode)
		var places: PackedVector2Array = u.soldier_world_slots(u.soldiers)
		_stand(u, u.front_again_after - 0.1)
		assert_almost_eq(u.facing, Vector2.DOWN, Vector2(0.01, 0.01), "they wait for the word")
		assert_gt(_stand(u, 2.0), 5, "the men take a moment to turn")
		assert_almost_eq(u.facing, Vector2.RIGHT, Vector2(0.001, 0.001), "on their front")
		assert_almost_eq(u._formation_angle, 0.0, 0.001, "with their ranks square to it")
		assert_eq(u._own_front, Vector2.ZERO, "and done with")
		var after: PackedVector2Array = u.soldier_world_slots(u.soldiers)
		for i in range(places.size()):
			assert_lt(places[i].distance_to(after[i]), 0.5, "man %d turns where he stands" % i)


func test_the_wait_is_the_callers_to_set() -> void:
	var u := _turned_to_the_flank()
	u.front_again_after = 0.5
	_stand(u, 1.5)
	assert_almost_eq(u.facing, Vector2.RIGHT, Vector2(0.001, 0.001))


func test_the_front_is_the_one_before_the_first_turn() -> void:
	var u := _turned_to_the_flank()
	_stand(u, 1.0)
	_meet(u)   # he comes at them once more before the word is given
	assert_eq(u._front_wait, 0.0, "the officer waits afresh")
	assert_eq(u._own_front, Vector2.RIGHT)


func test_a_foe_near_their_new_front_keeps_them_turned() -> void:
	var u := _turned_to_the_flank()
	var foe := _make(1, Vector2(0.0, 250.0), true)
	_stand(u, 6.0)
	assert_almost_eq(u.facing, Vector2.DOWN, Vector2(0.01, 0.01), "he could be on them in a moment")
	foe.state = Unit.State.ROUTING
	_stand(u, 6.0)
	assert_almost_eq(u.facing, Vector2.RIGHT, Vector2(0.001, 0.001), "a man who runs does not")


func test_who_else_does_not_keep_them_turned() -> void:
	for at: Vector2 in [Vector2(250.0, 0.0), Vector2(0.0, 6000.0)]:
		var u := _turned_to_the_flank()
		var foe := _make(1, at, true)
		_stand(u, 6.0)
		assert_almost_eq(u.facing, Vector2.RIGHT, Vector2(0.001, 0.001), "a foe at %s" % at)
		foe.free()
		u.free()


func test_men_at_blows_do_not_turn_back() -> void:
	var u := _turned_to_the_flank()
	u._in_enemy_contact = true
	assert_eq(_stand(u, 6.0), 0)


func test_a_foe_who_comes_as_they_turn_takes_the_turn_over() -> void:
	var u := _turned_to_the_flank()
	_stand(u, u.front_again_after + 0.1)
	assert_true(u._engage_turn_target == Vector2.RIGHT and u.facing != Vector2.RIGHT, "sanity: under way")
	_meet(u)
	assert_almost_eq(absf(u._formation_angle), PI * 0.5, 0.01, "each man still in his place")
	_stand(u, 6.0)
	assert_almost_eq(u.facing, Vector2.RIGHT, Vector2(0.001, 0.001), "and back to the first front")


func test_who_has_no_front_to_come_back_to() -> void:
	var free_to_chase := _turned_to_the_flank(0)
	assert_eq(free_to_chase._own_front, Vector2.ZERO, "a block free to go after its foe")
	var horse := _make(0, Vector2.ZERO, true)
	horse.order_mode = Unit.ORDER_HOLD
	FacesFront.note(horse)
	assert_eq(horse._own_front, Vector2.ZERO, "horse")
	var let_go := _turned_to_the_flank()
	let_go.order_mode = 0
	assert_eq(_stand(let_go, 6.0), 0)
	assert_eq(let_go._own_front, Vector2.ZERO, "a block no longer held")


func test_an_order_or_a_rout_takes_the_front_from_it() -> void:
	var ordered := _turned_to_the_flank()
	assert_eq(ordered._own_front, Vector2.RIGHT, "sanity")
	ordered.set_current_order(Order.new_quarter_turn(1))
	assert_eq(ordered._own_front, Vector2.ZERO, "a drill")
	var run := _turned_to_the_flank()
	run._rout()
	assert_eq(run._own_front, Vector2.ZERO, "a rout")


func test_ranks_do_not_wheel_while_they_wait() -> void:
	var u := _turned_to_the_flank()
	u._formation_angle = -0.4
	u._absorbed_fold = -0.4
	u._facing_turn_step = 0.0   # that tick is over
	u._front_wait = 0.5
	u._advance_grid_lag(DT)
	assert_eq(u._formation_angle, -0.4, "they are about to face front again")
	u._front_wait = 0.0
	u._advance_grid_lag(DT)
	assert_ne(u._formation_angle, -0.4, "kept turned, their ranks square to where they face")
