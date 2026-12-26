extends GutTest
## Phase 1 of individual-level collision (see docs/individual-collision-design.md):
## the parallel, deterministic soldier-body layer seeded from the regiment's
## formation slots. These pin the scaffold's invariants — stable ids,
## deterministic (replay-safe) seeding, containment within the regiment block,
## and correct facing — before later phases make the layer authoritative.
##
## The layer is active (Unit.INDIVIDUAL_COLLISION == true) but non-authoritative:
## it's seeded, separated, and debug-rendered in parallel, yet combat, movement,
## and morale still read the regiment circle, so gameplay is unchanged. These call
## the seeding functions directly, as the separation tests call _separate() directly.

const SettledFrac = preload("res://test/helpers/settled_march_target_frac.gd")


func _make_unit(uid: int, max_soldiers: int = 120) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = max_soldiers
	add_child_autofree(u)   # _ready() sets soldiers = max_soldiers and joins groups
	u.uid = uid
	u.facing = Vector2.DOWN
	u.position = Vector2.ZERO
	return u


func test_soldier_layer_is_active_but_non_authoritative() -> void:
	assert_true(Unit.INDIVIDUAL_COLLISION,
		"the soldier layer is on — seeded, separated, and debug-rendered in parallel")
	# Non-authoritative is the contract the rest of the suite enforces: the combat,
	# movement, and morale tests assert unchanged outcomes with the flag on.


func test_soldier_ids_are_unique_within_a_regiment() -> void:
	var u := _make_unit(3)
	var seen := {}
	for i in range(u.soldiers):
		var id: int = u.soldier_id(i)
		assert_false(seen.has(id), "soldier id %d is unique within the regiment" % id)
		seen[id] = true


func test_soldier_id_ranges_are_disjoint_across_regiments() -> void:
	# The stride exceeds max_soldiers, so two regiments' id ranges never overlap.
	var a := _make_unit(0)
	var b := _make_unit(1)
	var a_max: int = a.soldier_id(a.soldiers - 1)
	var b_min: int = b.soldier_id(0)
	assert_true(a_max < b_min, "regiment 0's ids fall entirely below regiment 1's")


func test_seeding_count_matches_living_soldiers() -> void:
	var u := _make_unit(5, 80)
	u.seed_sim_soldiers()
	assert_eq(u._sim_soldier_pos.size(), u.soldiers, "one simulated body per living soldier")


func test_seeding_is_deterministic_across_identical_regiments() -> void:
	# Replay safety: identical (uid, position, facing, soldiers) => identical bodies,
	# with no dependence on RNG or frame timing.
	var a := _make_unit(7, 60)
	var b := _make_unit(7, 60)
	a.position = Vector2(123, -45)
	b.position = Vector2(123, -45)
	a.facing = Vector2(0.6, 0.8).normalized()
	b.facing = Vector2(0.6, 0.8).normalized()
	assert_eq(a.soldier_world_slots(a.soldiers), b.soldier_world_slots(b.soldiers),
		"identical regiments seed identical soldier positions")


func test_soldiers_stay_within_the_regiment_block() -> void:
	var u := _make_unit(9, 120)
	u.position = Vector2(200, 50)
	var slots := u.soldier_world_slots(u.soldiers)
	var extent: float = u.soldier_block_extent()
	for s in slots:
		assert_true(u.position.distance_to(s) <= extent,
			"each soldier stays within the block extent of the regiment center")


func test_front_rank_sits_toward_the_facing() -> void:
	# Slot 0 is the front rank (local -Y), so after rotation it must lie on the
	# facing side of the regiment center.
	var u := _make_unit(11, 120)
	u.facing = Vector2.DOWN
	var slots := u.soldier_world_slots(u.soldiers)
	var ahead: float = (slots[0] - u.position).dot(u.facing)
	assert_true(ahead > 0.0, "the front-rank soldier sits ahead of center, toward the facing")


# --- step() -> couple() slot handoff (performance) --------------------------
# SoldierBodies.step() and SoldierBodies.couple() are separate per-unit passes over
# every unit each physics tick, and both independently need soldier_world_slots(soldiers)
# -- step() hands its own computation to couple() instead of letting it recompute the
# identical result a moment later. See Unit._step_slots_for_couple's own doc comment.

func test_step_hands_its_slots_to_couple_without_recomputing() -> void:
	var u := _make_unit(13, 24)
	u.seed_sim_soldiers()
	assert_false(u._step_slots_for_couple_valid, "no handoff before step() has ever run")
	var expected: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	SoldierBodies.step(u, 1.0 / 60.0)
	assert_true(u._step_slots_for_couple_valid, "step() leaves a valid handoff for couple()")
	assert_eq(u._step_slots_for_couple, expected,
		"the handed-off slots match a fresh soldier_world_slots() computation")
	SoldierBodies.couple(u, 1.0 / 60.0)
	assert_false(u._step_slots_for_couple_valid,
		"couple() consumes the handoff so a later, unrelated call can't reuse it stale")


func test_couple_behaves_identically_whether_or_not_the_handoff_is_present() -> void:
	# The handoff is a pure optimisation: couple()'s own outcome (how far it slides
	# `position` toward the bodies' centroid) must not depend on whether it reused a
	# pre-populated handoff or computed the slots itself. Populate the handoff directly
	# (rather than by calling step(), which ALSO integrates body positions one tick --
	# a real side effect that would legitimately change the centroid and confound this
	# comparison) so the two fixtures start from byte-identical body positions and the
	# ONLY difference is whether _step_slots_for_couple is present. Perturb one body off
	# its slot after seeding (seeding alone leaves every body exactly on-slot, which would
	# make the coupling a trivial no-op either way) so there is an actual centroid drift
	# for coupling to react to.
	var with_handoff := _make_unit(14, 24)
	with_handoff.seed_sim_soldiers()
	with_handoff._sim_soldier_pos[0] += Vector2(5.0, 0.0)
	with_handoff._step_slots_for_couple = with_handoff.soldier_world_slots(with_handoff.soldiers)
	with_handoff._step_slots_for_couple_valid = true
	SoldierBodies.couple(with_handoff, 1.0 / 60.0)

	var without_handoff := _make_unit(15, 24)
	without_handoff.seed_sim_soldiers()
	without_handoff._sim_soldier_pos[0] += Vector2(5.0, 0.0)
	assert_false(without_handoff._step_slots_for_couple_valid,
		"sanity: no handoff populated for this fixture")
	SoldierBodies.couple(without_handoff, 1.0 / 60.0)

	assert_eq(with_handoff.position, without_handoff.position,
		"couple()'s coupling outcome is identical whether it reused a pre-populated handoff or fell back to computing its own slots")


# --- superphysical speed clamp -----------------------------------------------------
# The arrival correction alone is capped at jog_speed, but the march feed-forward stacks
# on top of it with no cap of its own -- a body chasing a slot that keeps receding at full
# march can integrate feed-forward (up to move_speed) PLUS arrival (up to jog_speed)
# simultaneously. Reproduce that stacking directly: displace one body far BEHIND its slot,
# along the same axis the whole regiment is marching, so the arrival term and the march
# feed-forward point the same way instead of cancelling.

func test_body_speed_never_exceeds_the_sprint_based_cap_while_its_slot_recedes_at_full_march() -> void:
	var dt: float = 1.0 / Replay.PHYSICS_TPS
	var u := _make_unit(31, 4)
	u.state = Unit.State.MOVING
	# A large accel is fixture-only (not a physical claim about this unit type): it lets the
	# body's velocity ramp fully onto the stacked feed-forward + arrival ceiling within a
	# handful of ticks instead of the several seconds a normal accel would take, without
	# changing which velocity the clamp has to bound.
	u.accel = 4000.0
	u.seed_sim_soldiers()
	# facing is DOWN (+Y) -- see _make_unit -- so "behind" the march direction is -Y. The gap
	# (600 wu) stays far larger than jog_speed can close in a handful of ticks, so the arrival
	# term saturates at jog_speed (its own cap) for the whole run, exactly like a body whose
	# slot keeps receding out from under it.
	u._sim_soldier_pos[0] -= Vector2(0.0, 600.0)
	u._approach_velocity = u.facing * u.move_speed   # marching at full sprint
	var cap: float = u.move_speed * u.superphysical_speed_frac
	var worst_speed := 0.0
	for _tick in range(15):
		var before: Vector2 = u._sim_soldier_pos[0]
		SoldierBodies.step(u, dt)
		u.position += u._approach_velocity * dt   # the whole regiment marches too
		worst_speed = maxf(worst_speed, before.distance_to(u._sim_soldier_pos[0]) / dt)
	assert_true(worst_speed <= cap + 0.01,
		"soldier 0's fastest integrated speed (%.2f wu/s) must stay within move_speed * superphysical_speed_frac (%.2f wu/s) even while chasing a receding slot at full march" % [worst_speed, cap])


