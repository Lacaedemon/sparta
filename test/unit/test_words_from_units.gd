extends GutTest
## What units tell the player about his orders: the words of several units stand on one toast, and a unit
## that cannot start the drill he orders says what it is busy with.


func _words(said: Array) -> WordsFromUnits:
	var w := WordsFromUnits.new()
	for i in said.size():
		w.add(i, said[i][0], said[i][1])
	return w


func test_units_that_say_the_same_share_a_line() -> void:
	assert_eq(_words([["Infantry 1", "halting"]]).text(), "Infantry 1: halting")
	assert_eq(_words([["Infantry 1", "halting"], ["Archers 1", "halting"]]).text(),
			"Infantry 1 and Archers 1: halting")
	assert_eq(_words([["A", "halting"], ["B", "holding"], ["C", "halting"]]).text(),
			"A and C: halting\nB: holding")


func test_a_long_list_is_cut_to_a_count() -> void:
	var w := _words([["A", "x"], ["B", "x"], ["C", "x"], ["D", "x"], ["E", "x"]])
	assert_eq(w.text(), "A, B, C and 2 more: x")
	w.names_shown = 1
	assert_eq(w.text(), "A and 4 more: x")


func test_a_units_newer_words_take_the_place_of_its_older() -> void:
	var w := _words([["A", "halting"], ["B", "halting"]])
	w.add(0, "A", "holding")
	assert_eq(w.text(), "A: holding\nB: halting")


func _hud() -> Node:
	var hud: Node = load("res://scripts/HUD.gd").new()
	add_child_autofree(hud)
	return hud


func test_the_toast_gathers_what_units_say_while_it_is_up() -> void:
	var hud: Node = _hud()
	hud.hear(4, "Infantry 1", "halting")
	hud.hear(7, "Infantry 2", "halting")
	assert_eq(hud._flash_label.text, "Infantry 1 and Infantry 2: halting")
	hud._hide_flash(hud._flash_label.text)
	hud.hear(9, "Archers 1", "halting")
	assert_eq(hud._flash_label.text, "Archers 1: halting", "a new toast once the old one is gone")


func test_another_toast_on_the_screen_stays_above_what_units_say() -> void:
	var hud: Node = _hud()
	hud.flash_message("Form-up: even")
	hud.hear(4, "Infantry 1", "halting")
	hud.hear(7, "Infantry 2", "halting")
	assert_eq(hud._flash_label.text, "Form-up: even\nInfantry 1 and Infantry 2: halting")
	hud.flash_message("Speed: 50%")
	assert_eq(hud._flash_label.text, "Speed: 50%", "the player's own next key takes the toast over")


func test_the_signs_below_make_room_for_a_toast_of_two_lines() -> void:
	var hud: Node = _hud()
	var slowmo: float = hud._slowmo_label.position.y
	var fog: float = hud._fog_label.position.y
	hud.hear(4, "Infantry 1", "halting")
	assert_eq(hud._slowmo_label.position.y, slowmo, "one line has its room already")
	hud.hear(7, "Infantry 2", "holding")
	assert_gt(hud._slowmo_label.position.y, slowmo + 10.0)
	assert_gt(hud._fog_label.position.y, fog + 10.0)
	hud._hide_flash(hud._flash_label.text)
	assert_eq(hud._slowmo_label.position.y, slowmo)
	assert_eq(hud._fog_label.position.y, fog)


func _battle() -> Node:
	Replay.forced_seed = 1732
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.terrain = []
	battle.scenario = [
		{"team": 0, "type": "Infantry", "x": 900, "y": 900, "count": 40},
		{"team": 0, "type": "Archers", "x": 1300, "y": 900, "count": 40},
		{"team": 1, "type": "Infantry", "x": 1100, "y": 1250, "count": 40},
	]
	add_child_autofree(battle)
	await get_tree().physics_frame   # each man is in his place from the first tick on
	await get_tree().physics_frame
	battle.set_physics_process(false)
	for uid in 3:
		battle.unit_by_uid(uid).set_physics_process(false)
	return battle


func _toast(battle: Node) -> String:
	return battle._hud._flash_label.text if battle._hud._flash_label.visible else ""


func test_two_units_on_the_march_answer_an_order_to_wheel_together() -> void:
	var b: Node = await _battle()
	for uid in [0, 1]:
		b.unit_by_uid(uid).has_move_target = true
	b._apply_order_cmd({"units": [0, 1], "target": b.ORDER_WHEEL, "x": 1.0, "y": 0.0}, false)
	assert_eq(_toast(b), "Infantry 1 and Archers 1: cannot wheel on the march")


func test_an_enemy_unit_that_cannot_wheel_says_nothing_to_the_player() -> void:
	var b: Node = await _battle()
	b.unit_by_uid(2).has_move_target = true
	b.unit_by_uid(2).wheel(1)
	assert_eq(_toast(b), "")


func test_each_drill_names_itself_and_what_the_unit_is_busy_with() -> void:
	var b: Node = await _battle()
	var u: Unit = b.unit_by_uid(0)
	watch_signals(u)
	var drills: Dictionary = {
		"face about": u.conversio, "turn to a flank": u.quarter_turn.bind(1), "wheel": u.wheel.bind(1),
		"turn and widen": u.quarter_turn_explicatio.bind(1),
		"countermarch": u.countermarch.bind(Unit.CountermarchVariant.CHORAL),
	}
	u.state = Unit.State.FIGHTING
	for what: String in drills:
		drills[what].call()
		assert_signal_emitted_with_parameters(u, "drill_refused", ["cannot %s while fighting" % what])
		assert_null(u.current_order, "and nothing is begun")


func test_what_keeps_a_unit_from_drilling() -> void:
	var b: Node = await _battle()
	var u: Unit = b.unit_by_uid(0)
	assert_eq(DrillRefusal.why(u), "", "sanity check: it stands idle")
	assert_eq(DrillRefusal.words(u, "wheel"), "")
	u.target_enemy = b.unit_by_uid(2)
	assert_eq(DrillRefusal.why(u), "while going for a foe")
	u.target_enemy = null
	u.support_target = b.unit_by_uid(1)
	assert_eq(DrillRefusal.why(u), "while supporting a friend")
	u.support_target = null
	u.set_current_order(Order.new_move(u.position))
	u.active_leaf().reform_timer = 1.0
	assert_eq(DrillRefusal.why(u), "while forming up")
	u.set_current_order(null)
	TierTransition.demote(u)
	assert_eq(DrillRefusal.why(u), "while forming up", "it has no men till a battle calls them out")
	assert_eq(DrillRefusal.busy_with(u), "", "though it is busy with nothing")


func test_a_second_drill_during_the_first_is_answered() -> void:
	var b: Node = await _battle()
	var u: Unit = b.unit_by_uid(0)
	u.wheel(1)
	assert_eq(_toast(b), "", "the first is simply done")
	u.wheel(1)
	assert_eq(_toast(b), "Infantry 1: cannot wheel while still turning")
	u.set_current_order(null)
	u.conversio()
	u.conversio()
	assert_eq(DrillRefusal.why(u), "while still turning")
