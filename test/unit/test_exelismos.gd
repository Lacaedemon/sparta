extends GutTest
## A countermarch done by the men: whom each goes by, the ground each kind ends on, and what ends it.

const TICK: float = 1.0 / 60.0
const MAC := Unit.CountermarchVariant.MACEDONIAN
const LAC := Unit.CountermarchVariant.LACONIAN
const CHO := Unit.CountermarchVariant.CHORAL
const W := ExelismosPlan.WAITS
const P := ExelismosPlan.PASSES
const H := ExelismosPlan.HOME


func _block(men: int, files: int, mode: int = Unit.FORMATION_LOOSE) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = men
	add_child_autofree(u)
	u.facing = Vector2.DOWN
	u.frontage_override = files
	u.set_formation(mode)
	u.seed_sim_soldiers()
	u.formation_slots(men)   # deals the files
	u.write_down_ranks()
	return u


func _tick(u: Unit, ticks: int = 1) -> void:
	for _i in range(ticks):
		u._physics_process(TICK)
		u.step_sim_soldiers(TICK)
		SoldierBodies.couple(u, TICK)


## Run it out; the least gap between any two bodies met on the way, looked at every fifth tick.
func _run(u: Unit) -> float:
	var least: float = INF
	for t in range(3000):
		if u.current_order == null:
			break
		_tick(u)
		if t % 5 == 0:
			for i in range(u.soldiers):
				for j in range(i):
					least = minf(least, u._sim_soldier_pos[i].distance_to(u._sim_soldier_pos[j]))
	assert_null(u.current_order, "it is over")
	return least


## Everybody keeps his file and the man ahead of him, the leaders lead toward the old rear, and each
## kind ends on its own ground, with a short rear rank too.
func test_each_kind_ends_on_its_own_ground_with_every_man_behind_his_leader() -> void:
	for men in [24, 22]:
		for v in [MAC, LAC, CHO]:
			var u := _block(men, 6)
			var stood: PackedVector2Array = u._sim_soldier_pos.duplicate()
			var files: PackedInt32Array = u._sim_soldier_file.duplicate()
			var ranks: PackedInt32Array = u._sim_soldier_rank.duplicate()
			var pitch: float = u.rank_pitch_wu()
			var front: float = stood[0].y
			u.countermarch(v)
			var least: float = _run(u)
			var what: String = "%d men, %s" % [men, Unit.COUNTERMARCH_VARIANT_NAMES[v]]
			assert_gt(least, 2.0 * u.soldier_body_radius(), "%s: nobody walks into another" % what)
			assert_true(u.facing.is_equal_approx(Vector2.UP), "%s: the block faces its old rear" % what)
			var leads: float = {MAC: front, LAC: front - 6.0 * pitch, CHO: front - 3.0 * pitch}[v]
			for i in range(men):
				assert_almost_eq(u._sim_soldier_pos[i], Vector2(stood[i].x, leads + ranks[i] * pitch),
						Vector2(3, 3), "%s: man %d" % [what, i])
				assert_eq(u._sim_soldier_file[i], 5 - files[i], "%s: man %d counts from the new left" % [what, i])
				assert_eq(u._sim_soldier_rank[i], ranks[i], "%s: man %d keeps his rank" % [what, i])
				assert_true(u._sim_soldier_facing[i].is_equal_approx(Vector2.UP), "%s: he faces about" % what)
			assert_false(u._per_soldier_facing, "%s: the facings are the block's again" % what)


## Once it is over nobody has anywhere to go: the grid lies on the men.
func test_nobody_moves_after_it() -> void:
	for v in [MAC, LAC, CHO]:
		var u := _block(22, 6)
		u.countermarch(v)
		_run(u)
		var stood: PackedVector2Array = u._sim_soldier_pos.duplicate()
		_tick(u, 120)
		for i in range(u.soldiers):
			assert_lt(u._sim_soldier_pos[i].distance_to(stood[i]), 3.0, "man %d stays" % i)


func test_a_close_block_opens_first_and_a_block_one_deep_or_of_horse_keeps_the_old_way() -> void:
	var u := _block(24, 6, Unit.FORMATION_NORMAL)
	u.countermarch(CHO)
	assert_true(u._drill_opening, "a full close block too, since its men go through the intervals")
	u = _block(6, 6)
	assert_false(Exelismos.can(u, u.file_pitch_wu()), "nobody stands behind anybody")
	u = _block(24, 6)
	assert_true(Exelismos.can(u, u.file_pitch_wu()), "precondition")
	assert_false(Exelismos.can(u, 17.0), "two men do not pass in half of 17 wu")
	u.soldiers += 1
	assert_false(Exelismos.can(u, u.file_pitch_wu()), "a unit whose men are not built has nobody to send")
	u.soldiers -= 1
	u.is_cavalry = true
	assert_false(Exelismos.can(u, u.file_pitch_wu()), "horse keep no files")


## Broken off early the block fronts as it did; late, the way most of its men face by then.
func test_a_march_order_breaks_it_off() -> void:
	for late in [false, true]:
		var u := _block(24, 6)
		u.countermarch(LAC)
		while u._sim_soldier_facing.count(Vector2.UP) < (18 if late else 1):
			_tick(u)
		var order := Order.new_move(u.position + Vector2(300, 0))
		u.set_current_order(order)
		assert_true(u._exelismos.is_empty(), "it is broken off")
		assert_eq(u.facing, Vector2.UP if late else Vector2.DOWN, "which way it fronts")
		assert_eq(u.current_order, order, "and the march is taken")