func test_body_speed_cap_uses_move_speed_times_the_units_own_frac() -> void:
	# The cap tracks whatever this unit's own fields say, not a hard-coded number -- a unit
	# with a different move_speed or a tuned frac gets a correspondingly different ceiling.
	var dt: float = 1.0 / Replay.PHYSICS_TPS
	var u := _make_unit(32, 4)
	u.state = Unit.State.MOVING
	u.accel = 4000.0
	u.move_speed = 120.0
	u.superphysical_speed_frac = 1.3
	u.seed_sim_soldiers()
	u._sim_soldier_pos[0] -= Vector2(0.0, 600.0)
	u._approach_velocity = u.facing * u.move_speed
	var cap: float = u.move_speed * u.superphysical_speed_frac
	var worst_speed := 0.0
	for _tick in range(15):
		var before: Vector2 = u._sim_soldier_pos[0]
		SoldierBodies.step(u, dt)
		u.position += u._approach_velocity * dt
		worst_speed = maxf(worst_speed, before.distance_to(u._sim_soldier_pos[0]) / dt)
	assert_true(worst_speed <= cap + 0.01,
		"the cap follows this unit's own move_speed (%.1f) and superphysical_speed_frac (%.2f), not a fixed constant"
			% [u.move_speed, u.superphysical_speed_frac])


# --- on-slot carried velocity (knockback preservation) ------------------------------
# When a body sits exactly on its formation slot (dist <= MIN_DIST), an external impulse
# such as melee knockback or collision push must not be discarded by on-slot arrival
# clamping -- the carried velocity must decay naturally via friction and steering.

func test_on_slot_body_preserves_carried_knockback_velocity_through_step() -> void:
	var dt: float = 1.0 / Replay.PHYSICS_TPS
	var u := _make_unit(40, 4)
	u.state = Unit.State.FIGHTING
	u.seed_sim_soldiers()
	# Body 0 sits exactly on its slot (dist == 0.0 after seeding).
	var initial_slot: Vector2 = u.soldier_world_slots(u.soldiers)[0]
	assert_eq(u._sim_soldier_pos[0], initial_slot, "body 0 starts exactly on slot")

	# Apply an external knockback impulse to the stationary on-slot body.
	var knockback := Vector2(100.0, 0.0)
	u._sim_body_vel[0] = knockback

	SoldierBodies.step(u, dt)

	# The velocity should be preserved, having only decayed by one tick of friction and steering.
	var resulting_speed: float = u._sim_body_vel[0].length()
	assert_true(resulting_speed > 95.0,
		"carried knockback speed (%.2f wu/s) must not be zeroed on an on-slot body" % resulting_speed)
	assert_true(u._sim_soldier_pos[0].distance_to(initial_slot) > 1.0,
		"on-slot body carrying knockback must advance away from slot by its integrated displacement")


func test_corridor_to_slot_monotonic_scaling_routes_direct() -> void:
	var u := _make_unit(55, 60)
	u.state = Unit.State.MOVING
	u.facing = Vector2.DOWN
	u._approach_velocity = Vector2.DOWN * 40.0
	u.seed_sim_soldiers()
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var slot_idx: int = 0
	var own_slot: Vector2 = slots[slot_idx]
	var ang: float = u.soldier_block_world_angle()
	var rank_pitch: float = u.rank_pitch_wu()
	var spacing: float = u.file_pitch_wu()

	# Place body in the same quadrant with inward contraction displacement:
	var t_local: Vector2 = (own_slot - u.position).rotated(-ang)
	var p_local: Vector2 = Vector2(t_local.x * 1.5, t_local.y * 1.5)
	u._sim_soldier_pos[slot_idx] = u.position + p_local.rotated(ang)

	var to_target: Vector2 = SoldierBodies.arrival_target(u, slot_idx, own_slot, u.soldiers, SettledFrac.settled_frac(u), not u.is_turning())
	var target_pos: Vector2 = u._sim_soldier_pos[slot_idx] + to_target
	var target_local: Vector2 = (target_pos - u.position).rotated(-ang)

	assert_almost_eq(target_local.x, t_local.x, 0.1,
		"monotonic quadrant contraction must route directly to slot, not detour via flank")
	assert_almost_eq(target_local.y, t_local.y, 0.1,
		"monotonic quadrant contraction must route directly to slot y")


func test_corridor_to_slot_tight_to_loose_extreme_ratio_routes_direct() -> void:
	var u := _make_unit(55, 60)
	u.state = Unit.State.MOVING
	u.facing = Vector2.DOWN
	u._approach_velocity = Vector2.DOWN * 40.0
	u.seed_sim_soldiers()
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var slot_idx: int = 0
	var own_slot: Vector2 = slots[slot_idx]
	var ang: float = u.soldier_block_world_angle()

	# k = 0.25 represents instant switch from TIGHT (scale 1.0) to LOOSE (scale 4.0):
	var t_local: Vector2 = (own_slot - u.position).rotated(-ang)
	var p_local: Vector2 = Vector2(t_local.x * 0.25, t_local.y * 0.25)
	u._sim_soldier_pos[slot_idx] = u.position + p_local.rotated(ang)

	var to_target: Vector2 = SoldierBodies.arrival_target(u, slot_idx, own_slot, u.soldiers, SettledFrac.settled_frac(u), not u.is_turning())
	var target_pos: Vector2 = u._sim_soldier_pos[slot_idx] + to_target
	var target_local: Vector2 = (target_pos - u.position).rotated(-ang)

	assert_almost_eq(target_local.x, t_local.x, 0.1,
		"tight-to-loose 0.25 scale ratio must route directly to slot")
	assert_almost_eq(target_local.y, t_local.y, 0.1,
		"tight-to-loose 0.25 scale ratio must route directly to slot y")


func test_corridor_to_slot_loose_to_tight_extreme_ratio_routes_direct() -> void:
	var u := _make_unit(55, 60)
	u.state = Unit.State.MOVING
	u.facing = Vector2.DOWN
	u._approach_velocity = Vector2.DOWN * 40.0
	u.seed_sim_soldiers()
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var slot_idx: int = 0
	var own_slot: Vector2 = slots[slot_idx]
	var ang: float = u.soldier_block_world_angle()

	# k = 4.0 represents instant switch from LOOSE (scale 4.0) to TIGHT (scale 1.0):
	var t_local: Vector2 = (own_slot - u.position).rotated(-ang)
	var p_local: Vector2 = Vector2(t_local.x * 4.0, t_local.y * 4.0)
	u._sim_soldier_pos[slot_idx] = u.position + p_local.rotated(ang)

	var to_target: Vector2 = SoldierBodies.arrival_target(u, slot_idx, own_slot, u.soldiers, SettledFrac.settled_frac(u), not u.is_turning())
	var target_pos: Vector2 = u._sim_soldier_pos[slot_idx] + to_target
	var target_local: Vector2 = (target_pos - u.position).rotated(-ang)

	assert_almost_eq(target_local.x, t_local.x, 0.1,
		"loose-to-tight 4.0 scale ratio must route directly to slot")
	assert_almost_eq(target_local.y, t_local.y, 0.1,
		"loose-to-tight 4.0 scale ratio must route directly to slot y")


func test_corridor_to_slot_loose_to_testudo_extreme_ratio_routes_direct() -> void:
	var u := _make_unit(55, 60)
	u.state = Unit.State.MOVING
	u.facing = Vector2.DOWN
	u._approach_velocity = Vector2.DOWN * 40.0
	u.seed_sim_soldiers()
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var slot_idx: int = 0
	var own_slot: Vector2 = slots[slot_idx]
	var ang: float = u.soldier_block_world_angle()

	# k = 0.15 represents instant switch from LOOSE (scale 4.0) to TESTUDO (scale 0.6):
	var t_local: Vector2 = (own_slot - u.position).rotated(-ang)
	var p_local: Vector2 = Vector2(t_local.x * 0.15, t_local.y * 0.15)
	u._sim_soldier_pos[slot_idx] = u.position + p_local.rotated(ang)

	var to_target: Vector2 = SoldierBodies.arrival_target(u, slot_idx, own_slot, u.soldiers, SettledFrac.settled_frac(u), not u.is_turning())
	var target_pos: Vector2 = u._sim_soldier_pos[slot_idx] + to_target
	var target_local: Vector2 = (target_pos - u.position).rotated(-ang)

	assert_almost_eq(target_local.x, t_local.x, 0.1,
		"loose-to-testudo 0.15 scale ratio must route directly to slot")
	assert_almost_eq(target_local.y, t_local.y, 0.1,
		"loose-to-testudo 0.15 scale ratio must route directly to slot y")


