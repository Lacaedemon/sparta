extends GutTest
## The ground-type table (data/ground_types.json via GroundTypes) and the ground
## field a battle builds from its terrain (GroundField). Pins the shipped values to
## their measured sources, the strict parse, the legacy mapping that keeps older
## maps loading, and the lookup's last-patch-wins precedence.

const WorldScaleRef = preload("res://scripts/WorldScale.gd")


func _valid_raw() -> Dictionary:
	return {
		"default": "open",
		"types": {
			"open": {"terrain_factor": 1.0, "water_depth_m": 0.0,
					"obstacle_spacing_m": 0.0, "obstacle_diameter_m": 0.0, "foot_friction": 1.0},
			"ford": {"terrain_factor": 1.1, "water_depth_m": 0.5,
					"obstacle_spacing_m": 2.0, "obstacle_diameter_m": 0.5, "foot_friction": 0.8},
		},
		"legacy_patch_types": {"forest": "ford"},
	}


# --- the shipped table ----------------------------------------------------------

func test_shipped_table_parses_and_defaults_to_open_ground() -> void:
	var parsed: Dictionary = GroundTable.load_table(GroundTypes.TABLE_PATH)
	assert_false(parsed.has("error"), "the shipped table parses: %s" % parsed.get("error", ""))
	assert_eq(str(GroundTypes.default_ground()["id"]), "open", "the open field is open ground")
	assert_eq(float(GroundTypes.default_ground()["terrain_factor"]), 1.0,
			"open ground is the Pandolf baseline, so it costs nothing extra")


func test_shipped_terrain_factors_are_the_pandolf_measured_values() -> void:
	var expected: Dictionary = {
		"dirt_road": 1.1, "light_brush": 1.2, "heavy_brush": 1.5,
		"swampy_bog": 1.8, "loose_sand": 2.1,
	}
	for id in expected:
		assert_true(GroundTypes.has_ground(id), "%s is in the table" % id)
		assert_almost_eq(float(GroundTypes.ground(id)["terrain_factor"]), float(expected[id]),
				0.0001, "%s carries Soule and Goldman's measured factor" % id)


func test_every_shipped_type_is_dry_firm_ground_for_now() -> void:
	# Water and footing arrive with their own terrain steps; until then every shipped
	# type must carry the values that change nothing. Only woods and boulder fields
	# have anything standing on them.
	for id in GroundTypes.table()["types"]:
		var g: Dictionary = GroundTypes.ground(id)
		assert_eq(float(g["water_depth"]), 0.0, "%s has no standing water" % id)
		assert_eq(float(g["obstacle_spacing"]) > 0.0, id in ["woods", "boulders"], "%s: what stands on it" % id)
		assert_eq(float(g["foot_friction"]), 1.0, "%s keeps today's footing" % id)


# --- parse ----------------------------------------------------------------------

func test_parse_converts_metres_to_world_units_once() -> void:
	var parsed: Dictionary = GroundTable.parse_table(_valid_raw())
	var ford: Dictionary = parsed["types"]["ford"]
	assert_eq(float(ford["water_depth"]), 0.5 * WorldScaleRef.WU_PER_M, "depth in world units")
	assert_eq(float(ford["obstacle_spacing"]), 2.0 * WorldScaleRef.WU_PER_M,
			"obstacle spacing in world units")
	assert_eq(float(ford["obstacle_diameter"]), 0.5 * WorldScaleRef.WU_PER_M, "and their breadth")
	assert_almost_eq(float(ford["foot_friction"]), 0.8, 0.0001, "friction is dimensionless")
	assert_eq(str(ford["id"]), "ford", "the record knows its own id")
	assert_eq(str(ford["name"]), "ford", "a missing display name falls back to the id")


