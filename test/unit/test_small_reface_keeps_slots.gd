extends GutTest
## A march that turns its heading without a formed pivot (an undisciplined or hasty march) turns
## `facing` at once but, out of enemy contact, leaves its slot grid where the men stand
## (Unit._reface); the grid then turns after the heading no faster than the man on its farthest
## slot can follow (Unit._advance_grid_lag). In contact the grid still turns with the heading.
##
## The regression this pins: such a correction went through _face_dir unfolded, so the whole
## slot grid turned about the anchor in the same tick and a block's corner slots jumped by a
## chord of its corner radius.

const START := Vector2(500.0, 500.0)
const MEN := 120
# The correction: well under the snap-absorb threshold, so main leaves it unfolded.
const TURN_DEG := 35.0
# A correction still under the threshold, but wide enough that the grid's turn reaches its rate
# cap (checked in the test that uses it).
const WIDE_TURN_DEG := 70.0
# Ticks to follow the grid's turn for: past the bounded turn's settle time for TURN_DEG.
const TURN_TICKS := 240
# How far off the march destination lies (wu): far enough that the first tick only turns.
const MARCH_RANGE := 1000.0
# A foe behind the block: past the threshold, so the men turn where they stand.
const BEHIND_DEG := 130.0
## How far a foe beside a friend stands off the way to him, a turn that needs no snap (degrees).
const FOE_BESIDE_FRIEND_DEG := 10.0
# Foes well to the side of the block and behind it, all past the threshold.
const FAR_OFF_DEGS: Array[float] = [80.0, 90.0, 90.4, 100.0, BEHIND_DEG, 155.0]
# How far (deg) a chased foe's bearing drifts each tick, and how far off its heading the grid may
# trail that drift.
const CHASE_DRIFT_DEG := 0.01
const CHASE_TRAIL_DEG := 0.5
# Float slack on a slot's position (wu): the grid is rebuilt through float32 facings.
const SLOT_EPS := 0.01   # tuned in wu, solver epsilon
# Float slack on an angle (rad).
const ANGLE_EPS := 0.0001   # solver epsilon
# The fed-forward gap must be under this share of the arrival-only gap. Measured on this
# staging the share is 0.13; 0.25 leaves about a factor-two margin.
const FED_GAP_SHARE := 0.25


func _unit(face: Vector2) -> Unit:
	var u: Unit = Unit.new()
	u.relational_keeping = false   # a test of the slot grid
	u.max_soldiers = MEN
	add_child_autofree(u)   # _ready() sets soldiers = max_soldiers
	u.uid = 1
	u.team = 0
	u.position = START
	u.facing = face
	u.seed_sim_soldiers()
	return u


## March `u` for one tick at a foe who stands toward `point`, as an attack or a chase does.
func _march_on_foe(u: Unit, point: Vector2) -> void:
	if u._quarry == null:
		u._quarry = autofree(Unit.new())   # who _think took for its quarry
		u._quarry.team = 1
	u._quarry.position = point
	u._move_to(point, _tick(), false, true)


func _tick() -> float:
	return 1.0 / float(Engine.physics_ticks_per_second)


## The farthest any slot of `after` lies from its slot in `before` carried by `shift` (wu):
## how far the grid turned its slots about the anchor, beyond translating with it.
func _worst_slot_turn(before: PackedVector2Array, after: PackedVector2Array, shift: Vector2) -> float:
	var worst: float = 0.0
	for i in range(mini(before.size(), after.size())):
		worst = maxf(worst, after[i].distance_to(before[i] + shift))
	return worst


## The most one tick can move a slot by turning the grid: the farthest slot sits at the
## block's corner radius, and the grid turns at most jog_speed / radius rad/s.
func _slot_turn_bound(u: Unit) -> float:
	return u.jog_speed * _tick() + SLOT_EPS


func _bearing(deg: float) -> Vector2:
	return Vector2.UP.rotated(deg_to_rad(deg))


## Turn `u`'s heading `deg` degrees off north the way a march without a formed pivot does.
func _reface_to(u: Unit, deg: float) -> void:
	u._reface(_bearing(deg))