func test_corridor_to_slot_testudo_to_loose_extreme_ratio_routes_direct() -> void:
	var u := _make_unit(55, 60)
	u.state = Unit.State.MOVING
	u.facing = Vector2.DOWN
	u._approach_velocity = Vector2.DOWN * 40.0
	u.seed_sim_soldiers()
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var slot_idx: int = 0
	var own_slot: Vector2 = slots[slot_idx]
	var ang: float = u.soldier_block_world_angle()

	# k = 6.6667 represents instant switch from TESTUDO (scale 0.6) to LOOSE (scale 4.0):
	var t_local: Vector2 = (own_slot - u.position).rotated(-ang)
	var p_local: Vector2 = Vector2(t_local.x * (4.0 / 0.6), t_local.y * (4.0 / 0.6))
	u._sim_soldier_pos[slot_idx] = u.position + p_local.rotated(ang)

	var to_target: Vector2 = SoldierBodies.arrival_target(u, slot_idx, own_slot, u.soldiers, SettledFrac.settled_frac(u), not u.is_turning())
	var target_pos: Vector2 = u._sim_soldier_pos[slot_idx] + to_target
	var target_local: Vector2 = (target_pos - u.position).rotated(-ang)

	assert_almost_eq(target_local.x, t_local.x, 0.1,
		"testudo-to-loose extreme scale ratio must route directly to slot")
	assert_almost_eq(target_local.y, t_local.y, 0.1,
		"testudo-to-loose extreme scale ratio must route directly to slot y")




func test_lane_follower_caps_overtaking_body_under_file_major() -> void:
	var u := _make_unit(55, 60)
	u.relational_keeping = false   # a test of the slot grid
	u.seed_sim_soldiers()
	u.state = Unit.State.MOVING
	u.facing = Vector2.DOWN
	u._approach_velocity = Vector2.DOWN * 40.0
	var files: int = u.formation_files(u.soldiers)
	assert_true(files > 0, "unit must have positive files")
	u._ensure_file_assignment(u.soldiers, files)

	# Pick two soldiers in the same file:
	var file_0_bodies: Array = []
	for i in range(u.soldiers):
		if u._sim_soldier_file[i] == 0:
			file_0_bodies.append(i)
	assert_true(file_0_bodies.size() >= 2, "must have at least 2 bodies in file 0")
	var front_idx: int = file_0_bodies[0]
	var rear_idx: int = file_0_bodies[1]

	# Place rear body directly behind front body within follow distance:
	var front_pos := Vector2(800.0, 300.0)
	var rear_pos := Vector2(800.0, 294.0)
	u._sim_soldier_pos[front_idx] = front_pos
	u._sim_soldier_pos[rear_idx] = rear_pos
	u._sim_body_vel[front_idx] = Vector2.DOWN * 10.0
	u._sim_body_vel[rear_idx] = Vector2.DOWN * 80.0

	SoldierBodies.step(u, 1.0 / 60.0)

	assert_lte(u._sim_body_vel[rear_idx].y, u._sim_body_vel[front_idx].y + 0.1,
		"rear soldier in file lane must be capped to front soldier forward speed")


func test_lane_follower_exempts_squared_formation() -> void:
	var u := _make_unit(56, 60)
	u.seed_sim_soldiers()
	u.state = Unit.State.MOVING
	u.formation_mode = Unit.FORMATION_SQUARE
	u.facing = Vector2.DOWN
	u._approach_velocity = Vector2.DOWN * 40.0
	assert_true(u.in_square(), "unit must be in square formation")

	var front_idx: int = 0
	var rear_idx: int = 1
	var front_pos := Vector2(800.0, 300.0)
	var rear_pos := Vector2(800.0, 294.0)
	u._sim_soldier_pos[front_idx] = front_pos
	u._sim_soldier_pos[rear_idx] = rear_pos
	u._sim_body_vel[front_idx] = Vector2.DOWN * 10.0
	u._sim_body_vel[rear_idx] = Vector2.DOWN * 80.0

	SoldierBodies.step(u, 1.0 / 60.0)

	# In square, neighbor math is bypassed so bodies follow standard steering without file-lane speed clamp:
	assert_gt(u._sim_body_vel[rear_idx].y, 20.0,
		"squared formation must bypass file-lane speed follower clamp")


func test_same_unit_standoff_separates_mid_transit_bodies_within_speed_cap() -> void:
	var u := _make_unit(42, 2)
	u.frontage_override = 1
	u.position = Vector2(0.0, 50.0)
	SoldierBodies.seed(u)
	# The crowding below is the kind a re-slot leaves behind, so arm the settle watch
	# directly (as set_frontage() would have) rather than going through the setter and
	# disturbing the frontage_override fixed above. Without an armed window the pass skips
	# and the two bodies would still drift apart along their own file (their slots sit a
	# rank pitch apart), which would let this test pass without the standoff running at all.
	u._standoff_settle_until_tick = Engine.get_physics_frames() + 200
	# Two same-unit bodies placed 0.5 wu apart laterally:
	u._sim_soldier_pos[0] = Vector2(0.0, 0.0)
	u._sim_soldier_pos[1] = Vector2(0.5, 0.0)
	var body_radius: float = u.soldier_body_radius()
	var two_bodies: float = body_radius * 2.0
	var min_sep: float = SoldierBodies.STANDOFF_MIN_SEP_FRAC * minf(two_bodies, minf(u.file_pitch_wu(), u.rank_pitch_wu()))
	var cap: float = u.move_speed * u.superphysical_speed_frac
	var separated: bool = false
	# Both bodies sit on the SAME single file (frontage_override = 1), so their shared
	# target column pulls them laterally toward each other at the same time the standoff
	# pushes them apart -- and since both bodies start 50 wu short of their own slot (see
	# the seed position above), that convergent arrival pull only grows stronger as their
	# own approach speed ramps up. The standoff push is deliberately NOT folded into the
	# bodies' persisted velocity (see SoldierBodies.step's own comment on step_vel vs
	# new_vel), so it has to win this tug-of-war fresh every tick rather than off
	# accumulated momentum -- measured, it first crosses min_sep at tick 103. 180 ticks (3s)
	# gives real margin over that without masking a genuine regression (a broken standoff
	# never reaches min_sep at all, regardless of budget).
	for tick in range(180):
		SoldierBodies.step(u, 1.0 / 60.0)
		var d: float = (u._sim_soldier_pos[0] - u._sim_soldier_pos[1]).length()
		assert_lte(u._sim_body_vel[0].length(), cap + 0.01,
			"body 0 speed must stay below speed cap")
		assert_lte(u._sim_body_vel[1].length(), cap + 0.01,
			"body 1 speed must stay below speed cap")
		if d >= min_sep:
			separated = true
			break
	assert_true(separated,
		"two mid-transit bodies placed 0.5 wu apart must separate to >= min_sep (%.2f wu)" % min_sep)


func test_same_unit_standoff_does_not_disturb_settled_tight_formation() -> void:
	var u := _make_unit(42, 16)
	u.formation_mode = Unit.FORMATION_TIGHT
	u.seed_sim_soldiers()
	# Arm the settle window so the pass's "all bodies settled" early return is the one
	# actually exercised here, rather than the pass never running at all.
	u._standoff_settle_until_tick = Engine.get_physics_frames() + 60
	var initial_positions: PackedVector2Array = u._sim_soldier_pos.duplicate()
	var sb_constants: Dictionary = (load("res://scripts/SoldierBodies.gd") as Script).get_script_constant_map()
	assert_true(sb_constants.has("STANDOFF_MIN_SEP_FRAC"),
		"STANDOFF_MIN_SEP_FRAC constant must be present on SoldierBodies")
	var frac: float = float(sb_constants.get("STANDOFF_MIN_SEP_FRAC", 0.0))
	assert_gt(frac, 0.0, "STANDOFF_MIN_SEP_FRAC must be positive")
	var max_disp: float = 0.0
	for tick in range(60):
		SoldierBodies.step(u, 1.0 / 60.0)
		for i in range(u.soldiers):
			var disp: float = (u._sim_soldier_pos[i] - initial_positions[i]).length()
			if disp > max_disp:
				max_disp = disp
	assert_lt(max_disp, 0.01,
		"settled TIGHT formation at rest must not be disturbed by standoff (max disp %.4f wu)" % max_disp)


