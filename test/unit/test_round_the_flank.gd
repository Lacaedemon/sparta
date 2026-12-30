extends GutTest
## Going round the end of the enemy's line (WingsSent picks and sends the units, RoundTheFlank leads them).
## The foe here fronts down the screen from y 500; the general's men stand below at y 1300 and front up it,
## so their right hand is toward +x.

const UnitScript = preload("res://scripts/Unit.gd")
const FIELD := Rect2(-1000, -1000, 4000, 4000)
const RIGHT := Vector2.RIGHT
const LEFT := Vector2.LEFT


func _unit(uid: int, at: Vector2, team: int = 1, horse: bool = false, men: int = 40) -> Unit:
	var u: Unit = UnitScript.new()
	u.is_cavalry = horse
	u.max_soldiers = men
	add_child_autofree(u)
	u.uid = uid
	u.team = team
	u.position = at
	u.facing = Vector2.UP if team == 1 else Vector2.DOWN
	return u


func _foes(xs: Array = [600, 850]) -> Array:
	return range(xs.size()).map(func(i: int) -> Unit: return _unit(100 + i, Vector2(xs[i], 500), 0))


func _line(xs: Array = [450, 700, 950, 1200]) -> Array:
	return range(xs.size()).map(func(i: int) -> Unit: return _unit(i + 1, Vector2(xs[i], 1300)))


func _task(onto: String, out: Vector2 = RIGHT, edge: float = 5000.0, after: int = -1,
		top: float = -3000.0) -> Dictionary:
	return {"type": RoundTheFlank.DIRECTIVE, "onto": onto, "field": Rect2(-1000, top, edge + 1000.0, 9000), "ward_uid": after, "from": -1300.0,
			"out_x": out.x, "out_y": out.y, "ahead_x": 0.0, "ahead_y": -1.0}


func _decision(active: Array, plan: String = General.PLAN_ENVELOP) -> Dictionary:
	return {"plan": plan, "active_units": active, "reserve_units": [], "groups": [active.duplicate()]}


func _sent(active: Array, foes: Array, doctrine: Dictionary = {}, field: Rect2 = FIELD) -> Array:
	return WingsSent.chosen(active, active + foes, doctrine, field).map(
			func(w: Dictionary) -> Array: return w["uids"])


# --- whom he sends ---

func test_he_sends_the_outermost_unit_and_the_rest_hold() -> void:
	var line: Array = _line()
	var wings := WingsSent.new()
	var decision: Dictionary = _decision(line)
	var told: Dictionary = wings.directives(decision, line + _foes(), {}, FIELD)
	assert_eq(told.keys(), [4], "the right is as near as the left, and the right goes")
	assert_eq(told[4]["type"], RoundTheFlank.DIRECTIVE)
	assert_eq(Vector2(told[4]["out_x"], told[4]["out_y"]).round(), RIGHT)
	assert_eq(decision["groups"], [line.slice(0, 3)], "the others are left to hold him in front")


func test_the_side_with_less_ground_to_cover_goes() -> void:
	assert_eq(_sent(_line(), _foes([800, 1050])), [[1]], "his line stands further to the right")


func test_the_side_with_horse_goes_and_only_the_horse() -> void:
	var line: Array = _line()
	line.append_array([_unit(5, Vector2(100, 1500), 1, true), _unit(6, Vector2(300, 1500), 1, true)])
	assert_eq(_sent(line, _foes()), [[5, 6]], "the outermost leads, and no foot go along")


func test_archers_are_not_sent() -> void:
	var line: Array = _line()
	line[3].is_ranged = true
	line[0].is_ranged = true
	assert_eq(_sent(line, _foes()), [[3]])


func test_both_wings_go_where_the_doctrine_says_so() -> void:
	var line: Array = _line()
	assert_eq(_sent(line, _foes(), {"envelop_wings": WingsSent.BOTH_WINGS}), [[4], [1]])


