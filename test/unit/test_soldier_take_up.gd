extends GutTest
## SoldierTakeUp: a rider rides a routed man down only under an order to (an attack on the routed
## unit, or a standing order to pursue), or under the ON_SIGHT variant; each rider looks for
## himself, and one who sees no runner keeps to his order on his place.

const AT := Vector2(500, 500)
const TICK := 1.0 / 60.0


func _unit(team: int, count: int, at: Vector2, uid: int) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = count
	u.team = team
	add_child_autofree(u)
	u.uid = uid
	u.position = at
	u.seed_sim_soldiers()
	return u


## A one-man router 100 wu north of a two-rider troop on the move; rider 1 stands beyond his sight
## of the runner.
func _scene() -> Array:
	var r := _unit(0, 1, AT, 1)
	r._sim_soldier_pos[0] = AT
	r._rout()
	var p := _unit(1, 2, AT + Vector2(0, 100), 2)
	p.is_cavalry = true
	p.state = Unit.State.MOVING
	p._sim_soldier_pos[0] = AT + Vector2(0, 100)
	p._sim_soldier_pos[1] = AT + Vector2(p.sight_range + 300.0, 100)
	return [r, p]


## Every rider of `p` looks round once, with the men of `units` held where they stand.
func _look_once(p: Unit, units: Array) -> void:
	var held: Array = units.map(func(u: Unit) -> Array: return [u._sim_soldier_pos.duplicate(),
			u.state])
	for k in range(p.rout_reaction_ticks()):
		await get_tree().physics_frame
		for m in range(units.size()):
			(units[m] as Unit)._sim_soldier_pos = held[m][0]
			(units[m] as Unit).state = held[m][1]
		SoldierFlight.tick = k
		SoldierFlight.prepare(Engine.get_physics_frames(), units, [], null)
		SoldierTakeUp.look_round(p, 2)


func _attack(p: Unit, r: Unit) -> void:
	var o := Order.new()
	o.type = Order.Type.ATTACK
	o.target_uid = r.uid
	p.current_order = o
	p.target_enemy = r


func test_a_troop_with_no_order_after_the_rout_rides_none_down() -> void:
	var s: Array = _scene()
	var p: Unit = s[1]
	await _look_once(p, s)
	assert_false(SoldierPursuitStep.is_pursuing(p), "on the move with no order to pursue, none rides")
	p.target_enemy = s[0]   # a target taken up from contact is no order
	p.state = Unit.State.FIGHTING
	await _look_once(p, s)
	assert_false(SoldierPursuitStep.is_pursuing(p), "nor fighting it with no order")


func test_an_attack_on_the_routed_unit_sends_each_rider_who_sees_a_runner() -> void:
	var s: Array = _scene()
	var p: Unit = s[1]
	_attack(p, s[0])
	await _look_once(p, s)
	assert_true(SoldierPursuitStep.chasing(p, 0), "the rider who sees the runner rides at him")
	assert_false(SoldierPursuitStep.chasing(p, 1), "the one who sees none keeps his place")
	p._sim_body_vel[1] = Vector2(50, 0)   # rider 1 is on the move with his troop
	var at: Vector2 = p._sim_soldier_pos[1]
	SoldierPursuitStep.step(p, 2, {}, TICK)
	assert_eq(p._sim_soldier_pos[1], at, "the pursuit moves only the rider who rides")


func test_an_attack_on_another_unit_rides_no_runner_down() -> void:
	var s: Array = _scene()
	var p: Unit = s[1]
	var formed := _unit(0, 1, AT + Vector2(0, -900), 3)
	_attack(p, formed)
	await _look_once(p, [s[0], p, formed])
	assert_false(SoldierPursuitStep.is_pursuing(p), "an attack elsewhere is not an order to pursue")


func test_a_standing_order_to_pursue_or_on_sight_rides_runners_down() -> void:
	var s: Array = _scene()
	var p: Unit = s[1]
	p.order_mode = Unit.ORDER_CHASE
	await _look_once(p, s)
	assert_true(SoldierPursuitStep.chasing(p, 0), "the chase stance sends him")
	p._sim_chase_dir = PackedVector2Array()
	p.order_mode = 0
	p.horse_pursuit = SoldierTakeUp.Mode.ON_SIGHT
	await _look_once(p, s)
	assert_true(SoldierPursuitStep.chasing(p, 0), "ON_SIGHT sends him unordered")
	p._sim_chase_dir = PackedVector2Array()
	p.order_mode = Unit.ORDER_HOLD
	await _look_once(p, s)
	assert_false(SoldierPursuitStep.is_pursuing(p), "but not off HOLD")


