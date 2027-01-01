extends GutTest
## SelectionManager order-overlay helpers: the SUPPORT-ward resolution that
## decides whether the hold-Space overlay draws a supporter→ward link. The drawing
## itself is visual, but the ward-validity guard is pure logic and worth pinning.
## (The freed-instance `is_instance_valid(ward) == false` path isn't exercised — it
## needs a queue_free() plus a frame await, awkward in GUT; the alive/none/dead/
## routing/self cases below cover the rest of the guard.)

const SelectionManagerScript = preload("res://scripts/SelectionManager.gd")
const UnitScript = preload("res://scripts/Unit.gd")
const BattleScript = preload("res://scripts/Battle.gd")

# Snapshot/restore the global Settings hotkeys around tests that rebind them,
# so a rebinding test can't leak into others or the real user://settings.cfg.
var _orig_bindings: Dictionary
var _orig_form_up_default: int
var _orig_form_up_cycle: Array
var _orig_show_unit_speed: bool
var _orig_tray_placement: bool


func before_each() -> void:
	_orig_bindings = Settings.order_bindings.duplicate()
	_orig_form_up_default = Settings.form_up_dist_default
	_orig_form_up_cycle = Settings.form_up_dist_cycle.duplicate()
	_orig_show_unit_speed = Settings.show_unit_speed
	_orig_tray_placement = Settings.tray_row_order_placement
	# Pin the default cycle; a developer's persisted cfg can deviate and break these tests locally.
	Settings.form_up_dist_cycle = [EQUAL_DEPTH, EQUAL_WIDTH]
	Settings._loading = true
	Settings.tray_row_order_placement = false
	Settings._loading = false


func after_each() -> void:
	Settings.order_bindings = _orig_bindings.duplicate()
	Settings.form_up_dist_default = _orig_form_up_default
	Settings.form_up_dist_cycle = _orig_form_up_cycle.duplicate()
	Settings.show_unit_speed = _orig_show_unit_speed
	Settings._loading = true
	Settings.tray_row_order_placement = _orig_tray_placement
	Settings._loading = false


func _sm() -> Node2D:
	var sm = SelectionManagerScript.new()
	add_child_autofree(sm)   # runs _ready(): only sets z_index / process_mode
	return sm


## The selection manager asks its parent, the battle, for this; a test that parents it here has no messengers.
func ordered_frontage(u: Unit) -> int:
	return UnitFormation.frontage(u)


func _unit() -> Unit:
	var u: Unit = UnitScript.new()
	add_child_autofree(u)
	return u


func test_support_ward_resolves_a_valid_ward() -> void:
	var sm := _sm()
	var u := _unit()
	var ward := _unit()
	u.support_target = ward
	assert_eq(sm._support_ward_of(u), ward, "a live ward is returned for the overlay link")


# --- order-overlay unit-speed label (#444) -----------------------------------

func test_unit_speed_label_is_empty_when_toggle_off() -> void:
	var sm := _sm()
	var u := _unit()
	Settings.show_unit_speed = false
	u._current_speed = 52.0
	assert_eq(sm._unit_speed_label(u), "", "no label when the toggle is off, whatever the speed")


func test_unit_speed_label_reports_metres_per_second_when_on() -> void:
	var sm := _sm()
	var u := _unit()
	Settings.show_unit_speed = true
	# 52 world units/s at 20 u/m, speed_scale 1.0 -> 2.6 m/s.
	u._current_speed = 52.0
	assert_eq(sm._unit_speed_label(u), "2.6 m/s", "the live speed converts back to the loadout's m/s")


func test_unit_speed_label_reads_zero_for_a_halted_unit() -> void:
	var sm := _sm()
	var u := _unit()
	Settings.show_unit_speed = true
	u._current_speed = 0.0
	assert_eq(sm._unit_speed_label(u), "0.0 m/s", "a stationary unit reads 0.0 m/s")


func test_unit_speed_label_reads_wheeling_mid_swing_instead_of_zero() -> void:
	# _advance_wheel rotates the block about a hinge without ever calling _move_to,
	# so current_speed never leaves 0 during a wheel -- the label must not claim the
	# unit is stationary while it's visibly swinging.
	var sm := _sm()
	var u := _unit()
	Settings.show_unit_speed = true
	u._current_speed = 0.0
	var w := Order.new_wheel(1)
	w.turn_start_facing = u.facing
	w.turn_target = u.facing.rotated(PI * 0.5)
	u.set_current_order(w)
	assert_true(u.is_wheeling(), "setup: the order is a mid-swing wheel")
	assert_eq(sm._unit_speed_label(u), "wheeling", "a mid-wheel unit reads 'wheeling', not '0.0 m/s'")


# --- order-overlay distance label: route length (#413) -----------------------

func test_route_length_single_leg_is_the_straight_distance() -> void:
	var sm := _sm()
	var route: Array[Vector2] = [Vector2(300, 0)]
	assert_almost_eq(sm._route_length(Vector2.ZERO, route), 300.0, 0.0001,
		"a single-destination move is the straight origin->target distance")


func test_route_length_sums_each_leg_of_a_waypoint_route() -> void:
	var sm := _sm()
	# Origin (0,0) -> (300,0) -> (300,400): legs of 300 and 400 -> 700, not the 500
	# straight-line origin->destination. The label must report the real march.
	var route: Array[Vector2] = [Vector2(300, 0), Vector2(300, 400)]
	assert_almost_eq(sm._route_length(Vector2.ZERO, route), 700.0, 0.0001,
		"a multi-waypoint route sums its legs, exceeding the straight-line distance")


func test_route_length_of_an_empty_route_is_zero() -> void:
	var sm := _sm()
	var route: Array[Vector2] = []
	assert_eq(sm._route_length(Vector2.ZERO, route), 0.0, "no points -> no distance")


func test_support_ward_is_null_without_a_ward() -> void:
	var sm := _sm()
	var u := _unit()
	assert_null(sm._support_ward_of(u), "no ward -> nothing to draw")


func test_support_ward_skips_a_dead_ward() -> void:
	var sm := _sm()
	var u := _unit()
	var ward := _unit()
	u.support_target = ward
	ward.state = UnitScript.State.DEAD
	assert_null(sm._support_ward_of(u), "a dead ward is not drawn")


func test_support_ward_skips_a_routing_ward() -> void:
	var sm := _sm()
	var u := _unit()
	var ward := _unit()
	u.support_target = ward
	ward.state = UnitScript.State.ROUTING
	assert_null(sm._support_ward_of(u), "a routing ward is not drawn")


func test_support_ward_skips_self() -> void:
	# Parity with UnitTargeting.support_valid's self-guard check. Battle never issues a
	# self-guard order, but the helper rejects it so the two stay in lockstep.
	var sm := _sm()
	var u := _unit()
	u.support_target = u
	assert_null(sm._support_ward_of(u), "a unit can't guard itself")


# --- order-mode hotkeys read from Settings ---------------------------

func test_selector_reads_rebound_key_from_settings() -> void:
	var sm := _sm()
	assert_eq(sm._order_mode_for_keycode(KEY_H), BattleScript.OrderMode.HOLD,
		"the default H arms Hold")
	assert_eq(sm._order_mode_for_keycode(KEY_Z), -1, "Z is unbound by default")
	# Rebind Hold to Z in-memory (after_each restores the global bindings).
	Settings.order_bindings["hold"] = KEY_Z
	assert_eq(sm._order_mode_for_keycode(KEY_Z), BattleScript.OrderMode.HOLD,
		"after rebinding, Z arms Hold")
	assert_eq(sm._order_mode_for_keycode(KEY_H), -1,
		"and the old default H no longer arms anything")


func test_escape_clears_stance_regardless_of_bindings() -> void:
	var sm := _sm()
	assert_eq(sm._order_mode_for_keycode(KEY_ESCAPE), BattleScript.OrderMode.NORMAL,
		"Esc always clears the stance — it's fixed, not rebindable")


# --- demo order overlay gating ---------------------------------------

func test_demo_orders_active_only_during_playback_with_the_flag() -> void:
	# The order overlay shows without a held key only when the demo recorder is
	# replaying with show_demo_orders set; in-app Watch Replay (flag off) and live
	# play keep it on the Space-held survey.
	var sm := _sm()
	var prev_mode = Replay.mode
	var prev_flag := Replay.show_demo_orders
	Replay.mode = Replay.Mode.PLAYBACK
	Replay.show_demo_orders = true
	assert_true(sm._demo_orders_active(), "active during demo playback with the flag set")
	Replay.show_demo_orders = false
	assert_false(sm._demo_orders_active(), "off in Watch Replay (playback, flag clear)")
	Replay.mode = Replay.Mode.RECORD
	Replay.show_demo_orders = true
	assert_false(sm._demo_orders_active(), "off when not in playback")
	Replay.mode = prev_mode
	Replay.show_demo_orders = prev_flag


# --- demo pointer capture --------------------------------------------

func test_pointer_state_reports_live_selection_drag_and_stance() -> void:
	# The recorder samples this each tick; it must report the armed stance, the drag-box
	# state, and the selected units' uids (alive only).
	var sm := _sm()
	var u := _unit()
	u.uid = 7
	var dead := _unit()
	dead.uid = 9
	dead.state = UnitScript.State.DEAD
	sm._select(u)
	sm._select(dead)
	sm._dragging = true
	sm._drag_start = Vector2(12, 34)
	sm._armed_mode = BattleScript.OrderMode.SKIRMISH

	sm.set_cursor_override(Vector2(640, 480))
	var ps: Dictionary = sm.pointer_state()
	assert_eq(ps["cursor"], Vector2(640, 480), "an injected cursor is reported as the cursor")
	assert_eq(ps["selection"], [7], "only living selected units' uids are reported")
	# Clearing the override returns to the live mouse, so the injected value no longer shows.
	sm.set_cursor_override(null)
	assert_ne(sm.pointer_state()["cursor"], Vector2(640, 480),
			"clearing the override falls back to the live OS mouse")
	assert_true(ps["dragging"], "the open drag-box is reported")
	assert_eq(ps["drag_start"], Vector2(12, 34), "the drag start corner is reported")
	assert_eq(ps["mode"], BattleScript.OrderMode.SKIRMISH, "the armed stance is reported")


# --- frontage resize handles ----------------------------

func test_file_axis_is_perpendicular_to_facing() -> void:
	var sm := _sm()
	var u := _unit()
	u.facing = Vector2.DOWN   # forward is +Y, so the width axis is horizontal
	var axis: Vector2 = sm._file_axis(u)
	assert_almost_eq(axis.y, 0.0, 0.001, "a down-facing unit's file axis is horizontal")
	assert_almost_eq(absf(axis.x), 1.0, 0.001, "and is a unit vector")


func test_resize_handles_straddle_the_unit_along_the_file_axis() -> void:
	var sm := _sm()
	var u := _unit()
	u.facing = Vector2.DOWN
	u.position = Vector2(100, 100)
	var hs: Array = sm._resize_handle_positions(u)
	assert_eq(hs.size(), 2, "two grips, one per flank")
	# Symmetric about the unit centre.
	var mid: Vector2 = (hs[0] + hs[1]) * 0.5
	assert_almost_eq(mid.distance_to(u.global_position), 0.0, 0.001,
			"the grips are centred on the unit")
	assert_gt(hs[0].distance_to(hs[1]), 0.0, "the grips are separated across the line")


func test_a_deep_block_grips_sit_just_past_its_flank() -> void:
	# A deep squadron used to get grips at its circumscribed extent, well past each flank.
	# Now each sits at the grid's half-width plus a body radius and the gap, on both sides
	# of the footprint centre.
	var sm := _sm()
	var u := _unit()
	u.max_soldiers = 80
	u.is_cavalry = true
	u.file_pitch = 20.0
	u.rank_pitch = 60.0
	u.facing = Vector2.UP
	u.position = Vector2(400, 400)
	u.soldiers = 80
	var files: int = u.formation_files(u.soldiers)
	var half_width: float = float(files - 1) * 0.5 * u.file_pitch_wu()
	var expected: float = half_width + u.soldier_body_radius() + sm.RESIZE_HANDLE_GAP
	var hs: Array = sm._resize_handle_positions(u)
	var centre: Vector2 = u.global_position + u.block_centre_offset()
	assert_almost_eq(hs[0].distance_to(centre), expected, 0.01, "the +file grip sits just past the flank")
	assert_almost_eq(hs[1].distance_to(centre), expected, 0.01, "and so does the -file grip")
	var ranks: int = UnitFormation.ranks_for(u.soldiers, files)
	var half_depth: float = float(ranks - 1) * 0.5 * u.rank_pitch_wu()
	assert_lt(expected, half_depth, "the grip sits nearer the centre than the deep block reaches back")


func test_a_quarter_folded_block_grips_follow_its_turned_grid() -> void:
	# A quarter fold keeps the grid where it was while the facing turns, so along the new
	# file axis the block reaches its half-DEPTH, and the grips must sit past that.
	var sm := _sm()
	var u := _unit()
	u.max_soldiers = 80
	u.is_cavalry = true
	u.file_pitch = 20.0
	u.rank_pitch = 60.0
	u.facing = Vector2.UP
	u.soldiers = 80
	var unfolded: float = sm._grip_reach(u)
	u._formation_angle = PI * 0.5
	var folded: float = sm._grip_reach(u)
	var files: int = u.formation_files(u.soldiers)
	var ranks: int = UnitFormation.ranks_for(u.soldiers, files)
	var half_depth: float = float(ranks - 1) * 0.5 * u.rank_pitch_wu()
	assert_almost_eq(folded, half_depth + u.soldier_body_radius() + sm.RESIZE_HANDLE_GAP, 0.01,
			"the folded grip clears the half-depth now lying along the file axis")
	assert_gt(folded, unfolded, "a deep block reaches farther along its file axis once folded")


func test_a_unit_cut_below_one_rank_grips_its_remaining_men() -> void:
	# Three horses left of a nine-file squadron stand two pitches wide, not eight, so
	# the grips hug those three rather than the frontage they no longer fill.
	var sm := _sm()
	var u := _unit()
	u.max_soldiers = 80
	u.is_cavalry = true
	u.file_pitch = 20.0
	u.rank_pitch = 60.0
	u.facing = Vector2.UP
	u.soldiers = 3
	assert_gt(u.formation_files(u.soldiers), 3, "the nominal frontage is wider than the men left")
	var expected: float = 2.0 * 0.5 * u.file_pitch_wu() + u.soldier_body_radius() + sm.RESIZE_HANDLE_GAP
	assert_almost_eq(sm._grip_reach(u), expected, 0.01, "the grips sit just past the three that remain")
	u.soldiers = 1
	assert_almost_eq(sm._grip_reach(u), u.soldier_body_radius() + sm.RESIZE_HANDLE_GAP, 0.01,
			"a lone survivor's grips sit just past his own body")


func test_single_selected_unit_requires_exactly_one() -> void:
	var sm := _sm()
	var a := _unit()
	var c := _unit()
	assert_null(sm._single_selected_unit(), "nothing selected -> no resize target")
	sm._select(a)
	assert_eq(sm._single_selected_unit(), a, "one selected unit is the resize target")
	sm._select(c)
	assert_null(sm._single_selected_unit(), "a multi-selection shows no single-unit grips")


func test_resize_handle_at_grabs_a_grip_and_ignores_empty_space() -> void:
	var sm := _sm()
	var u := _unit()
	u.facing = Vector2.DOWN
	u.position = Vector2(50, 50)
	sm._select(u)
	var grip: Vector2 = sm._resize_handle_positions(u)[0]
	var hit = sm._resize_handle_at(grip)
	assert_not_null(hit, "a cursor on a grip grabs that unit for resizing")
	assert_eq(hit["unit"], u, "the grabbed grip names its unit")
	assert_null(sm._resize_handle_at(u.global_position + Vector2(9999, 0)),
			"a cursor far from any grip grabs nothing")


func test_a_press_on_another_unit_over_a_grip_selects_that_unit() -> void:
	# A selected block's flank grip sits just past its edge, so it can lie over the unit
	# beside it. A press there is a click on that unit: grabbing the grip instead left the
	# block selected, and the next order went to it rather than the unit clicked.
	var sm := _sm()
	var block := _unit()
	block.facing = Vector2.UP
	block.position = Vector2(50, 50)
	sm._select(block)
	var grip: Vector2 = sm._resize_handle_positions(block)[0]
	var neighbour := _unit()
	neighbour.facing = Vector2.UP
	neighbour.position = grip
	assert_not_null(sm._resize_handle_at(grip), "the grip itself is under the cursor")
	assert_eq(sm._unit_at(grip, sm.TEAM_ANY_OWN), neighbour, "and so is the neighbour's body")
	assert_null(sm._grip_for_press(grip), "the press goes to the neighbour, not the grip")
	neighbour.position = grip + Vector2(9999, 0)
	assert_not_null(sm._grip_for_press(grip), "with nothing else under it, the grip still grabs")


func test_a_grip_beside_a_close_neighbour_grabs_and_its_man_still_selects() -> void:
	# A neighbour drawn up just past the selected block's flank: its pick box covers the
	# grip, but its nearest man stands a few wu beyond it. A press on the grip grabs it;
	# a press on that man is a click on the neighbour.
	var sm := _sm()
	var block := _unit()
	block.facing = Vector2.UP
	block.position = Vector2(50, 50)
	sm._select(block)
	var grip: Vector2 = sm._resize_handle_positions(block)[0]
	var along: Vector2 = sm._file_axis(block)
	if (grip - block.global_position).dot(along) < 0.0:
		along = -along
	var neighbour := _unit()
	neighbour.facing = Vector2.UP
	neighbour.position = Vector2.ZERO
	var flank: Vector2 = Vector2.INF
	for p in neighbour.soldier_world_positions():
		if flank == Vector2.INF or p.dot(along) < flank.dot(along):
			flank = p
	var r: float = neighbour.soldier_body_radius()
	var man: Vector2 = grip + along * (r + 5.0)
	neighbour.position = man - flank
	assert_eq(sm._unit_at(grip, sm.TEAM_ANY_OWN), neighbour, "the neighbour's pick box covers the grip")
	assert_not_null(sm._grip_for_press(grip), "a press on the grip still grabs it")
	assert_not_null(sm._resize_handle_at(man), "the neighbour's man is inside the grip's hit disc")
	assert_null(sm._grip_for_press(man), "a press on the neighbour's man selects the neighbour")


func test_a_press_on_a_neighbours_standard_over_a_grip_selects_that_neighbour() -> void:
	# A unit's standard is clickable like its body. When a neighbour's flag hangs over the
	# selected block's grip, a press on the flag selects the neighbour, not the grip.
	var sm := _sm()
	var block := _unit()
	block.facing = Vector2.UP
	block.position = Vector2(50, 50)
	sm._select(block)
	var grip: Vector2 = sm._resize_handle_positions(block)[0]
	var neighbour := _unit()
	neighbour.facing = Vector2.UP
	var flag_box: Rect2 = UnitSprites.standard_bounds(neighbour.render_block_extent(),
			neighbour.block_centre_offset())
	neighbour.position = grip - flag_box.get_center()
	assert_lt(neighbour.pick_distance_squared(grip, 0.0), 0.0, "the neighbour's body is not under the press")
	assert_gte(sm._flag_pick_distance_squared(neighbour, grip), 0.0, "its standard is")
	assert_null(sm._grip_for_press(grip), "the press on the standard selects the neighbour")


func test_a_press_on_a_grip_over_its_own_block_still_grabs() -> void:
	# A single-rank block's extent is about its half-width, so the inner side of a grip's
	# hit disc lies over the block's own padded body. Only ANOTHER unit there makes the
	# press yield; the grip's own block does not.
	var sm := _sm()
	var block := _unit()
	block.facing = Vector2.UP
	block.position = Vector2(50, 50)
	block.frontage_override = block.max_soldiers
	sm._select(block)
	var grip: Vector2 = sm._resize_handle_positions(block)[0]
	var inward: Vector2 = (block.position - grip).normalized()
	var overlap = null
	for step in range(int(sm.RESIZE_HANDLE_HIT)):
		var p: Vector2 = grip + inward * float(step)
		if sm._unit_at(p, sm.TEAM_ANY_OWN) == block and sm._resize_handle_at(p) != null:
			overlap = p
			break
	assert_not_null(overlap, "the grip's hit disc reaches the block's own body")
	if overlap != null:
		assert_not_null(sm._grip_for_press(overlap), "a press there still grabs the grip")


func test_a_real_press_and_release_over_a_covered_grip_selects_the_unit_under_it() -> void:
	# Through the actual input path, not just the helper: a press and release on the
	# neighbour that the selected block's grip lies over selects the neighbour and starts
	# no resize.
	var sm := _sm()
	var block := _unit()
	block.facing = Vector2.UP
	block.position = Vector2(50, 50)
	sm._select(block)
	var grip: Vector2 = sm._resize_handle_positions(block)[0]
	var neighbour := _unit()
	neighbour.facing = Vector2.UP
	neighbour.position = grip
	sm.set_cursor_override(grip)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	sm._unhandled_input(press)
	assert_false(sm._resizing, "the press starts no resize")
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	sm._unhandled_input(release)
	sm.set_cursor_override(null)
	assert_eq(sm.get_selected_units(), [neighbour], "the neighbour is now the selection")


func test_a_real_press_on_a_grip_measures_the_drag_from_the_press() -> void:
	# Through the actual input path: a press on an uncovered grip starts the resize with
	# the press's offset past the flank slot recorded, so the next nudge keeps the width.
	var sm := _sm()
	var block := _unit()
	block.facing = Vector2.UP
	block.position = Vector2(50, 50)
	sm._select(block)
	var start: int = UnitFormation.frontage(block)
	var grip: Vector2 = sm._resize_handle_positions(block)[0]
	sm.set_cursor_override(grip)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	sm._unhandled_input(press)
	sm.set_cursor_override(null)
	assert_true(sm._resizing, "the press on the grip starts a resize")
	assert_almost_eq(sm._resize_grab_offset, block.soldier_body_radius() + sm.RESIZE_HANDLE_GAP, 0.01,
			"the grab offset is the grip's distance past the flank slot")
	sm._update_resize(grip + sm._file_axis(block) * 1.0)
	assert_eq(sm._resize_files, start, "a 1 wu nudge after a real press keeps the frontage")