func test_a_fight_breaks_it_off_and_nobody_drills_twice() -> void:
	var u := _block(24, 6)
	u.countermarch(CHO)
	_tick(u, 30)
	assert_false(u._can_drill(), "no other drill while it runs")
	assert_eq(DrillRefusal.words(u, "wheel"), "cannot wheel while still countermarching")
	u.state = Unit.State.FIGHTING
	_tick(u)
	assert_true(u._exelismos.is_empty(), "the men fight as they stand")
	assert_null(u.current_order, "and the order is done with")


func test_it_goes_on_from_a_snapshot() -> void:
	var u := _block(24, 6)
	u.countermarch(CHO)
	_tick(u, 200)
	var kept: Dictionary = u.to_snapshot_dict()
	var v := _block(24, 6)
	v.apply_snapshot_dict(kept)
	assert_eq(v._exelismos, u._exelismos, "what each man is at")
	kept["exelismos"]["at"].fill(H)
	assert_ne(kept["exelismos"]["at"], u._exelismos["at"], "the snapshot is a copy")


## A man falls: the man behind him goes by the man who stood ahead of him, and it goes on.
func test_a_man_falls_on_the_way() -> void:
	for v in [MAC, LAC, CHO]:
		for fallen in [0, 8, 20]:
			var u := _block(24, 6)
			u.countermarch(v)
			_tick(u, 200)
			u._sim_soldier_hp[fallen] = 0.0
			SoldierMelee.reap(u, null)
			assert_eq(u._exelismos["at"].size(), 23, "the lists go with the men")
			_run(u)
			assert_true(u.facing.is_equal_approx(Vector2.UP), "%s, man %d: it is done" % [v, fallen])


## With nobody able to move it ends, as nobody comes to his place any more.
func test_it_ends_when_the_way_is_barred() -> void:
	var u := _block(24, 6)
	u.countermarch(LAC)
	_tick(u, 30)
	var ticks: int = 0
	while not u._exelismos.is_empty() and ticks < 200:
		u._sim_body_vel.fill(Vector2.ZERO)
		ExelismosStep.step(u, TICK)
		ticks += 1
	assert_almost_eq(ticks, int(Exelismos.STUCK_S / TICK), 3, "after so long at a stand")


func test_a_block_whose_men_no_longer_match_ends_it() -> void:
	var u := _block(24, 6)
	u.countermarch(LAC)
	_tick(u, 30)
	u._exelismos["at"] = PackedByteArray([W])
	assert_false(Exelismos.refresh(u, 24), "no places to read")
	assert_true(ExelismosStep.turned(u).is_empty(), "nor who faces about")
	ExelismosStep.step(u, TICK)
	assert_true(u._exelismos.is_empty(), "it is over")


## One file of three, 10 deep between ranks, 4 broad: who sets out when.
func test_who_sets_out_when() -> void:
	var ahead := PackedInt32Array([-1, 0, 1])
	var closer := PackedInt32Array([2, 2, 2])
	var step := func(v: int, was: Array, deep: Array) -> Array:
		return Array(ExelismosPlan.phases(v, PackedByteArray(was), ahead, closer, PackedFloat32Array(deep), 0.0, 10.0, 4.0))
	assert_eq(step.call(MAC, [W, W, W], [0, 10, 20]), [H, P, W], "the leader stands, the next goes at once")
	assert_eq(step.call(MAC, [H, P, W], [0, 5, 20]), [H, P, P], "the third once the second has gone a man's breadth")
	assert_eq(step.call(MAC, [H, P, P], [0, -6, 4]), [H, H, P], "past the leader he goes to his place")
	assert_eq(step.call(LAC, [W, W, W], [0, 10, 20]), [P, W, H], "the leader goes, the closer keeps his ground")
	assert_eq(step.call(LAC, [P, W, H], [14, 10, 20]), [P, P, H], "each once the man ahead has gone by him")
	assert_eq(step.call(LAC, [P, P, H], [26, 15, 20]), [H, P, H], "past the closer he is clear of the file")
	assert_eq(step.call(CHO, [W, W, W], [0, 10, 20]), [P, W, W], "the leader goes round")
	assert_eq(step.call(CHO, [P, W, W], [9, 3, 13]), [P, W, W], "the front is not free yet")
	assert_eq(step.call(CHO, [P, W, W], [10, 3, 13]), [P, P, W], "the next goes round once it is")
	assert_eq(step.call(CHO, [P, P, W], [20, 10, 3]), [H, P, H], "the closer stays at the front")


func test_who_faces_about() -> void:
	var ahead := PackedInt32Array([-1, 0, 1])
	var deep := PackedFloat32Array([26, 15, 20])
	var about := func(v: int, at: Array) -> Array:
		return Array(ExelismosPlan.faces_about(v, PackedByteArray(at), ahead, deep))
	assert_eq(about.call(MAC, [H, P, W]), [1, 0, 0], "he goes on facing the front, and turns in his place")
	assert_eq(about.call(LAC, [H, P, H]), [1, 1, 0], "the closer turns once he is passed")
	assert_eq(about.call(CHO, [P, P, W]), [1, 1, 0], "whoever has gone round")