func test_the_share_sent_is_the_doctrines_but_two_units_are_always_left() -> void:
	var line: Array = _line()
	assert_eq(_sent(line, _foes(), {"wing_share": 0.5}), [[4, 3]])
	assert_eq(_sent(line, _foes([500, 950]), {"wing_share": 1.0})[0].size(), 2)
	assert_eq(_sent(line, _foes(), {"wing_share": 0.0}), [], "none, if it says none")
	assert_eq(_sent(line.slice(0, 2), _foes()), [], "of two, neither can be spared")


func test_nobody_goes_with_no_way_round_or_no_foe() -> void:
	var line: Array = _line()
	assert_eq(_sent(line, _foes(), {}, Rect2(550, 0, 350, 2000)), [], "the field ends where his line does")
	assert_eq(_sent(line, []), [])


func test_horse_take_the_rear_and_foot_the_flank_unless_told() -> void:
	var line: Array = _line()
	var foes: Array = _foes()
	assert_eq(WingsSent.chosen(line, foes, {}, FIELD)[0]["task"]["onto"], RoundTheFlank.ONTO_FLANK)
	var told: Dictionary = {"envelop_onto": RoundTheFlank.ONTO_REAR}
	assert_eq(WingsSent.chosen(line, foes, told, FIELD)[0]["task"]["onto"], RoundTheFlank.ONTO_REAR)
	line[3].is_cavalry = true
	assert_eq(WingsSent.chosen(line, foes, {}, FIELD)[0]["task"]["onto"], RoundTheFlank.ONTO_REAR)


func test_nobody_is_sent_under_another_plan() -> void:
	var line: Array = _line()
	var wings := WingsSent.new()
	var decision: Dictionary = _decision(line, General.PLAN_ADVANCE_LINE)
	assert_eq(wings.directives(decision, line + _foes(), {}, FIELD), {})
	assert_eq(decision["groups"], [line])


func test_those_sent_go_on_when_he_changes_his_mind_and_after_a_snapshot() -> void:
	var line: Array = _line()
	var foes: Array = _foes()
	var wings := WingsSent.new()
	var first: Dictionary = wings.directives(_decision(line), line + foes, {}, FIELD)
	var back := WingsSent.new()
	back.wings = wings.wings.duplicate(true)
	line[3].position.x = 460.0
	assert_eq(back.directives(_decision(line, General.PLAN_ADVANCE_LINE), line + foes, {}, FIELD), first)


func test_the_next_unit_leads_once_the_first_is_at_blows_or_gone() -> void:
	var line: Array = _line()
	var foes: Array = _foes()
	var wings := WingsSent.new()
	var two: Dictionary = {"wing_share": 0.5}
	var told: Dictionary = wings.directives(_decision(line), line + foes, two, FIELD)
	assert_eq([told[4]["ward_uid"], told[3]["ward_uid"]], [-1, 4], "the second follows the first")
	line[3].state = Unit.State.ROUTING
	told = wings.directives(_decision(line), line + foes, two, FIELD)
	assert_eq([told.keys(), told[3]["ward_uid"]], [[3], -1], "the first has run")
	line[3].state = Unit.State.FIGHTING
	var decision: Dictionary = _decision(line)
	told = wings.directives(decision, line + foes, two, FIELD)
	assert_eq(told.keys(), [3], "the first is at blows")
	assert_eq(decision["groups"], [line.slice(0, 2), [line[3]]], "and commanded apart from the line")
	line[3].state = Unit.State.IDLE
	assert_eq(wings.directives(_decision(line), line + foes, two, FIELD).keys(), [3], "he is not sent twice")


func test_men_who_rally_come_last_of_the_wing() -> void:
	var line: Array = _line()
	var foes: Array = _foes()
	var wings := WingsSent.new()
	var two: Dictionary = {"wing_share": 0.5}
	wings.directives(_decision(line), line + foes, two, FIELD)
	line[3].state = Unit.State.ROUTING
	wings.directives(_decision(line), line + foes, two, FIELD)
	line[3].state = Unit.State.IDLE
	var told: Dictionary = wings.directives(_decision(line), line + foes, two, FIELD)
	assert_eq([told[3]["ward_uid"], told[4]["ward_uid"]], [-1, 3])