func test_resize_handle_at_reports_the_grabbed_flank() -> void:
	# The grip list is [+file-axis, -file-axis]; the first is the block's local +X
	# flank (Anchor.RIGHT), the second its mirror. The drag anchors the OPPOSITE
	# side, so misreporting the side would flip which flank stays put.
	var sm := _sm()
	var u := _unit()
	u.facing = Vector2.UP   # file axis = world +X, so "right flank" reads naturally
	u.position = Vector2(50, 50)
	sm._select(u)
	var hs: Array = sm._resize_handle_positions(u)
	assert_eq(int(sm._resize_handle_at(hs[0])["side"]), UnitFormation.Anchor.RIGHT,
			"the +file-axis grip is the local right flank")
	assert_eq(int(sm._resize_handle_at(hs[1])["side"]), UnitFormation.Anchor.LEFT,
			"the -file-axis grip is the local left flank")


func test_track_grip_motion_redraws_when_the_selected_unit_moves() -> void:
	# The grips anchor to the unit's live transform, but a unit marching an order
	# moves with no further input — _process must notice and request a redraw, or
	# the grips freeze at the last input-driven draw while the unit walks away.
	var sm := _sm()
	var u := _unit()
	sm._selected = [u]
	assert_true(sm._track_grip_motion(), "the first look at a selection seeds the snapshot")
	assert_false(sm._track_grip_motion(), "a still unit requests nothing")
	u.global_position += Vector2(30, 0)
	assert_true(sm._track_grip_motion(), "the unit moving out from under its grips redraws")
	u.facing = u.facing.rotated(PI * 0.25)
	assert_true(sm._track_grip_motion(), "a facing change swings the grips, so it redraws too")
	assert_false(sm._track_grip_motion(), "settled again -> quiet again")


func test_track_grip_motion_redraws_once_when_the_selection_empties() -> void:
	# Deselecting drops the grips entirely; that last transition needs one redraw
	# to wipe them, then an empty selection stays quiet.
	var sm := _sm()
	var u := _unit()
	sm._selected = [u]
	sm._track_grip_motion()
	sm._selected = []
	assert_true(sm._track_grip_motion(), "losing the grips is itself a visible change")
	assert_false(sm._track_grip_motion(), "no selection, nothing to track")


func test_current_grip_state_reads_exactly_what_the_grip_geometry_reads() -> void:
	# The snapshot must cover every input _resize_handle_positions consumes —
	# position, facing, the grips' reach and the centre offset -- or a change to the
	# missed one goes stale.
	var sm := _sm()
	var u := _unit()
	sm._selected = [u]
	var state: Array = sm._current_grip_state()
	assert_eq(state,
			[u.global_position, u.facing, sm._grip_reach(u), u.block_centre_offset()],
			"the snapshot mirrors the grip geometry's inputs")
	sm._selected = [u, _unit()]
	assert_eq(sm._current_grip_state(), [],
			"a multi-selection shows no grips, so there is nothing to snapshot")


func test_resize_preview_half_width_scales_with_the_unit_own_spacing() -> void:
	# The drag-resize preview line must span the unit's OWN
	# formed-up width, not the density-blind NORMAL-order pitch -- otherwise a LOOSE unit's
	# preview line is narrower than its real footprint (and jumps the instant the drag
	# starts, since _resize_files begins equal to the unit's own current frontage).
	var sm := _sm()
	var u := _unit()
	u.set_formation(UnitScript.FORMATION_LOOSE)
	assert_gt(u.spacing_scale, 1.0,
			"loose order must actually widen spacing for this test to mean anything")
	var files: int = UnitFormation.frontage(u)
	var half: float = sm._resize_preview_half_width(u, files)
	var expected: float = float(files - 1) * 0.5 * UnitScript.FORMATION_SPACING * u.spacing_scale
	assert_almost_eq(half, expected, 0.01,
			"the preview half-width scales with the unit's own spacing_scale")
	var density_blind: float = float(files - 1) * 0.5 * UnitScript.FORMATION_SPACING
	assert_gt(half, density_blind,
			"a loose unit's real half-width is wider than the density-blind pitch")


func test_draw_resize_preview_runs_under_a_real_draw_notification() -> void:
	# _draw_resize_preview calls draw_line/draw_string, which are only legal inside a
	# real _draw() notification -- drive it that way (queue_redraw + await twice) rather
	# than calling it directly, so the spacing_scale-aware half-width call site itself
	# (not just the pure helper above) is exercised.
	var sm := _sm()
	var u := _unit()
	u.set_formation(UnitScript.FORMATION_LOOSE)
	sm._selected = [u]   # _draw_resize_handles bails without a single selected unit
	sm._resizing = true
	sm._resize_unit = u
	sm._resize_files = UnitFormation.frontage(u)
	sm._resize_anchor = UnitFormation.Anchor.LEFT   # a live drag always has a flank anchored
	sm.queue_redraw()
	await get_tree().process_frame
	await get_tree().process_frame
	pass_test("_draw_resize_preview ran without error under a real draw notification")


func test_resize_frontage_routes_an_absolute_command_to_battle() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _unit()
	u.uid = 5
	u.max_soldiers = 80
	b._by_uid[5] = u
	var start: int = UnitFormation.frontage(u)
	sm._select(u)
	sm._resize_frontage(1)
	assert_eq(UnitFormation.frontage(u), start + 1, "the keyboard widen steps the line out one file")
	assert_eq(int(b._pending_orders[-1]["target"]), BattleScript.ORDER_FRONTAGE_ONLY,
			"routed as a recorded frontage command")


func test_drag_resize_holds_the_far_flank_edge_fixed() -> void:
	# Dragging the right grip extends/narrows the line rightward only: the left (far)
	# flank's edge -- standing offset minus half-width, in the unit's local X -- must
	# read identical before and after the commit, so the whole width change lands on
	# the dragged flank, like resizing a window by its edge.
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _unit()
	u.uid = 21
	u.max_soldiers = 80
	u.facing = Vector2.UP   # file axis = world +X, so local right is screen right
	u.position = Vector2(300, 300)
	b._by_uid[21] = u
	sm._select(u)
	var spacing: float = UnitScript.FORMATION_SPACING * u.spacing_scale
	var start: int = UnitFormation.frontage(u)
	var left_edge: float = u.frontage_anchor_offset - float(start - 1) * 0.5 * spacing
	sm._begin_resize(u, UnitFormation.Anchor.RIGHT)
	assert_eq(sm._resize_anchor, UnitFormation.Anchor.LEFT,
			"grabbing the right grip anchors the far (left) flank")
	# Pull the cursor two files' width past the block's current right edge.
	var right_edge: float = -left_edge
	sm._update_resize(u.global_position + Vector2(right_edge + 2.0 * spacing, 0.0))
	assert_eq(sm._resize_files, start + 2, "the previewed width follows the dragged edge")
	sm._finish_resize()
	assert_eq(UnitFormation.frontage(u), start + 2, "the commit applies the previewed width")
	var new_left_edge: float = u.frontage_anchor_offset - float(start + 1) * 0.5 * spacing
	assert_almost_eq(new_left_edge, left_edge, 0.001,
			"the anchored left edge stays put -- the width change is one-sided")
	assert_eq(sm._resize_anchor, UnitFormation.Anchor.CENTRE,
			"the anchor resets once the drag commits")


func test_drag_resize_composes_with_a_standing_anchor_offset() -> void:
	# A unit already carrying an anchor shift (a prior anchored resize or asymmetric
	# explicatio) must keep its held edge where it ACTUALLY is now: the drag's new
	# shift adds to the standing offset rather than recomputing from a centred block.
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _unit()
	u.uid = 22
	u.max_soldiers = 80
	u.facing = Vector2.UP
	u.position = Vector2(300, 300)
	b._by_uid[22] = u
	sm._select(u)
	var spacing: float = UnitScript.FORMATION_SPACING * u.spacing_scale
	var start: int = UnitFormation.frontage(u)
	u.set_frontage(start, 2.0 * spacing)   # a standing shift from an earlier anchored op
	var left_edge: float = u.frontage_anchor_offset - float(start - 1) * 0.5 * spacing
	sm._begin_resize(u, UnitFormation.Anchor.RIGHT)
	var right_edge: float = u.frontage_anchor_offset + float(start - 1) * 0.5 * spacing
	sm._update_resize(u.global_position + Vector2(right_edge + spacing, 0.0))
	assert_eq(sm._resize_files, start + 1, "the drag measures from the SHIFTED fixed edge")
	sm._finish_resize()
	var new_left_edge: float = u.frontage_anchor_offset \
			- float(UnitFormation.frontage(u) - 1) * 0.5 * spacing
	assert_almost_eq(new_left_edge, left_edge, 0.001,
			"the held edge stays at its actual (shifted) place, not a recomputed centre")


func test_a_grip_grab_does_not_change_the_frontage_until_the_cursor_moves_half_a_pitch() -> void:
	# The grip sits a body radius and a gap past the flank slot -- for cavalry exactly
	# half a file pitch -- so a drag measured straight to the cursor added a file on the
	# first pixel of motion. Measured from the grab point, it waits for a real move.
	for cavalry in [false, true]:
		var sm := _sm()
		var u := _unit()
		u.max_soldiers = 80
		u.is_cavalry = cavalry
		if cavalry:
			u.file_pitch = 40.0
		u.facing = Vector2.UP   # file axis = world +X
		u.position = Vector2(300, 300)
		u.soldiers = 80
		var start: int = UnitFormation.frontage(u)
		var pitch: float = u.file_pitch_wu()
		var grip: Vector2 = sm._resize_handle_positions(u)[0]
		var along: Vector2 = sm._file_axis(u)
		var side: int = UnitFormation.Anchor.RIGHT
		if (grip - u.global_position).dot(along) < 0.0:
			side = UnitFormation.Anchor.LEFT
		var outward: Vector2 = along * float(side)
		sm._begin_resize(u, side, grip)
		sm._update_resize(grip + outward * 1.0)
		assert_eq(sm._resize_files, start, "cavalry=%s: a 1 wu nudge keeps the frontage" % cavalry)
		sm._update_resize(grip - outward * 1.0)
		assert_eq(sm._resize_files, start, "cavalry=%s: so does a 1 wu nudge inward" % cavalry)
		sm._update_resize(grip + outward * (0.5 * pitch + 1.0))
		assert_eq(sm._resize_files, start + 1, "cavalry=%s: half a pitch out adds one file" % cavalry)
		sm._update_resize(grip - outward * (0.5 * pitch + 1.0))
		assert_eq(sm._resize_files, start - 1, "cavalry=%s: half a pitch in drops one" % cavalry)


func test_a_grab_anywhere_on_either_grip_starts_at_the_committed_frontage() -> void:
	# Whatever separates the grab point from the nominal flank edge -- an off-centre press
	# inside the hit disc, the other grip, a standing anchor shift, a depleted rank, a
	# quarter fold -- the offset absorbs it, so the drag starts at the committed width.
	var cases := [
		{"label": "plain"},
		{"label": "anchor shift", "shift": 2},
		{"label": "depleted", "soldiers": 3},
		{"label": "quarter fold", "fold": true},
	]
	for c in cases:
		for grip_index in [0, 1]:
			for press_shift in [-9.0, 0.0, 9.0]:
				var sm := _sm()
				var u := _unit()
				u.max_soldiers = 80
				u.facing = Vector2.UP
				u.position = Vector2(300, 300)
				u.soldiers = int(c.get("soldiers", 80))
				if c.has("shift"):
					u.set_frontage(UnitFormation.frontage(u), float(c["shift"]) * u.file_pitch_wu())
				if c.has("fold"):
					u._formation_angle = PI * 0.5
				var start: int = UnitFormation.frontage(u)
				var grip: Vector2 = sm._resize_handle_positions(u)[grip_index]
				var along: Vector2 = sm._file_axis(u)
				var side: int = UnitFormation.Anchor.RIGHT if grip_index == 0 \
						else UnitFormation.Anchor.LEFT
				var press: Vector2 = grip + along * press_shift
				sm._begin_resize(u, side, press)
				sm._update_resize(press)
				assert_eq(sm._resize_files, start, "%s, grip %d, press %+.0f: no change at the press"
						% [c["label"], grip_index, press_shift])
				sm._finish_resize()
				assert_eq(sm._resize_grab_offset, 0.0, "%s: the offset resets on release" % c["label"])


func test_a_grip_drag_blocks_keyboard_width_changes_until_release() -> void:
	# The drag's grab offset was measured against the frontage at the press, so the [ / ]
	# resize and file doubling wait for the release rather than shifting the drag.
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _unit()
	u.uid = 31
	u.max_soldiers = 80
	u.facing = Vector2.UP
	u.position = Vector2(300, 300)
	b._by_uid[31] = u
	sm._select(u)
	var start: int = UnitFormation.frontage(u)
	sm._begin_resize(u, UnitFormation.Anchor.RIGHT, sm._resize_handle_positions(u)[0])
	sm._resize_frontage(1)
	sm._issue_file_double(1)
	assert_eq(UnitFormation.frontage(u), start, "neither key changes the width while the drag is live")
	sm._finish_resize()
	sm._resize_frontage(1)
	assert_eq(UnitFormation.frontage(u), start + 1, "after the release the [ / ] resize works again")
	sm._resize_frontage(-1)
	assert_eq(UnitFormation.frontage(u), start, "a drag released in place commits no change")


func test_keyboard_resize_recentres_a_standing_anchor_offset() -> void:
	# The [ / ] keyboard resize stays centre-anchored: it re-centres the block and
	# discards any standing anchor shift -- the pre-existing contract the drag's new
	# anchoring must not disturb.
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _unit()
	u.uid = 23
	u.max_soldiers = 80
	b._by_uid[23] = u
	sm._select(u)
	u.set_frontage(UnitFormation.frontage(u), 27.0)
	sm._resize_frontage(1)
	assert_eq(u.frontage_anchor_offset, 0.0,
			"a keyboard resize re-centres the block, clearing the standing shift")


# --- keystroke overlay capture --------------------------

func _key_event(keycode: int, ctrl: bool = false, shift: bool = false) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.physical_keycode = keycode
	ev.pressed = true
	ev.ctrl_pressed = ctrl
	ev.shift_pressed = shift
	return ev


func test_key_label_uses_glyphs_for_brackets_and_escape() -> void:
	var sm := _sm()
	assert_eq(sm._key_label(_key_event(KEY_BRACKETLEFT)), "[", "left bracket shows as [")
	assert_eq(sm._key_label(_key_event(KEY_BRACKETRIGHT)), "]", "right bracket shows as ]")
	assert_eq(sm._key_label(_key_event(KEY_ESCAPE)), "Esc", "escape shows as Esc")
	assert_eq(sm._key_label(_key_event(KEY_T)), "T", "a letter shows as itself")
	assert_eq(sm._key_label(_key_event(KEY_1, true)), "Ctrl+1", "a chorded digit shows the modifier")
	assert_eq(sm._key_label(_key_event(KEY_E, false, true)), "Shift+E",
		"a Shift chord shows its modifier too (the turn-and-double combo vs the plain quarter-turn)")
	assert_eq(sm._key_label(_key_event(KEY_V, true, true)), "Ctrl+Shift+V",
		"a double chord lists both modifiers, Ctrl first")


func test_take_keys_this_tick_drains_the_buffer() -> void:
	var sm := _sm()
	sm._note_key("]")
	sm._note_key("[")
	assert_eq(sm.take_keys_this_tick(), ["]", "["], "buffered keys are returned in order")
	assert_eq(sm.take_keys_this_tick(), [], "the buffer is cleared after draining")


func test_dispatch_key_routes_resize_and_reports_handled() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _unit()
	u.uid = 9
	u.max_soldiers = 80
	b._by_uid[9] = u
	var start: int = UnitFormation.frontage(u)
	sm._select(u)
	assert_true(sm._dispatch_key(_key_event(KEY_BRACKETRIGHT)), "] is a handled hotkey")
	assert_eq(UnitFormation.frontage(u), start + 1, "and widens the selected unit")
	assert_true(sm._dispatch_key(_key_event(KEY_BRACKETLEFT)), "[ is a handled hotkey")
	assert_eq(UnitFormation.frontage(u), start, "and narrows the selected unit back")
	assert_false(sm._dispatch_key(_key_event(KEY_P)), "an unbound key is not handled")


func test_dispatch_key_ctrl_down_disengages_and_shift_ctrl_down_disengages_with_sacrifice() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	# Shift+Ctrl+Down now spawns a real rearguard sub-unit, which needs a real Units
	# container to add itself to -- a bare, tree-detached Battle never runs _ready() to
	# resolve @onready var _units: Node2D = $Units, so set it directly.
	b._units = Node2D.new()
	autofree(b._units)
	sm._battle = b
	var u := _unit()
	u.uid = 12
	u.state = Unit.State.FIGHTING
	b._by_uid[12] = u
	sm._select(u)

	var ctrl_down := InputEventKey.new()
	ctrl_down.pressed = true
	ctrl_down.keycode = KEY_DOWN
	ctrl_down.ctrl_pressed = true

	assert_true(sm._dispatch_key(ctrl_down), "Ctrl+Down is handled")
	assert_eq(b._pending_orders.size(), 1, "queues plain disengage order")

	var shift_ctrl_down := InputEventKey.new()
	shift_ctrl_down.pressed = true
	shift_ctrl_down.keycode = KEY_DOWN
	shift_ctrl_down.ctrl_pressed = true
	shift_ctrl_down.shift_pressed = true

	assert_true(sm._dispatch_key(shift_ctrl_down), "Shift+Ctrl+Down is handled")
	assert_eq(b._pending_orders.size(), 2, "queues disengage with sacrifice order")


func test_ctrl_shift_digit_delegates_the_selection_then_toggles_it_back_off() -> void:
	# Battle AI phase 4 (docs/battle-ai-design.md): Ctrl+Shift+<0-9> delegates the current
	# selection to AI subcommander group N, and toggles it back off (revokes) when pressed
	# again on the same, already-delegated selection.
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _unit()
	u.uid = 20
	b._by_uid[20] = u
	sm._select(u)

	var delegate_key := InputEventKey.new()
	delegate_key.pressed = true
	delegate_key.keycode = KEY_5
	delegate_key.ctrl_pressed = true
	delegate_key.shift_pressed = true

	assert_true(sm._dispatch_key(delegate_key), "Ctrl+Shift+5 is handled")
	assert_eq(u.player_group_id, 5, "delegates the selection to subcommander group 5")

	assert_true(sm._dispatch_key(delegate_key), "the same combo on the same selection toggles")
	assert_false(u.is_delegated(), "pressing it again revokes delegation")


func test_ctrl_digit_without_shift_still_only_binds_a_control_group() -> void:
	# The pre-existing Ctrl+<0-9> control-group bind must stay unaffected by the new
	# Ctrl+Shift+<0-9> delegation gesture -- checked BEFORE it in _dispatch_key's own
	# dispatch order, so plain Ctrl+<digit> must still fall through to _handle_group_key.
	var sm := _sm()
	var u := _unit()
	sm._select(u)

	var ctrl5 := InputEventKey.new()
	ctrl5.pressed = true
	ctrl5.keycode = KEY_5
	ctrl5.ctrl_pressed = true

	assert_true(sm._dispatch_key(ctrl5), "Ctrl+5 is still handled")
	assert_true(sm.has_group(5), "as the ordinary UI control-group bind")
	assert_false(u.is_delegated(), "and never touches AI delegation")


func test_dispatch_key_shift_b_issues_right_anchored_explicatio() -> void:
	# Shift+B (asymmetric explicatio): widens like plain B, but with a non-zero
	# anchor offset that holds the right flank fixed instead of the plain centred
	# widen's zero offset.
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _unit()
	u.uid = 11
	u.soldiers = 120
	u.max_soldiers = 120
	b._by_uid[11] = u
	var start: int = UnitFormation.frontage(u)
	sm._select(u)
	assert_true(sm._dispatch_key(_key_event(KEY_B, false, true)), "Shift+B is a handled hotkey")
	assert_eq(UnitFormation.frontage(u), start * 2, "still doubles the frontage like plain B")
	assert_ne(u.frontage_anchor_offset, 0.0, "right-anchored explicatio carries a non-zero anchor shift")


func test_dispatch_key_shift_b_pressed_twice_keeps_the_right_flank_fixed() -> void:
	# Regression for the bug the review caught: a SECOND Shift+B on the same unit
	# must compose its anchor shift onto the existing offset, not overwrite it, or
	# the "held" right flank silently jumps between presses.
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _unit()
	u.uid = 14
	u.soldiers = 240
	u.max_soldiers = 240
	b._by_uid[14] = u
	sm._select(u)

	var slots_before := u.soldier_world_slots(u.soldiers)
	var frontage_before: int = UnitFormation.frontage(u)
	var right_edge_before: float = slots_before[frontage_before - 1].x

	assert_true(sm._dispatch_key(_key_event(KEY_B, false, true)), "first Shift+B is handled")
	var slots_after_1 := u.soldier_world_slots(u.soldiers)
	var frontage_after_1: int = UnitFormation.frontage(u)
	var right_edge_after_1: float = slots_after_1[frontage_after_1 - 1].x
	assert_almost_eq(right_edge_after_1, right_edge_before, 0.5,
		"the right flank stays fixed after the first anchored widen")

	assert_true(sm._dispatch_key(_key_event(KEY_B, false, true)), "second Shift+B is handled")
	var slots_after_2 := u.soldier_world_slots(u.soldiers)
	var frontage_after_2: int = UnitFormation.frontage(u)
	var right_edge_after_2: float = slots_after_2[frontage_after_2 - 1].x
	assert_almost_eq(right_edge_after_2, right_edge_before, 0.5,
		"the right flank STILL stays fixed after a SECOND anchored widen (composed offset)")


