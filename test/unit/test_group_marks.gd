extends GutTest
## Marks of units ordered off together (GroupMark, GroupMarksApart): the line keeps its shape at the
## field's edge, no unit is sent onto the ground of the one ahead of it, and every march ends.

var _battle: Node2D
var _field := Rect2(0, 0, 1600, 1200)


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.queue_free()
	_battle = null
	await get_tree().physics_frame


## Friendly blocks, each [type, x, y, count], on a bare field.
func _line(blocks: Array) -> Array[Unit]:
	Replay.forced_seed = 2141
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.scenario = blocks.map(func(b: Array) -> Dictionary:
		return {"team": 0, "type": b[0], "x": b[1], "y": b[2], "count": b[3], "facing": [0, 1]})
	_battle.field = _field
	_battle.terrain = []
	add_child(_battle)
	for _i in range(4):
		await get_tree().physics_frame
	var out: Array[Unit] = []
	for uid in range(blocks.size()):
		out.append(_battle._unit_by_uid(uid))
	return out


func _uids(units: Array[Unit]) -> Array:
	return units.map(func(u: Unit) -> int: return u.uid)


func _middle(units: Array[Unit]) -> Vector2:
	return _battle._centroid_of_uids(_uids(units))


## Where a unit has been sent, whether or not it has begun its march there.
func _mark(u: Unit) -> Vector2:
	return u.current_order.target_pos


func _share(a: Unit, at_a: Vector2, b: Unit, at_b: Vector2) -> float:
	return GroupMarksApart.shared(a, at_a, a.ranks_on_arrival(at_a, false), b, at_b,
			b.ranks_on_arrival(at_b, false))


func test_a_line_ordered_off_the_field_halts_at_its_edge_in_line() -> void:
	var units: Array[Unit] = await _line([["Infantry", 500, 500, 60], ["Infantry", 800, 500, 60],
			["Infantry", 1100, 500, 60]])
	var stood: Array = units.map(func(u: Unit) -> Vector2: return u.position)
	var told := []
	units[2].order_outcome_reported.connect(func(r: OrderOutcomeReport) -> void: told.append(r))
	_battle.enqueue_order(_uids(units), Vector2(1500, 600), -1)
	var way: Vector2 = _mark(units[2]) - stood[2]
	assert_gt(way.x, 100.0, "the line goes towards the edge")
	assert_lt(way.x, 500.0, "but not as far as it was sent")
	for i in range(3):
		assert_lt((_mark(units[i]) - stood[i]).distance_to(way), 0.01, "unit %d keeps its place in line" % i)
		assert_eq(units[i].clamp_order_destination(_mark(units[i])), _mark(units[i]), "unit %d fits there" % i)
	assert_eq(told.size(), 0, "no unit has to pull its own mark back")


func test_the_unit_that_would_leave_the_field_says_so_once() -> void:
	var units: Array[Unit] = await _line([["Infantry", 500, 500, 60], ["Infantry", 1100, 500, 60]])
	var told: Array[OrderOutcomeReport] = []
	var middle: Vector2 = _middle(units)
	var given: Vector2 = GroupMark.given(units, middle, middle + Vector2(600, 0),
			func(r: OrderOutcomeReport) -> void: told.append(r))
	assert_lt(given.x, middle.x + 600.0, "the mark is moved")
	assert_eq(told.size(), 1)
	assert_eq(told[0].unit, units[1], "the unit nearest the edge")
	assert_eq(told[0].reason, OrderOutcomeReport.Reason.CLAMPED_FIELD_EDGE)
	assert_eq(GroupMark.given(units, middle, middle + Vector2(50, 0)), middle + Vector2(50, 0),
			"a mark the line fits on is left as it is")


func test_a_unit_ordered_alone_is_left_to_its_own_pull_back() -> void:
	var units: Array[Unit] = await _line([["Infantry", 1100, 500, 60]])
	assert_eq(GroupMark.on_field(units, Vector2(900, 0)), Vector2(900, 0))


## A line on the edge already can march along it, and is not driven off it or stopped by it.
func test_a_line_on_the_edge_marches_along_it() -> void:
	var units: Array[Unit] = await _line([["Infantry", 1100, 500, 60], ["Infantry", 1590, 500, 60]])
	assert_eq(GroupMark.on_field(units, Vector2(200, 300)), Vector2(0, 300))


