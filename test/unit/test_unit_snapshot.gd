extends GutTest
## Unit.to_snapshot_dict()/apply_snapshot_dict(): the per-unit round-trip
## Battle.capture_snapshot()/restore_snapshot() relies on. Pure field copies -- no tree
## needed, so these run against bare Unit.new() instances like test_order.gd's pure style.


func _sample_unit() -> Unit:
	var u := Unit.new()
	u.uid = 7
	u.unit_name = "Spearmen 1"
	u.team = 1
	u.anti_cavalry = true
	u.is_cavalry = false
	u.is_ranged = false
	u.max_soldiers = 140
	u.attack = 11
	u.defense = 8
	u.move_speed = 200.0
	u.walk_speed = 50.0
	u.jog_speed = 90.0
	u.stamina_rest_regen_per_s = 4.2
	u.stamina_walk_regen_per_s = 1.5
	u.stamina_jog_drain_per_s = 3.3
	u.stamina_sprint_drain_per_s = 7.7
	u.back_speed_fraction = 0.35
	u.accel = 20.0
	u.decel = 45.0
	u.attack_range = 60.0
	u.weapon_type_id = LoadoutRegistry.WEAPON_SPEAR
	u.shield_type_id = LoadoutRegistry.SHIELD_SCUTUM
	u.armor_type_id = LoadoutRegistry.ARMOR_TUNIC       # non-default, so the round-trip is provable
	u.mount_type_id = LoadoutRegistry.MOUNT_WARHORSE    # non-default, so the round-trip is provable
	u.equip_missile(LoadoutRegistry.MISSILE_PILUM)      # non-default, so the round-trip is provable
	u.missile_volley_men = 40
	u.order_response_delay = 0.5
	u.atomic_response_delay = 0.35
	u.training = 0.75
	u.disciplined = true
	u.field_bounds = Rect2(0, 0, 1600, 1000)
	u.retreat_bounds = Rect2(-50, -50, 1700, 1100)
	u.separation_radius = 12.0
	u._base_separation_radius = 18.0
	u.spacing_scale = 1.0
	u.team_color = Color(0.83, 0.35, 0.29)

	u.soldiers = 88
	u.morale = 42.5
	u.fatigue = 12.0
	u.cohesion = 0.6
	u.state = Unit.State.FIGHTING
	u.facing = Vector2(0, -1)
	u.position = Vector2(640, 380)
	u.move_target = Vector2(700, 300)
	u.has_move_target = true
	u.order_mode = 3
	u.knockback_push_indefinite = true
	u.formation_mode = Unit.FORMATION_SQUARE
	u.rank_relief = false
	u.player_group_id = 3   # non-default (defaults Unit.UNDELEGATED), so the round-trip is provable
	u.subcommander_rank_title = "Tribune"
	u.engage_reshape_mode = Unit.EngageReshapeMode.RECREATE_WIDTH
	u.tier = FormationTier.FAR
	u.far_stamina = 42.0
	u.frontage_override = 6
	u.frontage_anchor_offset = 3.5
	u._last_reshape_tick = 42
	u._last_reshape_widened = true
	u._last_redeal_tick = 43
	u._ranks_closed = true
	u._formation_angle = 1.2
	u._formation_mirror_x = true
	u.deploy_facing = Vector2(1, 0)
	u.ordered_facing = Vector2(0, 1)
	u.walk_advance = true
	u.reform_before_move = false   # non-default (the field defaults true), so the round-trip is provable
	u.file_major_reform_mode = Unit.ReformMode.AUTO   # non-default (defaults FILE_MAJOR); also
	# proves the round-trip carries the full 3-state mode, not just the bool compat view
	u._under_fire = true
	u._under_fire_can_reply = true
	u.under_fire_morale_floor = 60.0
	u._attack_cd = 0.2
	u._pin_down_exposure_cd = 0.1
	u._rout_timer = 3.0
	u._shattered = true
	u._far_tier_casualty_carry = 0.42   # the far tier's sub-soldier attrition carry
	u._order_response_timer = 0.4
	u._engaged_linger = 0.35
	u._brace_settled_time = 0.6
	u._moved_last_frame = true
	u._approach_velocity = Vector2(5, -5)
	u._current_speed = 44.0
	u._body_follow_vel = Vector2(1, 1)
	u._cycle_recharging = true
	u._cycle_foe_uid = 5   # non-default (the field defaults -1), so the round-trip is provable
	u._combat_intermixing = 0.3
	u._per_soldier_facing = true
	u._engage_turn_target = Vector2(1, 0)
	u._engage_turn_start_facing = Vector2(0, -1)
	u._engage_turn_old_files = 9
	u._reform_on_arrival = true
	u._move_order_peak_engaged_fraction = 0.55
	u.is_rearguard_detachment = true   # non-default (defaults false), so the round-trip is provable
	u._rearguard_lifetime_timer = 1.4

	u._sim_soldier_pos = PackedVector2Array([Vector2(1, 2), Vector2(3, 4)])
	u._sim_body_vel = PackedVector2Array([Vector2(0.1, 0.2)])
	u._sim_steer = PackedVector2Array([Vector2(0.5, 0.5)])
	u._sim_soldier_hp = PackedFloat32Array([90.0, 75.0])
	u._sim_soldier_weapon_id = PackedInt32Array([LoadoutRegistry.WEAPON_SPEAR])
	u._sim_soldier_shield_id = PackedInt32Array([LoadoutRegistry.SHIELD_SCUTUM])
	u._sim_soldier_shield_hold_angle = PackedFloat32Array([0.3])
	u._sim_prone = PackedFloat32Array([0.0, 1.5])
	u._sim_soldier_stamina = PackedFloat32Array([80.0, 60.0])
	u._sim_soldier_facing = PackedVector2Array([Vector2(0, -1), Vector2(0, -1)])
	u._sim_soldier_file = PackedInt32Array([0, 1])
	u._sim_soldier_broken = PackedByteArray([0, 1])
	u._file_assignment_files = 2   # non-default (the field defaults -1), so the round-trip is provable

	var move := Order.new_move(Vector2(700, 300))
	move.phase = Order.Phase.MARCH
	u.orders = [move]
	u.current_order = move
	return u


