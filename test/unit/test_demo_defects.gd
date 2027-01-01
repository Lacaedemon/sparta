extends GutTest
## DemoDefects: the deterministic defect metrics behind algorithmic demo review.
## All-pure module, so every test builds synthetic geometry directly -- a slot grid and
## body arrays with a known, constructed defect -- and asserts the metric detects exactly
## that defect and nothing else. Thresholds come from the same motion_ref shape the FULL
## state dump emits, so these tests also pin the analyzer's input contract.

const SPACING := 9.0
## Sample ticks whose third sample lies thousands of ticks after the stale stamp at tick 0:
## far past any reshape window, so a window anchored to the stamp has expired by then.
const LATE_TICKS := [0, 60, 6000, 6060, 6120]
## The men read wrong when the front-left four by four of an eight-by-eight block stand turned a
## quarter turn round in place: its sixteen men, and the four men behind it (32-35), who have
## another man than their leader ahead of them.
const QUARTER_TURN_READ := 20


func _grid(files: int, ranks: int, spacing: float, origin: Vector2 = Vector2.ZERO,
		angle: float = 0.0) -> Array:
	var out: Array = []
	for r in range(ranks):
		for f in range(files):
			var local := Vector2(
					(f - (files - 1) * 0.5) * spacing,
					(r - (ranks - 1) * 0.5) * spacing)
			var p: Vector2 = origin + local.rotated(angle)
			out.append([p.x, p.y])
	return out


func _snapshot(tick: int, bodies: Array, slots: Array, engaged: bool = false,
		state: String = "MOVING", facing: Array = [0.0, 1.0],
		motion_ref: Dictionary = {}, in_enemy_contact: bool = false,
		formation: String = "NORMAL", frontage: int = 6,
		last_reshape_tick: int = -1, anchor_held: bool = false) -> Dictionary:
	var ref: Dictionary = {"formation_spacing": SPACING, "soldier_body_radius": SPACING * 0.5,
			"walk_speed": 34.0, "jog_speed": 64.0, "move_speed": 126.0,
			"pivot_radius": 56.0, "turn_rate": PI,
			"back_speed_fraction": 0.5,
			# The grid's front rank faces -y, the way _grid lays its ranks out behind it.
			"slot_grid": {"front": [0.0, -1.0]}}
	ref.merge(motion_ref, true)
	return {"tick": tick, "units": [{
		"uid": 1, "engaged": engaged, "in_enemy_contact": in_enemy_contact,
		"state": state, "facing": facing,
		"formation": formation, "frontage": frontage,
		"last_reshape_tick": last_reshape_tick,
		"anchor_held": anchor_held,
		"soldiers_full": {"pos": bodies, "slots": slots, "relations": _relations_of(slots, ref)},
		"motion_ref": ref,
	}]}


## The relations a dump carries for a unit whose slots are an axis-aligned grid: who stands
## behind and beside whom (DemoRelations.plan), read off the slots taken as the grid's local
## frame. A rotated grid has no such frame, so it carries none.
func _relations_of(slots: Array, ref: Dictionary) -> Dictionary:
	var local := PackedVector2Array()
	for p in slots:
		local.push_back(Vector2(p[0], p[1]))
	var plan: Dictionary = DemoRelations.plan(local, 1.0,
			float(ref.get("file_pitch", ref["formation_spacing"])),
			float(ref.get("rank_pitch", ref["formation_spacing"])))
	var offsets: Array = []
	for o in plan["offsets"]:
		offsets.append([o.x, o.y])
	var dress_offsets: Array = []
	for o in plan["dress_offsets"]:
		dress_offsets.append([o.x, o.y])
	return {"leaders": Array(plan["leaders"]), "offsets": offsets,
			"dress": Array(plan["dress"]), "dress_offsets": dress_offsets}


func _verdict(result: Dictionary, metric: String) -> Dictionary:
	for v in result["verdicts"]:
		if v["metric"] == metric:
			return v
	return {}


# --- nearest-neighbour stats --------------------------------------------------

func test_nnd_stats_of_a_clean_grid_read_the_formation_spacing() -> void:
	var stats: Dictionary = DemoDefects.nnd_stats(_grid(6, 4, SPACING))
	assert_almost_eq(float(stats["min"]), SPACING, 0.001, "grid neighbours sit one spacing apart")
	assert_almost_eq(float(stats["median"]), SPACING, 0.001, "median matches the spacing too")


# --- Kabsch ordered-vs-actual fit ----------------------------------------------

func test_kabsch_fit_recovers_a_pure_rotation_with_zero_residual() -> void:
	var slots: Array = _grid(6, 4, SPACING)
	var bodies: Array = _grid(6, 4, SPACING, Vector2.ZERO, deg_to_rad(40.0))
	var fit: Dictionary = DemoDefects.kabsch_fit(slots, bodies)
	assert_almost_eq(float(fit["angle"]), deg_to_rad(40.0), 0.001,
			"the fitted angle is the block's true physical rotation")
	assert_almost_eq(float(fit["residual_rms"]), 0.0, 0.001,
			"a rigid rotation leaves no shape residual")


func test_kabsch_fit_reports_scramble_as_residual_not_rotation() -> void:
	# NOTE: a plain array REVERSE is not a scramble -- on a centred grid it maps every
	# position to its negation, which IS a rigid 180-degree rotation and rightly fits
	# with zero residual (the same point-reflection identity _formation_mirror_x's own
	# docs describe). Identity swaps that preserve the point set are misslotted_count's
	# job; the shape residual catches geometry no rigid motion explains, so scramble
	# here with a scatter permutation that pairs each slot with an unrelated one.
	var slots: Array = _grid(6, 4, SPACING)
	var bodies: Array = []
	for i in range(slots.size()):
		bodies.append(slots[(i * 7 + 3) % slots.size()])
	var fit: Dictionary = DemoDefects.kabsch_fit(slots, bodies)
	assert_gt(float(fit["residual_rms"]), SPACING,
			"slot-scattered bodies read as shape error no rotation explains")


# --- slot misassignment ---------------------------------------------------------

func test_misslotted_count_zero_on_slots_and_full_on_a_swap() -> void:
	var slots: Array = _grid(4, 3, SPACING)
	assert_eq(DemoDefects.misslotted_count(slots, slots.duplicate()), 0,
			"bodies standing on their own slots are not misslotted")
	var swapped: Array = slots.duplicate()
	var tmp = swapped[0]
	swapped[0] = swapped[11]
	swapped[11] = tmp
	assert_eq(DemoDefects.misslotted_count(slots, swapped), 2,
			"a two-man swap misslots exactly those two")


func test_aligned_slots_absorb_a_rigid_rotation_so_turn_lag_is_not_misassignment() -> void:
	# A block physically rotated 40 deg off its ordered grid: against the RAW slots many
	# soldiers sit nearer a neighbour's slot (turn lag), but against the FIT-ALIGNED
	# slots every man is back on his own -- only identity scramble survives alignment.
	var slots: Array = _grid(6, 4, SPACING)
	var bodies: Array = _grid(6, 4, SPACING, Vector2.ZERO, deg_to_rad(40.0))
	var fit: Dictionary = DemoDefects.kabsch_fit(slots, bodies)
	var aligned: Array = DemoDefects.aligned_slots(slots, bodies, fit)
	assert_eq(DemoDefects.misslotted_count(aligned, bodies), 0,
			"a rigid rotation leaves nobody misslotted after alignment")
	assert_gt(DemoDefects.misslotted_count(slots, bodies), 0,
			"the same rotation against raw slots would have false-positived")


# --- facing whipsaw --------------------------------------------------------------

func test_facing_reversals_counts_big_sign_flips_only() -> void:
	var one_turn: Array = [0.0, 0.3, 0.6, 0.9]
	assert_eq(DemoDefects.facing_reversals(one_turn, deg_to_rad(10.0)), 0,
			"a monotonic turn has no reversals")
	var whipsaw: Array = [0.0, 0.6, 0.0, 0.6, 0.0]
	assert_eq(DemoDefects.facing_reversals(whipsaw, deg_to_rad(10.0)), 3,
			"each direction flip past the swing floor counts")
	var jitter: Array = [0.0, 0.01, 0.0, 0.01, 0.0]
	assert_eq(DemoDefects.facing_reversals(jitter, deg_to_rad(10.0)), 0,
			"sub-threshold jitter is not a whipsaw")


# --- per-soldier speed ------------------------------------------------------------

func test_max_soldier_speed_reads_displacement_over_ticks() -> void:
	var a: Array = [[0.0, 0.0], [10.0, 0.0]]
	var b: Array = [[0.0, 30.0], [10.0, 0.0]]
	# 30 wu over 30 ticks at 60 tps = 0.5 s -> 60 wu/s.
	assert_almost_eq(DemoDefects.max_soldier_speed(a, b, 30), 60.0, 0.001,
			"speed is the fastest soldier's displacement over elapsed sim time")


func test_speed_quantization_margin_for_dt10_and_dt60() -> void:
	var expected_dt10: float = (DemoDefects.POSITION_QUANTUM * sqrt(2.0)) / (10.0 / 60.0)
	var expected_dt60: float = (DemoDefects.POSITION_QUANTUM * sqrt(2.0)) / (60.0 / 60.0)
	var m10: float = DemoDefects.speed_quantization_margin(10)
	var m60: float = DemoDefects.speed_quantization_margin(60)
	assert_almost_eq(m10, expected_dt10, 0.0001,
			"margin at dt 10 accounts for two rounded endpoints over 10 ticks")
	assert_almost_eq(m60, expected_dt60, 0.0001,
			"margin at dt 60 accounts for two rounded endpoints over 60 ticks")


func test_demo_defects_position_decimal_places_matches_demo_state() -> void:
	assert_eq(DemoDefects.POSITION_DECIMAL_PLACES, DemoState.POSITION_DECIMAL_PLACES,
			"DemoDefects position precision matches DemoState dump precision")


# --- whole-transcript verdicts -----------------------------------------------------

func test_clean_march_passes_every_verdict() -> void:
	var slots0: Array = _grid(6, 4, SPACING, Vector2(100, 100))
	var slots1: Array = _grid(6, 4, SPACING, Vector2(100, 117))
	var snaps: Array = [
		_snapshot(0, slots0.duplicate(), slots0),
		_snapshot(60, slots1.duplicate(), slots1),
	]
	var result: Dictionary = DemoDefects.analyze(snaps)
	for v in result["verdicts"]:
		assert_true(bool(v["pass"]), "clean march passes metric '%s'" % v["metric"])


func test_sustained_compression_fails_the_blob_verdict_outside_melee() -> void:
	var slots: Array = _grid(6, 4, SPACING)
	# For foot, two touching bodies span one spacing (0.45 m pitch, 0.45 m body), so
	# the blob floor is half that: bodies stacked well INSIDE each other on median.
	var blob: Array = _grid(6, 4, SPACING * 0.35)
	var pre: Array = [
		_snapshot(0, blob, slots), _snapshot(60, blob, slots), _snapshot(120, blob, slots)]
	assert_false(bool(_verdict(DemoDefects.analyze(pre), "blob")["pass"]),
			"sustained deep interpenetration outside melee is a blob")
	var engaged: Array = [
		_snapshot(0, blob, slots, true), _snapshot(60, blob, slots, true),
		_snapshot(120, blob, slots, true)]
	assert_true(bool(_verdict(DemoDefects.analyze(engaged), "blob")["pass"]),
			"the same compression during melee press is exempt")


func test_blob_floor_comes_from_body_size_not_grid_pitch() -> void:
	# Cavalry-style anisotropy: a roomy 20-wu min pitch with 10-wu bodies. The old
	# pitch-derived floor (0.75 * 20 = 15) read ordinary combat press -- horse
	# bodies packed to a 12-wu median, still mostly apart -- as a blob; the
	# body-derived floor (half of two touching bodies, 10) does not.
	var cav_ref: Dictionary = {"formation_spacing": 20.0, "soldier_body_radius": 10.0}
	var slots: Array = _grid(6, 4, 20.0)
	var press: Array = _grid(6, 4, 12.0)
	var press_snaps: Array = [
		_snapshot(0, press, slots, false, "MOVING", [0.0, 1.0], cav_ref),
		_snapshot(60, press, slots, false, "MOVING", [0.0, 1.0], cav_ref)]
	assert_true(bool(_verdict(DemoDefects.analyze(press_snaps), "blob")["pass"]),
			"combat-press proximity on a roomy grid is not a blob")
	var stacked: Array = _grid(6, 4, 7.0)
	var stacked_snaps: Array = [
		_snapshot(0, stacked, slots, false, "MOVING", [0.0, 1.0], cav_ref),
		_snapshot(60, stacked, slots, false, "MOVING", [0.0, 1.0], cav_ref)]
	assert_false(bool(_verdict(DemoDefects.analyze(stacked_snaps), "blob")["pass"]),
			"mounts genuinely stacked inside each other still read as a blob")


func test_blob_floor_keeps_a_pitch_fraction_for_tiny_bodies_on_roomy_grids() -> void:
	# A hypothetical type with bodies far smaller than its pitch: the pitch-fraction
	# floor binds, so a genuine collapse on a roomy grid still fires.
	var ref: Dictionary = {"formation_spacing": 20.0, "soldier_body_radius": 2.0}
	var slots: Array = _grid(6, 4, 20.0)
	var collapsed: Array = _grid(6, 4, 4.0)   # under the 20 * 0.25 = 5 pitch floor
	var snaps: Array = [
		_snapshot(0, collapsed, slots, false, "MOVING", [0.0, 1.0], ref),
		_snapshot(60, collapsed, slots, false, "MOVING", [0.0, 1.0], ref)]
	assert_false(bool(_verdict(DemoDefects.analyze(snaps), "blob")["pass"]),
			"a collapse past the pitch-fraction floor fires even with tiny bodies")


func test_routing_samples_are_exempt_from_grid_checks() -> void:
	# A fleeing mob is legitimately not on any slot grid: the same geometry that
	# would fail blob/shape while formed must pass while ROUTING.
	var slots: Array = _grid(6, 4, SPACING)
	var mob: Array = _grid(6, 4, SPACING * 0.35)
	var snaps: Array = [
		_snapshot(0, mob, slots, false, "ROUTING"),
		_snapshot(60, mob, slots, false, "ROUTING"),
		_snapshot(120, mob, slots, false, "ROUTING")]
	var result: Dictionary = DemoDefects.analyze(snaps)
	assert_true(bool(_verdict(result, "blob")["pass"]), "a routing mob is not a blob")
	assert_true(bool(_verdict(result, "follow_error")["pass"]),
			"a routing mob has no grid to deviate from")


func test_samples_adjacent_to_an_engagement_flip_are_exempt() -> void:
	# The transition window: a block charging into contact legitimately compresses
	# in the sampled moment just before `engaged` flips. The same compression far
	# from any engagement still fails.
	var slots: Array = _grid(6, 4, SPACING)
	var press: Array = _grid(6, 4, SPACING * 0.2)   # under the single-sample overlap floor
	var charging: Array = [
		_snapshot(0, slots.duplicate(), slots),
		_snapshot(60, press, slots),               # adjacent to the engaged sample below
		_snapshot(120, press, slots, true)]
	assert_true(bool(_verdict(DemoDefects.analyze(charging), "overlap")["pass"]),
			"compression in the sample bordering first contact is the transition, not a defect")
	var open_field: Array = [
		_snapshot(0, slots.duplicate(), slots),
		_snapshot(60, press, slots),
		_snapshot(120, press, slots)]
	assert_false(bool(_verdict(DemoDefects.analyze(open_field), "overlap")["pass"]),
			"the same compression with no engagement anywhere near still fails")


func test_a_block_still_in_enemy_contact_is_exempt_even_once_disengaged() -> void:
	# `engaged` and `in_enemy_contact` do not drop together: a regiment relieved out
	# of a melee leaves the combat bookkeeping while its men are still physically in
	# the press, backing out of it. Those samples read the melee's own compression,
	# so the grid checks must forgive them exactly as they forgive an engaged block.
	var slots: Array = _grid(6, 4, SPACING)
	var press: Array = _grid(6, 4, SPACING * 0.2)   # under the single-sample overlap floor
	var backing_out: Array = [
		_snapshot(0, press, slots, false, "MOVING", [0.0, 1.0], {}, true),
		_snapshot(60, press, slots, false, "MOVING", [0.0, 1.0], {}, true),
		_snapshot(120, press, slots, false, "MOVING", [0.0, 1.0], {}, true)]
	var backing: Dictionary = DemoDefects.analyze(backing_out)
	assert_true(bool(_verdict(backing, "overlap")["pass"]),
			"a block still in the press is not judged for spacing once merely disengaged")
	assert_true(bool(_verdict(backing, "blob")["pass"]),
			"nor for median compression")
	assert_true(bool(_verdict(backing, "follow_error")["pass"]),
			"nor for shape, which the same press scrambles")
	var clear: Array = [
		_snapshot(0, press, slots),
		_snapshot(60, press, slots),
		_snapshot(120, press, slots)]
	assert_false(bool(_verdict(DemoDefects.analyze(clear), "overlap")["pass"]),
			"the same compression clear of any contact still fails")


func test_the_transition_window_straddles_a_contact_flip_too() -> void:
	# The one-sample window on either side of the exemption is keyed on contact, not
	# on `engaged`: a block peeling out of the press is still compressed in the first
	# sample after contact drops, the same way it is in the last one before it starts.
	var slots: Array = _grid(6, 4, SPACING)
	var press: Array = _grid(6, 4, SPACING * 0.2)
	var peeling: Array = [
		_snapshot(0, press, slots, false, "MOVING", [0.0, 1.0], {}, true),
		_snapshot(60, press, slots),               # adjacent to the contact sample above
		_snapshot(120, slots.duplicate(), slots)]
	assert_true(bool(_verdict(DemoDefects.analyze(peeling), "overlap")["pass"]),
			"compression in the sample bordering the end of contact is the transition")


func test_judged_mask_masks_two_samples_after_contact_and_judges_third() -> void:
	var s: Dictionary = {
		"ticks": [0, 60, 120, 180, 240, 300],
		"engaged": [false, false, true, false, false, false],
		"in_enemy_contact": [false, false, false, false, false, false],
		"routing": [false, false, false, false, false, false],
		"counts": [24, 24, 24, 24, 24, 24],
	}
	var mask: Array = DemoDefects.judged_mask(s)
	assert_false(mask[2], "contact sample is masked")
	assert_false(mask[3], "first post-contact sample is masked")
	assert_false(mask[4], "second post-contact sample is masked")
	assert_true(mask[5], "third post-contact sample is judged")


func test_the_sample_after_a_casualty_compaction_is_exempt() -> void:
	# Casualties compact the body arrays and survivors converge on re-dealt slots:
	# the first sample after a count drop is a legitimate transient. The compression
	# persisting into the NEXT sample is judged again.
	var slots24: Array = _grid(6, 4, SPACING)
	var slots20: Array = _grid(5, 4, SPACING)
	var press20: Array = _grid(5, 4, SPACING * 0.2)
	var transient: Array = [
		_snapshot(0, slots24.duplicate(), slots24),
		_snapshot(60, press20, slots20),            # count just dropped 24 -> 20
		_snapshot(120, slots20.duplicate(), slots20)]
	assert_true(bool(_verdict(DemoDefects.analyze(transient), "overlap")["pass"]),
			"re-slot compression right after a casualty drop is a transient")
	var persisting: Array = [
		_snapshot(0, slots24.duplicate(), slots24),
		_snapshot(60, press20, slots20),
		_snapshot(120, press20, slots20)]
	assert_false(bool(_verdict(DemoDefects.analyze(persisting), "overlap")["pass"]),
			"compression that persists past the re-slot sample is judged and fails")


func test_the_sample_after_a_formation_reshape_is_exempt() -> void:
	# A formation reshape or frontage resize assigns a new slot grid instantly while bodies
	# take time to transition onto the new shape: the transition window right after the change
	# is a legitimate physical transient.
	var slots_norm: Array = _grid(6, 4, SPACING)
	var slots_tight: Array = _grid(6, 4, SPACING * 0.67)
	var transient: Array = [
		_snapshot(0, slots_norm.duplicate(), slots_norm, false, "MOVING", [0.0, 1.0], {}, false, "NORMAL", 6),
		_snapshot(60, slots_norm.duplicate(), slots_tight, false, "MOVING", [0.0, 1.0], {}, false, "TIGHT", 6), # reshape tick
		_snapshot(120, slots_tight.duplicate(), slots_tight, false, "MOVING", [0.0, 1.0], {}, false, "TIGHT", 6), # settled
	]
	assert_true(bool(_verdict(DemoDefects.analyze(transient), "follow_error")["pass"]),
			"shape residual right after a formation reshape is exempt during transition")


