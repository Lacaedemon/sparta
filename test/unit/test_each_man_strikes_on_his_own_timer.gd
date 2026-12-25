extends GutTest
## Each man of a unit strikes once his own arm has recovered from his last blow and a foe stands in
## his reach, whatever the men beside him do (SoldierBlowReady, SoldierMelee.resolve_men).

const TICK: float = 1.0 / 60.0
const APART: float = 200.0   # lateral, so neither man of a pair reaches the other's foe


func before_each() -> void:
	Replay.rng.seed = 20081


## A unit of `n` men at `pos`, fighting, its men laid on `men` and their timers under way.
func _unit(uid: int, team: int, pos: Vector2, men: PackedVector2Array) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = men.size()
	add_child_autofree(u)
	u.uid = uid
	u.team = team
	u.position = pos
	u.facing = Vector2.DOWN if team == 0 else Vector2.UP
	u.state = Unit.State.FIGHTING
	u.tick_engaged(0.1)
	u.seed_sim_soldiers()
	u._sim_soldier_pos = men
	u._sim_soldier_hp.fill(1.0e6)   # no one falls, so every blow is one in the count
	SoldierBlowReady.tick(u, 0.0)
	return u


## Two of ours, and two foes: the first within our first man's reach, the second out of our second
## man's until a test moves him in.
func _two_a_side() -> Array[Unit]:
	var ours := _unit(1, 0, Vector2.ZERO, PackedVector2Array([Vector2.ZERO, Vector2(APART, 0)]))
	var near: float = 0.5 * ours.soldier_reach()
	var foes := _unit(2, 1, Vector2(0, near),
			PackedVector2Array([Vector2(0, near), Vector2(APART, 10.0 * near)]))
	return [ours, foes]


## The ticks, out of `n`, on which each of the two men of `ours` struck.
func _blows(ours: Unit, foes: Unit, n: int) -> Array[PackedInt32Array]:
	var by_man: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array()]
	for t in range(n):
		SoldierBlowReady.tick(ours, TICK)
		var struck := PackedInt32Array()
		SoldierMelee.resolve_men(ours, PackedInt32Array([0, 1]), [foes], PackedVector2Array(), PI,
				PackedInt32Array(), struck)
		for i in struck:
			by_man[i].push_back(t)
	return by_man


func test_a_man_strikes_as_his_foe_comes_in_reach_and_not_when_his_comrade_does() -> void:
	var pair: Array[Unit] = _two_a_side()
	var ours: Unit = pair[0]
	var foes: Unit = pair[1]
	var wait: int = ceili(SoldierBlowReady.interval(ours, 0) / TICK)
	var late: int = wait / 3
	var first: Array[PackedInt32Array] = _blows(ours, foes, late)
	assert_eq(first[0], PackedInt32Array([0]), "the first man strikes his foe at once, and once")
	assert_eq(first[1], PackedInt32Array(), "the second has no foe in reach yet")
	foes._sim_soldier_pos[1] = Vector2(APART, 0.5 * ours.soldier_reach())
	var then: Array[PackedInt32Array] = _blows(ours, foes, 2 * wait)
	assert_eq(then[1][0], 0, "the second strikes on the tick his foe comes in reach")
	assert_almost_eq(then[0][0], wait - late, 1, "the first when his own arm has recovered")
	assert_almost_eq(then[0][1] - then[0][0], wait, 1, "and again after his own interval")
	assert_almost_eq(then[1][1] - then[1][0], wait, 1, "as the second does after his")


func test_a_man_whose_arm_is_free_strikes_while_the_regiment_s_cadence_runs() -> void:
	var pair: Array[Unit] = _two_a_side()
	var ours: Unit = pair[0]
	ours.target_enemy = pair[1]
	ours._attack_cd = 0.5   # the regiment's own clock has not come round
	ours._sim_attack_cd = PackedFloat32Array([0.0, 0.4])
	ours._think(TICK)
	assert_eq(ours._struck_men, PackedInt32Array([0]), "he strikes the foe before him")
	assert_almost_eq(ours._sim_attack_cd[0], SoldierBlowReady.interval(ours, 0), 0.0001,
			"and waits out his interval")
	assert_almost_eq(ours._sim_attack_cd[1], 0.4, 0.0001, "his comrade's wait is untouched")
	assert_eq(ours._attack_cd, 0.5, "and so is the regiment's clock")


func test_a_regiment_with_no_men_to_strike_with_waits_for_its_own_cadence() -> void:
	var pair: Array[Unit] = _two_a_side()
	var ours: Unit = pair[0]
	var foes: Unit = pair[1]
	ours._sim_soldier_pos = PackedVector2Array()
	var draws: int = Replay.rng.state
	UnitCombat.strike(ours, foes, false)
	assert_eq(Replay.rng.state, draws, "the regiment formula throws no blow before its time")
	UnitCombat.strike(ours, foes, true)
	assert_ne(Replay.rng.state, draws, "and throws one when it comes round")


func test_a_cornered_runner_strikes_on_his_own_timer() -> void:
	var pair: Array[Unit] = _two_a_side()
	var foes: Unit = pair[1]
	var ours: Unit = pair[0]
	foes._rout()
	foes._sim_flight_dir = PackedVector2Array([Vector2.ZERO, Vector2.UP])   # the first is cornered
	foes._sim_attack_cd = PackedFloat32Array([0.3, 0.0])
	assert_false(SoldierBreakOut.fight(foes), "his arm has not recovered")
	SoldierBlowReady.tick(foes, 0.31)
	assert_true(SoldierBreakOut.fight(foes), "now it has")
	assert_gt(foes._sim_attack_cd[0], 0.0, "and he waits again")
	assert_eq(foes._sim_attack_cd[1], 0.0, "the man who runs has thrown no blow")