func test_dispatch_key_ctrl_b_issues_left_anchored_explicatio() -> void:
	# Ctrl+B is the mirror: same widen, opposite (left) anchor -- so the shift sign
	# is the opposite of Shift+B's for the same starting layout.
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _unit()
	u.uid = 12
	u.soldiers = 120
	u.max_soldiers = 120
	b._by_uid[12] = u
	sm._select(u)
	assert_true(sm._dispatch_key(_key_event(KEY_B, true)), "Ctrl+B is a handled hotkey")
	assert_ne(u.frontage_anchor_offset, 0.0, "left-anchored explicatio carries a non-zero anchor shift")


func test_dispatch_key_plain_b_stays_centred() -> void:
	# Plain B (no modifier) is unchanged: the centred explicatio carries a zero
	# anchor offset, exactly like before this asymmetric variant existed.
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _unit()
	u.uid = 13
	u.soldiers = 120
	u.max_soldiers = 120
	b._by_uid[13] = u
	sm._select(u)
	assert_true(sm._dispatch_key(_key_event(KEY_B)), "plain B is a handled hotkey")
	assert_eq(u.frontage_anchor_offset, 0.0, "the plain centred explicatio has no anchor shift")


func test_dispatch_key_routes_up_arrow_to_forward_nudge() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _unit()
	u.uid = 11
	b._by_uid[11] = u
	sm._select(u)
	assert_true(sm._dispatch_key(_key_event(KEY_UP)), "Up is a handled hotkey while a unit is selected")
	var cmd: Dictionary = b._pending_orders[-1]
	assert_eq(int(cmd["target"]), BattleScript.ORDER_NUDGE,
			"routed as a recorded nudge command")
	assert_eq(int(cmd["frontage"]), BattleScript.NudgeDir.FORWARD,
			"the direction rides the frontage field, per enqueue_nudge's doc comment")


# --- standalone stance gesture -----------------------------------------

func test_ctrl_stance_key_writes_the_stance_in_place() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _unit()
	u.uid = 3
	b._by_uid[3] = u
	sm._select(u)
	# Plain H arms Hold for the NEXT order; it does not touch order_mode yet.
	assert_true(sm._dispatch_key(_key_event(KEY_H)), "H is a handled hotkey")
	assert_eq(sm.get_armed_mode(), BattleScript.OrderMode.HOLD, "H arms Hold")
	assert_eq(u.order_mode, BattleScript.OrderMode.NORMAL,
			"arming alone doesn't write the unit's stance")
	# Ctrl+H writes Hold on the unit immediately, no move/attack needed.
	assert_true(sm._dispatch_key(_key_event(KEY_H, true)), "Ctrl+H is a handled hotkey")
	assert_eq(u.order_mode, BattleScript.OrderMode.HOLD,
			"Ctrl+<stance key> writes the stance in place")
	assert_eq(int(b._pending_orders[-1]["target"]), BattleScript.ORDER_STANCE_ONLY,
			"routed as a recorded stance-only command")
	assert_eq(int(b._pending_orders[-1]["frontage"]), BattleScript.RankRelief.LEAVE,
			"the direct-stance gesture never touches rank relief")


func test_ctrl_stance_key_does_nothing_with_no_selection() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	assert_true(sm._dispatch_key(_key_event(KEY_H, true)), "still a handled/known hotkey")
	assert_true(b._pending_orders.is_empty(), "no selection -> no command queued")


func test_toggle_rank_relief_flips_from_the_lead_units_setting() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _unit()
	u.uid = 4
	b._by_uid[4] = u
	sm._select(u)
	assert_true(u.rank_relief, "rank relief defaults on")

	assert_true(sm._dispatch_key(_key_event(KEY_I)), "I is a handled hotkey")
	assert_false(u.rank_relief, "I toggles rank relief off from the default")
	assert_eq(int(b._pending_orders[-1]["target"]), BattleScript.ORDER_STANCE_ONLY,
			"routed as a recorded stance-only command")
	assert_eq(int(b._pending_orders[-1]["mode"]), -1,
			"the rank-relief toggle never touches the order_mode stance")

	sm._dispatch_key(_key_event(KEY_I))
	assert_true(u.rank_relief, "a second press toggles it back on")


func test_toggle_rank_relief_does_nothing_with_no_selection() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	assert_true(sm._dispatch_key(_key_event(KEY_I)), "still a handled/known hotkey")
	assert_true(b._pending_orders.is_empty(), "no selection -> no command queued")


func test_ctrl_stance_key_and_rank_relief_toggle_are_disabled_during_playback() -> void:
	# Both gestures are live-play-only, like every other order-issuing hotkey: a replay's
	# recorded commands drive playback, so a synthesized keypress during Watch Replay must
	# not queue a second, unrecorded command.
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _unit()
	u.uid = 6
	b._by_uid[6] = u
	sm._select(u)
	var prev_mode = Replay.mode
	Replay.mode = Replay.Mode.PLAYBACK
	sm._issue_stance(BattleScript.OrderMode.HOLD)
	sm._toggle_rank_relief()
	Replay.mode = prev_mode
	assert_eq(u.order_mode, BattleScript.OrderMode.NORMAL, "no stance written during playback")
	assert_true(u.rank_relief, "no rank-relief toggle during playback")
	assert_true(b._pending_orders.is_empty(), "no command queued during playback")


# --- per-unit settings (walk_advance / reform_before_move / file_major_reform_mode) ------

func test_set_selected_walk_advance_writes_every_selected_unit() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u1 := _unit()
	u1.uid = 10
	u1.walk_advance = false
	var u2 := _unit()
	u2.uid = 11
	u2.walk_advance = false
	b._by_uid[10] = u1
	b._by_uid[11] = u2
	sm._select(u1)
	sm._select(u2)   # _select appends -- both land in the selection
	sm.set_selected_walk_advance(true)
	assert_true(u1.walk_advance, "the toggle applies to every selected unit")
	assert_true(u2.walk_advance, "not just the lead one")
	assert_eq(int(b._pending_orders[-1]["target"]), BattleScript.ORDER_UNIT_SETTINGS_ONLY,
			"routed as a recorded unit-settings-only command")
	assert_eq(int(b._pending_orders[-1]["reform_toggle"]), BattleScript.UnitSettingToggle.LEAVE,
			"the walk_advance-only call never touches reform_before_move")


func test_set_selected_reform_before_move_writes_every_selected_unit() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _unit()
	u.uid = 12
	u.reform_before_move = true
	b._by_uid[12] = u
	sm._select(u)
	sm.set_selected_reform_before_move(false)
	assert_false(u.reform_before_move, "the toggle writes reform_before_move off")
	assert_eq(int(b._pending_orders[-1]["walk_advance_toggle"]), BattleScript.UnitSettingToggle.LEAVE,
			"the reform-only call never touches walk_advance")


func test_set_selected_walk_advance_does_nothing_with_no_selection() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	sm.set_selected_walk_advance(true)
	assert_true(b._pending_orders.is_empty(), "no selection -> no command queued")


func test_set_selected_reform_before_move_does_nothing_with_no_selection() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	sm.set_selected_reform_before_move(false)
	assert_true(b._pending_orders.is_empty(), "no selection -> no command queued")


func test_next_reform_mode_cycles_file_major_row_major_auto_and_wraps() -> void:
	assert_eq(SelectionManagerScript.next_reform_mode(UnitScript.ReformMode.FILE_MAJOR),
		UnitScript.ReformMode.ROW_MAJOR, "File-major steps to Row-major")
	assert_eq(SelectionManagerScript.next_reform_mode(UnitScript.ReformMode.ROW_MAJOR),
		UnitScript.ReformMode.AUTO, "Row-major steps to Auto")
	assert_eq(SelectionManagerScript.next_reform_mode(UnitScript.ReformMode.AUTO),
		UnitScript.ReformMode.FILE_MAJOR, "Auto wraps back to File-major")


func test_cycle_selected_file_major_reform_mode_writes_every_selected_unit() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u1 := _unit()
	u1.uid = 14
	u1.file_major_reform_mode = UnitScript.ReformMode.FILE_MAJOR
	var u2 := _unit()
	u2.uid = 15
	u2.file_major_reform_mode = UnitScript.ReformMode.FILE_MAJOR
	b._by_uid[14] = u1
	b._by_uid[15] = u2
	sm._select(u1)
	sm._select(u2)
	sm.cycle_selected_file_major_reform_mode()
	assert_eq(u1.file_major_reform_mode, UnitScript.ReformMode.ROW_MAJOR,
		"the cycle step (one step past the LEAD unit's FILE_MAJOR) applies to every selected unit")
	assert_eq(u2.file_major_reform_mode, UnitScript.ReformMode.ROW_MAJOR, "not just the lead one")
	assert_eq(int(b._pending_orders[-1]["target"]), BattleScript.ORDER_UNIT_SETTINGS_ONLY,
			"routed as a recorded unit-settings-only command")
	assert_eq(int(b._pending_orders[-1]["walk_advance_toggle"]), BattleScript.UnitSettingToggle.LEAVE,
			"the file_major_reform_mode-only call never touches walk_advance")
	assert_eq(int(b._pending_orders[-1]["reform_toggle"]), BattleScript.UnitSettingToggle.LEAVE,
			"or reform_before_move")
	assert_eq(int(b._pending_orders[-1]["file_major_reform_mode_toggle"]), UnitScript.ReformMode.ROW_MAJOR,
			"the resolved next mode itself rides the queued command")


func test_cycle_selected_file_major_reform_mode_wraps_from_auto_back_to_file_major() -> void:
	# The companion of the ON-step-above test: proves the cycle wraps at the end
	# (Auto -> File-major), not just steps forward once.
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _unit()
	u.uid = 16
	u.file_major_reform_mode = UnitScript.ReformMode.AUTO
	b._by_uid[16] = u
	sm._select(u)
	sm.cycle_selected_file_major_reform_mode()
	assert_eq(u.file_major_reform_mode, UnitScript.ReformMode.FILE_MAJOR,
		"Auto wraps back around to File-major")


func test_cycle_selected_file_major_reform_mode_does_nothing_with_no_selection() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	sm.cycle_selected_file_major_reform_mode()
	assert_true(b._pending_orders.is_empty(), "no selection -> no command queued")


func test_selected_settings_toggles_are_disabled_during_playback() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _unit()
	u.uid = 13
	u.walk_advance = false
	u.reform_before_move = true
	u.file_major_reform_mode = UnitScript.ReformMode.FILE_MAJOR
	b._by_uid[13] = u
	sm._select(u)
	var prev_mode = Replay.mode
	Replay.mode = Replay.Mode.PLAYBACK
	sm.set_selected_walk_advance(true)
	sm.set_selected_reform_before_move(false)
	sm.cycle_selected_file_major_reform_mode()
	Replay.mode = prev_mode
	assert_false(u.walk_advance, "no walk_advance write during playback")
	assert_true(u.reform_before_move, "no reform_before_move write during playback")
	assert_eq(u.file_major_reform_mode, UnitScript.ReformMode.FILE_MAJOR,
		"no file_major_reform_mode write during playback")
	assert_true(b._pending_orders.is_empty(), "no command queued during playback")


# --- drag-to-form-up ------------------------------------

func test_form_up_facing_is_perpendicular_to_the_flank_line() -> void:
	var sm := _sm()
	# A left->right horizontal flank line: the unit faces up (perpendicular).
	var facing := Vector2.from_angle(sm._form_up_facing(Vector2(0, 0), Vector2(100, 0)))
	assert_almost_eq(facing.x, 0.0, 0.001, "a horizontal flank line gives a vertical facing")
	assert_almost_eq(facing.y, -1.0, 0.001, "and faces up for a left-to-right drag")


func test_can_form_up_requires_a_selection_and_width() -> void:
	var sm := _sm()
	var a := _unit()
	var c := _unit()
	assert_false(sm._can_form_up(Vector2.ZERO, Vector2(100, 0)), "no selection -> plain move")
	sm._select(a)
	assert_true(sm._can_form_up(Vector2.ZERO, Vector2(100, 0)), "one unit + wide drag -> form-up")
	assert_false(sm._can_form_up(Vector2.ZERO, Vector2(5, 0)), "too-short drag -> plain move")
	sm._select(c)
	assert_true(sm._can_form_up(Vector2.ZERO, Vector2(100, 0)),
			"a multi-selection + wide drag also forms up (distributed along the line)")


func test_can_form_up_needs_extra_width_for_each_inter_unit_gap() -> void:
	# Two units need FORM_UP_MIN_WIDTH plus one gap's worth of drag; a drag only wide enough
	# for a single unit falls back to a plain move (so the gaps can't eat all the usable width).
	var sm := _sm()
	var a := _unit()
	var c := _unit()
	sm._select(a)
	var one_unit_min: float = SelectionManagerScript.FORM_UP_MIN_WIDTH
	assert_true(sm._can_form_up(Vector2.ZERO, Vector2(one_unit_min, 0)), "one unit forms up at the base minimum")
	sm._select(c)
	assert_false(sm._can_form_up(Vector2.ZERO, Vector2(one_unit_min, 0)),
			"two units need more than the single-unit minimum (room for the gap)")
	var two_unit_min: float = one_unit_min + SelectionManagerScript.MULTI_FORM_UP_GAP
	assert_true(sm._can_form_up(Vector2.ZERO, Vector2(two_unit_min, 0)),
			"a drag wide enough for the gap forms up")


# --- clickable flags ------------------------------------

func test_flag_pick_distance_hits_the_standard_and_misses_the_body_and_empty_space() -> void:
	var sm := _sm()
	var u := _unit()
	u.position = Vector2(500, 500)
	# The standard's local centre, from the same geometry UnitSprites draws.
	var center: Vector2 = UnitSprites.standard_bounds(u.render_block_extent()).get_center()
	var flag_world: Vector2 = u.global_position + center
	assert_almost_eq(sm._flag_pick_distance_squared(u, flag_world), 0.0, 0.001,
			"a cursor on the standard's centre is zero distance from it")
	assert_eq(sm._flag_pick_distance_squared(u, u.global_position), -1.0,
			"the body centre is well below the raised standard, so not a flag hit")
	assert_eq(sm._flag_pick_distance_squared(u, u.global_position + Vector2(9999, 0)), -1.0,
			"empty space far from the standard is not a flag hit")


func test_unit_at_selects_a_unit_by_its_flag() -> void:
	var sm := _sm()
	var u := _unit()
	u.team = 0
	u.position = Vector2(500, 500)
	var flag_world: Vector2 = u.global_position \
			+ UnitSprites.standard_bounds(u.render_block_extent()).get_center()
	# The flag floats above the block, out of body-click range, yet resolves to the unit.
	# Read the body-pick pad from SelectionManager so this stays true if the threshold moves.
	var body_pick: float = UnitScript.RADIUS + SelectionManagerScript.BODY_PICK_PAD
	assert_gt(flag_world.distance_to(u.global_position), body_pick,
			"the flag sits beyond the body-click radius")
	assert_eq(sm._unit_at(flag_world, 0), u, "clicking the raised flag selects the unit")


func test_unit_at_prefers_a_body_hit_over_an_overlapping_flag() -> void:
	# A body click always wins: place unit B's flag exactly over unit A's body, then click
	# there — A (the body) is selected, not B (the flag floating onto the same spot).
	var sm := _sm()
	var a := _unit()
	a.team = 0
	a.position = Vector2(300, 300)
	var b := _unit()
	b.team = 0
	# Put B's standard centre on A's body centre.
	var center: Vector2 = UnitSprites.standard_bounds(b.render_block_extent()).get_center()
	b.position = a.global_position - center
	assert_eq(sm._unit_at(a.global_position, 0), a,
			"the body under the cursor wins over another unit's overlapping flag")


func test_unit_at_flag_click_respects_team() -> void:
	var sm := _sm()
	var enemy := _unit()
	enemy.team = 1
	enemy.position = Vector2(700, 200)
	var flag_world: Vector2 = enemy.global_position \
			+ UnitSprites.standard_bounds(enemy.render_block_extent()).get_center()
	assert_null(sm._unit_at(flag_world, 0),
			"a team-0 query ignores an enemy's flag (team filter still applies)")
	assert_eq(sm._unit_at(flag_world, 1), enemy,
			"a team-1 query resolves the same flag to the enemy")


func test_unit_at_selects_unit_by_clicking_soldier_glyph_outside_center_radius() -> void:
	var sm := _sm()
	var u := _seeded_unit(0)
	u.position = Vector2(500, 500)
	u.seed_sim_soldiers()
	var poses: PackedVector2Array = u.soldier_world_positions()
	assert_gt(poses.size(), 0, "unit has simulated soldiers")
	var flank_soldier_pos: Vector2 = poses[0]
	var body_pick: float = UnitScript.RADIUS + SelectionManagerScript.BODY_PICK_PAD
	assert_gt(flank_soldier_pos.distance_to(u.global_position), body_pick,
			"soldier on flank sits outside the commander center pick radius")
	assert_eq(sm._unit_at(flank_soldier_pos, 0), u,
			"clicking a soldier glyph selects the unit")


func test_unit_at_selects_enemy_soldier_glyph_for_attack_targeting() -> void:
	var sm := _sm()
	var enemy := _seeded_unit(1)
	enemy.position = Vector2(700, 500)
	enemy.seed_sim_soldiers()
	var poses: PackedVector2Array = enemy.soldier_world_positions()
	assert_gt(poses.size(), 0, "enemy has simulated soldiers")
	var flank_soldier_pos: Vector2 = poses[0]
	var body_pick: float = UnitScript.RADIUS + SelectionManagerScript.BODY_PICK_PAD
	assert_gt(flank_soldier_pos.distance_to(enemy.global_position), body_pick,
			"enemy flank soldier sits outside the commander center pick radius")
	assert_eq(sm._unit_at(flank_soldier_pos, 1, true), enemy,
			"clicking an enemy soldier glyph resolves the enemy unit for an attack order")


func test_finish_right_button_on_enemy_soldier_issues_attack_order() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var friend := _seeded_unit(0)
	friend.uid = 101
	friend.position = Vector2(200, 200)
	var enemy := _seeded_unit(1)
	enemy.uid = 202
	enemy.position = Vector2(500, 500)
	enemy.seed_sim_soldiers()
	sm._selected = [friend]
	var poses: PackedVector2Array = enemy.soldier_world_positions()
	var flank_soldier_pos: Vector2 = poses[0]
	sm._finish_right_button(flank_soldier_pos, false)
	assert_gt(b._pending_orders.size(), 0, "an order was recorded")
	var cmd: Dictionary = b._pending_orders[-1]
	assert_eq(int(cmd["target"]), enemy.uid,
			"right-clicking enemy soldier targets the enemy uid instead of open-ground move")


func test_finish_selection_box_select_selects_unit_when_box_encloses_only_flank_soldiers() -> void:
	var sm := _sm()
	var u := _seeded_unit(0)
	u.position = Vector2(500, 500)
	u.seed_sim_soldiers()
	var poses: PackedVector2Array = u.soldier_world_positions()
	var flank_soldier_pos: Vector2 = poses[0]
	var r: float = u.soldier_body_radius()
	var box := Rect2(flank_soldier_pos - Vector2(r, r), Vector2(2.0 * r, 2.0 * r))
	assert_false(box.has_point(u.global_position),
			"drag box on flank does not enclose unit.global_position")
	sm._drag_start = box.position
	sm._drag_cur = box.position + box.size
	sm._finish_selection()
	assert_true(sm._selected.has(u),
			"box enclosing flank soldiers selects the unit")


# --- all-teams control --------------------------------------------------------

func test_is_own_team_defaults_to_team_zero_only() -> void:
	var sm := _sm()
	assert_true(sm._is_own_team(0), "team 0 is always the player's own")
	assert_false(sm._is_own_team(1), "team 1 isn't controllable outside all-teams control")


func test_is_own_team_relaxes_under_all_teams_control() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	b.all_teams_control = true
	sm._battle = b
	assert_true(sm._is_own_team(1), "every team is controllable once all-teams control is active")


func test_unit_at_team_any_own_ignores_team1_outside_all_teams_control() -> void:
	var sm := _sm()
	var enemy := _unit()
	enemy.team = 1
	enemy.position = Vector2(700, 200)
	assert_null(sm._unit_at(enemy.global_position, SelectionManagerScript.TEAM_ANY_OWN),
			"TEAM_ANY_OWN stays team-0-only outside all-teams control")


func test_unit_at_team_any_own_selects_across_teams_under_all_teams_control() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	b.all_teams_control = true
	sm._battle = b
	var enemy := _unit()
	enemy.team = 1
	enemy.position = Vector2(700, 200)
	assert_eq(sm._unit_at(enemy.global_position, SelectionManagerScript.TEAM_ANY_OWN), enemy,
			"a non-zero-team unit becomes selectable once all-teams control is active")


func test_enemy_team_defaults_to_team1() -> void:
	var sm := _sm()
	assert_eq(sm._enemy_team(), 1, "outside all-teams control the enemy is always team 1")
	assert_eq(sm._friend_team(), 0, "and the friend team is always team 0")


func test_enemy_team_flips_relative_to_the_selection_under_all_teams_control() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	b.all_teams_control = true
	sm._battle = b
	var t1_unit := _unit()
	t1_unit.team = 1
	sm._select(t1_unit)
	assert_eq(sm._enemy_team(), 0,
			"a selected team-1 unit's 'enemy' is team 0, so right-click can order it to attack team 0")
	assert_eq(sm._friend_team(), 1, "and its own team is the 'friend' team for relief/move resolution")


func test_enemy_team_falls_back_to_team1_under_all_teams_control_with_no_selection() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	b.all_teams_control = true
	sm._battle = b
	assert_eq(sm._enemy_team(), 1,
			"with nothing selected there's no team to flip relative to, so it falls back to team 1")


func test_finish_selection_box_select_only_includes_own_team_units() -> void:
	var sm := _sm()
	var friend := _unit()
	friend.team = 0
	friend.position = Vector2(100, 100)
	var enemy := _unit()
	enemy.team = 1
	enemy.position = Vector2(150, 100)
	sm._drag_start = Vector2.ZERO
	sm._drag_cur = Vector2(300, 300)   # box covers both units; well over CLICK_THRESHOLD
	sm._finish_selection()
	assert_true(sm._selected.has(friend), "an own-team unit inside the drag box is selected")
	assert_false(sm._selected.has(enemy),
			"an enemy unit inside the same drag box is skipped outside all-teams control")