func test_reinforce_cohesion_floor_round_trips_and_defaults_for_older_snapshots() -> void:
	var original := _sample_unit()
	original.reinforce_cohesion_floor = 0.8
	var d := original.to_snapshot_dict()
	var restored := Unit.new()
	restored.apply_snapshot_dict(d)
	assert_almost_eq(restored.reinforce_cohesion_floor, 0.8, 0.001,
		"a per-unit reinforcement cohesion floor survives a replay-seek restore")
	d.erase("reinforce_cohesion_floor")
	var older := Unit.new()
	older.apply_snapshot_dict(d)
	assert_almost_eq(older.reinforce_cohesion_floor, Unit.REINFORCE_COHESION_FLOOR, 0.001,
		"a snapshot from before the field existed restores the default")


func test_drill_turn_fold_round_trips_and_defaults_for_older_snapshots() -> void:
	var original := _sample_unit()
	original._drill_turn_fold = -PI * 0.5
	var d := original.to_snapshot_dict()
	var restored := Unit.new()
	restored.apply_snapshot_dict(d)
	assert_almost_eq(restored._drill_turn_fold, -PI * 0.5, 0.0001,
		"a drill's record survives a replay-seek restore, so the next re-square still reads it")
	d.erase("drill_turn_fold")
	d["quarter_turn_fold"] = PI * 0.5
	var renamed := Unit.new()
	renamed.apply_snapshot_dict(d)
	assert_almost_eq(renamed._drill_turn_fold, PI * 0.5, 0.0001,
		"a snapshot from before the rename restores the record from its old key")
	d.erase("quarter_turn_fold")
	var older := Unit.new()
	older.apply_snapshot_dict(d)
	assert_eq(older._drill_turn_fold, 0.0, "a snapshot from before the field existed restores no record")


