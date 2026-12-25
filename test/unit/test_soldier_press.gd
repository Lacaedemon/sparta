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


var _tick_was: int = 0


func before_each() -> void:
	_tick_was = SoldierFlight.tick
	SoldierFlight.tick = 10   # the battle tick these tests run on


func after_each() -> void:
	SoldierFlight.tick = _tick_was


## As though `foe`'s melee picked `men` on the battle tick before this one.
func _fought_last_tick(foe: Unit, men: PackedInt32Array) -> void:
	foe._fighting_men = men
	foe._fighting_tick = SoldierFlight.tick - 1


## The foe's pick of this tick, as his own tick's end saves it (SoldierFightingMen.remember).
func _foe_runs_his_tick(foe: Unit) -> void:
	foe.target_enemy = _unit(0, AT + Vector2(5000, 0))
	foe.state = Unit.State.FIGHTING
	foe.engaged_soldier_indices(foe._sim_soldier_pos.size())
	SoldierFightingMen.remember(foe)


## As though routed `foe` ran its own tick on the battle tick before this one
## (SoldierFightingMen.remember_routed at its end).
func _routed_runs_last_tick(foe: Unit) -> void:
	SoldierFlight.tick -= 1
	SoldierFightingMen.remember_routed(foe)
	SoldierFlight.tick += 1


func test_a_foe_man_who_fought_last_tick_presses_a_man_within_his_reach() -> void:
	var ours := _unit(0, AT)
	var foe := _unit(1, AT + Vector2(0.5 * ours.soldier_reach(), 0))
	foe.target_enemy = _unit(0, AT + Vector2(5000, 0))
	foe.state = Unit.State.FIGHTING
	foe.engaged_soldier_indices(1)   # this tick's pick, which the press never reads
	assert_false(_pressed(ours), "this tick's pick is not what a man next to him sees")
	_fought_last_tick(foe, PackedInt32Array([0]))
	assert_true(_pressed(ours), "a foe man who fought last tick, within his reach, presses him")
	foe._sim_soldier_pos[0] = AT + Vector2(ours.soldier_reach() + 1.0, 0)
	assert_false(_pressed(ours), "past his reach he does not")


func test_the_press_reads_the_same_last_tick_whichever_unit_ran_first() -> void:
	var ours := _unit(0, AT)
	var foe := _unit(1, AT + Vector2(0.5 * ours.soldier_reach(), 0))
	_fought_last_tick(foe, PackedInt32Array([0]))
	var before: bool = _pressed(ours)   # our unit runs before the foe's this tick
	_foe_runs_his_tick(foe)   # the foe runs his tick: this tick's pick saved
	assert_eq(foe._fighting_tick, SoldierFlight.tick, "setup: the foe saved this tick's pick")
	var after: bool = _pressed(ours)   # our unit runs after the foe's
	assert_true(before, "setup: he fought last tick")
	assert_eq(after, before, "the press reads last tick's pick either way")
	_fought_last_tick(foe, PackedInt32Array())   # the foe did not fight last tick
	before = _pressed(ours)
	_foe_runs_his_tick(foe)   # but fights this one
	assert_false(before, "setup: nobody fought last tick")
	assert_eq(_pressed(ours), before, "this tick's pick waits for the next tick either way")
	SoldierFlight.tick += 1
	assert_true(_pressed(ours), "and on the next tick it is last tick's")


func test_a_foe_body_touching_his_own_presses_him() -> void:
	var ours := _unit(0, AT)
	_unit(1, AT + Vector2(ours.soldier_body_radius(), 0))
	assert_false(_pressed(ours), "unmarked, nothing presses him")
	ours._sim_touching_foe = PackedByteArray([1])   # as SoldierTouch marks him
	assert_true(_pressed(ours), "a foe body against his own, whatever its block does")


func test_a_running_man_presses_no_one() -> void:
	var ours := _unit(0, AT)
	var foe := _unit(1, AT + Vector2(0.5 * ours.soldier_reach(), 0))
	foe._sim_flight_dir = PackedVector2Array([Vector2.RIGHT])
	_routed_runs_last_tick(foe)
	assert_false(_pressed(ours), "running, he fights no one")
	foe._sim_flight_dir[0] = Vector2.ZERO
	_routed_runs_last_tick(foe)
	assert_true(_pressed(ours), "standing his ground, cornered, he does")
	foe._sim_soldier_hp[0] = 0.0
	assert_false(_pressed(ours), "a dead man presses no one")