func test_select_same_type_only_includes_own_team_units() -> void:
	var sm := _sm()
	var proto := _unit()
	proto.team = 0
	var same_type_enemy := _unit()
	same_type_enemy.team = 1
	sm._select_same_type(proto)
	assert_true(sm._selected.has(proto), "the prototype's own unit is selected")
	assert_false(sm._selected.has(same_type_enemy),
			"a same-type enemy unit is skipped outside all-teams control")


func _seeded_unit(team: int) -> Unit:
	var u := _unit()
	u.team = team
	u.max_soldiers = 60
	u.facing = Vector2.DOWN
	u.seed_sim_soldiers()   # required by _can_drill() for conversio/quarter_turn
	return u


## A manager with a battle that knows the units in its selection by uid.
func _sm_with(units: Array) -> Node2D:
	var sm := _sm()
	sm._battle = BattleScript.new()
	autofree(sm._battle)
	for i in units.size():
		units[i].uid = 50 + i
		sm._battle._by_uid[units[i].uid] = units[i]
	sm._selected = units
	return sm


func test_a_turn_in_place_only_turns_own_team_units_and_is_recorded() -> void:
	for turn in [["V", Order.Type.ABOUT_FACE, 2], ["Q", Order.Type.QUARTER_TURN, -1],
			["E", Order.Type.QUARTER_TURN, 1]]:
		var friend := _seeded_unit(0)
		var enemy := _seeded_unit(1)
		var sm := _sm_with([friend, enemy])
		sm._dispatch_key(_key_event(OS.find_keycode_from_string(turn[0])))
		assert_eq(friend.current_order.type, turn[1], "the own-team unit received the drill")
		assert_null(enemy.current_order,
				"an enemy unit in the selection is skipped outside all-teams control")
		var given: Dictionary = sm._battle._pending_orders[0]
		assert_eq(given["target"], BattleScript.ORDER_TURN_IN_PLACE)
		assert_eq(given["x"], float(turn[2]), turn[0])
		assert_eq(given["units"], [50], "and it stands in the record for him alone")


func test_a_turn_in_place_is_not_given_in_playback_or_to_nobody() -> void:
	var sm := _sm_with([_seeded_unit(1)])
	sm._issue_turn_in_place(BattleScript.TurnInPlace.ABOUT)
	assert_true(sm._battle._pending_orders.is_empty(), "no unit of his own is selected")
	sm = _sm_with([_seeded_unit(0)])
	var prev_mode = Replay.mode
	Replay.mode = Replay.Mode.PLAYBACK
	sm._issue_turn_in_place(BattleScript.TurnInPlace.ABOUT)
	sm._battle.enqueue_turn_in_place([50], BattleScript.TurnInPlace.ABOUT)
	Replay.mode = prev_mode
	assert_true(sm._battle._pending_orders.is_empty(), "nothing is recorded during playback")


## A countermarch goes through the
## recorded Battle.enqueue_countermarch path -- see _issue_countermarch's own doc -- so this
## needs a real Battle double registering both units by uid, the same setup the dispatch_key
## resize/explicatio tests above use.
func test_issue_countermarch_only_turns_own_team_units() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var friend := _seeded_unit(0)
	friend.set_formation(Unit.FORMATION_LOOSE)   # open order: the countermarch arms at once
	friend.uid = 30
	b._by_uid[30] = friend
	var enemy := _seeded_unit(1)
	enemy.uid = 31
	b._by_uid[31] = enemy
	sm._selected = [friend, enemy]
	sm._issue_countermarch(Unit.CountermarchVariant.MACEDONIAN)
	assert_eq(friend.countermarch_variant(), Unit.CountermarchVariant.MACEDONIAN,
			"the own-team unit received the countermarch")
	assert_eq(enemy.countermarch_variant(), -1,
			"an enemy unit in the selection is skipped outside all-teams control")


func test_issue_countermarch_noops_during_playback() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _seeded_unit(0)
	u.uid = 35
	b._by_uid[35] = u
	sm._selected = [u]
	var prev_mode = Replay.mode
	Replay.mode = Replay.Mode.PLAYBACK
	sm._issue_countermarch(Unit.CountermarchVariant.MACEDONIAN)
	Replay.mode = prev_mode
	assert_eq(u.countermarch_variant(), -1, "no countermarch issued during playback")
	assert_true(b._pending_orders.is_empty(), "no command queued during playback")


func test_issue_countermarch_noops_with_no_own_team_units_selected() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var enemy := _seeded_unit(1)
	enemy.uid = 36
	b._by_uid[36] = enemy
	sm._selected = [enemy]
	sm._issue_countermarch(Unit.CountermarchVariant.MACEDONIAN)
	assert_eq(enemy.countermarch_variant(), -1, "an all-enemy selection issues nothing")
	assert_true(b._pending_orders.is_empty(), "no command queued for an empty own-team uid list")


## Same shape as the countermarch guard tests above, for _issue_disengage's own two early
## returns (SelectionManager's copy of the playback/empty-selection guard every recorded
## order respects -- Battle.enqueue_disengage's OWN internal copies of the same two guards
## are covered directly in test_disengage_maneuver.gd, since this method's playback check
## short-circuits before ever reaching them).
func test_issue_disengage_noops_during_playback() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _seeded_unit(0)
	u.uid = 40
	b._by_uid[40] = u
	sm._selected = [u]
	var prev_mode = Replay.mode
	Replay.mode = Replay.Mode.PLAYBACK
	sm._issue_disengage()
	Replay.mode = prev_mode
	assert_null(u.current_order, "no disengage order issued during playback")
	assert_true(b._pending_orders.is_empty(), "no command queued during playback")


func test_issue_disengage_noops_with_no_own_team_units_selected() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var enemy := _seeded_unit(1)
	enemy.uid = 41
	b._by_uid[41] = enemy
	sm._selected = [enemy]
	sm._issue_disengage()
	assert_null(enemy.current_order, "an all-enemy selection issues nothing")
	assert_true(b._pending_orders.is_empty(), "no command queued for an empty own-team uid list")


func test_issue_disengage_with_sacrifice_noops_during_playback() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _seeded_unit(0)
	u.uid = 40
	b._by_uid[40] = u
	sm._selected = [u]
	var prev_mode = Replay.mode
	Replay.mode = Replay.Mode.PLAYBACK
	sm._issue_disengage_with_sacrifice()
	Replay.mode = prev_mode
	assert_null(u.current_order, "no disengage_with_sacrifice order issued during playback")
	assert_true(b._pending_orders.is_empty(), "no command queued during playback")


func test_issue_disengage_with_sacrifice_noops_with_no_own_team_units_selected() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var enemy := _seeded_unit(1)
	enemy.uid = 41
	b._by_uid[41] = enemy
	sm._selected = [enemy]
	sm._issue_disengage_with_sacrifice()
	assert_null(enemy.current_order, "an all-enemy selection issues nothing")
	assert_true(b._pending_orders.is_empty(), "no command queued for an empty own-team uid list")


func test_issue_disengage_with_sacrifice_enqueues_command_for_selected_units() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	# Applying the order now spawns a rearguard sub-unit, which needs a real Units
	# container to add itself to -- a bare, tree-detached Battle never runs _ready() to
	# resolve @onready var _units: Node2D = $Units, so set it directly.
	b._units = Node2D.new()
	autofree(b._units)
	sm._battle = b
	var u := _seeded_unit(0)
	u.uid = 42
	u.state = Unit.State.FIGHTING
	b._by_uid[42] = u
	sm._selected = [u]
	sm._issue_disengage_with_sacrifice()
	assert_eq(b._pending_orders.size(), 1, "queues one command")
	assert_eq(b._pending_orders[0]["target"], BattleScript.ORDER_DISENGAGE_SACRIFICE)


func test_dispatch_key_shift_v_issues_choral_countermarch() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _seeded_unit(0)
	u.set_formation(Unit.FORMATION_LOOSE)   # open order: the countermarch arms at once
	u.uid = 32
	b._by_uid[32] = u
	sm._select(u)
	assert_true(sm._dispatch_key(_key_event(KEY_V, false, true)), "Shift+V is a handled hotkey")
	assert_eq(u.countermarch_variant(), Unit.CountermarchVariant.CHORAL)


func test_dispatch_key_ctrl_v_issues_macedonian_countermarch() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _seeded_unit(0)
	u.set_formation(Unit.FORMATION_LOOSE)   # open order: the countermarch arms at once
	u.uid = 33
	b._by_uid[33] = u
	sm._select(u)
	assert_true(sm._dispatch_key(_key_event(KEY_V, true)), "Ctrl+V is a handled hotkey")
	assert_eq(u.countermarch_variant(), Unit.CountermarchVariant.MACEDONIAN)


func test_dispatch_key_ctrl_shift_v_issues_laconian_countermarch() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _seeded_unit(0)
	u.set_formation(Unit.FORMATION_LOOSE)   # open order: the countermarch arms at once
	u.uid = 34
	b._by_uid[34] = u
	sm._select(u)
	assert_true(sm._dispatch_key(_key_event(KEY_V, true, true)), "Ctrl+Shift+V is a handled hotkey")
	assert_eq(u.countermarch_variant(), Unit.CountermarchVariant.LACONIAN)


func test_dispatch_key_shift_q_issues_turn_explicatio_left() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _seeded_unit(0)
	u.uid = 42
	b._by_uid[42] = u
	sm._select(u)
	assert_true(sm._dispatch_key(_key_event(KEY_Q, false, true)), "Shift+Q is a handled hotkey")
	assert_eq(u.current_order.type, Order.Type.COMBO, "the turn -> explicatio combo armed")
	assert_true(u.active_leaf().turn_target.is_equal_approx(Vector2.DOWN.rotated(-PI * 0.5)),
			"Shift+Q turns left, same side as the plain Q drill")


func test_dispatch_key_shift_e_issues_turn_explicatio_right() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _seeded_unit(0)
	u.uid = 43
	b._by_uid[43] = u
	sm._select(u)
	assert_true(sm._dispatch_key(_key_event(KEY_E, false, true)), "Shift+E is a handled hotkey")
	assert_eq(u.current_order.type, Order.Type.COMBO, "the turn -> explicatio combo armed")
	assert_true(u.active_leaf().turn_target.is_equal_approx(Vector2.DOWN.rotated(PI * 0.5)),
			"Shift+E turns right, same side as the plain E drill")


## The turn -> explicatio combo goes through the recorded Battle.enqueue_turn_explicatio path -- see
## _issue_turn_explicatio's own doc -- so this needs a real Battle double registering both
## units by uid, the same setup the countermarch tests above use.
func test_issue_turn_explicatio_only_turns_own_team_units() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var friend := _seeded_unit(0)
	friend.uid = 37
	b._by_uid[37] = friend
	var enemy := _seeded_unit(1)
	enemy.uid = 38
	b._by_uid[38] = enemy
	sm._selected = [friend, enemy]
	sm._issue_turn_explicatio(1)
	assert_eq(friend.current_order.type, Order.Type.COMBO,
			"the own-team unit received the turn -> explicatio combo")
	assert_null(enemy.current_order,
			"an enemy unit in the selection is skipped outside all-teams control")


## Shift+Q/E under REFUSE says nothing at the key press: whether the widen after the turn is the
## close-order drill depends on the shape the turn leaves, so the refusal is said where the unit
## decides it (Unit.drill_refused, said by Battle), not predicted here from the shape before
## the turn. The combo is issued as usual.
func test_issue_turn_explicatio_under_refuse_says_nothing_at_the_key_press() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var hud := _StubPanelHud.new()
	sm._hud = hud
	b._hud = hud
	var u := _seeded_unit(0)
	u.uid = 43
	b._by_uid[43] = u
	sm._selected = [u]
	assert_true(u.drill_in_close_order(1),
			"precondition: before the turn its own widen would be the close-order drill")
	sm.close_order = CloseOrderDrill.Reading.REFUSE
	sm._issue_turn_explicatio(1)
	assert_eq(u.current_order.type, Order.Type.COMBO, "the turn -> explicatio combo is issued")
	assert_eq(hud.messages, [], "nothing is said refused at the key press")


func test_issue_turn_explicatio_noops_during_playback() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _seeded_unit(0)
	u.uid = 39
	b._by_uid[39] = u
	sm._selected = [u]
	var prev_mode = Replay.mode
	Replay.mode = Replay.Mode.PLAYBACK
	sm._issue_turn_explicatio(1)
	Replay.mode = prev_mode
	assert_null(u.current_order, "no combo issued during playback")
	assert_true(b._pending_orders.is_empty(), "no command queued during playback")


func test_issue_turn_explicatio_noops_with_no_own_team_units_selected() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var enemy := _seeded_unit(1)
	enemy.uid = 41
	b._by_uid[41] = enemy
	sm._selected = [enemy]
	sm._issue_turn_explicatio(1)
	assert_null(enemy.current_order, "an all-enemy selection issues nothing")
	assert_true(b._pending_orders.is_empty(), "no command queued for an empty own-team uid list")


func test_issue_form_up_routes_a_recorded_order() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _unit()
	u.uid = 11
	u.max_soldiers = 120
	u.position = Vector2(0, 100)
	b._by_uid[11] = u
	sm._select(u)
	sm._issue_form_up(Vector2(400, 500), Vector2(540, 500))   # 140 px wide line
	assert_eq(u.active_leaf().target_pos, Vector2(470, 500), "deploys at the flank-line midpoint")
	assert_true(b._pending_orders[-1].has("face"), "routed as a recorded form-up order")


# --- multi-click move gait (walk/jog/run/sprint) -------------------------

func test_gait_from_click_count_maps_counts_to_gaits() -> void:
	var sm := _sm()
	assert_eq(sm._gait_from_click_count(1), BattleScript.Gait.WALK, "a single click walks")
	assert_eq(sm._gait_from_click_count(2), BattleScript.Gait.JOG, "a double click jogs")
	assert_eq(sm._gait_from_click_count(3), BattleScript.Gait.RUN, "a triple click runs")
	assert_eq(sm._gait_from_click_count(4), BattleScript.Gait.SPRINT, "a quadruple click sprints")
	assert_eq(sm._gait_from_click_count(9), BattleScript.Gait.SPRINT, "any further click stays at sprint")


func test_gait_from_click_count_append_always_runs() -> void:
	var sm := _sm()
	assert_eq(sm._gait_from_click_count(1, true), BattleScript.Gait.RUN,
			"an appended waypoint runs even on the first click")
	assert_eq(sm._gait_from_click_count(4, true), BattleScript.Gait.RUN,
			"an appended waypoint stays at run regardless of click count")


func test_finish_right_button_first_click_orders_a_walk() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _unit()
	u.uid = 21
	sm._select(u)
	sm._finish_right_button(Vector2(300, 300), false)
	assert_eq(int(b._pending_orders[-1]["gait"]), BattleScript.Gait.WALK,
			"a single right-click orders a walk")


func test_finish_right_button_click_combo_escalates_the_gait() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _unit()
	u.uid = 22
	sm._select(u)
	var dest := Vector2(300, 300)
	sm._finish_right_button(dest, false)
	assert_eq(int(b._pending_orders[-1]["gait"]), BattleScript.Gait.WALK, "1st click walks")
	sm._finish_right_button(dest, false)
	assert_eq(int(b._pending_orders[-1]["gait"]), BattleScript.Gait.JOG,
			"a 2nd click on the same spot jogs")
	sm._finish_right_button(dest, false)
	assert_eq(int(b._pending_orders[-1]["gait"]), BattleScript.Gait.RUN, "a 3rd click runs")
	sm._finish_right_button(dest, false)
	assert_eq(int(b._pending_orders[-1]["gait"]), BattleScript.Gait.SPRINT, "a 4th click sprints")
	sm._finish_right_button(dest, false)
	assert_eq(int(b._pending_orders[-1]["gait"]), BattleScript.Gait.SPRINT,
			"a 5th click stays at sprint")


func test_finish_right_button_combo_resets_once_the_window_expires() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _unit()
	u.uid = 23
	sm._select(u)
	var dest := Vector2(300, 300)
	sm._finish_right_button(dest, false)
	sm._finish_right_button(dest, false)
	assert_eq(int(b._pending_orders[-1]["gait"]), BattleScript.Gait.JOG, "2 clicks in a row jog")
	sm._last_right_click_ms -= (sm._click_combo_window_ms + 1)
	sm._finish_right_button(dest, false)
	assert_eq(int(b._pending_orders[-1]["gait"]), BattleScript.Gait.WALK,
			"a click after the combo window expires restarts the count at walk")


func test_finish_right_button_combo_resets_on_a_different_destination() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _unit()
	u.uid = 24
	sm._select(u)
	sm._finish_right_button(Vector2(300, 300), false)
	sm._finish_right_button(Vector2(300, 300), false)
	assert_eq(int(b._pending_orders[-1]["gait"]), BattleScript.Gait.JOG,
			"2 clicks on the same spot jog")
	sm._finish_right_button(Vector2(900, 900), false)
	assert_eq(int(b._pending_orders[-1]["gait"]), BattleScript.Gait.WALK,
			"a click on a different destination restarts the count at walk")


func test_finish_right_button_resets_the_click_count_after_a_drag() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _unit()
	u.uid = 25
	sm._select(u)
	sm._click_count = 3
	sm._rmb_dragging = true
	sm._rmb_start = Vector2(300, 300)
	sm._finish_right_button(Vector2(500, 300), false)   # wide enough to form up
	assert_eq(sm._click_count, 0, "a form-up drag resets the click count")


# --- multi-unit drag-to-form-up -------------------------

const EQUAL_DEPTH := SelectionManagerScript.FormUpDist.EQUAL_DEPTH
const EQUAL_WIDTH := SelectionManagerScript.FormUpDist.EQUAL_WIDTH
const EQUAL_DEPTH_SPACE := SelectionManagerScript.FormUpDist.EQUAL_DEPTH_SPACE
const EQUAL_WIDTH_COUNT := SelectionManagerScript.FormUpDist.EQUAL_WIDTH_COUNT
const CHECKERBOARD := SelectionManagerScript.FormUpDist.CHECKERBOARD
const ECHELON_RIGHT := SelectionManagerScript.FormUpDist.ECHELON_RIGHT
const ECHELON_LEFT := SelectionManagerScript.FormUpDist.ECHELON_LEFT
const COMPANY_COLUMNS := SelectionManagerScript.FormUpDist.COMPANY_COLUMNS


func test_form_up_equal_depth_gives_units_the_same_rank_depth() -> void:
	# Equal-depth (count basis): a bigger unit gets MORE files than a smaller one, but both
	# deploy at (about) the same number of ranks — the uniform battle-line look.
	var sm := _sm()
	var big := _unit()
	big.max_soldiers = 200
	var small := _unit()
	small.max_soldiers = 100
	var slices: Array = sm._form_up_slices([big, small], Vector2(0, 0), Vector2(400, 0), EQUAL_DEPTH)
	assert_eq(slices.size(), 2, "one slice per unit")
	assert_lt(slices[0]["center"].x, slices[1]["center"].x, "slice centres run left to right")
	assert_gt(slices[0]["files"], slices[1]["files"], "the bigger unit deploys more files (wider)")
	var depth_big: int = int(ceil(200.0 / float(slices[0]["files"])))
	var depth_small: int = int(ceil(100.0 / float(slices[1]["files"])))
	assert_almost_eq(float(depth_big), float(depth_small), 1.0,
			"both units form up to within one rank of the same depth")


func test_form_up_equal_depth_uses_average_spacing_for_a_mixed_formation_group() -> void:
	# A mixed-density group (one TIGHT, one LOOSE) shares a pitch based on the AVERAGE
	# spacing_scale across both units, not just the first-selected unit's. Regression
	# test: previously `_files_for_mode` always borrowed units[0]'s spacing_scale, so
	# swapping selection order changed the resulting file counts even though the units
	# and the drag span didn't change.
	var sm := _sm()
	var tight := _unit()
	tight.max_soldiers = 100
	tight.set_formation(UnitScript.FORMATION_TIGHT)
	var loose := _unit()
	loose.max_soldiers = 100
	loose.set_formation(UnitScript.FORMATION_LOOSE)
	assert_ne(tight.spacing_scale, loose.spacing_scale,
			"the two units must actually differ in density for this test to mean anything")

	var slices_tight_first: Array = sm._form_up_slices(
			[tight, loose], Vector2(0, 0), Vector2(400, 0), EQUAL_DEPTH)
	var slices_loose_first: Array = sm._form_up_slices(
			[loose, tight], Vector2(0, 0), Vector2(400, 0), EQUAL_DEPTH)

	# Selection order must not change the file counts -- both orderings solve from the
	# same (order-independent) average spacing.
	assert_eq(int(slices_tight_first[0]["files"]), int(slices_loose_first[1]["files"]),
			"the tight unit's file count is the same regardless of selection order")
	assert_eq(int(slices_tight_first[1]["files"]), int(slices_loose_first[0]["files"]),
			"the loose unit's file count is the same regardless of selection order")


func test_form_up_slices_use_each_units_own_pitch_so_blocks_cannot_overlap() -> void:
	# Slice layout must budget each unit's REAL footprint (its own spacing_scale), not the
	# density-blind NORMAL pitch -- otherwise a loose unit's slice is half its formed-up
	# width and its block overflows into the neighbour's on deployment.
	var sm := _sm()
	var loose := _unit()
	loose.max_soldiers = 60
	loose.set_formation(UnitScript.FORMATION_LOOSE)
	var tight := _unit()
	tight.max_soldiers = 60
	tight.set_formation(UnitScript.FORMATION_TIGHT)

	var slices: Array = sm._form_up_slices(
			[loose, tight], Vector2(0, 0), Vector2(500, 0), EQUAL_DEPTH)
	# Each slice's claimed edge: centre +/- half its unit's REAL width, computed here from
	# first principles (NOT via the helper under test) so a density-blind layout can't
	# also shrink the expectation.
	var loose_right: float = slices[0]["center"].x + float(int(slices[0]["files"]) - 1) \
			* 0.5 * UnitScript.FORMATION_SPACING * loose.spacing_scale
	var tight_left: float = slices[1]["center"].x - float(int(slices[1]["files"]) - 1) \
			* 0.5 * UnitScript.FORMATION_SPACING * tight.spacing_scale
	assert_lt(loose_right, tight_left,
			"adjacent slices leave a real gap between the units' actual formed-up footprints")


