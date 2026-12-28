extends GutTest
## CampaignArmy: the arithmetic of a list of regiments.

const CampaignArmyRef = preload("res://scripts/campaign/CampaignArmy.gd")


func test_the_types_and_the_line_are_those_a_battle_deploys() -> void:
	var battle: Node = load("res://scripts/Battle.gd").new()
	var loadout: Array = battle._default_loadout()
	battle.free()
	assert_eq(CampaignArmyRef.LINE.size(), loadout.size())
	for i in range(loadout.size()):
		assert_eq(CampaignArmyRef.LINE[i], loadout[i]["name"])
		var raised: Dictionary = CampaignArmyRef.regiment(loadout[i]["name"])
		assert_eq(raised["count"], loadout[i]["soldiers"])
		assert_eq(raised["training"], loadout[i]["training"])
		assert_eq(raised["morale"], loadout[i].get("morale", CampaignArmyRef.FULL_MORALE))


func test_raising_goes_round_the_line() -> void:
	var types: Array = CampaignArmyRef.raise(7).map(func(r: Dictionary) -> String: return r["type"])
	assert_eq(types, ["Spearmen", "Infantry", "Archers", "Cavalry", "Cavalry", "Spearmen", "Infantry"])
	assert_eq(CampaignArmyRef.raise(0), [])


func test_strength_counts_full_regiments() -> void:
	assert_eq(CampaignArmyRef.strength(CampaignArmyRef.raise(6)), 6)
	var army: Array = [CampaignArmyRef.regiment("Infantry", 60), CampaignArmyRef.regiment("Cavalry", 20)]
	assert_almost_eq(CampaignArmyRef.weight(army), 0.75, 0.0001)
	assert_eq(CampaignArmyRef.men(army), 80)
	assert_eq(CampaignArmyRef.strength([CampaignArmyRef.regiment("Infantry", 1)]), 1, "one man is still an army")
	assert_eq(CampaignArmyRef.strength([]), 0)


func test_thinning_loses_no_regiment_while_any_share_is_left() -> void:
	var army: Array = [CampaignArmyRef.regiment("Infantry", 100), CampaignArmyRef.regiment("Cavalry", 1)]
	var counts: Array = CampaignArmyRef.thinned(army, 0.41).map(func(r: Dictionary) -> int: return r["count"])
	assert_eq(counts, [41, 1])
	assert_eq(CampaignArmyRef.thinned(army, 0.0), [])
	assert_eq(army[0]["count"], 100, "the army it is given stays as it was")


func test_hardening_nears_full_training_and_never_passes_it() -> void:
	assert_almost_eq(CampaignArmyRef.hardened(0.5), 0.55, 0.0001)
	assert_eq(CampaignArmyRef.hardened(1.0), 1.0)


func test_the_label_names_each_type_once() -> void:
	assert_eq(CampaignArmyRef.label(CampaignArmyRef.raise(5)),
			"1 Spearmen (140 men), 1 Infantry (120 men), 1 Archers (90 men), 2 Cavalry (160 men)")
	assert_eq(CampaignArmyRef.label([CampaignArmyRef.regiment("Archers", 30, 40.0), CampaignArmyRef.regiment("Archers", 10)]),
			"2 Archers (40 men), morale 55%", "and the morale of the average man")
	assert_eq(CampaignArmyRef.count_label(1), "1 man")