func test_an_undisciplined_march_turns_its_heading_but_not_its_grid() -> void:
	var u := _unit(Vector2.UP)
	u.disciplined = false
	var before: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var anchor_before: Vector2 = u.position
	u._move_to(START + _bearing(TURN_DEG) * MARCH_RANGE, _tick(), true)
	assert_almost_eq(angle_difference(u.facing.angle(), _bearing(TURN_DEG).angle()), 0.0, ANGLE_EPS,
			"the heading takes the travel direction at once, as before")
	var after: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	assert_lte(_worst_slot_turn(before, after, u.position - anchor_before), _slot_turn_bound(u),
			"the slots only carry along with the anchor (main turned the grid %.0f degrees in one tick)"
			% TURN_DEG)


func test_a_hasty_march_turns_its_heading_but_not_its_grid() -> void:
	var u := _unit(Vector2.UP)
	u.set_current_order(Order.new_move(START + _bearing(TURN_DEG) * MARCH_RANGE))
	u.current_order.haste = true
	assert_true(u._is_move_order_in_haste(), "setup: a hasty order marches without a formed pivot")
	var before: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var anchor_before: Vector2 = u.position
	u._move_to(START + _bearing(TURN_DEG) * MARCH_RANGE, _tick(), true)
	assert_lte(_worst_slot_turn(before, u.soldier_world_slots(u.soldiers), u.position - anchor_before),
			_slot_turn_bound(u), "the slots only carry along with the anchor")


func test_a_march_that_closes_on_a_foe_turns_its_heading_but_not_its_grid() -> void:
	# An attack or a chase (_move_to's formed_turn) by a block that does not pivot as a formation,
	# undrilled or in haste.
	for drilled: bool in [false, true]:
		var u := _unit(Vector2.UP)
		u.disciplined = drilled
		u.set_current_order(Order.new_move(START + _bearing(TURN_DEG) * MARCH_RANGE))
		u.current_order.haste = drilled
		assert_eq(u._is_move_order_in_haste(), drilled, "setup: the drilled block is in haste")
		var before: PackedVector2Array = u.soldier_world_slots(u.soldiers)
		var anchor_before: Vector2 = u.position
		_march_on_foe(u, START + _bearing(TURN_DEG) * MARCH_RANGE)
		assert_almost_eq(angle_difference(u.facing.angle(), _bearing(TURN_DEG).angle()), 0.0, ANGLE_EPS,
				"drilled %s: the heading takes the way to the foe at once" % drilled)
		assert_lte(_worst_slot_turn(before, u.soldier_world_slots(u.soldiers), u.position - anchor_before),
				_slot_turn_bound(u), "drilled %s: the slots only carry along with the anchor" % drilled)


func test_ranks_caught_half_way_round_by_the_fight_come_square_once_it_is_over() -> void:
	# An undrilled block sent at a foe near by meets him before its ranks have come round.
	var u := _unit(Vector2.UP)
	u.disciplined = false
	_march_on_foe(u, START + _bearing(WIDE_TURN_DEG) * MARCH_RANGE)
	u._in_enemy_contact = true
	for t in range(10):
		u._advance_grid_lag(_tick())
	assert_almost_eq(absf(u.grid_fold()), deg_to_rad(WIDE_TURN_DEG), ANGLE_EPS,
			"the ranks stand where the fight caught them")
	# He gives way and the block chases him, its aim drifting a little every tick.
	u._in_enemy_contact = false
	_chase_until_square(u, WIDE_TURN_DEG)


func test_ranks_that_turned_in_the_fight_come_square_through_the_chase() -> void:
	# The men turned where they stood to a foe on their flank, who then gives way.
	var u := _unit(Vector2.UP)
	u.disciplined = false
	u._in_enemy_contact = true
	u._face_dir(_bearing(WIDE_TURN_DEG), true)
	assert_almost_eq(absf(u.grid_fold()), deg_to_rad(WIDE_TURN_DEG), ANGLE_EPS,
			"the men turned, not the ranks")
	u._in_enemy_contact = false
	_chase_until_square(u, WIDE_TURN_DEG)