func test_slice_width_scales_with_the_units_own_spacing() -> void:
	var sm := _sm()
	var u := _unit()
	u.set_formation(UnitScript.FORMATION_LOOSE)
	var files: int = 9
	assert_almost_eq(sm._slice_width(u, files),
			float(files - 1) * UnitScript.FORMATION_SPACING * u.spacing_scale, 0.01,
			"a slice budgets the unit's real grid pitch, spacing_scale included")


func test_form_up_equal_width_gives_units_the_same_frontage() -> void:
	# Equal-width (space basis): same files for equal-line-share regardless of size, so a big
	# and a small unit get the same frontage (the small one just ends up deeper).
	var sm := _sm()
	var big := _unit()
	big.max_soldiers = 200
	var small := _unit()
	small.max_soldiers = 100
	var slices: Array = sm._form_up_slices([big, small], Vector2(0, 0), Vector2(400, 0), EQUAL_WIDTH)
	assert_eq(slices[0]["files"], slices[1]["files"],
			"equal width gives both units the same frontage")


func test_form_up_equal_width_count_gives_units_the_same_file_count() -> void:
	# Equal-width, count basis: every unit gets the same FILE count directly (the mode
	# EQUAL_WIDTH's space basis is measured against) -- for a same-density group the two
	# coincide (see test_form_up_equal_width_count_matches_equal_width_for_a_same_density_group).
	var sm := _sm()
	var big := _unit()
	big.max_soldiers = 200
	var small := _unit()
	small.max_soldiers = 100
	var slices: Array = sm._form_up_slices(
			[big, small], Vector2(0, 0), Vector2(400, 0), EQUAL_WIDTH_COUNT)
	assert_eq(slices[0]["files"], slices[1]["files"],
			"equal-width-count gives both units the same file count")


func test_form_up_equal_width_count_matches_equal_width_for_a_same_density_group() -> void:
	# The space and count bases of a dimension coincide whenever every unit in the drag
	# shares one spacing_scale -- both derive the same shared file count from the same
	# usable span, just via different search shapes.
	var sm := _sm()
	var big := _unit()
	big.max_soldiers = 200
	var small := _unit()
	small.max_soldiers = 100
	var space_slices: Array = sm._form_up_slices(
			[big, small], Vector2(0, 0), Vector2(400, 0), EQUAL_WIDTH)
	var count_slices: Array = sm._form_up_slices(
			[big, small], Vector2(0, 0), Vector2(400, 0), EQUAL_WIDTH_COUNT)
	assert_eq(int(space_slices[0]["files"]), int(count_slices[0]["files"]),
			"same-density group: equal-width and equal-width-count agree (big unit)")
	assert_eq(int(space_slices[1]["files"]), int(count_slices[1]["files"]),
			"same-density group: equal-width and equal-width-count agree (small unit)")


func test_form_up_equal_width_count_differs_for_a_mixed_density_group() -> void:
	# The count basis holds file count equal (so a TIGHT unit's slice is physically narrower
	# than a LOOSE unit's at the same count); the space basis (EQUAL_WIDTH) instead holds
	# frontage equal, giving them DIFFERENT file counts. Confirms the two bases are genuinely
	# distinct for a mixed group, not just differently-named aliases of the same math.
	var sm := _sm()
	var tight := _unit()
	tight.max_soldiers = 100
	tight.set_formation(UnitScript.FORMATION_TIGHT)
	var loose := _unit()
	loose.max_soldiers = 100
	loose.set_formation(UnitScript.FORMATION_LOOSE)
	assert_ne(tight.spacing_scale, loose.spacing_scale,
			"the two units must actually differ in density for this test to mean anything")
	var slices: Array = sm._form_up_slices(
			[tight, loose], Vector2(0, 0), Vector2(400, 0), EQUAL_WIDTH_COUNT)
	assert_eq(int(slices[0]["files"]), int(slices[1]["files"]),
			"equal-width-count holds file count equal even across densities")


func test_form_up_equal_depth_space_gives_units_the_same_physical_depth() -> void:
	# Equal-depth (space basis, the default): a TIGHT unit packs more ranks into the same
	# physical depth than a LOOSE one, so their RANK COUNTS differ even though their physical
	# depths agree -- the opposite of EQUAL_DEPTH's own count-basis test above.
	var sm := _sm()
	var tight := _unit()
	tight.max_soldiers = 100
	tight.set_formation(UnitScript.FORMATION_TIGHT)
	var loose := _unit()
	loose.max_soldiers = 100
	loose.set_formation(UnitScript.FORMATION_LOOSE)
	assert_ne(tight.spacing_scale, loose.spacing_scale,
			"the two units must actually differ in density for this test to mean anything")
	var slices: Array = sm._form_up_slices(
			[tight, loose], Vector2(0, 0), Vector2(400, 0), EQUAL_DEPTH_SPACE)
	var ranks_tight: int = int(ceil(100.0 / float(slices[0]["files"])))
	var ranks_loose: int = int(ceil(100.0 / float(slices[1]["files"])))
	var depth_tight: float = float(ranks_tight - 1) * UnitScript.FORMATION_SPACING * tight.spacing_scale
	var depth_loose: float = float(ranks_loose - 1) * UnitScript.FORMATION_SPACING * loose.spacing_scale
	assert_ne(ranks_tight, ranks_loose,
			"physically-equal depth gives the tighter unit MORE ranks than the looser one")
	assert_almost_eq(depth_tight, depth_loose, UnitScript.FORMATION_SPACING * tight.spacing_scale,
			"both units form up to within one rank's worth of the same physical depth")


func test_form_up_equal_depth_space_matches_equal_depth_for_a_same_density_group() -> void:
	# For a same-density group the reference-depth conversion is the identity, so the space
	# and count bases of "equal depth" must produce IDENTICAL results.
	var sm := _sm()
	var big := _unit()
	big.max_soldiers = 200
	var small := _unit()
	small.max_soldiers = 100
	var count_slices: Array = sm._form_up_slices(
			[big, small], Vector2(0, 0), Vector2(400, 0), EQUAL_DEPTH)
	var space_slices: Array = sm._form_up_slices(
			[big, small], Vector2(0, 0), Vector2(400, 0), EQUAL_DEPTH_SPACE)
	assert_eq(int(count_slices[0]["files"]), int(space_slices[0]["files"]),
			"same-density group: equal-depth and equal-depth-space agree (big unit)")
	assert_eq(int(count_slices[1]["files"]), int(space_slices[1]["files"]),
			"same-density group: equal-depth and equal-depth-space agree (small unit)")


func test_form_up_equal_depth_space_reads_the_rank_axis_for_an_anisotropic_unit() -> void:
	# A cavalry-pitched unit (ranks three times deeper than a foot unit's) forming up
	# beside a foot unit under EQUAL_DEPTH_SPACE packs FEWER ranks (so more files)
	# into the same physical depth -- the conversion must read the rank axis. The
	# fixture holds the FILE pitch at the foot value to isolate the two axes.
	var sm := _sm()
	var foot := _unit()
	foot.max_soldiers = 100
	var horse := _unit()
	horse.max_soldiers = 100
	horse.rank_pitch = UnitScript.FORMATION_SPACING * 3.0
	var slices: Array = sm._form_up_slices(
			[foot, horse], Vector2(0, 0), Vector2(400, 0), EQUAL_DEPTH_SPACE)
	var ranks_foot: int = int(ceil(100.0 / float(slices[0]["files"])))
	var ranks_horse: int = int(ceil(100.0 / float(slices[1]["files"])))
	assert_gt(ranks_foot, ranks_horse,
			"the deep-ranked unit fits fewer ranks into the same physical depth")
	var depth_foot: float = float(ranks_foot - 1) * foot.rank_pitch_wu()
	var depth_horse: float = float(ranks_horse - 1) * horse.rank_pitch_wu()
	assert_almost_eq(depth_foot, depth_horse, horse.rank_pitch_wu(),
			"both units land within one deep rank of the same physical depth")


func test_form_up_equal_width_reads_the_file_axis_for_an_anisotropic_unit() -> void:
	# EQUAL_WIDTH gives each unit the same physical share of the drag; a unit with a
	# wide file pitch packs FEWER files into that share than a foot unit does.
	var sm := _sm()
	var foot := _unit()
	foot.max_soldiers = 100
	var horse := _unit()
	horse.max_soldiers = 100
	horse.file_pitch = UnitScript.FORMATION_SPACING * 2.0
	var slices: Array = sm._form_up_slices(
			[foot, horse], Vector2(0, 0), Vector2(400, 0), EQUAL_WIDTH)
	assert_gt(int(slices[0]["files"]), int(slices[1]["files"]),
			"the wide-filed unit fits fewer files into the same physical share")


func test_form_up_single_unit_slice_fills_the_whole_line() -> void:
	# One unit collapses to the old behaviour: no gap, slice centre at the line midpoint,
	# regardless of mode.
	var sm := _sm()
	var u := _unit()
	u.max_soldiers = 120
	# A lone unit fills the 140 px drag at its own live file pitch (Normal pyknosis
	# is 2x the Tight floor, so the same half-width holds fewer files).
	var want_files: int = UnitFormation.files_for_halfwidth(70.0, 120, u.file_pitch_wu())
	for mode in [EQUAL_DEPTH, EQUAL_WIDTH, EQUAL_DEPTH_SPACE, EQUAL_WIDTH_COUNT, CHECKERBOARD,
			ECHELON_RIGHT, ECHELON_LEFT, COMPANY_COLUMNS]:
		var slices: Array = sm._form_up_slices([u], Vector2(400, 500), Vector2(540, 500), mode)
		assert_eq(slices.size(), 1, "a lone unit is one slice")
		assert_almost_eq(slices[0]["center"].x, 470.0, 0.001, "centred on the line midpoint")
		assert_eq(slices[0]["center"].y, 500.0, "on the line")
		assert_eq(slices[0]["files"], want_files, "fills the line at the original single-unit frontage")


# --- checkerboard (quincunx) form-up, docs/acies-triplex-design.md ----------

func test_checkerboard_alternates_units_into_front_and_rear_rows() -> void:
	# Three units on a straight west-east drag: 1st and 3rd (by ordinal position) form the
	# front row, 2nd forms the rear row -- one slice per unit either way.
	var sm := _sm()
	var u1 := _unit()
	var u2 := _unit()
	var u3 := _unit()
	var slices: Array = sm._form_up_slices([u1, u2, u3], Vector2(0, 0), Vector2(600, 0), CHECKERBOARD)
	assert_eq(slices.size(), 3, "one slice per unit, front and rear together")
	var by_unit := {}
	for s in slices:
		by_unit[s["unit"]] = s
	assert_almost_eq(by_unit[u1]["center"].y, 0.0, 0.001, "1st unit (front row) stays on the drag line")
	assert_almost_eq(by_unit[u3]["center"].y, 0.0, 0.001, "3rd unit (front row) stays on the drag line")
	assert_gt(by_unit[u2]["center"].y, 1.0, "2nd unit (rear row) sits behind the drag line")


func test_checkerboard_rear_unit_sits_at_the_lateral_midpoint_of_the_front_gap() -> void:
	var sm := _sm()
	var u1 := _unit()
	var u2 := _unit()
	var u3 := _unit()
	var slices: Array = sm._form_up_slices([u1, u2, u3], Vector2(0, 0), Vector2(600, 0), CHECKERBOARD)
	var by_unit := {}
	for s in slices:
		by_unit[s["unit"]] = s
	var midpoint_x: float = (by_unit[u1]["center"].x + by_unit[u3]["center"].x) * 0.5
	assert_almost_eq(by_unit[u2]["center"].x, midpoint_x, 0.5,
			"the rear unit centres on the lateral midpoint between its two front neighbours")


func test_checkerboard_rear_offset_matches_the_line_gap_constant() -> void:
	# The drag runs due east (facing perpendicular, i.e. due south in world Y), so the rear
	# row's offset from the front row is exactly CHECKERBOARD_LINE_GAP along -facing.
	var sm := _sm()
	var u1 := _unit()
	var u2 := _unit()
	var slices: Array = sm._form_up_slices([u1, u2], Vector2(0, 0), Vector2(400, 0), CHECKERBOARD)
	var by_unit := {}
	for s in slices:
		by_unit[s["unit"]] = s
	assert_almost_eq(by_unit[u2]["center"].y, by_unit[u1]["center"].y
			+ SelectionManagerScript.CHECKERBOARD_LINE_GAP, 0.5,
			"rear row sits exactly CHECKERBOARD_LINE_GAP behind the front row")


func test_checkerboard_front_row_gap_is_wider_than_the_flat_multi_unit_gap() -> void:
	# The quincunx "gap ≈ own frontage" rule: two front-row neighbours end up farther apart
	# than the flat MULTI_FORM_UP_GAP two adjacent same-row units get in every other mode.
	var sm := _sm()
	var u1 := _unit()
	u1.max_soldiers = 120
	var u2 := _unit()
	u2.max_soldiers = 120
	var u3 := _unit()
	u3.max_soldiers = 120
	var checkerboard: Array = sm._form_up_slices(
			[u1, u2, u3], Vector2(0, 0), Vector2(900, 0), CHECKERBOARD)
	var equal_depth_space: Array = sm._form_up_slices(
			[u1, u3], Vector2(0, 0), Vector2(900, 0), EQUAL_DEPTH_SPACE)
	var by_unit := {}
	for s in checkerboard:
		by_unit[s["unit"]] = s
	var checkerboard_gap: float = by_unit[u3]["center"].x - by_unit[u1]["center"].x
	var flat_gap: float = equal_depth_space[1]["center"].x - equal_depth_space[0]["center"].x
	assert_gt(checkerboard_gap, flat_gap,
			"checkerboard's front-row spacing is wider than the same two units get under a flat gap")


func test_checkerboard_extra_rear_unit_extends_past_the_last_front_slot() -> void:
	# Four units: front = [u1, u3] (2 units, 1 internal gap), rear = [u2, u4] (2 units) --
	# one more rear unit than front has gaps. u4 must land somewhere distinct from u2's
	# gap-midpoint slot, past the front row's own flank, not stacked on u2.
	var sm := _sm()
	var u1 := _unit()
	var u2 := _unit()
	var u3 := _unit()
	var u4 := _unit()
	var slices: Array = sm._form_up_slices(
			[u1, u2, u3, u4], Vector2(0, 0), Vector2(800, 0), CHECKERBOARD)
	assert_eq(slices.size(), 4, "one slice per unit")
	var by_unit := {}
	for s in slices:
		by_unit[s["unit"]] = s
	assert_gt(by_unit[u4]["center"].x, by_unit[u3]["center"].x,
			"the extra rear unit extends past the last front unit, not back onto an existing slot")
	assert_almost_eq(by_unit[u4]["center"].y, by_unit[u2]["center"].y, 0.001,
			"the extra rear unit stays on the same rear-row depth as the other rear unit")


# --- echelon / oblique order form-up ----------------------------------------
# Drag runs due east (0,0)->(600,0), same convention the checkerboard tests above use: facing
# perpendicular to the drag comes out pointing due "north" (negative world Y), so a unit that
# advances toward the facing direction ends up with a SMALLER (more negative) center.y than
# one that trails behind.

func test_echelon_right_leads_advances_the_right_flank() -> void:
	var sm := _sm()
	var u1 := _unit()
	var u2 := _unit()
	var u3 := _unit()
	var slices: Array = sm._form_up_slices([u1, u2, u3], Vector2(0, 0), Vector2(600, 0), ECHELON_RIGHT)
	assert_eq(slices.size(), 3, "one slice per unit")
	var by_unit := {}
	for s in slices:
		by_unit[s["unit"]] = s
	assert_lt(by_unit[u1]["center"].x, by_unit[u2]["center"].x, "slice centres run left to right")
	assert_lt(by_unit[u2]["center"].x, by_unit[u3]["center"].x, "slice centres run left to right")
	assert_gt(by_unit[u1]["center"].y, by_unit[u2]["center"].y,
			"the left (trailing) unit sits further back than the middle unit")
	assert_gt(by_unit[u2]["center"].y, by_unit[u3]["center"].y,
			"the middle unit sits further back than the right (leading) unit")


func test_echelon_left_mirrors_echelon_right() -> void:
	# ECHELON_LEFT is the same staggered diagonal with the leading flank flipped: whichever
	# depth offset the right flank got under ECHELON_RIGHT, the left flank gets under
	# ECHELON_LEFT, and vice versa.
	var sm := _sm()
	var u1 := _unit()
	var u2 := _unit()
	var u3 := _unit()
	var right: Array = sm._form_up_slices([u1, u2, u3], Vector2(0, 0), Vector2(600, 0), ECHELON_RIGHT)
	var left: Array = sm._form_up_slices([u1, u2, u3], Vector2(0, 0), Vector2(600, 0), ECHELON_LEFT)
	var by_unit_right := {}
	for s in right:
		by_unit_right[s["unit"]] = s
	var by_unit_left := {}
	for s in left:
		by_unit_left[s["unit"]] = s
	assert_almost_eq(by_unit_left[u1]["center"].y, by_unit_right[u3]["center"].y, 0.001,
			"the left flank's depth under ECHELON_LEFT matches the right flank's under ECHELON_RIGHT")
	assert_almost_eq(by_unit_left[u3]["center"].y, by_unit_right[u1]["center"].y, 0.001,
			"the right flank's depth under ECHELON_LEFT matches the left flank's under ECHELON_RIGHT")
	assert_almost_eq(by_unit_left[u2]["center"].y, by_unit_right[u2]["center"].y, 0.001,
			"the middle unit's depth is unchanged by which flank leads")


func test_echelon_step_matches_the_constant() -> void:
	# Exactly two units: the whole stagger reduces to a single ECHELON_STEP depth gap between
	# them, the same "pin the constant directly" pattern as
	# test_checkerboard_rear_offset_matches_the_line_gap_constant above.
	var sm := _sm()
	var u1 := _unit()
	var u2 := _unit()
	var slices: Array = sm._form_up_slices([u1, u2], Vector2(0, 0), Vector2(400, 0), ECHELON_RIGHT)
	var by_unit := {}
	for s in slices:
		by_unit[s["unit"]] = s
	assert_almost_eq(by_unit[u1]["center"].y, by_unit[u2]["center"].y
			+ SelectionManagerScript.ECHELON_STEP, 0.5,
			"the trailing unit sits exactly ECHELON_STEP behind the leading one")


func test_echelon_keeps_the_lateral_layout_and_file_counts_of_a_plain_line() -> void:
	# Echelon only changes DEPTH: the lateral (along-the-drag) position and file count of each
	# slice must match the plain EQUAL_DEPTH_SPACE line exactly -- it's the same layout, just
	# staggered forward/back.
	var sm := _sm()
	var big := _unit()
	big.max_soldiers = 200
	var small := _unit()
	small.max_soldiers = 100
	var plain: Array = sm._form_up_slices(
			[big, small], Vector2(0, 0), Vector2(400, 0), EQUAL_DEPTH_SPACE)
	var echelon: Array = sm._form_up_slices(
			[big, small], Vector2(0, 0), Vector2(400, 0), ECHELON_RIGHT)
	for i in range(2):
		assert_almost_eq(echelon[i]["center"].x, plain[i]["center"].x, 0.001,
				"echelon keeps the plain line's lateral (x) position")
		assert_eq(echelon[i]["files"], plain[i]["files"],
				"echelon keeps the plain line's per-unit file count")


func test_echelon_offsets_average_to_zero() -> void:
	# The stagger is centred on the drag line: it doesn't net advance or withdraw the whole
	# assembly, only spread it into a diagonal -- so the depth offsets relative to the plain
	# line must sum to (about) zero.
	var sm := _sm()
	var u1 := _unit()
	var u2 := _unit()
	var u3 := _unit()
	var u4 := _unit()
	var plain: Array = sm._form_up_slices(
			[u1, u2, u3, u4], Vector2(0, 0), Vector2(800, 0), EQUAL_DEPTH_SPACE)
	var echelon: Array = sm._form_up_slices(
			[u1, u2, u3, u4], Vector2(0, 0), Vector2(800, 0), ECHELON_RIGHT)
	var offset_sum: float = 0.0
	for i in range(4):
		offset_sum += echelon[i]["center"].y - plain[i]["center"].y
	assert_almost_eq(offset_sum, 0.0, 0.01, "the per-unit depth offsets sum to zero")


func test_order_units_for_line_sorts_by_field_position_by_default() -> void:
	# Two units selected right-to-left of where they sit; the default field-position ordering
	# puts the physically-left unit on the left flank regardless of selection order.
	var sm := _sm()
	var left_on_field := _unit()
	left_on_field.position = Vector2(50, 0)
	var right_on_field := _unit()
	right_on_field.position = Vector2(900, 0)
	# Selected right-first, so selection order is [right, left].
	var sel: Array = [right_on_field, left_on_field]
	var by_field: Array = sm._order_units_for_line(sel, Vector2(0, 0), Vector2(1000, 0), false)
	assert_eq(by_field[0], left_on_field, "field order puts the left-positioned unit on the left flank")
	var by_sel: Array = sm._order_units_for_line(sel, Vector2(0, 0), Vector2(1000, 0), true)
	assert_eq(by_sel[0], right_on_field, "selection order keeps the first-selected unit on the left")


# --- tray-grid form-up (2D deploy from the unit-card tray) -----------------

## HUD stand-in that only exposes get_unit_card_tray -- SelectionManager's _hud is untyped.
class _TrayHud:
	var tray

	func get_unit_card_tray():
		return tray


