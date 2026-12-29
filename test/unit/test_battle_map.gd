extends GutTest
## Per-battle map definitions: BattleMap's pure parse/serialize contract, and a live
## Battle rebuilding its battlefield from instance map data instead of the consts.
## The consts remain the DEFAULT map; these tests pin both halves of that split.

const CampaignArmyRef = preload("res://scripts/campaign/CampaignArmy.gd")
const CampaignBattle = preload("res://scripts/campaign/CampaignBattle.gd")


# CampaignBattle is a process-wide static holder; the campaign-clash tests below set
# it, so clear it around every test so a clash can't leak into another test's battle.
func before_each() -> void:
	CampaignBattle.clear()


func after_each() -> void:
	CampaignBattle.clear()


# --- parse ---------------------------------------------------------------------

func test_parse_reads_field_terrain_and_spawn_lines() -> void:
	var out: Dictionary = BattleMap.parse({
		"field": [800, 1600],
		"terrain": [
			{"rect": [100, 400, 200, 300], "type": "hill", "kind": "block"},
			{"rect": [500, 400, 200, 300], "type": "forest", "kind": "slow", "speed": 0.5},
		],
		"spawn_lines": [200, 1400],
		"sight_scale": 450.0,
	})
	assert_eq(out.get("field"), Rect2(0, 0, 800, 1600), "field parses to an origin rect")
	assert_eq((out.get("terrain") as Array).size(), 2, "both patches parse")
	assert_eq(out["terrain"][0]["rect"], Rect2(100, 400, 200, 300), "block rect parses")
	assert_eq(str(out["terrain"][1]["kind"]), "slow", "slow kind carries through")
	assert_almost_eq(float(out["terrain"][1]["speed"]), 0.5, 0.001, "slow speed carries through")
	assert_eq(out.get("spawn_lines"), [200.0, 1400.0], "spawn lines parse as floats")
	assert_almost_eq(float(out.get("sight_scale")), 450.0, 0.001, "sight_scale parses as float")


func test_parse_keeps_absent_keys_absent_so_defaults_survive() -> void:
	var out: Dictionary = BattleMap.parse({"field": [640, 640]})
	assert_true(out.has("field"), "the supplied key parses")
	assert_false(out.has("terrain"), "an absent terrain key stays absent (keep the default)")
	assert_false(out.has("spawn_lines"), "an absent spawn_lines key stays absent")
	assert_false(out.has("sight_scale"), "an absent sight_scale key stays absent")


func test_parse_rejects_malformed_blocks_with_named_errors() -> void:
	# Map geometry decides WHAT battle runs, so a bad block must fail loudly --
	# never degrade to a plausible-looking battle on the wrong battlefield.
	assert_true(BattleMap.parse({"field": [0, 100]}).has("error"), "zero width is an error")
	assert_true(BattleMap.parse({"field": [100]}).has("error"), "a one-element field is an error")
	assert_true(BattleMap.parse({"terrain": "hill"}).has("error"), "non-array terrain is an error")
	assert_true(BattleMap.parse({"terrain": [{"rect": [1, 2, 3]}]}).has("error"),
			"a three-element rect is an error")
	assert_true(BattleMap.parse({"terrain": [{"rect": [0, 0, 10, 10], "kind": "swamp"}]}).has("error"),
			"an unknown patch kind is an error")
	assert_true(BattleMap.parse({"terrain": [{"rect": [0, 0, 10, 10], "kind": "slow"}]}).has("error"),
			"a slow patch without a speed is an error")
	assert_true(BattleMap.parse({"spawn_lines": [100]}).has("error"),
			"a one-element spawn_lines is an error")
	assert_true(
			BattleMap.parse({"sight_scale": -10.0}).has("error"),
			"negative sight_scale is an error")
	assert_true(
			BattleMap.parse({"sight_scale": 0.0}).has("error"),
			"zero sight_scale is an error")
	assert_true(
			BattleMap.parse({"sight_scale": "far"}).has("error"),
			"non-numeric sight_scale is an error")
	assert_true(
			BattleMap.parse({"sight_scale": INF}).has("error"),
			"infinite sight_scale is an error")
	assert_true(
			BattleMap.parse({"fog_of_war": "yes"}).has("error"),
			"non-boolean fog_of_war is an error")
	assert_true(
			BattleMap.parse({"terrain": [{"rect": [0, 0, 10, 10], "kind": "block", "sight": "fogged"}]}).has("error"),
			"an unknown patch sight value is an error")



