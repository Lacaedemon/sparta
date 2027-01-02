extends GutTest
## The selected-unit info panel's walk_advance / reform_before_move checkboxes and
## file_major_reform_mode cycle button: hidden with no unit shown, reflecting the FIRST
## selected unit's own values when one is, and routing a click through SelectionManager to
## the whole current selection.

const HUDScript = preload("res://scripts/HUD.gd")
const UnitScript = preload("res://scripts/Unit.gd")
const BattleScript = preload("res://scripts/Battle.gd")
const SelectionManagerScript = preload("res://scripts/SelectionManager.gd")


## Stand-in for SelectionManager so the formation-popup handler can be exercised
## without a live Battle.enqueue_formation path. Duck-typed: HUD's _sel_mgr is untyped.
class SelStub:
	var units: Array = []
	func set_formation_to(_id: int) -> void:
		pass
	func has_selection() -> bool:
		return not units.is_empty()
	func _live_selected_units() -> Array:
		return units


func _hud() -> CanvasLayer:
	var hud = HUDScript.new()
	add_child_autofree(hud)   # runs _ready(): builds the menu, info panel, checkboxes
	return hud


func _unit() -> Unit:
	var u: Unit = UnitScript.new()
	add_child_autofree(u)
	return u


func test_checkboxes_hidden_with_no_unit_selected() -> void:
	var hud := _hud()
	assert_false(hud._walk_advance_check.visible, "walk_advance checkbox starts hidden")
	assert_false(hud._reform_before_move_check.visible, "reform_before_move checkbox starts hidden")
	assert_false(hud._file_major_reform_btn.visible, "file_major_reform_mode button starts hidden")


func test_show_unit_reveals_and_syncs_the_checkboxes() -> void:
	var hud := _hud()
	var u := _unit()
	u.walk_advance = true
	u.reform_before_move = false
	u.file_major_reform_mode = UnitScript.ReformMode.ROW_MAJOR
	hud.show_unit(u, 1)
	assert_true(hud._walk_advance_check.visible, "showing a unit reveals the checkbox")
	assert_true(hud._reform_before_move_check.visible, "and the other one")
	assert_true(hud._file_major_reform_btn.visible, "and the file_major_reform_mode button")
	assert_true(hud._walk_advance_check.button_pressed, "the checkbox reflects the unit's own value")
	assert_false(hud._reform_before_move_check.button_pressed, "for both settings")
	assert_eq(hud._file_major_reform_btn.text, "Reform: Row-major",
		"the button label reflects the unit's own mode")


func test_show_unit_reflects_the_first_selected_units_value() -> void:
	# group_count > 1 shows "(+N more)" in the label but still reflects the FIRST unit
	# passed -- the same convention _refresh_hud/show_unit already use for every other
	# per-unit stat in the panel.
	var hud := _hud()
	var lead := _unit()
	lead.walk_advance = true
	hud.show_unit(lead, 3)
	assert_true(hud._walk_advance_check.button_pressed, "the checkbox shows the lead unit's value")


func test_clear_unit_hides_the_checkboxes() -> void:
	var hud := _hud()
	var u := _unit()
	hud.show_unit(u, 1)
	hud.clear_unit()
	assert_false(hud._walk_advance_check.visible, "clearing the selection hides the checkbox")
	assert_false(hud._reform_before_move_check.visible, "and the other one")
	assert_false(hud._file_major_reform_btn.visible, "and the file_major_reform_mode button")


func test_walk_advance_checkbox_toggle_writes_the_whole_selection() -> void:
	var hud := _hud()
	var sm := SelectionManagerScript.new()
	autofree(sm)
	var b := BattleScript.new()
	autofree(b)
	sm._battle = b
	var u1 := UnitScript.new()
	add_child_autofree(u1)
	u1.uid = 1
	u1.walk_advance = false
	var u2 := UnitScript.new()
	add_child_autofree(u2)
	u2.uid = 2
	u2.walk_advance = false
	b._by_uid[1] = u1
	b._by_uid[2] = u2
	sm._select(u1)
	sm._select(u2)
	hud._sel_mgr = sm

	hud._on_walk_advance_toggled(true)
	assert_true(u1.walk_advance, "the checkbox toggle applies to every selected unit")
	assert_true(u2.walk_advance, "not just the lead one")


func test_press_in_by_checkbox_and_by_alt_i_writes_the_whole_selection() -> void:
	var hud := _hud()
	var sm := SelectionManagerScript.new()
	autofree(sm)
	var b = BattleScript.new()
	autofree(b)
	sm._battle = b
	hud._on_press_in_toggled(true)   # no selection manager yet: nothing to order
	sm._toggle_press_in()
	sm.set_selected_press_in(true)
	assert_true(b._pending_orders.is_empty(), "nobody is selected, so nobody is ordered")
	var pair: Array[Unit] = []
	for uid in [1, 2]:
		var u := UnitScript.new()
		add_child_autofree(u)
		u.uid = uid
		b._by_uid[uid] = u
		sm._select(u)
		pair.append(u)
	hud._sel_mgr = sm
	sm._hud = hud
	hud.show_unit(pair[0], 2)
	assert_true(hud._press_in_check.visible and not hud._press_in_check.button_pressed, "they wait unless told")
	hud._on_press_in_toggled(true)
	for u in pair:
		assert_eq(u.behind_the_fight, BehindTheFight.Way.PRESS_ON, "both are ordered in")
	var key := InputEventKey.new()
	key.keycode = KEY_I
	key.physical_keycode = KEY_I
	key.pressed = true
	key.alt_pressed = true
	assert_true(sm._dispatch_key(key))
	for u in pair:
		assert_eq(u.behind_the_fight, BehindTheFight.Way.WAIT, "Alt+I has them wait again")
	assert_false(hud._press_in_check.button_pressed, "and the box shows it")
	assert_string_contains(hud._flash_label.text, "wait behind")
	Replay.mode = Replay.Mode.PLAYBACK
	sm._toggle_press_in()
	sm.set_selected_press_in(true)
	Replay.mode = Replay.Mode.IDLE
	assert_eq(pair[0].behind_the_fight, BehindTheFight.Way.WAIT, "no orders while a replay plays")
	hud.clear_unit()
	assert_false(hud._press_in_check.visible)


