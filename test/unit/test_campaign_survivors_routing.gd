extends GutTest
## A campaign battle deploys the regiments of the two armies as they are and hands back what is
## left of each: the men still on the field or in flight when it ends, and those who got clear
## of it, but not a regiment that was destroyed.

const CampaignArmyRef = preload("res://scripts/campaign/CampaignArmy.gd")
const CampaignBattle = preload("res://scripts/campaign/CampaignBattle.gd")

var _battle: Node = null


func after_each() -> void:
	# Free THIS test's battle before the next test spawns, so its units don't linger in
	# the shared "units"/"routers" groups and pollute a later test's group scan. Clear
	# the pause show_end() set and the campaign holder (a process-wide static), and
	# drop any unconsumed seed so no state leaks into a later test.
	get_tree().paused = false
	CampaignBattle.clear()
	Replay.forced_seed = -1
	Replay.mode = Replay.Mode.IDLE
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## The units of each side, in the order of its army.
func _clash(attacker: Array, defender: Array) -> Array:
	CampaignBattle.clear()
	CampaignBattle.active = true
	CampaignBattle.pending = {"attacker": attacker, "defender": defender}
	Replay.forced_seed = 12345
	_battle = load("res://scenes/Battle.tscn").instantiate()
	add_child(_battle)
	var out: Array = [[], []]
	for u: Unit in get_tree().get_nodes_in_group("units"):
		out[u.team].append(u)
	return out


func test_a_clash_deploys_the_regiments_of_both_armies_as_they_are() -> void:
	var attacker: Array = [CampaignArmyRef.regiment("Archers", 33, 62.0, 0.9), CampaignArmyRef.regiment("Cavalry")]
	var sides: Array = _clash(attacker, [CampaignArmyRef.regiment("Spearmen", 101)])
	assert_eq(sides[0].size(), 2)
	assert_eq(sides[1].size(), 1)
	var archers: Unit = sides[0][0]
	assert_true(archers.is_ranged, "the first regiment is archers")
	assert_eq(archers.soldiers, 33)
	assert_eq(archers.morale, 62.0)
	assert_almost_eq(archers.training, 0.9, 0.0001)
	assert_true(sides[0][1].is_cavalry, "the second is horse")
	assert_eq(sides[0][1].soldiers, 80)
	assert_eq(sides[1][0].soldiers, 101)


func test_a_battle_hands_back_what_is_left_of_each_regiment() -> void:
	var attacker: Array = CampaignArmyRef.raise(3)
	var sides: Array = _clash(attacker, CampaignArmyRef.raise(2))
	sides[0][0].soldiers = 71
	sides[0][0].morale = 44.0
	sides[0][1]._rout()
	sides[0][1].morale = 0.0
	sides[0][2]._die()
	sides[1][0].soldiers = 20
	sides[1][0]._rout()
	sides[1][0].morale = 0.0
	sides[1][0]._escape()
	sides[1][1]._die()
	await get_tree().physics_frame
	_battle._check_victory()

	assert_true(_battle._ended, "no defender is left on the field")
	var r: Dictionary = CampaignBattle.result
	assert_true(r["attacker_won"])
	assert_eq(r["attacker"].size(), 2, "the regiment that was destroyed is gone")
	assert_eq(r["attacker"][0]["type"], "Spearmen")
	assert_eq(r["attacker"][0]["count"], 71)
	assert_eq(r["attacker"][0]["morale"], 44.0)
	assert_almost_eq(r["attacker"][0]["training"], 0.775, 0.0001, "a tenth of the way on from 0.75")
	assert_eq(r["attacker"][1]["type"], "Infantry", "men in flight at the end are left")
	assert_eq(r["attacker"][1]["count"], 120)
	assert_eq(r["attacker"][1]["morale"], Unit.RALLY_MORALE, "with the morale of men who rallied")
	assert_eq(r["defender"].size(), 1, "and so are those who got clear of the field")
	assert_eq(r["defender"][0]["count"], 20)


