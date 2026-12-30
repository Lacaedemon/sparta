extends GutTest
## The guide of a block whose men keep on each other goes at the pace his order asks of any block
## (Unit._order_pace), read where the block's middle is on its way to its end, and slowed by the
## ground under his own feet. Told to run, he does not stop while his block wheels.

const DT := 1.0 / 60.0

var _was: PathField


func before_each() -> void:
	_was = PathField.active


func after_each() -> void:
	PathField.active = _was


func _block(files: int = 8, men: int = 64) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = men
	u.frontage_override = files
	add_child_autofree(u)
	u.uid = 1
	u.facing = Vector2.DOWN
	u.position = Vector2(600.0, 200.0)
	u.reform_before_move = false
	u.seed_sim_soldiers()
	u.relational_keeping = true
	_tick(u)
	return u


func _tick(u: Unit) -> void:
	u._physics_process(DT)
	SoldierBodies.step(u, DT)
	SoldierBodies.couple(u, DT)


func _order(u: Unit, dest: Vector2, gait: int, haste: bool = false) -> void:
	u.orders.clear()
	u.orders.append(Order.new_move(dest, 0, gait, haste))
	u.current_order = u.orders[0]
	u.move_target = dest
	u.has_move_target = true
	u.state = Unit.State.MOVING


func _guide_pace(u: Unit) -> float:
	return u._sim_body_vel[SoldierKeepingGuide.guide_of(u)].length()


## How far the farthest man of `u` stands off the place he keeps by the men beside and before him.
func _off(u: Unit) -> float:
	var places: PackedVector2Array = SoldierKeeping.targets(u, u.soldiers)["places"]
	var out: float = 0.0
	for i in range(u.soldiers):
		if i != SoldierKeepingGuide.guide_of(u):
			out = maxf(out, u._sim_soldier_pos[i].distance_to(places[i]))
	return out


## Marches `u` to the end of its order and lets its men come to rest: the guide's highest pace farther
## than `near` from the end and nearer, the farthest any man was off his place, and whether the
## march ended.
func _march(u: Unit, near: float) -> Dictionary:
	var out := {"far": 0.0, "near": 0.0, "off": 0.0, "ended": false}
	for _s in range(3000):
		var leg: String = "far" if GuideWay.middle(u).distance_to(u.move_target) > near else "near"
		_tick(u)
		if not u.has_move_target:
			out["ended"] = true
			break
		out[leg] = maxf(out[leg], _guide_pace(u))
		out["off"] = maxf(out["off"], _off(u))
	for _s in range(200):
		_tick(u)
	return out


func test_told_to_run_he_jogs_far_out_and_sprints_the_last_stretch() -> void:
	var u := _block()
	var dest: Vector2 = u.position + Vector2(0.0, 700.0)
	_order(u, dest, Unit.GAIT_RUN)
	var m: Dictionary = _march(u, Unit.SPRINT_START_DISTANCE)
	assert_almost_eq(m["far"], u.jog_speed, 1.0, "he jogs while the end is far off")
	assert_gt(m["near"], u.jog_speed + 15.0, "and sprints once it is near")
	assert_lt(m["off"], u.rank_pitch_wu() * 0.5, "his men keep up with him")
	assert_true(m["ended"], "the march ends")
	assert_lt(u.position.distance_to(dest), 0.5, "on its mark")


func test_given_no_gait_he_walks_jogs_under_fire_and_sprints_near() -> void:
	var u := _block()
	_order(u, u.position + Vector2(0.0, 700.0), -1)
	_tick(u)
	assert_almost_eq(u.guide_speed(), u.walk_speed, 0.01, "he walks while the end is far off")
	u._under_fire = true
	assert_almost_eq(u.guide_speed(), u.jog_speed, 0.01, "he jogs under fire")
	u._under_fire = false
	u.walk_advance = true
	assert_almost_eq(_march(u, Unit.SPRINT_START_DISTANCE)["near"], u.walk_speed, 1.0,
			"told to walk up, he walks all the way")
	u.walk_advance = false
	_order(u, u.position + Vector2(0.0, 400.0), -1)
	assert_gt(_march(u, Unit.SPRINT_START_DISTANCE)["near"], u.jog_speed + 5.0,
			"else he sprints the last stretch")


func test_slow_ground_slows_him_by_what_is_under_his_own_feet() -> void:
	var u := _block()
	PathField.active = PathField.new(Rect2(0.0, 0.0, 1200.0, 1200.0))
	var feet: Vector2 = u._sim_soldier_pos[SoldierKeepingGuide.guide_of(u)]
	var ahead: float = feet.y - u.position.y
	assert_gt(ahead, 20.0, "setup: he stands before the middle of the block")
	PathField.active.set_speed_rect(Rect2(0.0, feet.y + 100.0, 1200.0, 200.0), 0.5)
	_order(u, u.position + Vector2(0.0, 700.0), Unit.GAIT_WALK)
	var on := 0.0
	var beyond := 0.0
	var guide: int = SoldierKeepingGuide.guide_of(u)
	while u.has_move_target and u._sim_soldier_pos[guide].y < feet.y + 420.0:
		_tick(u)
		var y: float = u._sim_soldier_pos[guide].y - feet.y
		if y > 150.0 and y < 295.0:
			on = maxf(on, _guide_pace(u))
		elif y > 350.0:
			beyond = maxf(beyond, _guide_pace(u))
	assert_almost_eq(on, u.walk_speed * 0.5, 0.5, "on it he goes at half his walk")
	assert_almost_eq(beyond, u.walk_speed, 0.5, "and off it at his walk")
	for _s in range(240):
		_tick(u)
	assert_lt(_off(u), u.rank_pitch_wu() * 0.5, "his men are up with him once they are off it too")


func test_told_to_run_he_goes_on_while_his_block_wheels() -> void:
	var gone := {}
	for haste: bool in [true, false]:
		var u := _block()
		var from: Vector2 = u.position
		var dest: Vector2 = from + Vector2.DOWN.rotated(-PI / 4.0) * 500.0
		_order(u, dest, Unit.GAIT_RUN, haste)
		var guide: Vector2 = Vector2.INF
		var off: float = 0.0
		for _s in range(3000):
			_tick(u)
			if not guide.is_finite():
				guide = u._sim_soldier_pos[SoldierKeepingGuide.guide_of(u)]
			if GuideWheel.left(u) == 0.0:
				break
			gone[haste] = u._sim_soldier_pos[SoldierKeepingGuide.guide_of(u)].distance_to(guide)
			off = maxf(off, _off(u))
		assert_lt(absf(u.facing.angle_to(dest - u.position)), deg_to_rad(5.0), "the block came round")
		assert_lt(off, u.rank_pitch_wu() * 0.5, "with every man near his place")
		assert_true(_march(u, 0.0)["ended"], "its march ends")
		assert_lt(u.position.distance_to(dest), 0.5, "on its mark")
	assert_lt(gone[false], 1.0, "a guide not in haste marks time for the wheel")
	assert_gt(gone[true], 50.0, "one told to run does not")
