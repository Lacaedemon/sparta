extends GutTest
## A block whose men keep on each other goes through a gap that lies off its line to its mark, on the front it
## is on or a narrower one: it turns where it has room to, not hard up against the rock (GapTurns.fits,
## InLineWithGap).

const FIELD := Rect2(0, 0, 1800, 1400)
const MARK := Vector2(500, 700)

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## Marches sixty foot on `files`, facing west from (1200, 700), to `mark` through a gap 7.5 m wide in a wall of rock
## whose near side stands at `wall`, and gives how far any of them came from his place while the block was neither
## narrowing nor widening, which is to be for more than `least_judged` ticks.
func _march(files: int, mark: Vector2, wall: float, least_judged: int = 300) -> void:
	Replay.forced_seed = 2354
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.field = FIELD
	_battle.terrain = [{"rect": Rect2(wall - 60, 200, 60, 565), "type": "hill"},
			{"rect": Rect2(wall - 60, 915, 60, 285), "type": "hill"}]
	_battle.scenario = [{"team": 0, "type": "Infantry", "x": 1200, "y": 700, "count": 60, "frontage": files,
			"facing": [-1, 0], "relational_keeping": true}]
	add_child(_battle)
	for _i in range(5):
		await get_tree().physics_frame
	var u: Unit = _battle._units.get_child(0)
	_battle.enqueue_order([u.uid], mark, -1)
	var off: float = 0.0
	var ticks: int = 0
	var judged: int = 0
	while ticks < 4500 and (ticks < 60 or u.current_order != null):
		await get_tree().physics_frame
		ticks += 1
		if not NarrowWay.passing(u) and u._coming_up_from == 0 and u.formation_files(60) == files:
			judged += 1
			var places: PackedVector2Array = u.soldier_world_slots(60)
			for i in range(60):
				off = maxf(off, places[i].distance_to(u._sim_soldier_pos[i]))
	assert_lt(u.position.distance_to(mark), 10.0, "%d files, wall at %d: it comes to its mark" % [files, wall])
	assert_gt(judged, least_judged, "precondition: for a while it is neither narrowing nor widening (%d ticks)" % judged)
	assert_lt(off, 1.5 * u.file_pitch_wu(), "and its men keep their places all the way")


func test_a_narrow_block_turns_clear_of_the_rock() -> void:
	await _march(6, MARK, 860.0)
	await after_each()
	await _march(6, MARK, 760.0)


func test_a_block_bound_down_the_gap_comes_into_line_with_it_first() -> void:
	await _march(6, Vector2(500, 840), 860.0)


func test_a_block_wider_than_the_gap_narrows_and_turns_clear_of_the_rock() -> void:
	await _march(11, MARK, 860.0, 30)   # its files are up again only just before its mark
	await after_each()
	await _march(11, MARK - Vector2(250, 0), 860.0)
