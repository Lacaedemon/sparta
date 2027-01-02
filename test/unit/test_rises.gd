extends GutTest
## Rises: hills men can climb. Their shape (Rise), the map block that lays them (BattleMap), what they
## cost a man and a block (WaterUnderfoot, Wading), and how they are drawn (RiseArt).

const WU: float = preload("res://scripts/WorldScale.gd").WU_PER_M

# 20 m from side to side and 30 m from back to front, 2 m high, with a level top.
const ENTRY := {"rect": [400, 200, 400, 600], "height_m": 2.0, "crown": 0.2}
const MIDDLE := Vector2(600, 500)

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	Replay.map = {}
	if is_instance_valid(_battle):
		_battle.free()
		await get_tree().physics_frame
	_battle = null
	GroundField.active = null


func _rise(changes: Dictionary = {}) -> Rise:
	return Rise.parse([ENTRY.merged(changes, true)])["rises"][0]


func _lay(entries: Array) -> void:
	GroundField.active = GroundField.new(GroundTypes.default_ground())
	GroundField.active.rises.assign(Rise.parse(entries)["rises"])


func test_it_swells_from_the_field_to_a_level_top() -> void:
	var r: Rise = _rise()
	assert_almost_eq(r.height_at(MIDDLE), 2.0 * WU, 0.001, "the top")
	assert_almost_eq(r.height_at(MIDDLE + Vector2(30, 0)), 2.0 * WU, 0.001, "level out to the crown's edge")
	assert_almost_eq(r.height_at(MIDDLE + Vector2(120, 0)), 1.0 * WU, 0.001, "half way down, half as high")
	assert_eq(r.height_at(MIDDLE + Vector2(200, 0)), 0.0, "the field at its foot")
	assert_eq(r.height_at(Vector2(410, 210)), 0.0, "and in the corners of its rect, outside the oval")
	for spot in [MIDDLE, MIDDLE + Vector2(30, 0), MIDDLE + Vector2(0, 300), Vector2(410, 210), Vector2(-50, 0)]:
		assert_eq(r.slope_at(spot), Vector2.ZERO, "level at %s" % spot)


func test_its_slope_is_the_slope_of_its_height() -> void:
	var r: Rise = _rise()
	for off in [Vector2(-120, 0), Vector2(90, 130), Vector2(-60, 200), Vector2(20, -210)]:
		var at: Vector2 = MIDDLE + off
		var measured := Vector2(r.height_at(at + Vector2(1, 0)) - r.height_at(at - Vector2(1, 0)),
				r.height_at(at + Vector2(0, 1)) - r.height_at(at - Vector2(0, 1))) * 0.5
		assert_almost_eq(r.slope_at(at), measured, Vector2(0.001, 0.001), "at %s" % off)
	assert_almost_eq(r.slope_at(MIDDLE - Vector2(120, 0)).length(), r.steepest(), 0.0001,
			"steepest half way down the short way")


func test_the_map_block_refuses_what_men_could_not_climb() -> void:
	for bad in [7, [7], [{"rect": [0, 0, 10], "height_m": 1.0}], [{"rect": [0, 0, 0, 10], "height_m": 1.0}],
			[{"rect": [0, 0, 100, 100]}], [ENTRY.merged({"height_m": 0.0}, true)],
			[ENTRY.merged({"crown": 1.0}, true)], [ENTRY.merged({"crown": "wide"}, true)],
			[ENTRY.merged({"height_m": 3.0}, true)], [ENTRY, ENTRY]]:
		assert_true(BattleMap.parse({"rises": bad}).has("error"), "%s is refused" % [bad])
	assert_eq(BattleMap.parse({"rises": [ENTRY]})["rises"].size(), 1, "one it can use is laid")
	assert_eq(Rise.parse([ENTRY, ENTRY.merged({"rect": [900, 200, 400, 600]}, true)])["rises"].size(), 2,
			"two that do not meet")


func test_slopes_add_up_and_a_river_keeps_its_own() -> void:
	var low: Dictionary = ENTRY.merged({"height_m": 0.5}, true)
	_lay([low, low])
	var at: Vector2 = MIDDLE - Vector2(120, 0)
	assert_almost_eq(GroundField.active.slope_at(at), _rise({"height_m": 0.5}).slope_at(at) * 2.0,
			Vector2(0.0001, 0.0001), "both together")
	GroundField.active.rivers.assign(RiverMap.parse([{"rect": [0, 400, 1000, 240], "flow": "x", "depth_m": 0.5,
			"bank_rise_m": 0.5, "bank_run_m": 1.5, "shelf_m": 4.0}])["rivers"])
	assert_eq(GroundField.active.slope_at(Vector2(480, 520)), Vector2.ZERO, "the bed of a river is level")
	assert_eq(WaterUnderfoot.wading(PackedVector2Array([at - Vector2(0, 150), Vector2(480, 520)])), 1,
			"a man on the hill is not in the river")


