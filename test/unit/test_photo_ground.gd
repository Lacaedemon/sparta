extends GutTest
## PhotoGround and GroundPaint: which paint each patch gets, where the shader's maps put it, and the setting that
## chooses between the photographs and the plain colours.

const GROUND := Rect2(-100, -100, 600, 400)

var _photo_ground_was: bool


func before_each() -> void:
	_photo_ground_was = Settings.photo_ground


func after_each() -> void:
	Settings.photo_ground = _photo_ground_was


func _patch(rect: Rect2, ground: String) -> Dictionary:
	return {"rect": rect, "type": "x", "kind": "slow", "speed": 0.5, "ground": ground}


func _pixel(map: Image, pos: Vector2) -> Color:
	return map.get_pixelv(Vector2i((pos - GROUND.position) * GroundPaint.MAP_TEXELS))


func test_every_ground_type_has_a_paint_but_those_that_show_as_grass() -> void:
	for id in GroundTypes.table()["types"]:
		var paint: String = GroundPaint.paint_of(_patch(Rect2(), id))
		if id in ["open", "boulders"]:
			assert_eq(paint, "", "%s is plain grass" % id)
		else:
			assert_true(GroundPaint.CHANNELS.has(paint), "%s has a paint the shader knows" % id)


func test_ground_nobody_can_enter_is_rock_and_an_old_maps_forest_is_wood() -> void:
	assert_eq(GroundPaint.paint_of({"rect": Rect2(), "type": "hill", "kind": "block"}), "rock")
	assert_eq(GroundPaint.paint_of({"rect": Rect2(), "type": "forest", "kind": "slow", "speed": 0.6}), "wood")


func test_the_maps_lay_each_paint_in_its_patch_and_nowhere_else() -> void:
	var mud := Rect2(0, 0, 100, 80)
	var brush := Rect2(200, 0, 100, 80)
	var none: Array[River] = []
	var maps: Array[Image] = GroundPaint.maps(GROUND, [_patch(mud, "swampy_bog"), _patch(brush, "light_brush")], none)
	assert_eq(_pixel(maps[0], mud.get_center()), Color(0, 0, 1, 0), "mud in the first map's blue")
	assert_eq(_pixel(maps[1], brush.get_center()), Color(0, 0, 1, 0), "brush in the second map's blue")
	assert_eq(_pixel(maps[0], brush.get_center()), Color(0, 0, 0, 0), "no mud in the brush")
	assert_eq(_pixel(maps[0], Vector2(150, 40)), Color(0, 0, 0, 0), "grass between them")


func test_the_later_of_two_overlapping_patches_wins() -> void:
	var none: Array[River] = []
	var maps: Array[Image] = GroundPaint.maps(GROUND,
			[_patch(Rect2(0, 0, 100, 100), "light_brush"), _patch(Rect2(50, 0, 100, 100), "loose_sand")], none)
	assert_eq(_pixel(maps[0], Vector2(76, 50)), Color(0, 0, 0, 1), "sand where both lie")
	assert_eq(_pixel(maps[1], Vector2(76, 50)), Color(0, 0, 0, 0), "and no brush under it")


func test_a_narrow_track_shows_and_a_patch_is_painted_to_its_far_edge() -> void:
	var none: Array[River] = []
	var maps: Array[Image] = GroundPaint.maps(GROUND,
			[_patch(Rect2(0, 0, 3, 100), "dirt_road"), _patch(Rect2(103, 0, 100, 100), "swampy_bog")], none)
	assert_eq(_pixel(maps[1], Vector2(1, 50)).a, 1.0, "a track narrower than a texel")
	assert_eq(_pixel(maps[0], Vector2(201, 50)).b, 1.0, "the bog, up to its far edge")
	assert_eq(_pixel(maps[0], Vector2(206, 50)).b, 0.0, "and not beyond")


