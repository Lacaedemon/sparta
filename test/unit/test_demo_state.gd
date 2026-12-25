extends GutTest
## Pure serialization for the scripted-input demo state-dump path (tools/demo/DemoState.gd).
## The enum-name mapping and the per-soldier summary are functions of their arguments only —
## no recorder/battle instance — so they're directly unit-testable like DemoFrames. The live
## dump (walking the units, writing JSON) reads a running battle and is verified by dumping a
## demo, not headlessly here.


# --- enum name mapping -----------------------------------------------------

func test_state_name_maps_each_enum_member() -> void:
	assert_eq(DemoState.state_name(0), "IDLE")
	assert_eq(DemoState.state_name(1), "MOVING")
	assert_eq(DemoState.state_name(2), "FIGHTING")
	assert_eq(DemoState.state_name(3), "ROUTING")
	assert_eq(DemoState.state_name(4), "DEAD")


func test_state_name_unknown_int_is_visible_token() -> void:
	assert_eq(DemoState.state_name(9), "STATE(9)",
		"an out-of-range state surfaces as a greppable token, not a dropped field")


func test_maneuver_name_pins_the_appended_members_to_their_enum_values() -> void:
	assert_eq(DemoState.maneuver_name(Unit.Maneuver.COUNTERMARCH), "COUNTERMARCH")
	assert_eq(DemoState.maneuver_name(Unit.Maneuver.REINFORCING), "REINFORCING",
		"the demo's maneuver expectation reads this token, so enum drift must fail here")


func test_formation_name_maps_each_member() -> void:
	assert_eq(DemoState.formation_name(0), "NORMAL")
	assert_eq(DemoState.formation_name(1), "TIGHT")
	assert_eq(DemoState.formation_name(2), "LOOSE")
	assert_eq(DemoState.formation_name(3), "SQUARE")
	assert_eq(DemoState.formation_name(4), "SHIELD_WALL")
	assert_eq(DemoState.formation_name(5), "TESTUDO")
	assert_eq(DemoState.formation_name(6), "SCHILTRON")


func test_formation_name_unknown_int_is_visible_token() -> void:
	# 9999, not a small int: a value the mode enum could plausibly grow into
	# would make this test fail the day that mode is legitimately added.
	assert_eq(DemoState.formation_name(9999), "FORMATION(9999)")


## test_formation_name_maps_each_member above pins today's members by hand, and it
## stays deliberately: scenario JSON (demos/inputs/*.json) stores the raw int, so
## the VALUE assignments are an external interface that test protects against
## renumbering. What it cannot catch is an eighth stance added to Unit.gd and left
## out of FORMATION_NAMES -- the new mode would serialize as the FORMATION(7)
## fallback in every transcript, silently, and a by-hand list is exactly what
## already left two skills and this table's own docstring a mode behind. So this
## test derives the mode set from Unit.gd's int-valued FORMATION_* consts instead
## of restating it. The int filter selects the modes exactly today (the other
## FORMATION_* consts -- SPACING, ASPECT, the two CONTAINMENT_SCALEs -- are
## floats). A future non-mode int const named FORMATION_* (a FORMATION_COUNT, say)
## would fail this test loudly the moment it lands; that is the intended
## direction -- rename it or teach the filter, in the open rather than silently.
func test_formation_names_cover_every_unit_formation_const() -> void:
	# Loaded into a Script-typed local rather than used via the preloaded const:
	# GDScript resolves `preload`ed script with a class_name as the TYPE Unit, and
	# refuses a non-static call on a type ("Make an instance instead").
	var unit_script: Script = load("res://scripts/Unit.gd")
	var consts: Dictionary = unit_script.get_script_constant_map()
	var modes: Array = []
	for key in consts:
		var const_name := String(key)
		if const_name.begins_with("FORMATION_") and typeof(consts[key]) == TYPE_INT:
			modes.append(const_name)
	# Negative control: an empty or shrunken derivation would pass the loop below
	# vacuously. Seven modes exist today; a genuine future removal updates this
	# floor alongside the by-hand test above.
	assert_gt(modes.size(), 6,
		"derived %d FORMATION_* int consts from Unit.gd, expected all 7 modes -- the filter or a refactor broke the derivation, not the table" % modes.size())
	for const_name in modes:
		var mode_value: int = consts[const_name]
		var mode_name: String = DemoState.formation_name(mode_value)
		# Equality against the const's own suffix, not merely "not the fallback":
		# a copy-pasted wrong name (6: "TESTUDO") or an empty string would sail
		# past a fallback-only check while corrupting every transcript.
		assert_eq(mode_name, String(const_name).trim_prefix("FORMATION_"),
			"Unit.%s = %d must serialize as its own name; %d modes examined"
				% [const_name, mode_value, modes.size()])