func test_reform_before_move_checkbox_toggle_writes_the_whole_selection() -> void:
	var hud := _hud()
	var sm := SelectionManagerScript.new()
	autofree(sm)
	var b := BattleScript.new()
	autofree(b)
	sm._battle = b
	var u := UnitScript.new()
	add_child_autofree(u)
	u.uid = 1
	u.reform_before_move = true
	b._by_uid[1] = u
	sm._select(u)
	hud._sel_mgr = sm

	hud._on_reform_before_move_toggled(false)
	assert_false(u.reform_before_move, "the checkbox toggle writes reform_before_move")


func test_file_major_reform_button_press_cycles_the_whole_selection() -> void:
	var hud := _hud()
	var sm := SelectionManagerScript.new()
	autofree(sm)
	var b := BattleScript.new()
	autofree(b)
	sm._battle = b
	var u1 := UnitScript.new()
	add_child_autofree(u1)
	u1.uid = 1
	u1.file_major_reform_mode = UnitScript.ReformMode.FILE_MAJOR
	var u2 := UnitScript.new()
	add_child_autofree(u2)
	u2.uid = 2
	u2.file_major_reform_mode = UnitScript.ReformMode.FILE_MAJOR
	b._by_uid[1] = u1
	b._by_uid[2] = u2
	sm._select(u1)
	sm._select(u2)
	hud._sel_mgr = sm

	hud._on_file_major_reform_pressed()
	assert_eq(u1.file_major_reform_mode, UnitScript.ReformMode.ROW_MAJOR,
		"the button press cycles every selected unit one step past the lead's File-major")
	assert_eq(u2.file_major_reform_mode, UnitScript.ReformMode.ROW_MAJOR, "not just the lead one")


func test_walk_advance_checkbox_toggle_is_a_noop_with_no_selection_manager() -> void:
	# A HUD instantiated standalone (as in these tests, or before Battle assigns a
	# SelectionManager sibling) must not error if the checkbox fires before _sel_mgr
	# resolves.
	var hud := _hud()
	hud._sel_mgr = null
	hud._on_walk_advance_toggled(true)   # must not error
	hud._on_reform_before_move_toggled(true)   # must not error
	hud._on_file_major_reform_pressed()   # must not error
	assert_null(hud._sel_mgr, "sanity: still no SelectionManager after the no-op toggles")


func test_ctrl_bar_update_reform_is_a_noop_with_no_unit() -> void:
	# Mirrors _ctrl_bar_update_formation's own null-unit guard: called with no unit shown
	# (e.g. right after _build_ctrl_bar, before any selection), it must leave the button's
	# state untouched rather than erroring on a null unit.reform_before_move read.
	var hud := _hud()
	var before: bool = hud._ctrl_reform_btn.button_pressed
	hud._ctrl_bar_update_reform(null)
	assert_eq(hud._ctrl_reform_btn.button_pressed, before,
		"the quick-toggle button is untouched when no unit is passed")


func test_refresh_formation_menu_labels_is_a_noop_without_a_unit() -> void:
	var hud := _hud()
	hud._refresh_formation_menu_labels(null)
	assert_eq(hud._ctrl_formation_btn.text, "0.9 m ▾",
			"null unit leaves the default infantry pyknosis interval")


func test_formation_popup_falls_back_to_infantry_interval_without_selection() -> void:
	var hud := _hud()
	hud._sel_mgr = null
	hud._on_formation_popup_id(UnitScript.FORMATION_LOOSE)
	assert_eq(hud._ctrl_formation_btn.text, "1.8 m ▾",
			"no selection stamps the infantry open-order label")


func test_formation_popup_keeps_cavalry_anisotropic_label() -> void:
	var hud := _hud()
	var stub := SelStub.new()
	var cav := _unit()
	cav.is_cavalry = true
	cav.file_pitch = UnitScript.CAV_MARK_RADIUS * 2.0
	cav.rank_pitch = UnitScript.CAV_MARK_RADIUS * 6.0
	stub.units = [cav]
	hud._sel_mgr = stub
	hud._on_formation_popup_id(UnitScript.FORMATION_NORMAL)
	assert_eq(hud._ctrl_formation_btn.text, "2 x 6 m ▾",
			"a cavalry selection keeps file x rank metres, not the 0.9 m infantry default")
	var popup: PopupMenu = hud._ctrl_formation_btn.get_popup()
	var loose_idx: int = popup.get_item_index(UnitScript.FORMATION_LOOSE)
	assert_eq(popup.get_item_text(loose_idx), "4 x 12 m",
			"the menu previews Loose as 4x the cavalry Tight floor")
	var tight_idx: int = popup.get_item_index(UnitScript.FORMATION_TIGHT)
	assert_eq(popup.get_item_text(tight_idx), "1 x 3 m locked",
			"the menu previews Tight as the authored knee-to-knee floor")
