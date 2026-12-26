extends GutTest
## Men a fight left out of their ranks find their way back in while the block stands: a man may ask any
## comrade next to him to change places (NextToHim), without being pressed against him.

const ON_PLACE: float = 4.5
const REACH: float = 30.0
const SLOW: float = 13.0
## Ticks to be back in the ranks: twelve seconds.
const TICKS: int = 720

var _battle: Node = null


func after_each() -> void:
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	Replay.forced_seed = 0


func _of(here: Array, places: Array, vel: Array = [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]) -> Array:
	return NextToHim.of(PackedVector2Array(here), PackedVector2Array(places), PackedVector2Array(vel),
			ON_PLACE, REACH, SLOW)


func test_nobody_asks_when_everyone_is_in_his_place() -> void:
	assert_eq(_of([Vector2(0, 0), Vector2(18, 0)], [Vector2(1, 0), Vector2(18, 0)]), [])


func test_a_man_out_of_his_place_and_the_comrades_next_to_him_may_ask_each_other() -> void:
	# The first is out of his place. The second stands next to him, the third too far off.
	var asked: Array = _of([Vector2(0, 0), Vector2(18, 0), Vector2(36, 0)],
			[Vector2(90, 0), Vector2(18, 0), Vector2(36, 0)])
	assert_eq(asked, [PackedInt32Array([1]), PackedInt32Array([0]), PackedInt32Array()])


func test_two_men_out_of_their_places_ask_each_other_once() -> void:
	var asked: Array = _of([Vector2(0, 0), Vector2(18, 0)], [Vector2(90, 0), Vector2(-90, 0)])
	assert_eq(asked, [PackedInt32Array([1]), PackedInt32Array([0])])


func test_a_man_who_walks_on_to_his_place_asks_nobody_and_is_asked_by_the_one_who_is_held_up() -> void:
	var here: Array = [Vector2(0, 0), Vector2(18, 0)]
	var places: Array = [Vector2(90, 0), Vector2(-90, 0)]
	assert_eq(_of(here, places, [Vector2(26, 0), Vector2(-26, 0)]), [], "both walk on")
	assert_eq(_of(here, places, [Vector2(1, 0), Vector2(-26, 0)]),
			[PackedInt32Array([1]), PackedInt32Array([0])], "one is held up")


func _stand(formation: int, count: int = 48) -> Unit:
	Replay.forced_seed = 2293
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true   # set before add_child so Battle._ready reads it
	_battle.scenario = [{"team": 0, "type": "Infantry", "x": 560, "y": 340, "count": count,
			"facing": [0, 1], "formation": formation, "frontage": 12}]
	add_child(_battle)
	return _battle._units.get_child(0)


## How far the man farthest from his place is from it.
func _farthest(u: Unit) -> float:
	var out: float = 0.0
	var places: PackedVector2Array = u.formation_slots(u.soldiers, true, false)
	var here: PackedVector2Array = u.to_slot_frame(u._sim_soldier_pos)
	for i in range(u.soldiers):
		out = maxf(out, here[i].distance_to(places[i]))
	return out


## A front-rank man left between two men of the second rank, four files from his place, in a block nobody
## has re-formed. The comrades standing in their places leave him no way through.
func test_a_man_left_among_the_ranks_of_a_standing_block_gets_back_to_a_place() -> void:
	var u: Unit = _stand(Unit.FORMATION_NORMAL)
	for _i in range(40):
		await get_tree().physics_frame
	assert_eq(u._sim_soldier_rank.size(), 0, "precondition: never re-formed, so no ranks dealt")
	u._sim_soldier_pos[5] = (u._sim_soldier_pos[13] + u._sim_soldier_pos[14]) * 0.5
	assert_gt(_farthest(u), 3.0 * u.file_pitch_wu(), "precondition: far from his place")
	for _i in range(TICKS):
		await get_tree().physics_frame
	assert_eq(u.state, Unit.State.IDLE, "precondition: it stood all the while")
	assert_lt(_farthest(u), u.soldier_body_radius(), "every man is in a place")
	var held := {}
	for i in range(u.soldiers):
		held[Vector2i(u._sim_soldier_file[i], u.soldier_ranks(u.soldiers)[i])] = i
	assert_eq(held.size(), u.soldiers, "and no two men in one")


## Told to close up into a shield wall, the men of a block come in at once and jam against each other. Those
## held up change places until all are in one, and then no more: no two change back and forth.
func test_a_block_that_closes_up_gets_every_man_into_a_place() -> void:
	var u: Unit = _stand(Unit.FORMATION_NORMAL, 140)
	u.set_formation(Unit.FORMATION_SHIELD_WALL)
	for _i in range(1100):
		await get_tree().physics_frame
	assert_eq(u.state, Unit.State.IDLE, "precondition: it stood all the while")
	assert_lt(_farthest(u), u.soldier_body_radius(), "every man is in a place")
	var files: PackedInt32Array = u._sim_soldier_file.duplicate()
	for _i in range(60):
		await get_tree().physics_frame
		assert_eq(u._sim_soldier_file, files, "and keeps it")


## Nobody changes places in a block whose men are all in theirs.
func test_a_block_in_order_stands_as_it_was_drawn_up() -> void:
	var u: Unit = _stand(Unit.FORMATION_NORMAL)
	await get_tree().physics_frame
	var files: PackedInt32Array = u._sim_soldier_file.duplicate()
	for _i in range(120):
		await get_tree().physics_frame
	assert_eq(u._sim_soldier_file, files)
	assert_eq(u._sim_soldier_rank.size(), 0, "nor are its ranks written down")
