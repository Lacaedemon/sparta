extends GutTest
## Phase 4b (see docs/combat-model.md): per-soldier melee resolution -- the first
## gameplay change. Engaged front-rank soldiers strike the nearest enemy soldier
## within reach, rolling the model's opposed land contest; hits wound a per-soldier
## health pool and a soldier at 0 health dies, re-packing the formation. These pin
## the behaviours that must emerge: casualties accrue, a longer reach lets a soldier
## hit foes who can't hit back (#240), deaths compact the arrays, and the whole pass
## is replay-deterministic.

const SEED: int = 1234567

func _unit(uid: int, team: int, n: int, pos: Vector2, face: Vector2, spear: bool) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = n
	add_child_autofree(u)            # _ready() sets soldiers = max_soldiers, joins groups
	u.uid = uid
	u.team = team
	u.position = pos
	u.facing = face
	u.training = 0.5
	# file_major_reform defaults true, and _files()'s aspect-ratio ceiling gives even a
	# 1-soldier unit more than one file -- under file_major_reform its lone soldier centres
	# on the FULL (multi-file) frontage rather than at exactly `position`, adding a lateral
	# offset these geometry-sensitive tests (reach, wound scale, knockback direction) don't
	# expect. Row-major (the pre-existing behavior) keeps the fixture's simple, centred
	# single-soldier geometry -- set before seed_sim_soldiers() so it takes effect at seed time.
	u.file_major_reform = false
	if spear:
		u.anti_cavalry = true        # spearman profile
		u.attack_range = 48.0        # long reach (#233: 2.4 m * 20)
	else:
		u.attack_range = 26.0        # sword/infantry reach (1.3 m * 20)
	u.state = Unit.State.FIGHTING
	u.tick_engaged(0.1)              # latch is_engaged() true
	u.seed_sim_soldiers()            # seed bodies + full health
	return u


func before_each() -> void:
	Replay.rng.seed = SEED           # deterministic draws for every test


# --- casualties accrue --------------------------------------------------------

func test_melee_inflicts_casualties() -> void:
	var a := _unit(1, 0, 12, Vector2(0, 0), Vector2.DOWN, false)
	var b := _unit(2, 1, 12, Vector2(0, 10), Vector2.UP, false)   # close: front ranks in reach
	var before: int = b.soldiers
	for _k in range(80):
		a.resolve_soldier_melee(b)
	assert_lt(b.soldiers, before, "the defender takes per-soldier casualties")


func test_health_accumulates_before_a_death() -> void:
	# A single exchange wounds without (necessarily) killing: health drops but the
	# soldier lives until the pool is spent.
	var a := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	var b := _unit(2, 1, 1, Vector2(0, 6), Vector2.UP, false)
	var full: float = b._sim_soldier_hp[0]
	# Step until the first wound lands (deterministic seed; bounded loop).
	var rounds: int = 0
	while b.soldiers == 1 and b._sim_soldier_hp[0] >= full and rounds < 50:
		a.resolve_soldier_melee(b)
		rounds += 1
	assert_true(b.soldiers == 1 and b._sim_soldier_hp[0] < full,
		"a wound reduces health while the soldier fights on (cumulative damage)")


# --- reach standoff (#240) ----------------------------------------------------

func test_spear_reach_outranges_the_sword() -> void:
	# One spearman (reach 48) and one swordsman (reach 26), 35 apart: the spear
	# reaches the sword, the sword cannot reach back. The swordsman should die; the
	# spearman should take no wounds at all.
	var spear := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, true)
	var sword := _unit(2, 1, 1, Vector2(0, 35), Vector2.UP, false)
	var spear_full: float = spear._sim_soldier_hp[0]
	for _k in range(300):
		spear.resolve_soldier_melee(sword)   # in reach (35 < 48)
		sword.resolve_soldier_melee(spear)   # out of reach (35 > 26): no target
	assert_eq(spear.soldiers, 1, "the sword never reaches the spearman (#240)")
	assert_almost_eq(spear._sim_soldier_hp[0], spear_full, 0.001,
		"the spearman takes no wounds at all")
	assert_eq(sword.soldiers, 0, "the spear's reach kills the swordsman")


func test_equal_reach_both_take_losses() -> void:
	# Control: same reach, both in range -> both bleed (the asymmetry above is reach,
	# not some quirk of the setup).
	var a := _unit(1, 0, 12, Vector2(0, 0), Vector2.DOWN, false)
	var b := _unit(2, 1, 12, Vector2(0, 10), Vector2.UP, false)
	for _k in range(80):
		a.resolve_soldier_melee(b)
		b.resolve_soldier_melee(a)
	assert_lt(a.soldiers, a.max_soldiers, "equal reach: attacker also takes losses")
	assert_lt(b.soldiers, b.max_soldiers, "equal reach: defender takes losses")


# --- formation melee factors flow through the per-soldier path ----------------
# These drive the DOMINANT engaged-melee path (resolve_soldier_melee), not just the
# factor methods in isolation, so the shielded-stance melee effects can't be dead code.

## Total wounds dealt to a single defender over `rounds` cadences, WITHOUT killing it:
## the drop in its lone soldier's health pool. A single pair never compacts (no death),
## so the health delta is a clean, saturation-free measure of melee output. Returns the
## health lost. Asserts the defender survived so the comparison stays meaningful.
func _wounds_over(attacker: Unit, defender: Unit, rounds: int) -> float:
	var full: float = defender._sim_soldier_hp[0]
	for _k in range(rounds):
		attacker.resolve_soldier_melee(defender)
	assert_eq(defender.soldiers, 1, "the lone defender must survive for a clean wound measure")
	return full - defender._sim_soldier_hp[0]


func test_testudo_attacker_inflicts_fewer_wounds_via_soldier_path() -> void:
	# Same seed, same geometry: a TESTUDO attacker (head-down, weak melee) wounds a lone
	# defender LESS over the per-soldier cadence than a normal-formation attacker does.
	Replay.rng.seed = SEED
	var a_norm := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	var d_norm := _unit(2, 1, 1, Vector2(0, 10), Vector2.UP, false)
	var normal_wounds: float = _wounds_over(a_norm, d_norm, 10)
	a_norm.free()
	d_norm.free()

	Replay.rng.seed = SEED
	var a_test := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	a_test.set_formation(Unit.FORMATION_TESTUDO)
	var d_test := _unit(2, 1, 1, Vector2(0, 10), Vector2.UP, false)
	var testudo_wounds: float = _wounds_over(a_test, d_test, 10)

	assert_gt(normal_wounds, 0.0, "the normal attacker lands wounds (sanity)")
	assert_lt(testudo_wounds, normal_wounds,
		"a testudo attacker wounds less over the per-soldier melee path (weak melee)")
	assert_almost_eq(testudo_wounds, normal_wounds * (1.0 - Unit.TESTUDO_MELEE_PENALTY),
		0.001, "by exactly the testudo melee penalty")