func test_order_mode_name_uses_supplied_table() -> void:
	var names := {0: "Normal", 1: "Hold"}
	assert_eq(DemoState.order_mode_name(names, 1), "Hold")


func test_order_mode_name_unknown_int_is_visible_token() -> void:
	assert_eq(DemoState.order_mode_name({0: "Normal"}, 5), "MODE(5)")


# --- combat groups / record ordering ----------------------------------------

func test_combat_groups_union_units_and_routers() -> void:
	assert_eq(DemoState.COMBAT_GROUPS, ["units", "routers"],
		"the snapshot walks the same union Battle._team_in_play scans; dropping 'routers' "
		+ "makes a ROUTING unit vanish from the transcript mid-rout")


func test_sort_records_by_uid_orders_and_returns_the_array() -> void:
	var records: Array = [{"uid": 3}, {"uid": 0}, {"uid": 2}]
	var out: Array = DemoState.sort_records_by_uid(records)
	assert_eq(out[0]["uid"], 0)
	assert_eq(out[1]["uid"], 2)
	assert_eq(out[2]["uid"], 3)
	assert_same(out, records, "sorts in place and returns the same array")


# --- rounding / vector formatting ------------------------------------------

func test_round_to_default_two_places() -> void:
	assert_almost_eq(DemoState.round_to(1.23456), 1.23, 0.0001)


func test_round_to_one_place() -> void:
	assert_almost_eq(DemoState.round_to(25.34, 1), 25.3, 0.0001)


func test_vec2_pair_rounds_both_components() -> void:
	var pair: Array = DemoState.vec2_pair(Vector2(1.23456, -7.891))
	assert_eq(pair.size(), 2)
	assert_almost_eq(pair[0], 1.23, 0.0001)
	assert_almost_eq(pair[1], -7.89, 0.0001)


# --- per-soldier summary ---------------------------------------------------

func test_soldier_summary_empty_is_zeroed() -> void:
	var s: Dictionary = DemoState.soldier_summary(PackedVector2Array(), PackedFloat32Array())
	assert_eq(s["count"], 0)
	assert_eq(s["centroid"], [0.0, 0.0])
	assert_eq(s["bbox"], [0.0, 0.0])
	assert_eq(s["prone_count"], 0, "a routed/empty unit still serializes without error")
	assert_eq(s["broken_count"], 0)


func test_soldier_summary_centroid_and_bbox() -> void:
	# A 10x4 box: corners at (0,0),(10,0),(0,4),(10,4). Centroid (5,2); bbox 10 wide, 4 tall.
	var pos := PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(0, 4), Vector2(10, 4)])
	var s: Dictionary = DemoState.soldier_summary(pos, PackedFloat32Array())
	assert_eq(s["count"], 4)
	assert_almost_eq(s["centroid"][0], 5.0, 0.0001)
	assert_almost_eq(s["centroid"][1], 2.0, 0.0001)
	assert_almost_eq(s["bbox"][0], 10.0, 0.0001)
	assert_almost_eq(s["bbox"][1], 4.0, 0.0001)


func test_soldiers_in_block_terrain_counts_only_men_inside_a_block_rect() -> void:
	var field := PathField.new(Rect2(0, 0, 400, 400))
	field.block_rect(Rect2(100, 100, 50, 50))
	var pos := PackedVector2Array([Vector2(120, 120), Vector2(99, 120), Vector2(149, 149), Vector2(10, 10)])
	assert_eq(DemoState.soldiers_in_block_terrain(pos, field), 2, "counts the two men inside the rect")
	assert_eq(DemoState.soldiers_in_block_terrain(pos, null), 0, "no active field reads as none inside")


