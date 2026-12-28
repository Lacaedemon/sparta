extends GutTest
## What a general tells the officers of his reserve before the battle (StandingInstructions): they act
## on it when they see it come about, or on his signal, and otherwise keep their place.

const TICK_S := 1.0 / 60.0
const SURROUNDED_ON_SIGHT := [{"when": "friends_surrounded", "go": "own_sight"}]
const HORSE_ON_SIGNAL := [{"when": "horse_round_the_wing", "go": "signal"}]
const HOLD := {"type": "hold_line", "x": 500.0, "y": 700.0}


func after_each() -> void:
	Settings.set_fog_of_war_session(false)
	Replay.reset()
	Replay.forced_seed = -1


func _unit(uid: int, pos: Vector2, facing: Vector2, team: int = 1, horse: bool = false) -> Unit:
	var u := Unit.new()
	add_child_autofree(u)
	u.uid = uid
	u.position = pos
	u.facing = facing
	u.team = team
	u.is_cavalry = horse
	return u


## A unit's own sight, as far as `reach`.
func _sight(reach: float) -> Callable:
	return func(u: Unit, other: Unit) -> bool: return u.position.distance_to(other.position) <= reach


## A friend (1) facing up the field with one foe (4) before him and another (3) on his flank, and a
## reserve (2) behind him.
func _surrounded_friend() -> Array:
	return [_unit(1, Vector2(500, 500), Vector2.UP), _unit(2, Vector2(500, 700), Vector2.UP),
			_unit(3, Vector2(540, 500), Vector2.LEFT, 0), _unit(4, Vector2(500, 460), Vector2.DOWN, 0)]


func _told(reserve: Array, instructions: Array) -> StandingInstructions:
	var s := StandingInstructions.new()
	s.give(reserve, instructions)
	return s


## The foe the reserve (2) of `units` goes for on the general's `word`; -1 for none.
func _goes_for(s: StandingInstructions, units: Array, reach: float = 400.0, word: Dictionary = HOLD) -> int:
	return s.acts_on(units[1], word, units, _sight(reach)).get("foe_uid", -1)


func test_an_officer_goes_when_he_sees_his_friends_surrounded() -> void:
	var units: Array = _surrounded_friend()
	var s := _told([units[1]], SURROUNDED_ON_SIGHT)
	assert_eq(s.acts_on(units[1], HOLD, units, _sight(400)), {"type": "strike", "foe_uid": 3})
	assert_eq(s.acts_on(units[0], HOLD, units, _sight(400)), HOLD, "the line was told nothing")
	assert_eq(s.signals(units, units, _sight(400)), {}, "and he waits for no signal")


func test_he_does_not_go_for_what_he_cannot_see() -> void:
	var units: Array = _surrounded_friend()
	assert_eq(_goes_for(_told([units[1]], SURROUNDED_ON_SIGHT), units, 150), -1)


func test_a_friend_pressed_from_one_side_only_is_not_surrounded() -> void:
	var units: Array = _surrounded_friend()
	units[2].position = Vector2(500, 200)
	var s := _told([units[1]], SURROUNDED_ON_SIGHT)
	assert_eq(_goes_for(s, units), -1, "from before him")
	units[2].position = Vector2(540, 500)
	units[3].position = Vector2(500, 200)
	assert_eq(_goes_for(s, units), -1, "from his flank")


func test_taken_in_flank_needs_no_second_foe_but_a_foe_attacking_him() -> void:
	var units: Array = _surrounded_friend()
	var s := _told([units[1]], [{"when": "friends_taken_in_flank", "go": "own_sight"}])
	units[3].position = Vector2(500, 200)
	units[2].facing = Vector2.DOWN
	assert_eq(_goes_for(s, units), -1, "it is he who has taken the foe in flank")
	units[2].facing = Vector2.LEFT
	assert_eq(_goes_for(s, units), 3)
	units[2].position = Vector2(500, 200)
	units[3].position = Vector2(500, 460)
	units[2].state = Unit.State.DEAD
	assert_eq(_goes_for(s, units), -1, "nor one before him")


## A friend who turns to meet the foe on his flank has the one before him on his flank instead. It is
## still the first who has come round.
func test_he_goes_for_the_foe_who_came_round_though_his_friend_turns_to_meet_him() -> void:
	var units: Array = _surrounded_friend()
	units[0].facing = Vector2.RIGHT
	var s := _told([units[1]], SURROUNDED_ON_SIGHT)
	units[1].facing = Vector2.LEFT
	assert_eq(_goes_for(s, units), 3)


