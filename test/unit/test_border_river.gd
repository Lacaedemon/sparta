extends GutTest
## A river between two campaign provinces: who attacks over it fights for its fords (BorderRiver).

const BattleScene := preload("res://scenes/Battle.tscn")
const BattleScript := preload("res://scripts/Battle.gd")
const CampaignBattle := preload("res://scripts/campaign/CampaignBattle.gd")
const CampaignArmyRef := preload("res://scripts/campaign/CampaignArmy.gd")
const LINES := [300.0, 1180.0]
const SEEDS := 40
const ALONG := [[0, 0], [10, 10]]


func after_each() -> void:
	CampaignBattle.clear()
	Replay.map = {}
	GroundField.active = null
	get_tree().paused = false


func _river(own := {}) -> Dictionary:
	var rivers: Array = [{"name": "Garonne", "between": [[1, 2]], "course": ALONG}.merged(own)]
	return BorderRiver.between(rivers, 2, 1)


func _laid(place_seed: int, field := BattleScript.FIELD) -> River:
	return RiverMap.parse([BorderRiver.entry(_river(), place_seed, field, LINES)])["rivers"][0]


func test_a_river_is_found_from_either_bank_with_every_figure() -> void:
	var river: Dictionary = _river({"depth_m": 1.3})
	assert_eq(river["depth_m"], 1.3, "its own figure")
	assert_eq(river["width_m"], BorderRiver.figures()["width_m"], "the rest from the table")
	assert_eq(BorderRiver.between([river], 1, 3), {}, "no river on another border")
	assert_almost_eq(BorderRiver.gap_m(river), 44.0, 0.001, "12 m of river and 16 m on each side")
	assert_eq(BorderRiver.seed_of("Gallic War", 1, 2), BorderRiver.seed_of("Gallic War", 2, 1), "one river, one seed")


func test_it_flows_midway_over_the_whole_field_with_two_fords_at_least() -> void:
	for s in range(SEEDS):
		var river: River = _laid(s)
		assert_almost_eq(river.rect.get_center().y, 740.0, 0.51, "midway, seed %d" % s)
		assert_eq(river.rect.position.x, BattleScript.FIELD.position.x)
		assert_eq(river.rect.size.x, BattleScript.FIELD.size.x)
		assert_gte(river.fords.size(), 2, "seed %d" % s)
		for ford in river.fords:
			assert_between(ford["depth"], 8.0, 16.0, "40 to 80 cm deep, seed %d" % s)
			assert_true(ford["from"] >= river.rect.position.x and ford["to"] <= river.rect.end.x, "seed %d" % s)


func test_it_keeps_its_fords_and_a_wider_field_only_shows_more() -> void:
	var near: River = _laid(7)
	assert_eq(_laid(7).fords, near.fords)
	assert_ne(_laid(8).fords, near.fords, "another stretch has its own")
	var wide: River = _laid(7, BattleScript.FIELD.grow_individual(960, 0, 960, 0))
	assert_gt(wide.fords.size(), near.fords.size())
	for ford in near.fords:
		assert_has(wide.fords, ford)


func test_each_bank_has_its_own_country_and_the_water_has_none() -> void:
	for s in range(SEEDS):
		var river: River = _laid(s)
		for kind in ["woods", "hills"]:
			var ground: Dictionary = BorderRiver.country_by([river], kind, s, BattleScript.FIELD, LINES)
			assert_false(ground["terrain"].is_empty() and ground["rises"].is_empty(), "%s %d" % [kind, s])
			for patch in ground["terrain"]:
				assert_false(river.rect.intersects(patch["rect"]), "%s %d" % [kind, s])
			for rise in ground["rises"]:
				assert_false(river.rect.intersects(rise.rect), "%s %d" % [kind, s])


func test_a_clash_over_a_river_is_fought_across_it_and_its_replay_keeps_it() -> void:
	CampaignBattle.active = true
	CampaignBattle.pending = {"attacker": CampaignArmyRef.raise(3), "defender": CampaignArmyRef.raise(3),
			"river": _river(), "river_seed": 5, "deployment_gap_m": BorderRiver.gap_m(_river())}
	var battle: Node2D = BattleScene.instantiate()
	add_child_autofree(battle)
	assert_eq(battle.rivers.size(), 1)
	var water: Rect2 = battle.rivers[0].rect
	assert_almost_eq(battle.spawn_line_ys[1] - battle.spawn_line_ys[0], 880.0, 0.01, "44 m apart")
	assert_almost_eq(water.position.y - battle.spawn_line_ys[0], 320.0, 0.51, "16 m from the water")
	assert_eq(battle.terrain, [], "none of the standard battlefield's rock")
	for u: Unit in battle.get_tree().get_nodes_in_group("units"):
		assert_false(water.has_point(u.position), "%s stands on dry ground" % u.name)
	assert_eq(BattleMap.parse(Replay.map)["rivers"][0].fords, battle.rivers[0].fords, "the replay keeps the fords")


func test_a_map_with_a_river_in_the_wrong_place_is_refused() -> void:
	var next_to := {1: [2], 2: [1], 3: []}
	var good := {"name": "Rhine", "between": [[1, 2]], "course": ALONG}
	assert_eq(BorderRiver.error_in([good], next_to), "")
	assert_ne(BorderRiver.error_in({}, next_to), "", "not a list")
	for bad in [{"name": 3}, {"between": 1}, {"between": [[1, 3]]}, {"between": [[1]]}, {"course": [[0, 0]]},
			{"course": [[0, 0], "b"]}, {"width_m": 2.0}]:
		assert_ne(BorderRiver.error_in([bad.merged(good)], next_to), "", str(bad))