func test_soldiers_at_block_terrain_edge_counts_men_on_the_margin_but_not_inside() -> void:
	var field := PathField.new(Rect2(0, 0, 400, 400))
	field.block_rect(Rect2(100, 100, 50, 50))
	var radius := 10.0
	var pos := PackedVector2Array([
		Vector2(90, 120),     # on the west margin (a radius from the drawn edge): counts
		Vector2(125, 160.5),  # within radius + band of the south edge: counts
		Vector2(125, 162.0),  # past radius + band: does not count
		Vector2(120, 120),    # inside the drawn rect: soldiers_in_block_terrain's, not this
		Vector2(10, 10),      # far away
	])
	assert_eq(DemoState.soldiers_at_block_terrain_edge(pos, field, radius), 2,
			"counts the two men on the margin and none inside or beyond it")
	assert_eq(DemoState.soldiers_at_block_terrain_edge(pos, null, radius), 0,
			"no active field reads as none at the edge")


func test_compression_max_is_the_most_any_man_is_pressed_with() -> void:
	assert_eq(DemoState.compression_max(PackedFloat32Array([0.0, 30.0, 12.5])), 30.0)
	assert_eq(DemoState.compression_max(PackedFloat32Array()), 0.0, "no men reads as none pressed")


func test_soldier_summary_counts_prone() -> void:
	var pos := PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(2, 0)])
	# prone > 0 means down: index 0 and 2 prone, index 1 standing.
	var prone := PackedFloat32Array([0.5, 0.0, 1.2])
	var s: Dictionary = DemoState.soldier_summary(pos, prone)
	assert_eq(s["prone_count"], 2, "counts soldiers with a nonzero prone timer")


func test_soldier_summary_shorter_prone_array_is_safe() -> void:
	# A prone array shorter than the positions (index-aligned but truncated) must not overrun.
	var pos := PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(2, 0)])
	var prone := PackedFloat32Array([1.0])   # only index 0
	var s: Dictionary = DemoState.soldier_summary(pos, prone)
	assert_eq(s["count"], 3)
	assert_eq(s["prone_count"], 1, "missing prone entries treated as standing, no out-of-range read")


func test_soldier_summary_defaults_broken_count_to_zero_when_omitted() -> void:
	# Every pre-existing 2-argument call site keeps reading broken_count as 0.
	var pos := PackedVector2Array([Vector2(0, 0), Vector2(1, 0)])
	var s: Dictionary = DemoState.soldier_summary(pos, PackedFloat32Array())
	assert_eq(s["broken_count"], 0)


func test_soldier_summary_counts_broken() -> void:
	var pos := PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(2, 0)])
	var broken := PackedByteArray([1, 0, 1])
	var s: Dictionary = DemoState.soldier_summary(pos, PackedFloat32Array(), broken)
	assert_eq(s["broken_count"], 2, "counts soldiers individually broken from their stance")


func test_soldier_summary_shorter_broken_array_is_safe() -> void:
	var pos := PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(2, 0)])
	var broken := PackedByteArray([1])   # only index 0
	var s: Dictionary = DemoState.soldier_summary(pos, PackedFloat32Array(), broken)
	assert_eq(s["count"], 3)
	assert_eq(s["broken_count"], 1, "missing broken entries treated as holding formation, no out-of-range read")


func test_metric_mirrors_convert_via_the_world_scale() -> void:
	assert_eq(DemoState.vec2_pair_m(Vector2(500.0, 380.0), 20.0), [25.0, 19.0])
	assert_eq(DemoState.mps(170.0, 20.0, 1.0), 8.5)
	assert_eq(DemoState.mps(170.0, 20.0, 2.0), 4.25,
		"speed_scale mirrors the loadout conversion, so the figure reads back as declared m/s")