func test_he_sees_off_the_foe_he_went_to_meet_before_another() -> void:
	var units: Array = _surrounded_friend()
	var s := _told([units[1]], SURROUNDED_ON_SIGHT)
	_goes_for(s, units)
	units[2].position = Vector2(800, 620)   # in contact with nobody, but in his sight
	units.append(_unit(5, Vector2(540, 500), Vector2.LEFT, 0))
	assert_eq(_goes_for(s, units), 3)
	units[2].state = Unit.State.ROUTING
	assert_eq(_goes_for(s, units), 5)


func test_a_foe_who_fled_and_rallied_is_not_followed() -> void:
	var units: Array = _surrounded_friend()
	var s := _told([units[1]], SURROUNDED_ON_SIGHT)
	_goes_for(s, units)
	units[2].state = Unit.State.ROUTING
	assert_eq(_goes_for(s, units), -1)
	units[2].state = Unit.State.IDLE
	units[2].position = Vector2(800, 620)
	assert_eq(_goes_for(s, units), -1)


func test_he_gives_up_a_foe_gone_from_his_sight() -> void:
	var units: Array = _surrounded_friend()
	var s := _told([units[1]], SURROUNDED_ON_SIGHT)
	_goes_for(s, units)
	units[1].target_enemy = units[2]
	units[2].position = Vector2(500, -900)
	assert_eq(s.acts_on(units[1], HOLD, units, _sight(400)), HOLD.merged({"break_off": true}))
	units[1].target_enemy = null
	assert_eq(s.acts_on(units[1], HOLD, units, _sight(400)), HOLD)


func test_he_goes_for_the_nearest_of_several() -> void:
	var units: Array = _surrounded_friend()
	units += [_unit(5, Vector2(500, 580), Vector2.DOWN), _unit(6, Vector2(540, 580), Vector2.LEFT, 0),
			_unit(7, Vector2(500, 620), Vector2.UP, 0)]
	units[1].position = Vector2(700, 580)
	assert_eq(_goes_for(_told([units[1]], SURROUNDED_ON_SIGHT), units), 6)


## A line of two (1 and 4), a reserve behind (2) and enemy horse (3) at `horse`.
func _line_and_horse(horse: Vector2) -> Array:
	return [_unit(1, Vector2(500, 500), Vector2.UP), _unit(2, Vector2(500, 700), Vector2.UP),
			_unit(3, horse, Vector2.DOWN, 0, true), _unit(4, Vector2(300, 500), Vector2.UP)]


func test_the_general_signals_when_horse_come_round_the_wing() -> void:
	for spot: Array in [[Vector2(700, 520), true, "past the right end"], [Vector2(100, 520), true, "or the left"],
			[Vector2(700, 440), false, "still level with their own foot before the line"],
			[Vector2(400, 560), false, "through a gap in the line"]]:
		var units: Array = _line_and_horse(spot[0])
		var s := _told([units[1]], HORSE_ON_SIGNAL)
		assert_eq(s.signals(units, units, _sight(400)), {2: {"type": "go_as_told"}} if spot[1] else {}, spot[2])


func test_the_general_signals_only_for_horse_his_army_has_seen() -> void:
	var units: Array = _line_and_horse(Vector2(700, 520))
	var s := _told([units[1]], HORSE_ON_SIGNAL)
	var known: Array = units.filter(func(o: Unit) -> bool: return o.uid != 3)
	assert_eq(s.signals(units, known, _sight(400)), {}, "he has had no word of them")
	assert_eq(s.signals(units, units, _sight(100)), {}, "nor for horse far off to the side")
	units[2].is_cavalry = false
	assert_eq(s.signals(units, units, _sight(400)), {}, "nor for foot")


func test_an_officer_who_waits_for_the_signal_then_finds_the_foe_himself() -> void:
	var units: Array = _line_and_horse(Vector2(700, 520))
	var s := _told([units[1]], HORSE_ON_SIGNAL)
	var go := {"type": "go_as_told"}
	assert_eq(_goes_for(s, units), -1, "he waits for it")
	assert_eq(_goes_for(s, units, 100, go), -1, "and stays where he is if he sees no foe")
	assert_eq(_goes_for(s, units, 400, go), 3)
	assert_eq(_goes_for(s, units, 400, HOLD), 3, "once sent, he sees that foe off")


func test_only_those_in_reserve_at_the_opening_are_told() -> void:
	var units: Array = _surrounded_friend()
	var s := _told([], SURROUNDED_ON_SIGHT)
	s.give([units[1]], SURROUNDED_ON_SIGHT)
	assert_eq(s.told, {})