func test_serialize_round_trips_through_parse() -> void:
	var terrain: Array = [
		{"rect": Rect2(100, 400, 200, 300), "type": "hill", "kind": "block"},
		{"rect": Rect2(500, 400, 200, 300), "type": "forest", "kind": "slow", "speed": 0.5},
	]
	var blob: Dictionary = BattleMap.serialize(
			Rect2(0, 0, 800, 1600), terrain, [200.0, 1400.0], 450.0, true)
	var back: Dictionary = BattleMap.parse(blob)
	assert_false(back.has("error"), "a serialized map parses clean")
	assert_eq(back["field"], Rect2(0, 0, 800, 1600), "field survives the round trip")
	assert_eq(back["terrain"][0]["rect"], terrain[0]["rect"], "block rect survives")
	assert_almost_eq(float(back["terrain"][1]["speed"]), 0.5, 0.001, "slow speed survives")
	assert_eq(back["spawn_lines"], [200.0, 1400.0], "spawn lines survive")
	assert_almost_eq(float(back["sight_scale"]), 450.0, 0.001, "sight_scale survives round trip")
	assert_true(bool(back["fog_of_war"]), "fog_of_war survives round trip")
	var blob_default: Dictionary = BattleMap.serialize(
			Rect2(0, 0, 800, 1600), terrain, [200.0, 1400.0])
	assert_false(blob_default.has("sight_scale"), "unset sight_scale is omitted from serialized map")
	assert_false(blob_default.has("fog_of_war"), "unset fog_of_war is omitted from serialized map")


func test_differs_from_default_detects_each_axis_and_accepts_the_default() -> void:
	var d_field := Rect2(0, 0, 1600, 1200)
	var d_terrain: Array = [{"rect": Rect2(1, 1, 2, 2), "type": "hill", "kind": "block"}]
	var d_spawn: Array = [300.0, 880.0]
	assert_false(BattleMap.differs_from_default(d_field, d_terrain.duplicate(true), d_spawn.duplicate(),
			d_field, d_terrain, d_spawn), "the default map does not differ from itself")
	assert_true(BattleMap.differs_from_default(Rect2(0, 0, 800, 800), d_terrain, d_spawn,
			d_field, d_terrain, d_spawn), "a different field differs")
	assert_true(BattleMap.differs_from_default(d_field, [], d_spawn,
			d_field, d_terrain, d_spawn), "different terrain differs")
	assert_true(BattleMap.differs_from_default(d_field, d_terrain, [300.0, 700.0],
			d_field, d_terrain, d_spawn), "different spawn lines differ")
	assert_true(BattleMap.differs_from_default(d_field, d_terrain, d_spawn,
			d_field, d_terrain, d_spawn, 450.0), "a custom sight_scale differs from default")
	assert_false(BattleMap.differs_from_default(d_field, d_terrain, d_spawn,
			d_field, d_terrain, d_spawn, -1.0), "unset sight_scale does not differ")
	assert_true(BattleMap.differs_from_default(d_field, d_terrain, d_spawn,
			d_field, d_terrain, d_spawn, -1.0, true), "fog_of_war on differs from default")
	assert_false(BattleMap.differs_from_default(d_field, d_terrain, d_spawn,
			d_field, d_terrain, d_spawn, -1.0, false), "fog_of_war off does not differ")



# --- a live battle rebuilds the battlefield from instance map data ----------------

func _spawn_battle_with(field: Rect2, terrain: Array, spawn_lines: Array) -> Node:
	var scene := load("res://scenes/Battle.tscn") as PackedScene
	var battle: Node = scene.instantiate()
	battle.field = field
	battle.terrain = terrain
	battle.spawn_line_ys = spawn_lines
	add_child_autofree(battle)
	return battle


func test_battle_defaults_run_on_the_default_map() -> void:
	var scene := load("res://scenes/Battle.tscn") as PackedScene
	var battle: Node = scene.instantiate()
	assert_eq(battle.field, battle.FIELD, "the instance field defaults to the const map")
	assert_eq(battle.terrain, battle.TERRAIN, "the instance terrain defaults to the const map")
	assert_eq(battle.spawn_line_ys, battle.SPAWN_LINE_YS, "spawn lines default to the const map")
	battle.free()