func test_parse_rejects_bad_tables_with_named_errors() -> void:
	var cases: Array = []
	var no_types: Dictionary = _valid_raw()
	no_types.erase("types")
	cases.append(no_types)
	var missing_key: Dictionary = _valid_raw()
	missing_key["types"]["ford"].erase("water_depth_m")
	cases.append(missing_key)
	var negative: Dictionary = _valid_raw()
	negative["types"]["ford"]["foot_friction"] = -0.1
	cases.append(negative)
	var zero_factor: Dictionary = _valid_raw()
	zero_factor["types"]["ford"]["terrain_factor"] = 0.0
	cases.append(zero_factor)
	var not_a_number: Dictionary = _valid_raw()
	not_a_number["types"]["ford"]["terrain_factor"] = "1.5"
	cases.append(not_a_number)
	var bad_default: Dictionary = _valid_raw()
	bad_default["default"] = "marsh"
	cases.append(bad_default)
	var bad_legacy: Dictionary = _valid_raw()
	bad_legacy["legacy_patch_types"] = {"forest": "marsh"}
	cases.append(bad_legacy)
	var type_not_object: Dictionary = _valid_raw()
	type_not_object["types"]["ford"] = 1.5
	cases.append(type_not_object)
	var legacy_not_object: Dictionary = _valid_raw()
	legacy_not_object["legacy_patch_types"] = ["forest"]
	cases.append(legacy_not_object)
	for raw in cases:
		var out: Dictionary = GroundTable.parse_table(raw)
		assert_true(out.has("error"), "a bad table is rejected: %s" % str(raw))


func test_load_table_rejects_a_missing_or_malformed_file() -> void:
	var missing: Dictionary = GroundTable.load_table("user://no_such_ground_table.json")
	assert_true(missing.has("error"), "a missing file is an error")
	var cases := {"not json {": "invalid JSON", "[1, 2]": "JSON object"}
	var path := "user://ground_table_under_test.json"
	for text in cases:
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_string(text)
		f.close()
		var out: Dictionary = GroundTable.load_table(path)
		assert_string_contains(str(out.get("error", "")), cases[text],
				"a malformed file names its problem: %s" % text)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


# --- which ground a patch stands for -------------------------------------------

func test_for_patch_prefers_the_patch_s_own_ground() -> void:
	var g: Dictionary = GroundTypes.for_patch(
			{"rect": Rect2(0, 0, 10, 10), "type": "forest", "kind": "slow", "speed": 0.6,
			"ground": "swampy_bog"})
	assert_eq(str(g["id"]), "swampy_bog", "an explicit ground beats the legacy mapping")


func test_for_patch_maps_a_legacy_forest_to_heavy_brush() -> void:
	var g: Dictionary = GroundTypes.for_patch(
			{"rect": Rect2(0, 0, 10, 10), "type": "forest", "kind": "slow", "speed": 0.6})
	assert_eq(str(g["id"]), "heavy_brush", "a pre-ground forest patch reads as heavy brush")


func test_for_patch_gives_an_unknown_slow_patch_the_default_ground() -> void:
	var g: Dictionary = GroundTypes.for_patch(
			{"rect": Rect2(0, 0, 10, 10), "type": "scree", "kind": "slow", "speed": 0.8})
	assert_eq(str(g["id"]), "open", "an unmapped slow patch falls back to the default ground")


func test_for_patch_leaves_out_an_impassable_patch() -> void:
	assert_true(GroundTypes.for_patch(
			{"rect": Rect2(0, 0, 10, 10), "type": "hill", "kind": "block"}).is_empty(),
			"no man stands on impassable rock, so it carries no ground")


# --- the ground field -------------------------------------------------------------

func test_ground_at_is_the_default_where_no_patch_lies() -> void:
	var field := GroundField.new(GroundTypes.ground("open"))
	field.add_rect(Rect2(100, 100, 50, 50), GroundTypes.ground("heavy_brush"))
	assert_eq(str(field.ground_at(Vector2(10, 10))["id"]), "open", "outside every patch")
	assert_eq(str(field.ground_at(Vector2(120, 120))["id"]), "heavy_brush", "inside the patch")