func test_what_was_told_survives_a_snapshot() -> void:
	var units: Array = _surrounded_friend()
	var s := _told([units[1]], SURROUNDED_ON_SIGHT)
	_goes_for(s, units)
	units[2].state = Unit.State.ROUTING
	units.append(_unit(5, Vector2(540, 500), Vector2.LEFT, 0))
	_goes_for(s, units)
	var back := StandingInstructions.new()
	back.apply_snapshot_dict(s.to_snapshot_dict())
	assert_eq(back.told, s.told)
	assert_eq(back.fronts, {2: Vector2.UP})
	assert_eq(back.sent, {2: 5})
	assert_eq(back.lost, {2: 3})
	assert_true(back.opened)


func test_a_doctrine_with_a_word_not_known_leaves_that_instruction_out() -> void:
	assert_eq(DoctrineRegistry.parse_reserve_instructions([{"when": "friends_surrounded", "go": "own_sight"},
			{"when": "the_moon_is_full", "go": "signal"}, {"when": "friends_surrounded"}, 7]),
			SURROUNDED_ON_SIGHT)
	assert_eq(DoctrineRegistry.parse_reserve_instructions("no"), [])


func test_the_shipped_doctrines_give_both_ways() -> void:
	assert_eq(DoctrineRegistry.doctrine("second_line")["reserve_instructions"], SURROUNDED_ON_SIGHT)
	assert_eq(DoctrineRegistry.doctrine("fourth_line")["reserve_instructions"], HORSE_ON_SIGNAL)
	for id in ["aggressive", "cautious", "defensive", "screening"]:
		assert_false(DoctrineRegistry.doctrine(id).has("reserve_instructions"), id)


# --- in a battle ---------------------------------------------------------------------------------

func _spec(team: int, x: float, y: float, type: String = "Infantry") -> Dictionary:
	return {"team": team, "type": type, "x": x, "y": y, "count": 20}


## A battle on its first tick, stopped there so each test takes its own steps.
func _battle(doctrine: String, specs: Array, by: String = "at_once") -> Node:
	Replay.forced_seed = 2368
	var map: Dictionary = BattleMap.parse(
			{"field": [1600, 2400], "terrain": [], "orders": {"carried_by": by}})
	assert_false(map.has("error"), str(map.get("error", "")))
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.ai_doctrine = doctrine
	battle.scenario = specs
	battle.field = map["field"]
	battle.terrain = map["terrain"]
	battle.order_carriage = map["orders"]
	add_child_autofree(battle)
	while battle.current_tick() < 1:
		await get_tree().physics_frame
	battle.set_physics_process(false)
	return battle


## Two of the enemy's units in line (0 and 1), one in reserve behind (2), and far up the field a foe (3)
## and another (4) of the player's.
func _reserve_behind(doctrine: String, foe: String = "Infantry", by: String = "at_once") -> Node:
	var b: Node = await _battle(doctrine, [_spec(1, 600, 1800), _spec(1, 900, 1800),
			_spec(1, 900, 1960), _spec(0, 800, 400, foe), _spec(0, 1000, 400)], by)
	assert_eq(b._standing_instructions.told.keys(), [2] if b.ai_doctrine != "cautious" else [])
	return b


func _put(b: Node, uid: int, at: Vector2) -> void:
	b.unit_by_uid(uid).position = at
	b.unit_by_uid(uid)._sim_soldier_pos.clear()


## Foe 4 before unit 1 of the line, and foe 3 at its flank.
func _surround(b: Node) -> void:
	var line: Unit = b.unit_by_uid(1)
	line._sim_soldier_pos.clear()
	_put(b, 3, line.position - line.facing.orthogonal() * 45.0)
	_put(b, 4, line.position + line.facing * 45.0)


func _target_of(b: Node, uid: int) -> int:
	var order: Order = b.unit_by_uid(uid).current_order
	return -1 if order == null or order.type != Order.Type.ATTACK else order.target_uid


func test_the_reserve_attacks_a_foe_who_surrounds_a_friend() -> void:
	var b: Node = await _reserve_behind("second_line")
	b._run_enemy_ai()
	assert_eq(_target_of(b, 2), -1, "nothing has happened yet, so it keeps its place behind the line")
	_surround(b)
	b._run_enemy_ai()
	assert_eq(_target_of(b, 2), 3)
	b.unit_by_uid(2).position.x += 40.0
	_put(b, 4, b.unit_by_uid(2).position + Vector2(0, 150))
	b._run_enemy_ai()
	assert_eq(_target_of(b, 2), 3, "on its way, it leaves a nearer one")


func test_a_reserve_told_nothing_keeps_its_place() -> void:
	var b: Node = await _reserve_behind("cautious")
	_surround(b)
	b._run_enemy_ai()
	assert_eq(_target_of(b, 2), -1)