func test_reshape_timeout_calculation() -> void:
	var t_same: float = DemoDefects.reshape_timeout(6, 6, 24, 9.0, 9.0, 64.0, 0.5)
	var diag6x4: float = Vector2(45.0, 27.0).length()
	var expected_same: float = (diag6x4 / 32.0) * 2.0 + 1.0
	assert_almost_eq(t_same, expected_same, 0.01, "timeout with same files matches formula")

	var t_change: float = DemoDefects.reshape_timeout(6, 12, 24, 9.0, 9.0, 64.0, 0.5)
	var diag12x2: float = Vector2(99.0, 9.0).length()
	var expected_change: float = ((diag6x4 + diag12x2) / 32.0) * 2.0 + 1.0
	assert_almost_eq(t_change, expected_change, 0.01, "timeout with changed files matches formula")


func test_post_reshape_transit_window_exempts_follow_error_over_multiple_samples() -> void:
	var slots_start: Array = _grid(6, 4, SPACING)
	var slots_wide: Array = _grid(12, 2, SPACING)
	var transit_bodies: Array = []
	for i in range(slots_start.size()):
		transit_bodies.append(slots_start[(i * 7 + 3) % slots_start.size()])

	var snaps_reshape: Array = [
		_snapshot(0, slots_start.duplicate(), slots_start, false, "MOVING", [0.0, 1.0], {}, false, "NORMAL", 6),
		_snapshot(20, transit_bodies.duplicate(), slots_wide, false, "MOVING", [0.0, 1.0], {}, false, "NORMAL", 12, 20),
		_snapshot(40, transit_bodies.duplicate(), slots_wide, false, "MOVING", [0.0, 1.0], {}, false, "NORMAL", 12, 20),
		_snapshot(60, transit_bodies.duplicate(), slots_wide, false, "MOVING", [0.0, 1.0], {}, false, "NORMAL", 12, 20),
		_snapshot(80, slots_wide.duplicate(), slots_wide, false, "MOVING", [0.0, 1.0], {}, false, "NORMAL", 12, 20),
	]
	var res_reshape: Dictionary = DemoDefects.analyze(snaps_reshape)
	assert_true(bool(_verdict(res_reshape, "follow_error")["pass"]),
			"shape residual during multi-sample post-reshape transit is exempt")

	var snaps_control: Array = [
		_snapshot(0, slots_start.duplicate(), slots_start, false, "MOVING", [0.0, 1.0], {}, false, "NORMAL", 6),
		_snapshot(20, transit_bodies.duplicate(), slots_start, false, "MOVING", [0.0, 1.0], {}, false, "NORMAL", 6),
		_snapshot(40, transit_bodies.duplicate(), slots_start, false, "MOVING", [0.0, 1.0], {}, false, "NORMAL", 6),
		_snapshot(60, transit_bodies.duplicate(), slots_start, false, "MOVING", [0.0, 1.0], {}, false, "NORMAL", 6),
		_snapshot(80, slots_start.duplicate(), slots_start, false, "MOVING", [0.0, 1.0], {}, false, "NORMAL", 6),
	]
	var res_control: Dictionary = DemoDefects.analyze(snaps_control)
	assert_false(bool(_verdict(res_control, "follow_error")["pass"]),
			"unreshaped block holding high residual fails follow_error")


## `snap` with its unit's last near-quarter re-deal stamped at `tick`.
func _redealt(snap: Dictionary, tick: int) -> Dictionary:
	snap["units"][0]["last_redeal_tick"] = tick
	return snap


## A near-quarter re-deal keeps the file count, so neither the frontage nor the reshape stamp
## changes, but the men still walk to a reshaped footprint: its own stamp opens the transit window.
func test_a_near_quarter_redeal_opens_the_transit_window() -> void:
	var slots: Array = _grid(6, 4, SPACING)
	var transit: Array = []
	for i in range(slots.size()):
		transit.append(slots[(i * 7 + 3) % slots.size()])
	for redealt in [false, true]:
		var snaps: Array = [_snapshot(0, slots.duplicate(), slots)]
		for t in [20, 40, 60]:
			var snap: Dictionary = _snapshot(t, transit.duplicate(), slots)
			snaps.append(_redealt(snap, 20) if redealt else snap)
		var last: Dictionary = _snapshot(80, slots.duplicate(), slots)
		snaps.append(_redealt(last, 20) if redealt else last)
		var passed: bool = bool(_verdict(DemoDefects.analyze(snaps), "follow_error")["pass"])
		assert_eq(passed, redealt, "a re-deal's walk is judged as transit, the same walk without one fails")


## A re-deal's window lasts as long as its farthest man needs (redeal_timeout), not the crossing of
## the whole grid a frontage change allows: men one file from their slots who stay there long after
## they could have arrived are judged.
func test_a_redeal_window_is_bounded_by_its_farthest_walk() -> void:
	var slots: Array = _grid(6, 4, SPACING)
	var swapped: Array = []
	for i in range(slots.size()):
		swapped.append(slots[i ^ 1])   # each man one file from his slot
	var count: int = slots.size()
	var reshape_ticks: float = DemoDefects.reshape_timeout(6, 6, count, SPACING, SPACING, 64.0) * 60.0
	var redeal_ticks: float = DemoDefects.redeal_timeout(SPACING, 64.0) * 60.0
	assert_gt(20.0 + reshape_ticks, 240.0, "setup: a frontage change's window would cover every sample")
	assert_lt(redeal_ticks, 100.0, "setup: the farthest man needs well under 100 ticks")
	var snaps: Array = [_snapshot(0, slots.duplicate(), slots)]
	for t in [20, 120, 160, 200, 240]:
		snaps.append(_redealt(_snapshot(t, swapped.duplicate(), slots), 20))
	assert_false(bool(_verdict(DemoDefects.analyze(snaps), "follow_error")["pass"]),
			"men still off their slots past the farthest walk's window fail")


func test_a_stuck_redeal_past_its_timeout_fails_follow_error() -> void:
	var slots: Array = _grid(6, 4, SPACING)
	var scrambled: Array = []
	for i in range(slots.size()):
		scrambled.append(slots[(i * 7 + 3) % slots.size()])
	var snaps: Array = [_snapshot(0, slots.duplicate(), slots)]
	for t in [20, 120, 240, 360, 480]:
		snaps.append(_redealt(_snapshot(t, scrambled.duplicate(), slots), 20))
	assert_false(bool(_verdict(DemoDefects.analyze(snaps), "follow_error")["pass"]),
			"a scramble that outlasts the re-deal's timeout still fails")


func test_stuck_reshape_past_timeout_fails_follow_error() -> void:
	var slots: Array = _grid(6, 4, SPACING)
	var scrambled: Array = []
	for i in range(slots.size()):
		scrambled.append(slots[(i * 7 + 3) % slots.size()])
	var snaps: Array = [
		_snapshot(0, slots.duplicate(), slots, false, "MOVING", [0.0, 1.0], {}, false, "NORMAL", 6),
		_snapshot(20, scrambled.duplicate(), slots, false, "MOVING", [0.0, 1.0], {}, false, "NORMAL", 6, 20),
		_snapshot(120, scrambled.duplicate(), slots, false, "MOVING", [0.0, 1.0], {}, false, "NORMAL", 6, 20),
		_snapshot(240, scrambled.duplicate(), slots, false, "MOVING", [0.0, 1.0], {}, false, "NORMAL", 6, 20),
		_snapshot(360, scrambled.duplicate(), slots, false, "MOVING", [0.0, 1.0], {}, false, "NORMAL", 6, 20),
		_snapshot(480, scrambled.duplicate(), slots, false, "MOVING", [0.0, 1.0], {}, false, "NORMAL", 6, 20),
	]
	var res: Dictionary = DemoDefects.analyze(snaps)
	assert_false(bool(_verdict(res, "follow_error")["pass"]),
			"scramble persisting past reshape timeout fails follow_error")


func test_reshape_transit_window_closes_early_once_settled() -> void:
	var slots_start: Array = _grid(6, 4, SPACING)
	var slots_wide: Array = _grid(12, 2, SPACING)
	var scrambled: Array = []
	for i in range(slots_wide.size()):
		scrambled.append(slots_wide[(i * 7 + 3) % slots_wide.size()])

	var snaps: Array = [
		_snapshot(0, slots_start.duplicate(), slots_start, false, "MOVING", [0.0, 1.0], {}, false, "NORMAL", 6),
		_snapshot(20, slots_start.duplicate(), slots_wide, false, "MOVING", [0.0, 1.0], {}, false, "NORMAL", 12, 20),
		_snapshot(40, slots_wide.duplicate(), slots_wide, false, "MOVING", [0.0, 1.0], {}, false, "NORMAL", 12, 20),
		_snapshot(60, scrambled.duplicate(), slots_wide, false, "MOVING", [0.0, 1.0], {}, false, "NORMAL", 12, 20),
		_snapshot(80, scrambled.duplicate(), slots_wide, false, "MOVING", [0.0, 1.0], {}, false, "NORMAL", 12, 20),
		_snapshot(100, scrambled.duplicate(), slots_wide, false, "MOVING", [0.0, 1.0], {}, false, "NORMAL", 12, 20),
		_snapshot(120, scrambled.duplicate(), slots_wide, false, "MOVING", [0.0, 1.0], {}, false, "NORMAL", 12, 20),
	]
	var res: Dictionary = DemoDefects.analyze(snaps)
	assert_false(bool(_verdict(res, "follow_error")["pass"]),
			"scramble occurring after early settlement fails follow_error")


func test_anchor_held_exempts_follow_error() -> void:
	var slots: Array = _grid(6, 4, SPACING)
	var scrambled: Array = []
	for i in range(slots.size()):
		scrambled.append(slots[(i * 7 + 3) % slots.size()])

	var snaps: Array = [
		_snapshot(0, slots.duplicate(), slots, false, "MOVING", [0.0, 1.0], {}, false, "NORMAL", 6),
		_snapshot(20, scrambled.duplicate(), slots, false, "MOVING", [0.0, 1.0], {}, false, "NORMAL", 6, -1, true),
		_snapshot(40, scrambled.duplicate(), slots, false, "MOVING", [0.0, 1.0], {}, false, "NORMAL", 6, -1, true),
		_snapshot(60, scrambled.duplicate(), slots, false, "MOVING", [0.0, 1.0], {}, false, "NORMAL", 6, -1, true),
		_snapshot(80, slots.duplicate(), slots, false, "MOVING", [0.0, 1.0], {}, false, "NORMAL", 6, -1, false),
	]
	var res: Dictionary = DemoDefects.analyze(snaps)
	assert_true(bool(_verdict(res, "follow_error")["pass"]),
			"shape residual while anchor_held is active is exempt")



func test_a_lone_survivor_is_not_a_blob() -> void:
	# nnd of a single body reads zero; the spacing verdicts must skip it rather
	# than report maximal compression forever.
	var slots: Array = _grid(1, 1, SPACING)
	var snaps: Array = [
		_snapshot(0, slots.duplicate(), slots), _snapshot(60, slots.duplicate(), slots)]
	var result: Dictionary = DemoDefects.analyze(snaps)
	assert_true(bool(_verdict(result, "blob")["pass"]), "one man cannot blob")
	assert_true(bool(_verdict(result, "overlap")["pass"]), "or overlap with himself")


func test_colocated_soldiers_fail_the_overlap_verdict_on_one_sample() -> void:
	var slots: Array = _grid(6, 4, SPACING)
	var bodies: Array = slots.duplicate()
	bodies[1] = [float(bodies[0][0]) + 0.3, float(bodies[0][1])]   # two men share ground
	var result: Dictionary = DemoDefects.analyze([_snapshot(0, bodies, slots)])
	assert_false(bool(_verdict(result, "overlap")["pass"]),
			"a single pre-contact sample with co-located soldiers fails overlap")


func test_scrambled_block_fails_follow_error_while_a_rotated_one_passes() -> void:
	var slots: Array = _grid(6, 4, SPACING)
	var rotated: Array = _grid(6, 4, SPACING, Vector2.ZERO, deg_to_rad(45.0))
	# The grid's front turns with the block, as the dump's slot_grid front does.
	var turned_front: Vector2 = Vector2.UP.rotated(deg_to_rad(45.0))
	var ref: Dictionary = {"slot_grid": {"front": [turned_front.x, turned_front.y]}}
	var rot_result: Dictionary = DemoDefects.analyze([
		_snapshot(0, rotated, slots, false, "MOVING", [0.0, 1.0], ref),
		_snapshot(60, rotated, slots, false, "MOVING", [0.0, 1.0], ref)])
	assert_true(bool(_verdict(rot_result, "follow_error")["pass"]),
			"a rigidly rotated block is turning, not scrambled")
	var scrambled: Array = []
	for i in range(slots.size()):
		scrambled.append(slots[(i * 7 + 3) % slots.size()])
	var scr_result: Dictionary = DemoDefects.analyze([
		_snapshot(0, scrambled, slots), _snapshot(60, scrambled, slots)])
	assert_false(bool(_verdict(scr_result, "follow_error")["pass"]),
			"a slot-scattered block is scrambled")
	assert_true(bool(_verdict(rot_result, "misslotted")["pass"]),
			"while a rigidly rotated block's men all keep their own leaders")


func test_two_files_that_traded_places_fail_misslotted_while_their_leaders_hold() -> void:
	# Files 0 and 1 trade places in every rank: each man still stands behind his own leader
	# (his file moved whole), so the men are settled, but eight of the 24 now stand on the
	# wrong side of their dressing man.
	var slots: Array = _grid(6, 4, SPACING)
	var traded: Array = slots.duplicate()
	for r in range(4):
		traded[r * 6] = slots[r * 6 + 1]
		traded[r * 6 + 1] = slots[r * 6]
	var result: Dictionary = DemoDefects.analyze([_snapshot(0, traded, slots), _snapshot(60, traded, slots)])
	assert_false(bool(_verdict(result, "misslotted")["pass"]),
			"a third of the block standing beside the wrong men is a rank swap")
	assert_almost_eq(float(_verdict(result, "misslotted")["worst"]), 8.0 / 24.0, 0.001)


## Eleven files of five ranks and a rear rank of five centred under them, as a 60-man row-major
## block re-squares after a rally: the same grid half a turn round, rank for rank.
func _centred_rear_rank_grid() -> Array:
	var out: Array = []
	for r in range(6):
		for f in range(11):
			if r < 5 or (f >= 3 and f <= 7):
				out.append([f * SPACING, r * SPACING])
	return out


func test_men_a_rank_short_of_a_re_deal_that_looks_the_same_half_a_turn_round_keep_their_men() -> void:
	# The rally re-squares the block, and the 30 men of the six short files are dealt the
	# place a rank ahead of where they stand. Standing there, every man is behind his own leader
	# and beside his own dressing man, but the men fill the grid's places turned half a turn,
	# so a grid read as a pattern, whoever stands where, turned every relation round and read
	# all 60 men misslotted. Each man's own neighbours read the right way round.
	var slots: Array = _centred_rear_rank_grid()
	var men: Array = []
	for p in slots:
		var short_file: bool = float(p[0]) < 3.0 * SPACING or float(p[0]) > 7.0 * SPACING
		men.append([p[0], float(p[1]) + (SPACING if short_file else 0.0)])
	var snaps: Array = [_snapshot(0, men, slots, false, "IDLE"), _snapshot(30, men, slots, false, "IDLE"),
			_snapshot(60, men, slots, false, "IDLE")]
	var misslot: Dictionary = _verdict(DemoDefects.analyze(snaps), "misslotted")
	assert_true(bool(misslot["pass"]), "men behind their own leaders are not misslotted")
	assert_almost_eq(float(misslot["worst"]), 0.0, 0.001, "not one of them")
	var swapped: Array = slots.duplicate()
	for r in range(5):
		swapped[r * 11] = slots[r * 11 + 1]
		swapped[r * 11 + 1] = slots[r * 11]
	snaps = [_snapshot(0, swapped, slots, false, "IDLE"), _snapshot(30, swapped, slots, false, "IDLE")]
	assert_almost_eq(float(_verdict(DemoDefects.analyze(snaps), "misslotted")["worst"]), 10.0 / 60.0, 0.001,
			"two files that traded places in the same grid still read: the ten men beside the wrong man")


## `slots` with the men of `group` (indices) standing in their places turned half a turn round
## the middle of the group, each man where the man opposite him should stand, facing as before.
func _half_turned(slots: Array, group: Array) -> Array:
	var mid := Vector2.ZERO
	for i in group:
		mid += Vector2(slots[i][0], slots[i][1])
	mid /= float(group.size())
	var men: Array = slots.duplicate()
	for i in group:
		var p: Vector2 = mid * 2.0 - Vector2(slots[i][0], slots[i][1])
		men[i] = [p.x, p.y]
	return men


func test_part_of_a_block_standing_half_a_turn_round_in_place_is_misslotted() -> void:
	# The left six of twelve files stand half a turn round in place, and the rear four of eight
	# ranks of another block. Each man there has his leader behind him and his dressing man on his
	# left: read from his neighbours alone, that is a half turn of the grid, and only the men on
	# its edge would read wrong. Read the way round the grid's front faces, every one of them is.
	var wide: Array = _grid(12, 3, SPACING)
	var left: Array = []
	for r in range(3):
		for f in range(6):
			left.append(r * 12 + f)
	var deep: Array = _grid(8, 8, SPACING)
	var rear: Array = []
	for i in range(32, 64):
		rear.append(i)
	# Every man of each half: the front-rank man now at the rear has men ahead of him, and the
	# rear-rank man now in front has his leader behind him.
	var cases: Array = [[wide, left, 18.0 / 36.0, "the left half of a line"],
			[deep, rear, 32.0 / 64.0, "the rear half of a deep block"]]
	for c in cases:
		var men: Array = _half_turned(c[0], c[1])
		var snaps: Array = [_snapshot(0, men, c[0], false, "IDLE"), _snapshot(30, men, c[0], false, "IDLE")]
		var misslot: Dictionary = _verdict(DemoDefects.analyze(snaps), "misslotted")
		assert_false(bool(misslot["pass"]), "%s half a turn round is misslotted" % c[3])
		assert_gte(float(misslot["worst"]), float(c[2]), "%s: every man of it reads" % c[3])


func test_men_still_walking_to_their_places_in_a_drill_are_left_out_of_misslot() -> void:
	# In a drill the men of the two rear ranks have not yet come up (the dump's
	# `following`), and stand traded in pairs on the way. The relations are the finished grid's,
	# not yet theirs, and this dump says nothing of whom the drill has them follow, so they are
	# left out: only the men who have taken their places are judged.
	var slots: Array = _grid(6, 4, SPACING)
	var men: Array = slots.duplicate()
	for k in range(6):
		men[12 + 2 * k] = slots[12 + 2 * k + 1]
		men[12 + 2 * k + 1] = slots[12 + 2 * k]
	var snaps: Array = []
	for tick in [0, 30, 60]:
		var snap: Dictionary = _snapshot(tick, men, slots, false, "IDLE")
		var following: Array = []
		for i in range(24):
			following.append(1 if i >= 12 else 0)
		snap["units"][0]["soldiers_full"]["relations"]["following"] = following
		snaps.append(snap)
	var misslot: Dictionary = _verdict(DemoDefects.analyze(snaps), "misslotted")
	assert_almost_eq(float(misslot["worst"]), 0.0, 0.001, "the men still walking are judged once they arrive")
	for snap in snaps:
		snap["units"][0]["soldiers_full"]["relations"]["following"] = []
	assert_almost_eq(float(_verdict(DemoDefects.analyze(snaps), "misslotted")["worst"]), 0.5, 0.001,
			"the same men read as traded once the drill is over")
	# A pair who have taken their places and traded them still read, out of the men judged.
	var front_swap: Array = men.duplicate()
	front_swap[0] = slots[1]
	front_swap[1] = slots[0]
	for snap in snaps:
		snap["units"][0]["soldiers_full"]["pos"] = front_swap
		var following: Array = []
		for i in range(24):
			following.append(1 if i >= 12 else 0)
		snap["units"][0]["soldiers_full"]["relations"]["following"] = following
	assert_almost_eq(float(_verdict(DemoDefects.analyze(snaps), "misslotted")["worst"]), 4.0 / 12.0, 0.001,
			"the traded pair and the two men behind them, of the twelve who have finished")