func test_same_unit_standoff_never_exceeds_superphysical_threshold_in_one_tick() -> void:
	var u := _make_unit(42, 2)
	u.frontage_override = 1
	u.position = Vector2(0.0, 50.0)
	SoldierBodies.seed(u)
	# Two bodies placed 0.05 wu apart -- the kind of crowding a re-slot leaves behind, so
	# arm the settle watch directly (as set_frontage() would have) rather than going
	# through the setter and disturbing the frontage_override this test fixes above:
	u._standoff_settle_until_tick = Engine.get_physics_frames() + 60
	var d_start: float = 0.05
	u._sim_soldier_pos[0] = Vector2(0.0, 0.0)
	u._sim_soldier_pos[1] = Vector2(d_start, 0.0)
	SoldierBodies.step(u, 1.0 / 60.0)
	var d_after: float = (u._sim_soldier_pos[0] - u._sim_soldier_pos[1]).length()
	# Separation must push them apart in this tick:
	assert_gt(d_after, d_start + 0.1,
		"standoff must actively separate crowded bodies in one tick")
	# Speed in this tick must stay within the unit's jog_speed cap for an IDLE unit:
	var cap: float = u.jog_speed
	assert_lte(u._sim_body_vel[0].length(), cap + 0.01,
		"body 0 velocity must stay within jog_speed cap (%.2f wu/s) for an IDLE unit" % cap)
	assert_lte(u._sim_body_vel[1].length(), cap + 0.01,
		"body 1 velocity must stay within jog_speed cap (%.2f wu/s) for an IDLE unit" % cap)


func test_same_unit_standoff_skips_the_pass_outside_an_armed_settle_window() -> void:
	var u := _make_unit(42, 2)
	u.relational_keeping = false   # a test of the slot grid
	u.frontage_override = 1
	u.position = Vector2(0.0, 50.0)
	SoldierBodies.seed(u)
	# Same crowded pair as the sibling one-tick test above, but with NO settle window armed
	# and a non-FIGHTING state -- the shape an ordinary marching unit is in on every tick
	# that isn't a re-slot. The window defaults to -1 ("never armed"), which is already
	# behind any real physics-frame count, so the pass must skip without ever separating
	# these two crowded bodies.
	assert_eq(u._standoff_settle_until_tick, -1,
		"sanity: a fresh unit's settle window starts unarmed")
	# The pair stands crowded halfway between its two seeded slots, so each man is within a
	# file pitch of his own: a block in good order, which the pass leaves alone (a block
	# whose men stand well off their slots is policed; see the off-slot test below).
	var mid: Vector2 = (u._sim_soldier_pos[0] + u._sim_soldier_pos[1]) * 0.5
	assert_lt(mid.distance_to(u._sim_soldier_pos[0]),
		u.standoff_off_slot_pitches * u.file_pitch_wu(),
		"sanity: the crowded pair stands within the off-slot gate of its slots")
	var d_start: float = 0.05
	u._sim_soldier_pos[0] = mid
	u._sim_soldier_pos[1] = mid + Vector2(d_start, 0.0)
	SoldierBodies.step(u, 1.0 / 60.0)
	# Lateral (x) separation, not full 2D distance: both bodies also drift toward their
	# rank slots on arrival, and that motion alone could satisfy a distance-only check
	# even if the standoff pass wrongly ran.
	var dx_after: float = absf(u._sim_soldier_pos[1].x - u._sim_soldier_pos[0].x)
	assert_almost_eq(dx_after, d_start, 0.01,
		"an unarmed, non-fighting unit must not run the standoff pass even when crowded")


func test_same_unit_standoff_runs_while_a_man_stands_well_off_his_slot() -> void:
	var u := _make_unit(42, 2)
	u.frontage_override = 1
	u.position = Vector2(0.0, 50.0)
	SoldierBodies.seed(u)
	# No settle window and not fighting, but the crowded pair stands about 50 wu from its
	# slots, well beyond standoff_off_slot_pitches file pitches: men walking back to their
	# slots from that far off are kept apart, so the pass runs and separates them.
	assert_eq(u._standoff_settle_until_tick, -1,
		"sanity: a fresh unit's settle window starts unarmed")
	var d_start: float = 0.05
	u._sim_soldier_pos[0] = Vector2(0.0, 0.0)
	u._sim_soldier_pos[1] = Vector2(d_start, 0.0)
	assert_gt(u._sim_soldier_pos[0].distance_to(u.soldier_world_slots(u.soldiers)[0]),
		u.standoff_off_slot_pitches * u.file_pitch_wu(),
		"sanity: man 0 stands well off his slot")
	SoldierBodies.step(u, 1.0 / 60.0)
	var dx_after: float = absf(u._sim_soldier_pos[1].x - u._sim_soldier_pos[0].x)
	assert_gt(dx_after, d_start + 0.1,
		"a block with a man well off his slot must run the standoff pass")


func test_same_unit_standoff_off_slot_threshold_is_the_units_own() -> void:
	var u := _make_unit(42, 2)
	u.frontage_override = 1
	u.position = Vector2(0.0, 50.0)
	SoldierBodies.seed(u)
	# The same crowded pair about 50 wu from its slots, but this block only polices men
	# farther off than that, so the pass is skipped and the pair stays crowded.
	var d_start: float = 0.05
	u._sim_soldier_pos[0] = Vector2(0.0, 0.0)
	u._sim_soldier_pos[1] = Vector2(d_start, 0.0)
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var off_wu: float = maxf(u._sim_soldier_pos[0].distance_to(slots[0]),
			u._sim_soldier_pos[1].distance_to(slots[1]))
	u.standoff_off_slot_pitches = (off_wu + 10.0) / u.file_pitch_wu()
	SoldierBodies.step(u, 1.0 / 60.0)
	var dx_after: float = absf(u._sim_soldier_pos[1].x - u._sim_soldier_pos[0].x)
	assert_almost_eq(dx_after, d_start, 0.01,
		"a block whose own threshold lies beyond its farthest man must skip the standoff pass")


func test_same_unit_standoff_runs_after_set_frontage_arms_the_settle_window() -> void:
	var u := _make_unit(42, 2)
	u.position = Vector2(0.0, 50.0)
	# set_frontage() is one of the pass's own re-slot sites: calling it (a real frontage
	# change, matching the file-doubling maneuver's own call path) must arm the settle
	# window itself, with no test-only backdoor into the private field.
	u.set_frontage(1)
	SoldierBodies.seed(u)
	assert_gt(u._standoff_settle_until_tick, Engine.get_physics_frames() - 1,
		"sanity: set_frontage() must arm the settle window for at least this tick")
	var d_start: float = 0.05
	u._sim_soldier_pos[0] = Vector2(0.0, 0.0)
	u._sim_soldier_pos[1] = Vector2(d_start, 0.0)
	SoldierBodies.step(u, 1.0 / 60.0)
	# Lateral (x) separation, not full 2D distance: both bodies also drift toward their
	# rank slots on arrival, and that motion alone could satisfy a distance-only check
	# even if the standoff pass never ran.
	var dx_after: float = absf(u._sim_soldier_pos[1].x - u._sim_soldier_pos[0].x)
	assert_gt(dx_after, d_start + 0.1,
		"a unit inside set_frontage()'s own armed settle window must still separate crowded bodies")


func test_leaving_a_fight_arms_the_standoff_settle_window() -> void:
	var u := _make_unit(42, 8)
	SoldierBodies.seed(u)
	assert_eq(u._standoff_settle_until_tick, -1,
		"sanity: a fresh unit's settle window starts unarmed")
	# Two ordinary ticks while FIGHTING record that state as the previous-tick reading
	# without arming anything (a fight in progress is covered by the always-run branch,
	# not by a window); the melee press packs the block below pitch meanwhile.
	u.state = Unit.State.FIGHTING
	u._arm_standoff_on_leaving_fight_or_rout()
	u._arm_standoff_on_leaving_fight_or_rout()
	assert_eq(u._standoff_settle_until_tick, -1,
		"a fight in progress must not arm a window of its own")
	# The enemy dies or routs and the unit drops back to IDLE: its first non-fighting tick
	# must arm the watch, since the packed block now has to walk back out to pitch spacing.
	u.state = Unit.State.IDLE
	u._arm_standoff_on_leaving_fight_or_rout()
	assert_gt(u._standoff_settle_until_tick, Engine.get_physics_frames(),
		"leaving FIGHTING arms the settle window for the re-spread that follows")
	# A rally arms it the same way: the bodies were scattered by the flight. The helper runs
	# ahead of _physics_process's rout branch, so a routing tick really does record ROUTING.
	var v := _make_unit(43, 8)
	SoldierBodies.seed(v)
	v.state = Unit.State.ROUTING
	v._arm_standoff_on_leaving_fight_or_rout()
	v.state = Unit.State.IDLE
	v._arm_standoff_on_leaving_fight_or_rout()
	assert_gt(v._standoff_settle_until_tick, Engine.get_physics_frames(),
		"rallying out of ROUTING arms the settle window")


