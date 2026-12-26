extends GutTest
## A unit told to support a friend (ByHisWard): it halts as it comes up on him, with his men left where
## they stand, goes round the friends who stand on its way, and keeps behind him on the march.

const SEED := 2307
const WARD := Vector2(600, 800)

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## 60-man blocks at `places`, facing south, the second told to support the first, who is of `kind`.
## They are kept at full detail unless `foe` is on the field, too far off to need it.
func _guarded(places: Array, foe: Array = [], kind: String = "Infantry") -> Array[Unit]:
	Replay.forced_seed = SEED
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = foe.is_empty()
	_battle.all_teams_control = true
	_battle.scenario = places.map(func(at: Vector2) -> Dictionary:
			return {"team": 0, "type": kind if at == places[0] else "Infantry", "x": at.x, "y": at.y, "count": 60, "facing": [0, 1]}) + foe
	add_child(_battle)
	for _t in range(8):
		await get_tree().physics_frame
	var out: Array[Unit] = []
	for child in _battle._units.get_children():
		if child is Unit:
			out.append(child)
	out.sort_custom(func(a: Unit, b: Unit) -> bool: return a.uid < b.uid)
	_battle.enqueue_order([out[1].uid], out[0].position, out[0].uid, _battle.OrderMode.SUPPORT)
	return out


## Run `ticks`, and the most of the men of `u` ever seen among those of `f`, who stands or marches.
func _most_among(u: Unit, f: Unit, ticks: int) -> int:
	var most: int = 0
	for t in range(ticks):
		await get_tree().physics_frame
		if t % 20 == 0:
			var turned: float = f.soldier_block_world_angle()
			f._grid_angle_at_step = turned
			var box: Rect2 = FriendsGround._box(f)
			most = maxi(most, Array(u._sim_soldier_pos).filter(
					func(p: Vector2) -> bool: return box.has_point(p.rotated(-turned))).size())
	return most


func test_it_halts_as_it_comes_up_on_the_friend_it_guards() -> void:
	var units: Array[Unit] = await _guarded([WARD, WARD + Vector2(160, -250)])
	assert_lt(await _most_among(units[1], units[0], 900), 4, "its men stay out of his ranks")
	assert_lt(units[0].position.distance_to(WARD), 5.0, "and leave his where they stand")
	assert_eq(units[1].state, Unit.State.IDLE, "it stands by him")
	var at: Vector2 = units[1].position
	assert_between(at.distance_to(WARD), Unit.SUPPORT_FOLLOW_DISTANCE, 2.0 * Unit.SUPPORT_FOLLOW_DISTANCE,
			"near him")
	for _t in range(120):
		await get_tree().physics_frame
	assert_lt(units[1].position.distance_to(at), 1.0, "and stays there")


func test_far_from_any_foe_it_halts_clear_of_the_friend_it_guards_and_keeps_behind_him() -> void:
	var units: Array[Unit] = await _guarded([WARD + Vector2(0, -700), WARD + Vector2(0, -1000)],
			[{"team": 1, "type": "Infantry", "x": 600, "y": 1600, "count": 20, "facing": [0, -1]}])
	for _t in range(700):
		await get_tree().physics_frame
	assert_eq(units[1].tier, FormationTier.FAR, "no foe near: the sim keeps no men for it")
	assert_eq(units[1].state, Unit.State.IDLE, "it stands by him")
	assert_gt(PassThrough.room_ahead(units[1], units[0], Vector2.UP), -5.0, "its places clear of his")
	assert_lt(PassThrough.room_ahead(units[1], units[0], Vector2.UP), 10.0, "and near them")
	_battle.enqueue_order([units[0].uid], WARD + Vector2(0, -500), -1)
	var least: float = INF
	for _t in range(900):
		await get_tree().physics_frame
		least = minf(least, PassThrough.room_ahead(units[1], units[0], Vector2.UP))
	assert_eq(units[1].tier, FormationTier.FAR, "still no foe near")
	assert_gt(least, -5.0, "it stays clear of him as he marches")
	assert_lt(PassThrough.room_ahead(units[1], units[0], Vector2.UP), 15.0, "and comes up with him")


func test_it_goes_round_a_friend_who_stands_on_its_way() -> void:
	var units: Array[Unit] = await _guarded([WARD, WARD + Vector2(0, -450), WARD + Vector2(20, -245)])
	assert_lt(await _most_among(units[1], units[2], 1500), 4, "none of its men wade through his")
	assert_lt(units[1].position.distance_to(WARD), 2.5 * Unit.SUPPORT_FOLLOW_DISTANCE,
			"and it still comes up beside the friend it guards")


func test_it_keeps_behind_the_friend_it_guards_on_the_march() -> void:
	var units: Array[Unit] = await _guarded([WARD + Vector2(0, -300), WARD + Vector2(0, -420)])
	for _t in range(200):
		await get_tree().physics_frame
	_battle.enqueue_order([units[0].uid], WARD + Vector2(0, 100), -1)
	assert_lt(await _most_among(units[1], units[0], 1300), 4, "its front rank stays out of his rear")
	assert_lt(units[0].position.distance_to(WARD + Vector2(0, 100)), 10.0, "he comes to his mark")
	assert_lt(units[1].position.distance_to(units[0].position), 2.0 * Unit.SUPPORT_FOLLOW_DISTANCE,
			"and it with him")


func test_beside_him_it_does_not_turn_after_him_till_he_has_gone_on() -> void:
	var units: Array[Unit] = await _guarded([WARD, WARD + Vector2(-240, -60)], [], "Spearmen")
	for _t in range(500):
		await get_tree().physics_frame
	assert_eq(units[1].state, Unit.State.IDLE, "it stands at his flank")
	var faces: Vector2 = units[1].facing
	_battle.enqueue_order([units[0].uid], WARD + Vector2(0, 400), -1)
	assert_eq(await _most_among(units[1], units[0], 120), 0, "none of its men get in among his")
	assert_gt(units[0].position.y, WARD.y + 5.0, "he has set off")
	assert_eq(units[1].facing, faces, "and it still faces as it stood")
	assert_lt(await _most_among(units[1], units[0], 900), 4, "nor do they as it follows")
	assert_gt(units[1].position.y, WARD.y + 50.0, "and it has gone on after him")


func test_only_a_unit_told_to_support_a_friend_guards_one() -> void:
	var units: Array[Unit] = await _guarded([WARD, WARD + Vector2(0, -400)])
	for _t in range(60):
		await get_tree().physics_frame
	assert_true(ByHisWard.guards(units[1]))
	assert_false(ByHisWard.guards(units[0]))
	assert_eq(ByHisWard.pace(units[0], null, WARD, Vector2(50, 50), 30.0), 30.0, "any other keeps its pace")
	assert_eq(ByHisWard.pace(units[1], units[0], WARD, Vector2(50, 50), 30.0), 30.0,
			"as does one closing on a foe")
