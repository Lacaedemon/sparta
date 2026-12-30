extends GutTest
## Each man of a formed block is slowed and tired by the ground under his own feet (OwnGround): where
## half a block's front crosses slow ground, the men there fall behind and spend more, and the men on
## the open ground beside them neither slow nor tire for it.

const DT := 1.0 / 60.0
const SLOW := 0.5

var _was: PathField
var _u: Unit


func before_each() -> void:
	_was = PathField.active
	PathField.active = PathField.new(Rect2(0.0, 0.0, 1200.0, 2400.0))


func after_each() -> void:
	PathField.active = _was


## A block of eight files astride x 600, facing down.
func _block(keeping: bool) -> void:
	_u = Unit.new()
	_u.max_soldiers = 64
	_u.frontage_override = 8
	add_child_autofree(_u)
	_u.uid = 1
	_u.facing = Vector2.DOWN
	_u.position = Vector2(600.0, 200.0)
	_u.reform_before_move = false
	_u.relational_keeping = keeping
	_u.seed_sim_soldiers()
	_tick()


func _tick() -> void:
	_u._physics_process(DT)
	SoldierBodies.step(_u, DT)
	SoldierBodies.couple(_u, DT)


func _march(gait: int, ticks: int) -> void:
	var dest: Vector2 = _u.position + Vector2(0.0, 1500.0)
	_u.orders.assign([Order.new_move(dest, 0, gait)])
	_u.current_order = _u.orders[0]
	_u.move_target = dest
	_u.has_move_target = true
	_u.state = Unit.State.MOVING
	for _i in range(ticks):
		_tick()


## The front man's y, the mean stamina and the fastest pace of the men with x from `lo` to `hi`.
func _of_men(lo: float, hi: float) -> Dictionary:
	var out := {"front": -INF, "stamina": 0.0, "pace": 0.0, "men": 0}
	for i in range(_u.soldiers):
		var p: Vector2 = _u._sim_soldier_pos[i]
		if p.x < lo or p.x >= hi:
			continue
		out["men"] += 1
		out["front"] = maxf(out["front"], p.y)
		out["stamina"] += _u._sim_soldier_stamina[i]
		out["pace"] = maxf(out["pace"], _u._sim_body_vel[i].length())
	out["stamina"] /= out["men"]
	return out


## The side of the block its guide goes on decides whom the others keep on, so the slow half is the other.
func _slow_away_from_the_guide() -> void:
	var guide: float = _u._sim_soldier_pos[SoldierKeepingGuide.guide_of(_u)].x
	PathField.active.set_speed_rect(Rect2(600.0 if guide < 600.0 else 0.0, 0.0, 600.0, 2400.0), SLOW)


func test_at_a_jog_the_men_on_slow_ground_fall_behind_those_beside_them() -> void:
	_block(true)
	_slow_away_from_the_guide()
	_march(Unit.GAIT_JOG, 360)
	var sides: Array = [_of_men(600.0, 1200.0), _of_men(0.0, 600.0)]
	sides.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["front"] > b["front"])
	var open: Dictionary = sides[0]
	var slow: Dictionary = sides[1]
	assert_almost_eq(open["pace"], _u.jog_speed, 1.0, "the men on open ground jog on with the guide")
	assert_almost_eq(slow["pace"], _u.jog_speed * SLOW, 1.0, "the others make half of it")
	assert_gt(open["front"] - slow["front"], 100.0, "and the line has opened between them")


func test_a_block_on_its_grid_leaves_them_behind_too() -> void:
	_block(false)
	PathField.active.set_speed_rect(Rect2(0.0, 0.0, 600.0, 2400.0), SLOW)
	_march(Unit.GAIT_JOG, 240)
	var slow: Dictionary = _of_men(0.0, 600.0)
	assert_lt(slow["pace"], _u.jog_speed * SLOW + 1.0, "none on it goes faster than it lets him")
	assert_gt(_of_men(600.0, 1200.0)["front"] - slow["front"], 20.0, "so they drop back")


func test_a_man_working_harder_to_keep_up_tires_alone() -> void:
	_block(true)
	_slow_away_from_the_guide()
	_march(Unit.GAIT_WALK, 300)
	var sides: Array = [_of_men(0.0, 600.0)["stamina"], _of_men(600.0, 1200.0)["stamina"]]
	assert_almost_eq(float(sides.max()), _u.max_stamina, 0.001, "a walk on open ground costs nothing")
	assert_lt(float(sides.min()), _u.max_stamina - 1.0, "on slow ground the same way does")


func test_in_a_fight_the_ground_makes_no_man_tire_faster_than_another() -> void:
	_block(false)
	PathField.active.set_speed_rect(Rect2(0.0, 0.0, 600.0, 2400.0), SLOW)
	for contact in [false, true]:
		_u._in_enemy_contact = contact
		_u._sim_soldier_stamina.fill(50.0)
		_u._sim_body_vel.fill(Vector2(0.0, _u.jog_speed))
		SoldierBodies.step(_u, DT)
		var apart: float = absf(_of_men(0.0, 600.0)["stamina"] - _of_men(600.0, 1200.0)["stamina"])
		if contact:
			assert_almost_eq(apart, 0.0, 0.0001, "in contact all are billed alike")
		else:
			assert_gt(apart, 0.0001, "out of it those on slow ground pay for their own effort")