func test_same_unit_standoff_does_not_disturb_settled_testudo_formation() -> void:
	var u := _make_unit(42, 16)
	u.formation_mode = Unit.FORMATION_TESTUDO
	u.seed_sim_soldiers()
	# Arm the settle window so the pass's "all bodies settled" early return is the one
	# actually exercised here, rather than the pass never running at all.
	u._standoff_settle_until_tick = Engine.get_physics_frames() + 60
	var initial_positions: PackedVector2Array = u._sim_soldier_pos.duplicate()
	var max_disp: float = 0.0
	for tick in range(60):
		SoldierBodies.step(u, 1.0 / 60.0)
		for i in range(u.soldiers):
			var disp: float = (u._sim_soldier_pos[i] - initial_positions[i]).length()
			if disp > max_disp:
				max_disp = disp
	assert_lt(max_disp, 0.01,
		"settled TESTUDO formation at rest must not be disturbed by standoff (max disp %.4f wu)" % max_disp)


func test_same_unit_standoff_skips_engaged_bodies() -> void:
	var u := _make_unit(42, 4)
	u.frontage_override = 2
	u.position = Vector2(0.0, 50.0)
	u.state = Unit.State.FIGHTING
	SoldierBodies.seed(u)
	# Two files, two ranks: the front rank (indices 0, 1) sits further along the unit's
	# facing (larger y -- facing is DOWN) than the rear rank (indices 2, 3), so
	# body_tier_soldier_indices() -- one rank deep here, since body diameter == rank pitch
	# -- selects exactly the front pair as engaged. Both pairs start crowded by the same
	# d_start, so the only thing that can tell them apart is the per-body engaged skip:
	var d_start: float = 0.05
	u._sim_soldier_pos[0] = Vector2(0.0, 10.0)
	u._sim_soldier_pos[1] = Vector2(d_start, 10.0)
	u._sim_soldier_pos[2] = Vector2(0.0, 0.0)
	u._sim_soldier_pos[3] = Vector2(d_start, 0.0)
	SoldierBodies.step(u, 1.0 / 60.0)
	# The engaged front pair must NOT be pushed apart laterally -- SoldierEnemyContact
	# knockback owns their separation while they are in contact:
	var dx_front_after: float = absf(u._sim_soldier_pos[1].x - u._sim_soldier_pos[0].x)
	assert_almost_eq(dx_front_after, d_start, 0.01,
		"the engaged front pair must not be pushed apart laterally by same-unit standoff")
	# The unengaged rear pair, in the SAME fighting regiment, must still separate in the
	# same tick: this is what proves the skip is scoped to the engaged bodies rather than
	# disabling the whole pass while the unit fights (a fighting regiment can still stack
	# crowded bodies behind its front rank, e.g. after routing an enemy it can't reach).
	var dx_rear_after: float = absf(u._sim_soldier_pos[3].x - u._sim_soldier_pos[2].x)
	assert_gt(dx_rear_after, d_start + 0.1,
		"the unengaged rear pair in a fighting regiment must still be separated")


func test_same_unit_standoff_skips_front_pair_during_engaged_linger() -> void:
	var u := _make_unit(42, 4)
	u.frontage_override = 2
	u.position = Vector2(0.0, 50.0)
	SoldierBodies.seed(u)
	# Arm the engaged-linger latch directly, as tick_engaged() would right after a
	# regiment stops FIGHTING: is_engaged() (and so body_tier_soldier_indices()) must
	# still read the front rank as engaged for ENGAGED_LINGER seconds afterward, even
	# though state itself is no longer FIGHTING.
	u._engaged_linger = Unit.ENGAGED_LINGER
	# The rear pair below is placed crowded exactly the way a re-slot leaves bodies -- arm
	# the settle watch directly, the same as the sibling one-tick test above.
	u._standoff_settle_until_tick = Engine.get_physics_frames() + 60
	var d_start: float = 0.05
	u._sim_soldier_pos[0] = Vector2(0.0, 10.0)
	u._sim_soldier_pos[1] = Vector2(d_start, 10.0)
	u._sim_soldier_pos[2] = Vector2(0.0, 0.0)
	u._sim_soldier_pos[3] = Vector2(d_start, 0.0)
	SoldierBodies.step(u, 1.0 / 60.0)
	var dx_front_after: float = absf(u._sim_soldier_pos[1].x - u._sim_soldier_pos[0].x)
	assert_almost_eq(dx_front_after, d_start, 0.01,
		"a lingering-engaged front pair must not be pushed apart right after FIGHTING ends")
	var dx_rear_after: float = absf(u._sim_soldier_pos[3].x - u._sim_soldier_pos[2].x)
	assert_gt(dx_rear_after, d_start + 0.1,
		"the unengaged rear pair must still separate while the front pair is lingering-engaged")


func test_same_unit_standoff_returns_early_when_min_sep_is_at_the_floor() -> void:
	var u := _make_unit(42, 2)
	u.frontage_override = 1
	u.position = Vector2(0.0, 50.0)
	SoldierBodies.seed(u)
	# Two fully coincident bodies -- as crowded as bodies can get, so any non-degenerate
	# call to _separate_same_unit would push them apart. Shrink the formation pitch until
	# STANDOFF_MIN_SEP_FRAC * min(two_bodies, min_pitch) drops at/below
	# STANDOFF_MIN_SEP_FLOOR: at that floor a separation smaller than the floor isn't
	# worth resolving, so the pass must return an empty array before ever building the
	# spatial hash or computing a push.
	u.file_pitch = 0.001
	u.rank_pitch = 0.001
	# Arm the settle watch so this call reaches the min-sep-floor check below rather than
	# returning early via the unarmed-window gate before ever computing min_sep.
	u._standoff_settle_until_tick = Engine.get_physics_frames() + 60
	u._sim_soldier_pos[0] = Vector2(0.0, 0.0)
	u._sim_soldier_pos[1] = Vector2(0.0, 0.0)
	var target_slots: PackedVector2Array = PackedVector2Array()
	target_slots.resize(2)
	target_slots[0] = Vector2(0.0, 1000.0)
	target_slots[1] = Vector2(0.0, 1000.0)
	var is_engaged := PackedByteArray()
	is_engaged.resize(2)
	var sep_vel: PackedVector2Array = SoldierBodies._separate_same_unit(
		u, 2, target_slots, is_engaged, 1.0 / 60.0)
	# If the STANDOFF_MIN_SEP_FLOOR check were removed, min_sep would still be a small
	# positive number, and these two coincident (d == 0) bodies would still be closer than
	# it -- the pairwise loop would compute a real push via its tie-break axis rather than
	# an empty result, so this assertion fails without the early return.
	assert_true(sep_vel.is_empty(),
		"the pass must return early once min_sep drops to/below STANDOFF_MIN_SEP_FLOOR")


func test_same_unit_standoff_skips_while_maneuver_turning() -> void:
	var u := _make_unit(42, 2)
	u.frontage_override = 1
	u.position = Vector2(0.0, 50.0)
	SoldierBodies.seed(u)
	# An in-place maneuver turn (e.g. a combat engage re-face) rotates bodies rigidly --
	# there is no crossing to resolve, so the standoff must not fight it. _engage_turn_target
	# is the cheapest of is_maneuver_turning()'s three underlying conditions to arm directly,
	# with no Order/current_order scaffolding needed.
	u._engage_turn_target = Vector2.RIGHT
	assert_true(u.is_maneuver_turning(), "sanity: the unit reads as maneuver-turning")
	var d_start: float = 0.05
	u._sim_soldier_pos[0] = Vector2(0.0, 0.0)
	u._sim_soldier_pos[1] = Vector2(d_start, 0.0)
	SoldierBodies.step(u, 1.0 / 60.0)
	var dx_after: float = absf(u._sim_soldier_pos[1].x - u._sim_soldier_pos[0].x)
	assert_almost_eq(dx_after, d_start, 0.01,
		"crowded bodies must not be pushed apart by standoff while maneuver-turning")