func test_a_lag_grown_past_the_threshold_is_still_turned_out() -> void:
	# Two turns in two ticks, together past the snap-absorb threshold.
	var u := _unit(Vector2.UP)
	u.disciplined = false
	for bearing: float in [WIDE_TURN_DEG, WIDE_TURN_DEG * 2.0]:
		_march_on_foe(u, START + _bearing(bearing) * MARCH_RANGE)
	assert_gt(absf(u.grid_fold()), Unit.FACING_SNAP_ABSORB_THRESHOLD, "past the threshold")
	_chase_until_square(u, WIDE_TURN_DEG * 2.0)


func test_ranks_come_square_on_the_way_to_a_foe_far_off_the_front() -> void:
	# The men turn where they stand at once; their ranks must not lie askew for the whole march.
	# A block with a short rear rank is dealt no new places on the way either.
	for men: int in [MEN, MEN - 7]:
		for deg: float in FAR_OFF_DEGS:
			var u := _unit(Vector2.UP)
			u.disciplined = false
			u.soldiers = men
			u.seed_sim_soldiers()
			_chase_until_square(u, deg)


func test_ranks_come_square_on_the_way_to_a_foe_a_long_way_off() -> void:
	# A block far from every foe has no bodies on its slots when it sets off, and has them back as
	# it comes near him.
	for deg: float in FAR_OFF_DEGS:
		var u := _unit(Vector2.UP)
		u.disciplined = false
		TierTransition.demote(u)
		for t in range(TURN_TICKS / 6):
			_march_on_foe(u, START + _bearing(deg) * MARCH_RANGE)
			u._advance_grid_lag(_tick())
		var askew: float = Unit._off_square(u.grid_fold())
		assert_lt(askew, Unit._off_square(deg_to_rad(deg)) - 0.01,
				"%.0f degrees: coming square before it nears him" % deg)
		assert_gt(askew, 0.01, "%.0f degrees: still turning when it nears him" % deg)
		TierTransition.promote(u, 1, 1)
		_chase_until_square(u, deg)


func test_ranks_come_square_on_a_foe_who_keeps_doubling_back() -> void:
	var u := _unit(Vector2.UP)
	u.disciplined = false
	for leg in range(4):
		for t in range(TURN_TICKS / 3):
			var before: PackedVector2Array = u.soldier_world_slots(u.soldiers)
			var at: Vector2 = u.position
			_march_on_foe(u, at + _bearing(BEHIND_DEG * (leg + 1)) * MARCH_RANGE)
			u._advance_grid_lag(_tick())
			assert_lte(_worst_slot_turn(before, u.soldier_world_slots(u.soldiers), u.position - at),
					_slot_turn_bound(u), "leg %d, tick %d: no faster than the men can follow" % [leg, t])
	_chase_until_square(u, BEHIND_DEG * 4.0)


func test_ranks_a_foe_behind_caught_askew_wait_for_the_fight_to_end() -> void:
	var u := _unit(Vector2.UP)
	u.disciplined = false
	_march_on_foe(u, START + _bearing(BEHIND_DEG) * MARCH_RANGE)
	u._in_enemy_contact = true
	var before: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	for t in range(TURN_TICKS):
		u._advance_grid_lag(_tick())
	assert_almost_eq(_worst_slot_turn(before, u.soldier_world_slots(u.soldiers), Vector2.ZERO), 0.0,
			SLOT_EPS, "the ranks stand still under men who fight")
	u._in_enemy_contact = false
	_chase_until_square(u, BEHIND_DEG)


func test_a_turn_to_a_new_foe_over_an_older_fold_is_turned_out() -> void:
	# A foe behind them made the men turn where they stood, and they turned a little more in the
	# fight. A new foe then draws them a good part of the way back.
	for reface_deg: float in [-8.0, 8.0]:
		var u := _unit(Vector2.UP)
		u.disciplined = false
		u._face_dir(_bearing(BEHIND_DEG))
		u._in_enemy_contact = true
		u._face_dir(_bearing(BEHIND_DEG + reface_deg), true)
		u._in_enemy_contact = false
		u._contact_clear_time = Unit.RESQUARE_CONTACT_CLEAR_TIME
		var new_foe_deg: float = BEHIND_DEG + reface_deg - WIDE_TURN_DEG
		for t in range(1200):
			_march_on_foe(u, u.position + _bearing(new_foe_deg) * MARCH_RANGE)
			u._advance_grid_lag(_tick())
		var fold: float = absf(wrapf(u.grid_fold(), -PI, PI))
		assert_almost_eq(minf(fold, PI - fold), 0.0, ANGLE_EPS,
				"square to the new foe after a turn of %.0f degrees in the fight" % reface_deg)