## A still sample of `men` on `slots` at `tick`, with `following` as a drill under way dumps it.
func _drill_snap(tick: int, men: Array, slots: Array, following: Array) -> Dictionary:
	var snap: Dictionary = _snapshot(tick, men, slots, false, "IDLE")
	snap["units"][0]["soldiers_full"]["relations"]["following"] = following
	return snap


func test_a_man_behind_a_man_still_walking_is_left_out_with_him() -> void:
	# The third rank is still walking up, two of its men passing each other on the way, and the
	# two rear-rank men behind them have passed each other to follow them. A rear-rank man will
	# stand behind his leader, and beside his dressing man, only once his leader arrives, so he is
	# left out with him: not read as behind the wrong man, nor on the wrong side of his neighbour.
	var slots: Array = _grid(6, 4, SPACING)
	var men: Array = slots.duplicate()
	men[12] = slots[13]
	men[13] = slots[12]
	men[18] = slots[19]
	men[19] = slots[18]
	var following: Array = []
	for i in range(24):
		following.append(1 if i >= 12 and i < 18 else 0)
	var read: Dictionary = DemoRelational.read(men, _drill_snap(0, men, slots, following)["units"][0]["soldiers_full"]["relations"],
			SPACING * 0.25, SPACING * 0.5, Vector2(0.0, -1.0))
	assert_eq(int(read["walking"]), 12, "the six walking and the six behind them")
	assert_eq(int(read["judged"]), 12, "the twelve ahead are judged")
	assert_eq(int(read["behind_wrong"]), 0, "no man judged stands behind the wrong man")


func test_a_sample_with_every_man_still_walking_holds_no_reading_and_the_walkers_are_reported() -> void:
	# Every man is still walking to his place, so no man is judged, and the verdict says how many
	# were left out.
	var slots: Array = _grid(6, 4, SPACING)
	var men: Array = slots.duplicate()
	for k in range(12):
		men[2 * k] = slots[2 * k + 1]
		men[2 * k + 1] = slots[2 * k]
	var all: Array = []
	for i in range(24):
		all.append(1)
	var verdict: Dictionary = _verdict(DemoDefects.analyze([_drill_snap(0, men, slots, all),
			_drill_snap(30, men, slots, all), _drill_snap(60, men, slots, all)]), "misslotted")
	assert_true(bool(verdict["pass"]), "with no man judged, nothing is read")
	assert_eq(int(verdict["walking_max"]), 24, "every man left out is reported")
	assert_eq(int(verdict["walking_last"]), 24, "still so at the last sample: the drill never ended")
	# Traded men on both sides of a sample where every man walks: that sample holds no reading, so
	# it neither reads 0 nor breaks the run of the two around it.
	var none: Array = []
	for i in range(24):
		none.append(0)
	verdict = _verdict(DemoDefects.analyze([_drill_snap(0, men, slots, none), _drill_snap(30, men, slots, all),
			_drill_snap(60, men, slots, none)]), "misslotted")
	assert_false(bool(verdict["pass"]), "the misslot sustains across the sample with nothing to read")


## The drill_stalled verdict of a unit whose men still following number `following_men` at
## samples `ticks`, one man of the block walking `step` wu between samples.
func _stall(ticks: Array, following_men: Array, step: float = 0.0, tps: float = 60.0) -> Dictionary:
	var pos: Array = range(ticks.size()).map(func(k: int) -> Array: return [[0.0, 0.0], [9.0, step * k]])
	return DemoDefects.drill_stalled_verdict(1, {"ticks": ticks, "following_men": following_men, "pos": pos},
			SPACING * DemoDefects.DRILL_STILL_FRAC, tps)


func test_a_drill_stalled_at_the_clips_end_is_reported_without_failing_it() -> void:
	var stalled: Dictionary = _stall([0, 30, 60, 90], [24, 24, 24, 24])
	assert_true(bool(stalled["pass"]), "a stall is reported, never failed")
	assert_true(bool(stalled["warn"]), "no man taking his place for a second and a half at the end is a stall")
	assert_eq(int(stalled["worst"]), 24, "naming the men still following")
	assert_false(bool(_stall([0, 30, 60, 90], [30, 28, 26, 24])["warn"]),
			"men taking their places sample by sample is a drill under way")
	assert_false(bool(_stall([0, 30, 60, 90], [24, 12, 0, 0])["warn"]), "a drill over by the end is no stall")
	assert_false(bool(_stall([0, 30, 60, 90], [0, 0, 0, 24])["warn"]), "a drill begun at the last sample says nothing yet")
	assert_false(bool(_stall([90], [24])["warn"]), "a single sample says nothing of a stall")
	assert_false(bool(_stall([0, 30, 80, 90], [30, 28, 24, 24])["warn"]),
			"two final samples ten ticks apart are too close to say no man moved on")
	assert_false(bool(_stall([0, 30, 60, 90], [24, 0, 0, 0])["warn"]),
			"a second and more with no man following is no stall, however long")
	var span: int = int(DemoDefects.DRILL_STALL_SECONDS * 60.0)
	assert_true(bool(_stall([0, 30, 30 + span], [30, 24, 24])["warn"]),
			"the same count across DRILL_STALL_SECONDS is a stall")
	assert_false(bool(_stall([0, 30, 30 + span], [30, 24, 24], 0.0, 120.0)["warn"]),
			"at twice the tick rate the same ticks are half a second")


func test_the_last_man_of_a_drill_still_walking_up_is_no_stall() -> void:
	assert_false(bool(_stall([0, 30, 60, 90], [1, 1, 1, 1], 15.0)["warn"]),
			"the count holds only because he has not arrived")
	assert_true(bool(_stall([0, 30, 60, 90], [1, 1, 1, 1], 0.1)["warn"]), "a man who sways has stopped")


func test_a_rider_off_his_place_counts_as_no_man_still_following() -> void:
	# He rides a runner down while his drill flag still stands: left out of the men walking, and so
	# of the men a stall counts.
	var slots: Array = _grid(6, 4, SPACING)
	var flags: Array = []
	for i in range(24):
		flags.append(1 if i == 23 else 0)
	var snaps: Array = [0, 30, 60, 90].map(
			func(tick: int) -> Dictionary: return _drill_snap(tick, slots, slots, flags))
	assert_true(bool(_verdict(DemoDefects.analyze(snaps), "drill_stalled")["warn"]), "precondition: one man still following")
	for snap in snaps:
		snap["units"][0]["soldiers_full"]["chasing"] = flags
	var read: Dictionary = _verdict(DemoDefects.analyze(snaps), "drill_stalled")
	assert_false(bool(read["warn"]))
	assert_eq(int(read["worst"]), 0)


func test_a_stalled_drill_in_a_transcript_carries_a_drill_stalled_warning() -> void:
	# Every man still following at three samples a second apart: analyze reports the stall.
	var slots: Array = _grid(6, 4, SPACING)
	var all: Array = []
	for i in range(24):
		all.append(1)
	var stalled: Dictionary = _verdict(DemoDefects.analyze([_drill_snap(0, slots, slots, all),
			_drill_snap(30, slots, slots, all), _drill_snap(60, slots, slots, all)]), "drill_stalled")
	assert_true(bool(stalled["pass"]), "the clip does not fail for it")
	assert_true(bool(stalled["warn"]), "but the verdict warns")
	assert_eq(int(stalled["worst"]), 24, "naming the men still following")


func test_a_masked_sample_ends_a_run_even_when_it_holds_no_reading() -> void:
	# Failing readings on both sides of a sample that is both masked out (a transit window, say)
	# and holds no reading: the mask comes first, so the run ends there.
	var s: Dictionary = {"ticks": [0, 30, 60], "v": [0.5, 0.0, 0.5]}
	var masked: Dictionary = DemoDefects._sustained_verdict(1, "m", s, "v", 0.25, [true, false, true], 2, true,
			[false, true, false])
	assert_true(bool(masked["pass"]), "a masked sample ends the run, reading or none")
	var carried: Dictionary = DemoDefects._sustained_verdict(1, "m", s, "v", 0.25, [true, true, true], 2, true,
			[false, true, false])
	assert_false(bool(carried["pass"]), "an unmasked sample with no reading carries the run across")


func test_a_slight_dip_across_carried_samples_is_judged_over_its_true_span() -> void:
	# 0.50 at tick 0, nothing to read for four samples, then 0.48 at tick 150: a decline of 1.6%
	# a second over the two and a half seconds between the readings, under the 5% a second that
	# reads as converging, so the run sustains. Read over the last step alone (30 ticks) it would be
	# 8% a second and reset the run.
	var s: Dictionary = {"ticks": [0, 30, 60, 90, 120, 150], "v": [0.5, 0.0, 0.0, 0.0, 0.0, 0.48]}
	var verdict: Dictionary = DemoDefects._sustained_verdict(1, "m", s, "v", 0.25, [], 2, true,
			[false, true, true, true, true, false])
	assert_false(bool(verdict["pass"]), "a slow dip across carried samples is no convergence")


func test_a_rear_rank_centred_half_a_file_under_the_rank_ahead_stands_behind_its_own_men() -> void:
	# Nine files of eight ranks and a rear rank of eight centred under them, half a file off, as
	# an eighty-horse squadron of nine files stands. Each rear man's leader stands half a file to
	# one side, level with the next file's man half a file to the other: the column through his
	# leader holds his leader, not the man beside him.
	var slots: Array = []
	for r in range(8):
		for f in range(9):
			slots.append([f * SPACING, r * SPACING])
	for f in range(8):
		slots.append([(f + 0.5) * SPACING, 8.0 * SPACING])
	# The rear men stand a twentieth of a file nearer the next file than their places: a column
	# drawn straight through each of them would hold that file's man and not his leader.
	var men: Array = slots.duplicate()
	for i in range(72, 80):
		men[i] = [float(slots[i][0]) + 0.05 * SPACING, slots[i][1]]
	var read: Dictionary = DemoRelational.read(men, _relations_of(slots, {"formation_spacing": SPACING}),
			SPACING * 0.25, SPACING * 0.5, Vector2(0.0, -1.0))
	assert_eq(int(read["behind_wrong"]), 0, "every man stands behind his own leader: %s" % str(read["why"]))


func test_a_leader_within_half_a_rank_pitch_behind_stands_level_not_behind() -> void:
	# A man within a third of a rank pitch of his leader, past him or short of him, stands level
	# with him in his rank as the plan reads levels: his leader is beside him, neither behind him
	# nor ahead of him, and no other man stands ahead in his column.
	var slots: Array = _grid(1, 3, SPACING)
	var men: Array = slots.duplicate()
	men[1] = [float(slots[0][0]), float(slots[0][1]) - SPACING / 3.0]
	var rel: Dictionary = _relations_of(slots, {"formation_spacing": SPACING})
	assert_eq(DemoRelational._column_fault(men, 1, 0, 0.0, SPACING * 0.5, rel, SPACING * 0.5), "",
			"a leader level with him, a third of a pitch behind, is not behind him")
	men[1] = [float(slots[0][0]), float(slots[0][1]) + SPACING / 3.0]
	assert_eq(DemoRelational._column_fault(men, 1, 0, 0.0, SPACING * 0.5, rel, SPACING * 0.5), "",
			"nor, a third of a pitch ahead, the man ahead of him")
	men[1] = [float(slots[0][0]), float(slots[0][1]) - SPACING]
	assert_eq(DemoRelational._column_fault(men, 1, 0, 0.0, SPACING * 0.5, rel, SPACING * 0.5), "leader_behind",
			"a leader a full rank pitch behind him is")


func test_a_front_man_reads_a_man_ahead_only_where_a_leader_would_stand() -> void:
	# A front man with a man of another body two rank pitches ahead in his column has no leader
	# there to be: DemoRelations.plan looks half a pitch to a pitch and a half ahead.
	var slots: Array = _grid(1, 3, SPACING)
	var rel: Dictionary = _relations_of(slots, {"formation_spacing": SPACING})
	var men: Array = slots.duplicate()
	men.append([float(slots[0][0]), float(slots[0][1]) - 2.0 * SPACING])
	for key in ["leaders", "dress"]:
		rel[key].append(-1)
	for key in ["offsets", "dress_offsets"]:
		rel[key].append([0.0, 0.0])
	var read: Dictionary = DemoRelational.read(men, rel, SPACING * 0.25, SPACING * 0.5, Vector2(0.0, -1.0))
	assert_false(read["why"].has(0), "two pitches ahead is no leader's place")
	# A pair standing well away, one man following the other three rank pitches behind: one long
	# leader edge. The rank pitch is the edges' median, so it cannot stretch the window to it.
	men.append([500.0, 500.0])
	men.append([500.0, 500.0 + 3.0 * SPACING])
	rel["leaders"].append_array([-1, 4])
	rel["dress"].append_array([-1, -1])
	rel["offsets"].append_array([[0.0, 0.0], [0.0, 3.0 * SPACING]])
	rel["dress_offsets"].append_array([[0.0, 0.0], [0.0, 0.0]])
	read = DemoRelational.read(men, rel, SPACING * 0.25, SPACING * 0.5, Vector2(0.0, -1.0))
	assert_false(read["why"].has(0), "one stretched leader edge does not stretch the front man's window")
	men[3] = [float(slots[0][0]), float(slots[0][1]) - SPACING]
	read = DemoRelational.read(men, rel, SPACING * 0.25, SPACING * 0.5, Vector2(0.0, -1.0))
	assert_eq(read["why"].get(0, ""), "front_man", "one pitch ahead is where his leader would stand")


func test_a_dump_without_the_grid_front_is_named_in_the_verdict() -> void:
	var slots: Array = _grid(6, 4, SPACING)
	var snaps: Array = [_snapshot(0, slots, slots, false, "IDLE", [0.0, 1.0], {"slot_grid": {}}),
			_snapshot(30, slots, slots, false, "IDLE", [0.0, 1.0], {"slot_grid": {}})]
	assert_eq(int(_verdict(DemoDefects.analyze(snaps), "misslotted")["front_missing"]), 2,
			"each sample read without the front is counted")


func test_a_quarter_of_a_block_standing_a_quarter_turn_round_in_place_reads() -> void:
	# The front-left four by four of an eight-by-eight block stand turned a quarter turn round the
	# middle of their quarter. Each of them has his leader and his dressing man where a quarter
	# turn of the grid puts them, so read in his own turn only a man on the quarter's edge finds a
	# stranger near him. The turn itself, which the men stand on together, reads them all.
	var slots: Array = _grid(8, 8, SPACING)
	var quad: Array = []
	for r in range(4):
		for f in range(4):
			quad.append(r * 8 + f)
	var mid := Vector2.ZERO
	for i in quad:
		mid += Vector2(slots[i][0], slots[i][1])
	mid /= float(quad.size())
	var men: Array = slots.duplicate()
	for i in quad:
		var p: Vector2 = mid + (Vector2(slots[i][0], slots[i][1]) - mid).rotated(PI * 0.5)
		men[i] = [p.x, p.y]
	var snaps: Array = [_snapshot(0, men, slots, false, "IDLE"), _snapshot(30, men, slots, false, "IDLE")]
	var misslot: Dictionary = _verdict(DemoDefects.analyze(snaps), "misslotted")
	assert_almost_eq(float(misslot["worst"]), float(QUARTER_TURN_READ) / 64.0, 0.001, "the quarter, and the men behind it")
	assert_false(bool(misslot["pass"]), "so the verdict fails")


func test_a_quarter_turned_quarter_reads_the_same_whichever_way_the_front_faces() -> void:
	# The same block and the same quarter, the whole of it turned in the world with its front: the
	# men's own turns of exactly a quarter turn from the front must not be taken round with the
	# front one way and left with it another (DemoRelational.fronted_turns).
	var slots: Array = _grid(8, 8, SPACING)
	var rel: Dictionary = _relations_of(slots, {"formation_spacing": SPACING})
	var quad: Array = []
	for r in range(4):
		for f in range(4):
			quad.append(r * 8 + f)
	var mid := Vector2.ZERO
	for i in quad:
		mid += Vector2(slots[i][0], slots[i][1])
	mid /= float(quad.size())
	# The quarter turned either way, the whole turned square to the world and obliquely to it.
	for quarter in [PI * 0.5, -PI * 0.5]:
		var square_men: Array = []
		var placed: Array = []
		for i in range(slots.size()):
			var p := Vector2(slots[i][0], slots[i][1])
			placed.append(mid + (p - mid).rotated(quarter) if quad.has(i) else p)
		for world in [0.0, PI * 0.5, PI, -PI * 0.5, 0.37, PI * 0.25]:
			var men: Array = []
			for p in placed:
				var q: Vector2 = (p as Vector2).rotated(world)
				men.append([q.x, q.y])
			var front: Vector2 = Vector2(0.0, -1.0).rotated(world)
			var read: Dictionary = DemoRelational.read(men, rel, SPACING * 0.25, SPACING * 0.5, front)
			var wrong_men: Array = read["why"].keys()
			wrong_men.sort()
			if world == 0.0:
				square_men = wrong_men
				assert_eq(wrong_men.size(), QUARTER_TURN_READ, "quarter %.2f: %s" % [quarter, str(read["why"])])
			assert_eq(wrong_men, square_men,
					"quarter %.2f, front %s: the same men whichever way, %s"
					% [quarter, str(front), str(read["why"])])


func test_a_file_whose_front_two_men_traded_places_reads_both_of_them() -> void:
	# One file of four, its front two men traded: the front man stands with a man ahead of him,
	# who has his own leader behind him. No dressing man and no third man in the column decides
	# it: each of the two is read only by the rule for him.
	var slots: Array = _grid(1, 4, SPACING)
	var men: Array = slots.duplicate()
	men[0] = slots[1]
	men[1] = slots[0]
	var rel: Dictionary = _relations_of(slots, {"formation_spacing": SPACING})
	var read: Dictionary = DemoRelational.read(men, rel, SPACING * 0.25, SPACING * 0.5, Vector2(0.0, -1.0))
	assert_eq(int(read["behind_wrong"]), 3,
			"the front man with a man ahead, the man with his leader behind, and the man behind them")


## The relations of `slots` (an axis-aligned grid) with `walkers` still following in a drill.
func _drill_relations(slots: Array, walkers: Array) -> Dictionary:
	var rel: Dictionary = _relations_of(slots, {"formation_spacing": SPACING})
	var following: Array = []
	for i in range(slots.size()):
		following.append(1 if walkers.has(i) else 0)
	rel["following"] = following
	return rel


func test_a_man_walking_up_between_two_placed_men_of_a_file_puts_neither_behind_the_wrong_man() -> void:
	# A man of the next file, still walking to his place, passes between man 18 and his leader
	# 12, who have both taken theirs. He stands in 18's column nearer than 12, but he is passing
	# through, not standing in the file: 18 still stands behind his own leader.
	var slots: Array = _grid(6, 4, SPACING)
	var men: Array = slots.duplicate()
	men[13] = [float(slots[12][0]), float(slots[12][1]) + SPACING * 0.5]
	var rel: Dictionary = _drill_relations(slots, [13])
	var read: Dictionary = DemoRelational.read(men, rel, SPACING * 0.25, SPACING * 0.5)
	assert_eq(int(read["behind_wrong"]), 0, "no placed man stands behind the wrong man")
	assert_eq(int(read["walking"]), 2, "the walker and the man behind him are counted as left out")
	rel["following"] = []
	var turns: PackedFloat32Array = DemoRelational.local_turns(DemoRelational.edges(men, rel), men.size())
	assert_eq(DemoRelational._column_fault(men, 18, 12, turns[18], SPACING * 0.5, rel), "column",
			"precondition: read as placed, he puts 18 behind him")


