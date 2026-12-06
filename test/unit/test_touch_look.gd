extends GutTest
## SoldierTouch reads each man's touch mark only when it is first asked for (SoldierTouch.touching),
## off the field as SoldierTouch.mark filed it (TouchLook). Whatever changes between the mark and
## the ask, the answer is the one the mark would have set: each test reads a field asked at once,
## and the same field asked after a change.

const AT := Vector2(500, 500)


func _unit(team: int, at: Vector2, count: int = 1) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = count
	add_child_autofree(u)
	u.team = team
	u.position = at
	u.seed_sim_soldiers()
	u._sim_soldier_pos[0] = at
	return u


## Three men of ours, the flank man (2) body to body with a foe man, and the foe.
func _field() -> Array[Unit]:
	var ours := _unit(0, AT, 3)
	var r: float = ours.soldier_body_radius()
	ours._sim_soldier_pos[1] = AT + Vector2(0, 40)
	ours._sim_soldier_pos[2] = AT + Vector2(-40, 0)
	var foe := _unit(1, AT + Vector2(-40 - 1.5 * r, 0))
	SoldierTouch.mark([ours, foe])
	return [ours, foe]


func test_a_field_asked_at_once_marks_the_flank_man_and_the_foe() -> void:
	var f := _field()
	assert_eq(SoldierTouch.marks(f[0]), PackedByteArray([0, 0, 1]), "the flank man touches the foe")
	assert_eq(SoldierTouch.marks(f[1]), PackedByteArray([1]), "and the foe him")


func test_marks_are_unread_until_asked() -> void:
	var f := _field()
	assert_eq(f[0]._sim_touching_foe, PackedByteArray([0, 0, 0]), "nothing read yet")
	assert_true(SoldierTouch.touching(f[0], 2), "asked, the flank man touches")
	assert_eq(f[0]._sim_touching_foe[2], SoldierTouch.TOUCHING, "and the answer is kept")
	assert_false(SoldierTouch.touching(f[0], 0), "the man at the centre does not")
	assert_eq(f[0]._sim_touching_foe[0], SoldierTouch.CLEAR, "and that answer is kept too")
	assert_false(SoldierTouch.touching(f[0], 3), "a man past the marks is not marked")


func test_men_moving_after_the_mark_do_not_change_it() -> void:
	var f := _field()
	f[0]._sim_soldier_pos[2] = AT + Vector2(0, -400)   # the flank man walks off
	f[0]._sim_soldier_pos[0] = f[1]._sim_soldier_pos[0]   # the centre man walks onto the foe
	f[1]._sim_soldier_pos[0] = AT + Vector2(-400, 0)   # the foe walks off
	assert_eq(SoldierTouch.marks(f[0]), PackedByteArray([0, 0, 1]), "read where they stood at the mark")
	assert_eq(SoldierTouch.marks(f[1]), PackedByteArray([1]), "for the foe too")


func test_a_reap_after_the_mark_drops_the_dead_mans_mark_with_him() -> void:
	var f := _field()
	f[0]._sim_soldier_hp[0] = 0.0
	SoldierMelee.reap(f[0], null)
	assert_eq(f[0]._sim_soldier_pos.size(), 2, "setup: the centre man is reaped")
	assert_eq(SoldierTouch.marks(f[0]), PackedByteArray([0, 1]),
			"each survivor keeps the mark he had, the flank man now at index 1")


func test_a_man_falling_after_the_mark_keeps_it() -> void:
	var f := _field()
	f[0]._sim_soldier_hp[2] = 0.0   # cut down, not yet reaped
	assert_true(SoldierTouch.touching(f[0], 2), "he was living and touching when the mark was set")


func test_a_man_dead_at_the_mark_touches_no_one() -> void:
	var ours := _unit(0, AT, 3)
	var r: float = ours.soldier_body_radius()
	ours._sim_soldier_pos[2] = AT + Vector2(-40, 0)
	ours._sim_soldier_hp[2] = 0.0
	var foe := _unit(1, AT + Vector2(-40 - 1.5 * r, 0))
	SoldierTouch.mark([ours, foe])
	ours._sim_soldier_hp[2] = 1.0   # whatever comes after
	assert_false(SoldierTouch.touching(ours, 2), "dead when the field was filed")


func test_men_added_after_the_mark_are_unmarked() -> void:
	var f := _field()
	f[0]._sim_soldier_pos.append(f[1]._sim_soldier_pos[0])   # a man joins, on the foe
	assert_false(SoldierTouch.touching(f[0], 3), "a man the mark did not see is not marked")
	assert_eq(SoldierTouch.marks(f[0]), PackedByteArray([0, 0, 1]), "the others keep theirs")


func test_men_repacked_at_the_same_count_keep_the_marks_by_index() -> void:
	var f := _field()
	var flank: Vector2 = f[0]._sim_soldier_pos[2]
	f[0]._sim_soldier_pos[2] = f[0]._sim_soldier_pos[0]
	f[0]._sim_soldier_pos[0] = flank
	assert_eq(SoldierTouch.marks(f[0]), PackedByteArray([0, 0, 1]), "as the mark set them, by index")


func test_a_foe_unit_going_dead_after_the_mark_does_not_change_it() -> void:
	var f := _field()
	f[1].state = Unit.State.DEAD
	assert_eq(SoldierTouch.marks(f[0]), PackedByteArray([0, 0, 1]), "its man was filed at the mark")


func test_a_body_size_changed_after_the_mark_does_not_change_it() -> void:
	var f := _field()
	f[0].is_cavalry = true   # a larger body from here on
	f[1].is_cavalry = true
	assert_eq(SoldierTouch.marks(f[0]), PackedByteArray([0, 0, 1]), "read at the bodies' sizes then")


func test_a_unit_left_out_of_a_later_mark_keeps_the_field_it_was_marked_on() -> void:
	var f := _field()
	var far_a := _unit(0, AT + Vector2(3000, 0))
	var far_b := _unit(1, AT + Vector2(3000 + far_a.soldier_body_radius(), 0))
	SoldierTouch.mark([far_a, far_b])   # a mark that skips our pair
	assert_eq(SoldierTouch.marks(f[0]), PackedByteArray([0, 0, 1]), "read off its own field")
	assert_eq(SoldierTouch.marks(far_a), PackedByteArray([1]), "as the new pair is off theirs")


func test_a_unit_with_no_foe_near_has_no_look() -> void:
	var f := _field()
	f[1].position = AT + Vector2(5000, 0)
	f[1]._sim_soldier_pos[0] = f[1].position
	SoldierTouch.mark([f[0], f[1]])
	assert_null(f[0]._touch_look, "no foe near: nothing to read")
	assert_true(f[0]._sim_touching_foe.is_empty(), "and no marks")


func test_a_look_drops_a_man_past_its_health_copy() -> void:
	var look := TouchLook.new()
	look.pos = PackedVector2Array([Vector2.ZERO, Vector2.ONE])
	look.hp = PackedFloat32Array([1.0])
	look.remove_at(1)
	assert_eq(look.pos.size(), 1, "the man is dropped")
	assert_eq(look.hp.size(), 1, "with no health of his to drop")
	assert_false(look.touches(4), "a man past the copy touches no one")