func test_custom_field_sizes_the_routing_grid_camera_and_rout_margin() -> void:
	var small := Rect2(0, 0, 640, 640)
	var battle: Node = _spawn_battle_with(small, [], [100.0, 540.0])
	assert_eq(battle.field_with_margin, small.grow(battle.ROUT_MARGIN),
			"the rout margin tracks the live field, not the default const")
	assert_not_null(PathField.active, "a routing grid was built")
	assert_false(PathField.active.find_path(Vector2(50, 50), Vector2(600, 600)).is_empty(),
			"the routing grid spans the custom field (a route across it exists)")


func test_custom_terrain_blocks_routing_on_the_custom_map() -> void:
	var wall: Array = [{"rect": Rect2(300, 0, 64, 560), "type": "hill", "kind": "block"}]
	var battle: Node = _spawn_battle_with(Rect2(0, 0, 640, 640), wall, [100.0, 540.0])
	assert_true(battle != null, "battle spawned")
	assert_ne(PathField.active.next_step(Vector2(50, 50), Vector2(600, 50)), Vector2(600, 50),
			"the custom wall forces a detour on the live routing grid")


func test_parse_reads_a_patch_ground_and_rejects_an_unknown_one() -> void:
	var out: Dictionary = BattleMap.parse({"terrain": [
		{"rect": [0, 0, 100, 100], "type": "marsh", "kind": "slow", "speed": 1.0,
		"ground": "swampy_bog"},
	]})
	assert_eq(str(out["terrain"][0]["ground"]), "swampy_bog", "the ground key carries through")
	var bad: Dictionary = BattleMap.parse({"terrain": [
		{"rect": [0, 0, 100, 100], "kind": "slow", "speed": 1.0, "ground": "lava"},
	]})
	assert_true(bad.has("error"), "an unknown ground type fails the map loudly")
	var not_text: Dictionary = BattleMap.parse({"terrain": [
		{"rect": [0, 0, 100, 100], "kind": "slow", "speed": 1.0, "ground": 3},
	]})
	assert_true(not_text.has("error"), "a non-string ground fails the map loudly")


func test_serialize_round_trips_a_patch_ground_and_omits_it_when_absent() -> void:
	var terrain: Array = [
		{"rect": Rect2(0, 0, 100, 100), "type": "marsh", "kind": "slow", "speed": 1.0,
		"ground": "swampy_bog"},
		{"rect": Rect2(200, 0, 100, 100), "type": "hill", "kind": "block"},
	]
	var ser: Dictionary = BattleMap.serialize(Rect2(0, 0, 800, 800), terrain, [100.0, 700.0])
	assert_eq(str(ser["terrain"][0]["ground"]), "swampy_bog", "a set ground is recorded")
	assert_false((ser["terrain"][1] as Dictionary).has("ground"),
			"a patch with no ground records none, so default-map replays keep their shape")
	var back: Dictionary = BattleMap.parse(ser)
	assert_eq(str(back["terrain"][0]["ground"]), "swampy_bog", "and parses back")


func test_differs_from_default_detects_a_ground_override() -> void:
	var battle_script: GDScript = load("res://scripts/Battle.gd")
	var base: Array = battle_script.TERRAIN
	var changed: Array = base.duplicate(true)
	changed[0]["ground"] = "swampy_bog"
	assert_true(BattleMap.differs_from_default(battle_script.FIELD, changed,
			battle_script.SPAWN_LINE_YS, battle_script.FIELD, base, battle_script.SPAWN_LINE_YS),
			"a patch whose ground changed is a different map")
	assert_false(BattleMap.differs_from_default(battle_script.FIELD, base,
			battle_script.SPAWN_LINE_YS, battle_script.FIELD, base, battle_script.SPAWN_LINE_YS),
			"the default map is still the default map")


