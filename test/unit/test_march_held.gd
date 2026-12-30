extends GutTest
## A march is over once the block has come as far as its men can (MarchHeld): one man at least on
## his place at the mark, and every man stopped, some of them short of their places by the bodies in
## their way.

const BattleScript = preload("res://scripts/Battle.gd")
const FAR := Vector2(0, 300)

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## A drill with two 120-man blocks facing south, 400 wu apart along the line, by uid, whose men keep on
## each other or, unless they `keep`, on their slots.
func _two_blocks(keep: bool = true) -> Array[Unit]:
	Replay.forced_seed = 2103
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.scenario = [
		{"team": 0, "type": "Infantry", "x": 400, "y": 600, "count": 120, "facing": [0, 1],
			"relational_keeping": keep},
		{"team": 0, "type": "Infantry", "x": 800, "y": 600, "count": 120, "facing": [0, 1],
			"relational_keeping": keep}]
	add_child(_battle)
	for _i in range(8):
		await get_tree().physics_frame
	var out: Array[Unit] = []
	for child in _battle._units.get_children():
		if child is Unit:
			out.append(child)
	out.sort_custom(func(a: Unit, b: Unit) -> bool: return a.uid < b.uid)
	return out


## Order `u` to `dest` and run until its order ends; the ticks it took, `ticks` when it did not.
func _march(u: Unit, dest: Vector2, ticks: int) -> int:
	_battle.enqueue_order([u.uid], dest, -1)
	for t in range(ticks):
		await get_tree().physics_frame
		if u.current_order == null and not u.has_move_target:
			return t
	return ticks


func _furthest_off(u: Unit) -> float:
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var out: float = 0.0
	for i in range(u.soldiers):
		out = maxf(out, u._sim_soldier_pos[i].distance_to(slots[i]))
	return out


func test_a_block_some_of_whose_places_a_neighbour_holds_ends_its_march_and_leans_on_nobody() -> void:
	for keep in [false, true]:
		await _held_by_a_neighbour(keep)
		await after_each()


func _held_by_a_neighbour(keep: bool) -> void:
	const TICKS := 1200
	const OVER := 8.0
	var units: Array[Unit] = await _two_blocks(keep)
	var u: Unit = units[0]
	var neighbour: Unit = units[1]
	var stood: Vector2 = neighbour.position
	# Shoulder to shoulder with its neighbour, less OVER: its end file cannot come up on its places.
	var apart: float = u._formation_local_half_extents().x \
			+ neighbour._formation_local_half_extents().x + 2.0 * u.soldier_body_radius()
	var dest: Vector2 = neighbour.position - Vector2(apart - OVER, 0)
	u.position = dest - Vector2(30, 50)
	u.seed_sim_soldiers()
	await get_tree().physics_frame
	var took: int = await _march(u, dest, TICKS)
	var off: float = _furthest_off(u)
	assert_lt(took, TICKS, "its order ended")
	assert_gt(off, 0.5 * OVER, "with men held short of their places")
	for _t in range(600):
		await get_tree().physics_frame
	var pressed: int = 0
	for f in u._sim_compression:
		pressed += 1 if f > 0.0 else 0
	gut.p("held: took %d, furthest off %.1f, then %.1f and %d pressed, at %s of %s, neighbour moved %.1f"
			% [took, off, _furthest_off(u), pressed, u.position, dest, neighbour.position.distance_to(stood)])
	if keep:   # the rest stand by their guide, on the far side, and only the end file closes in
		assert_lt(_furthest_off(u), OVER, "no man stands further off than the room is short")
	else:
		assert_lt(_furthest_off(u), u.soldier_body_radius(), "they then stand on their places again")
	assert_eq(pressed, 0, "and press on nobody")
	assert_lt(neighbour.position.distance_to(stood), neighbour.soldier_body_radius(),
			"the neighbour kept its ground")


func test_a_block_with_its_way_clear_still_marches_all_the_way() -> void:
	const TICKS := 2400
	var units: Array[Unit] = await _two_blocks()
	var u: Unit = units[0]
	var dest: Vector2 = u.position + FAR
	assert_lt(await _march(u, dest, TICKS), TICKS, "its order ended")
	assert_lt(u.position.distance_to(dest), 1.5, "at its mark, not short of it")