func test_a_cut_router_who_cuts_down_the_foe_in_his_way_is_saved_as_fighting() -> void:
	var ours := _unit(0, AT)
	ours.add_to_group("units")
	ours._sim_soldier_hp[0] = 0.001   # one blow fells him
	var foe := _unit(1, AT + Vector2(0.5 * ours.soldier_reach(), 0))
	foe._rout()
	foe.cornered = SoldierBreakOut.Mode.CUT
	foe._sim_flight_dir = PackedVector2Array([Vector2.LEFT])   # forcing his way out, at our man
	foe._sim_is_cornered = PackedByteArray([1])
	for _blow in range(60):   # his own ticks, each with a blow due, until one lands
		foe._attack_cd = 0.0
		foe._sim_attack_cd.fill(0.0)
		foe._physics_process(1.0 / 60.0)   # he strikes, and his fighting men are saved
		if ours._sim_soldier_pos.is_empty():
			break
	assert_true(ours._sim_soldier_pos.is_empty(), "setup: his blow cut our man down")
	assert_eq(foe._fighting_men, PackedInt32Array([0]), "he fought on the tick he cut him down")


func test_a_cut_router_forcing_his_way_out_at_a_foe_presses_him() -> void:
	var ours := _unit(0, AT)
	ours.add_to_group("units")
	var foe := _unit(1, AT + Vector2(0.5 * ours.soldier_reach(), 0))
	foe.cornered = SoldierBreakOut.Mode.CUT
	foe._sim_flight_dir = PackedVector2Array([Vector2.LEFT])   # forcing his way out, at our man
	foe._sim_is_cornered = PackedByteArray([1])
	_routed_runs_last_tick(foe)
	assert_true(_pressed(ours), "he strikes the man in his way, so that man is in the press")
	foe._sim_flight_dir[0] = Vector2.RIGHT   # running away from him
	_routed_runs_last_tick(foe)
	assert_false(_pressed(ours), "a man who only runs presses no one")


func test_the_fighting_men_buffers_survive_a_snapshot_and_answer_alike() -> void:
	var ours := _unit(0, AT)
	var foe := _unit(1, AT + Vector2(0.5 * ours.soldier_reach(), 0))
	_fought_last_tick(foe, PackedInt32Array([0]))
	_foe_runs_his_tick(foe)   # both buffers hold a pick
	var before: bool = _pressed(ours)
	var d: Dictionary = foe.to_snapshot_dict()
	remove_child(foe)
	foe.queue_free()
	var restored := _unit(1, AT + Vector2(0.5 * ours.soldier_reach(), 0))
	restored.apply_snapshot_dict(d)
	assert_eq(restored._fighting_men_prev, PackedInt32Array([0]), "last tick's pick is restored")
	assert_eq(restored._fighting_tick, SoldierFlight.tick, "with the tick it was saved on")
	assert_true(before, "setup: he was in the press")
	assert_eq(_pressed(ours), before, "and the press answers as before the restore")


## An engaged 4-man unit whose front was noted as the units began to act this frame, with men 0, 1
## and 2 in it.
func _engaged_with_front() -> Unit:
	var u := _unit(0, AT, 4)
	u.state = Unit.State.FIGHTING
	SoldierFightingMen.note_fronts([u])
	u._front_at_act = PackedInt32Array([0, 1, 2])
	return u


func test_a_reap_before_or_after_the_pick_is_saved_leaves_the_same_men() -> void:
	var before := _engaged_with_front()
	assert_true(before.is_engaged(), "setup: the unit is engaged")
	before._sim_soldier_hp[1] = 0.0
	SoldierMelee.reap(before, null)   # a foe earlier in tree order cuts man 1 down
	SoldierFightingMen.remember(before)
	assert_eq(before._fighting_men, PackedInt32Array([0, 1]),
			"the front noted this frame, the fallen man dropped and man 2 shifted down to 1")
	var after := _engaged_with_front()
	SoldierFightingMen.remember(after)
	after._sim_soldier_hp[1] = 0.0
	SoldierMelee.reap(after, null)   # a foe later in tree order cuts man 1 down
	assert_eq(after._fighting_men, before._fighting_men,
			"whichever unit runs first, the same men are saved: no man left is promoted")