func test_battle_publishes_and_releases_its_ground_field() -> void:
	var marsh: Array = [{"rect": Rect2(300, 200, 100, 100), "type": "marsh", "kind": "slow",
			"speed": 1.0, "ground": "swampy_bog"}]
	var battle: Node = _spawn_battle_with(Rect2(0, 0, 640, 640), marsh, [100.0, 540.0])
	assert_not_null(GroundField.active, "the live battle publishes its ground")
	assert_eq(str(GroundField.active.ground_at(Vector2(350, 250))["id"]), "swampy_bog",
			"a man in the patch stands on its ground")
	assert_eq(str(GroundField.active.ground_at(Vector2(50, 50))["id"]), "open",
			"a man on the open field stands on open ground")
	assert_almost_eq(PathField.active.speed_at(Vector2(350, 250)), 1.0 / sqrt(1.8), 0.0001,
			"and makes what that ground leaves him of his pace, though the patch names no speed of its own")
	remove_child(battle)  # leaves the tree (_exit_tree); autofree still frees it
	assert_null(GroundField.active, "a battle leaving the tree releases its ground")


func test_custom_spawn_lines_place_the_default_armies() -> void:
	var battle: Node = _spawn_battle_with(Rect2(0, 0, 1600, 1600), [], [250.0, 1350.0])
	var top_ys: Array = []
	var bottom_ys: Array = []
	for node in get_tree().get_nodes_in_group("units"):
		var u: Unit = node as Unit
		if u == null:
			continue
		if u.team == 0:
			top_ys.append(_front_y(u))
		else:
			bottom_ys.append(_front_y(u))
	assert_gt(top_ys.size(), 0, "team 0 spawned")
	assert_gt(bottom_ys.size(), 0, "team 1 spawned")
	for y in top_ys:
		assert_almost_eq(float(y), 250.0, 0.001, "team 0's front rank stands on the custom attacker line")
	for y in bottom_ys:
		assert_almost_eq(float(y), 1350.0, 0.001, "team 1's front rank stands on the custom defender line")


func test_non_default_map_is_published_to_the_replay_and_restored_on_playback() -> void:
	var custom_terrain: Array = [{"rect": Rect2(100, 700, 300, 200), "type": "hill", "kind": "block"}]
	var battle: Node = _spawn_battle_with(Rect2(0, 0, 900, 1500), custom_terrain, [200.0, 1300.0])
	assert_true(battle != null, "battle spawned")
	assert_false(Replay.map.is_empty(), "a non-default map is published to the recording")
	var restored: Dictionary = BattleMap.parse(Replay.map)
	assert_false(restored.has("error"), "the published map parses clean")
	assert_eq(restored["field"], Rect2(0, 0, 900, 1500), "the published field matches the live one")
	assert_eq(restored["spawn_lines"], [200.0, 1300.0], "the published spawn lines match")
	assert_almost_eq(float(restored.get("sight_scale", -1.0)), Unit.DEFAULT_SIGHT_SCALE, 0.001,
			"a published map carries the default sight scale it ran at")


func test_playback_restores_the_recorded_map_before_rebuilding_the_battlefield() -> void:
	# Arm playback by hand: seed + a recorded map block, no orders. Battle._ready
	# must apply the map before any consumer (camera, routing grid, spawns) runs.
	var old_mode: int = Replay.mode
	var old_map: Dictionary = Replay.map
	Replay.mode = Replay.Mode.PLAYBACK
	Replay.seed_value = 424242
	Replay.rng.seed = Replay.seed_value
	Replay.map = BattleMap.serialize(Rect2(0, 0, 700, 900),
			[{"rect": Rect2(100, 400, 200, 100), "type": "hill", "kind": "block"}],
			[150.0, 750.0])
	var scene := load("res://scenes/Battle.tscn") as PackedScene
	var battle: Node = scene.instantiate()
	add_child_autofree(battle)
	assert_eq(battle.field, Rect2(0, 0, 700, 900), "playback rebuilds the recorded field")
	assert_eq((battle.terrain as Array).size(), 1, "playback rebuilds the recorded terrain")
	assert_eq(battle.spawn_line_ys, [150.0, 750.0], "playback rebuilds the recorded spawn lines")
	assert_eq(battle.field_with_margin, Rect2(0, 0, 700, 900).grow(battle.ROUT_MARGIN),
			"the rout margin tracks the restored field")
	assert_almost_eq(battle.sight_scale, 0.25 * 700.0, 0.001,
			"a recorded map without a sight scale replays at the old quarter-short-side sight")
	Replay.mode = old_mode
	Replay.map = old_map


