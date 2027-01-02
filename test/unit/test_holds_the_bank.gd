extends GutTest
## An army that defends holds the bank of a river, and strikes the foe as he comes out of the ford (HoldsTheBank).

const BattleScene := preload("res://scenes/Battle.tscn")
const CampaignBattle := preload("res://scripts/campaign/CampaignBattle.gd")
const CampaignArmyRef := preload("res://scripts/campaign/CampaignArmy.gd")
const FIELD := Rect2(0, 0, 1600, 1700)
const RIVER := {"rect": [0, 620, 1600, 240], "flow": "x", "depth_m": 1.7, "bank_rise_m": 0.2, "bank_run_m": 1.0,
		"shelf_m": 3.9, "fords": [{"from": 100, "to": 580, "depth_m": 0.5}, {"from": 900, "to": 1380, "depth_m": 0.5}]}

var _battle: Node2D


func after_each() -> void:
	CampaignBattle.clear()
	Replay.map = {}
	GroundField.active = null
	get_tree().paused = false


## A battle over the river with `foes` of 27 at these points, and two defenders of 54 on the south bank.
func _spawn(foes: Array, holds := true) -> Array:
	_battle = BattleScene.instantiate()
	_battle.field = FIELD
	_battle.terrain = []
	_battle.rivers = RiverMap.parse([RIVER])["rivers"]
	_battle.holds_bank = holds
	_battle.scenario = [[340, 985], [1140, 985]].map(func(at: Array) -> Dictionary: return {"team": 1, "type": "Infantry",
			"x": at[0], "y": at[1], "count": 54, "frontage": 9, "facing": [0, -1]})
	for at: Array in foes:
		_battle.scenario.append({"team": 0, "type": "Infantry", "x": at[0], "y": at[1], "count": 27, "frontage": 9})
	add_child_autofree(_battle)
	return _battle.get_tree().get_nodes_in_group("units")


func _told(units: Array) -> Dictionary:
	return HoldsTheBank.directives(units.filter(func(u: Unit) -> bool: return u.team == 1), units, _battle.rivers)


func test_each_stands_behind_a_ford_while_the_foe_is_across() -> void:
	var units: Array = _spawn([[340, 400], [1140, 400]])
	var told: Dictionary = _told(units)
	assert_eq(told.size(), 2, "only the defenders are told")
	for u: Unit in units.slice(0, 2):
		assert_eq(told[u.uid]["type"], Subcommander.DIRECTIVE_HOLD_LINE)
		assert_almost_eq(told[u.uid]["x"], u.position.x, 0.5, "in the middle of his ford")
		assert_almost_eq(told[u.uid]["y"] - u.tier_half_extents().y, 940.0, 0.5, "4 m behind the bank")
	assert_eq(HoldsTheBank.directives([], units, _battle.rivers), {}, "nobody left to hold it")


func test_nobody_strikes_till_a_rank_of_the_foe_is_out() -> void:
	var units: Array = _spawn([[340, 790], [1140, 400]])
	await get_tree().physics_frame
	var foe: Unit = units[2]
	assert_eq(_told(units)[0]["type"], Subcommander.DIRECTIVE_HOLD_LINE, "he still wades")
	assert_eq(foe._sim_soldier_pos.size(), 27, "near enough for his men to be read")
	foe._sim_soldier_pos = Transform2D(0.0, Vector2(0, 60)) * foe._sim_soldier_pos
	assert_eq(_told(units)[0], {"type": StandingInstructions.DIRECTIVE_STRIKE, "foe_uid": foe.uid})
	assert_eq(_told(units)[1]["type"], Subcommander.DIRECTIVE_HOLD_LINE, "the other has a foe of his own to watch")


func test_one_with_nobody_at_his_own_ford_helps_at_the_other() -> void:
	var units: Array = _spawn([[340, 840]])
	assert_eq(_told(units)[1], {"type": StandingInstructions.DIRECTIVE_STRIKE, "foe_uid": units[2].uid})


func test_it_is_over_once_the_foe_is_across_or_where_there_is_no_river() -> void:
	var units: Array = _spawn([[340, 900]])
	assert_eq(_told(units), {}, "his middle is over the bank")
	units[2].position.y = 400.0
	var none: Array[River] = []
	assert_eq(HoldsTheBank.directives(units.slice(0, 2), units, none), {})


func test_the_defenders_stay_out_of_the_water() -> void:
	for holds: bool in [true, false]:
		var units: Array = _spawn([[340, 660], [1140, 300]], holds)
		for i in range(240):
			await get_tree().physics_frame
		assert_eq(units[0].target_enemy == null, holds, "he goes for the foe in the water only where he does not hold")
		if holds:
			assert_eq(units[0].order_mode, Unit.ORDER_HOLD)
		_battle.free()


func test_a_campaign_battle_over_a_river_is_defended_so_and_its_replay_keeps_it() -> void:
	CampaignBattle.active = true
	var river: Dictionary = BorderRiver.between([{"name": "Garonne", "between": [[1, 2]]}], 1, 2)
	CampaignBattle.pending = {"attacker": CampaignArmyRef.raise(2), "defender": CampaignArmyRef.raise(2),
			"river": river, "river_seed": 5, "deployment_gap_m": BorderRiver.gap_m(river)}
	_battle = BattleScene.instantiate()
	add_child_autofree(_battle)
	assert_true(_battle.holds_bank)
	assert_true(BattleMap.parse(Replay.map)["holds_bank"])
	assert_true(BattleMap.parse({"holds_bank": 1}).has("error"), "only yes or no")
