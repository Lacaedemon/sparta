extends GutTest
## SoldierOffPlace reads a man off his place only when a pair asks for him; each answer is the one
## the whole-block reading gives (off his slot, alive, in formation, and out of the press).

const AT := Vector2(500, 500)
const OFF_SQ := 100.0


func _unit(team: int, at: Vector2, count: int = 1) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = count
	add_child_autofree(u)
	u.team = team
	u.position = at
	u.seed_sim_soldiers()
	u._sim_soldier_pos[0] = at
	return u


## Four men, each with his slot where he stands but: man 1 far off and touching a foe, man 2 far
## off and clear, man 3 far off and dead. The foe is marked.
func _block() -> Unit:
	var ours := _unit(0, AT, 4)
	var r: float = ours.soldier_body_radius()
	for i in range(4):
		ours._sim_soldier_pos[i] = AT + Vector2(0, 60 * i)
	ours._sim_soldier_pos[1] = AT + Vector2(-100, 60)
	ours._sim_soldier_pos[2] = AT + Vector2(100, 120)
	ours._sim_soldier_pos[3] = AT + Vector2(100, 180)
	ours._sim_soldier_hp[3] = 0.0
	var foe := _unit(1, AT + Vector2(-100 - 1.5 * r, 60))
	SoldierTouch.mark([ours, foe])
	SoldierPress.reset()
	return ours


func _slots() -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(4):
		out.append(AT + Vector2(0, 60 * i))
	return out


## The whole-block reading the pass made before it read man by man.
func _eager(u: Unit) -> PackedByteArray:
	var slots := _slots()
	var want := PackedByteArray()
	want.resize(4)
	for i in range(4):
		if u._sim_soldier_hp[i] > 0.0 and not u.is_soldier_broken(i) \
				and u._sim_soldier_pos[i].distance_squared_to(slots[i]) > OFF_SQ:
			want[i] = 1
	var pressed := SoldierPress.mask(u, want)
	for i in range(4):
		if pressed[i] == 1:
			want[i] = 0
	return want


func test_each_man_asked_reads_as_the_whole_block_does() -> void:
	var u := _block()
	var eager := _eager(u)
	assert_eq(eager, PackedByteArray([0, 0, 1, 0]), "setup: only the clear man far off is off")
	var off := SoldierOffPlace.reading(u, 4, _slots(), OFF_SQ)
	for i in [3, 1, 0, 2]:
		assert_eq(1 if off.is_off(i) else 0, eager[i], "man %d, asked out of order" % i)


func test_a_man_is_read_once_and_kept() -> void:
	var u := _block()
	SoldierPress.file_for(u)   # as the pass files the press before it asks man by man
	var off := SoldierOffPlace.reading(u, 4, _slots(), OFF_SQ)
	assert_true(off.is_off(2), "the clear man is off his place")
	u._sim_soldier_pos[2] = _slots()[2]   # whatever he does after he is read
	assert_true(off.is_off(2), "the answer kept for the pass")


func test_men_past_the_count_or_the_slots_are_in_place() -> void:
	var u := _block()
	var off := SoldierOffPlace.reading(u, 2, _slots(), OFF_SQ)
	assert_false(off.is_off(2), "past the count read")
	assert_false(off.far_off(2), "and not far off either")
	var few := SoldierOffPlace.reading(u, 4, _slots().slice(0, 2), OFF_SQ)
	assert_false(few.is_off(2), "past the slots")


func test_any_far_off_reads_before_the_press() -> void:
	var u := _block()
	var off := SoldierOffPlace.reading(u, 4, _slots(), OFF_SQ)
	assert_true(off.any_far_off(), "the pressed man is far off before the press is read")
	var near := SoldierOffPlace.reading(u, 1, _slots(), OFF_SQ)
	assert_false(near.any_far_off(), "the man at his slot is not")


func test_every_man_is_off_his_place() -> void:
	var off := SoldierOffPlace.every_man()
	assert_true(off.is_off(0), "a man with no slot")
	assert_true(off.is_off(99), "any man")


func test_the_press_is_filed_once_a_frame() -> void:
	var u := _block()
	SoldierPress.reset()
	assert_false(SoldierPress.filed_now(), "nothing filed after a reset")
	SoldierPress.file_for(u)
	assert_true(SoldierPress.filed_now(), "filed for this frame")


func test_pressed_answers_as_the_mask_does() -> void:
	var u := _block()
	var want := PackedByteArray([1, 1, 1, 1])
	var mask := SoldierPress.mask(u, want)
	var reach: float = u.soldier_reach()
	for i in range(4):
		assert_eq(1 if SoldierPress.pressed(u, i, reach) else 0, mask[i], "man %d" % i)