func test_playback_with_a_bad_map_block_warns_and_keeps_the_default_map() -> void:
	# A hand-edited replay with a corrupt map block must not silently run a
	# plausible-looking battle on the wrong battlefield: it warns and falls back
	# to the default map (the seed/orders still replay, just on default ground).
	var old_mode: int = Replay.mode
	var old_map: Dictionary = Replay.map
	Replay.mode = Replay.Mode.PLAYBACK
	Replay.seed_value = 424242
	Replay.rng.seed = Replay.seed_value
	Replay.map = {"field": [0, -5]}
	var scene := load("res://scenes/Battle.tscn") as PackedScene
	var battle: Node = scene.instantiate()
	add_child_autofree(battle)
	assert_eq(battle.field, battle.FIELD, "a corrupt map block falls back to the default field")
	assert_eq(battle.terrain, battle.TERRAIN, "and the default terrain")
	Replay.mode = old_mode
	Replay.map = old_map


func test_default_map_publishes_no_replay_map_block() -> void:
	var scene := load("res://scenes/Battle.tscn") as PackedScene
	var battle: Node = scene.instantiate()
	add_child_autofree(battle)
	assert_true(Replay.map.is_empty(),
			"a default-map battle records no map block, keeping the pre-map replay shape")


# --- deployment gap: a metre-authored line gap re-derives the map ------------------

func test_with_line_gap_at_the_default_gap_reproduces_the_default_map() -> void:
	var d_field := Rect2(0, 0, 1600, 1200)
	var d_spawn: Array = [300.0, 880.0]
	var out: Dictionary = BattleMap.with_line_gap(580.0, d_field, d_spawn)
	assert_eq(out["field"], d_field, "the default gap leaves the field alone")
	assert_eq(out["spawn_lines"], d_spawn, "and the spawn lines alone")


func test_with_line_gap_moves_the_defender_line_and_grows_the_field() -> void:
	var out: Dictionary = BattleMap.with_line_gap(1200.0, Rect2(0, 0, 1600, 1200), [300.0, 880.0])
	assert_eq(out["spawn_lines"], [300.0, 1500.0], "team 0 stays; team 1 sits the gap below it")
	assert_eq(out["field"], Rect2(0, 0, 1600, 1820),
			"the field grows downward so team 1 keeps its 320 wu of ground behind the line")
	var narrow: Dictionary = BattleMap.with_line_gap(400.0, Rect2(0, 0, 1600, 1200), [300.0, 880.0])
	assert_eq(narrow["spawn_lines"], [300.0, 700.0], "a narrower gap pulls team 1 forward")
	assert_eq(narrow["field"], Rect2(0, 0, 1600, 1020), "and shrinks the field by the same rule")


func test_deployment_gap_m_moves_the_spawn_lines_with_the_parameter() -> void:
	var scene := load("res://scenes/Battle.tscn") as PackedScene
	var battle: Node = scene.instantiate()
	battle.deployment_gap_m = 60.0
	add_child_autofree(battle)
	assert_eq(battle.spawn_line_ys, [300.0, 1500.0], "60 m = 1200 wu below team 0's line")
	assert_eq(battle.field, Rect2(0, -960, 1600, 3520), "the live field grew with the gap")
	assert_eq(battle.field_with_margin, Rect2(0, -960, 1600, 3520).grow(battle.ROUT_MARGIN),
			"the rout margin tracks the widened field")
	var team_0_ys: Array = []
	var team_1_ys: Array = []
	for node in get_tree().get_nodes_in_group("units"):
		var u: Unit = node as Unit
		if u == null:
			continue
		if u.team == 0:
			team_0_ys.append(_front_y(u))
		else:
			team_1_ys.append(_front_y(u))
	assert_gt(team_0_ys.size(), 0, "team 0 spawned")
	assert_gt(team_1_ys.size(), 0, "team 1 spawned")
	for y in team_0_ys:
		assert_almost_eq(float(y), 300.0, 0.001, "team 0's front rank stays on the default line")
	for y in team_1_ys:
		assert_almost_eq(float(y), 1500.0, 0.001, "team 1's front rank stands on the moved line")
	assert_false(Replay.map.is_empty(), "the widened map is published to the recording")
	assert_eq(BattleMap.parse(Replay.map)["spawn_lines"], [300.0, 1500.0],
			"so a replay rebuilds the same deployment")