## Under a standing order to pursue (no attack on the routed unit), a rider who loses sight of
## every runner has nobody to follow on to him: the chase ends and nothing is remembered.
func test_the_chase_ends_when_no_rider_sees_a_runner() -> void:
	var s: Array = _scene()
	var p: Unit = s[1]
	p.order_mode = Unit.ORDER_CHASE
	await _look_once(p, s)
	assert_true(SoldierPursuitStep.is_pursuing(p), "setup: a rider rides")
	(s[0] as Unit)._sim_soldier_pos[0] = AT + Vector2(0, -p.sight_range - 400.0)
	await _look_once(p, s)
	assert_true(p._sim_chase_dir.is_empty(), "the runner gone from sight, nothing is remembered")


## Under an attack on the routed unit, the squadron-commander who loses sight of his man rides on
## the way he last saw him while the spot he saw him at lies ahead (SoldierTakeUp._in_doubt), and
## the chase ends once he has reached it with nobody in sight.
func test_under_an_attack_the_ilarch_rides_on_to_where_he_last_saw_the_runner() -> void:
	var s: Array = _scene()
	var p: Unit = s[1]
	_attack(p, s[0])
	await _look_once(p, s)
	assert_eq(SoldierTakeUp._ilarch(p, 2), 0, "setup: rider 0, of the front rank's middle, leads")
	assert_eq(p._sim_chase_dir[0], Vector2.UP, "setup: he rides north at the runner")
	(s[0] as Unit)._sim_soldier_pos[0] = AT + Vector2(0, -p.sight_range - 400.0)
	await _look_once(p, s)
	assert_eq(p._sim_chase_dir, PackedVector2Array([Vector2.UP, Vector2.ZERO]),
			"the runner gone from sight, the ilarch rides on toward where he last saw him")
	assert_eq(p._sim_chase_seen[0], AT, "the spot he last saw his man at")
	p._sim_soldier_pos[0] = AT + Vector2(0, -1)   # past that spot
	await _look_once(p, s)
	assert_true(p._sim_chase_dir.is_empty(), "past it, with nobody in sight, the chase is over")


func test_a_troop_whose_riders_ride_stands_where_they_are() -> void:
	var s: Array = _scene()
	var p: Unit = s[1]
	var slots: PackedVector2Array = p.soldier_world_slots(p.soldiers)
	p._sim_soldier_pos[0] = slots[0] + Vector2(0, -300)   # rider 0 rides off after a runner
	p._sim_soldier_pos[1] = slots[1]
	p._sim_chase_dir = PackedVector2Array([Vector2.UP, Vector2.UP])
	var at: Vector2 = p.position
	SoldierBodies.couple(p, TICK)
	assert_almost_eq(p.position, at + Vector2(0, -Unit.MAX_FOLLOW_SPEED * TICK),
			Vector2(0.001, 0.001), "the troop follows its riders at the couple's own capped rate")
	for _k in range(240):
		SoldierBodies.couple(p, TICK)
	assert_almost_eq(p.position, at + Vector2(0, -150), Vector2(0.01, 0.01),
			"until it stands where they are: their mean drift off the grid")


func _end_chase_by_step(p: Unit, s: Array, state: int, on_place: bool = false) -> void:
	_attack(p, s[0])
	await _look_once(p, s)
	assert_true(SoldierPursuitStep.is_pursuing(p), "setup: a rider rides")
	p._sim_chase_dir[1] = Vector2.ZERO
	(s[0] as Unit)._sim_soldier_pos[0] = AT + Vector2(0, -p.sight_range - 400.0)
	var slots: PackedVector2Array = p.soldier_world_slots(p.soldiers)
	if not on_place:   # the chase has left every rider far off his place
		p._sim_soldier_pos[0] = slots[0] + Vector2(0, -400)
		p._sim_soldier_pos[1] = slots[1] + Vector2(0, -400)
	else:   # rider 1 kept his place; rider 0, the ilarch, rode past where he last saw his man
		p._sim_soldier_pos[0] = AT + Vector2(0, -1)
		p._sim_soldier_pos[1] = slots[1]
	await get_tree().physics_frame
	SoldierFlight.tick = 0   # rider 0 looks round on this tick
	SoldierFlight.prepare(Engine.get_physics_frames(), s, [], null)
	p.state = state
	p.step_sim_soldiers(TICK)