func test_a_drill_under_a_march_lag_outlasts_a_brush_with_the_enemy() -> void:
	var u := _unit(Vector2.UP)
	u.disciplined = false
	u._formation_angle = PI * 0.5
	u._drill_turn_fold = PI * 0.5
	u._reface(_bearing(WIDE_TURN_DEG))
	u._in_enemy_contact = true
	u._advance_grid_lag(_tick())
	u._in_enemy_contact = false
	for t in range(1200):
		u._advance_grid_lag(_tick())
	assert_almost_eq(u.grid_fold(), PI * 0.5, ANGLE_EPS, "only the march's turn is given back")
	assert_almost_eq(u._drill_turn_fold, PI * 0.5, ANGLE_EPS, "and the drill is on record again")


## March `u` at a foe who bears `from_deg` off the top of the field and drifts a little further
## every tick, and check that its ranks come square, no faster than the men can follow.
func _chase_until_square(u: Unit, from_deg: float) -> void:
	for t in range(1200):
		var before: PackedVector2Array = u.soldier_world_slots(u.soldiers)
		var at: Vector2 = u.position
		_march_on_foe(u, at + _bearing(from_deg + t * CHASE_DRIFT_DEG) * MARCH_RANGE)
		u._advance_grid_lag(_tick())
		assert_lte(_worst_slot_turn(before, u.soldier_world_slots(u.soldiers), u.position - at),
				_slot_turn_bound(u), "tick %d: no faster than the men can follow" % t)
	# Past a quarter-turn the ranks come square by a half-turn, as an order's re-square does.
	var fold: float = absf(wrapf(u.grid_fold(), -PI, PI))
	var off: float = minf(fold, PI - fold)
	assert_almost_eq(off, 0.0, deg_to_rad(CHASE_TRAIL_DEG), "square to the heading")


func test_a_block_going_to_a_friend_it_supports_does_not_turn_its_ranks() -> void:
	# He can lead it round wide turns again and again: ranks squared after each would swing to and fro.
	for deg: float in FAR_OFF_DEGS:
		var u := _unit(Vector2.UP)
		u.disciplined = false
		var ward := _unit(Vector2.UP)
		ward.uid = 2
		ward.position = START + _bearing(deg) * MARCH_RANGE
		u.order_mode = Unit.ORDER_SUPPORT
		u.support_target = ward
		var before: PackedVector2Array = u.soldier_world_slots(u.soldiers)
		for t in range(TURN_TICKS):
			u._think(_tick())
			u._advance_grid_lag(_tick())
		assert_gt(u.position.distance_to(START), 1.0, "setup: it marches to him")
		assert_almost_eq(angle_difference(u.facing.angle(), _bearing(deg).angle()), 0.0, ANGLE_EPS,
				"%s degrees off: it heads for him" % deg)
		assert_lt(_worst_slot_turn(before, u.soldier_world_slots(u.soldiers), u.position - START), SLOT_EPS,
				"%s degrees off: the slots only carry along with the anchor" % deg)
		ward.free()
		u.free()


func test_ranks_left_askew_on_the_way_to_a_friend_come_square_on_a_foe_beside_him() -> void:
	# The foe stands nearly where the block is already heading, so no wide turn comes to square them.
	for deg: float in FAR_OFF_DEGS:
		var u := _unit(Vector2.UP)
		u.disciplined = false
		u._reface(_bearing(deg))   # the wide turn to the friend
		assert_almost_eq(absf(wrapf(u.grid_fold(), -PI, PI)), deg_to_rad(deg), ANGLE_EPS,
				"setup: the ranks are left askew")
		_chase_until_square(u, deg + FOE_BESIDE_FRIEND_DEG)