func test_shield_wall_defender_takes_fewer_frontal_wounds_via_soldier_path() -> void:
	# A SHIELD_WALL defender, struck head-on, takes FEWER wounds over the per-soldier
	# cadence than a normal-formation defender under identical seed and geometry.
	Replay.rng.seed = SEED
	var a_norm := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	var d_norm := _unit(2, 1, 1, Vector2(0, 10), Vector2.UP, false)   # faces UP -> toward the attacker
	var normal_wounds: float = _wounds_over(a_norm, d_norm, 10)
	a_norm.free()
	d_norm.free()

	Replay.rng.seed = SEED
	var a_wall := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	var d_wall := _unit(2, 1, 1, Vector2(0, 10), Vector2.UP, false)
	d_wall.set_formation(Unit.FORMATION_SHIELD_WALL)
	var wall_wounds: float = _wounds_over(a_wall, d_wall, 10)

	assert_gt(normal_wounds, 0.0, "the normal defender takes wounds (sanity)")
	assert_lt(wall_wounds, normal_wounds,
		"a frontal shield wall takes fewer wounds over the per-soldier melee path")
	assert_almost_eq(wall_wounds, normal_wounds * (1.0 - Unit.SHIELD_WALL_MELEE_DEFENSE),
		0.001, "by exactly the shield wall's frontal melee defense")


func test_square_attacker_inflicts_fewer_wounds_via_soldier_path() -> void:
	# The anti-cavalry square's offence penalty (formation_attack_factor) must flow
	# into the per-soldier melee path (SoldierMelee.resolve's wound_scale), not just
	# the regiment-formula path (UnitCombat.strike) -- a squared attacker hunkers to
	# defend all around, so it hits softer here too.
	Replay.rng.seed = SEED
	var a_norm := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	var d_norm := _unit(2, 1, 1, Vector2(0, 10), Vector2.UP, false)
	var normal_wounds: float = _wounds_over(a_norm, d_norm, 10)
	a_norm.free()
	d_norm.free()

	Replay.rng.seed = SEED
	var a_square := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	a_square.set_formation(Unit.FORMATION_SQUARE)
	var d_square := _unit(2, 1, 1, Vector2(0, 10), Vector2.UP, false)
	var square_wounds: float = _wounds_over(a_square, d_square, 10)

	assert_gt(normal_wounds, 0.0, "the normal attacker lands wounds (sanity)")
	assert_lt(square_wounds, normal_wounds,
		"a squared attacker wounds less over the per-soldier melee path (offence penalty)")
	assert_almost_eq(square_wounds, normal_wounds * Unit.SQUARE_ATTACK_FACTOR,
		0.001, "by exactly the square's offence factor")


# --- SoldierEncirclement's per-soldier "broken" override -----------------------

func test_broken_defender_loses_the_shield_wall_frontal_defense_bonus() -> void:
	# An individually broken SHIELD_WALL defender (SoldierEncirclement._sim_soldier_broken)
	# fights as an unmodified individual: its frontal melee defense bonus is gone, so it
	# takes the SAME wounds as a normal-formation defender under identical seed/geometry --
	# not merely fewer than an intact wall (that's the pre-existing test above), the FULL
	# baseline amount.
	Replay.rng.seed = SEED
	var a_norm := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	var d_norm := _unit(2, 1, 1, Vector2(0, 10), Vector2.UP, false)
	var normal_wounds: float = _wounds_over(a_norm, d_norm, 10)
	a_norm.free()
	d_norm.free()

	Replay.rng.seed = SEED
	var a_wall := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	var d_wall := _unit(2, 1, 1, Vector2(0, 10), Vector2.UP, false)
	d_wall.set_formation(Unit.FORMATION_SHIELD_WALL)
	d_wall._sim_soldier_broken[0] = 1   # this specific soldier has broken from the wall
	var broken_wounds: float = _wounds_over(a_wall, d_wall, 10)

	assert_gt(normal_wounds, 0.0, "the normal defender takes wounds (sanity)")
	assert_almost_eq(broken_wounds, normal_wounds, 0.001,
		"a broken soldier's shield-wall bonus is gone -- it takes exactly the unmodified baseline wound")


func test_broken_attacker_loses_the_testudo_melee_penalty() -> void:
	# An individually broken TESTUDO attacker no longer suffers the "head-down, can barely
	# swing" penalty -- it wounds at the full baseline rate, not the reduced testudo rate.
	Replay.rng.seed = SEED
	var a_norm := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	var d_norm := _unit(2, 1, 1, Vector2(0, 10), Vector2.UP, false)
	var normal_wounds: float = _wounds_over(a_norm, d_norm, 10)
	a_norm.free()
	d_norm.free()

	Replay.rng.seed = SEED
	var a_test := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	a_test.set_formation(Unit.FORMATION_TESTUDO)
	a_test._sim_soldier_broken[0] = 1   # this specific soldier has broken from the roof-lock
	var d_test := _unit(2, 1, 1, Vector2(0, 10), Vector2.UP, false)
	var broken_wounds: float = _wounds_over(a_test, d_test, 10)

	assert_gt(normal_wounds, 0.0, "the normal attacker lands wounds (sanity)")
	assert_almost_eq(broken_wounds, normal_wounds, 0.001,
		"a broken testudo soldier fights at the full unmodified rate, not the testudo penalty")


func test_broken_flag_has_no_effect_on_square_attack_factor() -> void:
	# formation_attack_factor (SQUARE/SCHILTRON's own offence penalty) is hoisted out of the
	# per-strike broken check in SoldierMelee.resolve because SoldierEncirclement never marks
	# a SQUARE/SCHILTRON soldier broken in the first place (Unit.breaks_under_encirclement
	# excludes them) -- but even if some OTHER caller forced the flag directly, as here, the
	# square offence penalty still applies unchanged: only formation_melee_attack_factor and
	# melee_defense_factor vary per soldier.
	Replay.rng.seed = SEED
	var a_square := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	a_square.set_formation(Unit.FORMATION_SQUARE)
	var d_square := _unit(2, 1, 1, Vector2(0, 10), Vector2.UP, false)
	var square_wounds: float = _wounds_over(a_square, d_square, 10)
	a_square.free()
	d_square.free()

	Replay.rng.seed = SEED
	var a_square_broken := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	a_square_broken.set_formation(Unit.FORMATION_SQUARE)
	a_square_broken._sim_soldier_broken[0] = 1
	var d_square_broken := _unit(2, 1, 1, Vector2(0, 10), Vector2.UP, false)
	var square_broken_wounds: float = _wounds_over(a_square_broken, d_square_broken, 10)

	assert_almost_eq(square_broken_wounds, square_wounds, 0.001,
		"formation_attack_factor is unaffected by the broken flag -- it's SQUARE/SCHILTRON's own penalty")