func test_a_pursuer_strikes_a_runner_on_his_own_timer() -> void:
	var pair: Array[Unit] = _two_a_side()
	var ours: Unit = pair[0]
	var foes: Unit = pair[1]
	foes._rout()
	foes._sim_soldier_pos[1] = Vector2(APART, 0.5 * ours.soldier_reach())
	ours._sim_attack_cd = PackedFloat32Array([0.3, 0.0])
	assert_eq(SoldierRoutReach.men_in_reach(ours, foes), PackedInt32Array([1]),
			"only the man whose arm is free strikes the runner before him")


func test_each_wait_stays_with_its_man_as_men_fall_and_join() -> void:
	var ours := _unit(1, 0, Vector2.ZERO,
			PackedVector2Array([Vector2.ZERO, Vector2(20, 0), Vector2(40, 0)]))
	var foes := _unit(2, 1, Vector2(0, 500), PackedVector2Array([Vector2(0, 500)]))
	ours._sim_attack_cd = PackedFloat32Array([0.1, 0.2, 0.3])
	ours._sim_soldier_hp[1] = 0.0
	SoldierMelee.reap(ours, foes)
	assert_eq(ours._sim_attack_cd, PackedFloat32Array([0.1, 0.3]), "the fallen man's goes with him")
	var other := _unit(3, 0, Vector2(100, 0), PackedVector2Array([Vector2(100, 0)]))
	other._sim_attack_cd = PackedFloat32Array([0.4])
	ours.append_soldier_bodies(other)
	assert_eq(ours._sim_attack_cd, PackedFloat32Array([0.1, 0.3, 0.4]),
			"a man who joins keeps his own")
	var twin := _unit(4, 0, Vector2.ZERO, PackedVector2Array([Vector2.ZERO]))
	twin.apply_snapshot_dict(ours.to_snapshot_dict())
	assert_eq(twin._sim_attack_cd, ours._sim_attack_cd, "and a seek restores them")


func test_the_interval_is_the_man_s_own_weapon_s_or_the_stance_s_if_longer() -> void:
	var ours := _unit(1, 0, Vector2.ZERO, PackedVector2Array([Vector2.ZERO, Vector2(20, 0)]))
	var own: float = LoadoutRegistry.weapon(ours._sim_soldier_weapon_id[0]).attack_interval_s
	assert_eq(SoldierBlowReady.interval(ours, 0), own)
	ours._sim_soldier_weapon_id[1] = 999999   # no such weapon
	assert_eq(SoldierBlowReady.interval(ours, 1), ours.melee_attack_interval())
	ours.order_mode = Unit.ORDER_PIN_DOWN
	assert_eq(SoldierBlowReady.interval(ours, 0), maxf(own, Unit.PIN_DOWN_ATTACK_INTERVAL))


func test_only_men_marked_near_a_foe_are_searched_while_the_marks_answer() -> void:
	var pair: Array[Unit] = _two_a_side()
	var ours: Unit = pair[0]
	var foes: Unit = pair[1]
	var none := PackedByteArray()
	assert_eq(SoldierBlowReady.marks(ours, [foes]), none, "not filled this frame")
	ManContact.mark([ours, foes])
	var marks: PackedByteArray = SoldierBlowReady.marks(ours, [foes])
	assert_eq(marks, PackedByteArray([ManContact.HELD, 0]), "one man has a foe near")
	assert_true(SoldierBlowReady.may_strike(ours, 0, marks))
	assert_false(SoldierBlowReady.may_strike(ours, 1, marks), "the other is not searched for one")
	assert_true(SoldierBlowReady.may_strike(ours, 1, none), "with no marks every man is")
	ours._sim_prone[0] = 1.0
	assert_false(SoldierBlowReady.may_strike(ours, 0, marks), "a felled man strikes no one")
	foes._contact_routed = true   # a runner is filed for no one
	assert_eq(SoldierBlowReady.marks(ours, [foes]), none, "nor do they answer for runners")
	foes._contact_routed = false
	ours._sim_in_reach.push_back(0)
	assert_eq(SoldierBlowReady.marks(ours, [foes]), none, "nor once a man has fallen")


func test_a_charge_is_kept_on_a_tick_no_man_strikes_until_the_regiment_s_cadence_comes_round() -> void:
	var pair: Array[Unit] = _two_a_side()
	var ours: Unit = pair[0]
	var foes: Unit = pair[1]
	var charge := Vector2(0, 80.0)
	foes._sim_soldier_pos[0] = Vector2(0, 10.0 * ours.soldier_reach())
	ours._approach_velocity = charge
	UnitCombat.strike(ours, foes, false)
	assert_eq(ours._approach_velocity, charge, "nobody struck, so the charge is still to come")
	UnitCombat.strike(ours, foes, true)
	assert_eq(ours._approach_velocity, Vector2.ZERO, "spent once the regiment's cadence comes round")
	ours._approach_velocity = charge
	foes._sim_soldier_pos[0] = Vector2(0, 0.5 * ours.soldier_reach())
	UnitCombat.strike(ours, foes, false)
	assert_eq(ours._approach_velocity, Vector2.ZERO, "and spent by the first blow it carries")
