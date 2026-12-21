extends GutTest
## Two men of a block re-forming on other files, or on the march, who block each other change places
## when each picks the other, instead of standing pressed against each other for good (NeighboursTrade).

## Two bodies' width: the men touch within it.
const NEAR := 9.0
const DEST := Vector2(500, 600)
# Longer than 150 Spearmen take to go from 10 files to 21 and march 300 wu; a cap, not a reading.
const ALL_TICKS := 4000
# Longer than 36 Spearmen take to march 300 wu; a cap, not a reading.
const MARCH_TICKS := 2400
const TICK := 1.0 / 60.0

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## The comrade each man would change with, the men dealt files 0, 1, 2 of one rank unless told.
func _picks(here: Array, places: Array, files: Array = [0, 1, 2], ranks: Array = [0, 0, 0]) -> Array:
	return Array(NeighboursTrade.picks(PackedVector2Array(here), PackedVector2Array(places),
			PackedInt32Array(files), PackedInt32Array(ranks), NEAR, PackedByteArray([1, 1, 1])))


## Two men who touch, each standing in the other's way to his own place, pick each other.
func test_men_in_each_others_way_pick_each_other() -> void:
	assert_eq(_picks([Vector2(0, 0), Vector2(9, 0)], [Vector2(30, 0), Vector2(-20, 0)]), [1, 0],
			"each wants past the other")


## A man picks only a comrade who touches him and stands in his way to his own place, judged by his
## own place alone: not one behind him, nor one out of reach, nor any when he is on his place. A
## comrade on his own place, or going on ahead the same way, has nobody in his way to pick back.
func test_nobody_picks_a_change_for_nothing() -> void:
	assert_eq(_picks([Vector2(0, 0), Vector2(9, 0)], [Vector2(36, 0), Vector2(9, 0)]), [1, -1],
			"the comrade is in his place, so picks nobody back")
	assert_eq(_picks([Vector2(0, 0), Vector2(9, 0)], [Vector2(30, 0), Vector2(39, 0)]), [1, -1],
			"the comrade goes on ahead of him, so picks nobody back")
	assert_eq(_picks([Vector2(0, 0), Vector2(-9, 0)], [Vector2(30, 0), Vector2(-9, 0)]), [-1, -1],
			"the comrade stands behind him")
	assert_eq(_picks([Vector2(0, 0), Vector2(9.5, 0)], [Vector2(30, 0), Vector2(-20, 0)]), [-1, -1],
			"not touching")
	assert_eq(_picks([Vector2(0, 0), Vector2(9, 0)], [Vector2(0, 0), Vector2(9, 0)]), [-1, -1],
			"both in their places")


## Each man picks for himself, so a man may pick one who picks another, and then he keeps his place.
func test_each_man_picks_for_himself() -> void:
	assert_eq(_picks([Vector2(0, 0), Vector2(9, 0), Vector2(18, 0)],
			[Vector2(20, 0), Vector2(10, 0), Vector2(-20, 0)]), [1, 2, 1],
			"the first picks the middle man, who picks the last, who picks him back")
	assert_eq(NeighboursTrade.agreed(PackedInt32Array([5, 6, 7]), PackedInt32Array([1, 2, 1])),
			PackedInt32Array([5, 7, 6]), "so the middle and the last change, and the first does not")
	assert_eq(NeighboursTrade.agreed(PackedInt32Array([5, 6]), PackedInt32Array([1, -1])),
			PackedInt32Array([5, 6]), "nobody changes with a man who picked nobody")


## Of two comrades as squarely in his way, a man picks the one whose place is nearer the front, and
## then the one nearer the left, whatever order the men are listed in.
func test_of_two_alike_he_picks_the_one_nearer_the_front_then_the_left() -> void:
	var here: Array = [Vector2(0, 0), Vector2(6, 6), Vector2(-6, 6)]
	var places: Array = [Vector2(0, 30), Vector2(6, 6), Vector2(-6, 6)]
	assert_eq(_picks(here, places, [1, 0, 2], [1, 1, 0])[0], 2, "nearer the front")
	assert_eq(_picks(here, places, [1, 0, 2], [0, 0, 0])[0], 1, "nearer the left")
	assert_eq(_picks(here, places, [1, 2, 0], [0, 0, 0])[0], 2, "nearer the left, listed last")


