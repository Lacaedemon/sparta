extends GutTest
## Two horse troops whose runner leaves their sight (SoldierTakeUp._led_by): their leaders give the
## chase up, and no rider drives on at a leader's body, pushing him along: all come back.


func after_each() -> void:
	Replay.forced_seed = -1


func _attack(p: Unit, r: Unit) -> void:
	p.current_order = Order.new()
	p.current_order.type = Order.Type.ATTACK
	p.current_order.target_uid = r.uid
	p.target_enemy = r


## Two troops ride a runner down, and he is put out of their sight. Each troop's riders give up
## within one look round of their leader. Every rider is back in his place by the time his troop's
## fastest could pull up from his pace at the horse's own rate and then ride back, at the jog a man
## closes on his place at, as far as he overran and the farthest rider stood off his place.
func test_two_troops_whose_runner_leaves_sight_come_back_to_their_places() -> void:
	Replay.forced_seed = 12345   # one battle, run after run, whatever ran before it
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.all_teams_control = true
	battle.demote_range = INF   # the troops keep their riders, however far the foe
	battle.field = Rect2(0, 0, 2400, 6000)
	battle.terrain = []
	battle.scenario = [{"team": 1, "type": "Infantry", "x": 1200, "y": 4700, "count": 1},
		{"team": 1, "type": "Spearmen", "x": 300, "y": 300, "count": 40},   # a foe still in order
		{"team": 0, "type": "Cavalry", "x": 1130, "y": 5000, "count": 12, "facing": [0, -1]},
		{"team": 0, "type": "Cavalry", "x": 1270, "y": 5000, "count": 12, "facing": [0, -1]}]
	add_child_autofree(battle)
	await get_tree().physics_frame
	var units: Array = get_tree().get_nodes_in_group("units").filter(battle.is_ancestor_of)
	var r: Unit = units.filter(func(u: Unit) -> bool: return u.soldiers == 1)[0]
	var troops: Array = units.filter(func(u: Unit) -> bool: return u.is_cavalry)
	r._shattered = true   # he never rallies
	r._rout()
	for p: Unit in troops:
		_attack(p, r)
	while battle.current_tick() < 150:
		await get_tree().physics_frame
	for p: Unit in troops:
		assert_eq(p._sim_chase_dir.count(Vector2.ZERO), 0, "setup: every rider rides")
		assert_eq(p._sim_chase_dir.size(), 12, "setup: all twelve")
	var led := {}   # the tick each troop's leader was first seen to have given up
	var due := {}   # and the tick by which its riders are to be back
	while due.size() < 2 and battle.current_tick() < 600:
		await _hold_out_of_sight(r)
		var t: int = battle.current_tick()
		for p: Unit in troops.filter(func(u: Unit) -> bool: return not due.has(u)):
			if not led.has(p) and not SoldierPursuitStep.chasing(p, SoldierTakeUp._ilarch(p, 12)):
				led[p] = t
			if led.has(p) and t == led[p] + p.rout_reaction_ticks():
				assert_false(SoldierPursuitStep.is_pursuing(p), "no rider rides on without him")
				due[p] = t + ceili(_seconds_back(p) * Engine.physics_ticks_per_second)
	assert_eq(due.size(), 2, "both leaders gave the chase up")
	if due.size() < 2:
		return   # nothing to wait for: the failure above says why
	while battle.current_tick() < due.values().max():
		await _hold_out_of_sight(r)
	for p: Unit in troops:
		assert_false(SoldierPursuitStep.any_away(p), "every rider is back in his place")


func _hold_out_of_sight(r: Unit) -> void:
	r._sim_soldier_pos[0] = Vector2(1200, 2000)
	r.position = r._sim_soldier_pos[0]
	await get_tree().physics_frame


func _seconds_back(p: Unit) -> float:
	var slots: PackedVector2Array = p.soldier_world_slots(p.soldiers)
	var off: float = 0.0
	var pace: float = 0.0
	for i in range(p.soldiers):
		off = maxf(off, slots[i].distance_to(p._sim_soldier_pos[i]))
		pace = maxf(pace, p._sim_body_vel[i].length())
	return pace / p.accel + (pace * pace / (2.0 * p.accel) + off) / p.jog_speed \
			+ p.jog_speed / p.accel
