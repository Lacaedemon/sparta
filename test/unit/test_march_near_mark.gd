extends GutTest
## A block whose mark lies on the ground it stands on (Unit._on_own_ground) keeps its front and steps
## to the mark as it faces. It does not turn after the bearing to it, so bodies that push its centre
## off its line do not send it wheeling round its mark.

const DELTA := 1.0 / 60.0

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## The units of the default parade line, by uid, on open ground: the default map's wood would slow some men.
func _parade_line() -> Array[Unit]:
	Replay.forced_seed = 12345
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.terrain = []
	add_child(_battle)
	for _i in range(8):
		await get_tree().physics_frame
	var out: Array[Unit] = []
	for child in _battle._units.get_children():
		if child is Unit:
			out.append(child)
	out.sort_custom(func(a: Unit, b: Unit) -> bool: return a.uid < b.uid)
	return out


func test_a_block_shifted_close_by_its_neighbour_keeps_its_front_and_arrives() -> void:
	const TICKS := 600
	var units: Array[Unit] = await _parade_line()
	var u: Unit = units[3]
	var front: Vector2 = u.facing
	var dest: Vector2 = u.position + Vector2(29, 51)
	assert_true(u._on_own_ground(dest - u.position), "precondition: a mark on its own ground")
	_battle.enqueue_order([u.uid], dest, -1)
	var took: int = TICKS
	for t in range(TICKS):
		await get_tree().physics_frame
		if u.current_order == null and not u.has_move_target:
			took = t
			break
	gut.p("shifted: took %d, at %s of %s, facing %s from %s" % [took, u.position, dest, u.facing, front])
	assert_lt(took, TICKS, "its order ended")
	assert_lt(u.position.distance_to(dest), u.soldier_body_radius(), "at its mark")
	assert_almost_eq(u.facing.angle_to(front), 0.0, 0.001, "its front as it was")


## Deep riders sent to a mark on their own ground well off their front (past the moving wheel's
## 45 degrees, short of the lateral pivot, which takes over where the move runs twice as far
## across as ahead, about 63 degrees) do not wheel: the wheel would carry them away from it
## (Unit.moving_wheel_suits). They take the foot route instead, which on their own ground keeps
## their front and steps them to the mark.
func test_deep_riders_sent_to_their_own_ground_off_their_front_keep_it() -> void:
	const TICKS := 900
	var units: Array[Unit] = await _parade_line()
	var u: Unit = units[3]
	assert_true(u.is_cavalry, "precondition: riders")
	var front: Vector2 = u.facing
	var half: Vector2 = u._formation_local_half_extents()
	var off: Vector2 = front.rotated(deg_to_rad(50.0)) * (half.x * 0.8 / sin(deg_to_rad(50.0)))
	assert_true(u._on_own_ground(off), "precondition: a mark on its own ground")
	assert_true(UnitManeuver.is_moving_wheel_turn(true, front, off), "precondition: wide enough to wheel")
	assert_false(UnitManeuver.is_sidestep(front, off), "precondition: no side-step")
	assert_false(UnitManeuver.is_lateral_pivot(front, off), "precondition: no quarter turn")
	assert_false(UnitManeuver.is_rear_move(front, off), "precondition: no turn about")
	assert_false(u.moving_wheel_suits(u.position + off), "precondition: a wheel would not suit")
	var dest: Vector2 = u.position + off
	_battle.enqueue_order([u.uid], dest, -1)
	var wheeled := false
	var worst := 0.0
	var took: int = TICKS
	for t in range(TICKS):
		await get_tree().physics_frame
		wheeled = wheeled or u.is_wheeling()
		worst = maxf(worst, absf(u.facing.angle_to(front)))
		if u.current_order == null and not u.has_move_target:
			took = t
			break
	gut.p("riders on their ground: took %d, at %s of %s, turned at most %.2f degrees"
			% [took, u.position, dest, rad_to_deg(worst)])
	assert_false(wheeled, "they never wheel")
	assert_lt(took, TICKS, "their order ended")
	assert_lt(u.position.distance_to(dest), u.soldier_body_radius(), "at their mark")
	assert_lt(worst, deg_to_rad(1.0), "their front kept all the way")


## The word on its front is no side-step: the march keeps the pace it was ordered.
func test_a_block_told_to_keep_its_front_marches_at_the_pace_ordered() -> void:
	var u := Unit.new()
	u.relational_keeping = false   # a test of the slot grid
	add_child_autofree(u)
	u.position = Vector2.ZERO
	u.facing = Vector2.DOWN
	var order := Order.new_move(Vector2(0, 10), 0, Unit.GAIT_JOG)
	u.set_current_order(order)
	u._settle_front_for(order.target_pos)
	assert_eq(u.march_front, Vector2.DOWN, "it keeps its front")
	assert_eq(u.ordered_facing, Vector2.ZERO, "with no side-step's hold")
	for _t in range(120):
		u._move_to(Vector2(400, 0), DELTA, true)   # a long way round, so it comes up to its pace
	assert_gt(u._current_speed, u.walk_speed, "at the jog it was ordered, not a side-step's walk")
	assert_almost_eq(u.facing.angle_to(Vector2.DOWN), 0.0, 0.0001, "its front kept all the way")
	var saved: Dictionary = u.to_snapshot_dict()
	u.set_current_order(Order.new_move(Vector2(0, 2000)))
	assert_eq(u.march_front, Vector2.ZERO, "a new order starts with nothing said")
	u.apply_snapshot_dict(saved)
	assert_eq(u.march_front, Vector2.DOWN, "and the snapshot keeps the word")