func test_deployment_gap_m_unset_keeps_the_default_map() -> void:
	var scene := load("res://scenes/Battle.tscn") as PackedScene
	var battle: Node = scene.instantiate()
	assert_almost_eq(battle.deployment_gap_m, -1.0, 0.001, "unset by default")
	add_child_autofree(battle)
	assert_eq(battle.spawn_line_ys, battle.SPAWN_LINE_YS, "the default battle is unchanged")
	assert_eq(battle.field, battle.FIELD, "and so is its field")
	assert_true(Replay.map.is_empty(), "and it still records no map block")


func test_campaign_clash_deployment_gap_widens_the_battle() -> void:
	# The clash record's deployment_gap_m (the defended province's own value) fills
	# Battle.deployment_gap_m, so the campaign path and the direct-parameter path
	# above produce the same geometry.
	CampaignBattle.active = true
	CampaignBattle.pending = {"attacker": CampaignArmyRef.raise(3), "defender": CampaignArmyRef.raise(3), "deployment_gap_m": 45.0}
	var scene := load("res://scenes/Battle.tscn") as PackedScene
	var battle: Node = scene.instantiate()
	add_child_autofree(battle)
	assert_almost_eq(battle.deployment_gap_m, 45.0, 0.001, "the clash's gap fills the battle's field")
	assert_eq(battle.spawn_line_ys, [300.0, 1200.0], "45 m = 900 wu below team 0's line")
	assert_eq(battle.field, Rect2(0, -960, 1600, 3220), "and the field grew with it")


func test_campaign_clash_without_a_gap_keeps_the_default_lines() -> void:
	CampaignBattle.active = true
	CampaignBattle.pending = {"attacker": CampaignArmyRef.raise(3), "defender": CampaignArmyRef.raise(3)}
	var scene := load("res://scenes/Battle.tscn") as PackedScene
	var battle: Node = scene.instantiate()
	add_child_autofree(battle)
	assert_eq(battle.spawn_line_ys, battle.SPAWN_LINE_YS,
			"a clash that declares nothing opens at the default gap")
	assert_eq(battle.field, battle.FIELD, "on the default field")


# --- parse_line_gap_m: the rule both data boundaries share -------------------------

func test_parse_line_gap_m_accepts_a_positive_finite_number() -> void:
	assert_almost_eq(BattleMap.parse_line_gap_m(60)["gap_m"], 60.0, 0.001, "an int carries through as metres")
	assert_almost_eq(BattleMap.parse_line_gap_m(45.5)["gap_m"], 45.5, 0.001, "a float carries through")


func test_parse_line_gap_m_rejects_non_numeric_non_positive_and_non_finite_values() -> void:
	# NAN and INF are floats that pass a plain sign test, so they are listed by name.
	for bad in ["wide", null, [], {}, 0, -29.0, INF, -INF, NAN]:
		assert_true(BattleMap.parse_line_gap_m(bad).has("error"), "rejected: %s" % [bad])


func test_playback_restores_custom_sight_scale_from_recorded_map() -> void:
	var old_mode: int = Replay.mode
	var old_map: Dictionary = Replay.map
	Replay.mode = Replay.Mode.PLAYBACK
	Replay.seed_value = 42
	Replay.rng.seed = Replay.seed_value
	Replay.map = BattleMap.serialize(Rect2(0, 0, 800, 600), [], [100.0, 500.0], 450.0)
	var scene := load("res://scenes/Battle.tscn") as PackedScene
	var battle: Node = scene.instantiate()
	add_child_autofree(battle)
	assert_almost_eq(battle.sight_scale, 450.0, 0.001, "playback restores recorded sight_scale")
	var foot: Unit = battle.get_tree().get_nodes_in_group("units")[0] as Unit
	assert_almost_eq(foot.sight_range, 450.0 * foot.sight_multiplier(), 0.001,
			"spawned units size sight_range from the restored scale")
	Replay.mode = old_mode
	Replay.map = old_map


func test_recording_custom_sight_scale_publishes_to_replay_map() -> void:
	var old_mode: int = Replay.mode
	var old_map: Dictionary = Replay.map
	Replay.mode = Replay.Mode.RECORD
	var scene := load("res://scenes/Battle.tscn") as PackedScene
	var battle: Node = scene.instantiate()
	battle.sight_scale = 450.0
	add_child_autofree(battle)
	assert_false(Replay.map.is_empty(), "custom sight_scale publishes map to recording")
	assert_almost_eq(float(Replay.map.get("sight_scale", 0.0)), 450.0, 0.001,
			"published map carries custom sight_scale")
	Replay.mode = old_mode
	Replay.map = old_map