func test_order_square_marching_round_trips_and_defaults_for_older_snapshots() -> void:
	var original := _sample_unit()
	original._order_square_marching = true
	var d := original.to_snapshot_dict()
	var restored := Unit.new()
	restored.apply_snapshot_dict(d)
	assert_true(restored._order_square_marching,
		"whether the block marched when the order came survives a replay-seek restore")
	d.erase("order_square_marching")
	var older := Unit.new()
	older.apply_snapshot_dict(d)
	assert_false(older._order_square_marching, "a snapshot from before the field existed restores none")


func test_anchor_hold_until_tick_round_trips_and_defaults_for_older_snapshots() -> void:
	var original := _sample_unit()
	var remaining: int = 50
	original._anchor_hold_until_tick = Engine.get_physics_frames() + remaining
	var d := original.to_snapshot_dict()
	assert_eq(int(d["anchor_hold_remaining_ticks"]), remaining,
		"snapshot captures remaining ticks relative to current physics frame")

	var restored := Unit.new()
	restored.apply_snapshot_dict(d)
	assert_eq(restored._anchor_hold_until_tick, Engine.get_physics_frames() + remaining,
		"a held anchor deadline is rebased on restore so its remaining duration survives")
	assert_true(restored.position_anchor_held(),
		"restored unit anchor remains held")

	# Expired or unset deadline (-1) round-trips cleanly as -1
	original._anchor_hold_until_tick = -1
	var d_unset := original.to_snapshot_dict()
	assert_eq(int(d_unset["anchor_hold_remaining_ticks"]), -1)
	var restored_unset := Unit.new()
	restored_unset.apply_snapshot_dict(d_unset)
	assert_eq(restored_unset._anchor_hold_until_tick, -1)
	assert_false(restored_unset.position_anchor_held())

	# Older snapshot fallback: has anchor_hold_until_tick but no anchor_hold_remaining_ticks
	d.erase("anchor_hold_remaining_ticks")
	d["anchor_hold_until_tick"] = 99
	var older := Unit.new()
	older.apply_snapshot_dict(d)
	assert_eq(older._anchor_hold_until_tick, 99,
		"an older snapshot without remaining_ticks falls back to verbatim tick")

	# Oldest snapshot fallback: neither field present
	d.erase("anchor_hold_until_tick")
	var oldest := Unit.new()
	oldest.apply_snapshot_dict(d)
	assert_eq(oldest._anchor_hold_until_tick, -1,
		"a snapshot from before either field existed restores the default")


func test_standoff_settle_until_tick_rebases_and_defaults_for_older_snapshots() -> void:
	var original := _sample_unit()
	var remaining: int = 40
	original._standoff_settle_until_tick = Engine.get_physics_frames() + remaining
	var d := original.to_snapshot_dict()
	assert_eq(int(d["standoff_settle_remaining_ticks"]), remaining,
		"snapshot captures remaining standoff ticks relative to physics frame")

	var restored := Unit.new()
	restored.apply_snapshot_dict(d)
	assert_eq(restored._standoff_settle_until_tick, Engine.get_physics_frames() + remaining,
		"standoff deadline is rebased onto restore engine frame")

	# Older snapshot fallback:
	d.erase("standoff_settle_remaining_ticks")
	d["standoff_settle_until_tick"] = 120
	var older := Unit.new()
	older.apply_snapshot_dict(d)
	assert_eq(older._standoff_settle_until_tick, 120)

	d.erase("standoff_settle_until_tick")
	var oldest := Unit.new()
	oldest.apply_snapshot_dict(d)
	assert_eq(oldest._standoff_settle_until_tick, -1)


func test_sim_soldier_broken_round_trips_and_defaults_for_older_snapshots() -> void:
	var original := _sample_unit()
	original._sim_soldier_broken = PackedByteArray([0, 1])
	var d := original.to_snapshot_dict()
	var restored := Unit.new()
	restored.apply_snapshot_dict(d)
	assert_eq(Array(restored._sim_soldier_broken), [0, 1],
		"individual broken flags survive a replay-seek restore")
	d.erase("sim_soldier_broken")
	var older := Unit.new()
	older.apply_snapshot_dict(d)
	assert_eq(older._sim_soldier_broken.size(), 0,
		"a snapshot from before the field existed restores an empty array")