func test_no_man_strikes_from_a_fallen_man_s_place_on_the_tick_he_fell() -> void:
	var u := _deep_engaged()
	SoldierFightingMen.note_fronts([u])
	var front: PackedInt32Array = u._front_at_act.duplicate()
	assert_lt(front.size(), 8, "setup: men stand behind the front")
	var stood: PackedVector2Array = u._sim_soldier_pos.duplicate()
	var struck_first: Array = Array(front).map(func(i: int) -> Vector2: return stood[i])
	var fallen: int = front[0]
	struck_first.erase(stood[fallen])
	u._sim_soldier_hp[fallen] = 0.0
	SoldierMelee.reap(u, null)   # a foe earlier in tree order cuts him down before his unit strikes
	assert_eq(u._sim_soldier_pos.size(), 7, "setup: he is out of the arrays")
	var strikers: PackedInt32Array = u.engaged_soldier_indices(7)
	assert_eq(Array(strikers).map(func(i: int) -> Vector2: return u._sim_soldier_pos[i]), struck_first,
			"the men who strike are the noted front less the fallen man, and no man from behind")
	SoldierFightingMen.remember(u)
	assert_eq(u._fighting_men, strikers, "and they are the men saved as fighting")


func test_a_unit_that_closed_after_the_fronts_were_noted_saves_its_engaged_front() -> void:
	var u := _unit(0, AT, 4)
	u.state = Unit.State.MOVING
	SoldierFightingMen.note_fronts([u])   # not engaged as the units began to act
	u.state = Unit.State.FIGHTING   # later this frame its tick brings it into contact
	var front: PackedInt32Array = u.engaged_soldier_indices(4, false)
	SoldierFightingMen.remember(u)
	assert_false(front.is_empty(), "setup: engaged, it has a front")
	assert_eq(u._fighting_men, front, "the men of its engaged front are saved")


func test_a_foe_reading_the_front_between_two_reaps_does_not_change_the_pick() -> void:
	var u := _engaged_with_front()
	u._sim_soldier_hp[1] = 0.0
	SoldierMelee.reap(u, null)   # one foe cuts man 1 down
	u.engaged_soldier_indices(u._sim_soldier_pos.size())   # a foe's check reads the 3 men left
	u._sim_soldier_hp[0] = 0.0
	SoldierMelee.reap(u, null)   # another foe cuts man 0 down
	SoldierFightingMen.remember(u)
	assert_eq(u._fighting_men, PackedInt32Array([0]),
			"each fallen man is dropped once, and no man left is promoted")


## An engaged 8-man block two files wide.
func _deep_engaged() -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = 8
	u.frontage_override = 2
	add_child_autofree(u)
	u.position = AT
	u.seed_sim_soldiers()
	u.state = Unit.State.FIGHTING
	return u


func test_the_front_noted_at_the_soldier_tick_is_struck_with_and_saved_after_a_seek() -> void:
	var played := _deep_engaged()
	SoldierFightingMen.note_fronts([played])   # the soldier tick, before the bodies step
	var front: PackedInt32Array = played._front_at_act.duplicate()
	assert_lt(front.size(), 8, "setup: men stand behind the front")
	var rear: int = 7
	assert_false(front.has(rear), "setup: the last man stands behind it")
	played._sim_soldier_pos[rear] = played._sim_soldier_pos[front[0]]   # the step jostles him up
	var restored := _deep_engaged()   # a seek restores it here, its read caches empty
	restored.apply_snapshot_dict(played.to_snapshot_dict())
	assert_ne(restored.engaged_soldier_indices(8, false), front, "setup: a fresh read differs")
	for u: Unit in [played, restored]:
		assert_eq(u.engaged_soldier_indices(8), front, "its melee strikes with the noted front")
		SoldierFightingMen.remember(u)
	assert_eq(played._fighting_men, front, "and saves the men who struck, not the man jostled up")
	assert_eq(restored._fighting_men, front, "as the restored unit does")


func test_reap_shifts_both_fighting_men_buffers_with_the_bodies() -> void:
	var u := _unit(0, AT, 3)
	u._fighting_men = PackedInt32Array([0, 1, 2])
	u._fighting_men_prev = PackedInt32Array([1, 2])
	u._sim_soldier_hp[1] = 0.0
	SoldierMelee.reap(u, null)
	assert_eq(u._fighting_men, PackedInt32Array([0, 1]), "the fallen man drops, the next steps down")
	assert_eq(u._fighting_men_prev, PackedInt32Array([1]), "in last tick's pick as well")


func test_reap_keeps_each_routed_survivor_s_own_facing() -> void:
	var u := _unit(0, AT, 3)
	u._rout()
	u._sim_flight_dir = PackedVector2Array([Vector2.UP, Vector2.ZERO, Vector2.LEFT])
	u._sim_soldier_facing = PackedVector2Array([Vector2.UP, Vector2.RIGHT, Vector2.LEFT])
	u._sim_soldier_hp[0] = 0.0
	SoldierMelee.reap(u, null)
	assert_eq(u._sim_soldier_facing, PackedVector2Array([Vector2.RIGHT, Vector2.LEFT]),
			"the fallen runner's facing goes with him; each survivor keeps his own")


