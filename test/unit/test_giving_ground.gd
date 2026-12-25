extends GutTest
## A block coming out of a fight gives ground man by man: every man steps back at his own walk,
## those in reach of the foe with the rest, and the block stands where its men stand.

const DT := 1.0 / 60.0

var _old_path: PathField


func before_each() -> void:
	_old_path = PathField.active
	PathField.active = null


func after_each() -> void:
	PathField.active = _old_path


## A block facing down the field, in a fight, ordered to a mark `back` behind it.
func _withdrawing(back: float, men: int = 60) -> Unit:
	var u := Unit.new()
	u.max_soldiers = men
	add_child_autofree(u)
	u.position = Vector2.ZERO
	u.facing = Vector2.DOWN
	u.seed_sim_soldiers()
	u.set_current_order(Order.new_move(Vector2(0.0, -back)))
	u.has_move_target = true
	u.move_target = Vector2(0.0, -back)
	u.state = Unit.State.FIGHTING
	return u


## One tick of the fight around it, its own decision and its men's step.
func _tick(u: Unit) -> void:
	u._in_enemy_contact = true
	u._engaged_linger = Unit.ENGAGED_LINGER
	u._think(DT)
	SoldierBodies.step(u, DT)
	SoldierBodies.couple(u, DT)


func test_the_men_in_reach_of_the_foe_step_back_with_the_rest() -> void:
	var u := _withdrawing(400.0)
	var from: PackedVector2Array = u._sim_soldier_pos.duplicate()
	for i in range(180):
		_tick(u)
	assert_true(u._withdrawal_peeling, "still coming out of the fight")
	assert_false(u.body_tier_soldier_indices(from.size()).is_empty(), "some men are in the fight")
	var least := INF
	var most := 0.0
	for i in range(from.size()):
		var back: float = from[i].y - u._sim_soldier_pos[i].y
		least = minf(least, back)
		most = maxf(most, back)
	assert_gt(least, 1.5 * u.file_pitch_wu(), "every man has gone back")
	assert_lt(most - least, 1.0, "and no man has left another behind")


func test_the_block_stands_where_its_men_stand() -> void:
	var u := _withdrawing(400.0)
	for i in range(20):
		_tick(u)
	var was: Vector2 = u.position
	var shove := Vector2(6.0, 9.0)
	for i in range(u._sim_soldier_pos.size()):
		u._sim_soldier_pos[i] += shove
	SoldierBodies.couple(u, DT)
	assert_almost_eq(u.position.x - was.x, shove.x, 0.01)
	assert_almost_eq(u.position.y - was.y, shove.y, 0.01)


func test_it_stops_stepping_back_at_its_mark_though_the_foe_still_presses() -> void:
	var u := _withdrawing(110.0)
	var ticks := 0
	while ticks < 600 and (ticks == 0 or u._withdrawal_peeling):
		_tick(u)
		ticks += 1
	assert_lt(ticks, 600, "it ends")
	assert_almost_eq(u.position.y, -110.0, 5.0, "at the mark")


func test_a_block_played_without_men_goes_back_as_one() -> void:
	var u := _withdrawing(400.0)
	u._sim_soldier_pos = PackedVector2Array()
	for i in range(60):
		u._in_enemy_contact = true
		u._engaged_linger = Unit.ENGAGED_LINGER
		u._think(DT)
	assert_lt(u.position.y, -5.0)
	assert_almost_eq(u.position.x, 0.0, 0.01)


func test_rough_ground_slows_the_step_back() -> void:
	PathField.active = PathField.new(Rect2(-1000.0, -1000.0, 2000.0, 2000.0))
	var u := _withdrawing(400.0)
	var open: float = GivingGround.pace_back(u, 100.0).length()
	PathField.active.set_speed_rect(Rect2(-500.0, -500.0, 1000.0, 1000.0), 0.5)
	assert_almost_eq(GivingGround.pace_back(u, 100.0).length(), 0.5 * open, 0.01)