## In normal order the men stand a body apart. Two whose places are the wrong way about keep them while
## there is a gap between them, and change once the one is up against the other.
func test_a_man_changes_only_with_a_comrade_he_is_up_against() -> void:
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true   # set before add_child so Battle._ready reads it
	_battle.scenario = [{"team": 0, "type": "Spearmen", "x": 500, "y": 300, "count": 36,
			"facing": [0, 1], "formation": Unit.FORMATION_NORMAL, "frontage": 6}]
	add_child(_battle)
	for _i in range(40):
		await get_tree().physics_frame
	var u: Unit = _battle._units.get_child(0)
	_battle.enqueue_form_up([u.uid], DEST, -PI * 0.5, 8)
	for _i in range(MARCH_TICKS):
		await get_tree().physics_frame
		if u.has_move_target and u.state == Unit.State.MOVING:
			break
	assert_true(u.has_move_target, "precondition: re-formed, and on the march")
	assert_eq(u._sim_soldier_rank.size(), u.soldiers, "precondition: every man dealt a place")
	var a: int = -1
	var b: int = -1
	for i in range(u.soldiers):
		if u._sim_soldier_rank[i] == 2 and u._sim_soldier_file[i] == 2:
			a = i
		elif u._sim_soldier_rank[i] == 2 and u._sim_soldier_file[i] == 3:
			b = i
	u._sim_soldier_file[a] = 3
	u._sim_soldier_file[b] = 2
	var bodies: float = 2.0 * u.soldier_body_radius()
	var away: Vector2 = u._sim_soldier_pos[a] - u._sim_soldier_pos[b]
	assert_gt(away.length(), 1.5 * bodies, "precondition: a gap between them")
	NeighboursTrade.step(u, TICK)
	assert_eq([u._sim_soldier_file[a], u._sim_soldier_file[b]], [3, 2], "a file away: no change")
	u._sim_soldier_pos[a] = u._sim_soldier_pos[b] + away.normalized() * bodies
	u.send_to_new_places(1.0)
	u._couple_transit.fill(0)   # everyone has come in to his place
	# As each of the two last stepped, his way to his place ran on through the other.
	u._sim_to_place[a] = u._sim_soldier_pos[b] - u._sim_soldier_pos[a]
	u._sim_to_place[b] = u._sim_soldier_pos[a] - u._sim_soldier_pos[b]
	NeighboursTrade.step(u, TICK)
	assert_eq([u._sim_soldier_file[a], u._sim_soldier_file[b]], [2, 3], "up against him: they change")
	assert_eq([u._couple_transit[a], u._couple_transit[b]], [1, 1], "and each is on his way again")
	assert_eq(u._couple_transit.count(1), 2, "nobody else")


## A block at locked shields widened to twice its files: there is no gap between two men in their
## places, so a man who comes in late finds his shut. Every man gets to a place, and the block marches.
func test_a_widened_block_at_locked_shields_forms_and_marches() -> void:
	Replay.forced_seed = 1971
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true   # set before add_child so Battle._ready reads it
	_battle.scenario = [{"team": 0, "type": "Spearmen", "x": 500, "y": 300, "count": 150,
			"facing": [0, 1], "formation": Unit.FORMATION_TIGHT, "frontage": 10}]
	add_child(_battle)
	for _i in range(40):
		await get_tree().physics_frame
	var u: Unit = _battle._units.get_child(0)
	_battle.enqueue_form_up([u.uid], DEST, -PI * 0.5, 21)
	var formed: bool = false   # every man on his place when the march began
	for _t in range(ALL_TICKS):
		await get_tree().physics_frame
		if u.has_move_target and not formed:
			formed = u._reform_bodies_settled(Unit.REFORM_SETTLE_EPS_RESHAPE)
			assert_true(formed, "it marches with every man on his place")
			break
	assert_true(formed, "the block re-forms")
	var held := {}
	for i in range(u.soldiers):
		held[Vector2i(u._sim_soldier_file[i], u._sim_soldier_rank[i])] = i
	assert_eq(held.size(), u.soldiers, "no two men on one place")


## A block quarter-turned and then marched with the reform hold off re-squares as it walks. The
## head of an outer file is held by a man crossing the other way and his file goes on past him; every
## man is on a place by the time the march ends.
func test_a_block_re_squared_on_the_march_leaves_no_man_off_his_place() -> void:
	Replay.forced_seed = 1702
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true   # set before add_child so Battle._ready reads it
	_battle.scenario = [{"team": 0, "type": "Spearmen", "x": 700, "y": -200, "count": 36,
			"frontage": 9, "facing": [0, -1], "reform_before_move": false}]
	add_child(_battle)
	for _i in range(20):
		await get_tree().physics_frame
	var u: Unit = _battle._units.get_child(0)
	u.quarter_turn(1)
	for _i in range(140):
		await get_tree().physics_frame
	assert_almost_eq(u.facing.x, 1.0, 1e-3, "precondition: turned east")
	_battle.enqueue_order([u.uid], Vector2(1000, -200), -1)
	for _t in range(MARCH_TICKS):
		await get_tree().physics_frame
		if u.current_order == null:
			break
	assert_null(u.current_order, "the march ends")
	assert_true(u._reform_bodies_settled(Unit.REFORM_SETTLE_EPS_RESHAPE), "every man on his place")
	var held := {}
	for i in range(u.soldiers):
		held[Vector2i(u._sim_soldier_file[i], u._sim_soldier_rank[i])] = i
	assert_eq(held.size(), u.soldiers, "and no two men on one place")