func test_playback_restores_fog_of_war_from_recorded_map() -> void:
	var old_mode: int = Replay.mode
	var old_map: Dictionary = Replay.map
	var prev_fog: bool = Settings.fog_of_war
	Settings.set_fog_of_war_session(false)
	Replay.mode = Replay.Mode.PLAYBACK
	Replay.seed_value = 42
	Replay.rng.seed = Replay.seed_value
	Replay.map = BattleMap.serialize(Rect2(0, 0, 800, 600), [], [100.0, 500.0], -1.0, true)
	var scene := load("res://scenes/Battle.tscn") as PackedScene
	var battle: Node = scene.instantiate()
	add_child_autofree(battle)
	assert_true(battle.is_fog_active(), "playback restores recorded fog_of_war even when live setting is off")
	assert_almost_eq(battle.rout_margin, battle.ROUT_MARGIN, 0.001,
			"rout_margin stays at ROUT_MARGIN under recorded fog")
	Replay.mode = old_mode
	Replay.map = old_map
	Settings.set_fog_of_war_session(prev_fog)


func test_recording_fog_publishes_to_replay_map() -> void:
	var old_mode: int = Replay.mode
	var old_map: Dictionary = Replay.map
	var prev_fog: bool = Settings.fog_of_war
	Settings.set_fog_of_war_session(true)
	Replay.mode = Replay.Mode.RECORD
	var scene := load("res://scenes/Battle.tscn") as PackedScene
	var battle: Node = scene.instantiate()
	add_child_autofree(battle)
	assert_false(Replay.map.is_empty(), "fog of war on publishes map to recording")
	assert_true(bool(Replay.map.get("fog_of_war", false)),
			"published map carries fog_of_war: true")
	Replay.mode = old_mode
	Replay.map = old_map
	Settings.set_fog_of_war_session(prev_fog)


func test_parse_terrain_sight_axis_and_defaults() -> void:
	var out: Dictionary = BattleMap.parse({
		"terrain": [
			{"rect": [0, 0, 100, 100], "type": "hill", "kind": "block"},
			{"rect": [100, 0, 100, 100], "type": "forest", "kind": "slow", "speed": 0.5},
			{"rect": [200, 0, 100, 100], "type": "wall", "kind": "block", "sight": "clear"},
			{"rect": [300, 0, 100, 100], "type": "brush", "kind": "slow", "speed": 0.8, "sight": "block"},
		],
	})
	var patches: Array = out["terrain"]
	assert_eq(patches[0]["sight"], "block", "block kind defaults to sight: block")
	assert_eq(patches[1]["sight"], "screen", "slow kind defaults to sight: screen")
	assert_eq(patches[2]["sight"], "clear", "explicit sight: clear is parsed")
	assert_eq(patches[3]["sight"], "block", "explicit sight: block override is parsed")


func test_serialize_terrain_sight_axis_omits_default_and_keeps_overrides() -> void:
	var terrain: Array = [
		{"rect": Rect2(0, 0, 100, 100), "type": "hill", "kind": "block", "sight": "block"},
		{"rect": Rect2(100, 0, 100, 100), "type": "forest", "kind": "slow", "speed": 0.5, "sight": "screen"},
		{"rect": Rect2(200, 0, 100, 100), "type": "wall", "kind": "block", "sight": "screen"},
	]
	var blob: Dictionary = BattleMap.serialize(Rect2(0, 0, 800, 600), terrain, [100.0, 500.0])
	assert_false(blob["terrain"][0].has("sight"), "default block sight is omitted from serialized map")
	assert_false(blob["terrain"][1].has("sight"), "default slow sight is omitted from serialized map")
	assert_eq(blob["terrain"][2].get("sight"), "screen", "custom sight override is serialized")
	var back: Dictionary = BattleMap.parse(blob)
	assert_eq(back["terrain"][0]["sight"], "block", "default block sight restores on parse")
	assert_eq(back["terrain"][1]["sight"], "screen", "default slow sight restores on parse")
	assert_eq(back["terrain"][2]["sight"], "screen", "custom sight override restores on parse")