func test_men_walking_off_to_one_side_do_not_turn_the_placed_men_beside_them() -> void:
	# Two files of eight; the rear four ranks are still walking and stand well off to the left.
	# Their relations are not yet theirs, so they must not turn the frame the placed men ahead of
	# them are read in: turned, man 6's column runs into the next file.
	var slots: Array = _grid(2, 8, SPACING)
	var men: Array = slots.duplicate()
	var walkers: Array = []
	for i in range(8, 16):
		men[i] = [float(slots[i][0]) - 6.0 * SPACING, slots[i][1]]
		walkers.append(i)
	var rel: Dictionary = _drill_relations(slots, walkers)
	var read: Dictionary = DemoRelational.read(men, rel, SPACING * 0.25, SPACING * 0.5)
	assert_eq(int(read["behind_wrong"]), 0, "every placed man is read in his placed neighbours' frame")


func test_men_behind_a_walker_off_to_one_side_do_not_turn_the_placed_men_beside_them() -> void:
	# Two files of eight. Only the left file's fifth man is still walking; the three men behind
	# him are not, yet stand off to the left with him. Each of them is left out, the man ahead of
	# him in his file not yet in his place, so his relations, the dressing ones to the placed men
	# of the right file beside him included, must not turn the frame of the placed men.
	var slots: Array = _grid(2, 8, SPACING)
	var men: Array = slots.duplicate()
	for i in [8, 10, 12, 14]:
		men[i] = [float(slots[i][0]) - 6.0 * SPACING, slots[i][1]]
	var read: Dictionary = DemoRelational.read(men, _drill_relations(slots, [8]), SPACING * 0.25,
			SPACING * 0.5)
	assert_eq(int(read["walking"]), 4, "the walker and every man behind him in his file")
	assert_eq(int(read["judged"]), 12, "the rest are judged")
	assert_eq(int(read["behind_wrong"]), 0, "every placed man is read in his placed neighbours' frame: %s"
			% str(read["why"]))


func test_a_man_behind_a_walker_passing_between_two_placed_men_puts_neither_behind_the_wrong_man() -> void:
	# Man 19 is not walking himself, but his leader 13 is, so he does not yet stand in the
	# finished grid: passing between man 18 and his leader 12, 0.6 of a rank pitch ahead of 18 (more
	# than the half pitch that would stand him level), he stands in no man's column.
	var slots: Array = _grid(6, 4, SPACING)
	var men: Array = slots.duplicate()
	men[19] = [float(slots[12][0]), float(slots[12][1]) + SPACING * 0.4]
	var read: Dictionary = DemoRelational.read(men, _drill_relations(slots, [13]), SPACING * 0.25,
			SPACING * 0.5)
	assert_eq(int(read["behind_wrong"]), 0, "no placed man stands behind the wrong man: %s" % str(read["why"]))


func test_a_man_no_placed_relation_reaches_is_not_judged() -> void:
	# A file of three whose rear two still walk: the front man's only relation is to a walker, so
	# no turn reads him and he is not judged; the sample holds no reading.
	var slots: Array = _grid(1, 3, SPACING)
	var read: Dictionary = DemoRelational.read(slots, _drill_relations(slots, [1, 2]), SPACING * 0.25,
			SPACING * 0.5, Vector2(0.0, -1.0))
	assert_eq(int(read["walking"]), 2, "the two walkers")
	assert_eq(int(read["judged"]), 0, "the front man has no placed relation to be read by")
	# So between two samples where the front two men stand traded, that sample neither reads 0 nor
	# ends the run of the two around it.
	var traded: Array = slots.duplicate()
	traded[0] = slots[1]
	traded[1] = slots[0]
	var none: Array = [0, 0, 0]
	var walking: Array = [0, 1, 1]
	var verdict: Dictionary = _verdict(DemoDefects.analyze([_drill_snap(0, traded, slots, none),
			_drill_snap(30, traded, slots, walking), _drill_snap(60, traded, slots, none)]), "misslotted")
	assert_false(bool(verdict["pass"]), "the misslot sustains across the sample with no man judged")


func test_men_with_no_relation_at_all_are_still_counted_walking() -> void:
	# Two men no relation joins, one still walking in a drill: no edge is read, but he is walking.
	var men: Array = [[0.0, 0.0], [SPACING * 3.0, 0.0]]
	var rel: Dictionary = {"leaders": [-1, -1], "offsets": [[0, 0], [0, 0]], "dress": [-1, -1],
			"dress_offsets": [[0, 0], [0, 0]], "following": [1, 0]}
	var read: Dictionary = DemoRelational.read(men, rel, SPACING * 0.25, SPACING * 0.5)
	assert_eq(int(read["edges"]), 0, "no relation is read")
	assert_eq(int(read["walking"]), 1, "the man still walking is counted so")


func test_a_man_whose_leader_rode_off_is_not_read_as_the_front_man_of_his_file() -> void:
	# One file of four; its second man rides a runner down (DemoChasers.drop), and the ranks close
	# up three tenths of a pitch each way, so the front man stands 1.4 pitches ahead of the third,
	# where a leader would stand. The third has a leader, though not one read: he is no front man.
	var slots: Array = _grid(1, 4, SPACING)
	var rel: Dictionary = _relations_of(slots, {"formation_spacing": SPACING})
	var men: Array = slots.duplicate()
	men[0] = [float(slots[0][0]), float(slots[0][1]) + 0.3 * SPACING]
	men[1] = [500.0, -300.0]
	men[2] = [float(slots[2][0]), float(slots[2][1]) - 0.3 * SPACING]
	men[3] = [float(slots[3][0]), float(slots[3][1]) - 0.3 * SPACING]
	var kept: Array = DemoChasers.drop(men, rel, [0, 1, 0, 0])
	assert_eq(int(kept[1]["leaders"][1]), DemoRelational.LEADER_DROPPED, "his leader is dropped, not none")
	var read: Dictionary = DemoRelational.read(kept[0], kept[1], SPACING * 0.25, SPACING * 0.5,
			Vector2(0.0, -1.0))
	assert_false(read["why"].has(1), "not read as a front man: %s" % str(read["why"]))
	# Precondition: with -1 for his leader, as a front man, he reads so.
	kept[1]["leaders"][1] = -1
	read = DemoRelational.read(kept[0], kept[1], SPACING * 0.25, SPACING * 0.5, Vector2(0.0, -1.0))
	assert_eq(read["why"].get(1, ""), "front_man", "precondition: a front man there reads wrong")


func test_teleporting_soldier_fails_superphysical_only_when_sustained() -> void:
	var slots: Array = _grid(6, 4, SPACING)
	var far1: Array = _grid(6, 4, SPACING, Vector2(0, 200))
	var far2: Array = _grid(6, 4, SPACING, Vector2(0, 400))
	# One big jump then stillness: a knockback-like transient, exempt.
	var transient: Array = [
		_snapshot(0, slots.duplicate(), slots), _snapshot(30, far1.duplicate(), far1),
		_snapshot(60, far1.duplicate(), far1)]
	assert_true(bool(_verdict(DemoDefects.analyze(transient), "superphysical_speed")["pass"]),
			"a single-sample spike is a legitimate impulse")
	# Jumping every sample: 200 wu / 0.5 s = 400 wu/s, sustained -> fails vs 126 sprint.
	var sustained: Array = [
		_snapshot(0, slots.duplicate(), slots), _snapshot(30, far1.duplicate(), far1),
		_snapshot(60, far2.duplicate(), far2)]
	assert_false(bool(_verdict(DemoDefects.analyze(sustained), "superphysical_speed")["pass"]),
			"soldiers holding 3x sprint across samples are super-physical")


## One sample per entry of `states`, `dt_ticks` apart, of a two-body block moving straight at
## `speed` wu/s, each sample tagged with its entry as the unit's state.
func _moving_pair(speed: float, dt_ticks: int, states: Array) -> Array:
	var slots: Array = [[0.0, 0.0], [10.0, 0.0]]
	var dt_sec: float = float(dt_ticks) / 60.0
	var out: Array = []
	for k in range(states.size()):
		var y: float = float(k) * speed * dt_sec
		out.append(_snapshot(k * dt_ticks, [[0.0, y], [10.0, y]], slots, false, String(states[k])))
	return out


func test_superphysical_speed_holds_a_router_to_its_flee_pace_cap() -> void:
	# A router runs at its flee pace (move_speed * GaitLimits.FLEE_SPEED_MULTIPLIER), above its
	# sprint by design, so its intervals are held to the flee-pace ceiling, not the sprint one.
	var sprint := 126.0
	var sprint_cap: float = sprint * GaitLimits.SUPERPHYSICAL_SPEED_FRAC
	var flee_cap: float = sprint_cap * GaitLimits.FLEE_SPEED_MULTIPLIER
	# Between the two ceilings, clear of the rounding margin on both sides.
	var v: float = 0.5 * (sprint_cap + flee_cap)
	var routing: Array = _moving_pair(v, 10, ["ROUTING", "ROUTING", "ROUTING", "ROUTING"])
	assert_true(bool(_verdict(DemoDefects.analyze(routing), "superphysical_speed")["pass"]),
			"a router running between its sprint and flee-pace ceilings is not super-physical")
	var marching: Array = _moving_pair(v, 10, ["MOVING", "MOVING", "MOVING", "MOVING"])
	assert_false(bool(_verdict(DemoDefects.analyze(marching), "superphysical_speed")["pass"]),
			"the same speed on a marching unit still is")


func test_superphysical_speed_holds_a_rallied_unit_pulling_up_to_its_flee_pace_cap() -> void:
	# A rallied unit is IDLE while its men still shed their flight's speed, so its intervals
	# that start with rally_halting set (Unit.shedding_flight) keep the router's ceiling. Once
	# no man carries more than his steering could give him, a spike past the sprint cap in the
	# re-form is flagged, including the first interval after the last such sample.
	var sprint := 126.0
	var sprint_cap: float = sprint * GaitLimits.SUPERPHYSICAL_SPEED_FRAC
	var flee_cap: float = sprint_cap * GaitLimits.FLEE_SPEED_MULTIPLIER
	var v: float = 0.5 * (sprint_cap + flee_cap)
	var halting: Array = _moving_pair(v, 10, ["IDLE", "IDLE", "IDLE", "IDLE"])
	for snap in halting:
		snap["units"][0]["rally_halting"] = true
	assert_true(bool(_verdict(DemoDefects.analyze(halting), "superphysical_speed")["pass"]),
			"men still shedding their flight's speed are not super-physical")
	var stopped: Array = _moving_pair(v, 10, ["IDLE", "IDLE", "IDLE", "IDLE", "IDLE"])
	stopped[0]["units"][0]["rally_halting"] = true
	assert_false(bool(_verdict(DemoDefects.analyze(stopped), "superphysical_speed")["pass"]),
			"a spike past the sprint cap once the men have shed it is flagged")


func test_superphysical_speed_picks_the_cap_from_the_interval_start() -> void:
	# The flee-pace allowance belongs to intervals that START routing. A unit that only
	# breaks at the last sample spent the intervals before it at its march pace, so a
	# sustained run over its sprint cap there still fails -- picking the cap off the
	# interval's END sample would have excused the second of the two.
	var sprint := 126.0
	var sprint_cap: float = sprint * GaitLimits.SUPERPHYSICAL_SPEED_FRAC
	var flee_cap: float = sprint_cap * GaitLimits.FLEE_SPEED_MULTIPLIER
	var v: float = 0.5 * (sprint_cap + flee_cap)
	var breaks_last: Array = _moving_pair(v, 10, ["MOVING", "MOVING", "ROUTING"])
	var verdict: Dictionary = _verdict(DemoDefects.analyze(breaks_last), "superphysical_speed")
	assert_false(bool(verdict["pass"]),
			"two march-pace intervals over the sprint cap fail even though the run ends routing")
	var margin: float = DemoDefects.speed_quantization_margin(10)
	assert_almost_eq(float(verdict["threshold"]), sprint_cap + margin, 0.001,
			"and the reported threshold is the sprint cap the failing intervals were held to")
	# A router flat out past even its flee-pace cap fails, reporting that cap.
	var too_fast: Array = _moving_pair(flee_cap * 1.5, 10, ["ROUTING", "ROUTING", "ROUTING"])
	var fast_verdict: Dictionary = _verdict(DemoDefects.analyze(too_fast), "superphysical_speed")
	assert_false(bool(fast_verdict["pass"]), "a router past its flee-pace cap is super-physical")
	assert_almost_eq(float(fast_verdict["threshold"]), flee_cap + margin, 0.001,
			"and the reported threshold is the flee-pace cap it was held to")


func test_superphysical_speed_rounding_margin_boundary() -> void:
	var slots: Array = [[0.0, 0.0], [10.0, 0.0]]
	var sprint := 126.0
	var cap: float = sprint * GaitLimits.SUPERPHYSICAL_SPEED_FRAC
	var dt_ticks := 10
	var dt_sec: float = float(dt_ticks) / 60.0
	var margin: float = DemoDefects.speed_quantization_margin(dt_ticks)
	var v_pass: float = cap + 0.5 * margin
	var snaps_pass: Array = [
		_snapshot(0, [[0.0, 0.0], [10.0, 0.0]], slots),
		_snapshot(10, [[0.0, v_pass * dt_sec], [10.0, v_pass * dt_sec]], slots),
		_snapshot(20, [[0.0, 2.0 * v_pass * dt_sec], [10.0, 2.0 * v_pass * dt_sec]], slots),
		_snapshot(30, [[0.0, 3.0 * v_pass * dt_sec], [10.0, 3.0 * v_pass * dt_sec]], slots),
	]
	var res_pass: Dictionary = DemoDefects.analyze(snaps_pass)
	var verdict_pass: Dictionary = _verdict(res_pass, "superphysical_speed")
	assert_true(bool(verdict_pass["pass"]),
			"speed at cap plus half margin passes rounding allowance")
	var reported_pass_threshold: float = float(verdict_pass["threshold"])
	assert_gt(reported_pass_threshold, cap,
			"reported threshold is greater than cap when a margin applied")
	var v_fail: float = cap + 2.0 * margin
	var snaps_fail: Array = [
		_snapshot(0, [[0.0, 0.0], [10.0, 0.0]], slots),
		_snapshot(10, [[0.0, v_fail * dt_sec], [10.0, v_fail * dt_sec]], slots),
		_snapshot(20, [[0.0, 2.0 * v_fail * dt_sec], [10.0, 2.0 * v_fail * dt_sec]], slots),
		_snapshot(30, [[0.0, 3.0 * v_fail * dt_sec], [10.0, 3.0 * v_fail * dt_sec]], slots),
	]
	var res_fail: Dictionary = DemoDefects.analyze(snaps_fail)
	var verdict_fail: Dictionary = _verdict(res_fail, "superphysical_speed")
	assert_false(bool(verdict_fail["pass"]),
			"speed at cap plus 2x margin fails superphysical check")
	var reported_fail_threshold: float = float(verdict_fail["threshold"])
	assert_gt(reported_fail_threshold, cap,
			"reported threshold in failing verdict is also greater than cap when a margin applied")


func test_whipsaw_verdict_fails_an_oscillating_march() -> void:
	var slots: Array = _grid(6, 4, SPACING)
	var snaps: Array = []
	# Eight swings = six direction reversals, well past the S-detour allowance the
	# threshold is calibrated to (a legitimate detour produces at most about three).
	var angles: Array = [0.0, 0.6, 0.0, 0.6, 0.0, 0.6, 0.0, 0.6]
	for i in range(angles.size()):
		snaps.append(_snapshot(i * 60, slots.duplicate(), slots, false, "MOVING",
				[cos(angles[i]), sin(angles[i])]))
	assert_false(bool(_verdict(DemoDefects.analyze(snaps), "facing_whipsaw")["pass"]),
			"a facing that keeps reversing direction while marching is a whipsaw")


func test_flutter_run_counts_back_to_back_small_reversals() -> void:
	var ticks: Array = [0, 1, 2, 3, 4, 5, 6, 7]
	var half_degree: float = deg_to_rad(0.5)
	var flutter: Array = [0.0, half_degree, 0.0, half_degree, 0.0, half_degree, 0.0, half_degree]
	assert_eq(DemoDefects.longest_flutter_run(ticks, flutter, deg_to_rad(0.1), 4), 6,
			"a half-degree period-2 flip reverses on every sample after the first")
	var turn: Array = []
	for i in range(8):
		turn.append(i * half_degree)
	assert_eq(DemoDefects.longest_flutter_run(ticks, turn, deg_to_rad(0.1), 4), 0,
			"a steady turn never reverses")
	var s_curve: Array = [0.0, 0.01, 0.02, 0.03, 0.02, 0.01, 0.0, 0.01]
	assert_eq(DemoDefects.longest_flutter_run(ticks, s_curve, deg_to_rad(0.1), 4), 1,
			"an S-curve's direction changes are isolated, not back to back")


func test_flutter_run_ignores_sparse_samples_and_sub_floor_noise() -> void:
	var half_degree: float = deg_to_rad(0.5)
	var flip: Array = [0.0, half_degree, 0.0, half_degree, 0.0, half_degree]
	assert_eq(DemoDefects.longest_flutter_run([0, 60, 120, 180, 240, 300], flip,
			deg_to_rad(0.1), 4), 0, "samples a minute apart cannot show a per-tick flip")
	var tiny: Array = [0.0, 0.0001, 0.0, 0.0001, 0.0, 0.0001]
	assert_eq(DemoDefects.longest_flutter_run([0, 1, 2, 3, 4, 5], tiny, deg_to_rad(0.1), 4), 0,
			"alternation below the floor is float noise, not a facing defect")


func test_flutter_run_handles_the_wrap_gap_boundary_and_held_ticks() -> void:
	var half_degree: float = deg_to_rad(0.5)
	# Flipping across the +/-pi seam: plain subtraction would read each step as ~2 pi.
	var seam: Array = []
	for i in range(8):
		seam.append(PI - half_degree * 0.5 if i % 2 == 0 else -PI + half_degree * 0.5)
	assert_eq(DemoDefects.longest_flutter_run([0, 1, 2, 3, 4, 5, 6, 7], seam, deg_to_rad(0.1), 4),
			6, "a flip across the seam is a half-degree swing, not a full turn")
	var steady: Array = []
	for i in range(8):
		steady.append(wrapf(PI - 3.0 * half_degree + i * half_degree, -PI, PI))
	assert_eq(DemoDefects.longest_flutter_run([0, 1, 2, 3, 4, 5, 6, 7], steady, deg_to_rad(0.1), 4),
			0, "a steady turn through the seam never reverses")
	var flip: Array = [0.0, half_degree, 0.0, half_degree, 0.0]
	assert_eq(DemoDefects.longest_flutter_run([0, 4, 8, 12, 16], flip, deg_to_rad(0.1), 4), 3,
			"samples exactly max_gap apart still chain")
	assert_eq(DemoDefects.longest_flutter_run([0, 5, 10, 15, 20], flip, deg_to_rad(0.1), 4), 0,
			"one tick past max_gap breaks every link")
	var held: Array = [0.0, half_degree, 0.0, 0.0, half_degree, 0.0, half_degree]
	assert_eq(DemoDefects.longest_flutter_run([0, 1, 2, 3, 4, 5, 6], held, deg_to_rad(0.1), 4), 4,
			"a held tick pauses the alternation without ending it")


func test_flutter_run_ends_when_the_facing_is_held_longer_than_the_gap() -> void:
	# What a dump shows of a block on a slow curve: its rounded facing takes one step now and then.
	var step: float = 0.01
	var ticks: Array = []
	var curve: Array = []
	for i in range(41):
		ticks.append(i * 2)
		curve.append(step if (i / 10) % 2 == 1 else 0.0)
	assert_eq(DemoDefects.longest_flutter_run(ticks, curve, deg_to_rad(0.1), 4), 0,
			"turns 20 ticks apart are corrections of the way, not a flutter")
	var brief: Array = [0.0, step, step, 0.0, 0.0, step, step, 0.0]
	assert_eq(DemoDefects.longest_flutter_run([0, 2, 4, 6, 8, 10, 12, 14], brief, deg_to_rad(0.1), 4),
			3, "turns no more than the gap apart still chain over a held sample")