## A block standing on its places at its own position, as if it had been marching, its pitch
## `spacing` times the authored one (Unit.spacing_scale).
func _standing(spacing: float = Unit.NORMAL_SPACING_SCALE) -> Unit:
	var u := Unit.new()
	u.max_soldiers = 20
	u.spacing_scale = spacing
	add_child_autofree(u)
	u.seed_sim_soldiers()
	u._sim_compression.resize(u.soldiers)
	u._sim_compression.fill(0.0)
	u._pos_at_step = u._sim_soldier_pos.duplicate()
	u._stepped_off = true
	return u


func test_the_march_is_over_when_some_have_arrived_and_the_rest_have_stopped() -> void:
	var u: Unit = _standing()
	assert_false(MarchHeld.arrived(u, u.position), "nobody held back: the block's centre ends it")
	assert_false(MarchHeld.arrived(u, u.position + FAR), "halted short, nobody on his place")
	u._sim_soldier_pos[0] += Vector2(0, 30)
	u._pos_at_step[0] = u._sim_soldier_pos[0]
	assert_true(MarchHeld.arrived(u, u.position), "one man at rest short of his")
	u._pos_at_step[0] = u._sim_soldier_pos[0] + Vector2(0, 0.5)
	assert_false(MarchHeld.arrived(u, u.position), "one man still walking to his")
	u._pos_at_step[0] = u._sim_soldier_pos[0] + Vector2(0.5, 0)
	assert_false(MarchHeld.arrived(u, u.position), "one man walking round, nobody pressing him")
	u._sim_compression[0] = 1.0
	assert_true(MarchHeld.arrived(u, u.position), "jostled where he is held, no nearer his place")


## A man held short of his place, shoved about but no nearer it and with no body pressing on him,
## is held all the same when a comrade's body is against his: men standing touching press on nobody.
func test_a_man_held_against_a_comrade_ends_the_march() -> void:
	var u: Unit = _standing()
	u._sim_soldier_pos[0] += Vector2(0, 30)
	u._pos_at_step[0] = u._sim_soldier_pos[0] + Vector2(0.5, 0)
	assert_false(MarchHeld.arrived(u, u.position), "setup: shoved about, nothing holding him")
	var felt: Array = []
	for i in range(u.soldiers):
		felt.append(PackedInt32Array())
	felt[0] = PackedInt32Array([1])
	u._sim_felt = felt
	assert_true(MarchHeld.arrived(u, u.position), "held against a comrade, no nearer his place")


## A man on the edge of his ground with his place out past it, no body pressing on him and no
## comrade felt, is not held: the edge bounds only where contact carries him, never his own step
## (PushBackHold._fence), so he walks on to his place and the march goes on.
func test_a_man_on_the_edge_of_his_ground_with_his_place_out_past_it_is_not_held() -> void:
	var u: Unit = _standing()
	u._sim_soldier_pos[0] += Vector2(0, 30)
	u._pos_at_step[0] = u._sim_soldier_pos[0] + Vector2(0.5, 0)
	var p: Vector2 = u._sim_soldier_pos[0]
	# Its north edge under him, his place out past it.
	u.field_bounds = Rect2(p.x - 1000.0, p.y, 2000.0, 1000.0)
	assert_eq(p.y, u.field_bounds.position.y, "setup: he stands on that edge")
	assert_true(u._sim_felt.is_empty() and u._sim_compression[0] == 0.0,
			"setup: no comrade felt, no body pressing on him")
	assert_false(MarchHeld.pressed(u, 0, u.soldier_world_slots(u.soldiers)[0]), "his own step is not held")
	assert_false(MarchHeld.arrived(u, u.position), "and the march goes on")


## Whom each man of `u` touches where he stands, as the body contact pass notes it once the bodies
## settle (PushBackTouch.touching, PushBackFelt._touching): Unit._sim_felt.
func _felt_as_touching(u: Unit) -> Array:
	var touch: float = PushBackUnits.same_unit_touch(u)
	var at: PackedVector2Array = u._sim_soldier_pos
	var out: Array = []
	for i in range(at.size()):
		var mine := PackedInt32Array()
		for j in range(at.size()):
			var d: float = at[i].distance_to(at[j])
			var roundoff: float = PushBackRoundoff.at(at[i]) + PushBackRoundoff.at(at[j])
			if j != i and d > SoldierPushBack.COINCIDENT and d <= touch + roundoff:
				mine.append(j)
		out.append(mine)
	return out


