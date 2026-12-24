extends GutTest
## ManContact.mark measures only men near the other side's box, in order along one axis, and marks
## both men off one measuring. Its marks are checked here against every pair of men measured both
## ways round, over scattered layouts of four units.

const AT := Vector2(3000, 2000)
const ROUNDS: int = 60


func _unit(team: int, rng: RandomNumberGenerator) -> Unit:
	var u: Unit = Unit.new()
	var count: int = rng.randi_range(1, 30)
	u.max_soldiers = count
	add_child_autofree(u)
	u.team = team
	u.attack_range = rng.randf_range(1.0, 60.0)
	u.position = AT
	u.seed_sim_soldiers()
	var spread := Vector2(rng.randf_range(5, 150), rng.randf_range(5, 150))
	var middle: Vector2 = AT + Vector2(rng.randf_range(-120, 120), rng.randf_range(-120, 120))
	for i in range(count):
		u._sim_soldier_pos[i] = middle + Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * spread
		if rng.randf() < 0.1:
			u._sim_soldier_hp[i] = 0.0
	if rng.randf() < 0.4:
		u.state = Unit.State.ROUTING
		u._sim_flight_dir = PackedVector2Array()
		for i in range(count):   # some stand cornered and fight, the others only run
			u._sim_flight_dir.append(Vector2.ZERO if rng.randf() < 0.4 else Vector2.RIGHT)
	return u


## What mark should note on each unit, every pair measured: [bits per man, met, touched, holds rout].
func _expected(units: Array) -> Dictionary:
	var out: Dictionary = {}
	for u: Unit in units:
		var bits := PackedByteArray()
		bits.resize(u._sim_soldier_pos.size())
		bits.fill(0)
		out[u] = [bits, {}, {}, false]
	for u: Unit in units:
		for foe: Unit in units:
			if foe.team == u.team:
				continue
			var touch: float = u.soldier_body_radius() + foe.soldier_body_radius()
			var reach: float = maxf(maxf(u.soldier_reach(), foe.soldier_reach()), touch)
			var foe_routs: bool = foe.state == Unit.State.ROUTING
			for i in range(u._sim_soldier_pos.size()):
				for j in range(foe._sim_soldier_pos.size()):
					if u._sim_soldier_hp[i] <= 0.0 or foe._sim_soldier_hp[j] <= 0.0 \
							or (foe_routs and foe._sim_flight_dir[j] != Vector2.ZERO):
						continue
					var d_sq: float = foe._sim_soldier_pos[j].distance_squared_to(u._sim_soldier_pos[i])
					if d_sq > reach * reach:
						continue
					out[u][0][i] |= ManContact.ROUTED_IN_REACH if foe_routs else ManContact.HELD
					out[u][1][foe] = true
					out[foe][1][u] = true
					if d_sq <= touch * touch:
						out[u][2][foe] = true
					if not foe_routs and u.state == Unit.State.ROUTING:
						out[foe][3] = true
	return out


func test_the_marks_are_those_of_every_pair_measured() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2084
	var marked: int = 0
	var clear: int = 0
	var wrong: Array = []
	for n in range(ROUNDS):
		var units: Array = [_unit(0, rng), _unit(1, rng), _unit(0, rng), _unit(1, rng)]
		ManContact.mark(units)
		var want: Dictionary = _expected(units)
		for k in range(units.size()):
			var u: Unit = units[k]
			for foe: Unit in units:
				if u._met.has(foe.get_instance_id()) != want[u][1].has(foe) \
						or u._touched.has(foe.get_instance_id()) != want[u][2].has(foe):
					wrong.append("round %d: whom unit %d meets or touches" % [n, k])
			if u._sim_in_reach != want[u][0]:
				wrong.append("round %d: unit %d's men" % [n, k])
			if u._holds_rout != want[u][3]:
				wrong.append("round %d: whether unit %d holds a rout" % [n, k])
			clear += want[u][0].count(0)
			marked += want[u][0].size() - want[u][0].count(0)
	assert_eq(wrong, [], "every man, meeting, touch and held rout as measured pair by pair")
	assert_gt(marked, 500, "precondition: many men stand in reach")
	assert_gt(clear, 500, "precondition: and many do not")


func test_two_blocks_front_to_front_measure_few_of_their_pairs() -> void:
	# Two 12 by 6 blocks at sword's length: every pair both ways round would be 10,368.
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var units: Array = []
	for team in [0, 1]:
		var u: Unit = Unit.new()
		u.max_soldiers = 72
		add_child_autofree(u)
		u.team = team
		u.attack_range = 26.0
		u.seed_sim_soldiers()
		for i in range(72):
			var back: float = (20.0 + floorf(i / 12.0) * 20.0) * (1.0 if team == 1 else -1.0)
			u._sim_soldier_pos[i] = AT + Vector2((i % 12) * 20.0, back * 0.5 if i < 12 else back)
		units.append(u)
	SimOps.enabled = true
	SimOps.reset()
	ManContact.mark(units)
	var measured: int = SimOps.peek(SimOps.CONTACT_PAIR)
	SimOps.enabled = false
	assert_true(units[0]._men_meet(units[1]), "precondition: the two fronts are in reach")
	assert_lt(measured, 500, "the men looked at and the pairs measured, together")