func test_to_snapshot_dict_round_trips_every_captured_field() -> void:
	var original := _sample_unit()
	var d := original.to_snapshot_dict()

	var restored := Unit.new()
	restored.apply_snapshot_dict(d)

	assert_eq(restored.uid, original.uid)
	assert_eq(restored.unit_name, original.unit_name)
	assert_eq(restored.team, original.team)
	assert_eq(restored.max_soldiers, original.max_soldiers)
	assert_eq(restored.attack_range, original.attack_range)
	assert_eq(restored.weapon_type_id, original.weapon_type_id)
	assert_eq(restored.armor_type_id, original.armor_type_id)
	assert_eq(restored.mount_type_id, original.mount_type_id)
	assert_eq(restored.missile_type_id, original.missile_type_id)
	assert_almost_eq(restored.missile_range, original.missile_range, 0.001)
	assert_almost_eq(restored.missile_interval, original.missile_interval, 0.001)
	assert_almost_eq(restored.missile_damage_factor, original.missile_damage_factor, 0.001)
	assert_eq(restored.missile_volley_men, original.missile_volley_men)
	assert_almost_eq(restored.missile_accuracy_at_max, original.missile_accuracy_at_max, 0.001)
	assert_almost_eq(restored.missile_launch_angle, original.missile_launch_angle, 0.001)
	assert_eq(restored.missile_ammo, original.missile_ammo)
	assert_almost_eq(restored.missile_gravity, original.missile_gravity, 0.001)
	assert_almost_eq(restored.under_fire_morale_floor, original.under_fire_morale_floor, 0.001)
	assert_almost_eq(restored.under_fire_morale_erosion, original.under_fire_morale_erosion, 0.001)
	assert_almost_eq(restored.detection_range, original.detection_range, 0.001)
	assert_almost_eq(restored.skirmish_kite_distance, original.skirmish_kite_distance, 0.001)
	assert_almost_eq(restored.order_response_delay, original.order_response_delay, 0.001)
	assert_almost_eq(restored.atomic_response_delay, original.atomic_response_delay, 0.001,
		"a spawn-customized drill beat survives a replay-seek snapshot restore")
	assert_almost_eq(restored.stamina_rest_regen_per_s, original.stamina_rest_regen_per_s, 0.001)
	assert_almost_eq(restored.stamina_walk_regen_per_s, original.stamina_walk_regen_per_s, 0.001)
	assert_almost_eq(restored.stamina_jog_drain_per_s, original.stamina_jog_drain_per_s, 0.001)
	assert_almost_eq(restored.stamina_sprint_drain_per_s, original.stamina_sprint_drain_per_s, 0.001)
	assert_eq(restored.disciplined, original.disciplined)
	assert_eq(restored.field_bounds, original.field_bounds)
	assert_eq(restored.retreat_bounds, original.retreat_bounds)
	assert_eq(restored.team_color, original.team_color)

	assert_eq(restored.soldiers, original.soldiers)
	assert_almost_eq(restored.morale, original.morale, 0.001)
	assert_eq(d["morale_ladder"], original.morale_ladder_name())
	assert_eq(d["combat_status"], original.combat_status_name())
	assert_eq(restored.state, original.state)
	assert_eq(restored.facing, original.facing)
	assert_eq(restored.position, original.position)
	assert_eq(restored.has_move_target, original.has_move_target)
	assert_eq(restored.order_mode, original.order_mode)
	assert_eq(restored.formation_mode, original.formation_mode)
	assert_eq(restored.tier, original.tier)
	assert_almost_eq(restored.far_stamina, original.far_stamina, 0.001)
	assert_eq(restored.player_group_id, original.player_group_id,
		"Battle AI phase 4: player delegation survives a snapshot round-trip")
	assert_eq(restored.subcommander_rank_title, original.subcommander_rank_title)
	assert_eq(restored.walk_advance, original.walk_advance)
	assert_eq(restored.reform_before_move, original.reform_before_move)
	assert_eq(restored.file_major_reform_mode, original.file_major_reform_mode)
	assert_eq(restored.file_major_reform, original.file_major_reform)
	assert_eq(restored._file_assignment_files, original._file_assignment_files)
	assert_eq(restored.frontage_override, original.frontage_override)
	assert_eq(restored._formation_angle, original._formation_angle)
	assert_eq(restored._shattered, original._shattered)
	assert_eq(restored._under_fire, original._under_fire)
	assert_eq(restored._under_fire_can_reply, original._under_fire_can_reply)
	assert_eq(restored._rout_timer, original._rout_timer)
	assert_eq(restored._far_tier_casualty_carry, original._far_tier_casualty_carry,
		"the far tier's sub-soldier casualty carry survives a restore -- a mid-fight rewind"
		+ " must resume from the same fraction, not from zero")
	assert_eq(restored._engaged_linger, original._engaged_linger,
		"the engaged afterglow window survives a restore -- is_engaged() must not flip")
	assert_eq(restored._brace_settled_time, original._brace_settled_time,
		"the brace settle timer survives a restore -- soldier_brace() must not flip")
	assert_eq(restored._approach_velocity, original._approach_velocity)
	assert_eq(restored._cycle_foe_uid, original._cycle_foe_uid,
			"the foe a cycle charge's way back was taken off survives a restore")
	assert_eq(restored.current_speed, original.current_speed)
	assert_eq(restored._engage_turn_target, original._engage_turn_target)
	assert_eq(restored._engage_turn_old_files, original._engage_turn_old_files)
	assert_almost_eq(restored._move_order_peak_engaged_fraction,
			original._move_order_peak_engaged_fraction, 0.001,
			"an unconsumed disengage-time peak survives a replay-seek restore -- a snapshot" \
			+ " reload must not silently resume a guarded MOVE a straight playthrough would cancel")
	assert_eq(restored.is_rearguard_detachment, original.is_rearguard_detachment,
			"a rearguard detachment keeps its identity across a snapshot round-trip --" \
			+ " it has no per-unit trace elsewhere to fall back on if this were dropped")
	assert_almost_eq(restored._rearguard_lifetime_timer, original._rearguard_lifetime_timer, 0.001,
			"and its removal timer survives too, or a rewound rearguard would never be cleaned up")

	assert_eq(Array(restored._sim_soldier_pos), Array(original._sim_soldier_pos))
	assert_eq(Array(restored._sim_soldier_hp), Array(original._sim_soldier_hp))
	assert_eq(Array(restored._sim_prone), Array(original._sim_prone))
	assert_eq(Array(restored._sim_soldier_stamina), Array(original._sim_soldier_stamina))
	assert_eq(Array(restored._sim_soldier_facing), Array(original._sim_soldier_facing))
	assert_eq(Array(restored._sim_soldier_weapon_id), Array(original._sim_soldier_weapon_id))
	assert_eq(Array(restored._sim_soldier_file), Array(original._sim_soldier_file))
	assert_eq(Array(restored._sim_soldier_broken), Array(original._sim_soldier_broken))

	assert_eq(restored.orders.size(), 1)
	assert_eq(restored.orders[0].type, Order.Type.MOVE)
	assert_eq(restored.orders[0].phase, Order.Phase.MARCH)
	assert_eq(restored.orders[0].target_pos, Vector2(700, 300))
	assert_eq(restored.current_order, restored.orders[0],
			"current_order is re-derived as orders[0], not double-serialized")