func test_only_a_rider_riding_a_runner_strikes_on_the_move() -> void:
	var s: Array = _scene()
	var r: Unit = s[0]
	var p: Unit = s[1]
	r._sim_soldier_pos[0] = p._sim_soldier_pos[1] + Vector2(0, 10)   # a runner by rider 1
	p._sim_soldier_facing[1] = Vector2.UP
	p._sim_chase_dir = PackedVector2Array([Vector2.UP, Vector2.ZERO])   # rider 0 rides elsewhere
	var hp: float = r._sim_soldier_hp[0]
	for _k in range(80):
		SoldierPursuitStrike.strike(p)
	assert_true(r._sim_soldier_hp.size() == 1 and r._sim_soldier_hp[0] == hp,
			"rider 1, on his place, does not strike on the move")


func test_an_order_that_is_no_attack_on_the_runners_sends_no_rider() -> void:
	var s: Array = _scene()
	var p: Unit = s[1]
	var o := Order.new()
	o.type = Order.Type.MOVE   # a march, though it names the routed unit
	o.target_uid = (s[0] as Unit).uid
	p.current_order = o
	p.target_enemy = s[0]
	await _look_once(p, s)
	assert_false(SoldierPursuitStep.is_pursuing(p), "a march is no order to pursue")
	var formed := _unit(0, 1, AT + Vector2(0, -900), 3)
	_attack(p, formed)
	p.target_enemy = s[0]   # its target taken up from contact is the routed unit
	await _look_once(p, [s[0], p, formed])
	assert_false(SoldierPursuitStep.is_pursuing(p), "an attack ordered on another unit sends none")


## Two routed units in sight, the other's man the nearer: the rider keeps to the unit he was sent
## after. Under a standing order to pursue he takes the nearest, whoever he is.
func test_a_rider_sent_after_one_routed_unit_rides_past_a_nearer_runner_of_another() -> void:
	var s: Array = _scene()
	var p: Unit = s[1]
	var other := _unit(0, 1, AT + Vector2(60, 100), 3)
	other._sim_soldier_pos[0] = AT + Vector2(60, 100)   # 60 wu to the rider's right, his man 100 ahead
	other._rout()
	_attack(p, s[0])
	await _look_once(p, [s[0], p, other])
	assert_true(SoldierPursuitStep.chasing(p, 0), "his own runner in plain sight, he rides")
	assert_eq(p._sim_chase_seen[0], AT, "at the runner of the unit his order names")
	(s[0] as Unit)._sim_soldier_pos[0] = AT + Vector2(0, -p.sight_range - 400.0)
	p._sim_soldier_pos[0] = AT + Vector2(0, -1)   # past the spot he last saw him at
	await _look_once(p, [s[0], p, other])
	assert_false(SoldierPursuitStep.is_pursuing(p), "his runner gone, the other unit's is not his to ride at")
	p.current_order = null
	p.order_mode = Unit.ORDER_CHASE
	await _look_once(p, [s[0], p, other])
	assert_eq(p._sim_chase_seen[0], AT + Vector2(60, 100), "sent after any rout, he takes the nearest")


func test_a_rider_whose_chase_ends_rides_back_to_his_place_while_others_kept_theirs() -> void:
	var s: Array = _scene()
	var p: Unit = s[1]
	await _end_chase_by_step(p, s, Unit.State.MOVING, true)
	assert_true(p._sim_chase_dir.is_empty(), "the chase is over")
	assert_eq(p._last_redeal_tick, -1, "with a rider on his place, the unit does not re-form")


func test_a_rider_level_with_the_runner_rides_on_the_way_he_faces() -> void:
	var s: Array = _scene()
	var p: Unit = s[1]
	_attack(p, s[0])
	p._sim_soldier_pos[0] = AT   # on the runner's own spot
	p._sim_soldier_facing[0] = Vector2.UP
	await _look_once(p, s)
	assert_true(SoldierPursuitStep.chasing(p, 0), "he has not lost the runner")
	assert_almost_eq(p._sim_chase_dir[0], Vector2.UP, Vector2(0.0001, 0.0001), "he rides as he faces")


func test_a_retarget_from_contact_leaves_the_attack_on_the_routed_unit_standing() -> void:
	var s: Array = _scene()
	var p: Unit = s[1]
	_attack(p, s[0])
	p.target_enemy = _unit(0, 1, AT + Vector2(0, -900), 3)   # contact took up another foe
	await _look_once(p, s)
	assert_true(SoldierPursuitStep.chasing(p, 0), "the order, not the target taken up, sends him")