func test_a_unit_on_its_way_is_not_called_back_as_a_reserve() -> void:
	var line: Array = _line()
	var foes: Array = _foes()
	var wings := WingsSent.new()
	wings.directives(_decision(line), line + foes, {}, FIELD)
	var decision: Dictionary = _decision(line.slice(0, 3))
	decision["reserve_units"] = [line[3]]
	assert_eq(wings.directives(decision, line + foes, {}, FIELD).keys(), [4])
	assert_eq(decision["reserve_units"], [], "so nobody orders it behind the line")


func test_a_unit_close_before_the_enemys_front_is_not_sent_across_it() -> void:
	var line: Array = _line()
	line[3].position.y = 650.0
	assert_eq(_sent(line, _foes([550, 800])), [[3]])


func test_the_way_round_must_leave_room_for_the_whole_block_and_its_berth() -> void:
	var line: Array = _line()
	var foes: Array = _foes()
	var needs: float = LineOfFoes.reach(foes, RIGHT) + 2.0 * line[3].tier_half_extents().x \
			+ RoundTheFlank.BERTH + RoundTheFlank.SHIFT
	assert_eq(_sent(line, foes, {}, Rect2(550, 0, needs - 549.0, 2000)), [[4]])
	assert_eq(_sent(line, foes, {}, Rect2(550, 0, needs - 551.0, 2000)), [])


# --- how his officer goes ---

func test_he_bears_away_first_and_stops_short_of_their_front() -> void:
	var u: Unit = _unit(1, Vector2(900, 1300))
	var foes: Array = _foes()
	var cmd: Dictionary = RoundTheFlank.order_for(u, foes, _task(RoundTheFlank.ONTO_FLANK))
	var clear: float = LineOfFoes.reach(foes, RIGHT) + LineOfFoes.half_along(u, RIGHT) + RoundTheFlank.BERTH
	assert_almost_eq(cmd["x"], clear + RoundTheFlank.SHIFT, 0.1, "wide enough for his whole block to pass")
	assert_almost_eq(cmd["y"], LineOfFoes.reach(foes, Vector2.DOWN) + LineOfFoes.half_along(u, Vector2.UP)
			+ RoundTheFlank.BERTH, 0.1, "no nearer their front than the berth")
	assert_eq(cmd["target"], -1)


func test_once_wide_he_goes_on_past_and_turns_in_level_with_their_end() -> void:
	var u: Unit = _unit(1, Vector2(1400, 900))
	var foes: Array = _foes()
	var task: Dictionary = _task(RoundTheFlank.ONTO_FLANK)
	var cmd: Dictionary = RoundTheFlank.order_for(u, foes, task)
	assert_almost_eq(cmd["x"], 1400.0, 0.1, "straight on")
	assert_lt(cmd["y"], 500.0)
	u.position.y = 499.0
	assert_eq(RoundTheFlank.order_for(u, foes, task)["target"], 101, "the end unit, the nearest")


func test_for_the_rear_he_goes_on_until_behind_them() -> void:
	var u: Unit = _unit(1, Vector2(1400, 499))
	var foes: Array = _foes()
	var task: Dictionary = _task(RoundTheFlank.ONTO_REAR)
	assert_eq(RoundTheFlank.order_for(u, foes, task)["target"], -1, "level with them is not behind them")
	u.position.y = 499.0 - LineOfFoes.half_along(u, RIGHT) - LineOfFoes.half_along(foes[1], Vector2.UP)
	assert_eq(RoundTheFlank.order_for(u, foes, task)["target"], 101)