## Archers in loose order turn to march, and reach farther back that way than they stood wide.
func test_a_unit_behind_is_not_sent_onto_the_ground_of_the_one_ahead() -> void:
	var units: Array[Unit] = await _line([["Infantry", 300, 505, 120], ["Archers", 651, 460, 90]])
	var way := Vector2(299, 79)
	assert_gt(_share(units[0], units[0].position + way, units[1], units[1].position + way), 100.0,
			"precondition: as far on as the other, it would stand among its men")
	var middle: Vector2 = _middle(units)
	var marks: Dictionary = GroupMarksApart.marks(units, middle, middle + way)
	assert_eq(marks[1], middle + way + (units[1].position - middle), "the one ahead goes where it was sent")
	assert_almost_eq(_share(units[0], marks[0], units[1], marks[1]), 0.0, 1.0)
	var went: Vector2 = marks[0] - units[0].position
	assert_gt(went.dot(way) / way.length(), 0.6 * way.length(), "it halts only just short")
	assert_almost_eq(went.cross(way.normalized()), 0.0, 0.1, "on its own way")


func test_units_beside_each_other_keep_their_places() -> void:
	var units: Array[Unit] = await _line([["Spearmen", 300, 500, 140], ["Infantry", 471, 505, 120]])
	var middle: Vector2 = _middle(units)
	for way: Vector2 in [Vector2(0, 250), Vector2(-40, -100), Vector2(60, 200)]:
		var marks: Dictionary = GroupMarksApart.marks(units, middle, middle + way)
		for u in units:
			assert_lt((marks[u.uid] as Vector2).distance_to(u.position + way), 0.01, "%s going %s" % [u.uid, way])


func test_units_standing_among_each_other_are_let_be() -> void:
	var units: Array[Unit] = await _line([["Infantry", 500, 505, 120], ["Archers", 600, 460, 90]])
	var middle: Vector2 = _middle(units)
	var marks: Dictionary = GroupMarksApart.marks(units, middle, middle + Vector2(299, 79))
	for u in units:
		assert_lt((marks[u.uid] as Vector2).distance_to(u.position + Vector2(299, 79)), 0.01)


func test_both_marches_end_when_one_follows_the_other() -> void:
	var units: Array[Unit] = await _line([["Infantry", 300, 505, 120], ["Archers", 651, 460, 90]])
	_battle.enqueue_order(_uids(units), _middle(units) + Vector2(299, 79), -1)
	var ended := {}
	for t in range(1600):
		await get_tree().physics_frame
		for u in units:
			if u.current_order == null and not ended.has(u.uid):
				ended[u.uid] = [t, u.position.distance_to(u.requested_move_target)]
		if ended.size() == 2:
			break
	gut.p("ended: %s" % ended)
	assert_eq(ended.size(), 2, "both marches end")
	for uid: int in ended:
		assert_lt(ended[uid][1], 10.0, "unit %d on its mark" % uid)


## The overlay shows a leg added in a pause where the units will be sent.
func test_a_leg_added_in_a_pause_is_shown_where_it_will_lead() -> void:
	var units: Array[Unit] = await _line([["Infantry", 500, 500, 60], ["Infantry", 1100, 500, 60]])
	var to: Vector2 = _middle(units) + Vector2(600, 40)
	_battle.enqueue_order(_uids(units), to, _battle.ORDER_APPEND_WAYPOINT)
	var shown: Array = units.map(func(u: Unit) -> Vector2: return _battle.pending_append_points_for(u)[0])
	await get_tree().physics_frame
	await get_tree().physics_frame
	for u in units:
		assert_not_null(u.current_order)
		assert_lt(_mark(u).distance_to(shown[u.uid]), 0.01)
	assert_lt(shown[1].x, units[1].position.x + 599.0, "precondition: the edge moved the mark")


## A block held back as fast as it steps on stands, whatever pace it is told to make.
func test_a_march_is_over_once_the_block_comes_no_nearer() -> void:
	var u: Unit = (await _line([["Infantry", 500, 500, 60]]))[0]
	_battle.process_mode = Node.PROCESS_MODE_DISABLED
	var from: Vector2 = u.position
	u.move_target = from + Vector2(100, 0)
	for i in range(30):
		u.position = from + Vector2(2.0 * i, 0)
		assert_false(u._comes_no_nearer(u.move_target, 0.1), "it gains ground")
	var over: int = -1
	for i in range(20):
		u.position = from + Vector2(58.0 + 0.2 * (i % 2), 0)   # jostled to and fro
		if u._comes_no_nearer(u.move_target, 0.1) and over < 0:
			over = i
	assert_between(over, 8, 11, "it has stood a second")
	u.move_target = from + Vector2(100, 10)
	assert_false(u._comes_no_nearer(u.move_target, 0.1), "a new march starts over")
