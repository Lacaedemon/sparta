extends GutTest
## Horse sent at a foe whom friends in front of them are fighting (BehindTheFight): they halt a rank's
## distance behind those friends with their ranks kept, go on once the friends are off their way, and
## with PRESS_ON ride into the friends' rear.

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


## The battle under way, the foot and the horse both sent at the spearmen: its units by uid.
func _start(way: int) -> Array[Unit]:
	Replay.forced_seed = SEED
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.all_teams_control = true
	_battle.terrain = []
	_battle.field = Rect2(0, 0, 1400, 1700)
	_battle.scenario = FIGHT.duplicate(true)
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


func test_only_horse_closing_on_a_foe_wait_and_only_behind_friends_who_fight() -> void:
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
	assert_eq(BehindTheFight.pace(horse, units[1], to, half, 100.0), 100.0, "nor foot")
	horse.is_cavalry = true
	horse.behind_the_fight = BehindTheFight.Way.PRESS_ON
	assert_eq(BehindTheFight.pace(horse, units[1], to, half, 100.0), 100.0, "nor told to press on")
	horse.behind_the_fight = BehindTheFight.Way.WAIT
	units[0].state = Unit.State.IDLE
	units[0]._engaged_linger = 0.0
	assert_eq(BehindTheFight.pace(horse, units[1], to, half, 100.0), 100.0, "nor behind friends at rest")


func test_the_setting_is_kept_in_a_snapshot() -> void:
	var units: Array[Unit] = await _start(BehindTheFight.Way.PRESS_ON)
	var kept: Dictionary = units[2].to_snapshot_dict()
	units[2].behind_the_fight = BehindTheFight.Way.WAIT
	units[2].apply_snapshot_dict(kept)
	assert_eq(units[2].behind_the_fight, BehindTheFight.Way.PRESS_ON)