func test_same_unit_standoff_runs_during_reform_hold_of_a_block_in_good_order() -> void:
	var u := _make_unit(42, 2)
	u.frontage_override = 1
	u.position = Vector2(0.0, 50.0)
	SoldierBodies.seed(u)
	# A REFORM leaf hold (the drilled countermarch/rear-move's parked re-square) parks the
	# march while the ranks re-square -- _reform_holding() reads this straight off the
	# active leaf's own reform_timer, so arming it needs no composite order, just a single
	# leaf with a positive timer.
	u.current_order = Order.new_move(u.position)
	u.current_order.reform_timer = 1.0
	assert_true(u._reform_holding(), "sanity: the unit reads as reform-holding")
	# No settle window and not fighting, so the hold is the only thing that can run the pass.
	assert_eq(u._standoff_settle_until_tick, -1,
		"sanity: a fresh unit's settle window starts unarmed")
	# The pair stands crowded halfway between its two seeded slots, each man within the
	# off-slot gate of his own: a block in good order, whose men can still walk into each
	# other as they settle, as two neighbours trading places do.
	var mid: Vector2 = (u._sim_soldier_pos[0] + u._sim_soldier_pos[1]) * 0.5
	assert_lt(mid.distance_to(u._sim_soldier_pos[0]),
		u.standoff_off_slot_pitches * u.file_pitch_wu(),
		"sanity: the crowded pair stands within the off-slot gate of its slots")
	var d_start: float = 0.05
	u._sim_soldier_pos[0] = mid
	u._sim_soldier_pos[1] = mid + Vector2(d_start, 0.0)
	SoldierBodies.step(u, 1.0 / 60.0)
	var dx_after: float = absf(u._sim_soldier_pos[1].x - u._sim_soldier_pos[0].x)
	assert_gt(dx_after, d_start + 0.1,
		"a REFORM hold must run the standoff pass even while every man is near his slot")


## The standoff push _separate_same_unit gives body 0 of a pair standing `d` apart along x,
## with the two bodies' stored velocities set to `v0` and `v1`: in a REFORM hold when
## `holding`, otherwise under an armed settle window. With `foe_state` set, one man of an
## enemy unit in that state stands `foe_gap` from body 0: running when `foe_running`, and the
## pair's block marching on his unit when `foe_aimed_at`.
func _standoff_push_on_first_of_pair(d: float, v0: Vector2, v1: Vector2,
		holding: bool = true, foe_state: int = -1, foe_gap: float = 0.0,
		foe_running: bool = false, foe_aimed_at: bool = false) -> Vector2:
	var u := _make_unit(42, 2)
	u.frontage_override = 1
	u.position = Vector2(0.0, 50.0)
	SoldierBodies.seed(u)
	var foe: Unit = null
	if foe_state >= 0:
		foe = _make_unit(43, 1)
		foe.team = u.team + 1
		foe.position = Vector2(0.0, -foe_gap)
		SoldierBodies.seed(foe)
		foe._sim_soldier_pos[0] = foe.position
		foe.state = foe_state
		foe.engaged_soldier_indices(1)   # as its melee picks them, each tick it fights
		SoldierFightingMen.remember(foe)   # and saves the pick at the end of its tick,
		foe._fighting_tick = SoldierFlight.tick - 1   # as though on the battle tick before this one
		if foe_running:
			foe._sim_flight_dir = PackedVector2Array([Vector2.UP])
		elif foe_state == Unit.State.ROUTING:
			foe._sim_flight_dir = PackedVector2Array([Vector2.ZERO])   # standing to fight
		if foe_aimed_at:
			u.target_enemy = foe
	if holding:
		u.current_order = Order.new_move(u.position)
		u.current_order.reform_timer = 1.0
	else:
		u._standoff_settle_until_tick = Engine.get_physics_frames() + 60
	u._sim_soldier_pos[0] = Vector2(0.0, 0.0)
	u._sim_soldier_pos[1] = Vector2(d, 0.0)
	u._sim_body_vel[0] = v0
	u._sim_body_vel[1] = v1
	if foe != null:
		SoldierTouch.mark([u, foe])   # which of the pair's bodies touch the foe's (none: a runner's)
	var target_slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var is_engaged := PackedByteArray()
	is_engaged.resize(2)
	SoldierPress.reset()   # the field changed within this frame
	var sep_vel: PackedVector2Array = SoldierBodies._separate_same_unit(
		u, 2, target_slots, is_engaged, 1.0 / 60.0)
	if foe != null:
		remove_child(foe)   # out of the tree, so the next call in the same test does not see it
	assert_eq(sep_vel.size(), 2, "sanity: the pass ran for the crowded pair")
	return sep_vel[0] if sep_vel.size() == 2 else Vector2.ZERO


## The standoff push on the first of a pair `d` apart, each man a few wu off a place of his own
## (nearer than the out-of-good-order distance), in a REFORM hold or not.
func _standoff_push_near_places(d: float, v0: Vector2, v1: Vector2, holding: bool) -> Vector2:
	var u := _make_unit(42, 2)
	u.frontage_override = 1
	u.position = Vector2(0.0, 50.0)
	SoldierBodies.seed(u)
	u.state = Unit.State.MOVING
	if holding:
		u.current_order = Order.new_move(u.position)
		u.current_order.reform_timer = 1.0
	else:
		u._standoff_settle_until_tick = Engine.get_physics_frames() + 60
	u._sim_soldier_pos[0] = Vector2(0.0, 0.0)
	u._sim_soldier_pos[1] = Vector2(d, 0.0)
	u._sim_body_vel[0] = v0
	u._sim_body_vel[1] = v1
	var places := PackedVector2Array([Vector2(0.0, 3.0), Vector2(d, 3.0)])
	var sep_vel: PackedVector2Array = SoldierBodies._separate_same_unit(
		u, 2, places, PackedByteArray([0, 0]), 1.0 / 60.0)
	return sep_vel[0] if sep_vel.size() == 2 else Vector2.ZERO


func test_a_pair_near_its_places_takes_only_the_push_in_a_hold_as_outside_one() -> void:
	var probe := _make_unit(42, 2)
	probe.frontage_override = 1
	var d: float = _standoff_min_sep(probe) * SoldierBodies.STANDOFF_CONTACT_SEP_FRAC * 0.5
	var still: Vector2 = _standoff_push_near_places(d, Vector2.ZERO, Vector2.ZERO, true)
	assert_lt(still.x, 0.0, "sanity: the pair is inside the standoff distance and is pushed")
	var closing: Vector2 = _standoff_push_near_places(d, Vector2.ZERO, Vector2(-10.0, 0.0), true)
	assert_almost_eq(closing.x, still.x, 0.001,
			"in a hold a pair near its places takes only the push")
	var out: Vector2 = _standoff_push_near_places(d, Vector2.ZERO, Vector2(-10.0, 0.0), false)
	var out_still: Vector2 = _standoff_push_near_places(d, Vector2.ZERO, Vector2.ZERO, false)
	assert_almost_eq(out.x, out_still.x, 0.001,
			"outside a hold a pair near its places takes only the push")


## A unit's standoff distance, as _separate_same_unit derives it.
func _standoff_min_sep(u: Unit) -> float:
	var min_pitch: float = minf(u.file_pitch_wu(), u.rank_pitch_wu())
	return SoldierBodies.STANDOFF_MIN_SEP_FRAC * minf(u.soldier_body_radius() * 2.0, min_pitch)


func test_same_unit_standoff_cancels_closing_speed_inside_the_contact_band() -> void:
	var probe := _make_unit(42, 2)
	probe.frontage_override = 1
	var contact_sep: float = _standoff_min_sep(probe) * SoldierBodies.STANDOFF_CONTACT_SEP_FRAC
	var d: float = contact_sep * 0.5
	# Body 1 walks into body 0 at 10 wu/s while body 0 stands: each takes half of that
	# closing speed on top of the overlap push, well inside the per-man cap here.
	var still: Vector2 = _standoff_push_on_first_of_pair(d, Vector2.ZERO, Vector2.ZERO)
	var closing: Vector2 = _standoff_push_on_first_of_pair(d, Vector2.ZERO, Vector2(-10.0, 0.0))
	assert_almost_eq(closing.x - still.x, -5.0, 0.001,
		"a closing pair inside the contact band must take half its closing speed each")
	assert_almost_eq(closing.y, still.y, 0.001, "the cancel acts along the pair axis only")
	# Walking apart, the pair keeps only the overlap push.
	var opening: Vector2 = _standoff_push_on_first_of_pair(d, Vector2.ZERO, Vector2(10.0, 0.0))
	assert_almost_eq(opening.x, still.x, 0.001,
		"a pair already walking apart must take no closing cancel")


