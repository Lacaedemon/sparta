extends GutTest
## Units drawn up in company columns: deep, narrow, and far enough apart to reach both ends of
## the dragged line (Xenophon, Anabasis 4.8.10-13).

const Columns := preload("res://scripts/CompanyColumns.gd")
const SelectionManagerScript := preload("res://scripts/SelectionManager.gd")
const HUDScript := preload("res://scripts/HUD.gd")
const UnitScript := preload("res://scripts/Unit.gd")
const MODE := SelectionManagerScript.FormUpDist.COMPANY_COLUMNS
const GAP := SelectionManagerScript.MULTI_FORM_UP_GAP


func _unit(men: int) -> Unit:
	var u: Unit = UnitScript.new()
	u.max_soldiers = men
	add_child_autofree(u)
	return u


func _edges(slice: Dictionary) -> Vector2:
	var half: float = float(int(slice["files"]) - 1) * slice["unit"].file_pitch_wu() * 0.5
	return Vector2(slice["center"].x - half, slice["center"].x + half)


func test_a_column_is_three_times_as_deep_as_it_is_wide() -> void:
	assert_eq(Columns.files_for(108), 6, "six abreast and eighteen deep")
	assert_eq(Columns.files_for(108, 12.0), 3, "three abreast and thirty-six deep, when asked")
	assert_eq(Columns.files_for(108, 0.0), 10, "never wider than it is deep")
	assert_eq(Columns.files_for(0), 1)


func test_the_outermost_columns_stand_at_the_ends_of_the_line() -> void:
	var sm = SelectionManagerScript.new()
	add_child_autofree(sm)
	var units: Array = [_unit(108), _unit(48), _unit(108)]
	var out: Array = sm._form_up_slices(units, Vector2(100, 50), Vector2(1300, 50), MODE)
	assert_eq(out.size(), 3)
	assert_almost_eq(_edges(out[0]).x, 100.0, 0.01, "the left column's left file")
	assert_almost_eq(_edges(out[2]).y, 1300.0, 0.01, "the right column's right file")
	var left: float = _edges(out[1]).x - _edges(out[0]).y
	var right: float = _edges(out[2]).x - _edges(out[1]).y
	assert_almost_eq(left, right, 0.01, "the same ground on both sides of the middle one")
	assert_gt(left, _edges(out[0]).y - _edges(out[0]).x, "and more of it than a column is wide")
	for s in out:
		assert_almost_eq(s["center"].y, 50.0, 0.01, "all on the line")


func test_the_dragged_length_sets_the_gaps_and_not_the_columns() -> void:
	var units: Array = [_unit(108), _unit(108)]
	var near: Array = Columns.slices(units, Vector2.ZERO, Vector2(600, 0), GAP)
	var far: Array = Columns.slices(units, Vector2.ZERO, Vector2(1200, 0), GAP)
	assert_eq(near[0]["files"], far[0]["files"])
	assert_almost_eq(_edges(far[1]).x - _edges(far[0]).y,
			_edges(near[1]).x - _edges(near[0]).y + 600.0, 0.01)


func test_columns_are_made_narrower_to_fit_a_short_line() -> void:
	var units: Array = [_unit(108), _unit(108), _unit(108)]
	var out: Array = Columns.slices(units, Vector2.ZERO, Vector2(150, 0), GAP)
	assert_lt(int(out[0]["files"]), 6)
	assert_gte(_edges(out[0]).x, -0.01)
	assert_lte(_edges(out[2]).y, 150.01)
	assert_gte(_edges(out[1]).x - _edges(out[0]).y, GAP - 0.01, "with ground left between them")


func test_single_files_that_do_not_fit_run_past_both_ends_alike() -> void:
	var units: Array = [_unit(108), _unit(108), _unit(108)]
	var out: Array = Columns.slices(units, Vector2.ZERO, Vector2(10, 0), GAP)
	assert_eq(int(out[1]["files"]), 1)
	assert_almost_eq(out[1]["center"].x, 5.0, 0.01)
	assert_almost_eq(out[2]["center"].x - out[1]["center"].x, GAP, 0.01)


func test_the_menu_offers_company_columns_and_leaves_them_out_of_the_cycle() -> void:
	var was: int = Settings.form_up_dist_default
	var cycle: Array = Settings.form_up_dist_cycle.duplicate()
	Settings.form_up_dist_cycle = [SelectionManagerScript.FormUpDist.EQUAL_DEPTH]
	var hud = HUDScript.new()
	add_child_autofree(hud)
	var popup: PopupMenu = hud._menu_button.get_popup()
	var item: int = popup.get_item_index(HUDScript.MENU_FORMUP_COMPANY_COLUMNS)
	var ticked: int = popup.get_item_index(HUDScript.MENU_FORMUP_CYCLE_COMPANY_COLUMNS)
	assert_gte(item, 0)
	assert_false(popup.is_item_checked(ticked), "Y does not come to it until it is ticked")
	hud._on_menu_id(HUDScript.MENU_FORMUP_COMPANY_COLUMNS)
	assert_eq(Settings.form_up_dist_default, MODE, "a battle can start with it")
	assert_true(popup.is_item_checked(ticked))
	Settings.form_up_dist_default = was
	Settings.form_up_dist_cycle = cycle