func test_metric_soldier_summary_derives_from_the_same_positions() -> void:
	var pos := PackedVector2Array([Vector2(0, 0), Vector2(20, 0), Vector2(20, 40)])
	var m: Dictionary = DemoState.soldier_summary_m(pos, 20.0)
	assert_eq(m["bbox_m"], [1.0, 2.0])
	assert_eq(m["centroid_m"], [0.667, 0.667])


func test_metric_soldier_summary_zeroes_for_an_empty_body_list() -> void:
	var m: Dictionary = DemoState.soldier_summary_m(PackedVector2Array(), 20.0)
	assert_eq(m["centroid_m"], [0.0, 0.0])
	assert_eq(m["bbox_m"], [0.0, 0.0])


func test_motion_ref_reports_both_grid_pitches_and_their_min() -> void:
	# The analyzer derives its blob/misslot thresholds from formation_spacing, which
	# must be the TIGHTER of the two axes so an anisotropic grid (cavalry's deep
	# ranks) keeps the thresholds conservative rather than triple-wide.
	var u: Unit = Unit.new()
	autofree(u)
	u.file_pitch = 20.0
	u.rank_pitch = 60.0
	u.set_formation(Unit.FORMATION_TIGHT)
	var ref: Dictionary = DemoState.motion_ref(u)
	assert_eq(float(ref["file_pitch"]), 20.0, "file pitch dumped as-is")
	assert_eq(float(ref["rank_pitch"]), 60.0, "rank pitch dumped as-is")
	assert_eq(float(ref["formation_spacing"]), 20.0,
			"the threshold base is the tighter axis")


## The footprint DemoState dumps for `u`, checked against the slots it actually lays out in
## the world: every slot's offset from the unit along the footprint's axis spans exactly the
## footprint's extent. With no traverse arcs in play, these are the same slots.
func _assert_footprint_matches_the_slots(u: Unit, what: String) -> void:
	var grid: Dictionary = DemoState.motion_ref(u)["slot_grid"]
	var axis := Vector2(float(grid["axis"][0]), float(grid["axis"][1]))
	var lo: float = INF
	var hi: float = -INF
	for s in u.soldier_world_slots(u.soldiers):
		var b: float = (s - u.position).dot(axis)
		lo = minf(lo, b)
		hi = maxf(hi, b)
	assert_almost_eq(float(grid["lateral_min"]), lo, 0.02, "%s: the near edge" % what)
	assert_almost_eq(float(grid["lateral_max"]), hi, 0.02, "%s: the far edge" % what)


func _reap_unit(u: Unit, dead: Array) -> void:
	var killer: Unit = Unit.new()
	killer.max_soldiers = 10
	killer.team = 1
	add_child_autofree(killer)
	killer.seed_sim_soldiers()
	for i in dead:
		u._sim_soldier_hp[i] = 0.0
	SoldierMelee.reap(u, killer)


func _footprint_unit(count: int, files: int, mode: int) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = count
	add_child_autofree(u)
	u.position = Vector2(300.0, 200.0)
	u.facing = Vector2.DOWN
	u.frontage_override = files
	u.file_major_reform_mode = mode
	u.seed_sim_soldiers()
	return u


func test_motion_ref_slot_grid_matches_the_slots_after_a_reap() -> void:
	var row := _footprint_unit(60, 8, Unit.ReformMode.ROW_MAJOR)
	_reap_unit(row, [3, 17])
	_assert_footprint_matches_the_slots(row, "row major after two losses")
	var square := _footprint_unit(60, 8, Unit.ReformMode.ROW_MAJOR)
	square.set_formation(Unit.FORMATION_SQUARE)
	_reap_unit(square, [3])
	_assert_footprint_matches_the_slots(square, "square after a loss")
	# A file-major block short of men keeps each file where it stands, so its grid is not
	# centred on the unit: 8 men on 8 files lose two from one flank.
	var short := _footprint_unit(8, 8, Unit.ReformMode.FILE_MAJOR)
	assert_true(short._effective_file_major_reform(), "precondition: file major")
	_reap_unit(short, [0, 1])
	var grid: Dictionary = DemoState.motion_ref(short)["slot_grid"]
	assert_ne(absf(float(grid["lateral_min"])), absf(float(grid["lateral_max"])),
			"precondition: the short block's grid is off centre")
	_assert_footprint_matches_the_slots(short, "file major short of men")


