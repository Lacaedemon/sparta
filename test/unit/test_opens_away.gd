extends GutTest
## A block ordered to drill beside rock opens out, or widens from open order, away from it (OpensAway).

const ROCK := Rect2(1150, 380, 250, 200)
const LEFT := UnitFormation.Anchor.LEFT
const CENTRE := UnitFormation.Anchor.CENTRE
const RIGHT := UnitFormation.Anchor.RIGHT

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	await get_tree().physics_frame


## A block of 57 spearmen in close order at `at`, facing `facing`, with `rocks` on the field.
func _stage(at: Vector2, facing: Vector2, rocks: Array, formation: int = Unit.FORMATION_NORMAL,
		count: int = 57) -> Unit:
	Replay.forced_seed = 2185
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	var terrain: Array[Dictionary] = []
	for rock: Rect2 in rocks:
		terrain.append({"rect": rock, "type": "hill", "kind": "block"})
	_battle.terrain = terrain
	_battle.scenario = [{"team": 0, "type": "Spearmen", "x": at.x, "y": at.y, "count": count, "formation": formation,
			"facing": [facing.x, facing.y]}]
	add_child(_battle)
	for _i in range(20):
		await get_tree().physics_frame
	return _battle._units.get_children().filter(func(c: Node) -> bool: return c is Unit)[0]


func test_the_file_beside_the_rock_stands() -> void:
	var far := Rect2(500, 380, 480, 200)
	for case: Array in [[1108.0, Vector2.DOWN, [ROCK], CENTRE, LEFT], [1108.0, Vector2.UP, [ROCK], CENTRE, RIGHT],
			[500.0, Vector2.DOWN, [ROCK], CENTRE, CENTRE], [1108.0, Vector2.DOWN, [ROCK], RIGHT, RIGHT],
			[1060.0, Vector2.DOWN, [ROCK, far], CENTRE, CENTRE],
			[1108.0, Vector2.DOWN, [ROCK, Rect2(700, 380, 80, 200)], CENTRE, LEFT]]:
		var u: Unit = await _stage(Vector2(case[0], 470), case[1], case[2])
		assert_eq(OpensAway.held(u, 2 * UnitFormation.frontage(u), case[3]), case[4],
				"at %d facing %s, %d rocks, held %d" % [case[0], case[1], case[2].size(), case[3]])
		await after_each()


func test_a_block_beside_rock_opens_away_from_it_and_drills() -> void:
	var u: Unit = await _stage(Vector2(1108, 470), Vector2.DOWN, [ROCK])
	var files: int = UnitFormation.frontage(u)
	_battle.enqueue_file_double([u.uid], 1)
	var ticks: int = 0
	while ticks < 5000 and (ticks < 5 or u.explicatio_drill_active()):
		await get_tree().physics_frame
		ticks += 1
	assert_false(u.explicatio_drill_active(), "the drill is over")
	assert_eq(UnitFormation.frontage(u), 2 * files, "on twice the files")
	var off: Array = Array(u._sim_soldier_pos).filter(func(p: Vector2) -> bool: return p.x > ROCK.position.x)
	assert_eq(off.size(), 0, "clear of the rock")


func test_a_block_beside_rock_opens_away_from_it_to_countermarch() -> void:
	var u: Unit = await _stage(Vector2(1108, 470), Vector2.DOWN, [ROCK])
	assert_true(u.countermarch_crosses(), "precondition: the rear rank is short")
	u.countermarch(Unit.CountermarchVariant.CHORAL)
	assert_true(u._drill_opening, "it opens out first")
	assert_eq(u._explicatio_stand_file, 0, "from the file beside the rock")


func test_a_block_already_in_open_order_widens_away_from_the_rock() -> void:
	var u: Unit = await _stage(Vector2(982, 401.5), Vector2.DOWN, [ROCK], Unit.FORMATION_LOOSE, 72)
	var files: int = UnitFormation.frontage(u)
	_battle.enqueue_file_double([u.uid], 1)
	await get_tree().physics_frame
	assert_eq(u._explicatio_held, LEFT, "the file beside the rock stands")
	var ticks: int = 0
	while ticks < 4000 and u.explicatio_drill_active():
		await get_tree().physics_frame
		ticks += 1
	assert_false(u.explicatio_drill_active(), "nobody is held short, so the drill ends")
	assert_eq(UnitFormation.frontage(u), 2 * files, "on twice the files")
	var nearest: float = INF
	for i in range(u.soldiers):
		for k in range(i):
			nearest = minf(nearest, u._sim_soldier_pos[i].distance_to(u._sim_soldier_pos[k]))
	assert_gt(nearest, 0.9 * u.file_pitch_wu(), "and no two men stand squeezed together")