func test_flutter_verdict_skips_contact_and_non_moving_samples() -> void:
	var slots: Array = _grid(6, 4, SPACING)
	var half_degree: float = deg_to_rad(0.5)
	for state in ["IDLE", "FIGHTING"]:
		var snaps: Array = []
		for i in range(10):
			var a: float = half_degree if i % 2 == 1 else 0.0
			snaps.append(_snapshot(i * 2, slots.duplicate(), slots, state == "FIGHTING", state,
					[cos(a), sin(a)]))
		assert_true(bool(_verdict(DemoDefects.analyze(snaps), "facing_flutter")["pass"]),
				"a flip while %s is not a marching flutter" % state)
	var engaged: Array = []
	for i in range(10):
		var a: float = half_degree if i % 2 == 1 else 0.0
		engaged.append(_snapshot(i * 2, slots.duplicate(), slots, true, "MOVING", [cos(a), sin(a)]))
	assert_true(bool(_verdict(DemoDefects.analyze(engaged), "facing_flutter")["pass"]),
			"a flip while marching in contact is contact jitter, not a steering defect")


func test_flutter_verdict_fails_a_small_amplitude_flip_the_whipsaw_misses() -> void:
	var slots: Array = _grid(6, 4, SPACING)
	var snaps: Array = []
	var half_degree: float = deg_to_rad(0.5)
	for i in range(10):
		var a: float = half_degree if i % 2 == 1 else 0.0
		snaps.append(_snapshot(i * 2, slots.duplicate(), slots, false, "MOVING", [cos(a), sin(a)]))
	var result: Dictionary = DemoDefects.analyze(snaps)
	assert_true(bool(_verdict(result, "facing_whipsaw")["pass"]),
			"sanity check: every swing is under the whipsaw floor")
	assert_false(bool(_verdict(result, "facing_flutter")["pass"]),
			"a half-degree flip every other tick, sustained, is a flutter")


func test_a_heading_that_only_rounds_to_and_fro_is_no_flutter() -> void:
	var facings: Array = []
	var fronts: Array = []
	for i in range(8):
		facings.append(deg_to_rad(-61.89 if i % 2 == 0 else -62.67))
		fronts.append(deg_to_rad(-62.28 - 0.02 * i))
	assert_eq(DemoDefects.longest_flutter_run(range(8), facings, deg_to_rad(0.1), 4), 6, "setup: the rounded facing")
	assert_eq(DemoDefects.longest_flutter_run(range(8), DemoDefects.finer_headings(facings, fronts),
			deg_to_rad(0.1), 4), 0, "the block turned slowly one way")
	fronts = facings.duplicate()
	assert_eq(DemoDefects.longest_flutter_run(range(8), DemoDefects.finer_headings(facings, fronts),
			deg_to_rad(0.1), 4), 6, "a block whose grid swings with it does flutter")
	fronts.fill(NAN)
	assert_eq(DemoDefects.finer_headings(facings, fronts).size(), 8, "a dump without the front")
	assert_almost_eq(float(DemoDefects.finer_headings(facings, fronts)[1]), float(facings[1]), 1e-6)
	fronts = [0.0, PI / 2.0]
	assert_almost_eq(float(DemoDefects.finer_headings([0.0, 0.005], fronts)[1]), 0.005, 1e-6,
			"places dealt afresh on another side are no turn")


func test_misslot_is_suppressed_while_the_block_is_in_transit() -> void:
	# Bodies caught halfway along their walks to reassigned positions (a reshape in
	# flight): nobody stands ON any slot, identity is noise, and the settled gate must
	# suppress the fraction -- a uniform offset won't do here, the fit would absorb it.
	var slots: Array = _grid(6, 4, SPACING)
	var transit: Array = []
	for i in range(slots.size()):
		var a: Array = slots[i]
		var b: Array = slots[(i * 7 + 3) % slots.size()]
		transit.append([(float(a[0]) + float(b[0])) * 0.5, (float(a[1]) + float(b[1])) * 0.5])
	var snaps: Array = [
		_snapshot(0, transit.duplicate(), slots), _snapshot(60, transit.duplicate(), slots),
		_snapshot(120, transit.duplicate(), slots)]
	assert_true(bool(_verdict(DemoDefects.analyze(snaps), "misslotted")["pass"]),
			"a block in transit between grids is not a rank swap")


func test_a_converging_transition_passes_where_a_stuck_defect_fails() -> void:
	# A legitimate long transition (a reshape walking bodies onto a new grid) reads far
	# out of tolerance for many samples while steadily improving; a stuck defect holds.
	# The convergence-aware sustain gate separates them with no maneuver knowledge.
	# A rigid translation would be absorbed by the fit, so build genuine shape error
	# with COMPRESSED grids annealing toward the ordered spacing.
	var slots: Array = _grid(6, 4, SPACING)
	var far: Array = _grid(6, 4, SPACING * 0.3)
	var mid: Array = _grid(6, 4, SPACING * 0.55)
	var near: Array = _grid(6, 4, SPACING * 0.8)
	var converging: Array = [
		_snapshot(0, far, slots), _snapshot(60, mid, slots), _snapshot(120, near, slots),
		_snapshot(180, slots.duplicate(), slots)]
	assert_true(bool(_verdict(DemoDefects.analyze(converging), "follow_error")["pass"]),
			"a steadily improving residual is a transition, not a defect")
	var stuck: Array = [
		_snapshot(0, far.duplicate(), slots), _snapshot(60, far.duplicate(), slots),
		_snapshot(120, far.duplicate(), slots)]
	assert_false(bool(_verdict(DemoDefects.analyze(stuck), "follow_error")["pass"]),
			"the same magnitude holding flat is a defect")


func test_whole_block_deformations_fail_follow_error_where_a_small_one_does_not() -> void:
	var slots: Array = _grid(6, 4, SPACING)
	var sheared: Array = []
	for i in range(slots.size()):
		sheared.append([float(slots[i][0]) + SPACING * floorf(i / 6.0), slots[i][1]])
	var cases: Dictionary = {"compressed": _grid(6, 4, SPACING * 0.4),
			"spread": _grid(6, 4, SPACING * 1.6), "sheared": sheared}
	for what in cases:
		var men: Array = cases[what]
		var snaps: Array = [_snapshot(0, men, slots), _snapshot(60, men, slots), _snapshot(120, men, slots)]
		assert_false(bool(_verdict(DemoDefects.analyze(snaps), "follow_error")["pass"]),
				"a block %s as a whole is out of shape" % what)
	var line: Array = _grid(40, 1, SPACING)
	var bent: Array = []
	for i in range(40):
		bent.append([minf(i, 19.0) * SPACING, maxf(i - 19.0, 0.0) * SPACING])
	var snaps_bent: Array = [_snapshot(0, bent, line), _snapshot(60, bent, line), _snapshot(120, bent, line)]
	assert_false(bool(_verdict(DemoDefects.analyze(snaps_bent), "follow_error")["pass"]),
			"a 40-file line bent through a right angle is out of shape")
	var nudged: Array = _grid(6, 4, SPACING * 0.9)
	var ok: Array = [_snapshot(0, nudged, slots), _snapshot(60, nudged, slots), _snapshot(120, nudged, slots)]
	assert_true(bool(_verdict(DemoDefects.analyze(ok), "follow_error")["pass"]),
			"a block a tenth tighter than ordered is within tolerance")


func test_a_scrambled_block_and_one_with_every_file_reversed_fail_misslotted() -> void:
	var slots: Array = _grid(6, 4, SPACING)
	var scrambled: Array = []
	var reversed: Array = []
	for i in range(slots.size()):
		scrambled.append(slots[[17, 3, 22, 9, 14, 0, 19, 6, 11, 23, 2, 15, 8, 20, 5, 13, 1, 18, 10, 21, 7, 12, 4, 16][i]])
		reversed.append([-float(slots[i][0]), slots[i][1]])
	for men in [scrambled, reversed]:
		var snaps: Array = [_snapshot(0, men, slots), _snapshot(60, men, slots), _snapshot(120, men, slots)]
		assert_false(bool(_verdict(DemoDefects.analyze(snaps), "misslotted")["pass"]),
				"men on the grid behind the wrong men fail misslotted, however many")


func test_a_single_file_walking_back_through_itself_fails_file_crossing_in_a_wide_block() -> void:
	var grid: Array = _grid(10, 4, SPACING)
	var back: Array = grid.duplicate()
	for r in range(4):
		back[r * 10 + 3] = grid[(3 - r) * 10 + 3]
	var snaps: Array = [_snapshot(0, grid, grid), _snapshot(30, back, grid), _snapshot(60, grid, grid)]
	var result: Dictionary = DemoDefects.analyze(snaps)
	assert_false(bool(_verdict(result, "file_crossing")["pass"]),
			"one file of ten reversing along itself, the men passing through one another")
	assert_true(bool(_verdict(result, "path_crossing")["pass"]),
			"path_crossing, counting the whole block, cannot see it")


## Per man of a 6 x 4 grid, 1 for the men `men`, else 0: a dump's per-man flag.
func _flags(men: Array) -> Array:
	var out: Array = []
	for i in range(24):
		out.append(1 if men.has(i) else 0)
	return out


## Three samples of a 6 x 4 grid: in place, `middle`, in place; the middle sample's men flagged
## by `flags` (a dump field name to its per-man flags).
func _out_and_back(middle: Array, flags: Dictionary) -> Array:
	var grid: Array = _grid(6, 4, SPACING)
	var snaps: Array = [_snapshot(0, grid, grid), _snapshot(30, middle, grid),
			_snapshot(60, grid, grid)]
	snaps[1]["units"][0]["soldiers_full"].merge(flags)
	return snaps


func test_riders_riding_a_runner_down_are_left_out_of_the_crossing_routes() -> void:
	var corners: Array = [0, 5, 18, 23]
	var result: Dictionary = DemoDefects.analyze(_out_and_back(
			_swap_corners(_grid(6, 4, SPACING)), {"chasing": _flags(corners)}))
	for metric in ["path_crossing", "file_crossing"]:
		assert_true(bool(_verdict(result, metric)["pass"]), "%s: the chasers ride their own way" % metric)
		assert_eq(float(_verdict(result, metric)["worst"]), 0.0, "%s: no man in place crossed" % metric)


func test_riders_riding_back_are_still_judged_on_their_routes() -> void:
	var result: Dictionary = DemoDefects.analyze(_out_and_back(
			_swap_corners(_grid(6, 4, SPACING)), {"riding_back": _flags([0, 5, 18, 23])}))
	assert_false(bool(_verdict(result, "path_crossing")["pass"]),
			"a rider riding back is stepped to his slot: trading places on the way is a route defect")


func test_men_in_place_who_trade_places_fail_while_others_chase() -> void:
	var grid: Array = _grid(6, 4, SPACING)
	var middle: Array = _swap_corners(grid)
	for i in [2, 3]:
		middle[i] = [float(grid[i][0]) + 400.0, float(grid[i][1]) - 300.0]
	var result: Dictionary = DemoDefects.analyze(_out_and_back(middle, {"chasing": _flags([2, 3])}))
	assert_false(bool(_verdict(result, "path_crossing")["pass"]),
			"leaving the chasers out leaves the corner men's crossing routes judged")


func test_riders_far_off_riding_back_do_not_swing_the_fit_onto_the_men_in_place() -> void:
	var grid: Array = _grid(6, 4, SPACING)
	var middle: Array = grid.duplicate()
	var away: Array = [0, 6, 12, 18, 1, 7, 13, 19]
	for i in away:
		middle[i] = [float(grid[i][0]) - 500.0, float(grid[i][1]) + 600.0]
	var result: Dictionary = DemoDefects.analyze(_out_and_back(middle, {"riding_back": _flags(away)}))
	assert_eq(float(_verdict(result, "path_crossing")["worst"]), 0.0,
			"the men in their places did not move and the riders rode out and back side by side")


func test_exemption_error_rejects_a_metric_the_analyzer_does_not_emit() -> void:
	var entry: Dictionary = {"uids": [0], "reason": "a reason"}
	assert_ne(DemoDefects.exemption_error("shape_residual", entry), "",
			"a retired metric forgives nothing, so it is refused")
	assert_ne(DemoDefects.exemption_error("path_crosing", entry), "", "a typo is refused")
	for metric in DemoDefects.EXEMPTABLE_METRICS:
		assert_eq(DemoDefects.exemption_error(metric, entry), "", "%s is a metric analyze emits" % metric)


func test_median_relative_speed_ignores_the_blocks_drift_and_reads_men_walking_among_themselves() -> void:
	var grid: Array = _grid(6, 4, SPACING)
	var drifted: Array = _grid(6, 4, SPACING, Vector2(30.0, 0.0))
	assert_almost_eq(DemoDefects.median_relative_speed(grid, drifted, 60), 0.0, 0.001,
			"a block marching on stands still among itself")
	var walking: Array = []
	for i in range(grid.size()):
		walking.append([float(grid[i][0]), float(grid[i][1]) + (10.0 if i % 2 == 0 else -10.0)])
	assert_gt(DemoDefects.median_relative_speed(grid, walking, 60), 5.0, "men moving relative to each other")


func _mask_series(counts: Array, rms: Array, deals: Array) -> Dictionary:
	var n: int = counts.size()
	var ticks: Array = []
	var zeros: Array = []
	var frontage: Array = []
	var formation: Array = []
	var anchors: Array = []
	for i in range(n):
		ticks.append(i * 60)
		zeros.append(-1)
		frontage.append(6)
		formation.append("NORMAL")
		anchors.append(false)
	return {"ticks": ticks, "counts": counts, "follow_rms": rms, "follow_far": rms.duplicate(),
			"deal": deals, "frontage": frontage, "formation": formation, "last_reshape_tick": zeros,
			"last_redeal_tick": zeros.duplicate(), "anchor_held": anchors,
			"motion_ref": {"formation_spacing": SPACING, "file_pitch": SPACING, "rank_pitch": SPACING,
					"jog_speed": 64.0, "back_speed_fraction": 0.5}}


func test_a_casualty_or_a_new_deal_opens_a_window_for_misslot_until_the_men_settle() -> void:
	var series: Dictionary = _mask_series([24, 24, 22, 22, 22], [0.0, 0.0, 20.0, 20.0, 1.0],
			[[1], [1], [2], [2], [2]])
	var all_judged: Array = [true, true, true, true, true]
	var strayed: Dictionary = series.duplicate()
	strayed["follow_far"] = [0.0, 0.0, 60.0, 60.0, 1.0]
	assert_eq(DemoDefects.follow_error_mask(strayed, all_judged), all_judged,
			"without the flag a headcount drop opens no window for men farther off than the fallen put them")
	assert_eq(DemoDefects.follow_error_mask(series, all_judged, true), [true, true, false, false, true],
			"with it, the men closing up are not judged until they have settled")
	var redealt: Dictionary = _mask_series([24, 24, 24, 24, 24], [0.0, 0.0, 20.0, 20.0, 1.0],
			[[1], [1], [2], [2], [2]])
	assert_eq(DemoDefects.follow_error_mask(redealt, all_judged, true), [true, true, false, false, true],
			"a change of who follows whom opens one at the same headcount")


func test_a_casualty_window_starts_at_the_casualty_not_at_an_earlier_reshape() -> void:
	var series: Dictionary = _mask_series([24, 24, 22, 22, 22], [0.0, 0.0, 20.0, 20.0, 1.0],
			[[1], [1], [2], [2], [2]])
	series["last_reshape_tick"] = [0, 0, 0, 0, 0]
	series["ticks"] = LATE_TICKS
	var all_judged: Array = [true, true, true, true, true]
	assert_eq(DemoDefects.follow_error_mask(series, all_judged, true), [true, true, false, false, true],
			"a unit reshaped long ago still gets the reflow window from its casualty")


func test_a_formation_or_frontage_change_after_an_earlier_stamp_starts_its_own_window() -> void:
	var all_judged: Array = [true, true, true, true, true]
	var toggled: Dictionary = _mask_series([24, 24, 24, 24, 24], [0.0, 0.0, 20.0, 20.0, 1.0],
			[[1], [1], [1], [1], [1]])
	toggled["last_reshape_tick"] = [0, 0, 0, 0, 0]
	toggled["ticks"] = LATE_TICKS
	toggled["formation"] = ["NORMAL", "NORMAL", "SQUARE", "SQUARE", "SQUARE"]
	assert_eq(DemoDefects.follow_error_mask(toggled, all_judged), [true, true, false, false, true],
			"a formation toggle long after the last frontage stamp is forgiven while the men walk")
	var widened: Dictionary = _mask_series([24, 24, 24, 24, 24], [0.0, 0.0, 20.0, 20.0, 1.0],
			[[1], [1], [1], [1], [1]])
	widened["last_reshape_tick"] = [0, 0, 0, 0, 0]
	widened["ticks"] = LATE_TICKS
	widened["frontage"] = [6, 6, 12, 12, 12]
	assert_eq(DemoDefects.follow_error_mask(widened, all_judged), [true, true, false, false, true])


func test_follow_error_reports_how_many_pieces_the_relations_fall_into() -> void:
	var slots: Array = _grid(6, 4, SPACING)
	var snaps: Array = [_snapshot(0, slots, slots), _snapshot(60, slots, slots)]
	assert_eq(int(_verdict(DemoDefects.analyze(snaps), "follow_error")["pieces"]), 1,
			"one block, one connected piece")


# --- declared expectations (intent as data) ------------------------------------------

func _swap_corners(grid: Array) -> Array:
	# Trade both diagonal corner pairs of a 6x4 block: four men cross the entire
	# formation, and the two diagonals genuinely intersect at its centre. A plain
	# two-man swap cannot serve here -- its paths are collinear, and for a block that
	# small the swap IS a rigid 180-degree turn, which the fit correctly absorbs.
	var out: Array = grid.duplicate()
	out[0] = grid[23]
	out[23] = grid[0]
	out[5] = grid[18]
	out[18] = grid[5]
	return out


func test_crossing_indices_ignores_a_block_that_only_turned_and_marched() -> void:
	var before: Array = _grid(6, 4, SPACING, Vector2(50, 50))
	var after: Array = _grid(6, 4, SPACING, Vector2(95, 20), deg_to_rad(35.0))
	assert_eq(DemoDefects.crossing_indices(before, after, SPACING * 0.5).size(), 0,
			"rigid motion is removed first, so no man has an in-formation route at all")


func test_crossing_indices_names_the_men_who_traded_places_across_the_block() -> void:
	var grid: Array = _grid(6, 4, SPACING)
	var crossed: Array = DemoDefects.crossing_indices(grid, _swap_corners(grid), SPACING * 0.5)
	assert_eq(crossed, [0, 5, 18, 23], "exactly the four corner men took crossing routes")


func test_crossing_indices_drops_jostle_below_the_travel_floor() -> void:
	var grid: Array = _grid(6, 4, SPACING)
	var jittered: Array = []
	for i in range(grid.size()):
		var away: float = 1.0 if i % 2 == 0 else -1.0
		jittered.append([float(grid[i][0]) + away * SPACING * 0.1,
				float(grid[i][1]) - away * SPACING * 0.1])
	assert_eq(DemoDefects.crossing_indices(grid, jittered, SPACING * 0.5).size(), 0,
			"sub-floor jitter is press, not a journey across the block")


func test_men_in_one_line_round_a_bend_cross_nobody() -> void:
	# The second man's route cuts across the first's by a wu or two, one behind the other all the way.
	var stay: Array = [[0.0, 300.0], [40.0, 300.0]]
	var before: Array = [[20.0, 0.0], [0.0, -4.0]] + stay
	var after: Array = [[90.0, 1.0], [70.0, 3.0]] + stay
	assert_eq(DemoDefects.crossing_indices(before, after, SPACING, [], [2, 3]), [],
			"neither of the two came to the other's side")
	after[1] = [70.0, 8.0]
	assert_eq(DemoDefects.crossing_indices(before, after, SPACING, [], [2, 3]), [0, 1],
			"a man who comes out well to the side of the one ahead has crossed him")
	assert_true(DemoDefects._one_behind_the_other(Vector2(20, 1), Vector2(20, -2), Vector2(70, 1),
			Vector2(70, 4), 5.0), "in line, the same man ahead")
	assert_false(DemoDefects._one_behind_the_other(Vector2(20, 1), Vector2(-20, -2), Vector2(70, 1),
			Vector2(110, 4), 5.0), "the man behind has gone past")
	assert_false(DemoDefects._one_behind_the_other(Vector2(20, 1), Vector2(20, -2), Vector2(-70, 1),
			Vector2(70, 4), 5.0), "they go opposite ways")


