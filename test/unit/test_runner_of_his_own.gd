extends GutTest
## RunnerOfHisOwn: a rider passes over a runner a comrade before him rides at already, and makes for
## the nearest runner he sees who is free; with none free he makes for the nearest.

const AT := Vector2(1000, 1000)


func _unit(team: int, men: Array, uid: int) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = men.size()
	u.team = team
	add_child_autofree(u)
	u.uid = uid
	u.position = men[0]
	u.seed_sim_soldiers()
	for i in range(men.size()):
		u._sim_soldier_pos[i] = men[i]
	return u


## A broken unit of `runners` and a troop of `riders` sent after it (by a standing order to pursue).
func _chase(runners: Array, riders: Array) -> Array[Unit]:
	var r := _unit(0, runners, 1)
	r._rout()
	var p := _unit(1, riders, 2)
	p.is_cavalry = true
	p.state = Unit.State.MOVING
	p.order_mode = Unit.ORDER_CHASE
	return [r, p]


## The riders of `units`' last look round twice, one after the other, with every man held still, so
## the last look of each is made with the others' ways known.
func _look_round(units: Array[Unit], terrain: Array = []) -> void:
	var p: Unit = units.back()
	var held: Array = units.map(func(u: Unit) -> Array: return [u._sim_soldier_pos.duplicate(),
			u.state])
	for k in range(2 * p.rout_reaction_ticks()):
		await get_tree().physics_frame
		for m in range(units.size()):
			units[m]._sim_soldier_pos = held[m][0]
			units[m].state = held[m][1]
		SoldierFlight.tick = k
		SoldierFlight.prepare(Engine.get_physics_frames(), units, terrain, null)
		SoldierTakeUp.look_round(p, p._sim_soldier_pos.size())


## Whether rider `i` of `p` rides at the spot `to`.
func _rides_at(p: Unit, i: int, to: Vector2) -> bool:
	return p._sim_chase_dir[i].distance_to((to - p._sim_soldier_pos[i]).normalized()) < 0.001


const FIRST := AT
const OTHER := AT + Vector2(90, -30)
const LEADS := AT + Vector2(0, 40)
const BEHIND := AT + Vector2(0, 90)


func test_the_rider_behind_a_comrade_takes_the_next_runner() -> void:
	var s: Array[Unit] = _chase([FIRST, OTHER], [LEADS, BEHIND])
	await _look_round(s)
	assert_true(_rides_at(s[1], 0, FIRST), "the first rider is at the nearest runner")
	assert_true(_rides_at(s[1], 1, OTHER), "the one behind him takes the other")


func test_with_one_runner_both_ride_at_him() -> void:
	var s: Array[Unit] = _chase([FIRST], [LEADS, BEHIND])
	await _look_round(s)
	assert_true(_rides_at(s[1], 0, FIRST), "the first rider rides at him")
	assert_true(_rides_at(s[1], 1, FIRST), "and so does the one behind, with nobody else to take")


func test_a_troop_may_send_more_riders_at_one_runner() -> void:
	for few in [0, 2]:
		var s: Array[Unit] = _chase([FIRST, OTHER], [LEADS, BEHIND])
		s[1].riders_a_runner = few
		await _look_round(s)
		assert_true(_rides_at(s[1], 1, FIRST), "with %d a runner the second rides at him too" % few)
		s[0].free()
		s[1].free()


func test_a_comrade_who_rides_elsewhere_has_not_got_the_runner() -> void:
	var s: Array[Unit] = _chase([FIRST, OTHER], [LEADS, BEHIND])
	s[1]._sim_chase_dir = PackedVector2Array([Vector2.RIGHT, Vector2.ZERO])
	assert_false(RunnerOfHisOwn.taken(s[1], 1, FIRST, 8.0), "he rides past the runner's side")
	s[1]._sim_chase_dir[0] = Vector2.DOWN
	assert_false(RunnerOfHisOwn.taken(s[1], 1, FIRST, 8.0), "he rides away from the runner")
	s[1]._sim_chase_dir[0] = Vector2.UP
	assert_true(RunnerOfHisOwn.taken(s[1], 1, FIRST, 8.0), "he rides at the runner")


func test_a_rider_sent_after_one_unit_takes_no_runner_of_another() -> void:
	var s: Array[Unit] = _chase([FIRST], [LEADS, BEHIND])
	var others := _unit(0, [OTHER], 3)
	others._rout()
	var o := Order.new()
	o.type = Order.Type.ATTACK
	o.target_uid = 1
	s[1].order_mode = 0   # no standing order: the attack alone sends him
	s[1].current_order = o
	s[1].target_enemy = s[0]
	await _look_round([s[0], others, s[1]] as Array[Unit])
	assert_true(_rides_at(s[1], 1, FIRST), "he keeps to the unit he was sent after")


func test_a_rider_takes_no_runner_he_cannot_see() -> void:
	var s: Array[Unit] = _chase([FIRST, OTHER], [LEADS, BEHIND])
	var wall := [{"kind": "block", "rect": Rect2(AT + Vector2(50, -30), Vector2(12, 90))}]
	await _look_round(s, wall)
	assert_true(_rides_at(s[1], 1, FIRST), "the other runner is behind the rock")