func test_snapshot_dict_carries_target_references_as_bare_uids_not_live_refs() -> void:
	var attacker := _sample_unit()
	var enemy := Unit.new()
	enemy.uid = 99
	attacker.target_enemy = enemy
	attacker.support_target = enemy
	attacker._engage_turn_enemy = enemy

	var d := attacker.to_snapshot_dict()

	assert_eq(int(d["target_enemy_uid"]), 99)
	assert_eq(int(d["support_target_uid"]), 99)
	assert_eq(int(d["engage_turn_enemy_uid"]), 99)

	# apply_snapshot_dict alone never resolves these -- that's the caller's (Battle's)
	# second-pass job, once every unit in the snapshot exists. A freshly restored unit
	# has no live target until that pass runs.
	var restored := Unit.new()
	restored.apply_snapshot_dict(d)
	assert_null(restored.target_enemy)
	assert_null(restored.support_target)
	assert_null(restored._engage_turn_enemy)


func test_a_unit_with_no_targets_or_orders_reports_sentinel_uids_and_an_empty_queue() -> void:
	var u := Unit.new()
	u.uid = 1
	var d := u.to_snapshot_dict()
	assert_eq(int(d["target_enemy_uid"]), -1)
	assert_eq(int(d["support_target_uid"]), -1)
	assert_eq(int(d["engage_turn_enemy_uid"]), -1)
	assert_eq((d["orders"] as Array).size(), 0)


