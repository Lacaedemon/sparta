extends GutTest
## A block whose men turned to a flank or about where they stood and are then sent on (GuideFlank.goes_as_turned):
## they walk off as they stand, each still keeping on the men who stood before and beside him.

## The march ordered, wu: longer than the block is wide or deep.
const MARCH := 400.0
## The longest the march may take, in ticks.
const MARCH_TICKS := 1500
## How far a man may come off the place he set out in beside the others, wu: less than half the distance between
## two men in close order, so nobody comes to stand where another stood.
const KEPT := 9.0

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## `count` spearmen in ten files at (900, 500) on open ground, facing south, once `turn` has turned them where
## they stand. They keep on each other if `keep`.
func _turned(turn: Callable, keep: bool, count: int = 40) -> Unit:
	Replay.forced_seed = 2049
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true   # set before add_child so Battle._ready reads it
	_battle.field = Rect2(0, 0, 1800, 1000)
	_battle.terrain = []
	_battle.scenario = [{"team": 0, "type": "Spearmen", "x": 900, "y": 500, "count": count, "frontage": 10,
			"facing": [0, 1], "file_major_reform": true, "relational_keeping": keep}]
	add_child(_battle)
	for _i in range(8):
		await get_tree().physics_frame
	var u: Unit = Array(_battle._units.get_children()).filter(func(o: Node) -> bool: return o is Unit)[0]
	turn.call(u)
	for _i in range(150):
		await get_tree().physics_frame
	assert_false(u.is_maneuver_turning(), "precondition: the turn is made")
	return u


## Each man of `u` from the middle of them all.
func _stand(u: Unit) -> PackedVector2Array:
	var middle := Vector2.ZERO
	for p: Vector2 in u._sim_soldier_pos:
		middle += p / u.soldiers
	return Transform2D(0.0, -middle) * u._sim_soldier_pos


## Sends `u` on the way it looks. How far any man came off where he set out in beside the others, at the worst.
func _march(u: Unit) -> float:
	var set_out: PackedVector2Array = _stand(u)
	_battle.enqueue_order([u.uid], u.position + u.facing * MARCH, -1)
	var worst: float = 0.0
	for _t in range(MARCH_TICKS):
		await get_tree().physics_frame
		var now: PackedVector2Array = _stand(u)
		for i in range(u.soldiers):
			worst = maxf(worst, now[i].distance_to(set_out[i]))
		if u.current_order == null:
			break
	assert_null(u.current_order, "the march ends")
	return worst


func test_men_who_turned_where_they_stood_march_off_as_they_stand() -> void:
	var turns: Dictionary = {"to the left": func(b: Unit) -> void: b.quarter_turn(-1),
			"to the right": func(b: Unit) -> void: b.quarter_turn(1),
			"about": func(b: Unit) -> void: b.conversio()}
	for turn: String in turns:
		var u: Unit = await _turned(turns[turn], true, 37)   # three of the files are a man short
		var from: Vector2 = u.position
		var way: Vector2 = u.facing
		var worst: float = await _march(u)
		assert_lt(worst, KEPT, "%s: each marches beside the men he stood by (%.1f wu off)" % [turn, worst])
		assert_gt((u.position - from).dot(way), 0.95 * MARCH, "%s: and they come to their mark" % turn)
		await after_each()


## A march to the side, or to the rear without forming ranks first, turns the men itself: at the word each turns
## where he stands, and they walk off keeping on each other.
func test_men_whose_march_order_turned_them_keep_on_each_other() -> void:
	var marks: Dictionary = {"to the left": Vector2(MARCH, 0.0), "to the right": Vector2(-MARCH, 0.0),
			"to the rear": Vector2(0.0, -MARCH)}
	for mark: String in marks:
		var u: Unit = await _turned(func(_b: Unit) -> void: pass, true, 37)
		u.reform_before_move = false
		var from: Vector2 = u.position
		var set_out: PackedVector2Array = _stand(u)
		_battle.enqueue_order([u.uid], from + marks[mark], -1)
		var worst: float = 0.0
		var walked: int = 0
		var kept: int = 0
		for _t in range(MARCH_TICKS):
			await get_tree().physics_frame
			if u.has_move_target:
				walked += 1
				kept += int(u._kept_on_men)
			var now: PackedVector2Array = _stand(u)
			for i in range(u.soldiers):
				worst = maxf(worst, now[i].distance_to(set_out[i]))
			if u.current_order == null:
				break
		assert_null(u.current_order, "%s: the march ends" % mark)
		assert_gt(walked, 300, "precondition: %s they walk" % mark)
		assert_gt(kept, walked - 5, "%s: they keep on each other the whole way" % mark)
		assert_lt(worst, KEPT, "%s: each marches beside the men he stood by (%.1f wu off)" % [mark, worst])
		assert_lt(u.position.distance_to(from + marks[mark]), 2.0, "%s: and they come to their mark" % mark)
		await after_each()


## The slot grid squares the same block to its heading: the comparison that shows the bound above can fail.
func test_on_the_slot_grid_the_men_change_places() -> void:
	var u: Unit = await _turned(func(b: Unit) -> void: b.quarter_turn(1), false)
	assert_gt(await _march(u), 2.0 * KEPT, "dealt square, men leave the ones they stood by")
