extends GutTest
## SoldierRoutedBeside: a runner left among a standing block's men is struck by the men beside him,
## however far off the rest of his regiment has fled.

const AT := Vector2(500, 500)
const FAR_OFF := Vector2(9000, 9000)
const TICK := 1.0 / 60.0


func _unit(team: int, count: int) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = count
	u.team = team
	add_child_autofree(u)
	u.position = AT
	u.seed_sim_soldiers()
	return u


## A 60-man block standing with no foe of its own, and a routed pair: one man penned between the
## block's men, the other far off, and their regiment's own position far off with him.
func _penned() -> Array:
	var block := _unit(0, 60)
	var r := _unit(1, 2)
	r._rout()
	r.position = FAR_OFF
	r._sim_soldier_pos[0] = block._sim_soldier_pos[25] + Vector2(6.0, 6.0)
	r._sim_soldier_pos[1] = FAR_OFF
	block.state = Unit.State.IDLE
	return [block, r]


func _hp(u: Unit) -> float:
	var sum: float = 0.0
	for hp in u._sim_soldier_hp:
		sum += hp
	return sum


## Whether `block` strikes in 40 passes, long enough for some blow to land.
func _strikes(block: Unit) -> bool:
	var any := false
	for _k in range(40):
		any = SoldierRoutedBeside.strike(block) or any
	return any


func test_men_strike_a_runner_penned_among_them() -> void:
	var staged: Array = _penned()
	var before: float = _hp(staged[1])
	assert_true(_strikes(staged[0]), "the men beside him strike")
	assert_lt(_hp(staged[1]), before, "and their blows land")


func test_a_standing_block_strikes_him_in_its_own_tick() -> void:
	var staged: Array = _penned()
	var block: Unit = staged[0]
	var before: float = _hp(staged[1])
	assert_null(UnitTargeting.nearest_enemy_to(block, block.position, block.detection_range, true),
			"setup: his regiment is too far off to be the block's foe")
	block._physics_process(TICK)
	assert_gt(block._attack_cd, 0.0, "the blow starts the block's wait for its next")
	for _k in range(600):
		block._physics_process(TICK)
	assert_lt(_hp(staged[1]), before, "he is wounded or cut down")
	assert_eq(block.state, Unit.State.IDLE, "and the block stands where it was")


func test_no_one_strikes_a_runner_out_of_reach() -> void:
	var staged: Array = _penned()
	var r: Unit = staged[1]
	r._sim_soldier_pos[0] = AT + Vector2(0, 40.0 * staged[0].soldier_reach())
	assert_false(_strikes(staged[0]))


func test_men_who_struck_this_tick_do_not_strike_again() -> void:
	var staged: Array = _penned()
	var block: Unit = staged[0]
	block._struck_frame = Engine.get_physics_frames()
	block._struck_men = SoldierRoutReach.men_in_reach(block, staged[1])
	assert_false(block._struck_men.is_empty(), "setup: men stand within reach of him")
	assert_false(_strikes(block), "each has thrown his blow")


func test_men_on_the_march_go_by() -> void:
	var staged: Array = _penned()
	staged[0].state = Unit.State.MOVING
	assert_false(_strikes(staged[0]))


## Block and rout of _penned, the block on the move with the rout as the foe it goes at.
func _following() -> Array:
	var staged: Array = _penned()
	staged[0].state = Unit.State.MOVING
	staged[0]._quarry = staged[1]
	return staged


func test_men_following_a_rout_strike_the_runners_they_catch() -> void:
	var staged: Array = _following()
	staged[0].target_enemy = staged[1]
	var before: float = _hp(staged[1])
	assert_true(_strikes(staged[0]), "ordered at the rout, they strike the man they catch")
	assert_lt(_hp(staged[1]), before, "and their blows land")


func test_men_going_at_a_rout_with_no_order_strike_too() -> void:
	assert_true(_strikes(_following()[0]))


func test_men_on_a_march_past_a_rout_go_by() -> void:
	var staged: Array = _following()
	var block: Unit = staged[0]
	block.has_move_target = true
	assert_false(_strikes(block), "a plain march order takes them past the runner")
	block.order_mode = Unit.ORDER_CHASE
	assert_true(_strikes(block), "but a block told to chase does not let him go")


func test_men_going_at_a_formed_foe_go_by_a_runner() -> void:
	var staged: Array = _following()
	staged[0]._quarry = _unit(1, 10)
	assert_false(_strikes(staged[0]))


func test_a_block_the_far_tier_resolves_throws_no_blow() -> void:
	var staged: Array = _penned()
	staged[0].tier = FormationTier.FAR
	assert_false(_strikes(staged[0]))


func test_men_leave_a_friend_and_a_formed_foe_to_their_regiment() -> void:
	var staged: Array = _penned()
	var r: Unit = staged[1]
	r.team = 0
	assert_false(_strikes(staged[0]), "a friend who runs is no foe")
	r.team = 1
	r.state = Unit.State.IDLE
	assert_false(_strikes(staged[0]), "a foe who stands is the regiment's to fight")
