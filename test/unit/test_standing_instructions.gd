extends GutTest
## What a general tells the officers of his reserve before the battle (StandingInstructions): they act
## on it when they see it come about, or on his signal, and otherwise keep their place.

const TICK_S := 1.0 / 60.0
const SURROUNDED_ON_SIGHT := [{"when": "friends_surrounded", "go": "own_sight"}]
const HORSE_ON_SIGNAL := [{"when": "horse_round_the_wing", "go": "signal"}]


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


## A friend (1) facing up the field with a foe (3) on his flank, and a reserve (2) behind him.
func _flanked_friend() -> Array:
	return [_unit(1, Vector2(500, 500), Vector2.UP), _unit(2, Vector2(500, 700), Vector2.UP),
			_unit(3, Vector2(540, 500), Vector2.LEFT, 0)]


func _told(reserve: Array, instructions: Array) -> StandingInstructions:
	var s := StandingInstructions.new()
	s.give(reserve, instructions)
	return s


func test_an_officer_goes_when_he_sees_his_friends_surrounded() -> void:
	var units: Array = _flanked_friend()
	var s := _told([units[1]], SURROUNDED_ON_SIGHT)
	assert_eq(s.on_own_sight(units[1], units, _sight(400)), {"type": "strike", "foe_uid": 3})
	assert_eq(s.on_own_sight(units[0], units, _sight(400)), {}, "the line was told nothing")
	assert_eq(s.signals(units, units, _sight(400)), {}, "and he waits for no signal")


func test_he_does_not_go_for_what_he_cannot_see() -> void:
	var units: Array = _flanked_friend()
	var s := _told([units[1]], SURROUNDED_ON_SIGHT)
	assert_eq(s.on_own_sight(units[1], units, _sight(150)), {})


func test_a_friend_fighting_to_his_front_is_not_surrounded() -> void:
	var units: Array = _flanked_friend()
	units[2].position = Vector2(500, 460)
	var s := _told([units[1]], SURROUNDED_ON_SIGHT)
	assert_eq(s.on_own_sight(units[1], units, _sight(400)), {})


## A friend who turns to meet the foe on his flank has the one before him on his flank instead. It is
## still the first who has come round.
func test_he_goes_for_the_foe_who_came_round_though_his_friend_turns_to_meet_him() -> void:
	var units: Array = _flanked_friend()
	units.append(_unit(4, Vector2(500, 460), Vector2.DOWN, 0))
	var s := _told([units[1]], SURROUNDED_ON_SIGHT)
	assert_eq(s.on_own_sight(units[1], units, _sight(400)).get("foe_uid"), 3)
	units[0].facing = Vector2.RIGHT
	units[1].facing = Vector2.LEFT
	assert_eq(s.on_own_sight(units[1], units, _sight(400)).get("foe_uid"), 3)


func test_he_sees_off_the_foe_he_went_to_meet_before_another() -> void:
	var units: Array = _flanked_friend()
	var s := _told([units[1]], SURROUNDED_ON_SIGHT)
	s.on_own_sight(units[1], units, _sight(400))
	units[2].position = Vector2(500, 200)   # out of his sight, but not of his army's
	units.append(_unit(4, Vector2(540, 500), Vector2.LEFT, 0))
	assert_eq(s.on_own_sight(units[1], units, _sight(400)).get("foe_uid"), 3)
	units[2].state = Unit.State.ROUTING
	assert_eq(s.on_own_sight(units[1], units, _sight(400)).get("foe_uid"), 4)


func test_he_leaves_a_foe_in_flight() -> void:
	var units: Array = _flanked_friend()
	units[2].state = Unit.State.ROUTING
	var s := _told([units[1]], SURROUNDED_ON_SIGHT)
	assert_eq(s.on_own_sight(units[1], units, _sight(400)), {})


func test_he_goes_for_the_nearest_of_several() -> void:
	var units: Array = _flanked_friend()
	units += [_unit(4, Vector2(500, 580), Vector2.DOWN), _unit(5, Vector2(540, 580), Vector2.LEFT, 0)]
	var s := _told([units[1]], SURROUNDED_ON_SIGHT)
	assert_eq(s.on_own_sight(units[1], units, _sight(400)).get("foe_uid"), 5)


func test_the_general_signals_when_horse_come_round_the_wing() -> void:
	var line := _unit(1, Vector2(500, 500), Vector2.UP)
	var reserve := _unit(2, Vector2(500, 700), Vector2.UP)
	var horse := _unit(3, Vector2(700, 300), Vector2.DOWN, 0, true)
	var units: Array = [line, reserve, horse]
	var s := _told([reserve], HORSE_ON_SIGNAL)
	assert_eq(s.signals(units, units, _sight(400)), {}, "they are still before the line")
	horse.position = Vector2(700, 520)
	assert_eq(s.signals(units, [line, reserve], _sight(400)), {}, "a general who does not know gives none")
	assert_eq(s.signals(units, units, _sight(100)), {}, "nor for horse far off to the side")
	horse.is_cavalry = false
	assert_eq(s.signals(units, units, _sight(400)), {}, "nor for foot")
	horse.is_cavalry = true
	assert_eq(s.on_own_sight(reserve, units, _sight(400)), {}, "he waits for the signal")
	assert_eq(s.signals(units, units, _sight(400)), {2: {"type": "strike", "foe_uid": 3}})