func test_mutating_the_original_units_arrays_after_capture_does_not_alter_the_snapshot() -> void:
	# to_snapshot_dict() must duplicate() its packed arrays -- otherwise a later live tick
	# that resizes/rewrites the unit's own _sim_soldier_pos would silently corrupt an
	# already-cached snapshot (see ReplaySnapshotCache, which can hold this dict for many
	# ticks before a rewind ever reads it back).
	var u := _sample_unit()
	var d := u.to_snapshot_dict()
	u._sim_soldier_pos[0] = Vector2(999, 999)
	assert_eq((d["sim_soldier_pos"] as PackedVector2Array)[0], Vector2(1, 2),
			"the cached snapshot's array is an independent copy")


func test_an_older_snapshot_missing_sight_range_falls_back_to_type_derived_default() -> void:
	var u := _sample_unit()
	var d := u.to_snapshot_dict()
	d.erase("sight_range")
	var restored := Unit.new()
	restored.apply_snapshot_dict(d)
	assert_eq(restored.sight_range, Unit.DEFAULT_SIGHT_SCALE * restored.sight_multiplier(),
			"missing sight_range falls back to the type-derived default")


func test_snapshot_restore_defaults_legacy_missile_and_range_fields() -> void:
	var original := _sample_unit()
	var d := original.to_snapshot_dict()
	d.erase("missile_type_id")
	d.erase("missile_range")
	d.erase("missile_interval")
	d.erase("missile_damage_factor")
	d.erase("missile_volley_men")
	d.erase("missile_accuracy_at_max")
	d.erase("missile_launch_angle")
	d.erase("missile_ammo")
	d.erase("missile_gravity")
	d.erase("under_fire_morale_floor")
	d.erase("under_fire_morale_erosion")
	d.erase("under_fire_can_reply")
	d.erase("detection_range")
	d.erase("skirmish_kite_distance")

	var restored := Unit.new()
	restored.apply_snapshot_dict(d)

	assert_eq(restored.missile_type_id, LoadoutRegistry.MISSILE_BOW)
	assert_almost_eq(restored.missile_range, Unit.RANGED_RANGE, 0.001)
	assert_almost_eq(restored.missile_interval, Unit.RANGED_INTERVAL, 0.001)
	assert_almost_eq(restored.missile_damage_factor, Unit.RANGED_DAMAGE_FACTOR, 0.001)
	assert_eq(restored.missile_volley_men, Unit.RANGED_VOLLEY_MEN)
	assert_almost_eq(restored.missile_accuracy_at_max, Unit.RANGED_ACCURACY_AT_MAX, 0.001)
	assert_almost_eq(restored.missile_launch_angle, ProjectilePhysics.ANGLE_ARCED, 0.001)
	assert_eq(restored.missile_ammo, MissileProfile.AMMO_UNLIMITED)
	assert_almost_eq(restored.missile_gravity, ProjectileField.GRAVITY, 0.001)
	assert_almost_eq(restored.under_fire_morale_floor, UnitMorale.UNDER_FIRE_MORALE_FLOOR, 0.001)
	assert_almost_eq(restored.under_fire_morale_erosion, UnitMorale.UNDER_FIRE_MORALE_EROSION_PER_SEC, 0.001)
	assert_false(restored._under_fire_can_reply)
	assert_almost_eq(restored.detection_range, Unit.DETECTION_RANGE, 0.001)
	assert_almost_eq(restored.skirmish_kite_distance, Unit.SKIRMISH_KITE_DISTANCE, 0.001)