func test_same_unit_standoff_cancels_closing_speed_outside_a_reform_hold_too() -> void:
	var probe := _make_unit(42, 2)
	probe.frontage_override = 1
	var d: float = _standoff_min_sep(probe) * SoldierBodies.STANDOFF_CONTACT_SEP_FRAC * 0.5
	# The same closing pair inside the contact band, but in a settle window rather than a
	# hold: the band is the pair's own rule, so the block's state does not switch it off.
	var still: Vector2 = _standoff_push_on_first_of_pair(d, Vector2.ZERO, Vector2.ZERO, false)
	var closing: Vector2 = _standoff_push_on_first_of_pair(
		d, Vector2.ZERO, Vector2(-10.0, 0.0), false)
	assert_lt(still.x, 0.0, "sanity: the pair is inside the standoff distance and is pushed")
	assert_almost_eq(closing.x - still.x, -5.0, 0.001,
		"outside a REFORM hold a closing pair takes half its closing speed each as well")


## The standoff's push on each of two men `d` apart, both far off their places, running at each
## other at `pace` each, in a block whose state is `state`.
## His own jog is `jog`, or the default with 0.
func _meet_running(d: float, pace: float, state: int, jog: float = 0.0) -> PackedVector2Array:
	var u := _make_unit(42, 2)
	if jog > 0.0:
		u.jog_speed = jog
	u.frontage_override = 1
	u.position = Vector2(0.0, 50.0)
	SoldierBodies.seed(u)
	u.state = state
	u._standoff_settle_until_tick = Engine.get_physics_frames() + 60
	u._sim_soldier_pos[0] = Vector2.ZERO
	u._sim_soldier_pos[1] = Vector2(d, 0.0)
	u._sim_body_vel[0] = Vector2(pace, 0.0)
	u._sim_body_vel[1] = Vector2(-pace, 0.0)
	SoldierPress.reset()
	return SoldierBodies._separate_same_unit(u, 2, u.soldier_world_slots(2),
			PackedByteArray([0, 0]), 1.0 / 60.0)


func test_two_men_meeting_at_a_run_are_stopped_whatever_their_block_is_doing() -> void:
	var probe := _make_unit(42, 2)
	probe.frontage_override = 1
	var d: float = _standoff_min_sep(probe) * SoldierBodies.STANDOFF_CONTACT_SEP_FRAC * 0.5
	var run: float = 0.9 * probe.move_speed
	assert_gt(run, probe.jog_speed, "precondition: faster than a jog")
	for state in [Unit.State.IDLE, Unit.State.MOVING, Unit.State.FIGHTING]:
		var still: PackedVector2Array = _meet_running(d, 0.0, state)
		var met: PackedVector2Array = _meet_running(d, run, state)
		assert_almost_eq(met[0].x - still[0].x, -run, 0.01,
				"state %d: the first man's run is stopped whole" % state)
		assert_almost_eq(met[1].x - still[1].x, run, 0.01,
				"state %d: and the second man's" % state)


func test_two_crowded_men_step_apart_no_faster_than_their_jog_whatever_their_block_is_doing() -> void:
	var slow: float = 0.5 * SoldierBodies.STANDOFF_MAX_SPEED
	for state in [Unit.State.IDLE, Unit.State.MOVING, Unit.State.FIGHTING]:
		var push: PackedVector2Array = _meet_running(0.01, 0.0, state, slow)
		assert_between(push[1].length(), 0.99 * slow, slow + 0.001,
				"state %d: on one spot, each steps aside at his jog" % state)


## How much more body 0 of a pair off its places is pushed back when body 1 closes at 10 wu/s
## (-5 with the band, 0 with the push alone), with one man of an enemy unit in `state` standing
## `gap` from body 0: running when `running`, and the block's target when `aimed_at`.
func _band_cut(state: int, gap: float, running: bool = false, aimed_at: bool = false) -> float:
	var probe := _make_unit(42, 2)
	probe.frontage_override = 1
	var d: float = _standoff_min_sep(probe) * SoldierBodies.STANDOFF_CONTACT_SEP_FRAC * 0.5
	var still: Vector2 = _standoff_push_on_first_of_pair(
		d, Vector2.ZERO, Vector2.ZERO, true, state, gap, running, aimed_at)
	var closing: Vector2 = _standoff_push_on_first_of_pair(
		d, Vector2.ZERO, Vector2(-10.0, 0.0), true, state, gap, running, aimed_at)
	return closing.x - still.x


func test_a_man_near_a_fighting_foe_man_is_in_the_press() -> void:
	var probe := _make_unit(42, 2)
	var reach: float = probe.soldier_reach()
	var touching: float = probe.soldier_body_radius()   # nearer than the two bodies' radii
	assert_almost_eq(_band_cut(Unit.State.IDLE, touching), 0.0, 0.001,
		"a foe body against his own holds the pair in the press")
	assert_almost_eq(_band_cut(Unit.State.FIGHTING, 0.5 * reach), 0.0, 0.001,
		"so does a foe man who fought last tick within his reach")
	assert_almost_eq(_band_cut(Unit.State.ROUTING, touching), 0.0, 0.001,
		"and a routed man standing to fight, body to body")


func test_a_man_near_no_fighting_foe_man_is_walking_back() -> void:
	var probe := _make_unit(42, 2)
	probe.frontage_override = 1
	var reach: float = probe.soldier_reach()
	var d: float = _standoff_min_sep(probe) * SoldierBodies.STANDOFF_CONTACT_SEP_FRAC * 0.5
	var idle := Unit.State.IDLE
	assert_almost_eq(_band_cut(idle, 0.5 * reach), -5.0, 0.001,
		"a foe man only within his reach of the block, and not engaged, fights no one of it")
	assert_almost_eq(_band_cut(idle, 1.5 * reach, false, true), -5.0, 0.001,
		"the block marching on him does not make him fight")
	assert_almost_eq(_band_cut(Unit.State.ROUTING, probe.soldier_body_radius(), true), -5.0, 0.001,
		"a routed man running fights no one, even body to body")
	assert_almost_eq(_band_cut(Unit.State.FIGHTING, 1.5 * reach), -5.0, 0.001,
		"a foe man who fought last tick past his reach does not hold him")
	assert_almost_eq(_band_cut(Unit.State.FIGHTING, 2.0 * reach + d + 1.0), -5.0, 0.001,
		"nor one farther off still")


func test_same_unit_standoff_leaves_closing_speed_outside_the_contact_band() -> void:
	var probe := _make_unit(42, 2)
	probe.frontage_override = 1
	var min_sep: float = _standoff_min_sep(probe)
	var contact_sep: float = min_sep * SoldierBodies.STANDOFF_CONTACT_SEP_FRAC
	# Inside the standoff distance but outside the contact band: the overlap push alone.
	var d: float = (contact_sep + min_sep) * 0.5
	var still: Vector2 = _standoff_push_on_first_of_pair(d, Vector2.ZERO, Vector2.ZERO)
	var closing: Vector2 = _standoff_push_on_first_of_pair(d, Vector2.ZERO, Vector2(-10.0, 0.0))
	assert_lt(still.x, 0.0, "sanity: the pair is inside the standoff distance and is pushed")
	assert_almost_eq(closing.x, still.x, 0.001,
		"a closing pair outside the contact band must take only the overlap push")


func test_same_unit_standoff_runs_during_reform_hold_of_a_scrambled_block() -> void:
	var u := _make_unit(42, 2)
	u.frontage_override = 1
	u.position = Vector2(0.0, 50.0)
	SoldierBodies.seed(u)
	# A REFORM hold of a block whose men stand well off their slots, as a fight leaves a
	# block before it re-forms on a new order: the men walk back each straight at his own
	# slot, so the hold is no pass-through and the pass keeps them apart.
	u.current_order = Order.new_move(u.position)
	u.current_order.reform_timer = 1.0
	assert_true(u._reform_holding(), "sanity: the unit reads as reform-holding")
	var d_start: float = 0.05
	u._sim_soldier_pos[0] = Vector2(0.0, 0.0)
	u._sim_soldier_pos[1] = Vector2(d_start, 0.0)
	assert_gt(u._sim_soldier_pos[0].distance_to(u.soldier_world_slots(u.soldiers)[0]),
		u.standoff_off_slot_pitches * u.file_pitch_wu(),
		"sanity: man 0 stands well off his slot")
	SoldierBodies.step(u, 1.0 / 60.0)
	var dx_after: float = absf(u._sim_soldier_pos[1].x - u._sim_soldier_pos[0].x)
	assert_gt(dx_after, d_start + 0.1,
		"a REFORM hold of a block with a man well off his slot must run the standoff pass")


