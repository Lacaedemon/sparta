extends GutTest
## A block whose men keep on each other is sent to a mark close beside friends who stand, where it could not stand with
## its front the way it goes (FrontThatFits). It goes there by the flank, its depth beside them, and where no front
## fits its march ends as near as one does. Before, it wheeled its front onto the way and pushed at them for good.

const HALF := Vector2(60, 20)
const BODY := 4.5
const FRIENDS := Vector2(1000, 760)

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## A line of friends whose near side runs along y = 40, east of x = 200.
func _line() -> Array[KeepOffBox]:
	return [KeepOffBox.new(Rect2(200, 40, 300, 60), 0.0)]


func _front(to: Vector2, now: Vector2, boxes: Array[KeepOffBox] = _line()) -> Vector2:
	return FrontThatFits.on(boxes, Vector2.ZERO, to, now, HALF, BODY)


func test_the_front_goes_the_way_where_there_is_room_for_it() -> void:
	assert_eq(_front(Vector2(120, 0), Vector2.UP), Vector2.RIGHT, "short of the line")
	assert_eq(_front(Vector2(300, 0), Vector2.UP, []), Vector2.RIGHT, "or with nobody there")


func test_close_beside_the_line_it_keeps_a_front_that_gets_it_there() -> void:
	assert_eq(_front(Vector2(300, 0), Vector2.UP), Vector2.UP)
	assert_eq(_front(Vector2(300, 0), Vector2.DOWN), Vector2.DOWN)


func test_from_another_front_it_turns_square_to_its_way_the_nearer_way_round() -> void:
	var to := Vector2(300, 0)
	var up: Vector2 = _front(to, Vector2.UP.rotated(0.8))
	assert_almost_eq(up, Vector2.UP, Vector2(1e-4, 1e-4))
	var down: Vector2 = _front(to, Vector2.DOWN.rotated(0.8))
	assert_almost_eq(down, Vector2.DOWN, Vector2(1e-4, 1e-4))


func test_with_no_front_that_fits_it_goes_the_way() -> void:
	var between: Array[KeepOffBox] = [KeepOffBox.new(Rect2(200, 10, 300, 60), 0.0)]
	assert_eq(_front(Vector2(300, 0), Vector2.UP, between), Vector2.RIGHT)


func _keeping(at: Vector2, men: int, files: int, south: int) -> Dictionary:
	return {"team": 0, "type": "Infantry", "x": at.x, "y": at.y, "count": men, "frontage": files,
			"facing": [0, south], "file_major_reform": true, "relational_keeping": true}


## The friends, 120 men in 15 files who stand facing south, and `men` facing north or south, with `rock`.
func _start(men: int, files: int, from: Vector2, south: int, rock: Rect2) -> Array[Unit]:
	Replay.forced_seed = 2137
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.terrain = []
	_battle.scenario = [_keeping(FRIENDS, 120, 15, 1), _keeping(from, men, files, south)]
	add_child(_battle)
	for _i in range(8):
		await get_tree().physics_frame
	if rock.has_area():
		PathField.active.block_rect(rock)
	var out: Array[Unit] = []
	for child in _battle._units.get_children():
		if child is Unit:
			out.append(child)
	out.sort_custom(func(a: Unit, b: Unit) -> bool: return a.uid < b.uid)
	return out


## Sends the block of `units` to `dest`: how many ticks its march takes, -1 if it has not ended within `ticks`.
func _march(units: Array[Unit], dest: Vector2, ticks: int) -> int:
	_battle.enqueue_order([units[1].uid], dest, -1)
	for t in range(ticks):
		await get_tree().physics_frame
		if not units[1].has_move_target and units[1].current_order == null and t > 100:
			gut.p("took %d, at %s" % [t, units[1].position])
			return t
	return -1


## The least distance between a man of one of `units` and a man of the other.
func _nearest(units: Array[Unit]) -> float:
	var out: float = INF
	for p in units[1]._sim_soldier_pos:
		for q in units[0]._sim_soldier_pos:
			out = minf(out, p.distance_to(q))
	return out


## Up past the line's flank and then along behind it: the way comes in from its side.
func _goes_close_behind(men: int, files: int, south: int) -> void:
	var units: Array[Unit] = await _start(men, files, Vector2(560, 1000), south, Rect2())
	var dest := Vector2(1040, 635)
	assert_gt(await _march(units, dest, 3200), 0, "its march ends")
	assert_lt(units[1].position.distance_to(dest), 3.0, "on its mark")   # tuned in wu
	assert_gt(_nearest(units), 2.0 * units[0].soldier_body_radius(), "with room between them")
	assert_lt(units[0].position.distance_to(FRIENDS), 3.0, "its friends stand where they stood")   # tuned in wu


func test_a_block_goes_close_behind_a_line_from_the_side() -> void:
	await _goes_close_behind(40, 10, -1)


func test_so_does_one_whose_men_first_turn_about() -> void:
	await _goes_close_behind(40, 10, 1)


func test_so_does_a_squad() -> void:
	await _goes_close_behind(30, 8, -1)


## Between the friends and rock no front of the block fits where it is sent.
func test_where_no_front_fits_the_march_ends_as_near_as_one_does() -> void:
	var units: Array[Unit] = await _start(60, 15, Vector2(960, 1000), -1, Rect2(1150, 380, 250, 200))
	assert_gt(await _march(units, Vector2(1060, 480), 3200), 0, "its march ends")
	assert_gt(units[1].position.x, 1000.0, "beyond the friends' near corner")   # tuned in wu
	assert_gt(_nearest(units), 2.0 * units[0].soldier_body_radius(), "with room between them")