func test_motion_ref_slot_grid_follows_a_fold_and_the_mirror() -> void:
	# A quarter fold turns the grid off the facing: 60 men on 6 files, row major.
	var folded := _footprint_unit(60, 6, Unit.ReformMode.ROW_MAJOR)
	folded._formation_angle = PI * 0.5
	_assert_footprint_matches_the_slots(folded, "a quarter fold")
	# With the fold and no arcs, no slot lies outside the grid.
	var rec: Dictionary = DemoState.unit_record(folded, {}, 1.0, true)
	assert_eq(DemoDefects.derived_field(rec, "slots_beyond_flanks"), 0,
			"a folded block with no arcs sends nobody round its flank")
	# An anchored line, mirrored.
	var mirrored := _footprint_unit(60, 8, Unit.ReformMode.ROW_MAJOR)
	mirrored.frontage_anchor_offset = 2.0 * mirrored.file_pitch_wu()
	mirrored._formation_mirror_x = true
	_assert_footprint_matches_the_slots(mirrored, "an anchored, mirrored line")


func test_unit_record_dumps_pitches_at_top_level() -> void:
	var u: Unit = Unit.new()
	add_child_autofree(u)
	u.file_pitch = 20.0
	u.rank_pitch = 60.0
	u.set_formation(Unit.FORMATION_TIGHT)
	var rec: Dictionary = DemoState.unit_record(u, {}, 1.0, false)
	assert_eq(float(rec["file_pitch"]), 20.0, "HUD checks can read file pitch without FULL")
	assert_eq(float(rec["rank_pitch"]), 60.0, "and rank pitch for the anisotropic label")
	assert_eq(str(rec["formation_label"]), "1 x 3 m locked",
			"dumped caption matches the HUD so the analyzer need not load Unit")


func test_unit_record_dumps_stamina_mean_close_tier() -> void:
	var u: Unit = Unit.new()
	add_child_autofree(u)
	u._sim_soldier_stamina = PackedFloat32Array([40.24, 60.18])
	var rec: Dictionary = DemoState.unit_record(u, {}, 1.0, false)
	assert_true(rec.has("stamina_mean"), "unit_record carries stamina_mean")
	assert_almost_eq(float(rec["stamina_mean"]), 50.2, 0.0001,
		"stamina_mean computes mean over living soldiers and rounds to one decimal place")


func test_unit_record_dumps_the_move_target_or_null() -> void:
	# Where the unit is actually heading, so a unit stopping short of its ordered point can
	# be told apart as clamped (the target sits short too) or stalled (it does not).
	var u: Unit = Unit.new()
	add_child_autofree(u)
	u.has_move_target = false
	assert_eq(DemoState.unit_record(u, {}, 1.0, false)["move_target"], null, "no target reads null")
	u._move_target = Vector2(123.456, -78.9)
	u.has_move_target = true
	assert_eq(DemoState.unit_record(u, {}, 1.0, false)["move_target"],
			DemoState.vec2_pair(Vector2(123.456, -78.9)), "a live target reads as its pair")


func test_unit_record_dumps_the_requested_point_beside_the_clamped_target() -> void:
	# A move order whose footprint would leave the field is pulled back: the dump shows both
	# the point asked for and where the unit is actually going, and keeps the request after
	# arrival clears move_target.
	var u: Unit = Unit.new()
	add_child_autofree(u)
	u.position = Vector2(300, 300)
	u.field_bounds = Rect2(0, 0, 1000, 1000)
	assert_eq(DemoState.unit_record(u, {}, 1.0, false)["requested_move_target"], null,
			"nothing ordered yet reads null")
	u.move_target = Vector2(995, 300)
	u.has_move_target = true
	var rec: Dictionary = DemoState.unit_record(u, {}, 1.0, false)
	assert_eq(rec["requested_move_target"], DemoState.vec2_pair(Vector2(995, 300)),
			"the request is the point ordered")
	assert_ne(rec["move_target"], rec["requested_move_target"], "the clamp pulled the target back")
	u.has_move_target = false   # arrived
	rec = DemoState.unit_record(u, {}, 1.0, false)
	assert_eq(rec["move_target"], null, "move_target clears on arrival")
	assert_eq(rec["requested_move_target"], DemoState.vec2_pair(Vector2(995, 300)),
			"the last request is still there")