func test_schiltron_attacker_inflicts_fewer_wounds_than_orbis_via_soldier_path() -> void:
	# Schiltron pays a DEEPER offence penalty than orbis for its harder charge brace --
	# this must hold in the per-soldier path too, not just formation_attack_factor()
	# in isolation.
	Replay.rng.seed = SEED
	var a_orbis := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	a_orbis.set_formation(Unit.FORMATION_SQUARE)
	var d_orbis := _unit(2, 1, 1, Vector2(0, 10), Vector2.UP, false)
	var orbis_wounds: float = _wounds_over(a_orbis, d_orbis, 10)
	a_orbis.free()
	d_orbis.free()

	Replay.rng.seed = SEED
	var a_schiltron := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	a_schiltron.set_formation(Unit.FORMATION_SCHILTRON)
	var d_schiltron := _unit(2, 1, 1, Vector2(0, 10), Vector2.UP, false)
	var schiltron_wounds: float = _wounds_over(a_schiltron, d_schiltron, 10)

	assert_gt(orbis_wounds, 0.0, "the orbis attacker lands wounds (sanity)")
	assert_lt(schiltron_wounds, orbis_wounds,
		"a schiltron attacker wounds less than an orbis attacker over the per-soldier path")
	assert_almost_eq(schiltron_wounds, orbis_wounds * (Unit.SCHILTRON_ATTACK_FACTOR / Unit.SQUARE_ATTACK_FACTOR),
		0.001, "by exactly the ratio between the two variants' offence factors")


# --- deaths compact the arrays ------------------------------------------------

func test_death_compacts_the_body_arrays() -> void:
	var a := _unit(1, 0, 12, Vector2(0, 0), Vector2.DOWN, false)
	var b := _unit(2, 1, 12, Vector2(0, 10), Vector2.UP, false)
	for _k in range(120):
		a.resolve_soldier_melee(b)
	assert_lt(b.soldiers, 12, "some defenders died")
	assert_eq(b._sim_soldier_pos.size(), b.soldiers, "positions track the live count")
	assert_eq(b._sim_soldier_hp.size(), b.soldiers, "health pool tracks it too")
	assert_eq(b._sim_body_vel.size(), b.soldiers, "velocities track it too")
	assert_eq(b._sim_prone.size(), b.soldiers, "prone timers track it too")


# --- determinism --------------------------------------------------------------

func _run_casualties() -> int:
	var a := _unit(1, 0, 12, Vector2(0, 0), Vector2.DOWN, false)
	var b := _unit(2, 1, 12, Vector2(0, 10), Vector2.UP, false)
	for _k in range(80):
		a.resolve_soldier_melee(b)
	return b.soldiers


func test_melee_is_deterministic() -> void:
	Replay.rng.seed = SEED
	var first: int = _run_casualties()
	Replay.rng.seed = SEED
	var second: int = _run_casualties()
	assert_eq(first, second, "same seed + same orders reproduce the same casualties")


# --- knockback: the enemy collision response ----------------------------------

func test_in_reach_strike_shoves_the_defender_away() -> void:
	# Attacker at the origin facing down; unbraced defender just ahead, in reach. A moderate
	# charge (the attacker's own speed) guarantees the surviving impulse clears the RESTING defender's
	# static-friction threshold (SoldierCollision.overcomes_static_friction, wired into this
	# path) even for the weakest (turned-aside) blow -- without a charge, a defended blow at
	# mass 1 / brace 0 is BELOW that threshold and would (correctly) leave a resting body
	# untouched; see test_tiny_impulse_leaves_a_resting_unbraced_defender_still below for that
	# case. The defender is set to skirmish so it isn't braced (a braced lone infantry man
	# absorbs normal blows below J_cap). Health is pinned high so the one strike can't kill and
	# reap the body before we read it.
	var a := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	var closing: float = 150.0
	a._sim_body_vel.fill(Vector2(0, closing))
	var b := _unit(2, 1, 1, Vector2(0, 6), Vector2.UP, false)
	b.order_mode = Unit.ORDER_SKIRMISH   # unbraced: pure knockback with no absorption
	b._sim_soldier_hp[0] = 9999.0
	a.resolve_soldier_melee(b)
	# Infantry attacker (lethality 1) vs infantry defender (mass 1), with the charge above: the
	# minimum (turned-aside) impulse is the floor every in-reach strike clears -- and, with this
	# charge, clears the static-friction threshold too (checked below). Under the bidirectional
	# Newton's-laws split (SoldierCollision.bidirectional_impulse), the defender receives only
	# its SHARE of that impulse -- weighted by the ATTACKER's effective mass over the total
	# effective mass of both bodies -- since the rest goes to the attacker's own recoil. The
	# attacker here is engaged and not skirmishing, so it's at the merely-engaged baseline
	# brace (soldier_brace() == Unit.BRACE_BASELINE_ENGAGED -- not fully set, since it was
	# never given an explicit ORDER_BRACE to settle into); the defender is unbraced (skirmish).
	var c: float = SoldierCombat.charge_factor(closing)
	var min_impulse: float = SoldierCombat.knockback_impulse(1.0, c, 1.0, SoldierCombat.ETA_DEFENDED)
	assert_gt(min_impulse, SoldierCombat.STATIC_FRICTION_THRESHOLD,
		"sanity: this charge clears the resting defender's static-friction threshold even at the defended floor")
	var attacker_m_eff: float = 1.0 * (1.0 + SoldierCombat.FRICTION_BRACING_MULTIPLIER * Unit.BRACE_BASELINE_ENGAGED)
	var defender_m_eff: float = 1.0 * (1.0 + SoldierCombat.FRICTION_BRACING_MULTIPLIER * 0.0)
	var min_trans: float = min_impulse - SoldierCombat.STATIC_FRICTION_THRESHOLD
	var min_shove: float = min_trans * attacker_m_eff / (attacker_m_eff + defender_m_eff)
	assert_gte(b._sim_body_vel[0].y, min_shove - 1e-3,
		"the struck soldier is knocked back at least its share of the defended-blow impulse, away from the attacker")
	assert_almost_eq(b._sim_body_vel[0].x, 0.0, 1e-3, "no lateral knockback for a head-on strike")


func test_tiny_impulse_leaves_a_resting_unbraced_defender_still() -> void:
	# The fix this test guards: SoldierCollision.overcomes_static_friction gates
	# whether a strike's surviving impulse moves a RESTING body at all -- a genuinely tiny
	# shove now leaves a resting, unbraced defender completely still instead of nudging it,
	# and there is no in-between "trickle" motion: every cadence either leaves the reset-to-
	# rest defender exactly still (the impulse was absorbed by static friction) or shoves it
	# at least the defended-blow floor, mass-split by the attacker's share -- same as
	# test_in_reach_strike_shoves_the_defender_away asserts for an impulse that clears the
	# gate. Looping (and resetting the defender to rest each cadence) samples both a landed
	# and a defended roll under the fixed seed, so both outcomes are exercised.
	Replay.rng.seed = SEED
	var a := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)   # no charge: c = 0
	var b := _unit(2, 1, 1, Vector2(0, 6), Vector2.UP, false)
	b.order_mode = Unit.ORDER_SKIRMISH   # unbraced
	b._sim_soldier_hp[0] = 9999.0
	# a is merely engaged (no explicit ORDER_BRACE), so it sits at the "at attention"
	# baseline (Unit.BRACE_BASELINE_ENGAGED), not the old flat 1.0.
	var attacker_m_eff: float = 1.0 * (1.0 + SoldierCombat.FRICTION_BRACING_MULTIPLIER * Unit.BRACE_BASELINE_ENGAGED)
	var defender_m_eff: float = 1.0 * (1.0 + SoldierCombat.FRICTION_BRACING_MULTIPLIER * 0.0)
	var min_defended_impulse: float = SoldierCombat.knockback_impulse(1.0, 0.0, 1.0, SoldierCombat.ETA_DEFENDED)
	var min_shove: float = min_defended_impulse * attacker_m_eff / (attacker_m_eff + defender_m_eff)
	var saw_still: bool = false
	var saw_shoved: bool = false
	for _k in range(40):
		b._sim_body_vel[0] = Vector2.ZERO   # reset to rest before every cadence
		a.resolve_soldier_melee(b)
		var shove: float = b._sim_body_vel[0].length()
		if shove < 1e-3:
			saw_still = true
		else:
			saw_shoved = true
			assert_gte(shove, min_shove - 1e-3,
				"any nonzero shove is at least the defended-blow floor -- no sub-threshold trickle")
	assert_true(saw_still,
		"at least one sub-threshold (defended, no-charge) strike left the resting defender still")
	assert_true(saw_shoved,
		"at least one strike cleared the static-friction threshold and shoved the defender")


