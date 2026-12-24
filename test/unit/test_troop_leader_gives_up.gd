extends GutTest
## SoldierTakeUp._led_by: a rider in doubt follows the troop's leader (the ilarch) while the leader
## was himself still riding when the last tick ended, and rides back once he has given up the chase.

const AT := Vector2(1200, 5000)
const COUNT := 20


## A troop of COUNT riders under an attack on a one-man router `ahead` wu north of its leader; every
## rider rides north, and rider leader + a reaction time, who looks round on the leader's own ticks,
## is so far behind him that he sees no runner the leader sees. [troop, router, leader, follower].
func _scene(ahead: float) -> Array:
	var r := _unit(0, 1, 1)
	var p := _unit(1, COUNT, 2)
	p.is_cavalry = true
	p.state = Unit.State.MOVING
	var lead: int = SoldierTakeUp._ilarch(p, COUNT)
	var follower: int = lead + p.rout_reaction_ticks()
	r._sim_soldier_pos[0] = p._sim_soldier_pos[lead] + Vector2(0, -ahead)
	r._rout()
	p._sim_soldier_pos[follower] = p._sim_soldier_pos[lead] + Vector2(0, p.sight_range)
	p._sim_chase_dir.resize(COUNT)
	p._sim_chase_dir.fill(Vector2.UP)
	p._sim_chase_seen.resize(COUNT)   # each last saw his man level with the leader: he is past it
	p._sim_chase_seen.fill(p._sim_soldier_pos[lead])
	_attack(p, r)
	return [p, r, lead, follower]


func _unit(team: int, count: int, uid: int) -> Unit:
	var u := Unit.new()
	u.max_soldiers = count
	u.team = team
	add_child_autofree(u)
	u.uid = uid
	u.position = AT
	u.seed_sim_soldiers()
	return u


func _attack(p: Unit, r: Unit) -> void:
	p.current_order = Order.new()
	p.current_order.type = Order.Type.ATTACK
	p.current_order.target_uid = r.uid
	p.target_enemy = r


## The leader and the follower of `s` look round, on the one tick.
func _look(s: Array) -> void:
	await get_tree().physics_frame
	SoldierFlight.tick = (s[0] as Unit).rout_reaction_ticks() - int(s[2])
	SoldierFlight.prepare(Engine.get_physics_frames(), [s[0], s[1]], [], null)
	SoldierTakeUp.look_round(s[0], COUNT)


func test_a_rider_follows_his_leader_while_only_the_leader_sees_the_runner() -> void:
	var s: Array = _scene(100.0)
	for k in range(3):
		await _look(s)
		assert_true(SoldierPursuitStep.chasing(s[0], s[2]), "look %d: the leader rides at him" % k)
		assert_true(SoldierPursuitStep.chasing(s[0], s[3]), "and the rider behind after the leader")


func test_a_rider_rides_back_once_his_leader_had_given_up_by_the_last_tick() -> void:
	var s: Array = _scene(2000.0)   # out of the leader's sight too, and he is at his last spot
	await _look(s)
	assert_false(SoldierPursuitStep.chasing(s[0], s[2]), "the leader gives the chase up")
	assert_true(SoldierPursuitStep.chasing(s[0], s[3]), "on that tick the rider knows him riding")
	await _look(s)
	assert_false(SoldierPursuitStep.chasing(s[0], s[3]), "when he next looks, he follows no more")
	assert_true(SoldierPursuitStep.riding_back(s[0], s[3]), "and rides back to his place")


func test_a_leader_who_takes_the_chase_up_is_followed_only_from_the_next_tick() -> void:
	var s: Array = _scene(100.0)
	(s[0] as Unit)._sim_chase_dir[s[2]] = Vector2.ZERO   # not riding when the last tick ended
	await _look(s)
	assert_true(SoldierPursuitStep.chasing(s[0], s[2]), "the leader sees the runner and rides")
	assert_false(SoldierPursuitStep.chasing(s[0], s[3]), "the rider knew him not riding")