func test_a_man_pays_for_the_climb_and_not_for_the_way_down() -> void:
	_lay([ENTRY])
	var man: Dictionary = WaterUnderfoot.messenger(true)
	var at: Vector2 = MIDDLE - Vector2(120, 0)
	var grade: float = _rise().steepest()
	assert_almost_eq(WaterUnderfoot.pace_at(man, at, Vector2.RIGHT, 28.0), 1.0 / Wading.climb_cost(grade), 0.0001,
			"up it, by Minetti's cost")
	assert_eq(WaterUnderfoot.pace_at(man, at, Vector2.LEFT, 28.0), 1.0, "down it, as on the level")
	assert_eq(WaterUnderfoot.pace_at(man, at, Vector2.DOWN, 28.0), 1.0, "and along it")
	assert_lt(WaterUnderfoot.effort_share(man, at, Vector2(28, 0)), 0.5, "going as fast up it is over twice the work")
	GroundField.active.rises.clear()
	assert_eq(WaterUnderfoot.messenger(true), {}, "with no rise and no river nobody is weighed")


func test_a_block_over_the_rise_comes_in_after_one_beside_it() -> void:
	Replay.forced_seed = 5
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.terrain = []
	_battle.field = Rect2(0, 0, 1200, 900)
	_battle.rises.assign(Rise.parse([{"rect": [620, 180, 360, 300], "height_m": 1.0}])["rises"])
	_battle.scenario = [300, 800].map(func(x: int) -> Dictionary: return {"team": 0, "type": "Infantry",
			"x": x, "y": 120, "facing": [0, 1], "count": 24, "frontage": 6})
	add_child(_battle)
	await get_tree().physics_frame
	assert_eq(Rise.parse(Replay.map["rises"])["rises"].size(), 1, "a replay lays the same hill")
	assert_not_null(_battle._rise_texture, "and it is drawn")
	var units: Array = get_tree().get_nodes_in_group("units")
	units.sort_custom(func(a: Unit, b: Unit) -> bool: return a.position.x < b.position.x)
	for u: Unit in units:
		_battle.enqueue_order([u.uid], Vector2(u.position.x, 560), -1)
	var came: Array = [0, 0]
	var tick: int = 0
	while came.has(0) and tick < 2400:
		await get_tree().physics_frame
		tick += 1
		for i in range(2):
			if came[i] == 0 and units[i].position.y > 555.0:
				came[i] = tick
	assert_gt(came[0], 0, "the one on the level comes in")
	assert_gt(came[1], int(came[0] * 1.2), "the one over the hill later, but it comes in")


func test_the_side_that_faces_the_light_is_the_paler() -> void:
	var rises: Array[Rise] = [_rise()]
	var img: Image = RiseArt.image(rises)
	assert_eq(RiseArt.covers(rises), rises[0].rect, "the picture lies over the hill")
	var lit: Color = img.get_pixel(img.get_width() / 3, img.get_height() / 3)
	var dark: Color = img.get_pixel(img.get_width() * 2 / 3, img.get_height() * 2 / 3)
	assert_gt(lit.get_luminance(), dark.get_luminance(), "the light falls from the upper left")
	assert_eq(img.get_pixel(0, 0).a, 0.0, "and the level field shows through")
	assert_eq(RiseArt.covers([_rise(), _rise({"rect": [900, 0, 100, 900], "height_m": 0.1})] as Array[Rise]),
			Rect2(400, 0, 600, 900), "one picture over them all")


func test_a_replay_and_the_generals_brief_know_the_hill() -> void:
	var rises: Array[Rise] = [_rise()]
	assert_string_contains(GeneralsBrief.written(0, [], [], [], rises), "a hill men can climb, 2.0 m high", "told him")
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.rises = rises
	add_child(_battle)
	_battle.free()
	Replay.mode = Replay.Mode.PLAYBACK
	_battle = load("res://scenes/Battle.tscn").instantiate()
	add_child(_battle)
	assert_eq(_battle.rises.size(), 1, "played back")
	assert_eq(GroundField.active.slope_at(Vector2(480, 500)), rises[0].slope_at(Vector2(480, 500)), "with the same slope")
	Replay.reset()
