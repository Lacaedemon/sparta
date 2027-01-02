extends GutTest
## The player as an officer under his own general (YourCommand): he commands a wing or the centre, and asks the
## general for the others.

const CampaignBattle = preload("res://scripts/campaign/CampaignBattle.gd")


func after_each() -> void:
	Replay.forced_seed = -1
	Replay.mode = Replay.Mode.IDLE
	CampaignBattle.clear()
	CampaignBattle.general_leads = false
	get_tree().paused = false


## Five regiments in line, facing down, against `foes` of foot who stand still a long way off.
func _battle(part: int, foes: Array, carried_by: String = "at_once") -> Node:
	Replay.forced_seed = 642001
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.all_teams_control = true
	battle.your_part = part
	battle.scenario = [200, 500, 800, 1100, 1400].map(func(x: int) -> Dictionary:
		return {"team": 0, "type": "Infantry", "x": x, "y": 300, "count": 24, "facing": [0, 1]}) + foes
	battle.terrain = [] as Array[Dictionary]
	battle.order_carriage = BattleMap.parse({"terrain": [], "orders": {"carried_by": carried_by}})["orders"]
	add_child_autofree(battle)
	await get_tree().process_frame   # he takes his place once the field is set
	return battle


func _foe(x: float, count: int, y: float = 1100.0) -> Dictionary:
	return {"team": 1, "type": "Spearmen", "x": x, "y": y, "count": count, "facing": [0, -1]}


func _xs(units: Array) -> Array:
	var xs: Array = units.map(func(u: Unit) -> int: return roundi(u.position.x))
	xs.sort()
	return xs


func _led(battle: Node) -> Array:
	return _xs(OwnGeneral.led(battle._team_units(0)))


func _at(battle: Node, x: int) -> Unit:
	return battle._team_units(0).filter(func(u: Unit) -> bool: return roundi(u.position.x) == x)[0]


func _flash(battle: Node) -> String:
	return battle._hud._flash_label.text


func test_each_part_of_the_line_as_its_men_see_left_and_right() -> void:
	var battle: Node = await _battle(YourCommand.Part.ALL, [_foe(800, 20)])
	var army: Array = battle._team_units(0)
	assert_eq(_led(battle), [], "the player commands them all")
	assert_eq(_xs(YourCommand.of(army, YourCommand.Part.ALL)), [200, 500, 800, 1100, 1400])
	assert_eq(_xs(YourCommand.of(army, YourCommand.Part.RIGHT)), [200, 500], "they face down the screen")
	assert_eq(_xs(YourCommand.of(army, YourCommand.Part.CENTRE)), [800])
	assert_eq(_xs(YourCommand.of(army, YourCommand.Part.LEFT)), [1100, 1400])
	var two: Array = [_at(battle, 200), _at(battle, 800)]
	assert_eq(_xs(YourCommand.of(two, YourCommand.Part.CENTRE)), [200], "two have no centre of their own")
	assert_eq(_xs(YourCommand.of([two[0]], YourCommand.Part.LEFT)), [200], "one is his whatever he chose")


func test_his_general_leads_the_rest_and_orders_to_his_own_units_go_out() -> void:
	var battle: Node = await _battle(YourCommand.Part.LEFT, [_foe(800, 20)])
	assert_eq(_led(battle), [200, 500, 800])
	assert_eq(_flash(battle), "You command the left wing. Your general leads the rest.")
	battle.enqueue_order([_at(battle, 1400).uid], Vector2(1400, 700), -1)
	assert_false(_at(battle, 1400).orders.is_empty())
	assert_eq(_led(battle), [200, 500, 800], "and he keeps his")


func test_the_general_keeps_a_unit_he_needs_and_no_record_is_made_of_the_order() -> void:
	var battle: Node = await _battle(YourCommand.Part.LEFT, [_foe(300, 60), _foe(700, 60)])
	var asked: Unit = _at(battle, 500)
	battle._pending_orders.clear()
	battle.enqueue_order([asked.uid], Vector2(500, 600), -1)
	battle.enqueue_order([asked.uid], Vector2(500, 600), battle.ORDER_APPEND_WAYPOINT)
	assert_true(battle._pending_orders.is_empty())
	assert_true(battle.your_command.answers_to_him(asked))
	assert_eq(_flash(battle), "Your general keeps %s: he needs it where it stands" % asked.unit_name)
	battle.enqueue_order([asked.uid, _at(battle, 1100).uid], Vector2(800, 700), -1,
			battle.OrderMode.NORMAL, battle.GroupAttackMode.FOCUSED, -1, false, 0, false, [asked.uid, _at(battle, 1100).uid])
	assert_eq(battle._pending_orders.size(), 1)
	assert_eq(battle._pending_orders[0]["units"], [_at(battle, 1100).uid], "the player's own man goes alone")
	assert_eq(battle._pending_orders[0]["abreast"], [_at(battle, 1100).uid])