func test_a_chasing_rider_of_a_standing_unit_strikes() -> void:
	var s: Array = _scene()
	var r: Unit = s[0]
	var p: Unit = s[1]
	p.state = Unit.State.IDLE   # a standing troop on the chase stance, or ON_SIGHT
	r._sim_soldier_pos[0] = p._sim_soldier_pos[0] + Vector2(0, -10)   # a runner by rider 0
	p._sim_soldier_facing[0] = Vector2.UP
	p._sim_chase_dir = PackedVector2Array([Vector2.UP, Vector2.ZERO])
	var hp_before: float = r._sim_soldier_hp[0]
	var struck := false
	for _k in range(80):
		struck = SoldierPursuitStrike.strike(p) or struck
	assert_true(struck, "the rider riding the runner down strikes")
	assert_true(r._sim_soldier_pos.is_empty() or r._sim_soldier_hp[0] < hp_before,
			"and his blows land: the runner is wounded or cut down")
	var far := _unit(0, 1, AT + Vector2(0, -900), 4)   # the only runner now far out of his reach
	far._sim_soldier_pos[0] = AT + Vector2(0, -900)
	far._rout()
	r.state = Unit.State.IDLE
	assert_false(SoldierPursuitStrike.strike(p), "with no runner in his reach he strikes no blow")


func test_the_slotted_step_leaves_a_chasing_rider_to_the_pursuit() -> void:
	var s: Array = _scene()
	var p: Unit = s[1]
	p.order_mode = Unit.ORDER_CHASE
	var slots: PackedVector2Array = p.soldier_world_slots(p.soldiers)
	p._sim_soldier_pos[0] = slots[0] + Vector2(-300, 0)   # his place lies 300 wu east of him
	p._sim_body_vel[0] = Vector2.ZERO
	p._sim_chase_dir = PackedVector2Array([Vector2.UP, Vector2.ZERO])
	await get_tree().physics_frame
	SoldierFlight.tick = 1   # not rider 0's tick to look round: he keeps riding north
	SoldierFlight.prepare(Engine.get_physics_frames(), s, [], null)
	var x0: float = p._sim_soldier_pos[0].x
	p.step_sim_soldiers(TICK)
	assert_almost_eq(p._sim_soldier_pos[0].x, x0, 0.0001, "nothing draws him east toward his place")


func test_a_chasing_rider_strikes_no_foe_in_good_order() -> void:
	var s: Array = _scene()
	var p: Unit = s[1]
	var formed := _unit(0, 1, p._sim_soldier_pos[0] + Vector2(0, -10), 3)   # a foe not broken
	formed._sim_soldier_pos[0] = p._sim_soldier_pos[0] + Vector2(0, -10)
	p._sim_soldier_facing[0] = Vector2.UP
	p._sim_chase_dir = PackedVector2Array([Vector2.UP, Vector2.ZERO])
	var hp: float = formed._sim_soldier_hp[0]
	for _k in range(80):
		SoldierPursuitStrike.strike(p)
	assert_true(formed._sim_soldier_hp.size() == 1 and formed._sim_soldier_hp[0] == hp,
			"his blows on the move fall on runners only")


func test_a_troop_whose_riders_all_rode_off_rides_back_to_its_places() -> void:
	var s: Array = _scene()
	var p: Unit = s[1]
	await _end_chase_by_step(p, s, Unit.State.MOVING)
	assert_true(p._sim_chase_dir.is_empty(), "the chase is over")
	assert_eq(p._last_redeal_tick, -1, "no re-form: each rider rides back to his own place")
	assert_true(p._sim_pulling_up.is_empty(), "and none pulls up as from a rout")


## A rider in doubt follows the ilarch's body while the ilarch is on his feet; a felled ilarch
## leads nobody, as a felled file leader leads no man of his file (PushBackFollow).
func test_a_rider_in_doubt_does_not_follow_a_felled_ilarch() -> void:
	var p := _unit(1, 2, AT, 2)
	p.is_cavalry = true
	p._sim_soldier_pos[0] = AT + Vector2(0, -50)   # the ilarch, ahead of rider 1 on his way north
	p._sim_soldier_pos[1] = AT
	p._sim_chase_dir = PackedVector2Array([Vector2.UP, Vector2.UP])
	p._sim_chase_seen = PackedVector2Array([AT + Vector2(0, -200), AT + Vector2(0, -200)])
	p._sim_prone.resize(2)
	p._sim_prone.fill(0.0)
	assert_eq(SoldierTakeUp._in_doubt(p, 1, 0), Vector2.UP, "on his feet, the ilarch is followed")
	p._sim_prone[0] = SoldierCombat.PRONE_RISE_TIME
	assert_eq(SoldierTakeUp._in_doubt(p, 1, 0), Vector2.ZERO, "felled, he leads nobody")