func test_differs_from_default_detects_sight_axis_override() -> void:
	var d_field := Rect2(0, 0, 1600, 1200)
	var d_terrain: Array = [{"rect": Rect2(1, 1, 2, 2), "type": "hill", "kind": "block", "sight": "block"}]
	var custom_terrain: Array = [{"rect": Rect2(1, 1, 2, 2), "type": "hill", "kind": "block", "sight": "clear"}]
	var d_spawn: Array = [300.0, 880.0]
	assert_true(BattleMap.differs_from_default(d_field, custom_terrain, d_spawn,
			d_field, d_terrain, d_spawn), "custom sight differs from default map")


func test_parse_terrain_screen_factor_validation_and_storage() -> void:
	var valid: Dictionary = BattleMap.parse({
		"terrain": [
			{"rect": [0, 0, 100, 100], "type": "forest", "kind": "slow", "speed": 0.5, "screen_factor": 0.25},
		],
	})
	assert_false(valid.has("error"), "valid screen_factor parses without error")
	var patches: Array = valid["terrain"]
	assert_almost_eq(float(patches[0]["screen_factor"]), 0.25, 0.001, "custom screen_factor is stored")

	var invalid_neg: Dictionary = BattleMap.parse({
		"terrain": [
			{"rect": [0, 0, 100, 100], "type": "forest", "kind": "slow", "speed": 0.5, "screen_factor": 0.0},
		],
	})
	assert_true(invalid_neg.has("error"), "screen_factor <= 0 is rejected")

	var invalid_large: Dictionary = BattleMap.parse({
		"terrain": [
			{"rect": [0, 0, 100, 100], "type": "forest", "kind": "slow", "speed": 0.5, "screen_factor": 1.5},
		],
	})
	assert_true(invalid_large.has("error"), "screen_factor > 1 is rejected")


func test_serialize_terrain_screen_factor_omits_default_and_keeps_overrides() -> void:
	var terrain: Array = [
		{"rect": Rect2(0, 0, 100, 100), "type": "forest", "kind": "slow", "speed": 0.5, "sight": "screen", "screen_factor": 0.5},
		{"rect": Rect2(100, 0, 100, 100), "type": "forest", "kind": "slow", "speed": 0.5, "sight": "screen", "screen_factor": 0.25},
	]
	var blob: Dictionary = BattleMap.serialize(Rect2(0, 0, 800, 600), terrain, [100.0, 500.0])
	assert_false(blob["terrain"][0].has("screen_factor"), "default 0.5 screen_factor is omitted")
	assert_almost_eq(float(blob["terrain"][1].get("screen_factor")), 0.25, 0.001, "custom screen_factor is serialized")
	var back: Dictionary = BattleMap.parse(blob)
	assert_almost_eq(float(back["terrain"][1]["screen_factor"]), 0.25, 0.001, "custom screen_factor survives round-trip")



func test_parse_and_serialize_carry_a_field_origin() -> void:
	# A field grown behind team 0's line has a negative top edge; the four-element form
	# keeps it, and a zero origin still serializes to the two-element form.
	var out: Dictionary = BattleMap.parse({"field": [0, -720, 1600, 2440]})
	assert_eq(out.get("field"), Rect2(0, -720, 1600, 2440), "[x, y, w, h] keeps the origin")
	var back: Dictionary = BattleMap.parse(BattleMap.serialize(Rect2(0, -720, 1600, 2440), [], [300.0, 660.0]))
	assert_eq(back["field"], Rect2(0, -720, 1600, 2440), "an off-origin field survives the round trip")
	assert_eq(BattleMap.serialize(Rect2(0, 0, 800, 600), [], [1.0, 2.0])["field"], [800.0, 600.0],
			"a zero-origin field keeps the two-element form")
	assert_true(BattleMap.parse({"field": [0, 0, 0, 100]}).has("error"), "zero width is an error in the four-element form")
	assert_true(BattleMap.parse({"field": [0, 0, 100]}).has("error"), "a three-element field is an error")


## The y of a line-spawned unit's front rank: the slot farthest along its facing.
func _front_y(u: Unit) -> float:
	var front: float = -INF
	for p in u.soldier_world_slots(u.soldiers):
		front = maxf(front, p.y * u.facing.y)
	return front * u.facing.y
