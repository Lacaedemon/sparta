extends GutTest
## A block whose men keep on each other is sent past friends who stand beside rock, where its guide has little room
## to wheel (GuideGap, GapTurns, GuideWay). He takes only a way the block gets onto: with no room to wheel it would
## go aslant, sweep wider than its front, and leave a man caught on the friends. At a turn laid out for its wheel he
## goes on by that wheel, unless a way of fewer turns has opened.

const ROCK := Rect2(1150, 380, 250, 200)
const FRIENDS := Vector2(1000, 760)

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


func _keeping(at: Vector2, men: int, files: int) -> Dictionary:
	return {"team": 0, "type": "Infantry", "x": at.x, "y": at.y, "count": men, "frontage": files,
			"facing": [0, 1], "file_major_reform": true, "relational_keeping": true}


## The friends, who stand, and the block sent past them.
func _start(men: int, files: int, from: Vector2) -> Array[Unit]:
	Replay.forced_seed = 2137
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.terrain = []
	_battle.scenario = [_keeping(FRIENDS, 120, 15), _keeping(from, men, files)]
	add_child(_battle)
	for _i in range(8):
		await get_tree().physics_frame
	PathField.active.block_rect(ROCK)
	var out: Array[Unit] = []
	for child in _battle._units.get_children():
		if child is Unit:
			out.append(child)
	out.sort_custom(func(a: Unit, b: Unit) -> bool: return a.uid < b.uid)
	return out


## Marches `men` in `files` from `from` to `dest`; it is to be on its mark, whole, within `ticks`, no man of it
## having come within `clear` of a friend.
func _marches_past(men: int, files: int, from: Vector2, dest: Vector2, ticks: int, clear: float = 0.0) -> void:
	var units: Array[Unit] = await _start(men, files, from)
	var u: Unit = units[1]
	_battle.enqueue_order([u.uid], dest, -1)
	var took: int = -1
	var nearest: float = INF
	for t in range(ticks):
		await get_tree().physics_frame
		if clear > 0.0 and t % 10 == 0:
			for p in u._sim_soldier_pos:
				for q in units[0]._sim_soldier_pos:
					nearest = minf(nearest, p.distance_to(q))
		if not u.has_move_target and u.current_order == null and t > 100:
			took = t
			break
	gut.p("%d men: took %d, at %s" % [men, took, u.position])
	assert_gt(took, 0, "its march ends")
	assert_gt(nearest, clear, "and it keeps clear of its friends")
	assert_lt(u.position.distance_to(dest), 3.0, "on its mark")   # tuned in wu
	assert_eq(u.formation_files(u.soldiers), files, "all its files are up")
	assert_lt(units[0].position.distance_to(FRIENDS), 3.0, "its friends stand where they stood")   # tuned in wu


func test_a_squad_gets_between_standing_friends_and_rock() -> void:
	await _marches_past(30, 8, Vector2(1077, 480), Vector2(1260, 820), 3600)


func test_a_deeper_block_gets_between_them() -> void:
	await _marches_past(48, 8, Vector2(1100, 610), Vector2(1260, 820), 4200)


## The leg after its first turn is too short for it to where the next one lay, and long enough to where that is moved.
func test_a_squad_keeps_well_clear_of_friends_by_a_leg_that_grows() -> void:
	await _marches_past(30, 8, Vector2(1077, 480), Vector2(1200, 900), 3600, 30.0)   # tuned in wu


func test_a_squad_at_a_turn_takes_the_straight_way_that_has_opened() -> void:
	await _marches_past(30, 8, Vector2(1060, 440), Vector2(1260, 820), 1900)


func test_a_narrow_block_sent_close_behind_the_rock_gets_there() -> void:
	await _marches_past(20, 5, Vector2(1060, 440), Vector2(1330, 700), 3600)


func test_a_guide_at_a_turn_leaves_it_for_a_way_of_fewer_turns_only() -> void:
	var u: Unit = (await _start(30, 8, Vector2(500, 300)))[1]
	var at: Vector2 = GuideWay.middle(u)
	u.move_target = at + Vector2(600, 40)
	u.guide_way_to = u.move_target
	u._kept_way = {"files": 4, "points": PackedVector2Array([at])}
	var kept: Dictionary = u._kept_way.duplicate()
	u.guide_way = PackedVector2Array([at, u.move_target])
	assert_true(GuideWay._wheels_on(u), "with one leg left he wheels onto it")
	u.guide_way = PackedVector2Array([at, at + Vector2(400, 200), u.move_target])
	assert_true(GapTurns.wheels_off(u, GuideWay.ways(u), at, u.guide_way[1], NarrowWay.extents(u, 0)),
			"precondition: he could wheel on")
	assert_false(GuideWay._wheels_on(u), "with two, and his mark open to him, he goes straight there")
	assert_eq(u._kept_way, kept, "and his looking changes nothing of the way he is on")