func test_reap_keeps_each_chasing_rider_s_own_facing() -> void:
	var u := _unit(1, AT, 3)
	u._sim_chase_dir = PackedVector2Array([Vector2.UP, Vector2.RIGHT, Vector2.LEFT])
	u._sim_soldier_facing = PackedVector2Array([Vector2.UP, Vector2.RIGHT, Vector2.LEFT])
	u._sim_soldier_hp[0] = 0.0
	SoldierMelee.reap(u, null)
	assert_eq(u._sim_soldier_facing, PackedVector2Array([Vector2.RIGHT, Vector2.LEFT]),
			"the fallen rider's facing goes with him; each rider still riding keeps his own")


func test_reap_keeps_each_man_pulling_up_his_own_facing() -> void:
	var u := _unit(0, AT, 3)
	u._sim_pulling_up = PackedByteArray([1, 0, 1])
	u._sim_soldier_facing = PackedVector2Array([Vector2.UP, Vector2.RIGHT, Vector2.LEFT])
	u._sim_soldier_hp[0] = 0.0
	SoldierMelee.reap(u, null)
	assert_eq(u._sim_soldier_facing, PackedVector2Array([Vector2.RIGHT, Vector2.LEFT]),
			"the fallen man's facing goes with him; each man pulling up keeps his own")


func test_a_man_of_a_formed_unit_keeps_his_own_facing_when_a_comrade_falls() -> void:
	var u := _unit(0, AT, 3)
	u._sim_soldier_facing = PackedVector2Array([Vector2.UP, Vector2.RIGHT, Vector2.LEFT])
	u._sim_soldier_hp[0] = 0.0
	SoldierMelee.reap(u, null)
	assert_eq(u._sim_soldier_facing, PackedVector2Array([Vector2.RIGHT, Vector2.LEFT]),
			"whoever reads a facing before the next step reads the man's own")


func test_touch_marks_every_man_whose_body_touches_a_foe_wherever_he_stands() -> void:
	var ours := _unit(0, AT, 3)
	var r: float = ours.soldier_body_radius()
	ours._sim_soldier_pos[1] = AT + Vector2(0, 40)   # a rear-rank man, at the block's back
	ours._sim_soldier_pos[2] = AT + Vector2(-40, 0)   # a flank-file man
	var foe := _unit(1, AT + Vector2(-40 - 1.5 * r, 0))   # body to body with the flank man
	var behind := _unit(1, AT + Vector2(0, 40 + 2.5 * r))   # two radii and a half off the rear man
	ours._sim_touching_foe = PackedByteArray([1, 1, 1])   # stale marks the pass must clear
	SoldierTouch.mark([ours, foe, behind])
	assert_eq(SoldierTouch.marks(ours), PackedByteArray([0, 0, 1]),
		"the flank man touching a foe is marked, whatever the state of his block; no one else")
	assert_eq(SoldierTouch.marks(foe), PackedByteArray([1]), "and so is the foe he touches")
	assert_false(SoldierTouch.marks(behind).has(1), "a man past the two radii is not")


func test_touch_marks_a_cornered_router_standing_against_a_foe() -> void:
	var router := _unit(0, AT)
	router._rout()
	router._sim_flight_dir = PackedVector2Array([Vector2.ZERO])   # standing to fight
	var foe := _unit(1, AT + Vector2(router.soldier_body_radius(), 0))
	SoldierTouch.mark([router, foe])
	assert_eq(SoldierTouch.marks(router), PackedByteArray([1]), "a cornered router is marked")
	assert_eq(SoldierTouch.marks(foe), PackedByteArray([1]), "and, standing, his body holds the foe")
	assert_true(_pressed(foe), "in the press")
	router._sim_flight_dir[0] = Vector2.RIGHT   # running again
	SoldierTouch.mark([router, foe])
	assert_eq(SoldierTouch.marks(foe), PackedByteArray([0]), "running, his body holds no one")
	router._sim_flight_dir[0] = Vector2.ZERO
	router._sim_soldier_hp[0] = 0.0
	SoldierTouch.mark([router, foe])
	assert_eq(SoldierTouch.marks(router), PackedByteArray([0]), "a dead man touches no one")


func test_touch_files_a_man_just_routed_as_a_runner() -> void:
	var router := _unit(0, AT)
	router._rout()
	assert_true(router._sim_flight_dir.is_empty(), "setup: he has chosen no way yet")
	var foe := _unit(1, AT + Vector2(router.soldier_body_radius(), 0))   # beside him, not in his way
	SoldierTouch.mark([router, foe])
	assert_eq(SoldierTouch.marks(foe), PackedByteArray([0]),
			"running for his refuge, as he will this step, his body holds no one")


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
