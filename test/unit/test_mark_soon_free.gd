extends "res://test/helpers/river_case.gd"
## A block that comes to its mark and finds friends there who are to march off (MarkSoonFree).

const WIDE: Array = [{"from": 560, "to": 1000, "depth_m": 0.4}]


## Eighty foot coming out of the ford, bound for `mark`, and thirty at (584, 740) who wait their turn to go over.
func _meet(mark: Vector2) -> Array[Unit]:
	var units: Array[Unit] = await _start(WIDE,
			[_foot(80, Vector2(706, 440)), _foot(30, Vector2(584, 740)).merged({"facing": [0, -1]}, true)])
	_battle.enqueue_order([units[0].uid], mark, -1)
	_battle.enqueue_order([units[1].uid], Vector2(620, 100), -1)
	return units


func _until(done: Callable, ticks: int) -> bool:
	for _t in range(ticks):
		await get_tree().physics_frame
		if done.call():
			return true
	return false


func test_it_waits_short_of_them_and_goes_on_once_they_have_left() -> void:
	var units: Array[Unit] = await _meet(Vector2(600, 750))
	var waited: bool = await _until(func() -> bool: return units[0]._waits_for_mark, 2500)
	assert_true(waited, "they stand on its mark, and are to go over the ford")
	assert_gt(units[0].position.distance_to(units[0].move_target), 50.0, "it halts short of them")
	assert_not_null(units[0].current_order, "and keeps its order")
	assert_null(FordTurn.waits_for(units[1], units[1].move_target), "so their turn has come")
	var done: bool = await _until(func() -> bool: return units[0].current_order == null, 4000)
	assert_true(done)
	assert_lt(await _off(units[0], Vector2(600, 750)), 15.0, "it comes to its mark")
