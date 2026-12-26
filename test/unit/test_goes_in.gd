extends GutTest
## In a fight, a file of men who fight singly whose leader has no foe before him goes in on one near
## at hand (GoesIn). Men who fight only as one line keep their places.


func _block(count: int, team: int, at: Vector2, facing: Vector2) -> Unit:
	var u := Unit.new()
	u.max_soldiers = count
	u.soldiers = count
	u.team = team
	u.attack_range = 26.0
	add_child_autofree(u)
	u.position = at
	u.facing = facing
	u.state = Unit.State.FIGHTING
	u._sim_soldier_pos = u.soldier_world_slots(count)
	u._sim_soldier_hp.resize(count)
	u._sim_soldier_hp.fill(100.0)
	return u


## The places `unit`'s men head for, and which of them go in.
func _stepped(unit: Unit, foe: Unit) -> Array:
	GoesIn.look([unit, foe])
	var targets: PackedVector2Array = unit.soldier_world_slots(unit.soldiers)
	return [targets, GoesIn.step(unit, targets, unit.formation_files(unit.soldiers))]


## One foe stands `ahead` of the place of `unit`'s first man, before no other man's reach.
func _foe_before(unit: Unit, ahead: float) -> Unit:
	var foe := _block(1, 1 - unit.team, Vector2.ZERO, -unit.facing)
	foe._sim_soldier_pos[0] = unit._sim_soldier_pos[0] + unit.facing * ahead
	return foe


func _foot() -> Unit:
	var foot := _block(48, 0, Vector2.ZERO, Vector2.UP)
	foot.fights_singly = true
	return foot


func test_a_leader_goes_in_on_a_foe_near_him_and_his_file_follows() -> void:
	var foot := _foot()
	var foe := _foe_before(foot, 60.0)
	var files: int = foot.formation_files(48)
	var out: Array = _stepped(foot, foe)
	var stand: float = foot.soldier_reach() * foot.go_in_stand_frac
	assert_almost_eq(out[0][0].distance_to(foe._sim_soldier_pos[0]), stand, 0.01, "within his reach")
	assert_eq(out[1][files], 1, "the man behind him goes with him")
	assert_almost_eq(out[0][files].distance_to(foot._sim_soldier_pos[0]), foot.rank_pitch_wu(), 0.01,
			"a rank behind where he stands")


func test_he_keeps_his_place_with_a_foe_in_reach_or_none_near() -> void:
	for ahead in [20.0, 130.0]:
		var foot := _foot()
		var out: Array = _stepped(foot, _foe_before(foot, ahead))
		assert_true(out[1].is_empty() or out[1][0] == 0, "foe %d wu ahead" % ahead)
		assert_eq(out[0][0], foot.soldier_world_slots(48)[0])


func test_he_does_not_turn_back_on_a_foe_behind_the_front() -> void:
	var foot := _foot()
	assert_true(_stepped(foot, _foe_before(foot, -60.0))[1].is_empty())


func test_men_who_must_keep_their_line_stay_in_it() -> void:
	var phalanx := _foot()
	phalanx.fights_singly = false
	var held := _foot()
	held.order_mode = Unit.ORDER_HOLD
	var walled := _foot()
	walled.formation_mode = Unit.FORMATION_SHIELD_WALL
	var marching := _foot()
	marching.state = Unit.State.MOVING
	for unit in [phalanx, held, walled, marching]:
		assert_true(_stepped(unit, _foe_before(unit, 60.0))[1].is_empty())


func test_the_roman_foot_fight_singly_and_the_spearmen_do_not() -> void:
	var battle: Node = load("res://scripts/Battle.gd").new()
	for row in battle._default_loadout():
		assert_eq(bool(row.get("fights_singly", false)), row["name"] == "Infantry", row["name"])
	battle.free()


## A file making for its foe says nothing of where the block stands: it goes by the men still in line.
func test_a_file_gone_in_does_not_lead_the_block_off() -> void:
	var foot := _foot()
	var slots: PackedVector2Array = foot.soldier_world_slots(48)
	foot._going_in.resize(48)
	for i in range(0, 48, foot.formation_files(48)):
		foot._going_in[i] = 1
		foot._sim_soldier_pos[i] += Vector2(0, -48.0)
	GivingGround.read_off_men(foot, slots, 1.0 / 60.0)
	assert_almost_eq(foot.position.y, 0.0, 0.001)


## In a battle: infantry who strike archers at one end of their line bring more men to blows. Counted by
## the men within reach of a foe all through the fight, as how many foes fall is partly chance.
func test_more_of_a_line_that_strikes_a_foe_at_one_end_comes_to_blows() -> void:
	var in_reach := PackedInt32Array()
	for within_m in [0.0, 5.0]:
		Replay.forced_seed = 23131
		var battle: Node = load("res://scenes/Battle.tscn").instantiate()
		battle.terrain = []
		battle.all_teams_control = true
		battle.scenario = [
			{"team": 0, "type": "Infantry", "x": 620, "y": 560, "count": 120, "facing": [0, -1]},
			{"team": 1, "type": "Archers", "x": 760, "y": 360, "count": 90, "facing": [0, 1]},
		]
		add_child(battle)
		await get_tree().physics_frame
		var foot: Unit
		var archers: Unit
		for u: Unit in get_tree().get_nodes_in_group("units"):
			if battle.is_ancestor_of(u):
				if u.team == 0:
					foot = u
				else:
					archers = u
		foot.go_in_within = within_m * WorldScale.WU_PER_M
		battle.enqueue_order([foot.uid], archers.position, archers.uid)
		var men: int = 0
		while battle.current_tick() < 900:
			await get_tree().physics_frame
			if battle.current_tick() % 20 == 0:
				for at in foot._sim_soldier_pos:
					men += int(Array(archers._sim_soldier_pos).any(func(foe: Vector2) -> bool:
							return at.distance_to(foe) <= foot.soldier_reach()))
		in_reach.push_back(men)
		battle.free()
	Replay.forced_seed = -1
	gut.p(str(in_reach))
	assert_gt(in_reach[1], in_reach[0])


## Men on foot do not run after horse riding by, or a unit marching past or broken.
func test_nobody_goes_in_on_a_foe_who_does_not_stand_and_fight() -> void:
	for state in [Unit.State.MOVING, Unit.State.ROUTING, Unit.State.IDLE]:
		var foot := _foot()
		var foe := _foe_before(foot, 60.0)
		foe.state = state
		assert_true(_stepped(foot, foe)[1].is_empty())