func test_on_his_own_sight_he_waits_for_no_rider() -> void:
	var b: Node = await _reserve_behind("second_line", "Infantry", "rider")
	_surround(b)
	b._run_enemy_ai()
	assert_eq(_target_of(b, 2), 3)


func test_he_acts_on_his_own_sight_and_not_on_what_the_rest_of_his_army_sees() -> void:
	for past_his_sight: bool in [false, true]:
		var b: Node = await _reserve_behind("second_line")
		_surround(b)
		b.unit_by_uid(2).sight_range = 60.0 if past_his_sight else 400.0
		b._run_enemy_ai()
		assert_eq(_target_of(b, 2), -1 if past_his_sight else 3)


## The other foe is by then the nearest to him, and no business of his.
func test_a_reserve_whose_foe_is_gone_from_sight_goes_back_to_its_place() -> void:
	var b: Node = await _reserve_behind("second_line")
	Settings.set_fog_of_war_session(true)
	_surround(b)
	b._run_enemy_ai()
	assert_eq(_target_of(b, 2), 3)
	_put(b, 3, Vector2(800, 200))
	for _i in range(2):
		b._run_enemy_ai()
		assert_eq(_target_of(b, 2), -1)
		assert_eq(b.unit_by_uid(2).current_order.type, Order.Type.MOVE)


## Horse out past unit 1's end of the line, level with it.
func _horse_round(b: Node) -> void:
	var line: Unit = b.unit_by_uid(1)
	_put(b, 3, line.position - line.facing.orthogonal() * 180.0 - line.facing * 10.0)


func test_the_signal_goes_by_trumpet_where_a_new_order_needs_a_rider() -> void:
	var b: Node = await _reserve_behind("fourth_line", "Cavalry", "trumpet")
	b._dispatch.posts[1] = Vector2(900, 2060)
	b._run_enemy_ai()
	_horse_round(b)
	b._run_enemy_ai()
	assert_eq(_target_of(b, 2), -1, "he waits for it")
	var to_reserve: Array = b._dispatch.carried.filter(
			func(o: Dictionary) -> bool: return o["cmd"]["units"] == [2])
	assert_eq(to_reserve.size(), 1)
	assert_eq(to_reserve[0]["cmd"]["directive"], {"type": "go_as_told"})
	assert_eq(to_reserve[0]["bearers"][0]["by"], OrderCarriage.Reading.TRUMPET)
	for _i in range(60):
		b._carry_orders(TICK_S)
	b._run_enemy_ai()
	assert_eq(_target_of(b, 2), 3)


func test_a_general_in_fog_signals_only_on_what_he_sees_or_has_had_word_of() -> void:
	for near: bool in [true, false]:
		var b: Node = await _reserve_behind("fourth_line", "Cavalry", "trumpet")
		Settings.set_fog_of_war_session(true)
		b._dispatch.posts[1] = Vector2(1000, 1900) if near else Vector2(900, 2390)
		b._run_enemy_ai()
		_horse_round(b)
		b._run_enemy_ai()
		var go: Array = b._dispatch.carried.filter(func(o: Dictionary) -> bool:
			return o["cmd"].get("directive", {}).get("type", "") == "go_as_told")
		assert_eq(go.size(), 1 if near else 0)


func test_a_battle_put_back_in_mid_strike_goes_on_with_it() -> void:
	var b: Node = await _reserve_behind("second_line")
	_surround(b)
	b._run_enemy_ai()
	var snap: Dictionary = b.capture_snapshot()
	b._standing_instructions.told.clear()
	b._standing_instructions.sent.clear()
	b.restore_snapshot(snap)
	assert_eq(b._standing_instructions.told, {2: SURROUNDED_ON_SIGHT})
	assert_eq(b._standing_instructions.sent, {2: 3})


func test_a_strike_names_a_foe_still_in_the_fight() -> void:
	var units: Array = _surrounded_friend()
	var strike := {"type": "strike", "foe_uid": 3}
	assert_eq(UnitLeader.decide(units[1], units, strike).get("target"), 3)
	var nearer := _unit(4, Vector2(500, 860), Vector2.UP, 0)
	units[1].target_enemy = units[2]
	assert_eq(UnitLeader.decide(units[1], units + [nearer], strike), {}, "it has its order already")
	units[1].target_enemy = null
	units[2].state = Unit.State.ROUTING
	assert_eq(UnitLeader.decide(units[1], units, strike), {})
	assert_eq(UnitLeader.decide(units[1], [units[0], units[1]], strike), {}, "nor one out of view")