func test_a_river_is_laid_with_its_depth_and_its_ford_is_shallow() -> void:
	var parsed: Dictionary = BattleMap.parse({"rivers": [{"rect": [0, 0, 400, 240], "flow": "x", "depth_m": 1.2,
			"bank_rise_m": 0.3, "bank_run_m": 1.0, "shelf_m": 3.0, "fords": [{"from": 200, "to": 300, "depth_m": 0.4}]}]})
	assert_false(parsed.has("error"), str(parsed.get("error", "")))
	var rivers: Array[River] = parsed["rivers"]
	var map: Image = GroundPaint.maps(GROUND, [], rivers)[1]
	var mid := Vector2(102, 122)
	var in_ford := Vector2(250, 122)
	var deep: Color = _pixel(map, mid)
	var ford: Color = _pixel(map, in_ford)
	assert_eq(deep.r, 1.0, "the river is in the map")
	assert_almost_eq(deep.g, rivers[0].depth_at(mid) / GroundPaint.DEEPEST, 0.01, "as deep as the river is there")
	assert_almost_eq(ford.g, rivers[0].depth_at(in_ford) / GroundPaint.DEEPEST, 0.01, "and at the ford")
	assert_lt(ford.g, deep.g * 0.5, "the ford is the shallower")
	assert_eq(_pixel(map, Vector2(102, 270)).r, 0.0, "dry ground beside it")


func test_the_picture_is_sharp_or_there_is_none() -> void:
	assert_eq(PhotoGround.picture_size(Vector2(1000, 600)), Vector2i(2000, 1200), "two texels to a world unit")
	assert_eq(PhotoGround.picture_size(Vector2(3200, 1600)), Vector2i(4096, 2048), "held to the widest picture")
	assert_eq(PhotoGround.picture_size(Vector2(8000, 1600)), Vector2i.ZERO, "none for a field it would blur")


func test_the_finished_picture_takes_the_shaders_place() -> void:
	var holder := Node2D.new()
	add_child_autofree(holder)
	var none: Array[River] = []
	var ground: PhotoGround = PhotoGround.under(holder, Rect2(0, 0, 100, 100), GROUND, [], none)
	assert_not_null(ground.material, "the shader paints at first")
	ground._hang(null)
	assert_not_null(ground.material, "no picture, so the shader goes on")
	ground._hang(Image.create(8, 8, false, Image.FORMAT_RGBA8))
	assert_null(ground.material, "the picture needs no shader")
	assert_true(ground._picture.get_image().has_mipmaps(), "and does not shimmer from far off")


func test_the_setting_swaps_the_ground_in_a_running_battle() -> void:
	Settings.photo_ground = false
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.drill_mode = true
	add_child_autofree(battle)
	await get_tree().physics_frame
	assert_null(battle._photo_ground, "nothing is painted while the setting is off")
	Settings.photo_ground = true
	assert_true(battle._photo_ground.visible, "turning it on lays the photographs")
	Settings.photo_ground = false
	assert_false(battle._photo_ground.visible, "turning it off brings the plain colours back")


func test_a_field_of_its_own_size_is_painted_out_to_its_margin() -> void:
	Settings.photo_ground = true
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.drill_mode = true
	battle.field = Rect2(-1000, -1500, 4000, 4000)
	add_child_autofree(battle)
	assert_eq(battle._photo_ground._ground, battle.field_with_margin, "as far as a routed man may run")
	assert_true(battle.field_with_margin.encloses(battle.field), "which is past the field's edge")
	assert_eq(battle._photo_ground.material.get_shader_parameter("playable_to"), battle.field.end)


func test_the_menu_entry_turns_the_photographs_off_and_on() -> void:
	var hud: Node = load("res://scripts/HUD.gd").new()
	add_child_autofree(hud)
	Settings.photo_ground = true
	hud._on_menu_id(hud.MENU_PHOTO_GROUND)
	assert_false(Settings.photo_ground, "the plain colours")
	hud._on_menu_id(hud.MENU_PHOTO_GROUND)
	assert_true(Settings.photo_ground, "and the photographs again")


func test_the_easel_is_taken_down_once_the_ground_is_painted() -> void:
	var holder := Node2D.new()
	add_child_autofree(holder)
	var none: Array[River] = []
	var ground: PhotoGround = PhotoGround.under(holder, Rect2(0, 0, 100, 100), GROUND, [], none)
	ground._paint_once(Vector2i(8, 8))
	assert_eq(ground.get_child_count(), 1, "the easel, off screen")
	assert_eq(ground.get_child(0).size, Vector2i(8, 8))
	RenderingServer.frame_post_draw.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_eq(ground.get_child_count(), 0, "gone after the frame is drawn")
	assert_engine_error("\"t\" is null")   # a headless run has no picture to take
	assert_not_null(ground.material, "so the shader goes on")
