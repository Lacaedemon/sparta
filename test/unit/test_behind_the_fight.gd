extends GutTest
## A block sent at a foe whom friends in front of it are fighting (BehindTheFight): it halts a rank's
## distance behind those friends with its ranks kept, goes on once the friends are off its way, and with
## PRESS_ON presses into the friends' rear. Alt+I orders the one or the other (enqueue_unit_settings).

const SEED := 219341
## Swordsmen going in against spearmen, with forty horse drawn up behind them.
const FIGHT: Array = [
	{"team": 0, "type": "Infantry", "x": 690, "y": 950, "count": 110, "facing": [0, 1]},
	{"team": 1, "type": "Spearmen", "x": 690, "y": 1140, "count": 130, "facing": [0, -1]},
	{"team": 0, "type": "Cavalry", "x": 690, "y": 340, "count": 40, "facing": [0, 1]}]

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## The battle under way, the swordsmen and those behind them, `behind` (the horse), both sent at the
## spearmen: its units by uid.
func _start(way: int, behind: Dictionary = FIGHT[2]) -> Array[Unit]:
	Replay.forced_seed = SEED
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.all_teams_control = true
	_battle.terrain = []
	_battle.field = Rect2(0, 0, 1400, 1700)
	_battle.scenario = FIGHT.duplicate(true)
	_battle.scenario[2] = behind.duplicate()
	_battle.scenario[2]["behind_the_fight"] = way
	add_child(_battle)
	await get_tree().physics_frame
	var out: Array[Unit] = []
	for child in _battle._units.get_children():
		if child is Unit:
			out.append(child)
	out.sort_custom(func(a: Unit, b: Unit) -> bool: return a.uid < b.uid)
	out[0].target_enemy = out[1]
	out[2].target_enemy = out[1]
	return out


## How far the foremost rider is from the hindmost of the foot, down the field.
func _gap(foot: Unit, horse: Unit) -> float:
	return Array(foot._sim_soldier_pos).map(func(p: Vector2) -> float: return p.y).min() \
			- Array(horse._sim_soldier_pos).map(func(p: Vector2) -> float: return p.y).max()


func _run(ticks: int) -> void:
	for _t in range(ticks):
		await get_tree().physics_frame


## How much nearer the hindmost of the foot `horse` come over the next second, in world units. The
## foot step on as men fall and the horse close up behind them, so their own pace tells less: over
## eight starts of this fight and each of the three orders, horse who wait went forward by up to 20 wu
## but came at most 8 nearer the foot, and horse told to press on came at least 18 nearer.
func _closing(foot: Unit, horse: Unit) -> float:
	var before: float = _gap(foot, horse)
	await _run(60)
	return before - _gap(foot, horse)


func test_horse_halt_a_rank_behind_friends_who_fight_and_go_on_when_the_way_is_clear() -> void:
	var units: Array[Unit] = await _start(BehindTheFight.Way.WAIT)
	var horse: Unit = units[2]
	assert_eq(horse.behind_the_fight, BehindTheFight.Way.WAIT, "a staged unit takes the setting")
	await _run(420)
	assert_lt(await _closing(units[0], horse), 15.0, "the horse close no further on them")
	assert_true(units[0].is_engaged(), "the foot fight")
	assert_gt(_gap(units[0], horse), 0.5 * horse.rank_pitch_wu(), "clear of their rear")
	assert_lt(_gap(units[0], horse), 2.0 * horse.rank_pitch_wu(), "but close up behind them")
	var stood: float = horse.position.y
	units[0].free()
	await _run(180)
	assert_gt(horse.position.y, stood + 60.0, "with the ground clear they go on at the foe")


func test_horse_sent_at_a_foes_flank_or_rear_wait_there_too() -> void:
	for mode in [Unit.ORDER_ATTACK_FLANK, Unit.ORDER_ATTACK_REAR]:
		var units: Array[Unit] = await _start(BehindTheFight.Way.WAIT)
		units[2].order_mode = mode
		await _run(420)
		assert_lt(await _closing(units[0], units[2]), 15.0, "the horse close no further on the foot")
		assert_gt(_gap(units[0], units[2]), 0.5 * units[2].rank_pitch_wu(), "clear of their rear")
		await after_each()