func test_same_unit_standoff_skips_unsettled_mirror_reform() -> void:
	var u := _make_unit(42, 2)
	u.frontage_override = 1
	u.position = Vector2(0.0, 50.0)
	SoldierBodies.seed(u)
	# A still-in-flight mirror reform (an about-face fold whose bodies have not yet reached
	# their re-squared slots) is a genuine file-lane crossing in progress. Placing both bodies
	# well away from their formation slots keeps _reform_bodies_settled() reading false, the
	# unsettled state a fresh mirror fold leaves behind -- and placing the PAIR genuinely
	# crowded (closer than min_sep, the same 0.05 wu spacing
	# test_same_unit_standoff_never_exceeds_superphysical_threshold_in_one_tick above proves the
	# pass reacts to) is what makes this test discriminate: without the gate, the standoff
	# would push them apart exactly as that test demonstrates.
	u._formation_mirror_x = true
	var d_start: float = 0.05
	u._sim_soldier_pos[0] = Vector2(0.0, 0.0)
	u._sim_soldier_pos[1] = Vector2(d_start, 0.0)
	var body_radius: float = u.soldier_body_radius()
	var two_bodies: float = body_radius * 2.0
	var min_sep: float = SoldierBodies.STANDOFF_MIN_SEP_FRAC * minf(two_bodies, minf(u.file_pitch_wu(), u.rank_pitch_wu()))
	assert_lt(d_start, min_sep, "sanity: the pair starts genuinely crowded, inside min_sep")
	assert_false(u._reform_bodies_settled(), "sanity: the displaced bodies read as unsettled")
	SoldierBodies.step(u, 1.0 / 60.0)
	var d_after: float = (u._sim_soldier_pos[1] - u._sim_soldier_pos[0]).length()
	assert_almost_eq(d_after, d_start, 0.01,
		"crowded bodies must not be pushed apart by standoff during an unsettled mirror reform")


func test_same_unit_standoff_resumes_once_mirror_reform_settles() -> void:
	# TESTUDO packs bodies closer than min_sep by design (see
	# test_same_unit_standoff_does_not_disturb_settled_testudo_formation above), which is
	# what lets a small, sub-ARRIVE_EPS-scale offset below still land two neighbours' RAW
	# distance under min_sep -- a normal-pitch formation's slots sit too far apart for that.
	var u := _make_unit(42, 16)
	u.formation_mode = Unit.FORMATION_TESTUDO
	# The mirror flag is a standing bookkeeping bit that outlives the reform itself (see
	# _separate_same_unit's own doc) -- once the bodies are actually settled onto their
	# (mirror-aware) slots, the gate must drop out even though the flag is still armed, so a
	# just-rallied, still-crowded regiment still gets decompressed. Set BEFORE seeding, so
	# the freshly-seeded positions land on the mirror-aware grid rather than the unmirrored
	# one -- soldier_world_slots() (which both seed_sim_soldiers() and
	# _reform_bodies_settled() read) changes what every index's slot IS once the flag is
	# armed, not just the two indices this test goes on to displace.
	u._formation_mirror_x = true
	u.seed_sim_soldiers()
	# A just-rallied regiment is inside its reform's settle watch -- arm it directly, the
	# same as the one-tick tests above, so the resumed pass (not the arrival pull back to
	# each body's own slot, which would also widen the pair) is what this asserts on.
	u._standoff_settle_until_tick = Engine.get_physics_frames() + 60
	# Displace one neighbouring pair laterally, toward each other, by a distance BETWEEN the
	# standoff's own tight per-body arrival epsilon (ARRIVE_EPS, 0.05 wu) and the REFORM
	# leaf's own loose settle epsilon (REFORM_SETTLE_EPS, 1.0 wu): _reform_bodies_settled()
	# -- the gate's own settle check -- reads the whole unit as settled, while the standoff's
	# own is_settled (which uses the tighter ARRIVE_EPS) still reads both of THESE two as
	# unsettled, so the "and" both-settled skip does not itself account for the push staying
	# off -- isolating the mirror gate itself.
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	u._sim_soldier_pos[0] = slots[0] + Vector2(0.4, 0.0)
	u._sim_soldier_pos[1] = slots[1] + Vector2(-0.4, 0.0)
	assert_true(u._reform_bodies_settled(),
		"sanity: a 0.4 wu offset settles under REFORM_SETTLE_EPS")
	var d_start: float = (u._sim_soldier_pos[1] - u._sim_soldier_pos[0]).length()
	SoldierBodies.step(u, 1.0 / 60.0)
	var d_after: float = (u._sim_soldier_pos[1] - u._sim_soldier_pos[0]).length()
	assert_gt(d_after, d_start + 0.01,
		"standoff must still separate crowded bodies once the mirror reform has settled")


func test_same_unit_standoff_skips_a_dead_body() -> void:
	var u := _make_unit(42, 3)
	u.frontage_override = 1
	u.position = Vector2(0.0, 50.0)
	SoldierBodies.seed(u)
	# Three crowded bodies, one of them already dead: the dead body must neither push nor
	# be pushed (it is skipped from the settled scan, the spatial-hash population, and the
	# pairwise loop alike -- see the three "hp <= 0.0" continues in _separate_same_unit).
	u._sim_soldier_hp[0] = 0.0
	# Placed crowded exactly as a re-slot leaves bodies -- arm the settle watch directly,
	# the same as the one-tick tests above, so the pass actually runs this tick.
	u._standoff_settle_until_tick = Engine.get_physics_frames() + 60
	var d_start: float = 0.05
	u._sim_soldier_pos[0] = Vector2(0.0, 0.0)
	u._sim_soldier_pos[1] = Vector2(d_start, 0.0)
	u._sim_soldier_pos[2] = Vector2(0.0, d_start)
	SoldierBodies.step(u, 1.0 / 60.0)
	# The standoff push between bodies 0 and 1 acts along the shared X axis they were
	# placed on; the unit's own arrival term (unaffected by hp) separately eases body 0
	# toward its slot along Y regardless of standoff, so check the X axis specifically
	# rather than the full position, which would also catch that unrelated Y drift.
	assert_almost_eq(u._sim_soldier_pos[0].x, 0.0, 0.001,
		"a dead body must not be pushed laterally by the standoff")
	# The live pair (1, 2) is still crowded and must still separate normally, proving the
	# dead body's exclusion did not also silently disable the pass for everyone else:
	var live_d_after: float = (u._sim_soldier_pos[1] - u._sim_soldier_pos[2]).length()
	assert_gt(live_d_after, d_start,
		"the two live crowded bodies must still be pushed apart")


func test_same_unit_standoff_skips_a_broken_body() -> void:
	var u := _make_unit(42, 3)
	u.frontage_override = 1
	u.position = Vector2(0.0, 50.0)
	SoldierBodies.seed(u)
	# Same shape as the dead-body case above, for the sibling "broken" exclusion: a routed
	# individual carries no formation discipline left to police, so it must not be pushed
	# (or push anyone else) by the same-unit standoff.
	u._sim_soldier_broken[0] = 1
	# Same reasoning as the dead-body sibling test above: arm the settle watch directly so
	# the pass actually runs on this crowded-but-otherwise-marching unit.
	u._standoff_settle_until_tick = Engine.get_physics_frames() + 60
	var d_start: float = 0.05
	u._sim_soldier_pos[0] = Vector2(0.0, 0.0)
	u._sim_soldier_pos[1] = Vector2(d_start, 0.0)
	u._sim_soldier_pos[2] = Vector2(0.0, d_start)
	SoldierBodies.step(u, 1.0 / 60.0)
	# See the sibling dead-body test above for why this checks X specifically rather than
	# the full position (arrival still eases the body toward its slot along Y regardless
	# of the broken flag).
	assert_almost_eq(u._sim_soldier_pos[0].x, 0.0, 0.001,
		"a broken body must not be pushed laterally by the standoff")
	var live_d_after: float = (u._sim_soldier_pos[1] - u._sim_soldier_pos[2]).length()
	assert_gt(live_d_after, d_start,
		"the two unbroken crowded bodies must still be pushed apart")