func test_requested_move_target_survives_a_snapshot_round_trip() -> void:
	var u: Unit = Unit.new()
	add_child_autofree(u)
	u.position = Vector2(300, 300)
	u.field_bounds = Rect2(0, 0, 1000, 1000)
	u.move_target = Vector2(995, 300)
	var d: Dictionary = u.to_snapshot_dict()
	var v: Unit = Unit.new()
	add_child_autofree(v)
	v.apply_snapshot_dict(d)
	assert_eq(v.requested_move_target, Vector2(995, 300), "the request is restored")
	assert_true(v.has_requested_move_target, "and so is the flag")
	assert_eq(v.move_target, u.move_target, "the clamped target is restored as it was")


func test_where_a_march_ended_survives_a_snapshot_round_trip() -> void:
	var u: Unit = Unit.new()
	add_child_autofree(u)
	u.march_ended_at = Vector2(412, 287)
	var v: Unit = Unit.new()
	add_child_autofree(v)
	v.apply_snapshot_dict(u.to_snapshot_dict())
	assert_eq(v.march_ended_at, Vector2(412, 287), "where the march ended is restored")
	u.march_ended_at = Vector2.INF
	v.apply_snapshot_dict(u.to_snapshot_dict())
	assert_eq(v.march_ended_at, Vector2.INF, "and so is a march still to end")


func test_an_older_snapshot_without_the_request_restores_a_coherent_one() -> void:
	# A snapshot saved before the request was recorded: a unit mid-march restores with its
	# target as the request, so the dump never shows a live target beside a null request.
	var u: Unit = Unit.new()
	add_child_autofree(u)
	u.position = Vector2(300, 300)
	u.move_target = Vector2(500, 300)
	u.has_move_target = true
	var d: Dictionary = u.to_snapshot_dict()
	d.erase("requested_move_target")
	d.erase("has_requested_move_target")
	var v: Unit = Unit.new()
	add_child_autofree(v)
	v.apply_snapshot_dict(d)
	assert_true(v.has_requested_move_target, "a unit with a live target has a request")
	assert_eq(v.requested_move_target, v.move_target, "and it is the restored target")


func test_unit_record_dumps_stamina_mean_zero_valued() -> void:
	var u: Unit = Unit.new()
	add_child_autofree(u)
	u._sim_soldier_stamina = PackedFloat32Array([0.0, 0.0])
	var rec: Dictionary = DemoState.unit_record(u, {}, 1.0, false)
	assert_almost_eq(float(rec["stamina_mean"]), 0.0, 0.0001,
		"fully exhausted unit serializes stamina_mean as 0.0")


func test_unit_record_dumps_stamina_mean_far_tier_aggregate() -> void:
	var u: Unit = Unit.new()
	add_child_autofree(u)
	u.tier = FormationTier.FAR
	u.far_stamina = 73.46
	var rec: Dictionary = DemoState.unit_record(u, {}, 1.0, false)
	assert_almost_eq(float(rec["stamina_mean"]), 73.5, 0.0001,
		"far-tier unit reads aggregate far_stamina rounded to one decimal place")


func test_build_snapshot_captures_hud_when_present() -> void:
	var hud = preload("res://scripts/HUD.gd").new()
	add_child_autofree(hud)
	var snap: Dictionary = DemoState.build_snapshot(get_tree(), 15, {}, 1.0, false)
	assert_eq(snap["tick"], 15)
	assert_true(snap.has("hud"), "snapshot includes hud block when HUD is in scene tree")
	assert_eq(snap["hud"]["info_text"], "No unit selected")
	assert_null(snap["hud"]["shown_unit_uid"])


