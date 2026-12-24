extends GutTest
## A man sent round his own block's flank has no room to cut the corner: the men beside and behind
## him stand shoulder to shoulder. He walks level along his rank until he is clear of the outermost
## file, goes down the side, and walks in along the rank his place is in, the first man round
## furthest in. A squared block alone on the field is ordered straight to its rear, and the four men
## its about-face sends round are followed until they stand in the ranks again.

const SPAWN := Vector2(640, 520)
const MEN := 60
const FILES := 8
## Ticks of the hold watched. The last man is round well inside it.
const WATCH := 480
## Ticks at its end over which the men must be standing.
const STAND := 60

var _battle: Node = null
var _u: Unit = null
var _walkers: Array = []


func before_each() -> void:
	Replay.forced_seed = 18090
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true   # set before add_child so Battle._ready reads it
	_battle.scenario = [
		{"team": 0, "type": "Infantry", "formation": Unit.FORMATION_SQUARE, "x": SPAWN.x,
			"y": SPAWN.y, "count": MEN, "facing": [0, 1]},
	]
	add_child(_battle)
	await _ticks(10)
	for unit in get_tree().get_nodes_in_group("units"):
		if unit is Unit and unit.team == 0:
			_u = unit
	_battle.enqueue_order([_u.uid], SPAWN + Vector2(0, -220), -1)
	_walkers = []
	for _t in range(200):
		await _ticks(1)
		if _u._reform_holding() and _u._sim_soldier_reflect_walker.has(1):
			break
	for i in range(_u._sim_soldier_reflect_walker.size()):
		if _u._sim_soldier_reflect_walker[i] != 0:
			_walkers.push_back(i)
	assert_eq(_walkers.size(), 4, "precondition: four men walk the block's depth")


func after_each() -> void:
	get_tree().paused = false
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	_u = null
	await get_tree().physics_frame


func _ticks(n: int) -> void:
	for _t in range(n):
		await get_tree().physics_frame


## The man's body in the block's own frame: x along the ranks, y down the files.
func _local(i: int) -> Vector2:
	return (_u._sim_soldier_pos[i] - _u.position).rotated(-_u.soldier_block_world_angle())


func test_the_walkers_go_out_level_and_come_back_in() -> void:
	var pitch: float = _u.file_pitch_wu()
	var clear_x: float = float(FILES + 1) * 0.5 * pitch
	var rank_y := {}
	for w in _walkers:
		rank_y[w] = _local(w).y
	var cleared := {}
	var cut_in := {}
	var pushed := {}
	var astray := {}
	for t in range(WATCH):
		await _ticks(1)
		var slots: PackedVector2Array = _u.soldier_world_slots(MEN)
		for i in range(MEN):
			var off: bool = _u._sim_soldier_pos[i].distance_to(slots[i]) > pitch * 0.5
			if not _walkers.has(i):
				if off:
					pushed[i] = true
				continue
			var here: Vector2 = _local(i)
			if absf(here.x) >= clear_x:
				cleared[i] = true
			elif not cleared.has(i) and absf(here.y - rank_y[i]) > pitch * 0.5:
				cut_in[i] = true
			if off and t >= WATCH - STAND:
				astray[i] = true
	assert_eq(cut_in.keys(), [], "no walker leaves his rank while men still stand outside him")
	assert_eq(cleared.size(), 4, "every walker gets out past the outermost file")
	assert_eq(astray.keys(), [], "every walker is back in the ranks and stands there")
	assert_eq(pushed.keys(), [], "no man who holds his ground is shouldered off it")


## Whom each of two men of one unit standing at `here` (a file's width, 9, apart touches) felt against
## him once the bodies settled, as the push-back notes it (PushBackFelt._touching): a list to a man.
func _felt(here: PackedVector2Array) -> Array:
	var c := SoldierPushBack.Crowd.new()
	c.add_group(9.0, [])
	for p in here:
		c.add(p, p, Vector2.ZERO, 80.0, 4.0, 1.0, 0, 0, true, false)
	PushBackFelt._touching(c, PackedInt32Array([0, 1]))
	var out: Array = [PackedInt32Array(), PackedInt32Array()]
	for q in range(0, c.felt_by.size(), 2):
		var mine: PackedInt32Array = out[c.felt_by[q]]
		mine.append(c.felt_by[q + 1])
		out[c.felt_by[q]] = mine
	return out


## Two walkers of a 4-file block's front rank, the outer come in as far as his own place and the inner
## come up behind him: each picks the other, so the outer goes on in. With the inner still on his way
## down the side, or with a man inside who never walked, nobody changes (NeighboursTrade).
func test_the_first_man_round_goes_furthest_in() -> void:
	var places := PackedVector2Array([Vector2(4.5, 27), Vector2(13.5, 27)])
	var files := PackedInt32Array([2, 3])
	var ranks := PackedInt32Array([0, 0])
	var both := PackedByteArray([1, 1])
	var behind := PackedVector2Array([Vector2(22.5, 27), Vector2(13.5, 27)])
	var touching: Array = _felt(behind)
	assert_eq(touching, [PackedInt32Array([1]), PackedInt32Array([0])],
			"precondition: body to body, each felt the other")
	assert_eq(NeighboursTrade.picks(behind, places, files, ranks, touching, both),
			PackedInt32Array([1, 0]), "the first man round and the man behind him pick each other")
	assert_eq(NeighboursTrade.agreed(files, PackedInt32Array([1, 0])), PackedInt32Array([3, 2]),
			"so the first takes the inner place")
	var down_the_side := PackedVector2Array([Vector2(22.5, -10), Vector2(13.5, 27)])
	assert_eq(NeighboursTrade.picks(down_the_side, places, files, ranks, _felt(down_the_side), both),
			PackedInt32Array([-1, -1]), "nobody changes with a man still on his way round")
	assert_eq(NeighboursTrade.picks(behind, places, files, ranks, touching, PackedByteArray([1, 0])),
			PackedInt32Array([-1, -1]), "a man who holds his ground is asked for nothing")