func test_a_drill_an_order_squared_does_not_turn_the_ranks_on_the_way_to_a_foe() -> void:
	# A quarter-turn drill, a few degrees more in a fight, and an order that squares it all.
	var u := _unit(Vector2.UP)
	u.disciplined = false
	u._formation_angle = -PI * 0.5
	u._drill_turn_fold = -PI * 0.5
	u._in_enemy_contact = true
	u._face_dir(_bearing(TURN_DEG), true)
	u._in_enemy_contact = false
	u._contact_clear_time = Unit.RESQUARE_CONTACT_CLEAR_TIME
	u.start_order_response()
	for t in range(TURN_TICKS * 2):
		u._advance_grid_lag(_tick())
	var fold: float = absf(wrapf(u.grid_fold(), -PI, PI))
	assert_almost_eq(minf(fold, PI - fold), 0.0, ANGLE_EPS, "setup: the order squared the ranks")
	assert_ne(u._absorbed_drill_turn, 0.0, "setup: the drill's old record is still there")
	assert_almost_eq(_worst_off_square_toward_foe(u, TURN_DEG + FOE_BESIDE_FRIEND_DEG),
			deg_to_rad(FOE_BESIDE_FRIEND_DEG), deg_to_rad(CHASE_TRAIL_DEG),
			"never further round than the turn to him")


## March `u` at a foe at `deg`, held a while on the way if he `touches` it, and give the furthest
## its ranks lie off square meanwhile (rad).
func _worst_off_square_toward_foe(u: Unit, deg: float, touches: bool = false) -> float:
	var worst: float = 0.0
	for t in range(TURN_TICKS * 3):
		u._in_enemy_contact = touches and t > 2 and t < TURN_TICKS / 2
		_march_on_foe(u, u.position + _bearing(deg) * MARCH_RANGE)
		u._advance_grid_lag(_tick())
		worst = maxf(worst, Unit._off_square(u.grid_fold()))
	return worst


func test_a_block_drilled_to_its_flank_comes_square_on_the_way_to_a_foe() -> void:
	# With and without a few degrees more, either way, in a fight since: the drill is no line to
	# meet a foe on.
	for fought_deg: float in [0.0, -TURN_DEG, TURN_DEG]:
		var u := _unit(Vector2.UP)
		u.disciplined = false
		u._formation_angle = -PI * 0.5
		u._drill_turn_fold = -PI * 0.5
		if fought_deg != 0.0:
			u._in_enemy_contact = true
			u._face_dir(_bearing(fought_deg), true)
			u._in_enemy_contact = false
		_chase_until_square(u, fought_deg + FOE_BESIDE_FRIEND_DEG)


func test_a_block_drilled_back_to_square_stays_square_on_the_way_to_a_foe() -> void:
	# Struck in the flank, the men turned to the foe where they stood; a quarter-turn drill then
	# brought them back to their old front, so the ranks lie square with the drill on record.
	for touches: bool in [false, true]:
		var u := _unit(Vector2.UP)
		u.disciplined = false
		u._formation_angle = 0.0
		u._drill_turn_fold = PI * 0.5
		assert_lte(_worst_off_square_toward_foe(u, FOE_BESIDE_FRIEND_DEG, touches),
				deg_to_rad(FOE_BESIDE_FRIEND_DEG) + ANGLE_EPS,
				"brush with him %s: never further round than the turn to him" % touches)
		assert_almost_eq(Unit._off_square(u.grid_fold()), 0.0, ANGLE_EPS,
				"brush with him %s: square at the end" % touches)