func test_settled_brace_order_absorbs_more_than_the_merely_engaged_default() -> void:
	# The graded soldier_brace() formula's whole point: a unit deliberately ordered to
	# brace and given time to settle resists a charge harder than one merely engaged
	# (the old binary switch made no distinction at all -- both used to read 1.0).
	Replay.rng.seed = SEED
	var closing: float = 220.0   # a real charge, well above the static-friction floor
	var attacker := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, true)   # spear, for a high J_cap
	attacker._sim_body_vel.fill(Vector2(0, closing))

	var engaged := _unit(2, 1, 1, Vector2(0, 6), Vector2.UP, true)
	engaged._sim_soldier_hp[0] = 9999.0
	# default order_mode (NORMAL), merely engaged -- the "at attention" baseline.

	var braced := _unit(3, 1, 1, Vector2(0, 6), Vector2.UP, true)
	braced._sim_soldier_hp[0] = 9999.0
	braced.order_mode = Unit.ORDER_BRACE
	braced.tick_brace_settle(Unit.BRACE_SETTLE_TIME + 0.01)   # stationary, settled

	assert_gt(braced.soldier_brace(), engaged.soldier_brace(),
		"sanity: the settled brace order really does grade above the merely-engaged baseline")

	# Re-seed identically before each resolve so both defenders face the SAME land/miss
	# roll -- isolating the bracing effect from unrelated RNG drift between the two calls.
	Replay.rng.seed = SEED
	attacker.resolve_soldier_melee(engaged)
	var attacker2 := _unit(4, 0, 1, Vector2(0, 0), Vector2.DOWN, true)
	attacker2._sim_body_vel.fill(Vector2(0, closing))
	Replay.rng.seed = SEED
	attacker2.resolve_soldier_melee(braced)

	var engaged_shove: float = engaged._sim_body_vel[0].length()
	var braced_shove: float = braced._sim_body_vel[0].length()
	assert_lte(braced_shove, engaged_shove,
		"a settled, deliberately braced defender is shoved no harder than a merely engaged one under an identical charge")


func test_knockback_points_away_from_the_attacker() -> void:
	# Off-axis geometry: the impulse follows the attacker->defender line, not a fixed axis.
	# Defender is in skirmish (unbraced) so the impulse is never absorbed by brace capacity.
	# With a speed clearing the moving anchoring threshold, the translational
	# shove pushes the defender along +x and +y, overcoming its initial -x/-y motion.
	var a := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	a._sim_body_vel.fill(Vector2(80, 80))
	var b := _unit(2, 1, 1, Vector2(5, 5), Vector2.UP, false)
	b.order_mode = Unit.ORDER_SKIRMISH
	b._sim_soldier_hp[0] = 9999.0
	b._sim_body_vel[0] = Vector2(-1.5, -1.5)   # already moving, opposite the expected shove
	a.resolve_soldier_melee(b)
	assert_gt(b._sim_body_vel[0].x, 0.0, "knocked back along +x, away from the attacker")
	assert_gt(b._sim_body_vel[0].y, 0.0, "and +y")


func test_no_target_means_no_knockback() -> void:
	# Out of reach (100 apart, reach 26): no target is selected, so no shove is applied.
	var a := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	var b := _unit(2, 1, 1, Vector2(0, 100), Vector2.UP, false)
	a.resolve_soldier_melee(b)
	assert_almost_eq(b._sim_body_vel[0].length(), 0.0, 1e-3,
		"a strike with nothing in reach neither rolls nor knocks back")