func test_spawn_role_tunables_and_late_state_round_trip() -> void:
	# A restore respawns a fresh node, so anything not in the snapshot reverts to its
	# default: a rewound general stopped being the general, and a tuned unit lost its
	# tuning. Every value below differs from the field's default.
	var values := {
		"is_general": true, "line_index": 2,
		"_withdrawal_peeling": true, "_separation_velocity": Vector2(3.5, -1.25),
		"_is_facing_turning": true, "_far_flee_pace": 61.5,
		"_sim_pulling_up": PackedByteArray([1, 0]), "_fought_uids": PackedInt32Array([3]),
		"_fighting_men": PackedInt32Array([0, 2]), "_fighting_men_prev": PackedInt32Array([1]),
		"_fighting_tick": 41,
		"_sim_flight_dir": PackedVector2Array([Vector2(0, 1)]),
		"_sim_is_cornered": PackedByteArray([1]), "_sim_flight_own": PackedByteArray([9]),
		"rout_follow_shares": PackedFloat64Array([1.0, 2.0, 0.0]),
		"rout_refuge_shares": PackedFloat64Array([0.0, 1.0]),
		"_sim_chase_dir": PackedVector2Array([Vector2(1, 0), Vector2.ZERO]),
		"_sim_riding_back": PackedByteArray([0, 1]),
		"_sim_rounds": PackedVector2Array([WayHome.STRAIGHT, Vector2(40, 60)]),
		"rout_reaction_time": 1.75, "foot_pursuit": SoldierFootPursuit.Mode.SHORT,
		"horse_pursuit": SoldierTakeUp.Mode.ON_SIGHT, "cornered": SoldierBreakOut.Mode.CUT,
		"_grid_lag": 0.375, "_grid_lag_rate": -0.25, "_grid_lag_resquare": true,
		"_resquare_pending": true, "_contact_clear_time": 0.125,
		"_absorbed_fold": -0.125, "_absorbed_drill_turn": 1.5,
		"_fallback_mirror_x": true,
		"order_clear_step": 12.0, "order_clear_tolerance": 2.5,
		"formed_turn_tracking_frac": 0.4, "melee_press_fraction": 0.33,
		"routing_melee_press_fraction": 0.21, "disengage_step_distance": 77.0,
		"rearguard_sacrifice_frac": 0.15, "rearguard_delay_sec": 6.5,
		"rout_time": 9.0, "shatter_strength_frac": 0.11, "rally_morale_threshold": 33.0,
		"rout_refuge": SoldierFlight.Refuge.LINES, "rout_follow": SoldierFlight.Follow.ALONE,
		"rout_herding": 0.25, "rout_refuge_weight": 2.0, "rally_deal": Unit.RallyDeal.OWN,
		"rout_herd_radius": 60.0,
		"melee_front_line_scale": 0.25, "melee_front_line_min_cos": 0.8,
		"melee_side_contact_max_cos": 0.6, "interior_strike_margin": 7.5,
		"melee_reface_fold_footprint_scale": 0.5, "combat_reface_snap_turn": 0.125,
		"_combat_wheel_rate": -0.375, "_combat_wheel_offset": 0.625,
		"_combat_wheel_last_offset": 0.875, "_combat_wheel_behind": true, "_combat_wheel_enemy_uid": 7,
		"_combat_wheel_bearing": -1.25,
		"flanking_maneuver_wrap_files": 6, "flanking_maneuver_cooldown_ticks": 90,
		"flanking_maneuver_hysteresis": 3,
	}
	var original := _sample_unit()
	var fresh := Unit.new()
	for field in values:
		assert_ne(fresh.get(field), values[field], "%s: the test value must differ from the default" % field)
		original.set(field, values[field])
	fresh.free()
	var restored := Unit.new()
	restored.apply_snapshot_dict(original.to_snapshot_dict())
	for field in values:
		assert_eq(restored.get(field), values[field], "%s survives a snapshot round trip" % field)
	restored.free()