func test_a_drilled_back_block_caught_on_the_way_to_a_friend_squares_to_its_heading() -> void:
	# The march to a friend leaves the drill on record; the foe who stops it must not turn the ranks.
	# Nor must an older drill, long squared, whose turn is still noted from the count it ended.
	for older_drill: float in [0.0, -PI * 0.5, PI * 0.5]:
		for deg: float in [FOE_BESIDE_FRIEND_DEG, TURN_DEG, WIDE_TURN_DEG]:
			var u := _unit(Vector2.UP)
			u.disciplined = false
			u._formation_angle = 0.0
			u._drill_turn_fold = PI * 0.5
			u._absorbed_drill_turn = older_drill
			u._reface(_bearing(-deg))   # the turn to the friend, toward the drilled line
			u._in_enemy_contact = true
			u._advance_grid_lag(_tick())
			u._in_enemy_contact = false
			for t in range(TURN_TICKS * 3):
				u._advance_grid_lag(_tick())
			assert_almost_eq(Unit._off_square(u.grid_fold()), 0.0, ANGLE_EPS,
					"%.0f degrees, older drill %.2f: square to it" % [deg, older_drill])


func test_a_march_away_from_a_foe_still_snaps_its_grid_with_the_heading() -> void:
	# A kite or a caracole's peel; a grid trailing it changed where the body coupling drew the
	# anchor, so it keeps the snap, which moves the farthest slot by the chord 2 R sin(theta / 2).
	var u := _unit(Vector2.UP)
	u.disciplined = false
	var radius: float = u._formation_local_half_extents().length()
	var before: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var anchor_before: Vector2 = u.position
	u._move_to(START + _bearing(TURN_DEG) * MARCH_RANGE, _tick())
	assert_eq(u._grid_lag, 0.0, "a march away from a foe leaves no lag")
	assert_almost_eq(_worst_slot_turn(before, u.soldier_world_slots(u.soldiers), u.position - anchor_before),
			2.0 * radius * sin(deg_to_rad(TURN_DEG) * 0.5), 0.5,
			"the grid turned with the heading, as on main")


func test_a_lag_carried_into_contact_is_folded_where_the_grid_stands() -> void:
	# A hasty march that turns just before it meets the enemy arrives with its grid still
	# trailing; in contact the grid must not keep turning under men whose front is held.
	var u := _unit(Vector2.UP)
	u.set_current_order(Order.new_move(START + _bearing(TURN_DEG) * MARCH_RANGE))
	u.current_order.haste = true
	u._move_to(START + _bearing(TURN_DEG) * MARCH_RANGE, _tick(), true)
	var lag: float = u._grid_lag
	assert_ne(lag, 0.0, "setup: the march arrives with its grid trailing the heading")
	u._in_enemy_contact = true
	var fold_before: float = u._formation_angle
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	for t in range(TURN_TICKS):
		u._advance_grid_lag(_tick())
		var now: PackedVector2Array = u.soldier_world_slots(u.soldiers)
		assert_lte(_worst_slot_turn(slots, now, Vector2.ZERO), SLOT_EPS,
				"tick %d: the grid does not turn under the men in contact" % t)
		assert_eq(u._grid_lag_rate, 0.0, "tick %d: and feeds no turn forward" % t)
		slots = now
	assert_eq(u._grid_lag, 0.0, "the lag is folded")
	assert_almost_eq(u._formation_angle, fold_before + lag, ANGLE_EPS, "into _formation_angle")


func test_a_reface_in_contact_still_turns_the_grid_with_the_heading() -> void:
	# With its front men held against the enemy's, a grid left trailing the heading lets the
	# blocks grind into each other and holds a block that breaks in the press, so contact keeps
	# the old snap. A grid turned by the whole correction moves its farthest slot by the chord
	# 2 R sin(theta / 2).
	var u := _unit(Vector2.UP)
	u._in_enemy_contact = true
	var radius: float = u._formation_local_half_extents().length()
	var before: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	_reface_to(u, TURN_DEG)
	assert_eq(u._grid_lag, 0.0, "no lag is left in contact")
	assert_almost_eq(_worst_slot_turn(before, u.soldier_world_slots(u.soldiers), Vector2.ZERO),
			2.0 * radius * sin(deg_to_rad(TURN_DEG) * 0.5), 0.5,
			"the grid turned with the heading, as on main")