func test_regiments_past_the_most_a_side_can_deploy_come_back_untouched() -> void:
	var attacker: Array = CampaignArmyRef.raise(CampaignBattle.MAX_UNITS)
	var reserve: Dictionary = CampaignArmyRef.regiment("Archers", 7, 50.0)
	var sides: Array = _clash(attacker + [reserve], CampaignArmyRef.raise(1))
	assert_eq(sides[0].size(), CampaignBattle.MAX_UNITS)
	for u: Unit in sides[0]:
		u._die()
	await get_tree().physics_frame
	_battle._check_victory()
	assert_false(CampaignBattle.result["attacker_won"])
	assert_eq(CampaignBattle.result["attacker"], [reserve])
	assert_eq(CampaignBattle.result["defender"].size(), 1)


func test_merged_regiments_are_separate_again_after_the_battle() -> void:
	var sides: Array = _clash([CampaignArmyRef.regiment("Cavalry", 80), CampaignArmyRef.regiment("Infantry", 120)],
			CampaignArmyRef.raise(1))
	sides[0][0].soldiers = 40   # half the horse fall before it takes the foot in
	sides[0][0].absorb(sides[0][1])
	assert_eq(sides[0][0].soldiers, 160, "precondition: they are one unit")
	_battle._spawn_rearguard_detachment(sides[0][0], 10, 100.0)
	sides[0][0].soldiers = 51
	sides[1][0]._die()
	await get_tree().physics_frame
	_battle._check_victory()
	var left: Array = CampaignBattle.result["attacker"]
	assert_eq(left.map(func(r: Dictionary) -> Array: return [r["type"], r["count"]]), [["Cavalry", 16], ["Infantry", 45]],
			"a quarter of the 51 and of the 10 were horse, and no man is lost to rounding")
	assert_almost_eq(left[0]["training"], 0.64, 0.0001, "each has learnt from its own training on")
	assert_almost_eq(left[1]["training"], 0.55, 0.0001)


func test_a_rearguard_is_part_of_the_regiment_that_left_it_behind() -> void:
	var sides: Array = _clash([CampaignArmyRef.regiment("Infantry", 100), CampaignArmyRef.regiment("Archers", 50)],
			[CampaignArmyRef.regiment("Infantry", 60)])
	# One regiment is destroyed but for the rearguard it left, which still stands. The other's
	# rearguard ran and got clear.
	_battle._spawn_rearguard_detachment(sides[0][0], 10, 100.0)
	var ran: Unit = _battle._spawn_rearguard_detachment(sides[0][1], 6, 100.0)
	sides[0][0]._die()
	sides[0][1].soldiers = 44
	ran.morale = 0.0
	ran._escape()
	sides[1][0]._die()
	await get_tree().physics_frame
	_battle._check_victory()
	var left: Array = CampaignBattle.result["attacker"]
	assert_eq(left.size(), 2)
	assert_eq(left[0]["type"], "Infantry")
	assert_eq(left[0]["count"], 10, "the rearguard is what is left of the first")
	assert_eq(left[1]["type"], "Archers")
	assert_eq(left[1]["count"], 50, "the second has its rearguard back")
	assert_almost_eq(left[1]["morale"], (44 * 100.0 + 6 * 30.0) / 50.0, 0.001, "at the morale of the average man")


func test_the_campaign_sets_how_much_a_fight_teaches() -> void:
	_clash([CampaignArmyRef.regiment("Infantry", 9, 100.0, 0.5)], CampaignArmyRef.raise(1))
	CampaignBattle.pending["learnt_in_a_fight"] = 0.4
	_battle._spawn_campaign_army("attacker", 0, Vector2.DOWN)
	assert_almost_eq(_battle._camp_rolls["attacker"].army_now()[0]["training"], 0.7, 0.0001)


func test_an_assault_that_nobody_is_left_of_has_failed() -> void:
	var sides: Array = _clash(CampaignArmyRef.raise(1), CampaignArmyRef.raise(1))
	sides[0][0]._die()
	sides[1][0]._die()
	await get_tree().physics_frame
	_battle._tick = 10 * Replay.PHYSICS_TPS
	_battle._check_victory()
	assert_eq(CampaignBattle.result, {"attacker_won": false, "attacker": [], "defender": [],
			"seconds": 10.0, "led": ""})


func test_watching_the_replay_leaves_the_result_alone() -> void:
	var sides: Array = _clash(CampaignArmyRef.raise(1), CampaignArmyRef.raise(1))
	Replay.mode = Replay.Mode.PLAYBACK
	sides[1][0]._die()
	_battle._report_campaign_result("Victory!")
	assert_true(CampaignBattle.result.is_empty())