## The word on its front was given with its order, and goes with it: a cancelled order, and a queue
## cleared (as a rout clears it), leave nothing said of the block's front.
func test_the_word_on_its_front_goes_with_its_order() -> void:
	for clear in [false, true]:
		var u := Unit.new()
		u.relational_keeping = false   # a test of the slot grid
		add_child_autofree(u)
		u.position = Vector2.ZERO
		u.facing = Vector2.DOWN
		u.set_current_order(Order.new_move(Vector2(0, 10)))
		u._settle_front_for(Vector2(0, 10))
		assert_eq(u.march_front, Vector2.DOWN, "precondition: told to keep its front")
		if clear:
			u.clear_orders()
		else:
			u.cancel_order_at(0)
		assert_eq(u.march_front, Vector2.ZERO,
				"nothing said of its front once its order is %s" % ("cleared" if clear else "cancelled"))


func test_an_ordered_block_turns_to_a_mark_only_off_its_own_ground() -> void:
	for off_it in [false, true]:
		var u := Unit.new()
		u.relational_keeping = false   # a test of the slot grid
		add_child_autofree(u)
		u.position = Vector2.ZERO
		u.facing = Vector2.DOWN
		var half: Vector2 = u._formation_local_half_extents()
		var mark := Vector2(half.x * 0.5, half.y + (10.0 if off_it else -10.0))
		u._settle_front_for(mark)   # as its order comes
		u._move_to(mark, DELTA, true)
		if off_it:
			assert_ne(u.facing, Vector2.DOWN, "off it, the block turns to its march")
		else:
			assert_almost_eq(u.facing.angle_to(Vector2.DOWN), 0.0, 0.0001, "on it, it keeps its front")
		assert_gt(u.position.length(), 0.0, "and it marches either way")


## Sent just off its own ground, a block turns to its march and finishes the turn, though the mark
## comes onto its ground as it goes.
func test_a_block_sent_just_off_its_ground_finishes_its_turn() -> void:
	const TICKS := 1500
	var units: Array[Unit] = await _parade_line()
	var u: Unit = units[1]
	u.relational_keeping = false   # a test of the slot grid
	u.reform_before_move = false   # it turns on the march, not standing
	for other in units:
		if other != u:
			other.position += Vector2(0, -2000)   # nobody near it
			other.seed_sim_soldiers()
	var half: Vector2 = u._formation_local_half_extents()
	var off: Vector2 = Vector2(half.x * 0.5, half.y + 10.0).rotated(u.facing.angle() - PI * 0.5)
	assert_false(u._on_own_ground(off), "precondition: a mark just off its ground")
	assert_gt(absf(u.facing.angle_to(off)), deg_to_rad(20.0), "precondition: well off its front")
	var dest: Vector2 = u.position + off
	_battle.enqueue_order([u.uid], dest, -1)
	var took: int = TICKS
	for t in range(TICKS):
		await get_tree().physics_frame
		if u.current_order == null and not u.has_move_target:
			took = t
			break
	gut.p("oblique: took %d, at %s of %s, %.2f degrees off the march's bearing"
			% [took, u.position, dest, rad_to_deg(u.facing.angle_to(off))])
	assert_lt(took, TICKS, "its order ended")
	assert_lt(u.position.distance_to(dest), u.soldier_body_radius(), "at its mark")
	assert_almost_eq(u.facing.angle_to(off), 0.0, deg_to_rad(3.0), "fronting the way it marched")


## The corner of a route round rock lies on the block's ground; the mark it was sent to does not.
func test_a_corner_of_its_route_does_not_stop_a_blocks_turn() -> void:
	const ROCK := Rect2(600, 1190, 374, 200)
	var old: PathField = PathField.active
	var field := PathField.new(Rect2(0, 0, 4000, 4000))
	field.block_rect(ROCK)
	PathField.active = field
	var u := Unit.new()
	add_child_autofree(u)
	u.position = Vector2(1000, 1000)
	u.facing = Vector2.DOWN
	var mark := Vector2(900, 1900)
	var half: Vector2 = u._formation_local_half_extents()
	var corner: Vector2 = field.next_step(u.position, mark, u.terrain_clearance(mark - u.position, half),
			u.funnel_lane_offset(mark, half), u.corner_clearance(half)) - u.position
	u._settle_front_for(mark)
	for _t in range(120):
		u._move_to(mark, DELTA, true)
	PathField.active = old
	gut.p("routed: corner %s of half %s, facing %s, last %.1f degrees off the corner"
			% [corner, half, u.facing, rad_to_deg(u.facing.angle_to(corner))])
	assert_true(absf(corner.x) <= half.x and absf(corner.y) <= half.y, "precondition: a corner on its ground")
	assert_gt(absf(corner.angle_to(Vector2.DOWN)), deg_to_rad(20.0), "precondition: off its front")
	assert_gt(absf(u.facing.angle_to(Vector2.DOWN)), deg_to_rad(10.0), "it turns to the leg it marches")


func test_a_blocks_own_ground_turns_with_its_grid() -> void:
	var u := Unit.new()
	add_child_autofree(u)
	u.facing = Vector2.DOWN
	var half: Vector2 = u._formation_local_half_extents()
	assert_gt(half.x, half.y + 10.0, "precondition: wider than deep")
	var wide := Vector2(half.x - 1.0, 0)
	assert_true(u._on_own_ground(wide), "out to its flank")
	assert_false(u._on_own_ground(wide.rotated(PI * 0.5)), "not as far ahead")
	u.facing = Vector2.RIGHT
	assert_true(u._on_own_ground(wide.rotated(PI * 0.5)), "its flank lies there once it faces east")
	u._formation_angle = PI * 0.5
	assert_true(u._on_own_ground(wide), "and back with its grid folded a quarter turn")
	u._formation_angle = 0.0
	u._grid_lag = PI * 0.5
	assert_true(u._on_own_ground(wide), "or with its grid trailing its facing by a quarter turn")