func test_ground_at_lets_the_last_patch_win_like_speed_zones() -> void:
	var field := GroundField.new(GroundTypes.ground("open"))
	field.add_rect(Rect2(0, 0, 100, 100), GroundTypes.ground("light_brush"))
	field.add_rect(Rect2(50, 50, 100, 100), GroundTypes.ground("loose_sand"))
	assert_eq(str(field.ground_at(Vector2(25, 25))["id"]), "light_brush", "first patch alone")
	assert_eq(str(field.ground_at(Vector2(75, 75))["id"]), "loose_sand",
			"where patches overlap the later one wins, as PathField.speed_at does")
	var paths := PathField.new(Rect2(0, 0, 200, 200))
	paths.set_speed_rect(Rect2(0, 0, 100, 100), 0.8)
	paths.set_speed_rect(Rect2(50, 50, 100, 100), 0.5)
	assert_eq(paths.speed_at(Vector2(75, 75)), 0.5,
			"the speed zone and the ground agree on which patch owns the overlap")


func test_ground_at_uses_half_open_rects_like_path_field() -> void:
	var field := GroundField.new(GroundTypes.ground("open"))
	field.add_rect(Rect2(0, 0, 100, 100), GroundTypes.ground("swampy_bog"))
	assert_eq(str(field.ground_at(Vector2(0, 0))["id"]), "swampy_bog", "the near edge is in")
	assert_eq(str(field.ground_at(Vector2(100, 50))["id"]), "open", "the far edge is out")


func test_from_terrain_reads_the_default_battle_map() -> void:
	var battle_script: GDScript = load("res://scripts/Battle.gd")
	var terrain: Array = battle_script.TERRAIN
	var field := GroundField.from_terrain(terrain)
	assert_eq(field.patch_count(), 1, "the forest lays ground; the impassable hill does not")
	var forest_centre: Vector2 = (terrain[0]["rect"] as Rect2).get_center()
	assert_eq(str(field.ground_at(forest_centre)["id"]), "woods",
			"the default map's forest is old woods, trunks and all")


func test_ground_leaves_a_man_the_pace_the_same_effort_gives() -> void:
	assert_eq(GroundTypes.pace_share(GroundTypes.ground("open")), 1.0, "all of it on open ground")
	assert_almost_eq(GroundTypes.pace_share(GroundTypes.ground("swampy_bog")), 1.0 / sqrt(1.8), 0.0001,
			"less in a bog, by the root of what it costs")
	assert_almost_eq(GroundTypes.pace_on({"kind": "slow", "speed": 1.0, "ground": "loose_sand"}),
			1.0 / sqrt(2.1), 0.0001, "a patch that only names its ground slows by it")
	assert_eq(GroundTypes.pace_on({"kind": "slow", "speed": 0.6, "type": "forest"}), 0.6,
			"a map that slows a man more has its way")


func _three_men() -> Unit:
	var u: Unit = autofree(Unit.new())
	u._sim_soldier_pos = PackedVector2Array([Vector2(50, 50), Vector2(150, 50), Vector2(250, 50)])
	return u


func test_he_works_as_hard_as_at_a_jog_or_as_his_block_where_that_is_quicker() -> void:
	var u: Unit = _three_men()
	assert_eq(OwnGround.pace(u, 0.5), u.jog_speed * 0.5, "at a jog's effort while the block stands")
	u._current_speed = u.move_speed
	assert_eq(OwnGround.pace(u, 0.5), u.move_speed * 0.5, "at a sprint's while it sprints")
	assert_eq(OwnGround.pace(u, 0.5, u.move_speed * 2.0), u.move_speed, "at his own where he has one")


func test_each_man_reads_the_ground_under_his_own_feet() -> void:
	var u: Unit = _three_men()
	var was: PathField = PathField.active
	PathField.active = PathField.new(Rect2(0, 0, 640, 640))
	PathField.active.set_speed_rect(Rect2(0, 300, 640, 100), 0.5)
	assert_true(OwnGround.shares(u, 3).is_empty(), "nobody stands on it yet")
	PathField.active.set_speed_rect(Rect2(100, 0, 100, 100), 0.5)
	assert_eq(OwnGround.shares(u, 3), PackedFloat32Array([1.0, 0.5, 1.0]), "one man of the three does")
	PathField.active = null
	assert_true(OwnGround.shares(u, 3).is_empty(), "with no field all ground is firm")
	PathField.active = was