func test_knockback_is_deterministic() -> void:
	Replay.rng.seed = SEED
	var a := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	var b := _unit(2, 1, 1, Vector2(0, 6), Vector2.UP, false)
	b._sim_soldier_hp[0] = 9999.0
	a.resolve_soldier_melee(b)
	var first: Vector2 = b._sim_body_vel[0]
	Replay.rng.seed = SEED
	var c := _unit(3, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	var d := _unit(4, 1, 1, Vector2(0, 6), Vector2.UP, false)
	d._sim_soldier_hp[0] = 9999.0
	c.resolve_soldier_melee(d)
	assert_almost_eq(d._sim_body_vel[0].y, first.y, 1e-6, "same seed -> same knockback (incl. any landed impulse)")


func _typed_defender(uid: int, pos: Vector2, face: Vector2, cavalry: bool, ranged: bool) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = 1
	add_child_autofree(u)
	u.uid = uid
	u.team = 1
	u.position = pos
	u.facing = face
	u.training = 0.5
	u.is_cavalry = cavalry
	u.is_ranged = ranged
	u.state = Unit.State.FIGHTING
	u.tick_engaged(0.1)
	u.seed_sim_soldiers()
	u._sim_soldier_hp[0] = 9999.0   # survive the strike so we can read the knockback
	return u


func test_heavier_defender_is_knocked_back_less() -> void:
	# Same infantry attacker and the same seed, striking a light archer (mass ~0.875) vs a
	# heavier cavalry body (mass ~0.9375: _typed_defender never assigns a mount, so this is
	# just the rider's own real body, not a mounted cavalryman's full contact mass): the
	# heavier body takes a smaller impulse (J ~ 1/mass). Both defenders are set to skirmish
	# so brace capacity doesn't absorb the blow — this tests mass alone, not the (separately
	# tested) static-friction gate, so both start already moving -- above
	# SoldierCombat.STATIC_FRICTION_VELOCITY_GATE, in the same direction the shove will push
	# them -- so the strike is always in the kinetic-friction regime for both. Since the
	# preset is identical for both and additive with the (mass-scaled) shove, the comparison
	# between the two final speeds still isolates the mass effect. The eta can't flip in
	# cavalry's favour: cavalry's shield (0.25) > archer's (0.05) means its p_land is
	# strictly <= the archer's, so "cavalry lands" implies "archer lands"; the mass ratio then
	# dominates in every reachable land/defend outcome.
	Replay.rng.seed = SEED
	var atk1 := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	var archer := _typed_defender(2, Vector2(0, 6), Vector2.UP, false, true)
	archer.order_mode = Unit.ORDER_SKIRMISH   # unbraced — test mass, not bracing
	archer._sim_body_vel[0] = Vector2(0, 1.5)   # already moving: bypasses the static-friction gate
	atk1.resolve_soldier_melee(archer)
	var light_kb: float = archer._sim_body_vel[0].length()
	Replay.rng.seed = SEED
	var atk2 := _unit(3, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	var cav := _typed_defender(4, Vector2(0, 6), Vector2.UP, true, false)
	cav.order_mode = Unit.ORDER_SKIRMISH
	cav._sim_body_vel[0] = Vector2(0, 1.5)   # same preset as the archer, for a fair comparison
	atk2.resolve_soldier_melee(cav)
	var heavy_kb: float = cav._sim_body_vel[0].length()
	assert_lt(heavy_kb, light_kb, "a heavy (cavalry) defender is knocked back less than a light (archer) one")


# --- prone / knockdown ------------------------------------------

const TICK: float = 1.0 / 60.0


func test_prone_defender_is_hit_far_more() -> void:
	# Same attacker and seed. A standing defender facing the attacker parries (phi ~ 1); a
	# prone one has no active defence (phi 0), so it loses far more health over the same blows.
	# Both pinned high so neither dies (which would reap the body before we measure).
	Replay.rng.seed = SEED
	var a1 := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	var standing := _unit(2, 1, 1, Vector2(0, 6), Vector2.UP, false)
	standing._sim_soldier_hp[0] = 99999.0
	var sfull: float = standing._sim_soldier_hp[0]
	for _k in range(30):
		a1.resolve_soldier_melee(standing)
	var standing_loss: float = sfull - standing._sim_soldier_hp[0]

	Replay.rng.seed = SEED
	var a2 := _unit(3, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	var prone := _unit(4, 1, 1, Vector2(0, 6), Vector2.UP, false)
	prone._sim_soldier_hp[0] = 99999.0
	prone._sim_prone[0] = 999.0   # held down for the whole test
	var pfull: float = prone._sim_soldier_hp[0]
	for _k in range(30):
		a2.resolve_soldier_melee(prone)
	var prone_loss: float = pfull - prone._sim_soldier_hp[0]
	assert_gt(prone_loss, standing_loss, "a prone defender (no active defence) is wounded far more")


func test_prone_attacker_does_not_strike() -> void:
	var a := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	a._sim_prone[0] = 999.0   # felled: can't strike
	var b := _unit(2, 1, 1, Vector2(0, 6), Vector2.UP, false)
	b._sim_soldier_hp[0] = 9999.0
	var hp: float = b._sim_soldier_hp[0]
	a.resolve_soldier_melee(b)
	assert_almost_eq(b._sim_body_vel[0].length(), 0.0, 1e-3, "a felled attacker deals no knockback")
	assert_almost_eq(b._sim_soldier_hp[0], hp, 1e-3, "and lands no wound")


func test_prone_timer_decays_and_soldier_rises() -> void:
	var u := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	u._sim_prone[0] = SoldierCombat.PRONE_RISE_TIME
	var steps: int = int(ceil(SoldierCombat.PRONE_RISE_TIME / TICK)) + 2
	for _i in range(steps):
		SoldierBodies.step(u, TICK)
	assert_eq(u._sim_prone[0], 0.0, "a felled soldier rises on its own after PRONE_RISE_TIME")


# --- bracing (docs/combat-model.md "Bracing") ---------------------------------

# Build a single-file set defender with n soldiers, all health-pinned at 9999.
# frontage_override=1 puts every rank in one column so the file walk runs deep.
func _deep_unit(uid: int, n: int, pos: Vector2, face: Vector2) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = n
	add_child_autofree(u)
	u.frontage_override = 1   # single column; must be set before seed_sim_soldiers()
	u.uid = uid
	u.team = 1
	u.position = pos
	u.facing = face
	u.training = 0.5
	u.attack_range = 26.0
	u.state = Unit.State.FIGHTING
	u.tick_engaged(0.1)
	u.seed_sim_soldiers()
	for i in range(n):
		u._sim_soldier_hp[i] = 9999.0
	return u


func test_deep_set_file_is_knocked_back_less_than_a_lone_man() -> void:
	# A 3-deep single-file engaged phalanx buttresses the front man's footing with the
	# whole column (docs/combat-model.md "Bracing"). The attacker's own speed is
	# set high so even a defended blow generates an impulse that clears the lone man's
	# brace capacity — proving the depth absorbs surplus the lone man can't.
	Replay.rng.seed = SEED
	var atk1 := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	atk1._sim_body_vel.fill(Vector2(0, 500.0))   # large charge -- impulse clears lone brace
	var lone := _unit(2, 1, 1, Vector2(0, 6), Vector2.UP, false)
	lone._sim_soldier_hp[0] = 9999.0
	SoldierMelee.resolve(atk1, [lone])
	var lone_kb: float = lone._sim_body_vel[0].length()

	Replay.rng.seed = SEED
	var atk2 := _unit(3, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	atk2._sim_body_vel.fill(Vector2(0, 500.0))
	var deep := _deep_unit(4, 3, Vector2(0, 6), Vector2.UP)
	SoldierMelee.resolve(atk2, [deep])
	var deep_kb: float = deep._sim_body_vel[0].length()

	assert_gt(lone_kb, 0.0, "the lone set man is knocked back (shove clears his lone brace capacity)")
	assert_lt(deep_kb, lone_kb, "the 3-deep set file is knocked back less — depth buttresses the front")


## How hard a man's own blow throws him back, wu/s, with the two men's own velocities and his
## regiment's along the line between them: the blow's full impulse, however much of it the other
## man's footing takes up. Every blow draws the same seeded rolls, so only the speeds tell two
## apart.
func _recoil(own: float, foes: float, regiments: float) -> float:
	Replay.rng.seed = SEED
	var a := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	a._sim_body_vel[0] = Vector2(0, own)
	a._approach_velocity = Vector2(0, regiments)
	var b := _unit(2, 1, 1, Vector2(0, 6), Vector2.UP, false)
	b._sim_soldier_hp[0] = 9999.0
	b._sim_body_vel[0] = Vector2(0, foes)
	a.resolve_soldier_melee(b)
	var recoil: float = own - a._sim_body_vel[0].y
	b.free()   # or the next man to strike would find this one in his way
	a.free()
	return recoil


func test_a_blow_carries_the_men_s_own_speed_and_not_the_regiment_s() -> void:
	var standing: float = _recoil(0.0, 0.0, 0.0)
	var coming_on: float = _recoil(60.0, 0.0, 0.0)
	assert_gt(standing, 0.0, "control: a standing blow throws the striker back a little")
	assert_gt(coming_on, standing, "a man still coming on strikes with his weight, his regiment stopped")
	assert_eq(_recoil(0.0, 0.0, 60.0), standing, "a man stopped strikes a standing blow, his regiment moving")
	assert_almost_eq(_recoil(0.0, -60.0, 0.0), coming_on, 1e-3,
			"and a standing man strikes as hard at one who rides onto him")
	assert_almost_eq(_recoil(-20.0, 0.0, 0.0), standing, 1e-3, "a man drawing off puts no weight in it")


func test_flank_blow_gets_no_bracing() -> void:
	# phi = 0 for a lateral blow: the file column is never gathered, so a set lone defender
	# takes the full impulse from a flank blow (cap = 0), while the same defender hit from the
	# front absorbs part of it (phi > 0, brace capacity applied). A flank_kb > front_kb shows
	# that bracing only fires for front blows and not for flanks. The charge is kept moderate
	# so even the unbraced flank impulse (J0 * (1 + c) at infantry lethality/mass 1) stays
	# under KNOCKBACK_SPEED_MAX — at a hard charge both results would saturate at the
	# velocity ceiling and the comparison would measure the clamp, not the bracing.
	var charge_speed: float = SoldierCombat.CHARGE_REFERENCE_SPEED * 0.4
	Replay.rng.seed = SEED
	var atk_front := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	atk_front._sim_body_vel.fill(Vector2(0.0, charge_speed))   # same magnitude as the flank
	var def_front := _unit(2, 1, 1, Vector2(0, 6), Vector2.UP, false)   # faces the attacker: phi > 0
	def_front._sim_soldier_hp[0] = 9999.0
	SoldierMelee.resolve(atk_front, [def_front])
	var front_kb: float = def_front._sim_body_vel[0].length()

	Replay.rng.seed = SEED
	var atk_flank := _unit(3, 0, 1, Vector2(-6, 0), Vector2.RIGHT, false)
	atk_flank._sim_body_vel.fill(Vector2(charge_speed, 0.0))   # same charge magnitude, lateral
	var def_flank := _unit(4, 1, 1, Vector2(0, 0), Vector2.DOWN, false)   # faces down: phi = 0
	def_flank._sim_soldier_hp[0] = 9999.0
	SoldierMelee.resolve(atk_flank, [def_flank])
	var flank_kb: float = def_flank._sim_body_vel[0].length()

	assert_gt(flank_kb, front_kb,
		"a flank blow (phi=0) gets no bracing: full impulse vs. a front blow absorbed by brace capacity")


# --- stamina drain and exhaustion (docs/combat-model.md "Stamina") ------------

func test_spent_attacker_has_lower_cond_a() -> void:
	# Stamina at 0 reduces g(sigma) to the floor, which multiplies into cond_a.
	var a := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	var prof: Dictionary = a.combat_profile()
	var maxhp: float = prof["max_health"]
	var maxstam: float = prof["max_stamina"]
	var fresh_cond: float = SoldierCombat.condition(a._sim_soldier_hp[0], maxhp) \
		* SoldierCombat.stamina_factor(a._sim_soldier_stamina[0], maxstam)
	a._sim_soldier_stamina[0] = 0.0
	var spent_cond: float = SoldierCombat.condition(a._sim_soldier_hp[0], maxhp) \
		* SoldierCombat.stamina_factor(0.0, maxstam)
	assert_almost_eq(fresh_cond, 1.0, 1e-3, "fresh soldier starts at full condition")
	assert_lt(spent_cond, fresh_cond, "a spent attacker has a lower cond_a")


func test_tired_defender_has_lower_cond_d() -> void:
	var b := _unit(2, 1, 1, Vector2(0, 6), Vector2.UP, false)
	var prof: Dictionary = b.combat_profile()
	var maxhp: float = prof["max_health"]
	var maxstam: float = prof["max_stamina"]
	var fresh_cond: float = SoldierCombat.condition(b._sim_soldier_hp[0], maxhp) \
		* SoldierCombat.stamina_factor(b._sim_soldier_stamina[0], maxstam)
	b._sim_soldier_stamina[0] = 0.0
	var tired_cond: float = SoldierCombat.condition(b._sim_soldier_hp[0], maxhp) \
		* SoldierCombat.stamina_factor(0.0, maxstam)
	assert_lt(tired_cond, fresh_cond, "a tired defender has a lower cond_d")


func test_attacker_stamina_drains_per_strike() -> void:
	var a := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	var b := _unit(2, 1, 1, Vector2(0, 6), Vector2.UP, false)
	b._sim_soldier_hp[0] = 9999.0
	var stam_before: float = a._sim_soldier_stamina[0]
	a.resolve_soldier_melee(b)
	assert_lt(a._sim_soldier_stamina[0], stam_before,
		"attacker stamina drains after a strike")
	assert_almost_eq(stam_before - a._sim_soldier_stamina[0], SoldierCombat.KAPPA_A, 1e-4,
		"attacker drains exactly KAPPA_A per strike")


func test_defender_stamina_drains_when_facing_blow() -> void:
	# Defender faces the attacker (phi > 0), so KAPPA_D*(phi*(1+c)) > 0.
	var a := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	var b := _unit(2, 1, 1, Vector2(0, 6), Vector2.UP, false)
	b._sim_soldier_hp[0] = 9999.0
	a._sim_soldier_hp[0] = 9999.0
	var stam_before: float = b._sim_soldier_stamina[0]
	a.resolve_soldier_melee(b)
	assert_lt(b._sim_soldier_stamina[0], stam_before,
		"front-facing defender stamina drains after meeting a blow")


func test_defender_stamina_does_not_drain_when_flanked() -> void:
	# phi = 0 for a flank blow: the formula KAPPA_D*phi*(1+c) gives 0.
	var a := _unit(1, 0, 1, Vector2(-6, 0), Vector2.RIGHT, false)
	var b := _unit(2, 1, 1, Vector2(0, 0), Vector2.DOWN, false)   # faces down: phi = 0
	b._sim_soldier_hp[0] = 9999.0
	a._sim_soldier_hp[0] = 9999.0
	var stam_before: float = b._sim_soldier_stamina[0]
	a.resolve_soldier_melee(b)
	assert_almost_eq(b._sim_soldier_stamina[0], stam_before, 1e-4,
		"a flanked defender (phi=0) does not drain stamina")


func test_stamina_regens_in_step() -> void:
	var u := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	var maxstam: float = u.combat_profile()["max_stamina"]
	u._sim_soldier_stamina[0] = maxstam * 0.5
	var before: float = u._sim_soldier_stamina[0]
	SoldierBodies.step(u, 1.0)   # one full second
	assert_gt(u._sim_soldier_stamina[0], before, "stamina regens during step")
	assert_almost_eq(u._sim_soldier_stamina[0], before + SoldierCombat.RHO_STAMINA, 1e-3,
		"regen is RHO_STAMINA per second")


func test_stamina_regen_is_capped_at_max() -> void:
	var u := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	var maxstam: float = u.combat_profile()["max_stamina"]
	u._sim_soldier_stamina[0] = maxstam   # already full
	SoldierBodies.step(u, 10.0)
	assert_almost_eq(u._sim_soldier_stamina[0], maxstam, 1e-4,
		"stamina does not exceed max_stamina")


func test_kappa_p_charged_on_rise() -> void:
	# A soldier that was prone rises (timer hits 0) during step — that tick costs KAPPA_P.
	var u := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	var maxstam: float = u.combat_profile()["max_stamina"]
	u._sim_soldier_stamina[0] = maxstam
	u._sim_prone[0] = TICK * 0.5   # rises on the very next step
	SoldierBodies.step(u, TICK)
	var regen: float = SoldierCombat.RHO_STAMINA * TICK
	var expected: float = clampf(maxstam + regen - SoldierCombat.KAPPA_P, 0.0, maxstam)
	assert_almost_eq(u._sim_soldier_stamina[0], expected, 1e-3,
		"rising from prone costs KAPPA_P on the tick the timer hits zero")


func test_death_compacts_stamina_alongside_other_arrays() -> void:
	# Extend the existing compaction test: after deaths, all five per-soldier arrays
	# (pos, vel, hp, prone, stamina) must be index-aligned with the live count.
	var a := _unit(1, 0, 12, Vector2(0, 0), Vector2.DOWN, false)
	var b := _unit(2, 1, 12, Vector2(0, 10), Vector2.UP, false)
	for _k in range(120):
		a.resolve_soldier_melee(b)
	assert_lt(b.soldiers, 12, "some defenders died")
	assert_eq(b._sim_soldier_pos.size(), b.soldiers, "positions track the live count")
	assert_eq(b._sim_soldier_hp.size(), b.soldiers, "health pool tracks it too")
	assert_eq(b._sim_body_vel.size(), b.soldiers, "velocities track it too")
	assert_eq(b._sim_prone.size(), b.soldiers, "prone timers track it too")
	assert_eq(b._sim_soldier_stamina.size(), b.soldiers, "stamina pool tracks it too")


# --- reform after casualties (file-closing) -----------------------------------

func test_reformed_block_holds_frontage_and_closes_up_after_casualties() -> void:
	# A unit takes casualties and reforms. The held frontage does not change as depth thins
	# (the line keeps its width and loses ranks), the front rank stays full-width, and the
	# short rear rank closes toward the centre rather than fanning past the block's edges.
	var u := _unit(1, 0, 12, Vector2(0, 0), Vector2.DOWN, false)   # 12 men
	var files: int = UnitFormation.frontage(u)
	var full := UnitFormation.slots(u, 12)
	var front_edge: float = 0.0
	for i in range(files):
		front_edge = maxf(front_edge, absf(full[i].x))            # the front rank's outer |x|
	# Fell three men (front-rank indices) and reap, so the rear rank goes partial.
	u._sim_soldier_hp[0] = 0.0
	u._sim_soldier_hp[1] = 0.0
	u._sim_soldier_hp[2] = 0.0
	SoldierMelee.reap(u, u)
	assert_eq(u.soldiers, 9, "three men fell")
	assert_eq(UnitFormation.frontage(u), files, "frontage holds as the block thins")
	var slots := UnitFormation.slots(u, u.soldiers)  # target layout for survivors, not current world positions
	# Front rank still spans the full frontage (the width the line holds).
	var reformed_front: float = 0.0
	for i in range(files):
		reformed_front = maxf(reformed_front, absf(slots[i].x))
	assert_almost_eq(reformed_front, front_edge, 0.001, "the front rank keeps its full width")
	# No reformed body sits outside that width -- the block closes UP, never bulges out.
	for i in range(slots.size()):
		assert_true(absf(slots[i].x) <= front_edge + 0.001,
			"reformed slot %d stays within the block's frontage" % i)


# --- Fallen casualty-heap anchoring: one mark per REAL fallen-soldier position ----

func test_live_soldiers_near_returns_the_closest_real_positions() -> void:
	var u := _unit(1, 0, 4, Vector2(0, 0), Vector2.DOWN, false)
	u._sim_soldier_pos[0] = Vector2(0, 0)
	u._sim_soldier_pos[1] = Vector2(10, 0)
	u._sim_soldier_pos[2] = Vector2(1000, 1000)
	u._sim_soldier_pos[3] = Vector2(-1000, -1000)
	var near: PackedVector2Array = u.live_soldiers_near(Vector2(5, 0), 2)
	assert_eq(near.size(), 2, "returns exactly the requested count")
	assert_true(Vector2(0, 0) in near and Vector2(10, 0) in near,
		"the two nearest REAL positions, ignoring the two far-flung outliers")


func test_live_soldiers_near_is_empty_with_no_seeded_bodies() -> void:
	var u: Unit = Unit.new()
	u.max_soldiers = 4
	add_child_autofree(u)
	assert_true(u.live_soldiers_near(Vector2.ZERO, 2).is_empty(),
		"an unseeded soldier layer has no nearby bodies to report")


func test_reap_anchors_the_fallen_heap_at_each_dying_soldiers_own_real_position() -> void:
	# The cosmetic Fallen heap must drop one mark per dying soldier, at THAT soldier's own
	# real live position -- not an averaged point, not the unit's idealized formation-slot
	# geometry (which can have already scattered away from the live bodies mid-melee).
	var u := _unit(1, 0, 4, Vector2(0, 0), Vector2.DOWN, false)
	u._sim_soldier_pos[0] = Vector2(500.0, -300.0)
	u._sim_soldier_pos[1] = Vector2(520.0, -280.0)
	u._sim_soldier_hp[0] = 0.0
	u._sim_soldier_hp[1] = 0.0
	SoldierMelee.reap(u, u)
	assert_eq(u.soldiers, 2, "two men fell")
	var fx: Fallen = null
	for child in u.get_parent().get_children():
		if child is Fallen:
			fx = child
	assert_not_null(fx, "a fallen heap was spawned")
	assert_eq(fx._marks.size(), 2, "one mark per dying soldier")
	var found_first := false
	var found_second := false
	for m in fx._marks:
		var world: Vector2 = fx.global_position + m
		if world.distance_to(Vector2(500.0, -300.0)) < 0.01:
			found_first = true
		if world.distance_to(Vector2(520.0, -280.0)) < 0.01:
			found_second = true
	assert_true(found_first and found_second,
		"each mark sits exactly at its own dying soldier's real position, not an average")


func test_register_casualties_uses_real_nearby_positions_when_no_per_death_data_but_soldiers_exist() -> void:
	# The regiment-formula path (take_casualties) has no per-death position data -- the
	# fallback for a unit with no soldier layer, INDIVIDUAL_COLLISION off, or a ranged
	# volley that still books casualties in bulk. Close-tier melee with a soldier layer
	# now resolves per-soldier from the first blow, so this heap-placement path is no
	# longer the opening strike of a fresh contact. The unit still has a live soldier
	# layer, so the heap must anchor on real live positions, not the idealized
	# formation-slot edge.
	var u := _unit(1, 0, 4, Vector2(0, 0), Vector2.DOWN, false)
	var live_pos := Vector2(500.0, -300.0)
	for i in range(u._sim_soldier_pos.size()):
		u._sim_soldier_pos[i] = live_pos   # every body scattered to the same live spot
	UnitCombat.register_casualties(u, 2, null, 1.0)   # no dead_local_positions: formula path
	var fx: Fallen = null
	for child in u.get_parent().get_children():
		if child is Fallen:
			fx = child
	assert_not_null(fx, "a fallen heap was spawned")
	assert_almost_eq(fx.global_position.distance_to(live_pos), 0.0, 0.01,
		"with no per-death data but a live soldier layer, the heap anchors on real live positions")


func test_register_casualties_biases_toward_soldiers_near_the_attacker_when_the_block_has_spread() -> void:
	# A still-forming battle line (rear ranks not yet engaged) or a knockback-spread block
	# can have live bodies far from where THIS strike actually landed. Picking real
	# positions nearest the attacker lands the marks at the actual clash cluster, not
	# scattered across (or averaged into the gap between) the whole spread-out block.
	var u := _unit(1, 0, 6, Vector2(0, 0), Vector2.DOWN, false)
	var near_clash := Vector2(0.0, 100.0)
	var far_rear := Vector2(0.0, -900.0)
	for i in range(3):
		u._sim_soldier_pos[i] = near_clash   # the actual front line, fighting now
	for i in range(3, 6):
		u._sim_soldier_pos[i] = far_rear     # rear ranks, nowhere near this strike
	var attacker := _unit(2, 1, 1, Vector2(0, 120), Vector2.UP, false)
	UnitCombat.register_casualties(u, 2, attacker, 1.0)
	var fx: Fallen = null
	for child in u.get_parent().get_children():
		if child is Fallen:
			fx = child
	assert_not_null(fx, "a fallen heap was spawned")
	for m in fx._marks:
		assert_almost_eq((fx.global_position + m).distance_to(near_clash), 0.0, 0.01,
			"every mark lands on the attacker-proximal cluster, not the untouched rear")


func test_register_casualties_falls_back_to_formation_geometry_with_no_soldier_layer_at_all() -> void:
	# A caller with NO soldier layer at all (an unseeded unit) has no real position of any
	# kind to anchor on -- the heap keeps using the idealized formation-geometry edge.
	var u: Unit = Unit.new()
	u.max_soldiers = 10
	add_child_autofree(u)
	u.uid = 3
	u.team = 0
	u.position = Vector2(200, 200)
	u.facing = Vector2.DOWN
	u.soldiers = 10
	UnitCombat.register_casualties(u, 3, null, 1.0)
	var fx: Fallen = null
	for child in u.get_parent().get_children():
		if child is Fallen:
			fx = child
	assert_not_null(fx, "a fallen heap was spawned")
	var expected_edge: Vector2 = u.global_position + u.block_centre_offset()
	assert_almost_eq(fx.global_position.distance_to(expected_edge), 0.0, 0.01,
		"with no live soldier data at all, the heap still anchors on the formation-geometry edge")


# --- multi-defender resolve: each soldier finds its own nearest enemy, across units ------
# resolve() now takes a defenders population, not one fixed Unit -- these pin the behaviour
# that must emerge from widening the search: casualties land on whichever defender a given
# attacking soldier actually finds nearest within reach, the search isn't confined to (or
# biased by) whichever defender happens to be processed first, and it stays deterministic.

func test_multi_defender_resolve_each_attacking_soldier_finds_its_own_nearest_defender() -> void:
	# Two defenders flank one attacker with two soldiers: the LEFT attacking soldier is in
	# reach of only the left defender, the RIGHT attacking soldier is in reach of only the
	# right defender. Proves the search spans BOTH defenders in one resolve() call, instead
	# of being confined to whichever single unit is passed as "the" defender.
	var a := _unit(1, 0, 2, Vector2(0, 0), Vector2.DOWN, false)
	a._sim_soldier_pos[0] = Vector2(-15, 0)
	a._sim_soldier_pos[1] = Vector2(15, 0)
	var b := _unit(2, 1, 1, Vector2(-15, 6), Vector2.UP, false)   # only a's soldier 0 is in reach (dist 6 < 26)
	var c := _unit(3, 1, 1, Vector2(15, 6), Vector2.UP, false)    # only a's soldier 1 is in reach (dist 6 < 26)
	var b_full: float = b._sim_soldier_hp[0]
	var c_full: float = c._sim_soldier_hp[0]
	for _k in range(80):
		SoldierMelee.resolve(a, [b, c])
	assert_true(b.soldiers == 0 or b._sim_soldier_hp[0] < b_full,
		"the left defender takes wounds from a's left soldier")
	assert_true(c.soldiers == 0 or c._sim_soldier_hp[0] < c_full,
		"the right defender ALSO takes wounds from a's right soldier, in the SAME resolve() calls -- no rotation needed")


func test_multi_defender_resolve_prefers_the_nearer_defender_regardless_of_array_order() -> void:
	# b is farther but has the LOWER uid (so it sorts and is enumerated first inside resolve());
	# c is nearer but has the higher uid. The nearest-target search must still find c every
	# time, proving distance decides -- not defender processing order. c's health is boosted
	# so it survives the whole loop (matching this file's own _deep_unit-style convention) --
	# otherwise c dying partway through would correctly (not a bug) redirect the remaining
	# strikes onto b, since it would be the only one left in reach, muddying this specific
	# "distance always wins while both are alive" assertion.
	Replay.rng.seed = SEED
	var a := _unit(1, 0, 1, Vector2(0, 0), Vector2.DOWN, false)
	var b := _unit(2, 1, 1, Vector2(0, 20), Vector2.UP, false)   # farther, still in reach (20 < 26)
	var c := _unit(3, 1, 1, Vector2(0, 10), Vector2.UP, false)   # nearer, in reach (10 < 26)
	c._sim_soldier_hp[0] = 9999.0
	var b_full: float = b._sim_soldier_hp[0]
	var c_full: float = c._sim_soldier_hp[0]
	for _k in range(40):
		SoldierMelee.resolve(a, [b, c])
	assert_almost_eq(b._sim_soldier_hp[0], b_full, 0.001,
		"the farther defender takes no wounds at all while the nearer one is alive to absorb every strike")
	assert_lt(c._sim_soldier_hp[0], c_full, "the nearer defender absorbs every strike instead")


func test_multi_defender_resolve_is_deterministic_across_runs() -> void:
	# Same seed, same fixture geometry, same number of cadence rounds -> identical outcome
	# across two independent runs -- the wider multi-defender search draws no new RNG and
	# introduces no order-dependent nondeterminism.
	var results: Array = []
	for run in range(2):
		Replay.rng.seed = SEED
		var a := _unit(10 + run, 0, 2, Vector2(0, 0), Vector2.DOWN, false)
		a._sim_soldier_pos[0] = Vector2(-15, 0)
		a._sim_soldier_pos[1] = Vector2(15, 0)
		var b := _unit(20 + run, 1, 1, Vector2(-15, 6), Vector2.UP, false)
		var c := _unit(30 + run, 1, 1, Vector2(15, 6), Vector2.UP, false)
		for _k in range(60):
			SoldierMelee.resolve(a, [b, c])
		results.append([b.soldiers, c.soldiers, b._sim_soldier_hp, c._sim_soldier_hp])
	assert_eq(results[0][0], results[1][0], "left defender's surviving count matches across runs")
	assert_eq(results[0][1], results[1][1], "right defender's surviving count matches across runs")
	assert_eq(results[0][2], results[1][2], "left defender's per-soldier health matches across runs")
	assert_eq(results[0][3], results[1][3], "right defender's per-soldier health matches across runs")