## In a close order every man on his place touches his neighbours, and touching is not being held
## short of one's place: a man walking round a comrade who touches him on his far side from his place
## is not held, and the march goes on; one whose way to his place that comrade bars is held.
func test_a_close_order_man_walking_round_a_comrade_touching_him_is_not_held() -> void:
	var u: Unit = _standing(Unit.TIGHT_SPACING_SCALE)
	var touch: float = PushBackUnits.same_unit_touch(u)
	var n: int = u.soldiers
	u._sim_felt = _felt_as_touching(u)
	var touching: int = 0
	for mine in u._sim_felt:
		touching += 0 if (mine as PackedInt32Array).is_empty() else 1
	assert_eq(touching, n, "setup: in a close order every man on his place touches a neighbour")
	var place: Vector2 = u._sim_soldier_pos[0]
	var out: Vector2 = (place - u.position).normalized()   # away from the block
	u._sim_soldier_pos[0] = place + out * 30.0
	u._pos_at_step[0] = u._sim_soldier_pos[0] + out.orthogonal() * 0.5   # he stepped across his way
	var other: int = n - 1   # a comrade at rest beyond him, touching him on his far side
	var against: float = touch - 0.01   # touching, the float positions' roundoff aside
	u._sim_soldier_pos[other] = u._sim_soldier_pos[0] + out * against
	u._pos_at_step[other] = u._sim_soldier_pos[other]
	u._sim_felt = _felt_as_touching(u)
	assert_eq(u._sim_felt[0], PackedInt32Array([other]), "setup: he touches that comrade and only him")
	assert_false(MarchHeld.arrived(u, u.position), "walking round, his way to his place clear")
	u._sim_soldier_pos[other] = u._sim_soldier_pos[0] - out * against   # between him and his place
	u._pos_at_step[other] = u._sim_soldier_pos[other]
	u._sim_felt = _felt_as_touching(u)
	assert_eq(u._sim_felt[0], PackedInt32Array([other]), "setup: he touches that comrade and only him")
	assert_true(MarchHeld.arrived(u, u.position), "that comrade in his way holds him short of his place")


## A comrade touching a man exactly abreast of him, his place straight ahead, is not in his way, far
## from the origin as near it: there the float positions round a comrade's offset off square by more
## than a thousandth, which would tip the reading either way (MarchHeld.in_his_way). One straight
## ahead is in his way all the same, and both hold with his place nearer him than the comrade, where
## the roundoff of the way to it counts too. Read at sixty headings round the compass.
func test_a_comrade_abreast_far_from_the_origin_is_not_in_his_way() -> void:
	var u := Unit.new()
	u.max_soldiers = 2
	add_child_autofree(u)
	u.seed_sim_soldiers()
	u._sim_felt = [PackedInt32Array([1]), PackedInt32Array([0])]
	var touch: float = PushBackUnits.same_unit_touch(u)
	var here := Vector2(10000.3, 10000.7)
	var abreast: int = 0
	var ahead: int = 0
	for k in range(60):
		var way := Vector2.from_angle(0.1 * k)
		u._sim_soldier_pos = PackedVector2Array([here, here + way.orthogonal() * touch])
		abreast += 1 if MarchHeld.in_his_way(u, 0, here + way * 30.0) else 0
		u._sim_soldier_pos = PackedVector2Array([here, here + way * touch])
		ahead += 1 if MarchHeld.in_his_way(u, 0, here + way * 30.0) else 0
	assert_eq(abreast, 0, "no comrade abreast of him holds him (%d of 60 did)" % abreast)
	assert_eq(ahead, 60, "every comrade straight ahead of him holds him")
	# His place a hundredth of the comrade's offset off: then the roundoff in where his place stands
	# turns the short way off square by more than the offset's own roundoff along it.
	var short: float = touch / 100.0
	abreast = 0
	ahead = 0
	for k in range(60):
		var way := Vector2.from_angle(0.1 * k)
		u._sim_soldier_pos = PackedVector2Array([here, here + way.orthogonal() * touch])
		abreast += 1 if MarchHeld.in_his_way(u, 0, here + way * short) else 0
		u._sim_soldier_pos = PackedVector2Array([here, here + way * touch])
		ahead += 1 if MarchHeld.in_his_way(u, 0, here + way * short) else 0
	assert_eq(abreast, 0, "his place close by, none abreast holds him (%d of 60 did)" % abreast)
	assert_eq(ahead, 60, "his place close by, every comrade straight ahead holds him")


func test_a_block_yet_to_step_off_has_not_arrived() -> void:
	var u: Unit = _standing()
	u._stepped_off = false
	assert_false(MarchHeld.arrived(u, u.position), "at rest because its march has not begun")
	u._pos_at_step[0] += Vector2(0, 0.5)
	MarchHeld.arrived(u, u.position)
	assert_true(u._stepped_off, "a man has moved off")