func test_the_grid_follows_the_heading_at_a_bounded_rate_until_square() -> void:
	var u := _unit(Vector2.UP)
	_reface_to(u, WIDE_TURN_DEG)
	var radius: float = u._formation_local_half_extents().length()
	assert_gt(radius, 0.0, "setup: the block has an extent")
	# The bounded profile (bounded_turn_step): the rate builds at a = body accel / radius up to
	# w = jog_speed / radius, and sheds again to stop on the heading. A turn of theta takes
	# theta / w + w / a when it reaches w, and 2 sqrt(theta / a) when it does not; two ticks
	# cover the stepping.
	var theta: float = deg_to_rad(WIDE_TURN_DEG)
	var w: float = u.jog_speed / radius
	var a: float = maxf(u.accel, SoldierBodies.BODY_ACCEL_FLOOR) / radius
	assert_gte(theta, w * w / a, "setup: the turn is wide enough to reach the rate cap")
	var settle: float = theta / w + w / a
	var ticks: int = ceili(settle / _tick()) + 2
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var rate: float = 0.0
	for t in range(ticks):
		u._advance_grid_lag(_tick())
		var now: PackedVector2Array = u.soldier_world_slots(u.soldiers)
		assert_lte(_worst_slot_turn(slots, now, Vector2.ZERO), _slot_turn_bound(u),
				"tick %d: no slot moves sideways faster than jog_speed" % t)
		# The closing tick takes whatever is left, so only the ticks before it are paced.
		if u._grid_lag != 0.0:
			assert_lte(absf(u._grid_lag_rate - rate), a * _tick() + ANGLE_EPS,
					"tick %d: the turn rate changes no faster than the bodies can follow" % t)
		rate = u._grid_lag_rate
		slots = now
	assert_almost_eq(u._grid_lag, 0.0, ANGLE_EPS, "the grid is square to the heading within %d ticks" % ticks)
	assert_almost_eq(u._grid_lag_rate, 0.0, ANGLE_EPS, "and has stopped turning")
	u._advance_grid_lag(_tick())
	assert_eq(u._grid_lag_rate, 0.0, "a square grid feeds no turn forward to the bodies")


func test_the_lag_waits_while_the_heading_itself_turns() -> void:
	# A pivot or an in-place turn already moves the grid at its own bounded rate this tick; the
	# lag turning on top of it would sweep the corner slot faster than jog_speed.
	var u := _unit(Vector2.UP)
	_reface_to(u, TURN_DEG)
	var lag: float = u._grid_lag
	assert_ne(lag, 0.0, "setup: the grid trails the heading")
	u._is_facing_turning = true
	var before: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	u._advance_grid_lag(_tick())
	assert_eq(u._grid_lag, lag, "the lag waits on a turning tick")
	assert_eq(u._grid_lag_rate, 0.0, "and feeds nothing forward")
	assert_lte(_worst_slot_turn(before, u.soldier_world_slots(u.soldiers), Vector2.ZERO), SLOT_EPS,
			"so the lag moves no slot that tick")


func test_terrain_clearance_reads_the_heading_not_the_trailing_grid() -> void:
	# The clearance a march plans around is that of the block square to its heading, which the
	# lag closes on; read off the trailing grid it would steer the march, re-face it, and feed
	# the lag back.
	var u := _unit(Vector2.UP)
	_reface_to(u, TURN_DEG)
	assert_ne(u._grid_lag, 0.0, "setup: the grid trails the heading")
	var square := _unit(_bearing(TURN_DEG))
	var travel: Vector2 = _bearing(TURN_DEG + 20.0)
	assert_almost_eq(u.terrain_clearance(travel), square.terrain_clearance(travel), SLOT_EPS,
			"the same clearance as a block already square to that heading")


func test_a_lag_past_the_threshold_folds_where_the_grid_stands() -> void:
	# A heading swinging faster than the grid follows: three 30-degree corrections in a row
	# leave a 90-degree lag, past the threshold, so it is folded and the men turn in place.
	var u := _unit(Vector2.UP)
	var before: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	for k in range(1, 4):
		_reface_to(u, 30.0 * k)
	assert_almost_eq(angle_difference(u.facing.angle(), _bearing(90.0).angle()), 0.0, ANGLE_EPS,
			"the heading follows every correction")
	var after: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	assert_lte(_worst_slot_turn(before, after, Vector2.ZERO), _slot_turn_bound(u),
			"the grid stays where it stood")
	assert_eq(u._grid_lag, 0.0, "the lag past the threshold is folded")
	assert_almost_eq(u._formation_angle, deg_to_rad(-90.0), ANGLE_EPS,
			"into _formation_angle, as one snap that large would be")