func test_repeated_place_trading_fails_path_crossing_while_a_turn_passes() -> void:
	var grid: Array = _grid(6, 4, SPACING)
	var swapped: Array = _swap_corners(grid)
	var trading: Array = [
		_snapshot(0, grid, grid), _snapshot(30, swapped, grid), _snapshot(60, grid, grid)]
	assert_false(bool(_verdict(DemoDefects.analyze(trading), "path_crossing")["pass"]),
			"men crossing the block to trade places is a route defect")
	var turning: Array = [
		_snapshot(0, _grid(6, 4, SPACING), grid),
		_snapshot(30, _grid(6, 4, SPACING, Vector2.ZERO, deg_to_rad(20.0)), grid),
		_snapshot(60, _grid(6, 4, SPACING, Vector2.ZERO, deg_to_rad(40.0)), grid)]
	assert_true(bool(_verdict(DemoDefects.analyze(turning), "path_crossing")["pass"]),
			"a block turning through the same angles keeps every man on his own route")


## Samples `every` ticks apart of a 6 x 4 block whose men walk straight to one another's places in
## four seconds, each sample flagging the men `chasing` finds there (tick -> men).
func _walk_through_each_other(every: int, chasing: Callable = func(_t: int) -> Array: return []) -> Array:
	var grid: Array = _grid(6, 4, SPACING)
	var snaps: Array = []
	for t in range(0, 241, every):
		var men: Array = []
		for i in range(grid.size()):
			var from := Vector2(grid[i][0], grid[i][1])
			var to: Array = grid[(i * 7 + 3) % grid.size()]
			var at: Vector2 = from.lerp(Vector2(to[0], to[1]), t / 240.0)
			men.append([at.x, at.y])
		snaps.append(_snapshot(t, men, grid))
		snaps[-1]["units"][0]["soldiers_full"]["chasing"] = _flags(chasing.call(t))
	return snaps


func test_men_walking_through_each_other_fail_path_crossing_however_closely_sampled() -> void:
	for every in [60, 10, 2]:
		assert_false(bool(_verdict(DemoDefects.analyze(_walk_through_each_other(every)),
				"path_crossing")["pass"]), "samples %d ticks apart" % every)


func test_men_who_cross_a_few_at_a_time_fail_path_crossing() -> void:
	# Samples ten ticks apart of a 10 x 4 block. Four men of the front two ranks trade places
	# corner to corner in a second; three seconds later four others, and then four more.
	var grid: Array = _grid(10, 4, SPACING)
	var snaps: Array = []
	for t in range(0, 541, 10):
		var men: Array = grid.duplicate()
		for bout in range(3):
			var done: float = clampf((t - bout * 240) / 60.0, 0.0, 1.0)
			var f: int = bout * 4
			for trade in [[f, f + 11], [f + 11, f], [f + 1, f + 10], [f + 10, f + 1]]:
				var from := Vector2(grid[trade[0]][0], grid[trade[0]][1])
				var at: Vector2 = from.lerp(Vector2(grid[trade[1]][0], grid[trade[1]][1]), done)
				men[trade[0]] = [at.x, at.y]
		snaps.append(_snapshot(t, men, grid))
	var all: Dictionary = _verdict(DemoDefects.analyze(snaps), "path_crossing")
	assert_false(bool(all["pass"]), "a tenth of the block at a time, three tenths in all")
	assert_almost_eq(float(all["worst"]), 0.2, 0.0001, "two tenths beyond the worst second")
	var one: Dictionary = _verdict(DemoDefects.analyze(snaps.slice(0, 24)), "path_crossing")
	assert_true(bool(one["pass"]), "four men trading places once is within tolerance")


func test_a_rider_who_chases_between_two_ends_of_a_window_is_left_out_of_it() -> void:
	var half: Callable = func(t: int) -> Array: return range(24) if t % 60 == 30 else []
	assert_eq(float(_verdict(DemoDefects.analyze(_walk_through_each_other(10, half)),
			"path_crossing")["worst"]), 0.0, "every man chases at some sample of every window")


func test_crossing_indices_with_groups_pairs_only_men_of_one_group() -> void:
	var grid: Array = _grid(6, 4, SPACING)
	var swapped: Array = _swap_corners(grid)
	var apart: Array = []
	for i in range(grid.size()):
		apart.append(i)
	assert_eq(DemoDefects.crossing_indices(grid, swapped, SPACING * 0.5, apart), [],
			"men who each stand in a group of their own cross nobody")
	var together: Array = apart.duplicate()
	together[5] = 0
	assert_eq(DemoDefects.crossing_indices(grid, swapped, SPACING * 0.5, together), [0, 5],
			"two corner men of one group still cross each other's route")


func test_men_of_one_file_walking_through_each_other_fail_file_crossing() -> void:
	# One file of four. The front and rear men trade places by routes that cross at the middle
	# of the file, each sidestepping the same way, while the two between stand still.
	var file: Array = _grid(1, 4, SPACING)
	var through: Array = file.duplicate()
	through[0] = [float(file[3][0]) + 5.0, float(file[3][1])]
	through[3] = [float(file[0][0]) + 5.0, float(file[0][1])]
	var walking: Dictionary = DemoDefects.analyze([_snapshot(0, file, file),
			_snapshot(30, through, file), _snapshot(60, file, file)])
	assert_false(bool(_verdict(walking, "file_crossing")["pass"]),
			"two men of one file whose routes cross, sample after sample, have walked through each other")
	var once: Dictionary = DemoDefects.analyze([_snapshot(0, file, file), _snapshot(30, through, file)])
	assert_true(bool(_verdict(once, "file_crossing")["pass"]),
			"one crossing between two samples is a transient, as for path_crossing")
	var standing: Dictionary = DemoDefects.analyze([_snapshot(0, file, file), _snapshot(30, file, file)])
	assert_true(bool(_verdict(standing, "file_crossing")["pass"]), "a file standing still crosses nothing")
	# The corner swap across a block sends the two corner men of file 0, and of file 5, the
	# length of their files on routes that cross.
	var grid: Array = _grid(6, 4, SPACING)
	var trading: Dictionary = DemoDefects.analyze([_snapshot(0, grid, grid),
			_snapshot(30, _swap_corners(grid), grid), _snapshot(60, grid, grid)])
	assert_false(bool(_verdict(trading, "file_crossing")["pass"]),
			"corner men trading the ends of their own files cross within them")


func test_exemption_requires_named_units_and_a_written_reason() -> void:
	var good: Dictionary = {"uids": [0], "reason": "the drill re-deals every man"}
	assert_eq(DemoDefects.exemption_error("path_crossing", good), "",
			"named units plus a stated reason is usable")
	assert_ne(DemoDefects.exemption_error("path_crossing", "just a string"), "",
			"a bare reason cannot say which units it covers")
	assert_ne(DemoDefects.exemption_error("path_crossing", {"uids": [0], "reason": ""}), "",
			"an exemption with no reason is indistinguishable from silencing a defect")
	assert_ne(DemoDefects.exemption_error("path_crossing", {"uids": [0], "reason": "  "}), "",
			"and whitespace is not a reason either")
	assert_ne(DemoDefects.exemption_error("path_crossing", {"uids": [], "reason": "r"}), "",
			"an empty uid list would forgive nothing or everything")
	assert_ne(DemoDefects.exemption_error("path_crossing", {"uids": ["a"], "reason": "r"}), "",
			"uids are numbers")
	assert_ne(DemoDefects.exemption_error("", good), "", "the metric name is required")


func test_an_exemption_forgives_only_the_units_it_names() -> void:
	# The shape most real declarations take: a multi-unit clip where one unit's maneuver
	# is deliberate and another unit's failure of the SAME metric is genuine.
	var verdicts: Array = [
		{"uid": 0, "metric": "path_crossing", "pass": false, "worst": 0.4, "threshold": 0.15},
		{"uid": 1, "metric": "path_crossing", "pass": false, "worst": 0.9, "threshold": 0.15},
		{"uid": 0, "metric": "blob", "pass": false, "worst": 1.0, "threshold": 4.5},
	]
	var out: Array = DemoDefects.apply_exemptions(
			verdicts, {"path_crossing": {"uids": [0], "reason": "counter-march"}})
	assert_true(bool(out[0]["pass"]), "the named unit's metric is forgiven")
	assert_eq(String(out[0]["exempt"]), "counter-march", "and carries its reason for printing")
	assert_false(bool(out[1]["pass"]),
			"an unnamed unit's failure of the same metric survives")
	assert_false(out[1].has("exempt"), "and is not dressed up as an exemption")
	assert_false(bool(out[2]["pass"]), "an unexempted metric is untouched")


func test_a_passing_named_unit_is_reported_stale_without_dragging_in_its_neighbours() -> void:
	var verdicts: Array = [
		{"uid": 0, "metric": "path_crossing", "pass": true, "worst": 0.0, "threshold": 0.15},
		{"uid": 1, "metric": "path_crossing", "pass": true, "worst": 0.0, "threshold": 0.15},
	]
	var out: Array = DemoDefects.apply_exemptions(
			verdicts, {"path_crossing": {"uids": [0], "reason": "no longer needed"}})
	assert_true(bool(out[0]["stale_exempt"]),
			"a unit that outgrew its defect should be told to drop its claim")
	assert_false(out[1].has("stale_exempt"),
			"a unit the exemption never named is not part of that judgement")


func test_an_exemption_naming_an_absent_unit_forgives_nothing() -> void:
	var verdicts: Array = [
		{"uid": 0, "metric": "path_crossing", "pass": false, "worst": 0.4, "threshold": 0.15}]
	var out: Array = DemoDefects.apply_exemptions(
			verdicts, {"path_crossing": {"uids": [7], "reason": "typo'd uid"}})
	assert_false(bool(out[0]["pass"]), "a mistyped uid leaves the clip red, the safe direction")


## Whether a heading that goes through `pattern` again and again (B is a degree off A), one letter a tick,
## reads as fluttering when it is sampled `gaps` ticks apart, whichever letter the first sample meets.
func _flicker_seen(pattern: String, gaps: Array) -> bool:
	for start in range(pattern.length()):
		var ticks: Array = []
		var angles: Array = []
		var tick: int = 0
		while tick < 120:
			ticks.append(tick)
			angles.append(deg_to_rad(1.0) if pattern[(tick + start) % pattern.length()] == "B" else 0.0)
			tick += int(gaps[ticks.size() % gaps.size() - 1])
		if DemoDefects.longest_flutter_run(ticks, angles, deg_to_rad(DemoDefects.FLUTTER_MIN_SWING_DEG),
				DemoDefects.FLUTTER_MAX_GAP_TICKS) <= DemoDefects.FLUTTER_MAX_RUN:
			return false
	return true


func test_the_close_samples_see_a_heading_that_flickers_every_few_ticks() -> void:
	var dumper: String = FileAccess.get_file_as_string("res://website/tools/dump-demo-states.sh")
	var found: RegExMatch = RegEx.create_from_string("SPARTA_STATE_DENSE_STEP:-([0-9,]+)}").search(dumper)
	assert_not_null(found, "the dumper names its close gaps")
	if found == null:
		return
	var gaps: Array = Array(found.get_string(1).split(",")).map(func(gap: String) -> int: return int(gap))
	for pattern in ["AB", "AAB", "ABB", "AABB", "AAAB", "ABBB", "AAABB", "AABBB", "AAABBB"]:
		assert_true(_flicker_seen(pattern, gaps), "%s, sampled %s ticks apart" % [pattern, gaps])
	assert_false(_flicker_seen("AB", [2]), "one gap in step with the flicker sees none of it")


func test_with_exemptions_ignored_a_fault_they_cover_fails_and_says_so() -> void:
	var verdicts: Array = [
		{"uid": 0, "metric": "path_crossing", "pass": false, "worst": 0.4, "threshold": 0.15},
		{"uid": 1, "metric": "path_crossing", "pass": true, "worst": 0.0, "threshold": 0.15},
	]
	var declared := {"path_crossing": {"uids": [0], "reason": "counter-march"}}
	assert_eq(DemoDefects.excused(DemoDefects.apply_exemptions(verdicts, declared)), 1,
			"in force, the exemption excuses the one fault")
	var out: Array = DemoDefects.apply_exemptions(verdicts, declared, true)
	assert_false(bool(out[0]["pass"]), "ignored, the fault it covers fails")
	assert_eq(DemoDefects.excused(out), 0, "and nothing is excused")
	assert_true(DemoDefects.verdict_line(out[0]).begins_with("FAIL"), "it prints as a failure")
	assert_true(DemoDefects.verdict_line(out[0]).ends_with("exemption not applied: counter-march"),
			"and names the exemption left out")
	assert_false(out[1].has("exempt_ignored"), "a unit it does not name says nothing of it")


func test_a_stale_exemption_excuses_nothing() -> void:
	var verdicts: Array = [
		{"uid": 0, "metric": "blob", "pass": true, "worst": 9.0, "threshold": 4.5}]
	assert_eq(DemoDefects.excused(DemoDefects.apply_exemptions(
			verdicts, {"blob": {"uids": [0], "reason": "old"}})), 0, "the unit passes by itself")


func test_expect_ticks_collects_scalars_and_range_ends() -> void:
	var expects: Array = [
		{"tick": 60, "uid": 0, "field": "state", "value": "MOVING"},
		{"tick": [480, 620], "uid": 0, "field": "state", "value": "FIGHTING"},
		{"tick": 60, "uid": 1, "field": "engaged", "value": false},
	]
	assert_eq(DemoDefects.expect_ticks(expects), [60, 480, 620],
			"scalars verbatim, ranges by both ends, deduped and sorted")


func test_expect_ticks_skips_malformed_entries_instead_of_crashing_the_recorder() -> void:
	# A bare number where an entry object belongs -- the adjacent `state` field's own
	# shape, so an easy authoring slip -- must not abort the live recording; it just
	# contributes no ticks (the analyzer's validation is where it fails loudly).
	var expects: Array = [
		60,
		{"tick": [480]},
		{"tick": 120, "uid": 0, "field": "state", "value": "MOVING"},
	]
	assert_eq(DemoDefects.expect_ticks(expects), [120],
			"only the well-formed entry contributes a tick")


func test_check_expectations_passes_and_fails_on_field_values() -> void:
	var snaps: Array = [
		{"tick": 60, "units": [{"uid": 0, "state": "MOVING", "engaged": false}]},
		{"tick": 540, "units": [{"uid": 0, "state": "FIGHTING", "engaged": true}]},
	]
	var verdicts: Array = DemoDefects.check_expectations([
		{"tick": 60, "uid": 0, "field": "state", "value": "MOVING"},
		{"tick": 60, "uid": 0, "field": "state", "value": "FIGHTING"},
	], snaps)
	assert_true(bool(verdicts[0]["pass"]), "a matching field value passes")
	assert_false(bool(verdicts[1]["pass"]), "a mismatched field value fails")
	assert_eq(str(verdicts[1]["worst"]), "MOVING", "the failure reports the actual value")


func test_check_expectations_bound_claims_hold_each_component_to_its_side() -> void:
	var snaps: Array = [{"tick": 60, "units": [{"uid": 0, "position": [400.0, 900.0]}]}]
	var verdicts: Array = DemoDefects.check_expectations([
		{"tick": 60, "uid": 0, "field": "position", "max": [674.0, null]},
		{"tick": 60, "uid": 0, "field": "position", "min": [500.0, null]},
		{"tick": 60, "uid": 0, "field": "position", "min": [0.0, 800.0], "max": [null, 950.0]},
	], snaps)
	assert_true(bool(verdicts[0]["pass"]), "x at or below its max passes, y unbounded")
	assert_false(bool(verdicts[1]["pass"]), "x below its min fails")
	assert_true(bool(verdicts[2]["pass"]), "each component held to its own bounds")
	assert_eq(DemoDefects.expect_entry_error({"tick": 1, "uid": 0, "field": "x", "min": 1,
			"value": 2}), "a min/max entry takes no value or tol")
	assert_ne(DemoDefects.expect_entry_error({"tick": 1, "uid": 0, "field": "x", "max": "a"}), "",
			"a bound must be numeric")


func test_check_expectations_range_passes_on_any_snapshot_inside_it() -> void:
	var snaps: Array = [
		{"tick": 480, "units": [{"uid": 0, "state": "MOVING"}]},
		{"tick": 540, "units": [{"uid": 0, "state": "FIGHTING"}]},
	]
	var verdicts: Array = DemoDefects.check_expectations([
		{"tick": [480, 620], "uid": 0, "field": "state", "value": "FIGHTING"},
	], snaps)
	assert_true(bool(verdicts[0]["pass"]),
			"a drift-tolerant range claim passes when any snapshot in range matches")


func test_check_expectations_reports_a_passed_null_match_as_null_not_no_data() -> void:
	# A "this field is currently null" claim can legitimately pass -- the probe found the
	# unit and field, and its value MATCHES the expected null. The reported worst text
	# must not read as if nothing were found at all: that message is reserved for a
	# genuinely unprobed expectation, and reusing it for a passed null match makes a
	# real "field not found" failure harder to triage.
	var snaps: Array = [
		{"tick": 60, "units": [{"uid": 0, "current_order": null}]},
	]
	var verdicts: Array = DemoDefects.check_expectations([
		{"tick": 60, "uid": 0, "field": "current_order", "value": null},
	], snaps)
	assert_true(bool(verdicts[0]["pass"]), "a probed-and-matched null value passes")
	assert_ne(str(verdicts[0]["worst"]), "(no snapshot/unit/field in range)",
			"a passing null match must not read as an unprobed expectation")


## A FULL record for a unit at the origin facing down the screen (its lateral axis, the facing
## turned a quarter, is world +X), file pitch 10, with the men's bodies and slots given.
func _derived_record(pos: Array, slots: Array) -> Dictionary:
	return {"uid": 0, "position": [0.0, 0.0], "facing": [0.0, 1.0],
			"motion_ref": {"file_pitch": 10.0},
			"soldiers_full": {"pos": pos, "slots": slots}}


func test_derived_slot_fields_count_men_sent_across_and_how_far_sideways() -> void:
	# Men at x -15, -5, 5, 15. Slots swap the two outer men across the centre; the inner two
	# step onto the opposite inner slot, which is only half a pitch out, so they do not count.
	var u: Dictionary = _derived_record(
			[[-15.0, 0.0], [-5.0, 0.0], [5.0, 0.0], [15.0, 0.0]],
			[[15.0, 0.0], [5.0, 0.0], [-5.0, 0.0], [-15.0, 0.0]])
	assert_eq(DemoDefects.derived_field(u, "slots_across_centreline"), 2,
			"the two outer men are sent across, each more than half a pitch off it")
	assert_almost_eq(float(DemoDefects.derived_field(u, "slot_lateral_excess")), 30.0, 0.001,
			"the farthest is sent 30 wu sideways of his place")
	var kept: Dictionary = _derived_record(
			[[-15.0, 0.0], [-5.0, 0.0], [5.0, 0.0], [15.0, 0.0]],
			[[-15.0, 10.0], [-5.0, 10.0], [5.0, 10.0], [15.0, 10.0]])
	assert_eq(DemoDefects.derived_field(kept, "slots_across_centreline"), 0, "nobody crosses")
	assert_almost_eq(float(DemoDefects.derived_field(kept, "slot_lateral_excess")), 0.0, 0.001,
			"a step straight back moves nobody sideways")


func test_derived_slot_distance_sees_a_walk_in_depth() -> void:
	# Two men sent to the other end of their own file, 40 wu back: nobody moves sideways, so
	# the lateral fields read nothing, but the slot distance reads the whole walk.
	var u: Dictionary = _derived_record([[-5.0, 20.0], [5.0, -20.0]], [[-5.0, -20.0], [5.0, 20.0]])
	assert_almost_eq(float(DemoDefects.derived_field(u, "slot_lateral_excess")), 0.0, 0.001,
			"precondition: nobody is sent sideways")
	assert_almost_eq(float(DemoDefects.derived_field(u, "slot_distance_max")), 40.0, 0.001,
			"the farthest man is sent 40 wu, the depth of the file")
	var diagonal: Dictionary = _derived_record([[0.0, 0.0], [10.0, 0.0]], [[3.0, 4.0], [10.0, 0.0]])
	assert_almost_eq(float(DemoDefects.derived_field(diagonal, "slot_distance_max")), 5.0, 0.001,
			"measured as a straight line, in any direction")
	assert_null(DemoDefects.derived_field(_derived_record([], []), "slot_distance_max"),
			"no men to measure is uncheckable, not a pass")
	assert_null(DemoDefects.derived_field(
			_derived_record([[-15.0, 0.0], [15.0, 0.0]], [[15.0, 0.0]]), "slot_distance_max"),
			"bodies and slots out of step are uncheckable, not measured short")


