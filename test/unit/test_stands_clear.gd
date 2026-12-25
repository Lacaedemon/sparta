extends GutTest
## A man coming in to his place presses in for a while if a comrade who has yet to go on to his own
## stands there, and then stands a body off it so that the comrade has room to go (StandsClear). At
## locked shields, where the men fill the ground, a block taking up other files would otherwise jam.

const TOUCH: float = 9.0
const ON_PLACE: float = 4.5

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = 0
	if _battle != null:
		_battle.free()
		_battle = null


## Whether each of two men finds his place taken, the second moving at `pace`; the first felt him if
## `felt`.
func _shut_out(here: Array, places: Array, pace: float = 0.0, felt: bool = false) -> Array:
	return Array(StandsClear.shut_out_of(PackedVector2Array(here), PackedVector2Array(places), TOUCH,
			ON_PLACE, [PackedInt32Array([1] if felt else []), PackedInt32Array()],
			PackedVector2Array([Vector2.ZERO, Vector2(0, pace)])))


func test_a_comrade_who_has_yet_to_leave_his_place_shuts_him_out() -> void:
	# The first man's place is at the origin, and the second stands near it on his way to (0, 30).
	assert_eq(_shut_out([Vector2(6, 0), Vector2(-2, 0)], [Vector2.ZERO, Vector2(0, 30)]), [1, 0])


func test_a_comrade_who_is_walking_on_shuts_nobody_out() -> void:
	var here: Array = [Vector2(6, 0), Vector2(-2, 0)]
	var places: Array = [Vector2.ZERO, Vector2(0, 30)]
	assert_eq(_shut_out(here, places, 20.0), [0, 0], "he is soon gone")
	assert_eq(_shut_out(here, places, 20.0, true), [1, 0], "but not while the two touch")


func test_a_comrade_is_held_up_below_a_quarter_of_a_metre_a_second() -> void:
	assert_eq(StandsClear.HELD_UP_SPEED, 5.0, "in world units a second")


func test_he_is_not_shut_out_once_the_comrade_has_gone_on() -> void:
	assert_eq(_shut_out([Vector2(8, 0), Vector2(0, 12)], [Vector2.ZERO, Vector2(0, 30)]), [0, 0])


func test_he_is_not_shut_out_while_he_is_still_farther_than_a_body_off() -> void:
	assert_eq(_shut_out([Vector2(20, 0), Vector2(-2, 0)], [Vector2.ZERO, Vector2(0, 30)]), [0, 0])


func test_a_comrade_on_his_own_place_shuts_nobody_out() -> void:
	# The second man stands where he is to stay, within a body of the first man's place.
	assert_eq(_shut_out([Vector2(6, 0), Vector2(-8, 0)], [Vector2.ZERO, Vector2(-9, 0)]), [0, 0])


func test_two_men_on_each_others_places_do_not_shut_each_other_out() -> void:
	# They may change places (NeighboursTrade); two men both standing clear would stay there for good.
	assert_eq(_shut_out([Vector2(6, 0), Vector2(-6, 0)], [Vector2(-1, 0), Vector2(1, 0)]), [0, 0])


## Where a man at (6, 0) with his place at the origin heads for, `seconds` after he first found it
## taken, if it is so still (`shut_out`).
func _heads_for(seconds: float, shut_out: bool = true) -> Vector2:
	return StandsClear.headings(PackedVector2Array([Vector2(6, 0)]), PackedVector2Array([Vector2.ZERO]),
			TOUCH, PackedByteArray([1 if shut_out else 0]), PackedFloat32Array([seconds]), 2.0, 5.0)[0]


func test_he_presses_in_first_and_then_stands_clear_by_turns() -> void:
	assert_eq(_heads_for(1.9), Vector2.ZERO, "he presses in")
	assert_eq(_heads_for(2.1), Vector2(TOUCH, 0), "then stands a body off, on the side he came from")
	assert_eq(_heads_for(6.9), Vector2(TOUCH, 0), "for as long as that lasts")
	assert_eq(_heads_for(7.1), Vector2.ZERO, "then presses in again")
	assert_eq(_heads_for(3.0, false), Vector2.ZERO, "and he goes straight in once the place is free")


func test_only_the_man_who_is_shut_out_runs_up_his_time() -> void:
	var u := Unit.new()
	u._sim_soldier_pos = PackedVector2Array([Vector2(6, 0), Vector2(-2, 0)])
	u._sim_body_vel = PackedVector2Array([Vector2.ZERO, Vector2.ZERO])
	var places := PackedVector2Array([Vector2.ZERO, Vector2(0, 30)])
	StandsClear.step(u, places, TOUCH, ON_PLACE, 0.5)
	StandsClear.step(u, places, TOUCH, ON_PLACE, 0.5)
	assert_eq(Array(u._sim_shut_out), [1.0, 0.0])
	assert_eq(PackedFloat32Array(u.to_snapshot_dict()["sim_shut_out"]), u._sim_shut_out, "it is saved")
	u.free()


func test_a_mans_time_goes_with_him_when_a_comrade_falls() -> void:
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.scenario = [{"team": 0, "type": "Infantry", "x": 700, "y": 200, "count": 12, "facing": [0, 1]}]
	add_child(_battle)
	var u: Unit = _battle._units.get_child(0)
	for _i in range(3):
		await get_tree().physics_frame
	for i in range(u.soldiers):
		u._sim_shut_out.append(float(i))
	u._sim_soldier_hp[4] = 0.0
	SoldierMelee.reap(u, null)
	assert_eq(u._sim_shut_out.size(), u.soldiers)
	assert_eq(u._sim_shut_out[4], 5.0, "the next man brings his own")
	await get_tree().physics_frame
	assert_eq(u._sim_shut_out.size(), 0, "and a block no longer on its way to places dealt it has none")


## Ticks a block with locked shields holds its ground to go from `from_files` to `to_files`.
func _ticks_to_reform(type: String, count: int, from_files: int, to_files: int, limit: int) -> int:
	Replay.forced_seed = 1971
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.terrain = []
	_battle.scenario = [{"team": 0, "type": type, "x": 700, "y": 200, "count": count,
			"facing": [0, 1], "formation": Unit.FORMATION_TIGHT, "frontage": from_files}]
	add_child(_battle)
	for _i in range(40):
		await get_tree().physics_frame
	var u: Unit = _battle._units.get_child(0)
	_battle.enqueue_form_up([u.uid], Vector2(700, 500), -PI * 0.5, to_files)
	for t in range(limit):
		await get_tree().physics_frame
		if u.has_move_target:
			assert_eq(u.formation_files(count), to_files, "it stands on its new files")
			return t + 1
	return limit


func test_a_block_with_locked_shields_takes_up_fewer_files_without_a_jam() -> void:
	# Between 530 and 780 ticks from eight starts a hair apart. Without the two rules (StandsClear and
	# StepsUp) a few men jam from each of them, and the block stands until its time runs out, at 1,403.
	var ticks: int = await _ticks_to_reform("Infantry", 100, 10, 7, 1100)
	assert_lt(ticks, 1100, "every man reaches his place, and the block marches")


func test_a_shallower_block_with_locked_shields_takes_up_fewer_files_without_a_jam() -> void:
	# Between 280 and 470 ticks from eight such starts; without the two rules, 830 to 1,312.
	var ticks: int = await _ticks_to_reform("Infantry", 96, 12, 8, 650)
	assert_lt(ticks, 650, "every man reaches his place, and the block marches")