func test_for_the_rear_he_goes_as_far_round_as_the_field_lets_him() -> void:
	var u: Unit = _unit(1, Vector2(1400, 499))
	var foes: Array = _foes()
	var task: Dictionary = _task(RoundTheFlank.ONTO_REAR, RIGHT, 5000.0, -1, 350.0)
	assert_almost_eq(RoundTheFlank.order_for(u, foes, task)["y"], 350.0, 0.1, "no further than the edge behind them")
	u.position.y = 440.0
	assert_eq(RoundTheFlank.order_for(u, foes, task)["target"], 101)


func test_he_is_not_told_twice_to_go_in_where_there_is_no_way_round() -> void:
	var u: Unit = _unit(1, Vector2(900, 1300))
	var foes: Array = _foes()
	var task: Dictionary = _task(RoundTheFlank.ONTO_FLANK, RIGHT, 1000.0)
	assert_eq(RoundTheFlank.order_for(u, foes, task)["target"], 101)
	u.set_current_order(Order.new_attack(101))
	u.target_enemy = foes[1]
	assert_eq(RoundTheFlank.order_for(u, foes, task), {})


func test_with_only_men_who_run_left_he_does_as_any_other() -> void:
	var foes: Array = _foes()
	foes[0].state = Unit.State.ROUTING
	foes[1].state = Unit.State.ROUTING
	var u: Unit = _unit(1, Vector2(900, 1300))
	assert_eq(UnitLeader.decide(u, foes + [u], _task(RoundTheFlank.ONTO_FLANK))["target"], 101, "he runs them down")
	assert_eq(UnitLeader.decide(u, foes + [u], _task(RoundTheFlank.ONTO_FLANK), false), {}, "unless told to let them go")


func test_room_is_measured_from_where_a_man_stands_the_way_he_looks() -> void:
	var field := Rect2(0, 0, 1600, 2680)
	assert_almost_eq(LineOfFoes.room(Vector2(800, 1340), RIGHT, field), 800.0, 0.01)
	assert_almost_eq(LineOfFoes.room(Vector2(800, 1340), LEFT, field), 800.0, 0.01)
	assert_almost_eq(LineOfFoes.room(Vector2(800, 1340), RIGHT.rotated(deg_to_rad(20)), field), 851.3, 0.1)
	assert_eq(LineOfFoes.room(Vector2(1700, 1340), RIGHT, field), 0.0)


func test_men_who_run_are_not_counted_among_those_left_to_hold() -> void:
	var line: Array = _line()
	line[0].state = Unit.State.ROUTING
	line[1].state = Unit.State.ROUTING
	var wings := WingsSent.new()
	assert_eq(wings.directives(_decision(line), line + _foes(), {}, FIELD), {})


func test_the_reserve_follows_the_wing_when_nobody_is_left_to_hold() -> void:
	var line: Array = _line()
	var decision: Dictionary = _decision(line)
	WingsSent.new().directives(decision, line + _foes(), {}, FIELD)
	assert_eq(General.followed_by_reserves(decision), line.slice(0, 3))
	for u: Unit in line.slice(0, 3):
		u.state = Unit.State.ROUTING
	assert_true(General.followed_by_reserves(decision).has(line[3]))


func test_a_unit_after_a_foe_still_a_berth_ahead_of_it_goes_round_after_all() -> void:
	var foes: Array = _foes()
	var u: Unit = _unit(1, Vector2(850, 1300))
	u.position.y = 10.0 - RoundTheFlank.before(u, foes, Vector2.UP)
	u.set_current_order(Order.new_attack(101))
	u.target_enemy = foes[1]
	assert_eq(RoundTheFlank.order_for(u, foes, _task(RoundTheFlank.ONTO_FLANK))["target"], -1)
	u.position.y -= 20.0
	assert_eq(RoundTheFlank.order_for(u, foes, _task(RoundTheFlank.ONTO_FLANK)), {}, "but not across them any nearer")