func test_a_rout_folds_the_lag_where_the_grid_stands() -> void:
	var u := _unit(Vector2.UP)
	_reface_to(u, TURN_DEG)
	var before: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	u._rout()
	var after: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	assert_eq(u._grid_lag, 0.0, "a router carries no lag: its own heading turn is bounded")
	assert_almost_eq(u._formation_angle, deg_to_rad(-TURN_DEG), ANGLE_EPS, "the lag is folded")
	assert_lte(_worst_slot_turn(before, after, Vector2.ZERO), _slot_turn_bound(u),
			"and the grid stays where it stood")


## The largest mean body-to-slot gap (wu) over the grid's turn after a TURN_DEG re-face, with
## the turn fed forward to the bodies or, when `fed` is false, hidden from SoldierBodies.step
## so the men chase their slots on the arrival term alone.
func _worst_mean_gap(fed: bool) -> float:
	var u := _unit(Vector2.UP)
	_reface_to(u, TURN_DEG)
	var worst: float = 0.0
	for _t in range(TURN_TICKS):
		u._advance_grid_lag(_tick())
		var rate: float = u._grid_lag_rate
		if not fed:
			u._grid_lag_rate = 0.0
		SoldierBodies.step(u, _tick())
		u._grid_lag_rate = rate
		var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
		var total: float = 0.0
		for i in range(slots.size()):
			total += u._sim_soldier_pos[i].distance_to(slots[i])
		worst = maxf(worst, total / float(slots.size()))
	return worst


func test_the_bodies_turn_with_the_grid() -> void:
	# The grid's turn is fed forward to the bodies (SoldierBodies.step), as a router's is, so the
	# men move with their slots. Without it a man can only chase his slot on the arrival term,
	# whose speed sqrt(2 a d) matches the slot's sideways speed v only once he is v^2 / (2 a)
	# behind it, so the block trails its own grid through the whole turn.
	var fed: float = _worst_mean_gap(true)
	var chased: float = _worst_mean_gap(false)
	assert_gt(chased, 0.0, "setup: the grid turned")
	assert_lt(fed, chased * FED_GAP_SHARE,
			"fed forward, the men stay well inside the gap the arrival term alone leaves")


## How far a block's farthest place moves on the tick it turns to a foe TURN_DEG off its front, who is near
## enough to strike it (`touching`) or not yet.
func _worst_on_facing_a_foe(keeping: bool, touching: bool) -> float:
	var u: Unit = _unit(Vector2.UP)
	u.disciplined = true
	u.relational_keeping = keeping
	u._kept_on_men = keeping
	u._in_enemy_contact = touching
	assert_eq(u.can_keep_relationally(), keeping, "the block keeps on its men where it is asked to")
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	assert_true(u._face_for_action(u.position + _bearing(TURN_DEG) * 200.0, _tick()), "it faces him")
	assert_almost_eq(u.facing.angle_to(_bearing(TURN_DEG)), 0.0, ANGLE_EPS, "at once")
	return _worst_slot_turn(slots, u.soldier_world_slots(u.soldiers), Vector2.ZERO)


func test_men_who_kept_on_each_other_face_a_foe_where_they_stand() -> void:
	assert_lt(_worst_on_facing_a_foe(true, true), SLOT_EPS, "at grips their ground stays")
	assert_lt(_worst_on_facing_a_foe(true, false), SLOT_EPS, "before that it does not swing round on that tick")


func test_men_on_a_grid_turn_where_they_stand_once_at_grips() -> void:
	assert_lt(_worst_on_facing_a_foe(false, true), SLOT_EPS, "at grips each man turns to the foe on his own ground")
	assert_gt(_worst_on_facing_a_foe(false, false), 10.0, "before that a block on its grid swings round")
