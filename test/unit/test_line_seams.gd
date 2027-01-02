extends GutTest
## The ground a dragged line leaves between two units: half a file of each, so that horse have the room
## beside their neighbours that they have in their own ranks.

const SelectionManagerScript := preload("res://scripts/SelectionManager.gd")
const UnitScript := preload("res://scripts/Unit.gd")
const LEFT := Vector2(0, 100)
const RIGHT := Vector2(1500, 100)

var _sm: Node = null


func before_each() -> void:
	_sm = SelectionManagerScript.new()
	add_child_autofree(_sm)


func _unit(men: int, horse: bool = false) -> Unit:
	var u: Unit = UnitScript.new()
	u.max_soldiers = men
	u.is_cavalry = horse
	if horse:
		u.file_pitch = 40.0
	add_child_autofree(u)
	return u


## The ground between the end man of each slice and the end man of the next.
func _gaps(slices: Array) -> Array[float]:
	var out: Array[float] = []
	for i in range(1, slices.size()):
		var half: float = 0.0
		for s: Dictionary in [slices[i - 1], slices[i]]:
			half += float(int(s["files"]) - 1) * s["unit"].file_pitch_wu() * 0.5
		out.append(slices[i]["center"].x - slices[i - 1]["center"].x - half)
	return out


func test_horse_have_room_beside_foot_and_beside_horse() -> void:
	var units: Array = [_unit(48), _unit(40, true), _unit(40, true)]
	var foot: float = units[0].file_pitch_wu()
	var horse: float = units[1].file_pitch_wu()
	assert_gt(horse, foot, "a rider's file is the wider")
	for mode in [SelectionManagerScript.FormUpDist.EQUAL_DEPTH_SPACE, SelectionManagerScript.FormUpDist.EQUAL_WIDTH]:
		var gaps: Array[float] = _gaps(_sm._form_up_slices(units, LEFT, RIGHT, mode))
		assert_almost_eq(gaps[0], (foot + horse) * 0.5, 0.01, "half a file of each")
		assert_almost_eq(gaps[1], horse, 0.01, "two troops stand as two files of one do")
		assert_gt(gaps[1], 2.0 * units[1].soldier_body_radius(), "so their horses do not touch")


func test_columns_of_horse_stand_no_nearer_than_their_files() -> void:
	var units: Array = [_unit(40, true), _unit(40, true), _unit(40, true)]
	for gap: float in _gaps(_sm._form_up_slices(units, LEFT, Vector2(200, 100),
			SelectionManagerScript.FormUpDist.COMPANY_COLUMNS)):
		assert_gte(gap, units[0].file_pitch_wu() - 0.01)


func test_close_files_still_leave_the_least_gap() -> void:
	var units: Array = [_unit(48), _unit(48)]
	assert_eq(_sm._seams(units, 50.0), [50.0] as Array[float], "the least gap, when it is the wider")
	assert_eq(_sm._seams([units[0]]), [] as Array[float], "one unit has no neighbour")