func _sm_with_tray_grid(grid: Array) -> Array:
	var sm := _sm()
	var tray := UnitCardTray.new()
	add_child_autofree(tray)
	tray.apply_grid(grid)
	var hud := _TrayHud.new()
	hud.tray = tray
	sm._hud = hud
	Settings._loading = true
	Settings.tray_row_order_placement = true
	Settings._loading = false
	return [sm, tray]


func test_tray_grid_deploy_puts_line_1_on_the_front_and_later_lines_behind() -> void:
	var front := _unit()
	front.max_soldiers = 80
	front.soldiers = 80
	var rear := _unit()
	rear.max_soldiers = 80
	rear.soldiers = 80
	var packed: Array = _sm_with_tray_grid([[front], [rear]])
	var sm = packed[0]
	sm._select(front)
	sm._select(rear)
	var slices: Array = sm._deploy_slices([front, rear], Vector2(0, 0), Vector2(400, 0), CHECKERBOARD)
	assert_eq(slices.size(), 2)
	var by_unit: Dictionary = {}
	for s in slices:
		by_unit[s["unit"]] = s
	# Left-to-right drag faces up; behind the line is +Y.
	assert_almost_eq(by_unit[front]["center"].y, 0.0, 0.01,
			"Line 1 (tray row 0) sits on the dragged front line")
	assert_gt(by_unit[rear]["center"].y, by_unit[front]["center"].y,
			"Line 2 sits behind the front rank, not in front of it")
	assert_almost_eq(by_unit[front]["center"].x, by_unit[rear]["center"].x, 0.01,
			"a single-column stack keeps the same lateral centre")


## Regression: _tray_grid_slices used to tag "line" with an index relative to the
## SELECTION's own bounding box (via _tray_occupied_bbox's min_row-relative loop), not the
## tray's absolute row -- so selecting a subset of tray rows that doesn't start at row 0
## silently retagged units to the wrong line (a tray-row-1 "reserve" unit came back tagged
## line 0, i.e. front line). Select only rows 1 and 2 of a 3-row tray and confirm the
## slices still carry their absolute tray rows.
func test_tray_grid_deploy_keeps_absolute_line_index_when_selection_skips_row_0() -> void:
	var top := _unit()
	top.max_soldiers = 80
	top.soldiers = 80
	var mid := _unit()
	mid.max_soldiers = 80
	mid.soldiers = 80
	var bottom := _unit()
	bottom.max_soldiers = 80
	bottom.soldiers = 80
	var packed: Array = _sm_with_tray_grid([[top], [mid], [bottom]])
	var sm = packed[0]
	# Only select tray rows 1 and 2 -- row 0 (top) is left out of the drag.
	sm._select(mid)
	sm._select(bottom)
	var slices: Array = sm._deploy_slices([mid, bottom], Vector2(0, 0), Vector2(400, 0), EQUAL_DEPTH)
	assert_eq(slices.size(), 2)
	var by_unit: Dictionary = {}
	for s in slices:
		by_unit[s["unit"]] = s
	assert_eq(int(by_unit[mid]["line"]), 1,
			"tray row 1 (mid) keeps absolute line 1, not 0-relative-to-selection")
	assert_eq(int(by_unit[bottom]["line"]), 2,
			"tray row 2 (bottom) keeps absolute line 2, not 1-relative-to-selection")


func test_tray_grid_empty_cell_becomes_a_lateral_gap() -> void:
	var left_u := _unit()
	left_u.max_soldiers = 80
	left_u.soldiers = 80
	var right_u := _unit()
	right_u.max_soldiers = 80
	right_u.soldiers = 80
	var dummy := _unit()
	dummy.max_soldiers = 80
	dummy.soldiers = 80
	# Second row makes the bbox 2D so tray-grid deploy applies (a single filled row
	# would keep 1D FormUpDist). Dummy sits under the gap / left column -- not part of
	# the span we measure between left_u and right_u.
	var gapped_packed: Array = _sm_with_tray_grid([[left_u, null, right_u], [null, dummy, null]])
	var gapped: Array = gapped_packed[0]._deploy_slices(
			[left_u, right_u, dummy], Vector2(0, 0), Vector2(600, 0), EQUAL_DEPTH)
	var adj_packed: Array = _sm_with_tray_grid([[left_u, right_u], [dummy, null]])
	var adjacent: Array = adj_packed[0]._deploy_slices(
			[left_u, right_u, dummy], Vector2(0, 0), Vector2(600, 0), EQUAL_DEPTH)
	var gapped_xs: Array = []
	for s in gapped:
		if s["unit"] == left_u or s["unit"] == right_u:
			gapped_xs.append(s["center"].x)
	var adj_xs: Array = []
	for s in adjacent:
		if s["unit"] == left_u or s["unit"] == right_u:
			adj_xs.append(s["center"].x)
	assert_gt(abs(gapped_xs[1] - gapped_xs[0]), abs(adj_xs[1] - adj_xs[0]),
			"an empty tray cell between two units opens a wider gap than adjacent columns")


func test_tray_grid_ranks_do_not_overlap() -> void:
	var front := _unit()
	front.max_soldiers = 80
	front.soldiers = 80
	var rear := _unit()
	rear.max_soldiers = 80
	rear.soldiers = 80
	var packed: Array = _sm_with_tray_grid([[front], [rear]])
	var sm = packed[0]
	var slices: Array = sm._deploy_slices([front, rear], Vector2(0, 0), Vector2(400, 0), EQUAL_WIDTH)
	var by_unit: Dictionary = {}
	for s in slices:
		by_unit[s["unit"]] = s
	var gap: float = by_unit[rear]["center"].y - by_unit[front]["center"].y
	var need: float = (sm._slice_depth(front, int(by_unit[front]["files"]))
			+ sm._slice_depth(rear, int(by_unit[rear]["files"]))) * 0.5
	assert_gt(gap + 0.01, need, "rank spacing is at least the two half-depths (blocks cannot overlap)")


func test_tray_grid_overrides_checkerboard_form_up_dist() -> void:
	# FormUpDist.CHECKERBOARD alternates by selection index; tray-grid uses the tray cells
	# even when CHECKERBOARD is the live mode.
	var a := _unit()
	a.max_soldiers = 80
	a.soldiers = 80
	var b := _unit()
	b.max_soldiers = 80
	b.soldiers = 80
	var c := _unit()
	c.max_soldiers = 80
	c.soldiers = 80
	var packed: Array = _sm_with_tray_grid([[a, b], [c, null]])
	var sm = packed[0]
	var slices: Array = sm._deploy_slices([a, b, c], Vector2(0, 0), Vector2(600, 0), CHECKERBOARD)
	var by_unit: Dictionary = {}
	for s in slices:
		by_unit[s["unit"]] = s
	assert_almost_eq(by_unit[a]["center"].y, by_unit[b]["center"].y, 0.01,
			"both Line-1 units stay on the front rank -- not checkerboard-alternated")
	assert_gt(by_unit[c]["center"].y, by_unit[a]["center"].y,
			"the Line-2 unit sits behind, from the tray row, not from odd/even index")


func test_single_filled_tray_line_keeps_form_up_dist() -> void:
	# Backward compatible: a 1-row filled tray still only reorders, then splits by mode.
	var u1 := _unit()
	u1.max_soldiers = 200
	u1.soldiers = 200
	var u2 := _unit()
	u2.max_soldiers = 80
	u2.soldiers = 80
	var packed: Array = _sm_with_tray_grid([[u1, u2]])
	var sm = packed[0]
	assert_false(sm._should_use_tray_grid_layout([u1, u2]),
			"a single filled line is not a 2D tray layout")
	var depth_slices: Array = sm._deploy_slices([u1, u2], Vector2(0, 0), Vector2(400, 0), EQUAL_DEPTH)
	var width_slices: Array = sm._deploy_slices([u1, u2], Vector2(0, 0), Vector2(400, 0), EQUAL_WIDTH)
	assert_ne(int(depth_slices[0]["files"]), int(width_slices[0]["files"]),
			"FormUpDist still changes file counts on a single filled tray line")


func test_can_form_up_uses_tray_column_count_including_gaps() -> void:
	var left_u := _unit()
	var right_u := _unit()
	var packed: Array = _sm_with_tray_grid([[left_u, null, right_u]])
	var sm = packed[0]
	sm._select(left_u)
	sm._select(right_u)
	var two_unit_min: float = (SelectionManagerScript.FORM_UP_MIN_WIDTH
			+ SelectionManagerScript.MULTI_FORM_UP_GAP)
	assert_false(sm._can_form_up(Vector2.ZERO, Vector2(two_unit_min, 0)),
			"a 3-column tray (gap in the middle) needs more than a 2-unit 1D minimum")
	var three_col_min: float = (SelectionManagerScript.FORM_UP_MIN_WIDTH
			+ SelectionManagerScript.MULTI_FORM_UP_GAP * 2.0)
	assert_true(sm._can_form_up(Vector2.ZERO, Vector2(three_col_min, 0)),
			"a drag wide enough for three column slots forms up")


func test_tray_grid_off_falls_back_to_form_up_dist() -> void:
	var a := _unit()
	a.max_soldiers = 80
	a.soldiers = 80
	var b := _unit()
	b.max_soldiers = 80
	b.soldiers = 80
	var packed: Array = _sm_with_tray_grid([[a], [b]])
	var sm = packed[0]
	Settings._loading = true
	Settings.tray_row_order_placement = false
	Settings._loading = false
	assert_false(sm._should_use_tray_grid_layout([a, b]),
			"the toggle off keeps today's FormUpDist split even when a tray grid exists")


func test_tray_grid_skips_when_hud_or_tray_cannot_report_cells() -> void:
	var sm := _sm()
	var u := _unit()
	Settings._loading = true
	Settings.tray_row_order_placement = true
	Settings._loading = false
	sm._hud = Node.new()
	add_child_autofree(sm._hud)
	assert_false(sm._should_use_tray_grid_layout([u]),
			"a HUD without get_unit_card_tray cannot supply a grid")
	var hud := _TrayHud.new()
	hud.tray = Node.new()
	add_child_autofree(hud.tray)
	sm._hud = hud
	assert_false(sm._should_use_tray_grid_layout([u]),
			"a tray without cell_of is not a 2D layout source")


func test_tray_grid_skips_when_a_selected_unit_has_no_cell() -> void:
	var in_tray := _unit()
	var stranger := _unit()
	var packed: Array = _sm_with_tray_grid([[in_tray]])
	var sm = packed[0]
	assert_false(sm._should_use_tray_grid_layout([in_tray, stranger]),
			"a selected unit missing from the tray is not a tray layout")
	assert_true(sm._tray_occupied_bbox(packed[1], [stranger]).is_empty(),
			"occupied bbox is empty when any unit has no cell")


func test_tray_grid_empty_middle_row_still_spaces_the_rear_rank() -> void:
	var front := _unit()
	front.max_soldiers = 80
	front.soldiers = 80
	var rear := _unit()
	rear.max_soldiers = 80
	rear.soldiers = 80
	var stacked: Array = _sm_with_tray_grid([[front], [rear]])[0]._deploy_slices(
			[front, rear], Vector2(0, 0), Vector2(400, 0), EQUAL_WIDTH)
	var gapped: Array = _sm_with_tray_grid([[front], [null], [rear]])[0]._deploy_slices(
			[front, rear], Vector2(0, 0), Vector2(400, 0), EQUAL_WIDTH)
	var stacked_gap: float = stacked[1]["center"].y - stacked[0]["center"].y
	var gapped_gap: float = gapped[1]["center"].y - gapped[0]["center"].y
	assert_gt(gapped_gap, stacked_gap,
			"an empty tray line between occupied ranks keeps that rank's slot of depth")


func test_tray_grid_slices_fall_back_without_a_usable_tray() -> void:
	var u1 := _unit()
	u1.max_soldiers = 80
	u1.soldiers = 80
	var u2 := _unit()
	u2.max_soldiers = 80
	u2.soldiers = 80
	var sm := _sm()
	sm._hud = null
	var from_null: Array = sm._tray_grid_slices([u1, u2], Vector2(0, 0), Vector2(400, 0))
	var line: Array = sm._line_slices([u1, u2], Vector2(0, 0), Vector2(400, 0), EQUAL_WIDTH)
	assert_eq(from_null.size(), line.size())
	assert_almost_eq(from_null[0]["center"].x, line[0]["center"].x, 0.01,
			"no tray falls back to a 1D line split")
	var packed: Array = _sm_with_tray_grid([[u1], [u2]])
	var sm2 = packed[0]
	var stranger := _unit()
	stranger.max_soldiers = 80
	stranger.soldiers = 80
	var from_miss: Array = sm2._tray_grid_slices(
			[u1, stranger], Vector2(0, 0), Vector2(400, 0))
	assert_eq(from_miss.size(), 2, "a missing cell falls back to a 1D line split")


func test_order_units_for_line_uses_tray_order_when_placement_is_on() -> void:
	# Field positions are reversed from tray order; the 1D tray-order path (not the 2D
	# grid) still reorders left-to-right by the tray when the toggle is on.
	var left_in_tray := _unit()
	left_in_tray.position = Vector2(900, 0)
	var right_in_tray := _unit()
	right_in_tray.position = Vector2(50, 0)
	var packed: Array = _sm_with_tray_grid([[left_in_tray, right_in_tray]])
	var sm = packed[0]
	var ordered: Array = sm._order_units_for_line(
			[right_in_tray, left_in_tray], Vector2(0, 0), Vector2(1000, 0), false)
	assert_eq(ordered[0], left_in_tray,
			"tray order puts the left-tray unit on the left flank, ignoring field position")


func test_issue_form_up_routes_one_order_per_selected_unit() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u1 := _unit()
	u1.uid = 21
	u1.max_soldiers = 100
	u1.position = Vector2(100, 500)
	var u2 := _unit()
	u2.uid = 22
	u2.max_soldiers = 100
	u2.position = Vector2(900, 500)
	b._by_uid[21] = u1
	b._by_uid[22] = u2
	sm._select(u1)
	sm._select(u2)
	var before: int = b._pending_orders.size()
	sm._issue_form_up(Vector2(0, 500), Vector2(1000, 500))
	assert_eq(b._pending_orders.size() - before, 2, "one recorded form-up order per unit")
	# Each order carries exactly one unit and a deploy facing, and their slice centres differ.
	var last_two: Array = b._pending_orders.slice(b._pending_orders.size() - 2)
	assert_eq(last_two[0]["units"].size(), 1, "each form-up order targets a single unit")
	assert_true(last_two[0].has("face") and last_two[1].has("face"), "both routed as form-up orders")
	assert_ne(last_two[0]["x"], last_two[1]["x"], "the two units deploy at distinct slice centres")


func test_multi_unit_form_up_hangs_every_unit_off_one_shared_form_up_order() -> void:
	# docs/atomic-order-decomposition-design.md: the group-level decomposition gets a real
	# home in the order tree -- a FORM_UP order at the top whose children are each unit's
	# own order -- instead of N unrelated standalone orders.
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u1 := _unit()
	u1.uid = 31
	u1.max_soldiers = 100
	u1.position = Vector2(100, 500)
	var u2 := _unit()
	u2.uid = 32
	u2.max_soldiers = 100
	u2.position = Vector2(900, 500)
	b._by_uid[31] = u1
	b._by_uid[32] = u2
	sm._select(u1)
	sm._select(u2)
	sm._issue_form_up(Vector2(0, 500), Vector2(1000, 500))
	assert_not_null(u1.current_order, "each unit still gets its own installed order")
	assert_not_null(u2.current_order)
	assert_not_null(u1.current_order.parent, "a multi-unit deploy tags its order with a group parent")
	assert_eq(u1.current_order.parent, u2.current_order.parent,
			"both units' orders point at the SAME shared group order")
	var group_order: Order = u1.current_order.parent
	assert_eq(group_order.type, Order.Type.FORM_UP, "the shared parent is FORM_UP-flavored")
	assert_eq(group_order.children, [u1.current_order, u2.current_order],
			"the group's children are exactly the two per-unit orders, in slice order")
	assert_null(group_order.parent, "the group order itself is never installed as any unit's own current_order")


func test_single_unit_form_up_is_not_tagged_with_a_group_parent() -> void:
	# A lone-unit drag-line deploy has nothing to group -- its order stays exactly the
	# standalone order it always was, unaffected by the multi-unit grouping above.
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := _unit()
	u.uid = 33
	u.max_soldiers = 100
	u.position = Vector2(0, 500)
	b._by_uid[33] = u
	sm._select(u)
	sm._issue_form_up(Vector2(400, 500), Vector2(540, 500))
	assert_not_null(u.current_order)
	assert_null(u.current_order.parent, "a single-unit form-up is never grouped")


func test_plain_form_up_preserves_reserve_line_assigned_by_an_earlier_checkerboard() -> void:
	# Regression test: _line_slices/_echelon_slices
	# never tag a "line" key, so _issue_form_up's slice.get("line", 0) fallback used to pass a
	# hard 0 into enqueue_form_up, and Battle._apply_order_cmd stamped every ordered unit's
	# line_index back to 0 -- silently wiping the reserve-line status a checkerboard deploy had
	# just assigned. LINE_INDEX_UNCHANGED fixes it: a plain form-up now leaves line_index alone.
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var units: Array = []
	for i in range(4):
		var u := _unit()
		u.uid = 40 + i
		u.max_soldiers = 100
		u.position = Vector2(100 + i * 200, 500)
		b._by_uid[u.uid] = u
		sm._select(u)
		units.append(u)

	# 1. Checkerboard form-up: alternates the ordered selection into front line 0 (1st, 3rd)
	#    and rear line 1 (2nd, 4th) -- see _checkerboard_slices.
	sm._form_up_dist = CHECKERBOARD
	sm._issue_form_up(Vector2(0, 500), Vector2(1000, 500))
	assert_eq(units[0].line_index, 0, "1st selected unit lands on the checkerboard front line")
	assert_eq(units[1].line_index, 1, "2nd selected unit lands on the checkerboard rear line")
	assert_eq(units[2].line_index, 0, "3rd selected unit lands on the checkerboard front line")
	assert_eq(units[3].line_index, 1, "4th selected unit lands on the checkerboard rear line")

	# 2. A subsequent PLAIN (EQUAL_WIDTH) form-up over the same four units carries no line
	#    assignment of its own -- it must leave each unit's existing line_index untouched.
	sm._form_up_dist = EQUAL_WIDTH
	sm._issue_form_up(Vector2(0, 700), Vector2(1000, 700))
	assert_eq(units[0].line_index, 0, "a plain form-up leaves an already-front-line unit alone")
	assert_eq(units[1].line_index, 1,
		"a plain form-up over all four units must not demote the reserve unit back to the " +
		"front line")
	assert_eq(units[2].line_index, 0, "a plain form-up leaves an already-front-line unit alone")
	assert_eq(units[3].line_index, 1,
		"a plain form-up over all four units must not demote the reserve unit back to the " +
		"front line")


# --- form-up distribution mode (cycle + settings) -------

func test_form_up_dist_starts_at_the_persisted_default() -> void:
	Settings.form_up_dist_default = EQUAL_WIDTH
	var sm := _sm()   # _ready reads the default
	assert_eq(sm._form_up_dist, EQUAL_WIDTH, "the live mode starts at the persisted default")


func test_cycle_form_up_dist_hotkey_flips_the_live_mode() -> void:
	var sm := _sm()
	sm._form_up_dist = EQUAL_DEPTH
	assert_true(sm._dispatch_key(_key_event(SelectionManagerScript.FORM_UP_DIST_CYCLE_KEY)),
			"the cycle key is a handled hotkey")
	assert_eq(sm._form_up_dist, EQUAL_WIDTH, "one press advances to the next mode in the cycle")
	sm._dispatch_key(_key_event(SelectionManagerScript.FORM_UP_DIST_CYCLE_KEY))
	assert_eq(sm._form_up_dist, EQUAL_DEPTH, "a second press wraps back to the first mode")


func test_shift_y_reverses_the_form_up_dist_cycle() -> void:
	# Shift+Y is the reverse of Y, parallel to Shift+Tab reversing Tab: a forward
	# press then a Shift+ press should return to the mode Y started at.
	var sm := _sm()
	sm._form_up_dist = EQUAL_DEPTH
	sm._dispatch_key(_key_event(SelectionManagerScript.FORM_UP_DIST_CYCLE_KEY))
	assert_eq(sm._form_up_dist, EQUAL_WIDTH, "Y advances to the next mode")
	assert_true(
		sm._dispatch_key(_key_event(SelectionManagerScript.FORM_UP_DIST_CYCLE_KEY, false, true)),
		"Shift+Y is a handled hotkey")
	assert_eq(sm._form_up_dist, EQUAL_DEPTH, "Shift+Y steps back to the mode Y started at")


func test_changing_the_default_snaps_the_live_mode_over() -> void:
	# A ☰-menu change to the default (Settings.form_up_dist_default) snaps the live mode to it.
	var sm := _sm()
	sm._form_up_dist = EQUAL_DEPTH
	Settings.form_up_dist_default = EQUAL_WIDTH   # fires Settings.changed -> _on_settings_changed
	assert_eq(sm._form_up_dist, EQUAL_WIDTH, "changing the default in settings updates the live mode")


func test_unrelated_setting_change_keeps_an_on_the_fly_cycle() -> void:
	# Cycling the live mode then toggling an unrelated setting must NOT reset the cycled mode.
	Settings.form_up_dist_default = EQUAL_DEPTH
	var sm := _sm()
	sm._form_up_dist = EQUAL_WIDTH   # cycled away from the default on the fly
	Settings.edge_scroll = not Settings.edge_scroll   # unrelated Settings.changed
	assert_eq(sm._form_up_dist, EQUAL_WIDTH, "an unrelated setting change leaves the cycled mode intact")
	Settings.edge_scroll = not Settings.edge_scroll   # restore