## The orders of a man who walks as he is told, one step at a time, along a front that leans `lean` degrees
## to the right, in a field that ends at x 1600: whether he falls on, how far along then, and if he is ever
## told to march again after it. The foe draws back `give` at each step.
func _walk(from: Vector2, lean: float, onto: String, out_to: float, men: int = 40, give: float = 0.0) -> Dictionary:
	var field := Rect2(0, 0, 1600, 2680)
	var ahead: Vector2 = Vector2.UP.rotated(deg_to_rad(lean))
	var out: Vector2 = RIGHT.rotated(deg_to_rad(lean)) * out_to
	var foes: Array = [_unit(101, Vector2(800, 900), 0)]
	foes[0].facing = -ahead
	var u: Unit = _unit(1, from, 1, false, men)
	u.facing = ahead
	var task: Dictionary = {"onto": onto, "field": field, "from": -INF, "ward_uid": -1,
			"out_x": out.x, "out_y": out.y, "ahead_x": ahead.x, "ahead_y": ahead.y}
	var to: Vector2 = from
	var past: float = NAN
	for step in 1500:
		foes[0].position = (foes[0].position + ahead * give).clamp(field.position, field.end)
		var cmd: Dictionary = RoundTheFlank.order_for(u, foes, task)
		if not cmd.is_empty() and cmd["target"] != -1:
			past = u.position.dot(ahead) - foes[0].position.dot(ahead) if is_nan(past) else past
			u.set_current_order(Order.new_attack(101))
			u.target_enemy = foes[0]
			u.has_move_target = false
		elif not cmd.is_empty():
			if not is_nan(past):
				return {"fell_on": true, "past": past, "marched_again": true}
			to = Vector2(cmd["x"], cmd["y"])
			u.requested_move_target = to
			u.has_requested_move_target = true
			u.move_target = to.clamp(field.position, field.end)
			u.has_move_target = true
		if not is_nan(past):
			to = foes[0].position
			if u.position.distance_to(to) < 40.0:
				break   # they meet
		elif u.has_move_target:
			to = u.move_target
			u.has_move_target = u.position.distance_to(to) > 4.5
			u.march_ended_at = to
		u.position = u.position.move_toward(to, 4.5).clamp(field.position, field.end)
	return {"fell_on": not is_nan(past), "past": past, "marched_again": false}


func test_along_a_leaning_front_he_gets_round_and_is_not_sent_to_and_fro() -> void:
	for lean: float in [-38.0, -30.0, -20.0, -10.0, 0.0, 10.0, 20.0, 30.0, 38.0]:
		for onto: String in [RoundTheFlank.ONTO_FLANK, RoundTheFlank.ONTO_REAR]:
			for from: Vector2 in [Vector2(1550, 1900), Vector2(800, 1900), Vector2(50, 1900)]:
				for how: Array in [[1.0, 40, 0.0], [-1.0, 40, 0.0], [1.0, 12, 0.0], [1.0, 40, 0.8], [-1.0, 12, 0.8]]:
					var way: Dictionary = _walk(from, lean, onto, how[0], how[1], how[2])
					var which: String = "lean %s, onto the %s, from %s, %s" % [lean, onto, from, how]
					assert_true(way["fell_on"], "he falls on: " + which)
					assert_false(way["marched_again"], "and goes through with it: " + which)
					assert_gte(way["past"], -RoundTheFlank.SHIFT, "from about level with them or beyond: " + which)