func test_unit_record_dumps_visibility() -> void:
	var u: Unit = Unit.new()
	add_child_autofree(u)
	u.visible = true
	var rec1: Dictionary = DemoState.unit_record(u, {}, 1.0, false)
	assert_true(rec1["visible"], "visible unit dumps visible: true")
	u.visible = false
	var rec2: Dictionary = DemoState.unit_record(u, {}, 1.0, false)
	assert_false(rec2["visible"], "hidden unit dumps visible: false")


func test_build_snapshot_captures_ghosts_when_present() -> void:
	var ghost_layer = preload("res://scripts/FogGhostLayer.gd").new()
	add_child_autofree(ghost_layer)
	ghost_layer.update({
		42: {
			"position": Vector2(100, 200),
			"facing": Vector2(0, 1),
			"strength": 80,
			"state": Unit.State.IDLE,
			"tick": 10,
			"team": 1,
			"color": Color.RED,
		}
	}, {}, 50)
	var snap: Dictionary = DemoState.build_snapshot(
		get_tree(), 50, {}, 1.0, false
	)
	assert_true(snap.has("ghosts"), "snapshot includes ghosts array when FogGhostLayer is present")
	assert_eq(snap["ghosts"].size(), 1, "contains one ghost record")
	assert_eq(snap["ghosts"][0]["uid"], 42, "records the enemy uid")


func test_build_snapshot_captures_fog_terrain_when_present() -> void:
	var overlay = preload("res://scripts/FogOverlay.gd").new()
	add_child_autofree(overlay)
	overlay.grid_w = 3
	overlay.grid_h = 2
	overlay.cell_size = 40.0
	overlay.update(PackedByteArray([1, 1, 0, 0, 0, 0]), {0: true})
	var snap: Dictionary = DemoState.build_snapshot(
		get_tree(), 50, {}, 1.0, false
	)
	assert_true(snap.has("fog_terrain"), "snapshot includes fog_terrain when FogOverlay is present")
	assert_eq(snap["fog_terrain"]["grid_w"], 3, "records grid_w")
	assert_eq(snap["fog_terrain"]["grid_h"], 2, "records grid_h")
	assert_eq(snap["fog_terrain"]["explored_count"], 2, "records the explored cell count")
	assert_eq(snap["fog_terrain"]["total_cells"], 6, "records the total cell count")
	assert_eq(snap["fog_terrain"]["visible_now_count"], 1, "records the currently-visible count")
	assert_true(snap["fog_terrain"]["active"], "records the overlay's active flag")



func test_motion_ref_slot_grid_leaves_out_the_traverse_arcs() -> void:
	# A hold-ground re-square under its reform hold, with every body at the block's centre so
	# the walkers' arcs are at full strength: their slots are bent out past the grid, but the
	# footprint is the grid's own, 3.5 pitches either side of 61 men on 8 files, in a line and
	# in a square alike.
	for square in [false, true]:
		var u := _footprint_unit(61, 8, Unit.ReformMode.ROW_MAJOR)
		u.position = Vector2.ZERO
		if square:
			u.set_formation(Unit.FORMATION_SQUARE)
		var leaf: Order = Order.new_about_face()
		u.set_current_order(leaf)
		leaf.turn_start_facing = u.facing
		u.facing = u.facing.rotated(PI)
		u._settle_order_turn()
		var stand: PackedVector2Array = u.soldier_world_slots(u.soldiers)
		for i in range(stand.size()):
			u._sim_soldier_pos[i] = stand[i]
		assert_true(u.reform_ranks(true), "precondition: the about-face fold re-squares")
		u.active_leaf().reform_timer = 1.0
		for i in range(u.soldiers):
			u._sim_soldier_pos[i] = u.position
		var grid: Dictionary = DemoState.motion_ref(u)["slot_grid"]
		var p: float = u.file_pitch_wu()
		assert_almost_eq(float(grid["lateral_min"]), -3.5 * p, 0.02,
				"square %s: the grid's near edge" % square)
		assert_almost_eq(float(grid["lateral_max"]), 3.5 * p, 0.02,
				"square %s: the grid's far edge" % square)
		var axis := Vector2(float(grid["axis"][0]), float(grid["axis"][1]))
		var widest: float = 0.0
		for s in u.soldier_world_slots(u.soldiers):
			widest = maxf(widest, absf((s - u.position).dot(axis)))
		assert_gt(widest, 4.0 * p,
				"square %s: precondition: the arcs bend slots out past the grid" % square)


