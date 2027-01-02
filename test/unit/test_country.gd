extends GutTest
## A province's kind of country decides the ground a battle there is fought on (Country).

const BattleScene := preload("res://scenes/Battle.tscn")
const BattleScript := preload("res://scripts/Battle.gd")
const CampaignBattle := preload("res://scripts/campaign/CampaignBattle.gd")
const CampaignArmyRef := preload("res://scripts/campaign/CampaignArmy.gd")
const LINES := [300.0, 660.0]
const WIDE_LINES := [300.0, 1500.0]
const SEEDS := 40


func after_each() -> void:
	CampaignBattle.clear()
	get_tree().paused = false


func _types(patches: Array) -> Array:
	return patches.map(func(p: Dictionary) -> String: return p["type"])


func test_every_place_has_what_its_country_is_named_for() -> void:
	for s in range(SEEDS):
		assert_has(_types(Country.lay("woods", s, BattleScript.FIELD, LINES)), "forest", "woods %d" % s)
		assert_has(_types(Country.lay("marsh", s, BattleScript.FIELD, LINES)), "marsh", "marsh %d" % s)
		assert_false(Country.rises("hills", s, BattleScript.FIELD, LINES).is_empty(), "hills %d" % s)
		assert_true(Country.rises("woods", s, BattleScript.FIELD, LINES).is_empty(), "no hill in the woods %d" % s)
		var both: Array = _types(Country.lay("woods_and_marsh", s, BattleScript.FIELD, LINES))
		assert_true("forest" in both and "marsh" in both, "woods and marsh %d" % s)
	assert_eq(Country.lay("open", 1, BattleScript.FIELD, LINES), [], "open country has nothing in the way")


func test_patches_lie_between_the_lines_and_leave_a_way_through_the_hills() -> void:
	for lines in [LINES, WIDE_LINES]:
		for kind in Country.table()["countries"]:
			for s in range(SEEDS):
				var patches: Array = Country.lay(kind, s, BattleScript.FIELD, lines)
				var ground := Rect2(0.0, lines[0] + 80.0, 1600.0, lines[1] - lines[0] - 160.0)
				for p in patches:
					assert_true(ground.encloses(p["rect"]), "%s %d: %s" % [kind, s, p["rect"]])
				if kind == "hills":
					for a in patches:
						for b in patches:
							var ra: Rect2 = a["rect"]
							var rb: Rect2 = b["rect"]
							if rb.position.x > ra.end.x and rb.position.y < ra.end.y and ra.position.y < rb.end.y:
								assert_gte(rb.position.x - ra.end.x, 199.0, "10 m between two hills, seed %d" % s)


func test_a_place_keeps_its_ground_and_a_larger_field_only_shows_more_of_it() -> void:
	var s: int = Country.seed_of("Gallic War", 7)
	var first: Array = Country.lay("woods", s, BattleScript.FIELD, LINES)
	assert_eq(Country.lay("woods", s, BattleScript.FIELD, LINES), first, "the same woods each time")
	assert_ne(Country.lay("woods", Country.seed_of("Gallic War", 3), BattleScript.FIELD, LINES), first,
			"another province has its own")
	var wider: Array = Country.lay("woods", s, BattleScript.FIELD.grow_individual(960, 0, 960, 320), LINES)
	assert_gt(wider.size(), first.size(), "more woods on a wider field")
	for p in first:
		assert_has(wider, p, "and the same ones in the middle")


func test_hills_to_climb_are_no_steeper_than_the_table_says_and_clear_of_each_other() -> void:
	var rocks: int = 0
	for lines in [LINES, WIDE_LINES]:
		for s in range(SEEDS):
			var hills: Array[Rise] = Country.rises("hills", s, BattleScript.FIELD, lines)
			for a in hills:
				assert_between(a.steepest(), 0.14, 0.36, "seed %d" % s)
				for b in hills:
					assert_true(a == b or not a.rect.intersects(b.rect), "two apart, seed %d" % s)
			var patches: Array = Country.lay("hills", s, BattleScript.FIELD, lines)
			rocks += patches.size()
			for p in patches:
				for a in hills:
					var mid: Vector2 = p["rect"].get_center()
					assert_lt(a.height_at(mid), 1.0, "rock and hill have each their own cell, seed %d" % s)
	assert_gt(rocks, 0, "and rock that nobody can climb beside them")


func test_a_battle_in_the_hills_lays_them_and_its_replay_keeps_them() -> void:
	CampaignBattle.active = true
	CampaignBattle.pending = {"attacker": CampaignArmyRef.raise(3), "defender": CampaignArmyRef.raise(3),
			"country": "hills", "country_seed": 5}
	var battle: Node2D = BattleScene.instantiate()
	add_child_autofree(battle)
	var hills: Array[Rise] = Country.rises("hills", 5, battle.field, battle.spawn_line_ys)
	assert_eq(battle.rises.size(), hills.size())
	assert_eq(GroundField.active.rises.size(), hills.size(), "under the men's feet")
	var recorded: Dictionary = BattleMap.parse(Replay.map)
	assert_eq(recorded["rises"].size(), hills.size(), "the replay keeps them")
	assert_almost_eq(recorded["rises"][0].height, hills[0].height, 0.01, "as high")
	Replay.map = {}
	GroundField.active = null


func test_a_clash_over_a_wooded_province_is_fought_in_woods() -> void:
	CampaignBattle.active = true
	CampaignBattle.pending = {"attacker": CampaignArmyRef.raise(3), "defender": CampaignArmyRef.raise(3),
			"country": "woods", "country_seed": 12}
	var battle: Node2D = BattleScene.instantiate()
	add_child_autofree(battle)
	assert_eq(battle.country, "woods")
	assert_eq(battle.terrain, Country.lay("woods", 12, battle.field, battle.spawn_line_ys))
	assert_not_null(GroundField.active.standing, "with trunks standing in them")
	var recorded: Dictionary = BattleMap.parse(Replay.map)
	assert_eq(recorded["terrain"].size(), battle.terrain.size(), "the replay keeps the woods")


func test_a_battle_with_no_country_has_the_standard_ground() -> void:
	var battle: Node2D = BattleScene.instantiate()
	add_child_autofree(battle)
	assert_eq(battle.country, "")
	assert_eq(battle.terrain, BattleScript.TERRAIN)
	assert_eq(Country.display_name("nowhere"), "", "an unknown kind has no name")