func test_horse_told_to_press_on_ride_into_their_rear() -> void:
	var units: Array[Unit] = await _start(BehindTheFight.Way.PRESS_ON)
	await _run(540)
	assert_lt(_gap(units[0], units[2]), 0.0, "the leading riders are in among the foot")


func test_only_a_block_closing_on_a_foe_waits_and_only_behind_friends_who_fight() -> void:
	var units: Array[Unit] = await _start(BehindTheFight.Way.WAIT)
	var horse: Unit = units[2]
	units[0].state = Unit.State.FIGHTING
	var to: Vector2 = units[1].position
	var half: Vector2 = horse._formation_local_half_extents()
	units[0].position = horse.position + Vector2(0, 420)   # in front of their leading rank
	units[0]._grid_angle_at_step = 0.0
	units[0]._ground_box = Rect2(units[0].position - Vector2(120, 60), Vector2(240, 120))
	var held: float = BehindTheFight.pace(horse, units[1], to, half, 100.0)
	assert_lt(held, 100.0, "friends who fight across the way slow them")
	assert_eq(BehindTheFight.pace(horse, null, to, half, 100.0), 100.0, "not on their way to no foe")
	assert_eq(BehindTheFight.pace(horse, units[1], horse.position, half, 100.0), 100.0, "nor once there")
	var near: float = horse.charge_distance
	horse.charge_distance = horse.position.distance_to(to) + 1.0
	assert_lt(BehindTheFight.pace(horse, units[1], to, half, 100.0), 100.0,
			"near enough to charge, they still wait while friends stand between them and the foe")
	var before: Rect2 = units[0]._ground_box
	units[0]._ground_box.position.y = to.y + 200.0
	assert_eq(BehindTheFight.pace(horse, units[1], to, half, 100.0), 100.0, "but charge a foe who stands before the friends")
	units[0]._ground_box = before
	horse.charge_distance = near
	horse.is_cavalry = false
	assert_lt(BehindTheFight.pace(horse, units[1], to, half, 100.0), 100.0, "foot do the same")
	horse.is_cavalry = true
	horse.behind_the_fight = BehindTheFight.Way.PRESS_ON
	assert_eq(BehindTheFight.pace(horse, units[1], to, half, 100.0), 100.0, "not when told to press on")
	horse.behind_the_fight = BehindTheFight.Way.WAIT
	units[0].state = Unit.State.IDLE
	units[0]._engaged_linger = 0.0
	assert_eq(BehindTheFight.pace(horse, units[1], to, half, 100.0), 100.0, "nor behind friends at rest")


## Swordsmen in place of the horse, as a second block of foot behind the first.
const SECOND_BLOCK := {"team": 0, "type": "Infantry", "x": 690, "y": 700, "count": 80, "facing": [0, 1]}


## How many of `behind` stand farther on than the hindmost of `front`, in among his men.
func _among(front: Unit, behind: Unit) -> int:
	var hindmost: float = Array(front._sim_soldier_pos).map(func(p: Vector2) -> float: return p.y).min()
	return Array(behind._sim_soldier_pos).filter(func(p: Vector2) -> bool: return p.y > hindmost).size()


func test_foot_wait_behind_friends_who_fight_and_press_in_when_ordered() -> void:
	var units: Array[Unit] = await _start(BehindTheFight.Way.WAIT, SECOND_BLOCK)
	await _run(600)
	assert_true(units[0].is_engaged(), "the first block fights")
	assert_eq(_among(units[0], units[2]), 0, "the second stays out of its ranks")
	assert_lt(_gap(units[0], units[2]), 3.0 * units[2].rank_pitch_wu(), "close up behind it")
	_battle.enqueue_unit_settings([units[2].uid], 0, 0, -1, -1, _battle.UnitSettingToggle.ON)
	await _run(240)
	assert_gt(_among(units[0], units[2]), 3, "ordered in, its men go in among the first block's")


func test_foot_keep_behind_a_friend_who_closes_on_the_same_foe() -> void:
	var units: Array[Unit] = await _start(BehindTheFight.Way.WAIT, SECOND_BLOCK)
	assert_true(FriendsMarching.followed(units[0], [units[0], units[2]]),
			"a friend on his way to a foe is one whom those behind him see")
	units[2].target_enemy = null
	units[2].has_move_target = false
	assert_false(FriendsMarching.followed(units[0], [units[0], units[2]]), "one with nowhere to go is not")