func test_derived_pairs_within_body_radius_counts_men_walking_through_each_other() -> void:
	# Bodies of radius 4.5: men at 0 and 4 overlap by more than half a body, the man at 12 stands
	# clear of both, and the man at 16.5 stands exactly a radius from him, which does not count.
	var u: Dictionary = _derived_record([[0.0, 0.0], [4.0, 0.0], [12.0, 0.0], [16.5, 0.0]],
			[[0.0, 0.0], [0.0, 0.0], [0.0, 0.0], [0.0, 0.0]])
	assert_null(DemoDefects.derived_field(u, "pairs_within_body_radius"),
			"no body radius dumped is uncheckable")
	u["motion_ref"]["soldier_body_radius"] = 4.5
	assert_eq(DemoDefects.derived_field(u, "pairs_within_body_radius"), 1, "one pair overlaps")
	u["soldiers_full"]["pos"][3] = [16.4, 0.0]
	assert_eq(DemoDefects.derived_field(u, "pairs_within_body_radius"), 2,
			"just inside a radius, it counts")


func test_derived_front_rank_line_reads_the_front_ranks_bodies_along_the_facing() -> void:
	# Facing +y. Two ranks a pitch of 8 apart: the slots at y 20 are the front rank, and their
	# men stand at y 19 and 21.5; the second rank's man at y 30 is ahead of them all, but his slot
	# is a rank behind, so he is not of the front rank.
	var u: Dictionary = _derived_record([[0.0, 19.0], [10.0, 21.5], [0.0, 30.0]],
			[[0.0, 20.0], [10.0, 20.0], [0.0, 12.0]])
	assert_null(DemoDefects.derived_field(u, "front_rank_line"), "no rank pitch is uncheckable")
	u["motion_ref"]["rank_pitch"] = 8.0
	assert_eq(DemoDefects.derived_field(u, "front_rank_line"), [19.0, 21.5])
	u["facing"] = [0.0, -1.0]
	assert_eq(DemoDefects.derived_field(u, "front_rank_line"), [-30.0, -30.0],
			"faced the other way, the front rank is the slot at y 12, its man at y 30")
	var check: Array = DemoDefects.check_expectations([{"tick": 5, "uid": 0,
			"field": "front_rank_line", "value": [-30.0, -30.0], "tol": 0.5}],
			[{"tick": 5, "units": [u]}])
	assert_true(check[0]["pass"], "an expectation reads it, with a tol on each end")


func test_derived_men_facing_about_counts_the_men_turned_off_the_heading() -> void:
	# Facing +y (_derived_record). The first man faces the heading, the second faces straight away,
	# the third a little past a right angle off it; a man exactly square to it does not count.
	var u: Dictionary = _derived_record([[0.0, 0.0], [10.0, 0.0], [20.0, 0.0], [30.0, 0.0]],
			[[0.0, 0.0], [10.0, 0.0], [20.0, 0.0], [30.0, 0.0]])
	assert_null(DemoDefects.derived_field(u, "men_facing_about"), "no facings is uncheckable")
	u["soldiers_full"]["facing"] = [[0.0, 1.0], [0.0, -1.0], [1.0, -0.1], [1.0, 0.0]]
	assert_eq(DemoDefects.derived_field(u, "men_facing_about"), 2)
	u["facing"] = [0.0, -1.0]
	assert_eq(DemoDefects.derived_field(u, "men_facing_about"), 1, "against the other heading")


func test_derived_men_x_extent_reads_the_men_alone() -> void:
	var u: Dictionary = _derived_record([[-30.0, 5.0], [12.5, 0.0], [40.0, -8.0]], [])
	assert_eq(DemoDefects.derived_field(u, "men_x_extent"), [-30.0, 40.0],
			"the farthest west and the farthest east, with no slots to read")
	u["soldiers_full"]["pos"] = []
	assert_null(DemoDefects.derived_field(u, "men_x_extent"), "no men is uncheckable")


func test_derived_men_hp_total_sums_the_living_mens_hit_points() -> void:
	var u: Dictionary = _derived_record([[0.0, 0.0], [10.0, 0.0], [20.0, 0.0]], [])
	u["soldiers_full"]["hp"] = [110.0, 36.84, 5.5]
	assert_eq(DemoDefects.derived_field(u, "men_hp_total"), 152.3,
			"every living man's hit points, to 0.1: the unit has taken blows before any man falls")
	u["soldiers_full"]["hp"] = []
	assert_null(DemoDefects.derived_field(u, "men_hp_total"), "no hit points is uncheckable")


func test_derived_slot_excess_measures_an_outside_man_from_the_block_edge() -> void:
	# A narrowing: the man at x 40 stands outside the new block (half-width 10), so his walk in
	# to its near edge is not excess; the man at the centre stepping out to -10 is.
	var u: Dictionary = _derived_record([[40.0, 0.0], [0.0, 0.0]], [[10.0, 0.0], [-10.0, 0.0]])
	assert_almost_eq(float(DemoDefects.derived_field(u, "slot_lateral_excess")), 10.0, 0.001,
			"the outside man reaches the near edge (0 excess); the inside man steps 10 wu")


## _derived_record with the slot grid's footprint: along `axis` (world +X by default, the
## record's lateral axis), from `lo` to `hi` (from -half_width to half_width when `lo` is null).
func _grid_record(pos: Array, slots: Array, half_width: float, axis: Array = [1.0, 0.0],
		lo = null) -> Dictionary:
	var u: Dictionary = _derived_record(pos, slots)
	u["motion_ref"]["slot_grid"] = {"axis": axis,
			"lateral_min": -half_width if lo == null else lo, "lateral_max": half_width}
	return u


func test_derived_slots_beyond_flanks_counts_slots_outside_the_grid() -> void:
	# A grid reaching 15 wu either side (pitch 10, so half a pitch is 5: the bound is 20 wu).
	# The slots at -25 and 30 lie outside it and count; 19 lies 4 wu outside, within half a
	# pitch, and 5 lies inside, so neither does.
	var u: Dictionary = _grid_record(
			[[-15.0, 0.0], [-5.0, 0.0], [5.0, 0.0], [15.0, 0.0]],
			[[-25.0, 0.0], [19.0, 0.0], [5.0, 10.0], [30.0, 0.0]], 15.0)
	assert_eq(DemoDefects.derived_field(u, "slots_beyond_flanks"), 2,
			"two slots lie more than half a pitch outside the grid")
	var crossed: Dictionary = _grid_record(
			[[-15.0, 0.0], [15.0, 0.0]], [[15.0, 0.0], [-15.0, 0.0]], 15.0)
	assert_eq(DemoDefects.derived_field(crossed, "slots_beyond_flanks"), 0,
			"men sent across the block, not round it, are not counted")


func test_derived_slots_beyond_flanks_reads_the_grid_not_the_bodies() -> void:
	# The two walkers have reached their slots out at -40 and 40. Measured against the
	# outermost bodies they would no longer stand outside anyone; against the grid they do.
	var arrived: Dictionary = _grid_record(
			[[-40.0, 0.0], [-5.0, 0.0], [5.0, 0.0], [40.0, 0.0]],
			[[-40.0, 0.0], [-5.0, 0.0], [5.0, 0.0], [40.0, 0.0]], 15.0)
	assert_eq(DemoDefects.derived_field(arrived, "slots_beyond_flanks"), 2,
			"walkers who have caught up with their slots still count")
	# A straggler far out to the side widens the bodies' span, not the grid's.
	var straggler: Dictionary = _grid_record(
			[[-15.0, 0.0], [90.0, 0.0], [5.0, 0.0], [15.0, 0.0]],
			[[-15.0, 0.0], [30.0, 0.0], [5.0, 0.0], [15.0, 0.0]], 15.0)
	assert_eq(DemoDefects.derived_field(straggler, "slots_beyond_flanks"), 1,
			"a straggler's body does not hide a slot outside the grid")
	assert_null(DemoDefects.derived_field(
			_derived_record([[0.0, 0.0]], [[30.0, 0.0]]), "slots_beyond_flanks"),
			"a dump without the grid's footprint cannot supply the field")


func test_derived_slots_beyond_flanks_measures_along_the_grid_axis() -> void:
	# A grid folded a quarter-turn off the unit's facing: its files run along world +Y, out to
	# 45 wu either side, while the facing's lateral axis is world +X. Slots at y -40 and 40 are
	# inside the grid; along the facing's axis every slot reads 0. The slot at y 60 is outside.
	var folded: Dictionary = _grid_record(
			[[0.0, -40.0], [0.0, 40.0], [0.0, 60.0]],
			[[0.0, -40.0], [0.0, 40.0], [0.0, 60.0]], 45.0, [0.0, 1.0])
	assert_eq(DemoDefects.derived_field(folded, "slots_beyond_flanks"), 1,
			"only the slot past the grid's own edge counts")
	# A grid that is not centred on the unit (a file-major block short of men keeps its files
	# where they stand): it reaches from -63 to 45. A slot at -60 is inside it.
	var shifted: Dictionary = _grid_record(
			[[-60.0, 0.0], [40.0, 0.0]], [[-60.0, 0.0], [52.0, 0.0]], 45.0, [1.0, 0.0], -63.0)
	assert_eq(DemoDefects.derived_field(shifted, "slots_beyond_flanks"), 1,
			"each side is measured against its own edge")


## A compact-shaped record carrying only what grid_off_heading reads.
func _heading_record(facing: Array, front) -> Dictionary:
	var grid: Dictionary = {} if front == null else {"front": front}
	return {"uid": 0, "facing": facing, "motion_ref": {"slot_grid": grid}}


func test_derived_grid_off_heading_reads_the_fold_in_degrees() -> void:
	assert_eq(DemoDefects.derived_field(_heading_record([0.0, -1.0], [0.0, -1.0]), "grid_off_heading"),
			0.0, "a grid square to its heading")
	var folded: Dictionary = _heading_record([1.0, 0.0], [cos(deg_to_rad(-37.0)), sin(deg_to_rad(-37.0))])
	assert_almost_eq(float(DemoDefects.derived_field(folded, "grid_off_heading")), 37.0, 0.051,
			"a 37 degree fold reads 37 whichever way it turns")
	assert_almost_eq(float(DemoDefects.derived_field(_heading_record([0.0, 1.0], [0.0, -1.0]),
			"grid_off_heading")), 180.0, 0.051, "an about-faced grid reads a half-turn")
	assert_null(DemoDefects.derived_field(_heading_record([0.0, 1.0], null), "grid_off_heading"),
			"a record without the grid's front is uncheckable")
	assert_null(DemoDefects.derived_field({"uid": 0, "facing": [0.0, 1.0]}, "grid_off_heading"),
			"a compact record without motion_ref is uncheckable")


func test_derived_slot_fields_need_a_full_record() -> void:
	var compact := {"uid": 0, "position": [0.0, 0.0], "facing": [0.0, 1.0]}
	assert_null(DemoDefects.derived_field(compact, "slots_across_centreline"),
			"a compact record cannot supply the field")
	assert_null(DemoDefects.derived_field(_derived_record([], []), "state"),
			"only the named fields are derived")
	for field in ["slots_across_centreline", "slot_lateral_excess", "slots_beyond_flanks"]:
		assert_null(DemoDefects.derived_field(_derived_record([], []), field),
				"%s: no men to measure is uncheckable, not a pass" % field)
		assert_null(DemoDefects.derived_field(
				_derived_record([[-15.0, 0.0], [15.0, 0.0]], [[15.0, 0.0]]), field),
				"%s: bodies and slots out of step are uncheckable, not measured short" % field)
	var verdicts: Array = DemoDefects.check_expectations([
		{"tick": 60, "uid": 0, "field": "slots_across_centreline", "value": 0},
	], [{"tick": 60, "units": [compact]}])
	assert_false(bool(verdicts[0]["pass"]), "an uncheckable derived claim fails")
	verdicts = DemoDefects.check_expectations([
		{"tick": 60, "uid": 0, "field": "slots_across_centreline", "value": 0},
		{"tick": 60, "uid": 0, "field": "slot_lateral_excess", "value": 0, "tol": 10},
	], [{"tick": 60, "units": [_derived_record([[-15.0, 0.0], [15.0, 0.0]],
			[[-15.0, 5.0], [15.0, 5.0]])]}])
	assert_true(bool(verdicts[0]["pass"]), "a held derived claim passes")
	assert_true(bool(verdicts[1]["pass"]), "a derived claim within its tol passes")


func test_derived_relational_fields_read_the_men_through_their_relations() -> void:
	# Two men a file pitch apart in one rank, the left one dressing on the right one.
	var men := {"pos": [[0.0, 0.0], [9.0, 0.0]], "facing": [[0.0, -1.0], [0.0, -1.0]],
			"relations": {"leaders": [-1, -1], "offsets": [[0.0, 0.0], [0.0, 0.0]],
					"dress": [1, -1], "dress_offsets": [[9.0, 0.0], [0.0, 0.0]]}}
	var u := {"uid": 0, "soldiers_full": men}
	assert_almost_eq(float(DemoDefects.derived_field(u, "interval_error_max")), 0.0, 0.001,
			"a man a pitch from his dressing man keeps his interval")
	men["pos"][1] = [13.0, 0.0]
	assert_almost_eq(float(DemoDefects.derived_field(u, "interval_error_max")), 4.0, 0.001,
			"a dressing man 4 wu too far reads 4")
	assert_null(DemoDefects.derived_field(u, "men_out_of_order"),
			"one rank with no files has no man to judge mirrored, so it is uncheckable, not 0")
	assert_null(DemoDefects.derived_field({"uid": 0, "soldiers_full": {"pos": [[0.0, 0.0]]}},
			"interval_error_max"), "a dump without relations cannot supply it")
	var garbled: Dictionary = men.duplicate()
	garbled["pos"] = "men"
	garbled["facing"] = 0
	assert_null(DemoDefects.derived_field({"uid": 0, "soldiers_full": garbled},
			"interval_error_max"), "bodies that are not a list cannot supply it")
	garbled["pos"] = men["pos"]
	assert_almost_eq(float(DemoDefects.derived_field({"uid": 0, "soldiers_full": garbled},
			"interval_error_max")), 4.0, 0.001, "facings that are not a list leave the gaps readable")
	var verdicts: Array = DemoDefects.check_expectations([
		{"tick": 60, "uid": 0, "field": "interval_error_max", "value": 0, "tol": 5},
	], [{"tick": 60, "units": [u]}])
	assert_true(bool(verdicts[0]["pass"]), "an expect on a relational field is checked")


func test_malformed_expect_entries_are_named_errors_not_crashes() -> void:
	# A [480] range typo (missing upper bound) must surface as a shape error under the
	# tool's own contract -- never an out-of-bounds abort mid-evaluation.
	assert_ne(DemoDefects.expect_entry_error({"tick": [480], "uid": 0, "field": "state", "value": "X"}),
			"", "a one-element tick range is malformed")
	assert_ne(DemoDefects.expect_entry_error({"tick": [], "uid": 0, "field": "state", "value": "X"}),
			"", "an empty tick range is malformed")
	assert_ne(DemoDefects.expect_entry_error({"uid": 0, "field": "state", "value": "X"}),
			"", "a missing tick is malformed")
	assert_ne(DemoDefects.expect_entry_error({"tick": 60, "field": "state", "value": "X"}),
			"", "a missing uid is malformed")
	assert_eq(DemoDefects.expect_entry_error({"tick": [480, 620], "uid": 0, "field": "state", "value": "X"}),
			"", "a well-formed range entry validates clean")
	var snaps: Array = [{"tick": 60, "units": [{"uid": 0, "state": "MOVING"}]}]
	var verdicts: Array = DemoDefects.check_expectations([
		{"tick": [480], "uid": 0, "field": "state", "value": "X"},
		{"tick": 60, "uid": 0, "field": "state", "value": "MOVING"},
	], snaps)
	assert_false(bool(verdicts[0]["pass"]), "the malformed entry yields a failed verdict")
	assert_true(bool(verdicts[1]["pass"]), "and evaluation continues to the valid entries")


func test_check_expectations_fails_when_nothing_probeable_exists() -> void:
	var snaps: Array = [{"tick": 60, "units": [{"uid": 0, "state": "MOVING"}]}]
	var verdicts: Array = DemoDefects.check_expectations([
		{"tick": 300, "uid": 0, "field": "state", "value": "MOVING"},
		{"tick": 60, "uid": 7, "field": "state", "value": "MOVING"},
		{"tick": 60, "uid": 0, "field": "no_such_field", "value": 1},
	], snaps)
	for v in verdicts:
		assert_false(bool(v["pass"]),
				"an uncheckable expectation (%s) is an authoring failure, not a skip" % v["metric"])


# --- the dump provides what the analyzer consumes -----------------------------------

func test_full_dump_carries_slots_and_motion_ref_matching_the_unit() -> void:
	var u: Unit = Unit.new()
	u.max_soldiers = 40
	add_child_autofree(u)
	u.position = Vector2(200, 200)
	u.facing = Vector2.DOWN
	u.seed_sim_soldiers()
	var rec: Dictionary = DemoState.unit_record(u, {}, 1.0, true)
	assert_true(rec.has("soldiers_full"), "FULL record carries the per-soldier arrays")
	assert_true(rec["soldiers_full"].has("slots"), "and the canonical slot grid")
	assert_true(rec.has("motion_ref"), "and the per-unit motion constants")
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	assert_eq((rec["soldiers_full"]["slots"] as Array).size(), slots.size(),
			"one dumped slot per soldier")
	var first: Array = rec["soldiers_full"]["slots"][0]
	assert_almost_eq(float(first[0]), slots[0].x, 0.01, "slot x matches the sim's own slot math")
	assert_almost_eq(float(first[1]), slots[0].y, 0.01, "slot y matches the sim's own slot math")
	assert_almost_eq(float(rec["motion_ref"]["formation_spacing"]),
			Unit.FORMATION_SPACING * u.spacing_scale, 0.001,
			"spacing is the unit's own, not a hardcoded copy")
	assert_almost_eq(float(rec["motion_ref"]["pivot_radius"]), u._pivot_radius(), 0.01,
			"pivot radius is the unit's own")
	assert_almost_eq(float(rec["motion_ref"]["soldier_body_radius"]), u.soldier_body_radius(),
			0.001, "the body radius is the unit's own, so contact floors track the type")


# --- HUD readout consistency checks -----------------------------------------

func test_hud_consistency_passes_when_hud_matches_sim() -> void:
	var snaps: Array = [
		{
			"tick": 10,
			"units": [{"uid": 1, "formation": "NORMAL", "file_pitch": 9.0, "rank_pitch": 9.0}],
			"hud": {
				"shown_unit_uid": 1,
				"formation_text": "0.45 m",
				"ctrl_bar_visible": true,
			},
		},
		{
			"tick": 20,
			"units": [{"uid": 1, "formation": "SQUARE", "file_pitch": 9.0, "rank_pitch": 9.0}],
			"hud": {
				"shown_unit_uid": 1,
				"formation_text": "0.45 m Square",
				"ctrl_bar_visible": true,
			},
		},
	]
	var verdicts: Array = DemoDefects.check_hud_consistency(snaps)
	assert_eq(verdicts.size(), 2)
	assert_true(bool(verdicts[0]["pass"]), "formation consistency passes")
	assert_true(bool(verdicts[1]["pass"]), "selection consistency passes")


