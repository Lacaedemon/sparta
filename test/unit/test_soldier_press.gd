extends GutTest
## SoldierPress and SoldierTouch: which men of a block stand within reach of an enemy man who
## fights, and which men's bodies touch a foe.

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


func _pressed(unit: Unit) -> bool:
	SoldierPress.reset()
	var want := PackedByteArray([1])
	return SoldierPress.mask(unit, want)[0] == 1


func test_a_foe_man_who_fought_last_tick_presses_a_man_within_his_reach() -> void:
	var ours := _unit(0, AT)
	var foe := _unit(1, AT + Vector2(0.5 * ours.soldier_reach(), 0))
	foe.target_enemy = _unit(0, AT + Vector2(5000, 0))
	foe.state = Unit.State.FIGHTING
	foe.engaged_soldier_indices(1)   # this tick's pick, which the press never reads
	assert_false(_pressed(ours), "this tick's pick is not what a man next to him sees")
	SoldierFightingMen.remember(foe)   # the end of the foe's tick saves the pick for the next
	assert_eq(foe._fighting_men, PackedInt32Array([0]), "his pick is saved")
	assert_true(_pressed(ours), "a foe man who fought last tick, within his reach, presses him")
	foe._sim_soldier_pos[0] = AT + Vector2(ours.soldier_reach() + 1.0, 0)
	assert_false(_pressed(ours), "past his reach he does not")


func test_a_foe_body_touching_his_own_presses_him() -> void:
	var ours := _unit(0, AT)
	_unit(1, AT + Vector2(ours.soldier_body_radius(), 0))
	assert_false(_pressed(ours), "unmarked, nothing presses him")
	ours._sim_touching_foe = PackedByteArray([1])   # as SoldierTouch marks him
	assert_true(_pressed(ours), "a foe body against his own, whatever its block does")


func test_a_running_man_presses_no_one() -> void:
	var ours := _unit(0, AT)
	var foe := _unit(1, AT + Vector2(0.5 * ours.soldier_reach(), 0))
	foe._fighting_men = PackedInt32Array([0])
	foe._sim_flight_dir = PackedVector2Array([Vector2.RIGHT])
	assert_false(_pressed(ours), "running, he fights no one")
	foe._sim_flight_dir[0] = Vector2.ZERO
	assert_true(_pressed(ours), "standing his ground, he does")
	foe._sim_soldier_hp[0] = 0.0
	assert_false(_pressed(ours), "a dead man presses no one")


func test_last_tick_s_fighting_men_survive_a_snapshot_and_answer_alike() -> void:
	var ours := _unit(0, AT)
	var foe := _unit(1, AT + Vector2(0.5 * ours.soldier_reach(), 0))
	foe._fighting_men = PackedInt32Array([0])
	var before: bool = _pressed(ours)
	var d: Dictionary = foe.to_snapshot_dict()
	remove_child(foe)
	foe.queue_free()
	var restored := _unit(1, AT + Vector2(0.5 * ours.soldier_reach(), 0))
	restored.apply_snapshot_dict(d)
	assert_eq(restored._fighting_men, PackedInt32Array([0]), "the saved pick is restored")
	assert_true(before, "setup: he was in the press")
	assert_eq(_pressed(ours), before, "and the press answers as before the restore")


func test_reap_shifts_the_fighting_men_with_the_bodies() -> void:
	var u := _unit(0, AT, 3)
	u._fighting_men = PackedInt32Array([0, 1, 2])
	u._sim_soldier_hp[1] = 0.0
	SoldierMelee.reap(u, null)
	assert_eq(u._fighting_men, PackedInt32Array([0, 1]), "the fallen man drops, the next steps down")


func test_touch_marks_every_man_whose_body_touches_a_foe_wherever_he_stands() -> void:
	var ours := _unit(0, AT, 3)
	var r: float = ours.soldier_body_radius()
	ours._sim_soldier_pos[1] = AT + Vector2(0, 40)   # a rear-rank man, at the block's back
	ours._sim_soldier_pos[2] = AT + Vector2(-40, 0)   # a flank-file man
	var foe := _unit(1, AT + Vector2(-40 - 1.5 * r, 0))   # body to body with the flank man
	var behind := _unit(1, AT + Vector2(0, 40 + 2.5 * r))   # two radii and a half off the rear man
	ours._sim_touching_foe = PackedByteArray([1, 1, 1])   # stale marks the pass must clear
	SoldierTouch.mark([ours, foe, behind])
	assert_eq(ours._sim_touching_foe, PackedByteArray([0, 0, 1]),
		"the flank man touching a foe is marked, whatever the state of his block; no one else")
	assert_eq(foe._sim_touching_foe, PackedByteArray([1]), "and so is the foe he touches")
	assert_eq(behind._sim_touching_foe, PackedByteArray([0]), "a man past the two radii is not")


func test_touch_marks_a_cornered_router_standing_against_a_foe() -> void:
	var router := _unit(0, AT)
	router._rout()
	router._sim_flight_dir = PackedVector2Array([Vector2.ZERO])   # standing to fight
	var foe := _unit(1, AT + Vector2(router.soldier_body_radius(), 0))
	SoldierTouch.mark([router, foe])
	assert_eq(router._sim_touching_foe, PackedByteArray([1]), "a cornered router is marked")
	assert_eq(foe._sim_touching_foe, PackedByteArray([1]), "and, standing, his body holds the foe")
	assert_true(_pressed(foe), "in the press")
	router._sim_flight_dir[0] = Vector2.RIGHT   # running again
	SoldierTouch.mark([router, foe])
	assert_eq(foe._sim_touching_foe, PackedByteArray([0]), "running, his body holds no one")
	router._sim_flight_dir[0] = Vector2.ZERO
	router._sim_soldier_hp[0] = 0.0
	SoldierTouch.mark([router, foe])
	assert_eq(router._sim_touching_foe, PackedByteArray([0]), "a dead man touches no one")


func test_touch_leaves_a_unit_with_no_enemy_near_unmarked() -> void:
	var lone := _unit(0, AT)
	lone._sim_touching_foe = PackedByteArray([1])   # a stale mark
	var far := _unit(1, AT + Vector2(5000, 0))
	SoldierTouch.mark([lone, far])
	assert_true(lone._sim_touching_foe.is_empty(), "the stale mark is cleared")


func test_reap_trims_the_touching_marks_with_the_bodies() -> void:
	var u := _unit(0, AT, 3)
	u._sim_touching_foe = PackedByteArray([1, 0, 1])
	u._sim_soldier_hp[1] = 0.0
	SoldierMelee.reap(u, null)
	assert_eq(u._sim_touching_foe, PackedByteArray([1, 1]), "each survivor keeps his own mark")