func test_of_two_sent_at_one_foe_the_nearer_goes_first() -> void:
	var units: Array[Unit] = await _start(BehindTheFight.Way.WAIT, SECOND_BLOCK)
	var first: Unit = units[0]
	var second: Unit = units[2]
	var foe: Unit = units[1]
	first._march_box = Rect2(-90, 740, 180, 80)
	second._march_box = Rect2(-90, 660, 180, 80)
	first.position = Vector2(0, 780)
	second.position = Vector2(0, 700)
	foe.position = Vector2(0, 1140)
	for u: Unit in [first, second]:
		u._grid_angle_at_step = 0.0
	var half: Vector2 = second._formation_local_half_extents()
	assert_lt(KeepBehind.pace_at(second, foe, foe.position, half, 50.0), 50.0, "the one behind keeps its distance")
	assert_eq(KeepBehind.pace_at(first, foe, foe.position, half, 50.0), 50.0, "the nearer goes on")
	first._march_box.position.x = 20.0
	assert_eq(KeepBehind.pace_at(second, foe, foe.position, half, 50.0), 50.0, "a friend before one side does not hold it")
	first._march_box.position.x = -90.0
	second.is_cavalry = true
	assert_eq(KeepBehind.pace_at(second, foe, foe.position, half, 50.0), 50.0, "horse ride on")
	second.is_cavalry = false
	foe.state = Unit.State.ROUTING
	assert_eq(KeepBehind.pace_at(second, foe, foe.position, half, 50.0), 50.0, "nobody keeps ranks in a chase")


func test_the_order_to_press_in_or_wait_is_recorded_and_plays_back() -> void:
	var units: Array[Unit] = await _start(BehindTheFight.Way.WAIT, SECOND_BLOCK)
	var uid: int = units[2].uid
	_battle.enqueue_unit_settings([uid], 0, 0, -1, -1, _battle.UnitSettingToggle.ON)
	assert_eq(units[2].behind_the_fight, BehindTheFight.Way.PRESS_ON, "ordered in")
	assert_eq(units[0].behind_the_fight, BehindTheFight.Way.WAIT, "nobody else is")
	var given: Dictionary = _battle._pending_orders[-1]
	var entry: Dictionary = preload("res://scripts/ReplayOrderEntry.gd").build(3, [uid], Vector2.ZERO,
			_battle.ORDER_UNIT_SETTINGS_ONLY, 0, 0, 0, INF, 0, 0.0, -1, 0, 0, -1, -1, 0, 0, 0, 0, 0, 0, 0, 0,
			-1, false, false, false, [], given["press_in_toggle"])
	var read: Dictionary = preload("res://scripts/ReplayDecoder.gd")._decode_order(entry)
	units[2].behind_the_fight = BehindTheFight.Way.WAIT
	_battle._apply_order_cmd(read)
	assert_eq(units[2].behind_the_fight, BehindTheFight.Way.PRESS_ON, "the replay orders him in too")
	_battle.enqueue_unit_settings([uid], 0, 0, -1, -1, _battle.UnitSettingToggle.OFF)
	assert_eq(units[2].behind_the_fight, BehindTheFight.Way.WAIT, "and out again")
	_battle.enqueue_unit_settings([uid], _battle.UnitSettingToggle.ON)
	assert_eq(units[2].behind_the_fight, BehindTheFight.Way.WAIT, "another setting leaves it alone")
	await _run(1)
	assert_eq(Replay._order_stream.orders[0].get("press_in_toggle", 0), _battle.UnitSettingToggle.ON,
			"the battle records it")


func test_the_setting_is_kept_in_a_snapshot() -> void:
	var units: Array[Unit] = await _start(BehindTheFight.Way.PRESS_ON)
	var kept: Dictionary = units[2].to_snapshot_dict()
	units[2].behind_the_fight = BehindTheFight.Way.WAIT
	units[2].apply_snapshot_dict(kept)
	assert_eq(units[2].behind_the_fight, BehindTheFight.Way.PRESS_ON)