func test_along_a_leaning_front_nobody_goes_where_the_field_ends_too_soon() -> void:
	var ahead: Vector2 = Vector2.UP.rotated(deg_to_rad(20))
	var out: Vector2 = RIGHT.rotated(deg_to_rad(20))
	var middle := Vector2(800, 1340)
	var line: Array = range(4).map(func(i: int) -> Unit: return _unit(i + 1, middle - ahead * 400 + out * (i * 200 - 300)))
	var foes: Array = [_unit(101, middle + ahead * 400 + out * 150, 0), _unit(102, middle + ahead * 400 - out * 150, 0)]
	for u: Unit in line:
		u.facing = ahead
	for foe: Unit in foes:
		foe.facing = -ahead
	var needs: float = LineOfFoes.furthest_out(line[3], foes[0], out, ahead, -INF, Rect2(0, 0, 1600, 2680)) - middle.dot(out)
	assert_lt(needs, 851.3 - line[3].tier_half_extents().x, "less ground than straight out from the middle")
	# The right side ends before he could be past; the corner of the field lies further out, and does not help.
	var pass_at: float = foes[0].position.x + (2.0 * line[3].tier_half_extents().x + LineOfFoes.half_along(foes[0], out)
			+ RoundTheFlank.BERTH + RoundTheFlank.SHIFT) * out.x
	assert_eq(_sent(line, foes, {"envelop_wings": "both"}, Rect2(-2000, 0, pass_at + 1995, 2680)), [[1]])
	assert_eq(_sent(line, foes, {"envelop_wings": "both"}, Rect2(-2000, 0, pass_at + 2005, 2680)), [[4], [1]])


func test_he_goes_to_the_left_as_to_the_right() -> void:
	var u: Unit = _unit(1, Vector2(550, 1300))
	var cmd: Dictionary = RoundTheFlank.order_for(u, _foes(), _task(RoundTheFlank.ONTO_FLANK, LEFT))
	assert_lt(cmd["x"], 600.0 - LineOfFoes.half_along(u, RIGHT) * 2.0 - RoundTheFlank.BERTH)


func test_he_keeps_on_the_field() -> void:
	var u: Unit = _unit(1, Vector2(700, 1300))
	var cmd: Dictionary = RoundTheFlank.order_for(u, _foes(), _task(RoundTheFlank.ONTO_FLANK, RIGHT, 1200.0))
	assert_almost_eq(cmd["x"], 1200.0 - LineOfFoes.half_along(u, RIGHT), 0.1, "his men along the very edge")
	cmd = RoundTheFlank.order_for(u, _foes(), _task(RoundTheFlank.ONTO_FLANK, RIGHT, 1000.0))
	assert_eq(cmd["target"], 101, "and no way through at all: he goes in at their end")


func test_the_unit_behind_keeps_to_its_leaders_track_until_he_turns_in() -> void:
	var foes: Array = _foes()
	var lead: Unit = _unit(1, Vector2(1400, 1000))
	var u: Unit = _unit(2, Vector2(1400, 1300))
	var task: Dictionary = _task(RoundTheFlank.ONTO_FLANK, RIGHT, 5000.0, 1)
	var cmd: Dictionary = RoundTheFlank.order_for(u, foes + [lead, u], task)
	assert_gt(cmd["y"], 1000.0 + LineOfFoes.half_along(lead, Vector2.UP), "behind the last of his men")
	lead.state = Unit.State.FIGHTING
	cmd = RoundTheFlank.order_for(u, foes + [lead, u], task)
	assert_lt(cmd["y"], 500.0, "then on by himself")


func test_he_waits_for_no_leader_who_is_behind_him_or_in_square() -> void:
	var foes: Array = _foes()
	var lead: Unit = _unit(1, Vector2(1400, 1600))
	var u: Unit = _unit(2, Vector2(1400, 1000))
	var task: Dictionary = _task(RoundTheFlank.ONTO_FLANK, RIGHT, 5000.0, 1)
	assert_lt(RoundTheFlank.order_for(u, foes + [lead, u], task)["y"], 500.0, "rallied far back")
	lead.position.y = 800.0
	lead.formation_mode = Unit.FORMATION_SQUARE
	assert_lt(RoundTheFlank.order_for(u, foes + [lead, u], task)["y"], 500.0, "in square")


