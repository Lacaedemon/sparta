extends GutTest
## Men of a block re-forming on other files, or on the march, each in the other's way, trade places
## instead of standing pressed against each other for good (NeighboursTrade).

const NEAR := 18.5
const A_STEP := 0.5
const DEST := Vector2(500, 600)
# Longer than 150 Spearmen take to go from 10 files to 21 and march 300 wu; a cap, not a reading.
const ALL_TICKS := 4000
# Longer than 36 Spearmen take to march 300 wu; a cap, not a reading.
const MARCH_TICKS := 2400

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


func _trade(here: Array, places: Array) -> Array:
	return Array(NeighboursTrade.trade(PackedVector2Array(here), PackedVector2Array(places), NEAR,
			A_STEP))


## A man whose place lies past a comrade takes the comrade's place, whether the comrade wants to come
## the other way or stands in his own place already.
func test_a_man_takes_the_place_of_the_comrade_in_his_way() -> void:
	assert_eq(_trade([Vector2(0, 0), Vector2(9, 0)], [Vector2(30, 0), Vector2(-20, 0)]), [1, 0],
			"each wants past the other")
	assert_eq(_trade([Vector2(0, 0), Vector2(18, 0)], [Vector2(36, 0), Vector2(18, 0)]), [1, 0],
			"the comrade is in his place, a pitch away")


## Nobody trades for a place that takes the two of them farther off, with a man behind him or out of
## reach, or from his own place.
func test_nobody_trades_for_nothing() -> void:
	assert_eq(_trade([Vector2(0, 0), Vector2(9, 0)], [Vector2(30, 0), Vector2(39, 0)]), [],
			"the comrade goes on ahead of him")
	assert_eq(_trade([Vector2(0, 0), Vector2(-9, 0)], [Vector2(30, 0), Vector2(-9, 0)]), [],
			"the comrade stands behind him")
	assert_eq(_trade([Vector2(0, 0), Vector2(19, 0)], [Vector2(30, 0), Vector2(19, 0)]), [],
			"out of reach")
	assert_eq(_trade([Vector2(0, 0), Vector2(9, 0)], [Vector2(0, 0), Vector2(9, 0)]), [],
			"both in their places")


## A block in normal order widened to twice its files: men come in along their ranks past men who
## stand in theirs already. Every man gets to a place, and the block marches.
func test_a_widened_block_in_normal_order_forms_and_marches() -> void:
	Replay.forced_seed = 1971
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true   # set before add_child so Battle._ready reads it
	_battle.scenario = [{"team": 0, "type": "Spearmen", "x": 500, "y": 300, "count": 150,
			"facing": [0, 1], "formation": Unit.FORMATION_NORMAL, "frontage": 10}]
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