func test_the_general_lends_one_he_can_spare_and_then_no_more() -> void:
	var battle: Node = await _battle(YourCommand.Part.LEFT, [_foe(300, 40)])
	battle.enqueue_order([_at(battle, 800).uid], Vector2(1200, 600), -1)
	assert_eq(_led(battle), [200, 500], "48 men are enough against 40")
	assert_eq(_flash(battle), "Your general lends you %s" % _at(battle, 800).unit_name)
	battle.enqueue_order([_at(battle, 500).uid], Vector2(1200, 600), -1)
	assert_eq(_led(battle), [200, 500], "24 would not be")
	battle.enqueue_order([_at(battle, 800).uid], Vector2(1300, 600), -1)
	assert_eq(_led(battle), [200, 500], "the one he lent stays the player's")


func test_a_bolder_general_lends_more() -> void:
	var battle: Node = await _battle(YourCommand.Part.LEFT, [_foe(300, 40)])
	battle.your_command.least_odds = 0.5
	battle.enqueue_order([_at(battle, 800).uid, _at(battle, 500).uid], Vector2(1200, 600), -1)
	assert_eq(_led(battle), [200], "24 men are enough against 40 for him")


func test_he_lends_his_reserve_but_not_one_that_fights() -> void:
	var battle: Node = await _battle(YourCommand.Part.LEFT, [_foe(300, 60), _foe(700, 60)])
	var unit: Unit = _at(battle, 500)
	var rest: Array = [_at(battle, 200), _at(battle, 800)]
	var foes: Array = battle._team_units(1)
	var yours: Array = [_at(battle, 1100), _at(battle, 1400)]
	assert_eq(YourCommand.refusal(unit, rest, yours, [], foes), "he needs it where it stands")
	assert_eq(YourCommand.refusal(unit, rest, yours, [], foes, 0.25), "", "a bolder general spares it")
	assert_eq(YourCommand.refusal(unit, rest, yours, [unit], foes), "")
	unit.state = Unit.State.FIGHTING
	assert_eq(YourCommand.refusal(unit, rest, yours, [], []), "it is fighting")


func test_a_wing_handed_to_the_general_comes_back_without_asking() -> void:
	var battle: Node = await _battle(YourCommand.Part.LEFT, [_foe(300, 60), _foe(1200, 60)])
	var own: Unit = _at(battle, 1100)
	battle.enqueue_delegation([own.uid], OwnGeneral.GROUP)
	assert_true(own.is_delegated())
	battle.enqueue_order([own.uid], Vector2(1100, 600), -1)
	assert_false(own.is_delegated(), "it was the player's from the start")


func test_a_box_picks_only_the_players_own_and_a_click_any() -> void:
	var battle: Node = await _battle(YourCommand.Part.RIGHT, [_foe(800, 60)])
	var hand: Node = battle.get_node("SelectionManager")
	hand._drag_start = Vector2(0, 0)
	hand._drag_cur = Vector2(1700, 600)
	hand._finish_selection()
	assert_eq(_xs(hand._selected), [200, 500])
	hand._clear_selection()
	hand._select_same_type(_at(battle, 200))
	assert_eq(_xs(hand._selected), [200, 500], "a double click keeps to them too")
	hand._drag_start = Vector2(800, 300)
	hand._drag_cur = Vector2(800, 300)
	hand._finish_selection()
	assert_eq(_xs(hand._selected), [800])


func test_the_players_trumpet_calls_none_of_the_generals_units() -> void:
	var battle: Node = await _battle(YourCommand.Part.LEFT, [_foe(300, 60), _foe(700, 60)], "trumpet_to_all")
	var foe: Unit = battle._team_units(1)[1]
	battle.enqueue_order([_at(battle, 1100).uid], foe.position, foe.uid)
	for i in 3:
		await get_tree().physics_frame
	assert_eq(OwnGeneral.led(battle._team_units(0)).size(), 3)
	var told: Array = battle._dispatch.carried.filter(
			func(o: Dictionary) -> bool: return not o["cmd"].has("directive")).map(
			func(o: Dictionary) -> int: return o["cmd"]["units"][0])
	told.sort()
	assert_eq(told, [_at(battle, 1100).uid, _at(battle, 1400).uid], "the rest of his wing hears it, and nobody else")


func test_nobody_is_handed_over_in_a_drill_or_a_replay() -> void:
	var battle: Node = await _battle(YourCommand.Part.ALL, [_foe(800, 20)])
	battle.your_part = YourCommand.Part.LEFT
	Replay.mode = Replay.Mode.PLAYBACK
	battle._take_your_place()
	assert_eq(_led(battle), [], "the recording hands them over")


func test_the_menu_sets_it_for_the_next_battle() -> void:
	var was: int = Settings.your_part
	var battle: Node = await _battle(YourCommand.Part.ALL, [_foe(800, 20)])
	battle._hud._on_menu_id(battle._hud.MENU_YOUR_PART + YourCommand.Part.RIGHT)
	assert_eq(Settings.your_part, YourCommand.Part.RIGHT)
	Settings.your_part = 99
	assert_eq(Settings.your_part, YourCommand.Part.RIGHT, "no such part")
	assert_eq(battle.your_part, YourCommand.Part.ALL, "this battle goes on as it was")
	Settings.your_part = was