func test_form_up_dist_default_clamps_out_of_range() -> void:
	# A corrupt/hand-edited cfg can't propagate an out-of-range mode: the setter clamps it.
	Settings.form_up_dist_default = 99
	assert_eq(Settings.form_up_dist_default, Settings.FORM_UP_DIST_MAX,
			"an over-range default clamps to the last mode")
	Settings.form_up_dist_default = -5
	assert_eq(Settings.form_up_dist_default, 0, "a negative default clamps to the first mode")


# --- group-attack-mode cycle (X, Shift+X reverses) -------

func test_x_cycles_group_attack_mode_and_shift_x_reverses() -> void:
	# Shift+X reverses X, the same parallelism as Shift+Y reversing Y and
	# Shift+Tab reversing Tab.
	var sm := _sm()
	var start: int = sm._group_attack_mode
	assert_true(sm._dispatch_key(_key_event(SelectionManagerScript.GROUP_ATTACK_CYCLE_KEY)),
			"X is a handled hotkey")
	var advanced: int = sm._group_attack_mode
	assert_ne(advanced, start, "X advances to the other group-attack mode")
	assert_true(
		sm._dispatch_key(_key_event(SelectionManagerScript.GROUP_ATTACK_CYCLE_KEY, false, true)),
		"Shift+X is a handled hotkey")
	assert_eq(sm._group_attack_mode, start, "Shift+X steps back to the mode X started at")


# --- move-order ghost preview reads per-formation geometry --------------------
# _draw_formation_preview used to call UnitFormation.slots(u, u.soldiers) directly,
# bypassing Unit.formation_slots() -- the per-formation layout dispatch. So the
# destination ghost still showed the wide-line grid for a squared unit (a real square
# footprint) instead of the live shape the unit actually stands on. Fixed
# to call u.formation_slots(u.soldiers) instead.

func test_formation_preview_slots_match_the_units_live_square_shape() -> void:
	# The preview must read the SAME slot layout the unit's own soldier_world_slots
	# uses -- not the generic wide-line grid every non-square formation shares.
	var u := _unit()
	u.max_soldiers = 120
	u.facing = Vector2.DOWN
	u.set_formation(Unit.FORMATION_SQUARE)
	var preview_slots := u.formation_slots(u.soldiers)
	# soldier_world_slots is formation_slots rotated+offset to the unit's world
	# position/facing; at position ZERO with the same rotation convention the
	# preview's local slots must equal the live grid's local slots one-for-one.
	var ang: float = u.facing.angle() + PI * 0.5
	var live_local := PackedVector2Array()
	for p in u.soldier_world_slots(u.soldiers):
		live_local.push_back(p.rotated(-ang))
	assert_eq(preview_slots.size(), live_local.size(),
		"the preview has one dot per soldier, matching the live grid")
	for i in range(preview_slots.size()):
		assert_true(preview_slots[i].is_equal_approx(live_local[i]),
			"preview slot %d matches the unit's live square slot" % i)


func test_formation_preview_bbox_is_square_not_the_wide_line_for_a_squared_unit() -> void:
	# The bug this fixes, in shape terms: the old UnitFormation.slots() call always
	# produced the wide 2:1 line, even for a squared unit. The preview's bbox must now
	# be roughly square (matching test_square_slot_bbox_is_roughly_square_not_two_to_one
	# in test_formation_square.gd), not the wide line's aspect.
	var u := _unit()
	u.max_soldiers = 120
	u.facing = Vector2.DOWN
	u.set_formation(Unit.FORMATION_SQUARE)
	var slots := u.formation_slots(u.soldiers)
	var min_p: Vector2 = slots[0]
	var max_p: Vector2 = slots[0]
	for p in slots:
		min_p.x = minf(min_p.x, p.x)
		min_p.y = minf(min_p.y, p.y)
		max_p.x = maxf(max_p.x, p.x)
		max_p.y = maxf(max_p.y, p.y)
	var bbox: Vector2 = max_p - min_p
	assert_almost_eq(bbox.x / bbox.y, 1.0, 0.15,
		"the preview's own footprint reads square, not the wide line's ~2:1 aspect")


func test_formation_preview_matches_schiltron_shape_too() -> void:
	# Schiltron shares the same hollow-square geometry as orbis via in_square(),
	# so the preview fix covers it automatically -- confirm it does.
	var u := _unit()
	u.max_soldiers = 120
	u.facing = Vector2.DOWN
	u.set_formation(Unit.FORMATION_SCHILTRON)
	var preview_slots := u.formation_slots(u.soldiers)
	var files: int = UnitFormation.square_files(u.soldiers)
	var expected := UnitFormation.block_slots(u.soldiers, files, Unit.FORMATION_SPACING * u.spacing_scale)
	assert_eq(preview_slots.size(), expected.size())
	for i in range(preview_slots.size()):
		assert_true(preview_slots[i].is_equal_approx(expected[i]),
			"preview slot %d matches the schiltron's square grid" % i)


class _StubBattleWithRoute:
	extends Node
	var pending_points: Array[Vector2] = []
	func pending_append_points_for(_u: Unit) -> Array[Vector2]:
		return pending_points
	# _draw_demo_pointer (reached because the test arms the demo-orders overlay via
	# Replay.mode/show_demo_orders) reads _battle.current_tick() to look up the
	# recorded pointer track; return a plain 0 -- no pointer track is being tested here.
	func current_tick() -> int:
		return 0


func test_draw_formation_preview_renders_for_a_squared_unit_with_a_move_order() -> void:
	# Render smoke: drive the REAL _draw() path (hold-Space-equivalent via the demo
	# overlay flag) with a squared, moving unit parented under a stub Battle, and
	# confirm it completes without error. Proves _draw_formation_preview is actually
	# reachable and wired to a live unit's move order, not just exercised in isolation.
	var battle := _StubBattleWithRoute.new()
	add_child_autofree(battle)
	var sm = SelectionManagerScript.new()
	battle.add_child(sm)   # so _battle = get_parent() resolves to the stub

	var u := UnitScript.new()
	battle.add_child(u)
	u.add_to_group("units")
	u.team = 0
	u.facing = Vector2.DOWN
	u.max_soldiers = 120
	u.set_formation(Unit.FORMATION_SQUARE)
	u.has_move_target = true
	u.move_target = Vector2(400, 400)

	var prev_mode = Replay.mode
	var prev_flag := Replay.show_demo_orders
	Replay.mode = Replay.Mode.PLAYBACK
	Replay.show_demo_orders = true

	sm.queue_redraw()
	await get_tree().process_frame
	await get_tree().process_frame

	Replay.mode = prev_mode
	Replay.show_demo_orders = prev_flag
	assert_true(u.has_move_target, "the move order is still live after the draw pass")


func test_draw_form_up_preview_renders_on_the_units_own_pitch_during_a_live_drag() -> void:
	# Render smoke for the live RMB form-up preview: a selected LOOSE unit mid-drag,
	# driven under a real draw notification, exercises the slice loop's pitch-aware
	# preview-line call site.
	var sm := _sm()
	var u := _unit()
	u.set_formation(UnitScript.FORMATION_LOOSE)
	sm._selected = [u]
	sm._rmb_dragging = true
	sm._rmb_start = Vector2(0, 200)
	sm.set_cursor_override(Vector2(300, 200))   # a 300 wu drag, well past FORM_UP_MIN_WIDTH
	sm.queue_redraw()
	await get_tree().process_frame
	await get_tree().process_frame
	sm.set_cursor_override(null)
	pass_test("the form-up preview drew a loose unit's slice without error")


class _StubBattleWithUnitLookup:
	extends Node
	var lookup: Dictionary = {}
	func pending_append_points_for(_u) -> Array[Vector2]:
		return []
	func current_tick() -> int:
		return 0
	func unit_by_uid(uid: int):
		return lookup.get(uid)


func test_demo_overlay_redraws_a_recorded_form_up_on_the_units_own_pitch() -> void:
	# The replay overlay reconstructs a recorded form-up's flank line; it must resolve
	# the recorded uid to the live unit for its grid pitch (loose vs normal).
	var battle := _StubBattleWithUnitLookup.new()
	add_child_autofree(battle)
	var sm = SelectionManagerScript.new()
	battle.add_child(sm)

	var u := UnitScript.new()
	battle.add_child(u)
	u.add_to_group("units")
	u.team = 0
	u.uid = 7
	u.set_formation(UnitScript.FORMATION_LOOSE)
	battle.lookup[7] = u

	var prev_mode = Replay.mode
	var prev_flag := Replay.show_demo_orders
	Replay.mode = Replay.Mode.PLAYBACK
	Replay.show_demo_orders = true
	Replay._pointer_track.append({"tick": 0, "x": 0.0, "y": 0.0, "drag": false,
			"sel": [], "mode": 0})
	Replay._orders.append({"tick": 0, "units": [7], "x": 100.0, "y": 100.0,
			"target": -1, "face": PI * 0.5, "frontage": 9})

	sm.queue_redraw()
	await get_tree().process_frame
	await get_tree().process_frame

	Replay._orders.pop_back()
	Replay._pointer_track.pop_back()
	Replay.mode = prev_mode
	Replay.show_demo_orders = prev_flag
	pass_test("the overlay resolved the recorded uid and drew the pitch-aware line")


func test_resize_handles_centre_on_the_shifted_block_footprint() -> void:
	# While a standing anchor offset holds the block off the regiment point, the
	# grips straddle the block's actual footprint, not the raw point -- without
	# this the anchored-side grip floats about twice the offset outside the edge.
	var sm := _sm()
	var u := _unit()
	u.facing = Vector2.DOWN
	u.position = Vector2(100, 100)
	u.frontage_anchor_offset = -36.0
	var hs: Array = sm._resize_handle_positions(u)
	var mid: Vector2 = (hs[0] + hs[1]) * 0.5
	assert_almost_eq(mid.distance_to(u.global_position + u.block_centre_offset()), 0.0, 0.001,
			"the grips are centred on the block's footprint centre")
	assert_gt(mid.distance_to(u.global_position), 1.0,
			"...which a standing offset moves off the regiment point")


func test_flag_pick_tracks_the_shifted_standard() -> void:
	# The flag is drawn above the block's footprint centre; the hit test must
	# follow it there and stop answering at the old, unshifted spot.
	var sm := _sm()
	var u := _unit()
	u.facing = Vector2.DOWN
	u.frontage_anchor_offset = -36.0
	var shifted_box: Rect2 = UnitSprites.standard_bounds(
			u.render_block_extent(), u.block_centre_offset())
	var hit_at: Vector2 = u.global_position + shifted_box.get_center()
	assert_gte(sm._flag_pick_distance_squared(u, hit_at), 0.0,
			"a click on the shifted standard picks the unit")
	var old_box: Rect2 = UnitSprites.standard_bounds(u.render_block_extent())
	var stale_spot: Vector2 = u.global_position + old_box.get_center()
	assert_eq(sm._flag_pick_distance_squared(u, stale_spot), -1.0,
			"the old, unshifted spot no longer answers for the flag")


func test_a_unit_that_broke_is_not_recorded_as_selected() -> void:
	# Breaking takes the mark off a unit in the battle, and rallying does not put it back, so
	# a replay must not show it either.
	var sm := _sm()
	var u := _unit()
	sm.select_units([u])
	assert_eq(sm.pointer_state()["selection"], [u.uid], "selected units are recorded")
	u._rout()
	assert_eq(sm.pointer_state()["selection"], [], "a broken one is not")
	u._rally()
	assert_false(u.is_highlighted(), "it stays unmarked once it rallies")
	assert_eq(sm.pointer_state()["selection"], [], "and stays unrecorded")


func test_replay_edges_the_men_of_the_units_the_player_had_selected() -> void:
	# Drives the real _draw(), since that is what reads the recorded selection.
	var battle := _StubBattleWithUnitLookup.new()
	add_child_autofree(battle)
	var sm = SelectionManagerScript.new()
	battle.add_child(sm)
	for uid in [8, 9]:
		battle.lookup[uid] = _replay_unit(battle, uid)

	var prev_mode = Replay.mode
	var prev_flag := Replay.show_demo_orders
	Replay.mode = Replay.Mode.PLAYBACK
	Replay.show_demo_orders = true
	# A battle an earlier test recorded can have left its own track here: this one stands alone.
	var prev_track: Array = Replay._pointer_track.duplicate()
	Replay._pointer.reset()
	Replay._pointer_track.append({"tick": 0, "x": 0.0, "y": 0.0, "drag": false,
			"sel": [9], "mode": 0})
	await _redraw(sm)
	assert_true(battle.lookup[9].is_highlighted(), "the recorded unit is edged")
	assert_false(battle.lookup[9].selected, "playback selects nothing")
	assert_false(battle.lookup[8].is_highlighted(), "a unit outside the selection is not")

	# A rewind replaces the unit nodes while the recorded selection stays the same.
	battle.lookup[9].queue_free()
	battle.lookup[9] = _replay_unit(battle, 9)
	await _redraw(sm)
	assert_true(battle.lookup[9].is_highlighted(), "its replacement after a rewind is edged too")

	Replay._pointer_track[-1]["sel"] = [8]
	await _redraw(sm)
	assert_false(battle.lookup[9].is_highlighted(), "a unit that left the selection loses its edge")
	assert_true(battle.lookup[8].is_highlighted(), "one that joined it gains one")

	Replay.show_demo_orders = false
	await _redraw(sm)
	assert_false(battle.lookup[8].is_highlighted(), "none is edged once the overlay is off")

	Replay._pointer.reset()
	Replay._pointer_track.append_array(prev_track)
	Replay.mode = prev_mode
	Replay.show_demo_orders = prev_flag


func _replay_unit(battle: Node, uid: int) -> Unit:
	var u := UnitScript.new()
	battle.add_child(u)
	u.uid = uid
	return u


func _redraw(sm: Node2D) -> void:
	sm.queue_redraw()
	await get_tree().process_frame
	await get_tree().process_frame


# --- attack orders on a routing enemy -----------------------------------------

func test_unit_at_ignores_a_routing_enemy_by_default() -> void:
	# A routing unit has left "units" for "routers" (Unit._rout()); a plain scan
	# (own-team selection, or an attack-team scan with include_routers left false)
	# must not resolve it, matching every other _unit_at caller's existing behaviour.
	var sm := _sm()
	var router := _unit()
	router.team = 1
	router.position = Vector2(700, 200)
	router.remove_from_group("units")
	router.add_to_group("routers")
	assert_null(sm._unit_at(router.global_position, 1),
			"a routing enemy resolves to nothing without include_routers")


func test_unit_at_include_routers_resolves_a_routing_enemy() -> void:
	var sm := _sm()
	var router := _unit()
	router.team = 1
	router.position = Vector2(700, 200)
	router.remove_from_group("units")
	router.add_to_group("routers")
	assert_eq(sm._unit_at(router.global_position, 1, true), router,
			"include_routers resolves a click on a routing enemy")


func test_unit_at_include_routers_still_excludes_a_dead_router() -> void:
	# A DEAD unit is still valid and group-resident until queue_free() prunes it
	# (the same guard the plain "units" scan already has) -- a click on its last
	# position must not resolve it just because the router group is now included.
	var sm := _sm()
	var dead := _unit()
	dead.team = 1
	dead.position = Vector2(700, 200)
	dead.state = Unit.State.DEAD
	dead.remove_from_group("units")
	dead.add_to_group("routers")
	assert_null(sm._unit_at(dead.global_position, 1, true),
			"a dead unit in the routers group still resolves to nothing")


func test_unit_at_include_routers_respects_team() -> void:
	var sm := _sm()
	var router := _unit()
	router.team = 1
	router.position = Vector2(700, 200)
	router.remove_from_group("units")
	router.add_to_group("routers")
	assert_null(sm._unit_at(router.global_position, 0, true),
			"include_routers still filters by team -- a team-0 query ignores a team-1 router")


func test_unit_at_include_routers_resolves_a_routing_enemys_flag() -> void:
	var sm := _sm()
	var router := _unit()
	router.team = 1
	router.position = Vector2(700, 200)
	router.remove_from_group("units")
	router.add_to_group("routers")
	var flag_world: Vector2 = router.global_position \
			+ UnitSprites.standard_bounds(router.render_block_extent()).get_center()
	assert_eq(sm._unit_at(flag_world, 1, true), router,
			"the flag-click fallback also resolves a routing enemy's flag")


func test_can_form_up_treats_a_routing_enemy_endpoint_as_an_attack() -> void:
	# _can_form_up must not deploy a formation line onto a routing enemy: an attack-team
	# endpoint check that missed routers used to let a drag ending on a fleeing enemy
	# read as "no enemy here" and form up on top of it instead of attacking.
	var sm := _sm()
	var a := _unit()
	sm._select(a)
	var router := _unit()
	router.team = 1
	router.position = Vector2(100, 0)
	router.remove_from_group("units")
	router.add_to_group("routers")
	assert_false(sm._can_form_up(Vector2.ZERO, router.global_position),
			"a drag ending on a routing enemy is an attack, not a form-up")


class MockBattle:
	var cancel_calls: Array = []
	func enqueue_cancel_order(uids: Array, index: int) -> void:
		cancel_calls.append({"uids": uids, "index": index})


func test_cancel_selected_order_at_enqueues_command_or_cancels_directly() -> void:
	var sm := _sm()
	sm._battle = null
	var u := _unit()
	u.set_current_order(Order.new_move(Vector2(100, 100)))
	u.append_order(Order.new_move(Vector2(200, 200)))
	sm._selected = [u]

	# 1. With _battle == null, cancels directly on selected units
	sm.cancel_selected_order_at(1)
	assert_eq(u.orders.size(), 1, "cancels queued order at index 1 directly when no battle")

	# 2. With playback mode, returns early (noop)
	var prev_mode = Replay.mode
	Replay.mode = Replay.Mode.PLAYBACK
	sm.cancel_selected_order_at(0)
	assert_eq(u.orders.size(), 1, "playback mode returns early without cancelling")
	Replay.mode = prev_mode

	# 3. With no selection, returns early (noop)
	sm._selected = []
	sm.cancel_selected_order_at(0)

	# 4. With _battle set, enqueues order cancellation
	var battle := MockBattle.new()
	sm._battle = battle
	sm._selected = [u]
	sm.cancel_selected_order_at(0)
	assert_eq(battle.cancel_calls.size(), 1, "enqueues cancel order command when battle is present")
	assert_eq(battle.cancel_calls[0]["index"], 0, "order cancel index passed to battle")



func test_cancel_selected_order_at_scopes_to_the_unit_the_panel_shows() -> void:
	# The order tree the cancel button lives in is built from _selected[0]
	# (_hud.show_unit(_selected[0], ...)), so `index` is a row in THAT unit's queue. Two
	# selected units generally have differently-shaped queues, so applying the index across
	# the selection would cancel orders the player never saw.
	var sm := _sm()
	var battle := MockBattle.new()
	sm._battle = battle
	var shown := _unit()
	shown.uid = 7
	var other := _unit()
	other.uid = 8
	sm._selected = [shown, other]
	sm.cancel_selected_order_at(1)
	assert_eq(battle.cancel_calls.size(), 1, "one cancel command is issued")
	assert_eq(battle.cancel_calls[0]["uids"], [7],
			"only the displayed unit's uid is cancelled, not every selected uid")


func test_cancel_selected_order_at_is_a_no_op_with_no_selection() -> void:
	var sm := _sm()
	var battle := MockBattle.new()
	sm._battle = battle
	sm._selected = []
	sm.cancel_selected_order_at(0)
	assert_true(battle.cancel_calls.is_empty(), "nothing selected -- no command issued")


func test_cancel_order_at_ignores_an_out_of_range_index() -> void:
	var u := _unit()
	u.set_current_order(Order.new_move(Vector2(100, 100)))
	u.cancel_order_at(5)
	assert_eq(u.orders.size(), 1, "an index past the queue end is ignored")
	u.cancel_order_at(-1)
	assert_eq(u.orders.size(), 1, "a negative index is ignored")


# --- Shift+I: draw the other carried weapon ---------------------------

## Stand-in for the HUD. _toggle_weapon only ever calls flash_message on it, and
## SelectionManager's _hud is untyped (an @onready get_node_or_null), so a bare
## RefCounted with the one method exercises the messaging branches without building the
## real HUD scene.
class _StubHud:
	var messages: Array = []

	func flash_message(text: String) -> void:
		messages.append(text)


## _StubHud that also takes the unit panel calls SelectionManager._refresh_hud makes after an
## order, for a test that hands it to both the selection manager and Battle.
class _StubPanelHud:
	extends _StubHud

	func show_unit(_unit: Variant, _count: int) -> void:
		pass

	func clear_unit() -> void:
		pass


## Build a selection manager wired to a bare Battle plus one Infantry-shaped unit: a
## gladius in hand and a pilum carried, which is the only roster shape today that has a
## second weapon at all.
func _sm_with_armed_unit() -> Array:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var hud := _StubHud.new()
	sm._hud = hud
	var u := _unit()
	u.uid = 7
	u.unit_name = "Infantry 1"
	u.weapon_type_id = LoadoutRegistry.WEAPON_GLADIUS
	u.spawn_weapon_type_id = LoadoutRegistry.WEAPON_GLADIUS
	u.sidearm_type_id = LoadoutRegistry.WEAPON_PILUM
	b._by_uid[7] = u
	sm._select(u)
	return [sm, b, u, hud]


func test_shift_i_draws_the_second_carried_weapon() -> void:
	var f := _sm_with_armed_unit()
	var sm = f[0]
	var b = f[1]
	var u: Unit = f[2]
	var hud = f[3]

	assert_true(sm._dispatch_key(_key_event(KEY_I, false, true)), "Shift+I is a handled hotkey")

	assert_eq(u.weapon_type_id, LoadoutRegistry.WEAPON_PILUM,
			"the regiment is now holding the weapon it had stowed")
	var cmd: Dictionary = b._pending_orders[-1]
	assert_eq(int(cmd["target"]), BattleScript.ORDER_SWITCH_WEAPON,
			"routed as a recorded weapon-switch command")
	assert_eq(int(cmd["mode"]), LoadoutRegistry.WEAPON_PILUM,
			"the target weapon id rides the mode field, so the replay format is unchanged")
	var pilum: Weapon = LoadoutRegistry.weapon(LoadoutRegistry.WEAPON_PILUM)
	assert_eq(hud.messages[-1], "Drew: %s" % pilum.display_name,
			"the player is told which weapon is now in hand")


