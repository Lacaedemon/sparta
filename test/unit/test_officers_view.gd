extends GutTest
## Under fog, where orders travel by messenger, an officer of the enemy's acts on the foes he sees for
## himself and those his general's last word told him of (OfficersView).

const TICK_S := 1.0 / 60.0
const HIDDEN := 0
const LEFT := 1
const RIGHT := 2


func after_each() -> void:
	Settings.set_fog_of_war_session(false)
	Replay.reset()
	Replay.forced_seed = -1


func _spec(team: int, x: float, y: float) -> Dictionary:
	return {"team": team, "type": "Infantry", "x": x, "y": y, "count": 20}


## The enemy's units LEFT and RIGHT stand far apart, and a foe of theirs has come up before RIGHT alone.
## Their general, behind LEFT, had no word of him as the battle opened.
func _battle(by: String = "rider", fog: bool = true) -> Node:
	Settings.set_fog_of_war_session(fog)
	Replay.forced_seed = 1625
	var map: Dictionary = BattleMap.parse(
			{"field": [1800, 2400], "terrain": [], "orders": {"carried_by": by}})
	assert_false(map.has("error"), str(map.get("error", "")))
	var b: Node = load("res://scenes/Battle.tscn").instantiate()
	b.scenario = [_spec(0, 1500, 300), _spec(1, 300, 1900), _spec(1, 1500, 1900)]
	b.field = map["field"]
	b.terrain = map["terrain"]
	b.order_carriage = map["orders"]
	add_child_autofree(b)
	while b.current_tick() < 1:
		await get_tree().physics_frame
	b.set_physics_process(false)   # each test takes its own steps
	b.ai_doctrine = ""
	if b._dispatch != null:
		b._dispatch.posts[1] = Vector2(300, 2150)
	b.unit_by_uid(HIDDEN).position = Vector2(1500, 1700)
	return b


func _foe_of(b: Node, uid: int) -> int:
	var foe: Unit = b.unit_by_uid(uid).target_enemy
	return -1 if foe == null else foe.uid


func _carry(b: Node, seconds: float) -> void:
	for _i in range(int(seconds / TICK_S)):
		b._carry_orders(TICK_S)


func test_he_goes_at_a_foe_he_sees_and_not_at_one_only_his_friend_sees() -> void:
	var b: Node = await _battle()
	b._run_enemy_ai()
	assert_eq(_foe_of(b, RIGHT), HIDDEN, "he sees him")
	assert_eq(_foe_of(b, LEFT), -1, "nobody has told him")


func test_he_hears_of_the_foe_from_his_general() -> void:
	var b: Node = await _battle()
	b._run_enemy_ai()
	_carry(b, 8.0)   # the news rides to the general
	assert_true(b._word.told.has(HIDDEN), "setup: the general has been told")
	assert_false(b._officers_view.told[LEFT].has(HIDDEN))
	b._run_enemy_ai()
	_carry(b, 8.0)   # and his word to the officer
	assert_true(b._officers_view.told[LEFT].has(HIDDEN))
	assert_true(b._officers_view.on_the_way.is_empty())


func test_with_orders_at_once_or_no_fog_he_knows_all_his_side_sees() -> void:
	for with: Array in [["at_once", true], ["rider", false]]:
		var b: Node = await _battle(with[0], with[1])
		b._run_enemy_ai()
		assert_eq(_foe_of(b, LEFT), HIDDEN, str(with))
		b.free()


func test_when_the_fog_comes_back_on_he_starts_from_what_is_then_in_view() -> void:
	var b: Node = await _battle()
	b._run_enemy_ai()
	assert_false(b._officers_view.told[LEFT].has(HIDDEN), "setup: nobody has told him")
	Settings.set_fog_of_war_session(false)
	b._run_enemy_ai()
	Settings.set_fog_of_war_session(true)
	b._run_enemy_ai()
	assert_true(b._word.told.has(HIDDEN), "setup: the general starts from what is in view")
	assert_true(b._officers_view.told[LEFT].has(HIDDEN), "and so does his officer")
	b._officers_view.hear(LEFT, [])
	b._run_enemy_ai()
	assert_false(b._officers_view.told[LEFT].has(HIDDEN), "but only as it comes on")


func test_what_he_was_told_is_in_the_snapshot() -> void:
	var view := OfficersView.new()
	view.opened = true
	view.hear(LEFT, [HIDDEN])
	view.on_the_way[RIGHT] = true
	var again := OfficersView.new()
	again.apply_snapshot_dict(view.to_snapshot_dict())
	assert_eq(again.told, view.told)
	assert_eq(again.on_the_way, view.on_the_way)
	assert_true(again.opened)


func test_a_battle_put_back_keeps_what_each_officer_knows() -> void:
	var b: Node = await _battle()
	b._officers_view.hear(LEFT, [HIDDEN])
	var snap: Dictionary = b.capture_snapshot()
	b._officers_view.hear(LEFT, [])
	b.restore_snapshot(snap)
	assert_true(b._officers_view.told[LEFT].has(HIDDEN))