func test_newly_captured_fields_default_for_older_snapshots() -> void:
	# A snapshot cached before these fields were captured still applies, and each field
	# keeps the value a freshly spawned unit starts with.
	var d := _sample_unit().to_snapshot_dict()
	var fields := {
		"is_general": "is_general", "line_index": "line_index",
		"withdrawal_peeling": "_withdrawal_peeling", "separation_velocity": "_separation_velocity",
		"is_facing_turning": "_is_facing_turning",
		"far_flee_pace": "_far_flee_pace", "sim_pulling_up": "_sim_pulling_up",
		"fought_uids": "_fought_uids", "fighting_men": "_fighting_men",
		"fighting_men_prev": "_fighting_men_prev", "fighting_tick": "_fighting_tick",
		"sim_flight_dir": "_sim_flight_dir", "sim_chase_dir": "_sim_chase_dir",
		"sim_riding_back": "_sim_riding_back", "sim_rounds": "_sim_rounds",
		"sim_is_cornered": "_sim_is_cornered", "sim_flight_own": "_sim_flight_own",
		"grid_lag": "_grid_lag", "grid_lag_rate": "_grid_lag_rate", "grid_lag_resquare": "_grid_lag_resquare",
		"resquare_pending": "_resquare_pending", "contact_clear_time": "_contact_clear_time",
		"absorbed_fold": "_absorbed_fold", "absorbed_drill_turn": "_absorbed_drill_turn",
		"fallback_mirror_x": "_fallback_mirror_x",
		"combat_wheel_rate": "_combat_wheel_rate", "combat_wheel_offset": "_combat_wheel_offset",
		"combat_wheel_ticks_ago": "_combat_wheel_tick",
		"combat_wheel_last_offset": "_combat_wheel_last_offset", "combat_wheel_behind": "_combat_wheel_behind",
		"combat_wheel_enemy_uid": "_combat_wheel_enemy_uid", "combat_wheel_bearing": "_combat_wheel_bearing",
		"cycle_foe_uid": "_cycle_foe_uid",
	}
	for tunable in ["order_clear_step", "order_clear_tolerance", "formed_turn_tracking_frac",
			"melee_press_fraction", "routing_melee_press_fraction", "disengage_step_distance",
			"rearguard_sacrifice_frac", "rearguard_delay_sec", "rout_time", "shatter_strength_frac",
			"rally_morale_threshold", "rout_refuge", "rout_follow",
			"rout_follow_shares", "rout_refuge_shares", "rout_herding", "rout_herd_radius",
			"rout_refuge_weight", "rally_deal", "rout_reaction_time", "foot_pursuit",
			"horse_pursuit", "cornered", "melee_front_line_scale",
			"melee_front_line_min_cos",
			"melee_side_contact_max_cos", "interior_strike_margin",
			"melee_reface_fold_footprint_scale", "combat_reface_snap_turn", "flanking_maneuver_wrap_files",
			"flanking_maneuver_cooldown_ticks", "flanking_maneuver_hysteresis"]:
		fields[tunable] = tunable
	for key in fields:
		d.erase(key)
	var fresh := Unit.new()
	var restored := Unit.new()
	restored.apply_snapshot_dict(d)
	for key in fields:
		assert_eq(restored.get(fields[key]), fresh.get(fields[key]), "%s falls back to the default" % key)
	fresh.free()
	restored.free()