func test_only_those_in_reserve_at_the_opening_are_told() -> void:
	var units: Array = _flanked_friend()
	var s := _told([], SURROUNDED_ON_SIGHT)
	s.give([units[1]], SURROUNDED_ON_SIGHT)
	assert_eq(s.told, {})


func test_what_was_told_survives_a_snapshot() -> void:
	var units: Array = _flanked_friend()
	var s := _told([units[1]], SURROUNDED_ON_SIGHT)
	s.on_own_sight(units[1], units, _sight(400))
	var back := StandingInstructions.new()
	back.apply_snapshot_dict(s.to_snapshot_dict())
	assert_eq(back.told, s.told)
	assert_eq(back.fronts, {2: Vector2.UP})
	assert_eq(back.sent, {2: 3})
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


## Two of the enemy's units in line (0 and 1), one in reserve behind (2), and a foe (3) far up the field.
func _reserve_behind(doctrine: String, foe: String = "Infantry", by: String = "at_once") -> Node:
	var b: Node = await _battle(doctrine, [_spec(1, 600, 1800), _spec(1, 900, 1800),
			_spec(1, 900, 1960), _spec(0, 800, 400, foe)], by)
	assert_eq(b._standing_instructions.told.keys(), [2] if b.ai_doctrine != "cautious" else [])
	return b


## The foe at unit 1's flank.
func _take_in_flank(b: Node) -> void:
	var foe: Unit = b.unit_by_uid(3)
	var line: Unit = b.unit_by_uid(1)
	foe.position = line.position + line.facing.orthogonal() * 45.0
	foe._sim_soldier_pos.clear()
	line._sim_soldier_pos.clear()


func _target_of(b: Node, uid: int) -> int:
	var order: Order = b.unit_by_uid(uid).current_order
	return -1 if order == null or order.type != Order.Type.ATTACK else order.target_uid


func test_the_reserve_attacks_a_foe_on_a_friends_flank() -> void:
	var b: Node = await _reserve_behind("second_line")
	b._run_enemy_ai()
	assert_eq(_target_of(b, 2), -1, "nothing has happened yet, so it keeps its place behind the line")
	_take_in_flank(b)
	b._run_enemy_ai()
	assert_eq(_target_of(b, 2), 3)


func test_a_reserve_told_nothing_keeps_its_place() -> void:
	var b: Node = await _reserve_behind("cautious")
	_take_in_flank(b)
	b._run_enemy_ai()
	assert_eq(_target_of(b, 2), -1)


func test_on_his_own_sight_he_waits_for_no_rider() -> void:
	var b: Node = await _reserve_behind("second_line", "Infantry", "rider")
	_take_in_flank(b)
	b._run_enemy_ai()
	assert_eq(_target_of(b, 2), 3)


func test_the_signal_goes_by_trumpet_where_a_new_order_needs_a_rider() -> void:
	var b: Node = await _reserve_behind("fourth_line", "Cavalry", "trumpet")
	b._dispatch.posts[1] = Vector2(900, 2060)
	var line: Unit = b.unit_by_uid(1)
	b.unit_by_uid(3).position = line.position + line.facing.orthogonal() * 200.0
	b._run_enemy_ai()
	assert_eq(_target_of(b, 2), -1, "he waits for it")
	var to_reserve: Array = b._dispatch.carried.filter(
			func(o: Dictionary) -> bool: return o["cmd"]["units"] == [2])
	assert_eq(to_reserve.size(), 1)
	assert_eq(to_reserve[0]["cmd"]["directive"], {"type": "strike", "foe_uid": 3})
	assert_eq(to_reserve[0]["bearers"][0]["by"], OrderCarriage.Reading.TRUMPET)
	for _i in range(60):
		b._carry_orders(TICK_S)
	b._run_enemy_ai()
	assert_eq(_target_of(b, 2), 3)


func test_a_battle_put_back_remembers_what_was_told() -> void:
	var b: Node = await _reserve_behind("second_line")
	var snap: Dictionary = b.capture_snapshot()
	b._standing_instructions.told.clear()
	b.restore_snapshot(snap)
	assert_eq(b._standing_instructions.told, {2: SURROUNDED_ON_SIGHT})


func test_a_changed_mind_about_whom_to_strike_is_news() -> void:
	assert_true(HeldDirectives.differs({"type": "strike", "foe_uid": 3}, {"type": "strike", "foe_uid": 4}, 1.0))
	assert_false(HeldDirectives.differs({"type": "strike", "foe_uid": 3}, {"type": "strike", "foe_uid": 3}, 1.0))


func test_a_strike_names_a_foe_still_in_the_fight() -> void:
	var units: Array = _flanked_friend()
	var strike := {"type": "strike", "foe_uid": 3}
	assert_eq(UnitLeader.decide(units[1], units, strike).get("target"), 3)
	var nearer := _unit(4, Vector2(500, 860), Vector2.UP, 0)
	units[1].target_enemy = units[2]
	assert_eq(UnitLeader.decide(units[1], units + [nearer], strike), {}, "on its way, it leaves a nearer one")
	units[1].target_enemy = null
	units[2].state = Unit.State.ROUTING
	assert_eq(UnitLeader.decide(units[1], units, strike), {})
	assert_eq(UnitLeader.decide(units[1], [units[0], units[1]], strike), {}, "nor one out of view")