func test_hud_consistency_forgives_single_sample_clock_skew() -> void:
	# 1-sample transient mismatch (e.g. order landing tick before _process updates HUD text)
	var snaps: Array = [
		{
			"tick": 10,
			"units": [{"uid": 1, "formation": "NORMAL", "file_pitch": 9.0, "rank_pitch": 9.0}],
			"hud": {
				"shown_unit_uid": 1,
				"formation_text": "0.45 m",
				"ctrl_bar_visible": true,
			},
		},
		{
			"tick": 20,
			"units": [{"uid": 1, "formation": "TIGHT", "file_pitch": 9.0, "rank_pitch": 9.0}],
			"hud": {
				"shown_unit_uid": 1,
				"formation_text": "0.45 m", # transient 1-sample skew
				"ctrl_bar_visible": true,
			},
		},
		{
			"tick": 30,
			"units": [{"uid": 1, "formation": "TIGHT", "file_pitch": 9.0, "rank_pitch": 9.0}],
			"hud": {
				"shown_unit_uid": 1,
				"formation_text": "0.45 m locked", # resynced on next sample
				"ctrl_bar_visible": true,
			},
		},
	]
	var verdicts: Array = DemoDefects.check_hud_consistency(snaps)
	assert_true(bool(verdicts[0]["pass"]), "single-sample transition skew is forgiven")


func test_hud_consistency_detects_sustained_formation_mismatch() -> void:
	var snaps: Array = [
		{
			"tick": 10,
			"units": [{"uid": 1, "formation": "TIGHT", "file_pitch": 9.0, "rank_pitch": 9.0}],
			"hud": {
				"shown_unit_uid": 1,
				"formation_text": "0.45 m",
				"ctrl_bar_visible": true,
			},
		},
		{
			"tick": 20,
			"units": [{"uid": 1, "formation": "TIGHT", "file_pitch": 9.0, "rank_pitch": 9.0}],
			"hud": {
				"shown_unit_uid": 1,
				"formation_text": "0.45 m",
				"ctrl_bar_visible": true,
			},
		},
	]
	var verdicts: Array = DemoDefects.check_hud_consistency(snaps)
	assert_eq(verdicts.size(), 2)
	var form_verdict: Dictionary = verdicts[0]
	assert_eq(form_verdict["metric"], "hud_formation_consistency")
	assert_false(bool(form_verdict["pass"]), "sustained formation mismatch fails")
	assert_string_contains(str(form_verdict["worst"]), "sim TIGHT vs hud '0.45 m'")


func test_hud_consistency_detects_selection_mismatch_missing_unit() -> void:
	var snaps: Array = [
		{
			"tick": 10,
			"units": [{"uid": 2, "formation": "NORMAL"}],
			"hud": {
				"shown_unit_uid": 99,
				"formation_text": "0.45 m",
				"ctrl_bar_visible": true,
			},
		},
	]
	var verdicts: Array = DemoDefects.check_hud_consistency(snaps)
	assert_eq(verdicts.size(), 2)
	var sel_verdict: Dictionary = verdicts[1]
	assert_eq(sel_verdict["metric"], "hud_selection_consistency")
	assert_false(bool(sel_verdict["pass"]), "missing shown unit fails selection check")


func test_hud_consistency_detects_ctrl_bar_visible_with_no_unit() -> void:
	var snaps: Array = [
		{
			"tick": 10,
			"units": [{"uid": 1, "formation": "NORMAL"}],
			"hud": {
				"shown_unit_uid": null,
				"formation_text": "",
				"ctrl_bar_visible": true,
			},
		},
	]
	var verdicts: Array = DemoDefects.check_hud_consistency(snaps)
	assert_eq(verdicts.size(), 2)
	var sel_verdict: Dictionary = verdicts[1]
	assert_eq(sel_verdict["metric"], "hud_selection_consistency")
	assert_false(bool(sel_verdict["pass"]), "ctrl_bar visible without unit fails selection check")


func test_analyze_compact_dump_with_hud_returns_empty_verdicts() -> void:
	# A compact dump (lacking soldiers_full and motion_ref) must return empty verdicts
	# so analyze_transcript.gd's "no analyzable units" error is preserved.
	var compact_snaps: Array = [
		{
			"tick": 10,
			"units": [{"uid": 1, "formation": "NORMAL"}],
			"hud": {
				"shown_unit_uid": 1,
				"formation_text": "0.45 m",
				"ctrl_bar_visible": true,
			},
		},
	]
	var res: Dictionary = DemoDefects.analyze(compact_snaps)
	assert_true(res["verdicts"].is_empty(), "compact dump produces no verdicts from analyze")


func test_hud_formation_name_rebuilds_cavalry_anisotropic_label() -> void:
	assert_eq(DemoDefects.hud_formation_name("NORMAL", 20.0, 60.0), "1 x 3 m",
			"cavalry dump rebuilds file x rank, not the infantry 0.45 m default")
	assert_eq(DemoDefects.hud_formation_name("LOOSE", 80.0, 240.0), "4 x 12 m")
	assert_eq(DemoDefects.hud_formation_name("TIGHT", 9.0, 9.0), "0.45 m locked")
	assert_eq(DemoDefects.hud_formation_name("SQUARE", 20.0, 60.0), "1 m Square",
			"Square rebuild is isotropic at file pitch, matching the square grid")
	assert_eq(DemoDefects.hud_formation_name("SQUARE", 9.0, 9.0), "0.45 m Square")
	assert_eq(DemoDefects.hud_formation_name("UNKNOWN", 9.0, 9.0), "",
			"unknown mode skips rather than guessing")
	assert_eq(DemoDefects.hud_formation_name("NORMAL"), "",
			"omitted pitch skips rather than loading Unit.FORMATION_SPACING")


func test_strip_historical_name_drops_a_factions_own_formation_name() -> void:
	assert_eq(DemoDefects.strip_historical_name("0.45 m locked (synaspismos)"), "0.45 m locked")
	assert_eq(DemoDefects.strip_historical_name("1 x 3 m (agmen quadratum)"), "1 x 3 m")


func test_strip_historical_name_leaves_a_plain_caption_alone() -> void:
	# Every caption the rebuild produces is digits, "x", and a unit -- no parentheses -- so
	# stripping must be a no-op on all of them.
	for caption in ["0.45 m", "0.45 m locked", "1 x 3 m", "0.45 m Square", "4 x 12 m Testudo", ""]:
		assert_eq(DemoDefects.strip_historical_name(caption), caption)


func test_hud_consistency_ignores_a_factions_historical_name() -> void:
	# A faction battle appends its own name to the HUD's formation caption; the sim dump and
	# the pitch rebuild stay plain, so the check has to compare the interval/stance part.
	var snaps: Array = [
		{
			"tick": 10,
			"units": [{"uid": 1, "formation": "NORMAL", "file_pitch": 9.0, "rank_pitch": 9.0}],
			"hud": {
				"shown_unit_uid": 1,
				"formation_text": "0.45 m (pyknosis)",
				"ctrl_bar_visible": true,
			},
		},
		{
			"tick": 20,
			"units": [{"uid": 1, "formation": "TIGHT", "file_pitch": 9.0, "rank_pitch": 9.0}],
			"hud": {
				"shown_unit_uid": 1,
				"formation_text": "0.45 m locked (synaspismos)",
				"ctrl_bar_visible": true,
			},
		},
	]
	var verdicts: Array = DemoDefects.check_hud_consistency(snaps)
	assert_true(bool(verdicts[0]["pass"]), "formation consistency passes with historical names")


func test_hud_consistency_still_catches_a_real_mismatch_under_a_historical_name() -> void:
	# The strip must not become a blanket pass: a caption whose INTERVAL disagrees with the
	# sim is still a mismatch, historical name or not.
	var snaps: Array = []
	for tick in [10, 20, 30, 40]:
		snaps.append({
			"tick": tick,
			"units": [{"uid": 1, "formation": "TIGHT", "file_pitch": 9.0, "rank_pitch": 9.0}],
			"hud": {
				"shown_unit_uid": 1,
				"formation_text": "0.45 m (pyknosis)",   # NORMAL's caption while sim says TIGHT
				"ctrl_bar_visible": true,
			},
		})
	var verdicts: Array = DemoDefects.check_hud_consistency(snaps)
	assert_false(bool(verdicts[0]["pass"]), "a sustained interval/stance mismatch still fails")


func test_hud_consistency_passes_dumped_formation_label() -> void:
	var snaps: Array = [
		{
			"tick": 10,
			"units": [{"uid": 1, "formation": "NORMAL", "formation_label": "1 x 3 m"}],
			"hud": {
				"shown_unit_uid": 1,
				"formation_text": "1 x 3 m",
				"ctrl_bar_visible": true,
			},
		},
		{
			"tick": 20,
			"units": [{"uid": 1, "formation": "NORMAL", "formation_label": "1 x 3 m"}],
			"hud": {
				"shown_unit_uid": 1,
				"formation_text": "1 x 3 m",
				"ctrl_bar_visible": true,
			},
		},
	]
	var verdicts: Array = DemoDefects.check_hud_consistency(snaps)
	assert_true(bool(verdicts[0]["pass"]), "dumped formation_label matches HUD without rebuild")


func test_hud_consistency_passes_cavalry_anisotropic_label() -> void:
	var snaps: Array = [
		{
			"tick": 10,
			"units": [{"uid": 1, "formation": "NORMAL", "file_pitch": 20.0, "rank_pitch": 60.0}],
			"hud": {
				"shown_unit_uid": 1,
				"formation_text": "1 x 3 m",
				"ctrl_bar_visible": true,
			},
		},
		{
			"tick": 20,
			"units": [{"uid": 1, "formation": "NORMAL", "file_pitch": 20.0, "rank_pitch": 60.0}],
			"hud": {
				"shown_unit_uid": 1,
				"formation_text": "1 x 3 m",
				"ctrl_bar_visible": true,
			},
		},
	]
	var verdicts: Array = DemoDefects.check_hud_consistency(snaps)
	assert_true(bool(verdicts[0]["pass"]), "cavalry HUD label matches dumped pitches")


func test_hud_consistency_detects_dump_vs_rebuild_mismatch() -> void:
	# Dumped caption disagrees with the pitch rebuild: suffix-map drift, not HUD skew.
	var snaps: Array = [
		{
			"tick": 10,
			"units": [{
				"uid": 1,
				"formation": "NORMAL",
				"file_pitch": 20.0,
				"rank_pitch": 60.0,
				"formation_label": "0.45 m",
			}],
			"hud": {
				"shown_unit_uid": 1,
				"formation_text": "0.45 m",
				"ctrl_bar_visible": true,
			},
		},
		{
			"tick": 20,
			"units": [{
				"uid": 1,
				"formation": "NORMAL",
				"file_pitch": 20.0,
				"rank_pitch": 60.0,
				"formation_label": "0.45 m",
			}],
			"hud": {
				"shown_unit_uid": 1,
				"formation_text": "0.45 m",
				"ctrl_bar_visible": true,
			},
		},
	]
	var verdicts: Array = DemoDefects.check_hud_consistency(snaps)
	assert_false(bool(verdicts[0]["pass"]), "dump caption vs pitch rebuild must fail")
	assert_string_contains(str(verdicts[0]["worst"]), "pitch rebuild")


func test_hud_suffix_map_covers_every_dumped_formation_name() -> void:
	# Fail-closed coverage: a mode DemoState can dump must have a suffix entry,
	# or rebuild silently skips. Compare against DemoState.FORMATION_NAMES so
	# this file never imports Unit.
	var dumped: Array = DemoState.FORMATION_NAMES.values()
	assert_eq(DemoDefects._FORMATION_LABEL_SUFFIX.size(), dumped.size(),
			"suffix map and dump name table stay the same size")
	for formation_name in dumped:
		assert_true(DemoDefects._FORMATION_LABEL_SUFFIX.has(String(formation_name)),
				"suffix map covers dumped formation '%s'" % String(formation_name))


func test_hud_consistency_fails_unknown_formation_closed() -> void:
	var snaps: Array = [
		{
			"tick": 10,
			"units": [{"uid": 1, "formation": "WEDGE", "file_pitch": 9.0, "rank_pitch": 9.0}],
			"hud": {
				"shown_unit_uid": 1,
				"formation_text": "0.45 m",
				"ctrl_bar_visible": true,
			},
		},
		{
			"tick": 20,
			"units": [{"uid": 1, "formation": "WEDGE", "file_pitch": 9.0, "rank_pitch": 9.0}],
			"hud": {
				"shown_unit_uid": 1,
				"formation_text": "0.45 m",
				"ctrl_bar_visible": true,
			},
		},
	]
	var verdicts: Array = DemoDefects.check_hud_consistency(snaps)
	assert_false(bool(verdicts[0]["pass"]), "unknown formation fails closed")
	assert_string_contains(str(verdicts[0]["worst"]), "unknown formation")


func test_hud_consistency_detects_sustained_blank_caption() -> void:
	var snaps: Array = [
		{
			"tick": 10,
			"units": [{"uid": 1, "formation": "NORMAL", "file_pitch": 18.0, "rank_pitch": 18.0}],
			"hud": {
				"shown_unit_uid": 1,
				"formation_text": "",
				"ctrl_bar_visible": true,
			},
		},
		{
			"tick": 20,
			"units": [{"uid": 1, "formation": "NORMAL", "file_pitch": 18.0, "rank_pitch": 18.0}],
			"hud": {
				"shown_unit_uid": 1,
				"formation_text": "",
				"ctrl_bar_visible": true,
			},
		},
	]
	var verdicts: Array = DemoDefects.check_hud_consistency(snaps)
	assert_false(bool(verdicts[0]["pass"]), "blank HUD with a known expected label fails")
	assert_string_contains(str(verdicts[0]["worst"]), "blank hud")


func test_check_expectations_tol_matches_a_position_within_tolerance() -> void:
	# A late-tick position can drift by a fraction of a world unit across platforms, so a
	# position claim carries a per-component tolerance instead of demanding an exact match.
	var snaps: Array = [{"tick": 350, "units": [{"uid": 1, "position": [860.0, 1616.49]}]}]
	var verdicts: Array = DemoDefects.check_expectations([
		{"tick": 350, "uid": 1, "field": "position", "value": [860.0, 1616.0], "tol": 5.0},
		{"tick": 350, "uid": 1, "field": "position", "value": [860.0, 1600.0], "tol": 5.0},
		{"tick": 350, "uid": 1, "field": "position", "value": [860.0, 1616.0]},
	], snaps)
	assert_true(bool(verdicts[0]["pass"]), "within tolerance on every component passes")
	assert_false(bool(verdicts[1]["pass"]), "a component outside the tolerance fails")
	assert_false(bool(verdicts[2]["pass"]), "with no tol the match stays exact")
	assert_ne(DemoDefects.expect_entry_error(
			{"tick": 1, "uid": 0, "field": "position", "value": [0, 0], "tol": -1.0}), "",
			"a negative tol is malformed")
	assert_ne(DemoDefects.expect_entry_error(
			{"tick": 1, "uid": 0, "field": "state", "value": "IDLE", "tol": 1.0}), "",
			"a tol on a non-numeric value is malformed")


func test_check_expectations_tol_is_inclusive_for_numbers_and_pairs() -> void:
	# A value exactly `tol` away matches, for a scalar and for each component of a pair.
	var snaps: Array = [{"tick": 10, "units": [{"uid": 0, "morale": 12.5, "position": [10.0, 22.5]}]}]
	var verdicts: Array = DemoDefects.check_expectations([
		{"tick": 10, "uid": 0, "field": "morale", "value": 10.0, "tol": 2.5},
		{"tick": 10, "uid": 0, "field": "position", "value": [12.5, 20.0], "tol": 2.5},
		{"tick": 10, "uid": 0, "field": "morale", "value": 10.0, "tol": 2.4},
	], snaps)
	assert_true(bool(verdicts[0]["pass"]), "a number exactly tol away matches")
	assert_true(bool(verdicts[1]["pass"]), "a pair exactly tol away on each component matches")
	assert_false(bool(verdicts[2]["pass"]), "just outside tol does not")


func test_check_expectations_absent_passes_once_the_unit_is_gone() -> void:
	# "This unit has left play by then" (annihilated or escaped): passes when some snapshot
	# in range carries no record for it, fails while every one still lists it.
	var snaps: Array = [
		{"tick": 600, "units": [{"uid": 0, "state": "ROUTING"}, {"uid": 3, "state": "FIGHTING"}]},
		{"tick": 620, "units": [{"uid": 3, "state": "IDLE"}]},
	]
	var verdicts: Array = DemoDefects.check_expectations([
		{"tick": [600, 640], "uid": 0, "absent": true},
		{"tick": 600, "uid": 0, "absent": true},
		{"tick": 900, "uid": 0, "absent": true},
	], snaps)
	assert_true(bool(verdicts[0]["pass"]), "gone by a snapshot inside the range passes")
	assert_false(bool(verdicts[1]["pass"]), "still listed at every snapshot in range fails")
	assert_false(bool(verdicts[2]["pass"]), "no snapshot in range at all is uncheckable, so it fails")
	assert_eq(DemoDefects.expect_entry_error({"tick": 600, "uid": 0, "absent": true}), "",
			"an absence claim needs no field or value")
	assert_ne(DemoDefects.expect_entry_error({"tick": 600, "uid": 0, "absent": false}), "",
			"absent false is malformed")
	assert_ne(DemoDefects.expect_entry_error(
			{"tick": 600, "uid": 0, "absent": true, "field": "state", "value": "IDLE"}), "",
			"an absent entry naming a field/value is malformed")


func test_check_expectations_absent_does_not_pass_vacuously() -> void:
	# Absence means the unit was in play and has left it: a uid that was never there, or a
	# snapshot with no readable units list, must not read as "gone".
	var snaps: Array = [
		{"tick": 600, "units": [{"uid": 3, "state": "FIGHTING"}]},
		{"tick": 620, "units": [{"uid": 3, "state": "IDLE"}]},
	]
	var never: Array = DemoDefects.check_expectations([
		{"tick": [600, 640], "uid": 0, "absent": true},
	], snaps)
	assert_false(bool(never[0]["pass"]), "a uid never present has nothing to have left")
	# Gone by tick 640 -- but the tick-620 snapshot in the same range has no units list, so
	# the range cannot be read, and the claim fails rather than resting on the readable part.
	var broken: Array = [
		{"tick": 600, "units": [{"uid": 0, "state": "ROUTING"}]},
		{"tick": 620},
		{"tick": 640, "units": [{"uid": 3, "state": "IDLE"}]},
	]
	var no_units: Array = DemoDefects.check_expectations([
		{"tick": [600, 640], "uid": 0, "absent": true},
	], broken)
	assert_false(bool(no_units[0]["pass"]), "a snapshot without a units list is unreadable, not empty")
	# An unreadable snapshot later in the range fails the claim too, even after the unit is
	# already seen gone: the whole range is read, not just up to the first absence.
	var broken_after: Array = [
		{"tick": 600, "units": [{"uid": 0, "state": "ROUTING"}]},
		{"tick": 620, "units": [{"uid": 3, "state": "IDLE"}]},
		{"tick": 640},
	]
	var late: Array = DemoDefects.check_expectations([
		{"tick": [600, 640], "uid": 0, "absent": true},
	], broken_after)
	assert_false(bool(late[0]["pass"]), "an unreadable snapshot after the absence still fails it")


func test_verdict_line_marks_a_warning_and_names_the_men_left_out() -> void:
	var warned: Dictionary = {"uid": 3, "metric": "drill_stalled", "worst": 3, "threshold": 1.0,
			"pass": true, "warn": true}
	assert_true(DemoDefects.verdict_line(warned).begins_with("WARN uid3 "),
			"a passing verdict carrying a warning prints WARN, not PASS")
	var passed: Dictionary = warned.duplicate()
	passed["warn"] = false
	assert_true(DemoDefects.verdict_line(passed).begins_with("PASS uid3 "), "no warning prints PASS")
	var failed: Dictionary = warned.duplicate()
	failed["pass"] = false
	assert_true(DemoDefects.verdict_line(failed).begins_with("FAIL uid3 "), "a failure stays FAIL")
	var walking: Dictionary = {"uid": 1, "metric": "misslotted", "worst": 0.0, "threshold": 0.2,
			"pass": true, "walking_max": 24, "walking_last": 5}
	assert_string_contains(DemoDefects.verdict_line(walking), " walking_max=24 walking_last=5",
			"the men left out are named")
	walking["walking_max"] = 0
	assert_false(DemoDefects.verdict_line(walking).contains("walking_max"),
			"no men left out, no note")