## A block held short on a live order, and sent on before that one ended: the man held furthest
## forward already stands on his place at the new mark, and nobody has moved off for it.
func test_an_order_that_replaces_a_live_one_waits_for_the_men_to_step_off() -> void:
	const ON := Vector2(0, 30)
	var units: Array[Unit] = await _two_blocks()
	for queued in [false, true]:
		var u: Unit = units[1 if queued else 0]
		u.reform_before_move = false   # the new march follows the old with no hold between
		var mark: Vector2 = u.position + ON
		u.set_current_order(Order.new_move(u.position))
		if queued:
			u.append_order(Order.new_move(mark))
		u.move_target = u.position
		u.has_move_target = true
		u._sim_soldier_pos[0] += ON
		u._pos_at_step = u._sim_soldier_pos.duplicate()
		u._sim_compression.resize(u.soldiers)
		u._sim_compression.fill(0.0)
		u._stepped_off = true
		assert_true(MarchHeld.arrived(u, mark), "precondition: the old order's word would end the new")
		if queued:
			u.has_move_target = false   # as a march that ends, its next leg starting the same tick
			u.retire_current_order()
		else:
			_battle._apply_order_cmd({"units": [u.uid], "x": mark.x, "y": mark.y, "target": -1})
		assert_true(u.has_move_target, "the new march is on")
		assert_false(MarchHeld.arrived(u, mark), "and not over before anyone has moved (%s)"
				% ["a queued leg" if queued else "a fresh order"])


## `u` halted on a live march, at rest, its first man standing `on` ahead of his place.
func _halt_with_one_man_on(u: Unit, on: Vector2) -> void:
	u.move_target = u.position
	u.has_move_target = true
	u._sim_soldier_pos[0] += on
	u._pos_at_step = u._sim_soldier_pos.duplicate()
	u._sim_compression.resize(u.soldiers)
	u._sim_compression.fill(0.0)
	u._stepped_off = true


func test_a_nudge_waits_for_the_men_to_step_off() -> void:
	var units: Array[Unit] = await _two_blocks()
	var u: Unit = units[0]
	var on: Vector2 = BattleScript.nudge_offset(u.facing, BattleScript.NudgeDir.FORWARD)
	u.set_current_order(Order.new_move(u.position))
	_halt_with_one_man_on(u, on)
	assert_true(MarchHeld.arrived(u, u.position + on), "precondition: the old word would end it")
	_battle._apply_order_cmd({"units": [u.uid], "x": 0.0, "y": 0.0,
			"target": BattleScript.ORDER_NUDGE, "frontage": BattleScript.NudgeDir.FORWARD})
	assert_true(u.has_move_target, "the step is on")
	assert_false(MarchHeld.arrived(u, u.move_target), "and not over before anyone has moved")


## A reserve halted behind its host when the host moves on, one of its men standing where his new
## place will be: it comes up to the new rendezvous before its men file in.
func test_a_reserve_whose_host_moves_on_steps_off_before_it_files_in() -> void:
	const ON := Vector2(30, 0)
	var units: Array[Unit] = await _two_blocks()
	var host: Unit = units[0]
	var u: Unit = units[1]
	var order := Order.new_reinforce(host.uid, BattleScript.ReinforceAxis.FILES)
	u.set_current_order(order)
	order.friendly_target = host
	u.position = ReinforceApproach.rendezvous_point(host, u)
	u.seed_sim_soldiers()
	UnitReinforce._aim(u, host)
	_halt_with_one_man_on(u, ON)
	host.position += ON
	for i in range(host.soldiers):
		host._sim_soldier_pos[i] += ON
	assert_true(MarchHeld.arrived(u, u.position + ON), "precondition: the old word would end it")
	u._stepped_off = true
	UnitReinforce.update(u)
	assert_eq(host.soldiers, 120, "nobody files in before anyone has moved")
	assert_true(u.has_move_target, "and the reserve marches after its host")


func test_what_the_men_did_last_tick_is_kept_in_the_snapshot() -> void:
	var u: Unit = _standing()
	var saved: Dictionary = u.to_snapshot_dict()
	var was: PackedVector2Array = u._pos_at_step.duplicate()
	u._stepped_off = false
	u._pos_at_step = PackedVector2Array()
	u.apply_snapshot_dict(saved)
	assert_true(u._stepped_off, "that they had stepped off")
	assert_eq(u._pos_at_step, was, "and where each stood")
