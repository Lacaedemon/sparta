extends GutTest
## Blocks whose men keep on each other among friends: two who march at each other give way as any blocks do
## (GuideGap.pace, KeepBehind, GivesWay), and one who rallies re-forms on its leader (KeepersRally).

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


func _keeping(at: Vector2, men: int, facing: Vector2, more: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"team": 0, "type": "Infantry", "x": at.x, "y": at.y, "count": men,
			"facing": [facing.x, facing.y], "relational_keeping": true}
	out.merge(more)
	return out


func _start(scenario: Array, chosen: int) -> Array[Unit]:
	Replay.forced_seed = chosen
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.terrain = []
	_battle.scenario = scenario
	add_child(_battle)
	for _i in range(8):
		await get_tree().physics_frame
	var out: Array[Unit] = []
	for child in _battle._units.get_children():
		if child is Unit:
			out.append(child)
	out.sort_custom(func(a: Unit, b: Unit) -> bool: return a.uid < b.uid)
	return out


func test_two_who_march_at_each_other_give_way() -> void:
	var units: Array[Unit] = await _start([_keeping(Vector2(600, 500), 54, Vector2.DOWN),
			_keeping(Vector2(625, 800), 27, Vector2.UP)], 23341)
	var marks: Array[Vector2] = [Vector2(600, 900), Vector2(625, 400)]
	for i in range(2):
		_battle.enqueue_order([units[i].uid], marks[i], -1)
	var stood: int = 0
	var through: int = 0
	for _t in range(2600):
		await get_tree().physics_frame
		stood += int(units[0]._gives_way_to == units[1].uid)
		var apart: Vector2 = (units[0].position - units[1].position).abs()
		through += int(apart.x < 60.0 and apart.y < 30.0)
		if units[0].current_order == null and units[1].current_order == null:
			break
	assert_gt(stood, 60, "the larger stands while the smaller goes by")
	assert_eq(through, 0, "and neither walks through the other")
	for i in range(2):
		assert_lt(units[i].position.distance_to(marks[i]), 5.0, "each comes to its mark")


func test_men_who_rally_form_on_the_leader_where_he_stands() -> void:
	var broken: Dictionary = {"morale": 6, "starting_state": Unit.State.ROUTING, "rout_follow": 3, "rout_refuge": 2}
	var u: Unit = (await _start([_keeping(Vector2(760, 1250), 40, Vector2.DOWN, broken),
			{"team": 0, "type": "Spearmen", "x": 120, "y": 900, "count": 50, "facing": [0, 1]},
			{"team": 0, "type": "Spearmen", "x": 1320, "y": 900, "count": 50, "facing": [0, 1]}], 2120))[0]
	var leader: int = -1
	var at := Vector2.INF
	var block := Vector2.INF
	var strayed: float = 0.0
	for _t in range(2000):
		await get_tree().physics_frame
		if leader < 0:
			leader = u._sim_riding_back.find(SoldierPursuitStep.LEADS)
			if leader >= 0:
				assert_eq(SoldierKeepingGuide.guide_of(u), leader, "he whom they rally on is guide")
		elif not at.is_finite() and not u.pulling_up(leader) and u._sim_body_vel[leader].length() < 1.0:
			at = u._sim_soldier_pos[leader]
			block = u.position
		elif at.is_finite():
			strayed = maxf(strayed, u.position.distance_to(block))
			if u._sim_riding_back.is_empty() and u._current_speed < 1.0:
				break
	assert_true(at.is_finite(), "setup: it rallies on a leader, who pulls up")
	assert_lt(u._sim_soldier_pos[leader].distance_to(at), 2.0 * u.soldier_body_radius(), "he keeps his ground")
	assert_lt(strayed, 2.0 * u.file_pitch_wu(), "and the block forms where he stands")
	assert_eq(u.soldier_ranks(u.soldiers)[leader], 0, "at the head of his file")
	assert_eq(u.keep_guide_file, -1, "the right-hand file's leader is guide again")
	var mean := Vector2.ZERO
	for p in u._sim_soldier_pos:
		mean += p / u.soldiers
	assert_lt(mean.distance_to(u.position), u.file_pitch_wu(), "and all his men are up")


func test_a_file_cut_off_behind_a_friend_comes_back_to_its_block() -> void:
	var units: Array[Unit] = await _start([_keeping(Vector2(700, 600), 40, Vector2.UP),
			_keeping(Vector2(690, 780), 45, Vector2.UP)], 2433)
	var u: Unit = units[0]
	var left: int = Array(u._sim_soldier_file).min()
	var cut_off: Array = range(u.soldiers).filter(func(i: int) -> bool: return u._sim_soldier_file[i] == left)
	var places: PackedVector2Array = u._sim_soldier_pos.duplicate()
	for i: int in cut_off:
		u._sim_soldier_pos[i] += Vector2(175.0, 200.0)
	assert_gt(u._sim_soldier_pos[cut_off[0]].x, units[1].position.x + 60.0, "setup: the friend stands beside them")
	# Men may change places on the way in: what counts is that every place has its man.
	var open: Array = cut_off
	for t in range(2700):
		await get_tree().physics_frame
		if t % 60 == 0:
			open = cut_off.filter(func(i: int) -> bool: return not Array(u._sim_soldier_pos).any(
					func(p: Vector2) -> bool: return p.distance_to(places[i]) < 2.0))
		if open.is_empty():
			break
	assert_eq(open, [], "every place in the file is filled again")