## Plain I must still reach the rank-relief toggle: the two share the key, so a regression
## in the branch order would silently swallow one of them.
func test_plain_i_still_toggles_rank_relief_rather_than_the_weapon() -> void:
	var f := _sm_with_armed_unit()
	var sm = f[0]
	var u: Unit = f[2]

	assert_true(sm._dispatch_key(_key_event(KEY_I)), "plain I is still a handled hotkey")
	assert_eq(u.weapon_type_id, LoadoutRegistry.WEAPON_GLADIUS,
			"the unmodified key never touches the weapon")


## The return leg reads spawn_weapon_type_id rather than remembering what was held, so a
## second press has to land back on the deployed weapon exactly.
func test_a_second_press_returns_to_the_deployed_weapon() -> void:
	var f := _sm_with_armed_unit()
	var sm = f[0]
	var u: Unit = f[2]

	sm._dispatch_key(_key_event(KEY_I, false, true))
	assert_eq(u.weapon_type_id, LoadoutRegistry.WEAPON_PILUM, "out to the pilum")
	sm._dispatch_key(_key_event(KEY_I, false, true))
	assert_eq(u.weapon_type_id, LoadoutRegistry.WEAPON_GLADIUS,
			"and back to the gladius it deployed holding")


func test_shift_i_refuses_a_unit_carrying_no_second_weapon() -> void:
	var f := _sm_with_armed_unit()
	var sm = f[0]
	var b = f[1]
	var u: Unit = f[2]
	var hud = f[3]
	u.sidearm_type_id = 0   # every roster type but Infantry
	var before: int = b._pending_orders.size()

	assert_true(sm._dispatch_key(_key_event(KEY_I, false, true)), "the key is still handled")

	assert_eq(u.weapon_type_id, LoadoutRegistry.WEAPON_GLADIUS, "nothing is drawn")
	assert_eq(b._pending_orders.size(), before, "and no order is recorded")
	assert_eq(hud.messages[-1], "Infantry 1 carries no second weapon",
			"the refusal explains itself rather than reading as an unbound key")


## Replay playback replays the recorded order stream; a live keypress must not inject a
## fresh order into it.
func test_shift_i_is_inert_during_playback() -> void:
	var f := _sm_with_armed_unit()
	var sm = f[0]
	var b = f[1]
	var u: Unit = f[2]
	var prev_mode = Replay.mode
	Replay.mode = Replay.Mode.PLAYBACK
	sm._dispatch_key(_key_event(KEY_I, false, true))
	Replay.mode = prev_mode

	assert_eq(u.weapon_type_id, LoadoutRegistry.WEAPON_GLADIUS, "the weapon is untouched")
	assert_eq(b._pending_orders.size(), 0, "and no order is recorded")


func test_shift_i_is_inert_with_no_selection() -> void:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b

	assert_true(sm._dispatch_key(_key_event(KEY_I, false, true)), "the key is still handled")
	assert_eq(b._pending_orders.size(), 0, "but there is nobody to re-equip")


## _selected can hold a unit that has since died; _selected_uids drops it, leaving no
## recipients even though the selection itself is non-empty.
func test_shift_i_is_inert_when_the_selection_is_all_dead() -> void:
	var f := _sm_with_armed_unit()
	var sm = f[0]
	var b = f[1]
	var u: Unit = f[2]
	u.state = Unit.State.DEAD

	sm._dispatch_key(_key_event(KEY_I, false, true))

	assert_eq(b._pending_orders.size(), 0, "a dead selection issues nothing")


## The return leg can name an id the registry does not know if spawn_weapon_type_id was
## never pinned to a real type. Refuse rather than enqueue an order nothing can apply.
func test_shift_i_is_inert_when_the_return_target_is_unregistered() -> void:
	var f := _sm_with_armed_unit()
	var sm = f[0]
	var b = f[1]
	var u: Unit = f[2]
	u.weapon_type_id = LoadoutRegistry.WEAPON_PILUM   # already holding the sidearm
	u.spawn_weapon_type_id = 0                        # so the return target is invalid

	assert_true(sm._dispatch_key(_key_event(KEY_I, false, true)), "the key is still handled")

	assert_eq(u.weapon_type_id, LoadoutRegistry.WEAPON_PILUM, "the held weapon is unchanged")
	assert_eq(b._pending_orders.size(), 0, "and no unappliable order is recorded")


## Like _sm_with_armed_unit but with a second, Cavalry-shaped regiment behind the Infantry
## lead: a box-selection the switch order reaches but only the lead can act on. Cavalry
## carries a spatha and no sidearm, so it is exactly the unit equip_weapon (and thus the
## flash count) refuses the lead's pilum. _selected is set directly, the way _toggle_weapon
## and _selected_uids read it.
func _sm_with_mixed_selection() -> Array:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var hud := _StubHud.new()
	sm._hud = hud
	var inf := _unit()
	inf.uid = 7
	inf.unit_name = "Infantry 1"
	inf.weapon_type_id = LoadoutRegistry.WEAPON_GLADIUS
	inf.spawn_weapon_type_id = LoadoutRegistry.WEAPON_GLADIUS
	inf.sidearm_type_id = LoadoutRegistry.WEAPON_PILUM
	var cav := _unit()
	cav.uid = 8
	cav.unit_name = "Cavalry 1"
	cav.weapon_type_id = LoadoutRegistry.WEAPON_SPATHA
	cav.spawn_weapon_type_id = LoadoutRegistry.WEAPON_SPATHA
	cav.sidearm_type_id = 0
	b._by_uid[7] = inf
	b._by_uid[8] = cav
	sm._selected = [inf, cav]
	return [sm, b, inf, cav, hud]


## The whole point of the fix: the flash reports what the switch achieved, not what it was
## issued for. The order reaches both regiments, but the Cavalry cannot hold the lead's pilum
## and is silently left on its spatha -- so the flash says "1 of 2" rather than claiming a
## switch the Cavalry never made. This is the mixed-selection branch codecov flags.
func test_shift_i_on_a_mixed_selection_reports_how_many_regiments_drew() -> void:
	var f := _sm_with_mixed_selection()
	var sm = f[0]
	var inf: Unit = f[2]
	var cav: Unit = f[3]
	var hud = f[4]

	assert_true(sm._dispatch_key(_key_event(KEY_I, false, true)), "Shift+I is a handled hotkey")

	assert_eq(inf.weapon_type_id, LoadoutRegistry.WEAPON_PILUM,
			"the lead Infantry drew the weapon the id names")
	assert_eq(cav.weapon_type_id, LoadoutRegistry.WEAPON_SPATHA,
			"the Cavalry kept its spatha -- equip_weapon refused a weapon it never carried")
	var pilum: Weapon = LoadoutRegistry.weapon(LoadoutRegistry.WEAPON_PILUM)
	assert_eq(hud.messages[-1], "Drew: %s (1 of 2 regiments)" % pilum.display_name,
			"the flash counts only the regiments that actually took the weapon")


## The common single-type selection reads exactly as it did before the count existed: when
## every live regiment can take the weapon, the "(N of M)" is omitted rather than reading as
## a redundant "1 of 1" / "2 of 2".
func test_the_weapon_switch_message_omits_the_count_when_every_regiment_can_draw() -> void:
	var f := _sm_with_mixed_selection()
	var sm = f[0]
	var inf: Unit = f[2]
	var cav: Unit = f[3]
	# Make the Cavalry able to draw the pilum too, so the whole selection can switch.
	cav.weapon_type_id = LoadoutRegistry.WEAPON_GLADIUS
	cav.spawn_weapon_type_id = LoadoutRegistry.WEAPON_GLADIUS
	cav.sidearm_type_id = LoadoutRegistry.WEAPON_PILUM
	var pilum: Weapon = LoadoutRegistry.weapon(LoadoutRegistry.WEAPON_PILUM)

	var msg: String = sm._weapon_switch_message(pilum, LoadoutRegistry.WEAPON_PILUM)

	assert_eq(msg, "Drew: %s" % pilum.display_name,
			"a fully-equippable selection reads as a bare 'Drew: X' with no count")
	assert_true(inf.can_equip_weapon(LoadoutRegistry.WEAPON_PILUM)
			and cav.can_equip_weapon(LoadoutRegistry.WEAPON_PILUM),
			"precondition: both regiments genuinely can draw the weapon")


## A dead regiment left in _selected must not pad the denominator: the count is 'of the live
## regiments', matching _selected_uids' own live filter, so the message can never claim more
## recipients than the order actually reaches. Were the dead unit counted, this would read
## '1 of 3' instead of '1 of 2'.
func test_the_weapon_switch_message_excludes_dead_regiments_from_the_count() -> void:
	var f := _sm_with_mixed_selection()
	var sm = f[0]
	var inf: Unit = f[2]
	var cav: Unit = f[3]
	var dead := _unit()
	dead.uid = 9
	dead.unit_name = "Infantry 2"
	dead.weapon_type_id = LoadoutRegistry.WEAPON_GLADIUS
	dead.spawn_weapon_type_id = LoadoutRegistry.WEAPON_GLADIUS
	dead.sidearm_type_id = LoadoutRegistry.WEAPON_PILUM
	dead.state = Unit.State.DEAD
	sm._selected = [inf, cav, dead]
	var pilum: Weapon = LoadoutRegistry.weapon(LoadoutRegistry.WEAPON_PILUM)

	var msg: String = sm._weapon_switch_message(pilum, LoadoutRegistry.WEAPON_PILUM)

	assert_eq(msg, "Drew: %s (1 of 2 regiments)" % pilum.display_name,
			"the dead regiment is excluded from both the numerator and the denominator")


# --- reinforcement insertion arm (Shift+M) ---------------------------

## A selection manager over a bare Battle with two same-team, like-armed regiments far
## enough apart that a click on one cannot resolve to the other.
func _reinforce_setup() -> Dictionary:
	var sm := _sm()
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	var reserve := _unit()
	reserve.uid = 11
	reserve.position = Vector2(100, 100)
	var host := _unit()
	host.uid = 12
	host.position = Vector2(600, 100)
	b._by_uid[11] = reserve
	b._by_uid[12] = host
	sm._select(reserve)
	return {"sm": sm, "battle": b, "reserve": reserve, "host": host}


func test_shift_m_arms_reinforcement_by_files_and_escape_clears_it() -> void:
	var s := _reinforce_setup()
	var sm = s["sm"]
	assert_eq(sm._armed_reinforce, BattleScript.ReinforceAxis.NONE, "idle until armed")
	assert_true(sm._dispatch_key(_key_event(KEY_M, false, true)), "Shift+M is a handled hotkey")
	assert_eq(sm._armed_reinforce, BattleScript.ReinforceAxis.FILES, "Shift+M arms insertion by files")
	sm._set_armed_mode(BattleScript.OrderMode.NORMAL)   # what Esc routes to
	assert_eq(sm._armed_reinforce, BattleScript.ReinforceAxis.NONE, "Esc clears the arm")


func test_ctrl_shift_m_arms_reinforcement_by_ranks_and_escape_clears_it() -> void:
	var s := _reinforce_setup()
	var sm = s["sm"]
	assert_eq(sm._armed_reinforce, BattleScript.ReinforceAxis.NONE, "idle until armed")
	assert_true(sm._dispatch_key(_key_event(KEY_M, true, true)), "Ctrl+Shift+M is a handled hotkey")
	assert_eq(sm._armed_reinforce, BattleScript.ReinforceAxis.RANKS, "Ctrl+Shift+M arms insertion by ranks")
	sm._set_armed_mode(BattleScript.OrderMode.NORMAL)   # what Esc routes to
	assert_eq(sm._armed_reinforce, BattleScript.ReinforceAxis.NONE, "Esc clears the arm")


func test_reinforce_arm_needs_a_selection_and_a_live_battle() -> void:
	var sm := _sm()
	sm._arm_reinforce(BattleScript.ReinforceAxis.FILES)
	assert_eq(sm._armed_reinforce, BattleScript.ReinforceAxis.NONE, "nothing selected: nothing armed")
	assert_eq(sm._reinforce_refusal(_unit()), "Nothing selected to reinforce with",
			"an empty selection is refused by name")
	var s := _reinforce_setup()
	var prev_mode: int = Replay.mode
	Replay.mode = Replay.Mode.PLAYBACK
	s["sm"]._arm_reinforce(BattleScript.ReinforceAxis.FILES)
	Replay.mode = prev_mode
	assert_eq(s["sm"]._armed_reinforce, BattleScript.ReinforceAxis.NONE,
			"a playback cannot be steered, so the arm is refused")


func test_reinforce_arm_hud_messages_and_unsupported_axis() -> void:
	var s := _reinforce_setup()
	var sm = s["sm"]
	var hud := _StubHud.new()
	sm._hud = hud

	sm._arm_reinforce(BattleScript.ReinforceAxis.RANKS)
	assert_eq(sm._armed_reinforce, BattleScript.ReinforceAxis.RANKS, "RANKS is armed")
	assert_eq(hud.messages[-1], "Reinforce: right-click the friendly regiment to deepen")

	sm._arm_reinforce(BattleScript.ReinforceAxis.FILES)
	assert_eq(sm._armed_reinforce, BattleScript.ReinforceAxis.FILES, "FILES is armed")
	assert_eq(hud.messages[-1], "Reinforce: right-click the friendly regiment to file into")

	sm._armed_reinforce = BattleScript.ReinforceAxis.NONE
	sm._arm_reinforce(99)
	assert_eq(sm._armed_reinforce, BattleScript.ReinforceAxis.NONE, "unsupported axis arms nothing")
	assert_eq(hud.messages[-1], "Unsupported reinforcement axis",
			"unsupported axis flashes refusal reason")


func test_armed_right_click_on_a_valid_friendly_routes_the_axis_to_battle() -> void:
	var s := _reinforce_setup()
	var sm = s["sm"]
	var b = s["battle"]
	var host: Unit = s["host"]
	assert_eq(sm._reinforce_refusal(host), "", "a like-armed idle pair is allowed")
	sm._arm_reinforce(BattleScript.ReinforceAxis.FILES)
	sm._issue_order(host.position)
	assert_false(b._pending_orders.is_empty(), "the click queues an order")
	var cmd: Dictionary = b._pending_orders[-1]
	assert_eq(int(cmd["target"]), host.uid, "targeting the clicked friendly")
	assert_eq(int(cmd["reinforce"]), BattleScript.ReinforceAxis.FILES, "carrying the armed axis")
	assert_eq(sm._armed_reinforce, BattleScript.ReinforceAxis.NONE, "the arm is one-shot")


func test_armed_right_click_with_ranks_axis_routes_the_axis_to_battle() -> void:
	var s := _reinforce_setup()
	var sm = s["sm"]
	var b = s["battle"]
	var host: Unit = s["host"]
	assert_eq(sm._reinforce_refusal(host, BattleScript.ReinforceAxis.RANKS), "", "a like-armed idle pair is allowed on ranks axis")
	sm._arm_reinforce(BattleScript.ReinforceAxis.RANKS)
	sm._issue_order(host.position)
	assert_false(b._pending_orders.is_empty(), "the click queues an order")
	var cmd: Dictionary = b._pending_orders[-1]
	assert_eq(int(cmd["target"]), host.uid, "targeting the clicked friendly")
	assert_eq(int(cmd["reinforce"]), BattleScript.ReinforceAxis.RANKS, "carrying the armed ranks axis")
	assert_eq(sm._armed_reinforce, BattleScript.ReinforceAxis.NONE, "the arm is one-shot")


func test_armed_right_click_on_a_refused_friendly_queues_nothing() -> void:
	var s := _reinforce_setup()
	var sm = s["sm"]
	var b = s["battle"]
	var host: Unit = s["host"]
	host.weapon_type_id = LoadoutRegistry.WEAPON_SPEAR   # a different loadout
	assert_ne(sm._reinforce_refusal(host), "", "differing loadouts are refused")
	sm._arm_reinforce(BattleScript.ReinforceAxis.FILES)
	sm._issue_order(host.position)
	assert_true(b._pending_orders.is_empty(), "a refused pair issues no order at all")
	assert_eq(sm._armed_reinforce, BattleScript.ReinforceAxis.NONE, "and the arm still clears")


func test_unarmed_right_click_on_an_idle_friendly_carries_no_axis() -> void:
	var s := _reinforce_setup()
	var sm = s["sm"]
	var b = s["battle"]
	sm._issue_order(Vector2(300, 300))   # open ground: a plain move
	assert_false(b._pending_orders.is_empty(), "a plain move still queues")
	assert_eq(int(b._pending_orders[-1]["reinforce"]), BattleScript.ReinforceAxis.NONE,
			"an ordinary order carries the NONE axis")


func test_an_armed_click_on_open_ground_keeps_the_arm_for_the_next_friendly() -> void:
	var s := _reinforce_setup()
	var sm = s["sm"]
	var b = s["battle"]
	sm._arm_reinforce(BattleScript.ReinforceAxis.FILES)
	sm._issue_order(Vector2(300, 300))   # open ground: a plain move, not the insertion
	assert_eq(int(b._pending_orders[-1]["reinforce"]), BattleScript.ReinforceAxis.NONE,
			"the ground move carries no axis")
	assert_eq(sm._armed_reinforce, BattleScript.ReinforceAxis.FILES,
			"the arm survives a click that resolved to nothing reinforceable")


func test_ctrl_shift_m_arms_the_ranks_axis_and_does_not_merge() -> void:
	var s := _reinforce_setup()
	var sm = s["sm"]
	assert_true(sm._dispatch_key(_key_event(KEY_M, true, true)), "Ctrl+Shift+M is a handled hotkey")
	assert_eq(sm._armed_reinforce, BattleScript.ReinforceAxis.RANKS,
			"Ctrl+Shift+M arms ranks insertion")
	assert_true(s["battle"]._pending_orders.is_empty(), "and it does not fall through to a merge")


func test_rebound_order_mode_onto_m_does_not_swallow_shift_m() -> void:
	var s := _reinforce_setup()
	var sm = s["sm"]
	var b = s["battle"]
	var prev_hold: int = Settings.order_binding("hold")
	# Rebind hold ground onto KEY_M
	Settings.set_order_binding("hold", KEY_M)

	# Shift+M must arm reinforcement files insertion, NOT be swallowed by hold ground
	var shift_m := _key_event(KEY_M, false, true)
	assert_true(sm._dispatch_key(shift_m), "Shift+M is handled even when hold is bound to M")
	assert_eq(sm._armed_reinforce, BattleScript.ReinforceAxis.FILES,
			"Shift+M armed files reinforcement insertion")
	assert_ne(sm._armed_mode, BattleScript.OrderMode.HOLD,
			"hold ground stance was not armed by Shift+M")

	# Clear the armed reinforcement state before testing the ranks chord
	sm._armed_reinforce = BattleScript.ReinforceAxis.NONE

	# Ctrl+Shift+M must arm ranks axis, NOT issue hold ground in place
	var ctrl_shift_m := _key_event(KEY_M, true, true)
	assert_true(sm._dispatch_key(ctrl_shift_m), "Ctrl+Shift+M is handled")
	assert_eq(sm._armed_reinforce, BattleScript.ReinforceAxis.RANKS,
			"Ctrl+Shift+M arms ranks insertion")
	assert_true(b._pending_orders.is_empty(),
			"hold ground stance was not issued in place by Ctrl+Shift+M")

	# Plain M (unmodified) should still select/arm the rebound hold ground stance
	var plain_m := _key_event(KEY_M, false, false)
	assert_true(sm._dispatch_key(plain_m), "plain M is handled")
	assert_eq(sm._armed_mode, BattleScript.OrderMode.HOLD,
			"plain M armed the rebound hold ground stance")

	# Restore previous binding
	Settings.set_order_binding("hold", prev_hold)


func test_an_armed_click_on_a_routing_friendly_is_refused_not_a_move() -> void:
	var s := _reinforce_setup()
	var sm = s["sm"]
	var b = s["battle"]
	var host: Unit = s["host"]
	host.state = Unit.State.ROUTING
	host.remove_from_group("units")
	host.add_to_group("routers")
	sm._arm_reinforce(BattleScript.ReinforceAxis.FILES)
	sm._issue_order(host.position)
	assert_true(b._pending_orders.is_empty(), "the routing host reaches the guard and is refused")
	assert_eq(sm._armed_reinforce, BattleScript.ReinforceAxis.NONE, "and the arm is consumed")


func test_a_mixed_selection_is_refused_as_a_whole() -> void:
	var s := _reinforce_setup()
	var sm = s["sm"]
	var b = s["battle"]
	var second := _unit()
	second.uid = 13
	second.position = Vector2(100, 200)
	second.weapon_type_id = LoadoutRegistry.WEAPON_SPEAR   # cannot interleave into the host
	b._by_uid[13] = second
	sm._selected.append(second)
	assert_ne(sm._reinforce_refusal(s["host"]), "",
			"one unqualified regiment refuses the whole selection up front")
	sm._arm_reinforce(BattleScript.ReinforceAxis.FILES)
	sm._issue_order(s["host"].position)
	assert_true(b._pending_orders.is_empty(), "so nothing is queued for either regiment")


func test_a_unit_that_breaks_leaves_the_selection_and_stays_out_when_it_rallies() -> void:
	var sm := _sm()
	var hud := _StubPanelHud.new()
	sm._hud = hud
	var steady := _unit()
	var broken := _unit()
	sm._select(steady)
	sm._select(broken)
	sm._refresh_hud()
	assert_eq(sm._live_selected_units(), [steady, broken], "precondition: both are selected")
	broken._rout()
	sm._refresh_hud()
	assert_eq(sm._live_selected_units(), [steady], "the broken unit is out, the steady one stays")
	broken._rally()
	sm._refresh_hud()
	assert_eq(broken.state, Unit.State.IDLE, "precondition: it rallied")
	assert_false(broken.selected, "it is not marked")
	assert_eq(sm._live_selected_units(), [steady], "and it takes no order until it is selected again")
