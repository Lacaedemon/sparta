extends GutTest
## CampaignBattle: the campaign<->tactical-battle hand-off holder. The scene
## swap itself isn't unit-tested, but the holder's lifecycle is.

const CampaignBattle = preload("res://scripts/campaign/CampaignBattle.gd")
const CampaignArmyRef = preload("res://scripts/campaign/CampaignArmy.gd")


func after_each() -> void:
	CampaignBattle.clear()
	CampaignBattle.general_leads = false


## A campaign battle of two regiments a side, one frame in.
func _battle() -> Node:
	CampaignBattle.active = true
	CampaignBattle.pending = {"from": 0, "to": 1, "learnt_in_a_fight": 0.1,
			"attacker": CampaignArmyRef.raise(2), "defender": CampaignArmyRef.raise(2)}
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	add_child_autofree(battle)
	await get_tree().process_frame
	return battle


func test_the_players_general_leads_from_the_start_if_so_chosen() -> void:
	CampaignBattle.general_leads = true
	var battle: Node = await _battle()
	var ours: Array = battle._team_units(0)
	assert_gt(ours.size(), 0)
	assert_eq(OwnGeneral.led(ours), ours, "he has the whole army")
	battle.enqueue_order([ours[0].uid], ours[0].position + Vector2(0, 40), -1)
	assert_eq(OwnGeneral.led(ours), ours.slice(1), "and an order takes one back")


func test_the_result_says_who_led() -> void:
	CampaignBattle.general_leads = true
	var battle: Node = await _battle()
	for i in 20:
		await get_tree().physics_frame
	battle._tick = 120 * Replay.PHYSICS_TPS
	battle.enqueue_order([battle._team_units(0)[0].uid], Vector2(300, 300), -1)
	battle._run_player_delegated_ai()
	battle._report_campaign_result("Victory!")
	assert_eq(CampaignBattle.result["led"], "led by your general until you stepped in after 2 min")


func test_a_replay_waits_for_the_hand_over_in_its_recording() -> void:
	var battle: Node = await _battle()
	Replay.mode = Replay.Mode.PLAYBACK
	battle._hand_over_all()
	Replay.mode = Replay.Mode.IDLE
	assert_eq(OwnGeneral.led(battle._team_units(0)).size(), 0)


func test_the_player_commands_unless_he_chose_otherwise() -> void:
	var battle: Node = await _battle()
	assert_eq(OwnGeneral.led(battle._team_units(0)).size(), 0)


func test_the_choice_outlasts_a_battle() -> void:
	CampaignBattle.general_leads = true
	CampaignBattle.clear()
	assert_true(CampaignBattle.general_leads)


func test_clear_resets_the_holder() -> void:
	CampaignBattle.active = true
	CampaignBattle.pending = {"from": 0, "to": 1}
	CampaignBattle.result = {"attacker_won": true, "attacker": [], "defender": []}
	CampaignBattle.snapshot = {"turn": 4}
	CampaignBattle.clear()
	assert_false(CampaignBattle.active, "cleared active flag")
	assert_true(CampaignBattle.pending.is_empty(), "cleared pending clash")
	assert_true(CampaignBattle.result.is_empty(), "cleared result")
	assert_true(CampaignBattle.snapshot.is_empty(), "cleared snapshot")