func test_he_turns_in_on_the_end_unit_though_another_stands_nearer_him() -> void:
	var foes: Array = _foes()
	foes[0].position.y = 700.0
	var u: Unit = _unit(1, Vector2(1300, 690))
	var task: Dictionary = _task(RoundTheFlank.ONTO_FLANK)
	assert_eq(RoundTheFlank.order_for(u, foes, task)["target"], -1, "level with the inner unit only")
	u.position.y = 499.0
	assert_eq(RoundTheFlank.order_for(u, foes, task)["target"], 101)


func test_a_foe_come_past_his_own_line_is_not_the_end_of_theirs() -> void:
	var foes: Array = _foes() + [_unit(120, Vector2(1300, 1500), 0)]
	var u: Unit = _unit(1, Vector2(1400, 900))
	var cmd: Dictionary = RoundTheFlank.order_for(u, foes, _task(RoundTheFlank.ONTO_FLANK))
	assert_eq(cmd["target"], -1, "he does not turn back for him")
	assert_lt(cmd["y"], 500.0)


func test_his_men_facing_outward_bear_as_far_out_as_men_facing_ahead() -> void:
	var u: Unit = _unit(1, Vector2(900, 1300))
	var task: Dictionary = _task(RoundTheFlank.ONTO_FLANK)
	var facing_ahead: Dictionary = RoundTheFlank.order_for(u, _foes(), task)
	u.facing = RIGHT
	assert_eq(RoundTheFlank.order_for(u, _foes(), task), facing_ahead)


func test_archers_in_front_are_not_the_end_of_the_line() -> void:
	var foes: Array = _foes()
	var archers: Unit = _unit(110, Vector2(1300, 650), 0)
	archers.is_ranged = true
	var line: Callable = func(some: Array) -> Array: return LineOfFoes.of(some, 1, Vector2.UP, -1300.0)
	assert_eq(line.call(foes + [archers]), foes)
	assert_eq(line.call([archers]), [archers], "unless there is nobody else")
	foes[1].state = Unit.State.ROUTING
	assert_eq(line.call(foes), [foes[0]], "nor are men who run")


func test_horse_go_round_at_a_trot() -> void:
	var u: Unit = _unit(1, Vector2(900, 1300), 1, true)
	var task: Dictionary = _task(RoundTheFlank.ONTO_REAR)
	assert_eq(RoundTheFlank.order_for(u, _foes(), task)["gait"], load("res://scripts/Battle.gd").Gait.JOG)


func test_his_task_takes_him_off_a_chase_in_front_but_not_off_the_foe_he_turned_in_on() -> void:
	var foes: Array = _foes()
	var u: Unit = _unit(1, Vector2(900, 1300))
	var task: Dictionary = _task(RoundTheFlank.ONTO_FLANK)
	u.set_current_order(Order.new_attack(foes[1].uid))
	u.target_enemy = foes[1]
	assert_eq(UnitLeader.decide(u, foes + [u], task)["target"], -1, "he leaves the front to the others")
	u.position = Vector2(1200, 1300)
	assert_eq(UnitLeader.decide(u, foes + [u], task)["target"], -1, "even from outside that foe's end")
	u.position = Vector2(1300, 550)
	assert_eq(UnitLeader.decide(u, foes + [u], task), {}, "past their end already, he goes on in")
	u.position = Vector2(850, 300)
	assert_eq(UnitLeader.decide(u, foes + [u], task), {}, "and from behind them, though no longer wide")


# --- the form in a doctrine ---

func test_a_doctrine_may_name_the_form() -> void:
	var raw: Dictionary = DoctrineRegistry.doctrine("aggressive").duplicate()
	raw.merge({"envelop_wings": "both", "envelop_onto": "rear", "wing_share": 0.25})
	var d: Dictionary = DoctrineRegistry.parse_doctrine(raw)
	assert_eq([d["envelop_wings"], d["envelop_onto"], d["wing_share"]], ["both", "rear", 0.25])
	raw["envelop_onto"] = "front"
	assert_eq(DoctrineRegistry.parse_doctrine(raw), {}, "a form nobody knows")
