extends GutTest
## OfficersWord: the officer orders his block to another width, and the men do it when they have heard.

const DT: float = 0.1


func _make_unit(files: int, men: int = 120) -> Unit:
	var u := Unit.new()
	u.max_soldiers = men
	add_child_autofree(u)
	u.soldiers = men
	u.order_mode = Unit.ORDER_MULTIPLE_ENGAGE
	u.state = Unit.State.FIGHTING
	u.order_response_delay = 0.35
	u.set_frontage(files)
	return u


func test_the_men_widen_once_they_have_heard() -> void:
	var u := _make_unit(10)
	OfficersWord.wants_width(u, 14, DT)
	for i in range(3):
		OfficersWord.wants_width(u, 14, DT)
		assert_eq(UnitFormation.frontage(u), 10, "the order is on its way")
	OfficersWord.wants_width(u, 14, DT)
	assert_eq(UnitFormation.frontage(u), 14, "heard after 0.35 s")


func test_an_order_given_is_carried_out_though_he_now_sees_otherwise() -> void:
	var u := _make_unit(10)
	OfficersWord.wants_width(u, 14, DT)
	for i in range(4):
		OfficersWord.wants_width(u, 16, DT)
	assert_eq(UnitFormation.frontage(u), 14, "the width he called")
	assert_eq(u._width_word, 0, "he waits for the men to walk there")


func test_he_waits_for_the_men_to_walk_before_he_asks_again() -> void:
	var u := _make_unit(10)
	u.order_response_delay = 0.0
	OfficersWord.wants_width(u, 20, DT)
	var walk: float = 10.0 * u.file_pitch_wu() * 0.5 / u.jog_speed
	assert_almost_eq(u._width_word_in, walk, 0.001, "the end man goes half of ten files")
	OfficersWord.wants_width(u, 24, walk * 0.5)
	assert_eq(UnitFormation.frontage(u), 20, "they are still walking")
	OfficersWord.wants_width(u, 24, walk)
	assert_eq(UnitFormation.frontage(u), 24, "they stand, and he asks again")


func test_a_width_that_changes_every_tick_is_not_an_order_every_tick() -> void:
	var u := _make_unit(10)
	var changes: int = 0
	var files: int = 10
	for i in range(60):   # one second
		OfficersWord.wants_width(u, 14 + i % 2, 1.0 / 60.0)
		if UnitFormation.frontage(u) != files:
			files = UnitFormation.frontage(u)
			changes += 1
	assert_between(changes, 1, 2, "at most one each time the men have heard")


func test_a_block_that_cannot_be_so_wide_is_not_asked_again_and_again() -> void:
	var u := _make_unit(10, 12)
	u.order_response_delay = 0.0
	OfficersWord.wants_width(u, 40, DT)
	assert_eq(UnitFormation.frontage(u), 12, "no wider than it has men")
	OfficersWord.wants_width(u, 40, 100.0)
	assert_eq(u._width_word_in, OfficersWord.NONE, "nothing more to order")


func test_the_order_is_dropped_when_the_fight_ends() -> void:
	var u := _make_unit(10)
	OfficersWord.wants_width(u, 14, DT)
	OfficersWord.step(u, DT)
	assert_eq(u._width_word, 14, "it stands while he fights")
	u.state = Unit.State.IDLE
	OfficersWord.step(u, DT)
	assert_eq(u._width_word, 0, "the fight is over")
	assert_eq(u._width_word_in, OfficersWord.NONE, "and nothing is on its way")


func test_the_order_is_dropped_with_the_stance() -> void:
	var u := _make_unit(10)
	OfficersWord.wants_width(u, 14, DT)
	u.order_mode = Unit.ORDER_HOLD
	OfficersWord.step(u, DT)
	assert_eq(u._width_word, 0, "the width is no longer his to set")


func test_an_order_to_close_is_taken_back_when_men_join_in_time() -> void:
	var u := _make_unit(10, 100)
	u.soldiers = 50
	OfficersWord.step(u, DT)
	assert_almost_eq(u._ranks_word_in, 0.35, 0.001, "on its way")
	u.soldiers = 51
	OfficersWord.step(u, DT)
	assert_eq(u._ranks_word_in, OfficersWord.NONE, "more than half again")
	assert_false(u._ranks_closed, "the ranks never closed")


func test_a_block_left_to_its_officer_is_given_time_to_walk_to_its_new_places() -> void:
	var u := _make_unit(10, 100)
	u.frontage_override = 0
	u.order_response_delay = 0.0
	u._standoff_settle_until_tick = 0
	u.soldiers = 40
	OfficersWord.step(u, DT)
	assert_true(u._ranks_closed, "closed")
	assert_gt(u._standoff_settle_until_tick, Engine.get_physics_frames(), "the men are walking")


func test_a_block_ordered_to_a_width_keeps_its_places() -> void:
	var u := _make_unit(10, 100)
	u.order_response_delay = 0.0
	u._standoff_settle_until_tick = 0
	u.soldiers = 40
	OfficersWord.step(u, DT)
	assert_true(u._ranks_closed, "noted")
	assert_eq(UnitFormation.frontage(u), 10, "the width it was ordered to")
	assert_eq(u._standoff_settle_until_tick, 0, "nobody has anywhere to go")