func _assert_men_stand_in_their_relations(u: Unit, what: String) -> void:
	# The layout may have changed since the men were seeded: stand them on it.
	var stand: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	for i in range(stand.size()):
		u._sim_soldier_pos[i] = stand[i]
	var rec: Dictionary = DemoState.unit_record(u, {}, 1.0, true)
	var full: Dictionary = rec["soldiers_full"]
	var rel: Dictionary = full["relations"]
	assert_eq(rel["leaders"].size(), u.soldiers, "%s: one leader entry per man" % what)
	# Read the way round the grid's front the dump carries, as the analyzer reads it: a front that
	# disagreed with the relations' frame would turn every man round and read him wrong.
	var front: Array = rec["motion_ref"]["slot_grid"]["front"]
	var read: Dictionary = DemoRelational.read(full["pos"], rel, 1.0, 1.0,
			Vector2(float(front[0]), float(front[1])))
	assert_gt(read["edges"], 0, "%s: the grid names who stands behind and beside whom" % what)
	assert_lt(float(read["rms"]), 0.05,
			"%s: men on their grid read no error from the men they follow" % what)
	assert_eq(read["behind_wrong"], 0, "%s: nobody stands behind the wrong man" % what)


func test_relations_carry_who_is_still_following_only_while_a_drill_is_under_way() -> void:
	var u := _footprint_unit(60, 6, Unit.ReformMode.FILE_MAJOR)
	var flags := PackedByteArray()
	flags.resize(u.soldiers)
	flags.fill(0)
	flags[7] = 1
	u._explicatio_following = flags
	assert_eq(DemoState.relations(u)["following"], [], "no drill under way, so no man is following, whatever the flags")
	u._explicatio_drill = UnitFormation.ExplicatioDrill.HALF_FILE
	var following: Array = DemoState.relations(u)["following"]
	assert_eq(following.size(), u.soldiers, "one flag per man")
	assert_eq(int(following[7]), 1, "the man still walking to his place")
	assert_eq(following.count(1), 1, "and only him")
	# A reinforcement joining mid-drill adds men the flags do not cover, until the drill ends.
	u._explicatio_following = PackedByteArray([1, 1])
	assert_eq(DemoState.relations(u)["following"], [], "flags that no longer line up with the men are not dumped")
	u._explicatio_drill = UnitFormation.ExplicatioDrill.NONE
	u._explicatio_following = PackedByteArray()


func test_relations_hold_for_the_men_on_every_layout_however_it_is_turned_or_mirrored() -> void:
	var file_major := _footprint_unit(60, 6, Unit.ReformMode.FILE_MAJOR)
	_assert_men_stand_in_their_relations(file_major, "file major")
	var leaders: Array = DemoState.relations(file_major)["leaders"]
	assert_eq(leaders.count(-1), 6, "the six file leaders follow nobody")
	var row := _footprint_unit(61, 8, Unit.ReformMode.ROW_MAJOR)
	_assert_men_stand_in_their_relations(row, "row major with a short last rank")
	var square := _footprint_unit(60, 8, Unit.ReformMode.ROW_MAJOR)
	square.set_formation(Unit.FORMATION_SQUARE)
	_assert_men_stand_in_their_relations(square, "square")
	var folded := _footprint_unit(60, 6, Unit.ReformMode.ROW_MAJOR)
	folded._formation_angle = PI * 0.5
	_assert_men_stand_in_their_relations(folded, "a quarter fold")
	# Faced about: the men turned and the grid folded half a turn under them, as after a rout.
	var about := _footprint_unit(60, 6, Unit.ReformMode.ROW_MAJOR)
	about._formation_angle = PI
	_assert_men_stand_in_their_relations(about, "a block faced about")
	var mirrored := _footprint_unit(60, 8, Unit.ReformMode.ROW_MAJOR)
	mirrored._formation_mirror_x = true
	_assert_men_stand_in_their_relations(mirrored, "a mirrored reform")
