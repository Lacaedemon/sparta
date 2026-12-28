extends GutTest
## CampaignBattle: the campaign<->tactical-battle hand-off holder. The scene
## swap itself isn't unit-tested, but the holder's lifecycle is.

const CampaignBattle = preload("res://scripts/campaign/CampaignBattle.gd")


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
