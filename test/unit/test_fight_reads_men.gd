extends GutTest
## The decision to fight a foe reads the men (Unit.in_melee_contact): two units are in melee contact
## while a man of each stands within the longer of their two weapons' reach of the other, or touches
## him, wherever the two regiments' centres stand. A pair with a routing side, or with no men to
## read, keeps the regiments' range.

const BattleScript = preload("res://scripts/Battle.gd")
const AT := Vector2(500, 500)
## Far apart enough that neither the regiments' contact range nor the detection range reaches: only
## the men can decide.
const APART := Vector2(0, 600)


func _unit(team: int, at: Vector2, man_at: Vector2) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = 1
	add_child_autofree(u)
	u.team = team
	u.position = at
	u.seed_sim_soldiers()
	u._sim_soldier_pos[0] = man_at
	return u


## The base range and squared centre distance the fight decision passes for `u` against `foe`.
func _meets(u: Unit, foe: Unit) -> bool:
	return u.in_melee_contact(foe, UnitTargeting.melee_contact_distance(u.attack_range, Unit.RADIUS, foe),
			u.position.distance_squared_to(foe.position))


## Mark the pair with the foe man `d` wu straight ahead of ours, and read it each way round.
func _at(ours: Unit, foe: Unit, d: float) -> Array[bool]:
	foe._sim_soldier_pos[0] = ours._sim_soldier_pos[0] + Vector2(0, d)
	ManContact.mark([ours, foe])
	return [_meets(ours, foe), _meets(foe, ours)]


func test_a_block_whose_front_man_is_in_reach_fights_though_the_centres_stand_far_apart() -> void:
	# The gentle case: a deep block walks its front rank up to a foe's, both centres far apart. The
	# unit with no orders takes the foe up and fights it the tick its man stands in reach.
	var ours := _unit(0, AT, AT + APART * 0.5)
	var foe := _unit(1, AT + APART, AT + APART * 0.5 + Vector2(0, ours.soldier_reach() - 1.0))
	ManContact.mark([ours, foe])
	assert_true(_meets(ours, foe), "the men stand in reach, so the pair is in contact")
	ours._think(1.0 / 60.0)
	assert_eq(ours.state, Unit.State.FIGHTING, "and the unit fights")
	assert_eq(ours.target_enemy, foe, "the foe whose man it stands in reach of")


func test_a_block_whose_men_stand_out_of_reach_does_not_fight_however_close_the_centres() -> void:
	# The other side of the law: centres inside the regiments' range, men out of reach. The men decide.
	var ours := _unit(0, AT, AT + Vector2(-200, 0))
	var foe := _unit(1, AT + Vector2(0, 20), AT + Vector2(200, 20))
	ManContact.mark([ours, foe])
	assert_false(_meets(ours, foe), "no man stands in reach of a foe man")
	assert_true(MeleeFrontLine.within_contact(ours, foe,
			UnitTargeting.melee_contact_distance(ours.attack_range, Unit.RADIUS, foe),
			ours.position.distance_squared_to(foe.position)), "though the regiments' range is met")
	ours._think(1.0 / 60.0)
	assert_ne(ours.state, Unit.State.FIGHTING, "so the unit does not fight")
	# The control: the same pair with the foe man brought into reach fights.
	foe._sim_soldier_pos[0] = ours._sim_soldier_pos[0] + Vector2(ours.soldier_reach() - 1.0, 0)
	ManContact.mark([ours, foe])
	ours._think(1.0 / 60.0)
	assert_eq(ours.state, Unit.State.FIGHTING, "control: with the men in reach, it fights")


func test_a_pursuer_whose_man_reaches_a_runner_keeps_the_pursuits_range() -> void:
	# A routing foe is not stood and fought where the first runner comes within reach: the pursuer
	# goes on after the runners, so the pair keeps the regiments' (pursuit) range.
	var ours := _unit(0, AT, AT + APART * 0.5)
	var foe := _unit(1, AT + APART, AT + APART * 0.5 + Vector2(0, ours.soldier_reach() - 1.0))
	foe.state = Unit.State.ROUTING
	ManContact.mark([ours, foe])
	assert_true(ours._men_meet(foe), "its man stands in reach of a runner")
	assert_false(_meets(ours, foe), "yet the centres stand beyond the pursuit's range")
	assert_false(_meets(foe, ours), "and the runner reads the pair alike")
	# The converse: centres within the pursuit's range, men out of reach, so the range decides.
	ours.position = AT
	ours._sim_soldier_pos[0] = AT + Vector2(-200, 0)
	foe.position = AT + Vector2(0, 20)
	foe._sim_soldier_pos[0] = AT + Vector2(200, 20)
	ManContact.mark([ours, foe])
	assert_false(ours._men_meet(foe), "no man stands in reach of a runner")
	assert_true(_meets(ours, foe), "yet the pursuit's range is met, so the pair is in contact")
	assert_true(_meets(foe, ours), "and the runner reads the pair alike")


func test_a_runner_past_sight_is_hunted_only_while_a_man_stands_in_reach_of_him() -> void:
	# A unit sent after routers looks for them within its detection range. One further off counts
	# only while the men are already at him, wherever the two regiments' centres stand.
	var ours := _unit(0, AT, AT + APART * 0.5)
	var foe := _unit(1, AT + APART, AT + APART * 0.5 + Vector2(0, ours.soldier_reach() - 1.0))
	foe.state = Unit.State.ROUTING
	foe.remove_from_group("units")
	foe.add_to_group("routers")
	assert_gt(APART.length(), ours.detection_range, "setup: the centres stand past detection")
	ManContact.mark([ours, foe])
	assert_eq(UnitTargeting.nearest_routing_enemy(ours), foe, "a runner in a man's reach is at hand")
	foe._sim_soldier_pos[0] += Vector2(0, 2.0 * ours.soldier_reach())
	ManContact.mark([ours, foe])
	assert_null(UnitTargeting.nearest_routing_enemy(ours), "one who has got clear is not")


func test_a_runner_reached_only_by_a_rider_on_a_chase_does_not_draw_the_troop_after_him() -> void:
	var ours := _unit(0, AT, AT + APART * 0.5)
	var foe := _unit(1, AT + APART, AT + APART * 0.5 + Vector2(0, ours.soldier_reach() - 1.0))
	ours.is_cavalry = true
	foe.state = Unit.State.ROUTING
	foe.remove_from_group("units")
	foe.add_to_group("routers")
	ManContact.mark([ours, foe])
	assert_eq(UnitTargeting.nearest_routing_enemy(ours), foe, "setup: a rider in the ranks reaches him")
	ours._sim_chase_dir = PackedVector2Array([Vector2.DOWN])
	assert_null(UnitTargeting.nearest_routing_enemy(ours), "a rider chasing leaves the troop where it is")
	ours._sim_chase_dir = PackedVector2Array([Vector2.ZERO])
	ours._sim_riding_back = PackedByteArray([1])
	assert_null(UnitTargeting.nearest_routing_enemy(ours), "and so does one riding back")
	ours._sim_riding_back = PackedByteArray([0])
	assert_eq(UnitTargeting.nearest_routing_enemy(ours), foe, "back in his place, he counts again")


func test_a_broken_archers_bow_does_not_bring_him_in_reach_of_a_troop() -> void:
	var ours := _unit(0, AT, AT + APART * 0.5)
	var bow: float = 4.0 * ours.soldier_reach()
	var foe := _unit(1, AT + APART, AT + APART * 0.5 + Vector2(0, bow - 1.0))
	foe.attack_range = bow
	foe.state = Unit.State.ROUTING
	foe.remove_from_group("units")
	foe.add_to_group("routers")
	ManContact.mark([ours, foe])
	assert_true(ours._men_meet(foe), "setup: ours stands within the runner's bowshot")
	assert_null(UnitTargeting.nearest_routing_enemy(ours), "but nobody of ours can strike him")


func test_a_runner_whose_men_are_clear_is_let_go_though_the_regiments_range_is_met() -> void:
	var ours := _unit(0, AT, AT + Vector2(-200, 0))
	var foe := _unit(1, AT + Vector2(0, 20), AT + Vector2(200, 20))
	foe.state = Unit.State.ROUTING
	foe.remove_from_group("units")
	foe.add_to_group("routers")
	ours.detection_range = 10.0   # so only contact can bring the runner in
	assert_eq(UnitTargeting.nearest_routing_enemy(ours), foe,
		"with no men read this frame, the regiments' range decides")
	ManContact.mark([ours, foe])
	assert_null(UnitTargeting.nearest_routing_enemy(ours), "with men to read, no man is in reach")


## Where `ours` stands after one tick fighting `foe`, a foe man body to body with ours's man, or,
## with `touching` false, in reach of him but clear of his body.
func _after_pressing(foe_routs: bool, touching: bool = true) -> Vector2:
	var ours := _unit(0, AT, AT + Vector2(0, 20))
	ours.facing = Vector2.DOWN
	var gap: float = ours.soldier_body_radius() if touching \
			else maxf(ours.soldier_reach(), 4.0 * ours.soldier_body_radius()) - 1.0
	var foe := _unit(1, AT + Vector2(0, 40), AT + Vector2(0, 20 + gap))
	foe.facing = Vector2.UP
	if foe_routs:
		foe.state = Unit.State.ROUTING
	ManContact.mark([ours, foe])
	assert_true(ours._men_meet(foe), "precondition: the two men stand in reach")
	assert_eq(ours._men_touch(foe), touching, "precondition: body to body exactly when asked")
	var before: Vector2 = ours.position
	ours._think(1.0 / 60.0)
	assert_eq(ours.target_enemy, foe, "precondition: the unit fights the foe")
	return ours.position - before


func test_the_press_stops_where_a_formed_foes_body_meets_its_own() -> void:
	assert_eq(_after_pressing(false), Vector2.ZERO, "the lines are closed, so the press stops")


func test_the_press_goes_on_against_a_formed_foe_in_reach_until_the_bodies_meet() -> void:
	assert_gt(_after_pressing(false, false).length(), 0.0,
			"in reach but clear of each other's bodies, the lines press on to close")


func test_the_press_goes_on_after_a_runner_who_brushes_a_pursuer() -> void:
	assert_gt(_after_pressing(true).length(), 0.0,
			"one runner at a pursuer's body does not hold the pursuit, which presses on")


## A cycle-charger of team 0 recharging against `foe`, both marked, after one _think.
func _recharge(ours: Unit, foe: Unit) -> void:
	ours.is_cavalry = true
	ours.order_mode = Unit.ORDER_CYCLE_CHARGE
	ours.target_enemy = foe
	ManContact.mark([ours, foe])
	ours._cycle_recharging = true
	ours._think(0.1)


func test_a_cycle_charge_pulls_back_until_the_men_are_clear_however_far_the_centres() -> void:
	# A deep block's front rider struck the foe's front man with the two centres beyond the centre
	# standoff: the riders still draw off, since the men, not the centres, are in contact.
	var ours := _unit(0, AT, AT + Vector2(0, 190))
	ours.is_cavalry = true
	var foe := _unit(1, AT + Vector2(0, 400), AT + Vector2(0, 190 + ours.soldier_reach() - 1.0))
	assert_gt(ours.position.distance_to(foe.position), Unit.CYCLE_CHARGE_STANDOFF,
			"precondition: the centres stand beyond the centre standoff")
	_recharge(ours, foe)
	assert_true(ours._cycle_recharging, "the men are not clear, so the pull-back goes on")
	assert_lt(ours.position.y, AT.y, "away from the foe")


func test_a_cycle_charge_ends_its_pull_back_once_the_men_are_clear_however_close_centres() -> void:
	# The converse: the centres inside the centre standoff, the men the runway clear of each other
	# (the riders' man behind their centre, the foe's beyond his): the next run starts.
	var ours := _unit(0, AT, AT + Vector2(0, -20))
	ours.is_cavalry = true
	ours.cycle_charge_runway = 218.0   # inside the 280 wu centre standoff, so the men decide
	var foe := _unit(1, AT + Vector2(0, 200), AT)
	var clear: float = ours.cycle_charge_runway_wu() + ours.soldier_body_radius() \
			+ foe.soldier_body_radius() + 1.0
	foe._sim_soldier_pos[0] = AT + Vector2(0, -20 + clear)
	assert_lt(ours.position.distance_to(foe.position), Unit.CYCLE_CHARGE_STANDOFF,
			"precondition: the centres stand inside the centre standoff")
	_recharge(ours, foe)
	assert_false(ours._cycle_recharging, "the men are clear, so the pull-back ends")
	assert_gt(ours.position.y, AT.y, "and the riders drive back in")


func test_a_cycle_charge_pulls_back_the_way_the_riders_came_not_off_the_foes_centre() -> void:
	# The riders struck running in obliquely, down and to the right, at a foe whose centre stands
	# straight below theirs: they ride back up and to the left, the way they came, where pulling
	# off the foe's centre would take them straight up.
	var ours := _unit(0, AT, AT + Vector2(0, 190))
	var foe := _unit(1, AT + Vector2(0, 400), AT + Vector2(0, 190 + ours.soldier_reach() - 1.0))
	ours.is_cavalry = true
	ours.order_mode = Unit.ORDER_CYCLE_CHARGE
	ours.target_enemy = foe
	ManContact.mark([ours, foe])
	ours._sim_body_vel[0] = Vector2(60, 60)   # closing on the foe, out of contact
	assert_false(ours._cycle_charge_tick(foe, false, 0.1), "closing: the approach drives on")
	# In contact, the strike held by the cooldown: the bodies shoved back into the foe's ranks.
	ours._sim_body_vel[0] = Vector2(20, 5)
	ours._attack_cd = 0.5
	assert_true(ours._cycle_charge_tick(foe, true, 0.1), "in contact: held, fighting")
	assert_false(ours._cycle_recharging, "no strike yet, no pull-back")
	ours._attack_cd = 0.0
	assert_true(ours._cycle_charge_tick(foe, true, 0.1), "the cooldown clears: the riders strike")
	assert_true(ours._cycle_recharging, "and turn to the pull-back")
	var run_back: Vector2 = Vector2(-1, -1).normalized()
	assert_almost_eq(ours._cycle_back.x, run_back.x, 0.001,
			"along the run they closed on, not the shove of the hold (x)")
	assert_almost_eq(ours._cycle_back.y, run_back.y, 0.001,
			"along the run they closed on, not the shove of the hold (y)")
	var before: Vector2 = ours.position
	ours._sim_body_vel[0] = Vector2.ZERO
	_recharge(ours, foe)
	var moved: Vector2 = ours.position - before
	assert_lt(moved.y, 0.0, "away from the foe")
	assert_lt(moved.x, 0.0, "and back to the left, the way the riders came")


func test_a_foe_met_as_the_riders_come_about_off_a_pull_back_is_ridden_away_from() -> void:
	# The pull-back ends with the riders still carrying its run up, away from the foe below, when
	# the foe's man rides into theirs: the next pull-back goes up again, never down into the foe.
	var ours := _unit(0, AT, AT + Vector2(0, -20))
	ours.is_cavalry = true
	ours.order_mode = Unit.ORDER_CYCLE_CHARGE
	var foe := _unit(1, AT + Vector2(0, 600), AT + Vector2(0, 500))
	ours.target_enemy = foe
	ManContact.mark([ours, foe])
	ours._cycle_recharging = true
	ours._cycle_back = Vector2.UP
	assert_false(ours._cycle_charge_tick(foe, false, 0.1), "the men are clear: the pull-back ends")
	assert_false(ours._cycle_recharging, "precondition: the pull-back is over")
	assert_eq(ours._cycle_back, Vector2.ZERO, "and its way back is forgotten")
	ours._sim_body_vel[0] = Vector2(0, -50)   # still riding up, off the foe, as they come about
	assert_false(ours._cycle_charge_tick(foe, false, 0.1), "out of contact: the approach drives on")
	assert_eq(ours._cycle_back, Vector2.ZERO, "a run away from the foe's men is not the run in")
	foe._sim_soldier_pos[0] = ours._sim_soldier_pos[0] + Vector2(0, ours.soldier_reach() - 1.0)
	ManContact.mark([ours, foe])
	assert_true(ours._cycle_charge_tick(foe, true, 0.1), "the foe rides into them: they strike")
	assert_true(ours._cycle_recharging, "and turn to the pull-back")
	assert_almost_eq(ours._cycle_back.x, Vector2.UP.x, 0.001,
			"back off the foe's man they met, away from the foe (x)")
	assert_almost_eq(ours._cycle_back.y, Vector2.UP.y, 0.001,
			"back off the foe's man they met, away from the foe (y)")
	var before: Vector2 = ours.position
	ours._sim_body_vel[0] = Vector2.ZERO
	_recharge(ours, foe)
	assert_lt(ours.position.y, before.y, "the riders pull back up, away from the foe")


func test_a_run_noted_before_the_foe_came_round_behind_is_forgotten() -> void:
	# The riders noted their way back up while running down on a foe below; the foe is now above
	# them, and they still run down, away from his men. The way back noted then would lead the next
	# pull-back up, into the foe: it is forgotten, and the strike pulls back off the man they meet.
	var ours := _unit(0, AT, AT)
	ours.is_cavalry = true
	ours.order_mode = Unit.ORDER_CYCLE_CHARGE
	var foe := _unit(1, AT + Vector2(0, -600), AT + Vector2(0, -300))
	ours.target_enemy = foe
	ManContact.mark([ours, foe])
	ours._cycle_back = Vector2.UP   # noted off the run down, before the foe came round
	ours._sim_body_vel[0] = Vector2(0, 50)   # still running down, away from the foe's men
	assert_false(ours._cycle_charge_tick(foe, false, 0.1), "out of contact: the approach drives on")
	assert_eq(ours._cycle_back, Vector2.ZERO, "a run away from the foe's men leaves no way back")
	foe._sim_soldier_pos[0] = ours._sim_soldier_pos[0] + Vector2(0, -(ours.soldier_reach() - 1.0))
	ManContact.mark([ours, foe])
	assert_true(ours._cycle_charge_tick(foe, true, 0.1), "the foe rides into them: they strike")
	assert_true(ours._cycle_recharging, "and turn to the pull-back")
	assert_almost_eq(ours._cycle_back.x, Vector2.DOWN.x, 0.001, "back off the man they met (x)")
	assert_almost_eq(ours._cycle_back.y, Vector2.DOWN.y, 0.001, "down, away from the foe (y)")


func test_a_run_is_noted_only_off_marks_filled_this_frame() -> void:
	# Marks from an earlier frame are not read (reads_men_this_frame): the pair is measured between
	# the regiments, whose pull-back takes no run, so none is noted off the men those marks filed.
	var ours := _unit(0, AT, AT + Vector2(0, 190))
	var foe := _unit(1, AT + Vector2(0, 400), AT + Vector2(0, 300))
	ours.is_cavalry = true
	ours.order_mode = Unit.ORDER_CYCLE_CHARGE
	ours.target_enemy = foe
	ManContact.mark([ours, foe])
	ours._sim_body_vel[0] = Vector2(0, 60)   # closing on the foe's men
	ours._cycle_charge_tick(foe, false, 0.1)
	assert_almost_eq(ours._cycle_back.y, -1.0, 0.001, "control: off this frame's marks, it is noted")
	ours._cycle_back = Vector2.ZERO
	ours._in_reach_frame -= 1
	foe._in_reach_frame -= 1
	ours._cycle_charge_tick(foe, false, 0.1)
	assert_eq(ours._cycle_back, Vector2.ZERO, "off stale marks, nothing is noted")
	ours._sim_soldier_facing[0] = Vector2.RIGHT   # the riders' own back: left, not up off the men
	var met_back: Vector2 = ours._met_back(foe)
	assert_almost_eq(met_back.x, -1.0, 0.001, "the way back as the men meet is the riders' own (x)")
	assert_almost_eq(met_back.y, 0.0, 0.001, "not read off the stale men (y)")


## A cycle-charger of team 0 whose man stands at AT, running down on a foe below (uid 2) and so
## noting its way back up off that foe, with a second foe (uid 3) whose man stands at AT +
## `foe_b_man`. Returns [ours, foe_a, foe_b], all three marked.
func _two_foes(foe_b_man: Vector2) -> Array[Unit]:
	var ours := _unit(0, AT, AT)
	ours.uid = 1
	ours.is_cavalry = true
	ours.order_mode = Unit.ORDER_CYCLE_CHARGE
	var foe_a := _unit(1, AT + Vector2(0, 600), AT + Vector2(0, 300))
	foe_a.uid = 2
	var foe_b := _unit(1, AT + Vector2(0, -600), AT + foe_b_man)
	foe_b.uid = 3
	ours.target_enemy = foe_a
	ManContact.mark([ours, foe_a, foe_b])
	ours._sim_body_vel[0] = Vector2(0, 50)   # running down on foe_a's men
	assert_false(ours._cycle_charge_tick(foe_a, false, 0.1), "closing on foe_a: the approach drives on")
	assert_almost_eq(ours._cycle_back.y, -1.0, 0.001, "precondition: the way back up off foe_a is noted")
	return [ours, foe_a, foe_b]


func test_a_way_back_leading_into_a_foe_met_in_contact_turns_clear_of_both_foes() -> void:
	# The riders noted their way back up off foe_a below; foe_b's man, straight above them, is met on
	# the same tick. Up leads into foe_b and down into foe_a: the strike pulls back square to both.
	var units := _two_foes(Vector2.ZERO)
	var ours: Unit = units[0]
	var foe_b: Unit = units[2]
	foe_b._sim_soldier_pos[0] = ours._sim_soldier_pos[0] + Vector2(0, -(ours.soldier_reach() - 1.0))
	ManContact.mark(units)
	ours.target_enemy = foe_b
	ours._attack_cd = 0.0
	assert_true(ours._cycle_charge_tick(foe_b, true, 0.1), "foe_b met in contact: the riders strike")
	assert_true(ours._cycle_recharging, "and turn to the pull-back")
	assert_almost_eq(ours._cycle_back.x, -1.0, 0.001, "square to both foes' men (x)")
	assert_almost_eq(ours._cycle_back.y, 0.0, 0.001, "neither up into foe_b nor down into foe_a (y)")


func test_a_pull_back_goes_on_square_to_a_new_foe_not_into_it() -> void:
	# The riders struck foe_a below and pull back up; foe_b, whose man stands up and to the right of
	# theirs and out of contact, is the foe now. The pull-back goes on, since the riders still need
	# their runway; its way back up leads toward foe_b's man, so the part toward him is taken out and
	# the rest kept: up and to the left, square to him and still away from foe_a.
	var b_man := Vector2(60, -100)
	var units := _two_foes(b_man)
	var ours: Unit = units[0]
	var foe_b: Unit = units[2]
	ours._cycle_recharging = true   # struck foe_a, pulling back up off it
	ours.target_enemy = foe_b
	var before: Vector2 = ours.position
	assert_true(ours._cycle_charge_tick(foe_b, false, 0.1), "the pull-back goes on")
	assert_true(ours._cycle_recharging, "its phase is kept")
	assert_eq(ours._cycle_foe_uid, foe_b.uid, "foe_b is the foe now")
	var to_b: Vector2 = b_man.normalized()
	var square: Vector2 = (Vector2.UP - to_b * Vector2.UP.dot(to_b)).normalized()
	assert_almost_eq(ours._cycle_back.x, square.x, 0.001, "square to foe_b's man (x)")
	assert_almost_eq(ours._cycle_back.y, square.y, 0.001, "square to foe_b's man (y)")
	var moved: Vector2 = ours.position - before
	assert_gt(moved.length(), 0.0, "the riders move")
	assert_lte(moved.normalized().dot(to_b), 0.001, "not toward foe_b's man")
	assert_lt(moved.y, 0.0, "and up, away from foe_a")


func test_a_pull_back_among_two_foes_men_turns_clear_of_both_and_settles() -> void:
	# The riders held through a cooldown against foe_a, whose man stands in reach below theirs, and
	# pull back up and to the left the way they came; foe_b's man stands in reach up and to the left,
	# and foe_b is now nearest. That way back leads into foe_b, and the way off foe_b's man alone
	# (_met_back) would lead into foe_a: it turns to a way that leads toward neither man, and keeps it
	# as the nearest foe flips back to foe_a and again to foe_b.
	var units := _two_foes(Vector2(0, -600))
	var ours: Unit = units[0]
	var foe_a: Unit = units[1]
	var foe_b: Unit = units[2]
	var reach: float = ours.soldier_reach() - 1.0
	foe_a._sim_soldier_pos[0] = AT + Vector2(0, reach)
	foe_b._sim_soldier_pos[0] = AT + Vector2(-0.6, -0.8) * reach
	ours._cycle_back = Vector2(-1, -1).normalized()   # the way they came in on foe_a
	ours._cycle_recharging = true
	ours._cycle_foe_uid = foe_a.uid
	var to_a: Vector2 = (foe_a._sim_soldier_pos[0] - ours._sim_soldier_pos[0]).normalized()
	var to_b: Vector2 = (foe_b._sim_soldier_pos[0] - ours._sim_soldier_pos[0]).normalized()
	assert_gt(ours._cycle_back.dot(to_b), 0.0, "precondition: the way they came leads into foe_b")
	var settled := Vector2.ZERO
	for foe: Unit in [foe_b, foe_a, foe_b]:
		ours.target_enemy = foe
		ManContact.mark(units)
		ours._cycle_charge_tick(foe, false, 0.1)
		assert_true(ours._cycle_recharging, "the pull-back goes on")
		assert_lte(ours._cycle_back.dot(to_a), 0.000001, "its way back leads not toward foe_a's man")
		assert_lte(ours._cycle_back.dot(to_b), 0.000001, "nor toward foe_b's man")
		if settled == Vector2.ZERO:
			settled = ours._cycle_back
		assert_almost_eq(ours._cycle_back.x, settled.x, 0.001, "and holds as the foes flip (x)")
		assert_almost_eq(ours._cycle_back.y, settled.y, 0.001, "and holds as the foes flip (y)")


## The way nearest `way` clear of the bearings `to_b` and `to_a`, ZERO for none.
func _clear(way: Vector2, to_b: Vector2, to_a: Vector2) -> Vector2:
	var toward: Array[Vector2] = [to_b, to_a]
	return WayOffFoes.clear_of(way, toward.filter(func(v: Vector2) -> bool: return v != Vector2.ZERO))


func _assert_way(got: Vector2, want: Vector2, what: String) -> void:
	assert_almost_eq(got.x, want.x, 0.001, what + " (x)")
	assert_almost_eq(got.y, want.y, 0.001, what + " (y)")


func test_a_way_clear_of_both_with_no_last_foe_turns_square_to_the_new_one() -> void:
	var to_b := Vector2(60, -100).normalized()
	var want: Vector2 = (Vector2.UP - to_b * Vector2.UP.dot(to_b)).normalized()
	_assert_way(_clear(Vector2.UP, to_b, Vector2.ZERO), want,
			"the part toward the new foe is taken out, the rest kept")


func test_a_way_clear_of_both_where_the_wedge_is_nearer_square_to_the_last_foe() -> void:
	# The two men more than a right angle apart, and the way nearer the side square to the last foe:
	# square to the new foe would lead toward the last, so the result is square to the last foe's
	# man and away from the new foe's (off_a).
	var to_a := Vector2.DOWN
	var to_b := Vector2(-0.8, -0.6)
	var way: Vector2 = (Vector2(-0.6, 0.8) * 0.9 + to_b * 0.3).normalized()
	assert_gt(way.dot(to_b), 0.0, "precondition: the way leads toward the new foe's man")
	var got: Vector2 = _clear(way, to_b, to_a)
	_assert_way(got, Vector2.RIGHT, "square to the last foe's man, away from the new foe's")


func test_a_way_clear_of_both_where_the_wedge_is_nearer_square_to_the_new_foe() -> void:
	var to_a := Vector2.DOWN
	var to_b := Vector2(-0.6, -0.8)
	var got: Vector2 = _clear(Vector2(-1, -1).normalized(), to_b, to_a)
	_assert_way(got, Vector2(0.8, -0.6), "square to the new foe's man, away from the last foe's")


func test_a_way_clear_of_both_with_opposite_bearings_turns_square_to_both() -> void:
	var got: Vector2 = _clear(Vector2(0.2, -1).normalized(), Vector2.UP, Vector2.DOWN)
	_assert_way(got, Vector2.RIGHT, "square to both, on the side the way leaned to")


func test_a_way_clear_of_both_with_a_way_straight_at_the_new_foe() -> void:
	_assert_way(_clear(Vector2.UP, Vector2.UP, Vector2.ZERO), Vector2.UP.orthogonal(),
			"with no last foe, to the new foe's left")
	_assert_way(_clear(Vector2.UP, Vector2.UP, Vector2.LEFT), Vector2.RIGHT,
			"with a last foe to that side, to the other side")


func test_a_way_clear_of_both_with_both_men_on_one_ray_turns_to_the_side_the_way_leans() -> void:
	# The two men stand on the same bearing (the same vector), so each side's lead on the other
	# computes to exactly 0 and neither separates the sides: the way turns square to it on the side
	# it leans to (45 degrees), not 135.
	var to_b: Vector2 = Vector2(1, 3).normalized()
	var way: Vector2 = (to_b * 0.7 - to_b.orthogonal() * 0.7).normalized()
	var got: Vector2 = _clear(way, to_b, to_b)
	_assert_way(got, -to_b.orthogonal(), "square to the one bearing, on the way's side")
	assert_gt(got.dot(way), 0.7, "a 45-degree turn, not 135")


func test_a_way_clear_of_both_with_no_new_foe_reads_the_last_one_alone() -> void:
	var got: Vector2 = _clear(Vector2.RIGHT, Vector2.ZERO, Vector2.RIGHT)
	assert_almost_eq(got.length(), 1.0, 0.001, "a way, never none")
	assert_almost_eq(got.dot(Vector2.RIGHT), 0.0, 0.001, "square to the last foe's man it led at")
	_assert_way(_clear(Vector2.LEFT, Vector2.ZERO, Vector2.RIGHT), Vector2.LEFT,
			"a way leading away from the last foe's man is kept")
	_assert_way(_clear(Vector2(3, 4), Vector2.ZERO, Vector2.ZERO), Vector2(0.6, 0.8),
			"with no bearing at all, the way is kept, normalized")
	assert_eq(_clear(Vector2.ZERO, Vector2.ZERO, Vector2.RIGHT), Vector2.ZERO,
			"no way and no new foe's man: still no way")


func test_a_dead_last_foe_does_not_bend_the_way_back() -> void:
	# The riders, not yet pulling back, hold a way back noted against foe_a, whose man stands in
	# reach below theirs. foe_a dies (out of play, his node left until the frame ends, as every
	# death leaves it), and on the same frame foe_b's man stands in reach up and to the left, along
	# that way back. The riders strike foe_b: a strike keeps a way back already noted, so the
	# pull-back takes the way turned off foe_b's man alone, on the side it leaned to, toward where
	# foe_a's man lay. foe_a is out of play, so his man is not read.
	var ours := _unit(0, AT, AT)
	ours.uid = 1
	ours.is_cavalry = true
	ours.order_mode = Unit.ORDER_CYCLE_CHARGE
	var reach: float = ours.soldier_reach() - 1.0
	var foe_a := _unit(1, AT + Vector2(0, 60), AT + Vector2(0, reach))
	foe_a.uid = 2
	var to_b := Vector2(-0.6, -0.8)
	var foe_b := _unit(1, AT + to_b * 60.0, AT + to_b * reach)
	foe_b.uid = 3
	ManContact.mark([ours, foe_a, foe_b])
	var came: Vector2 = Vector2(-1, -1).normalized()
	ours._cycle_back = came
	ours._cycle_foe_uid = foe_a.uid
	ours._attack_cd = 0.0
	assert_gt(came.dot(to_b), 0.0, "precondition: the way back leads toward foe_b's man")
	foe_a._remove_from_play()
	ours._physics_process(1.0 / 60.0)
	assert_eq(ours._cycle_foe_uid, foe_b.uid, "precondition: foe_b is the foe fought")
	assert_true(ours._cycle_recharging, "precondition: the riders strike foe_b and pull back")
	_assert_way(ours._cycle_back, (came - to_b * came.dot(to_b)).normalized(),
			"square to foe_b's man alone, foe_a's man not read")


func test_a_pull_back_with_no_foe_taken_yet_adopts_the_foe_and_forgets_nothing() -> void:
	# An older snapshot carries no foe for the way back (-1): the first tick adopts the foe fought and
	# keeps the pull-back and its way back as they stood.
	var ours := _unit(0, AT, AT)
	ours.is_cavalry = true
	ours.order_mode = Unit.ORDER_CYCLE_CHARGE
	var foe := _unit(1, AT + Vector2(0, 200), AT + Vector2(0, 40))
	foe.uid = 2
	ours.target_enemy = foe
	ManContact.mark([ours, foe])
	ours._cycle_recharging = true
	ours._cycle_back = Vector2(-1, -1).normalized()
	assert_eq(ours._cycle_foe_uid, -1, "precondition: no foe taken yet")
	assert_true(ours._cycle_charge_tick(foe, false, 0.1), "the pull-back goes on")
	assert_eq(ours._cycle_foe_uid, foe.uid, "the foe is adopted")
	assert_true(ours._cycle_recharging, "the pull-back is kept")
	assert_almost_eq(ours._cycle_back.x, Vector2(-1, -1).normalized().x, 0.001, "its way back (x)")
	assert_almost_eq(ours._cycle_back.y, Vector2(-1, -1).normalized().y, 0.001, "its way back (y)")


func test_a_nearer_foe_mid_pull_back_keeps_the_riders_pulling_back_away_from_both() -> void:
	# No foe committed: each tick the nearest is fought. The riders pull back up off foe_a below them,
	# turned about so they face up; foe_b, beside foe_a, comes to stand nearer, then foe_a again. The
	# pull-back goes on through each change, up, away from both foes: never down off the riders' own
	# back, which would lead them into the two. The way back up leads toward neither foe's man, so it
	# is kept as it is through every change, not taken again off whichever foe is nearest.
	var ours := _unit(0, AT, AT)
	ours.uid = 1
	ours.is_cavalry = true
	ours.order_mode = Unit.ORDER_CYCLE_CHARGE
	ours.facing = Vector2.UP
	ours._sim_soldier_facing[0] = Vector2.UP
	var foe_a := _unit(1, AT + Vector2(0, 120), AT + Vector2(0, 40))
	foe_a.uid = 2
	var foe_b := _unit(1, AT + Vector2(40, 160), AT + Vector2(30, 45))
	foe_b.uid = 3
	ours._cycle_recharging = true
	ours._cycle_back = Vector2.UP
	ours._cycle_foe_uid = foe_a.uid
	for nearer: Unit in [foe_a, foe_b, foe_a]:
		var other: Unit = foe_b if nearer == foe_a else foe_a
		nearer.position = ours.position + Vector2(0, 120)
		other.position = ours.position + Vector2(40, 160)
		ours.target_enemy = null
		ManContact.mark([ours, foe_a, foe_b])
		var before: Vector2 = ours.position
		ours._think(0.1)
		assert_eq(ours._cycle_foe_uid, nearer.uid, "the nearest foe is the one fought")
		assert_true(ours._cycle_recharging, "the pull-back goes on through the change")
		for foe: Unit in [foe_a, foe_b]:
			var toward: Vector2 = foe._sim_soldier_pos[0] - ours._sim_soldier_pos[0]
			assert_lt(ours._cycle_back.dot(toward), 0.0, "its way back leads away from each foe's man")
		assert_eq(ours._cycle_back, Vector2.UP, "kept as it was, leading toward neither")
		assert_lt(ours.position.y, before.y, "and the riders ride up, away from both")


func test_a_rout_forgets_the_cycle_charge_pull_back() -> void:
	# A rallied cycle-charger drives in afresh: the pull-back and its way back die with the rout.
	var ours: Unit = Unit.new()   # off the tree, so the rout spawns no shockwave to outlive the test
	autofree(ours)
	ours.order_mode = Unit.ORDER_CYCLE_CHARGE
	ours._cycle_recharging = true
	ours._cycle_back = Vector2.UP
	ours._rout()
	assert_eq(ours.state, Unit.State.ROUTING, "precondition: the unit routs")
	assert_false(ours._cycle_recharging, "no pull-back carries through the rout")
	assert_eq(ours._cycle_back, Vector2.ZERO, "nor its way back")


func test_a_queued_leg_becoming_current_restarts_the_cycle_charge() -> void:
	# A queued leg promoted to current marches, so its first tick runs no cycle charge and forgets
	# the loop: it drives in, noting its way back off its own next run.
	var ours := _unit(0, AT, AT)
	# Start in another stance, so the cycle-charge stance below can only come from the promotion.
	ours.order_mode = Unit.ORDER_HOLD
	ours.orders = [Order.new_move(AT + Vector2(0, 10)),
			Order.new_move(AT + Vector2(0, 20), Unit.ORDER_CYCLE_CHARGE)]
	ours.current_order = ours.orders[0]
	ours._cycle_recharging = true
	ours._cycle_back = Vector2.UP
	ours.retire_current_order()
	assert_eq(ours.order_mode, Unit.ORDER_CYCLE_CHARGE, "the queued cycle-charge leg was promoted")
	assert_true(ours.has_move_target, "precondition: the promoted leg marches")
	ours._physics_process(1.0 / 60.0)
	assert_false(ours._cycle_recharging, "the promoted leg drives in")
	assert_eq(ours._cycle_back, Vector2.ZERO, "and notes its own way back")


## A cycle-charger of four men at AT under an attack order on a foe, struck and pulling back up off
## it, in the state the order's end must not leave behind.
func _pulling_back() -> Unit:
	var ours: Unit = Unit.new()
	ours.max_soldiers = 4
	add_child_autofree(ours)
	ours.uid = 1
	ours.position = AT
	ours.seed_sim_soldiers()
	ours.is_cavalry = true
	ours.order_mode = Unit.ORDER_CYCLE_CHARGE
	var foe := _unit(1, AT + Vector2(0, 600), AT + Vector2(0, 300))
	foe.uid = 2
	ours.target_enemy = foe
	ours.set_current_order(Order.new_attack(foe.uid, Unit.ORDER_CYCLE_CHARGE))
	ours._cycle_recharging = true
	ours._cycle_back = Vector2.UP
	return ours


func _assert_forgotten(ours: Unit, how: String) -> void:
	assert_eq(ours.order_mode, Unit.ORDER_CYCLE_CHARGE, "precondition: the stance stands after " + how)
	assert_false(ours._cycle_recharging, how + " ends the pull-back")
	assert_eq(ours._cycle_back, Vector2.ZERO, how + " forgets its way back")


## The pace `ours` comes up to in the first half second of a pull-back.
func _pull_back_pace(canter: float) -> float:
	var ours := _pulling_back()
	ours.canter_speed = canter
	ours.accel = 600.0   # at pace well before he has to brake
	ours.decel = 600.0
	ours.target_enemy.position = AT + Vector2(0, 60)
	ours.target_enemy._sim_soldier_pos[0] = AT + Vector2(0, 40)
	var top: float = 0.0
	for i in range(30):
		ours._physics_process(1.0 / 60.0)
		assert_true(ours._cycle_recharging, "precondition: still pulling back, tick %d" % i)
		top = maxf(top, ours._current_speed)
	return top


func test_riders_pull_back_from_a_charge_at_their_canter() -> void:
	# A trot is no faster than men on foot run, so the foot they had charged kept up with them.
	assert_almost_eq(_pull_back_pace(100.0), 100.0, 0.5)


func test_a_type_with_no_canter_pulls_back_at_its_trot() -> void:
	var trot: float = _pulling_back().jog_speed
	assert_almost_eq(_pull_back_pace(0.0), trot, 0.5)


func _assert_draws_off_still(ours: Unit, how: String) -> void:
	assert_eq(ours.order_mode, Unit.ORDER_CYCLE_CHARGE, "precondition: the stance stands after " + how)
	assert_true(ours._cycle_recharging, "%s with nothing to follow leaves the riders drawing off" % how)
	assert_eq(ours._cycle_back, Vector2.UP, "the way they came")


func test_a_cancelled_order_with_nothing_behind_it_leaves_the_riders_drawing_off() -> void:
	var ours := _pulling_back()
	ours.cancel_order_at(0)
	assert_null(ours.current_order, "precondition: no queued leg is promoted")
	_assert_draws_off_still(ours, "a cancel")


func test_riders_whose_attack_was_cancelled_draw_off_past_where_they_would_pick_the_foe_again() -> void:
	var ours := _pulling_back()
	var foe: Unit = ours.target_enemy
	ours._cycle_foe_uid = foe.uid
	ours.detection_range = 100.0
	ours.cycle_charge_runway = 600.0
	ours.cancel_order_at(0)
	ManContact.mark([ours, foe])
	assert_null(UnitTargeting.current_target(ours), "precondition: he is too far off to be picked")
	var from: float = ours.position.y
	for _i in range(3):
		ours._think(1.0 / 60.0)
	assert_true(ours._cycle_recharging, "they still draw off")
	assert_lt(ours.position.y, from, "back the way they came")
	ours.cycle_charge_runway = 0.0
	ours._think(1.0 / 60.0)
	assert_false(ours._cycle_recharging, "and stop once they have their run")


func test_a_cancelled_order_with_a_leg_behind_it_forgets_the_pull_back() -> void:
	var ours := _pulling_back()
	ours.append_order(Order.new_move(AT + Vector2(0, -50), Unit.ORDER_CYCLE_CHARGE))
	ours.cancel_order_at(0)
	assert_not_null(ours.current_order, "precondition: the queued leg is promoted")
	_assert_forgotten(ours, "a cancel")


func test_a_disengage_forgets_the_cycle_charge_pull_back() -> void:
	var ours := _pulling_back()
	ours.state = Unit.State.FIGHTING
	ours.disengage()
	assert_true(ours.has_move_target, "precondition: the unit steps back")
	_assert_forgotten(ours, "a disengage")


func test_a_disengage_with_sacrifice_forgets_the_cycle_charge_pull_back() -> void:
	var ours := _pulling_back()
	ours.state = Unit.State.FIGHTING
	var out: Dictionary = ours.disengage_with_sacrifice()
	assert_gt(int(out["sacrifice_count"]), 0, "precondition: the rearguard splits off")
	_assert_forgotten(ours, "a disengage with sacrifice")


func test_a_drill_step_forgets_the_cycle_charge_pull_back() -> void:
	var ours := _pulling_back()
	ours.state = Unit.State.MOVING
	var b = BattleScript.new()
	autofree(b)
	b._by_uid[ours.uid] = ours
	b._apply_order_cmd({"units": [ours.uid], "target": BattleScript.ORDER_NUDGE, "x": 0.0,
			"y": 0.0, "frontage": BattleScript.NudgeDir.BACK})
	assert_true(ours.has_move_target, "precondition: the unit steps")
	_assert_forgotten(ours, "a drill step")


func test_an_idle_cycle_chargers_disengage_and_drill_step_forget_its_pull_back() -> void:
	# A unit cycle-charging under the bare stance has no current order for _interrupt_current_order
	# to replace: the step it takes runs no cycle charge, and that tick forgets the pull-back.
	var ours := _pulling_back()
	ours.clear_orders()
	ours._cycle_recharging = true
	ours._cycle_back = Vector2.UP
	ours.state = Unit.State.FIGHTING
	ours.disengage()
	assert_true(ours.has_move_target, "precondition: the idle unit steps back")
	ours._physics_process(1.0 / 60.0)
	_assert_forgotten(ours, "an idle unit's disengage")
	ours.clear_orders()
	ours.has_move_target = false
	ours._cycle_recharging = true
	ours._cycle_back = Vector2.UP
	ours.state = Unit.State.MOVING
	var b = BattleScript.new()
	autofree(b)
	b._by_uid[ours.uid] = ours
	b._apply_order_cmd({"units": [ours.uid], "target": BattleScript.ORDER_NUDGE, "x": 0.0,
			"y": 0.0, "frontage": BattleScript.NudgeDir.BACK})
	assert_true(ours.has_move_target, "precondition: the idle unit steps")
	# The step's response beat holds the unit, the loop with it; the first tick that acts on the
	# step finds it marching off the foe and forgets the loop.
	var ticks := 0
	while ours._order_response_timer > 0.0 and ticks < 120:
		ours._physics_process(1.0 / 60.0)
		ticks += 1
	assert_eq(ours._order_response_timer, 0.0, "precondition: the step's response beat ran out")
	_assert_forgotten(ours, "an idle unit's drill step")


func test_an_idle_units_weapon_switch_leaves_its_pull_back_under_way() -> void:
	# The instantaneous writes run set_current_order on an idle unit, and leave its movement alone:
	# a cycle-charger pulling back under the bare stance goes on pulling back.
	var ours := _pulling_back()
	ours.clear_orders()
	ours._cycle_recharging = true
	ours._cycle_back = Vector2.UP
	ours.set_current_order(Order.new_switch_weapon(ours.weapon_type_id))
	assert_true(ours._cycle_recharging, "the pull-back goes on")
	assert_eq(ours._cycle_back, Vector2.UP, "along its way back")


## A cycle-charger drawing off, under an attack that its guard ends on its first tick.
func _drawing_off_as_the_guard_fires() -> Unit:
	var ours := _pulling_back()
	ours.current_order.guard = Order.Guard.TICKS_ELAPSED
	ours.current_order.guard_param = 1.0
	return ours


func test_riders_whose_attack_ends_by_its_guard_draw_off_before_they_charge_again() -> void:
	var ours := _drawing_off_as_the_guard_fires()
	ours._update_current_order()
	assert_null(ours.current_order, "precondition: the guard retired the order")
	_assert_draws_off_still(ours, "a guard's retire")


func test_a_guard_that_brings_the_next_order_up_forgets_the_pull_back() -> void:
	var ours := _drawing_off_as_the_guard_fires()
	ours.append_order(Order.new_move(AT + Vector2(0, -50), Unit.ORDER_CYCLE_CHARGE))
	ours._update_current_order()
	assert_not_null(ours.current_order, "precondition: the queued leg is promoted")
	_assert_forgotten(ours, "a guard's retire")


## With a man of a third foe in reach, the way back turned for the second does not lead into him.
func test_a_pull_back_among_three_foes_men_turns_clear_of_all_three() -> void:
	var units := _two_foes(Vector2(0, -600))
	var ours: Unit = units[0]
	var third := _unit(1, AT + Vector2(-600, 0), AT)
	third.uid = 4
	units.append(third)
	var reach: float = ours.soldier_reach() - 1.0
	# The foe fought last stands below, the new one above and to the left; the third, above, lies
	# along the nearest way clear of those two, up and to the right.
	var at: Array[Vector2] = [Vector2(0, 1), Vector2(-0.6, -0.8), Vector2(-0.1, -1).normalized()]
	for i in range(3):
		units[i + 1]._sim_soldier_pos[0] = AT + at[i] * reach
	ours._cycle_back = Vector2(-1, -0.3).normalized()
	ours._cycle_recharging = true
	ours._cycle_foe_uid = units[1].uid
	ManContact.mark(units)
	assert_gt(_clear(ours._cycle_back, at[1], at[0]).dot(at[2]), 0.0,
			"precondition: a way clear of the first two leads toward the third")
	ours.target_enemy = units[2]
	ours._cycle_charge_tick(units[2], false, 0.1)
	for toward in at:
		assert_lte(ours._cycle_back.dot(toward), 0.000001, "its way back leads toward no foe's man")


func test_riders_with_men_all_round_go_out_by_the_widest_gap() -> void:
	var round_them: Array[Vector2] = [Vector2.RIGHT, Vector2.UP, Vector2.LEFT, Vector2(0.1, 1).normalized()]
	var out: Vector2 = WayOffFoes.clear_of(Vector2(1, -1), round_them)
	_assert_way(out, (Vector2.LEFT + round_them[3]).normalized(), "between the left man and the one below")


func test_a_pull_back_ridden_tick_after_tick_is_kept() -> void:
	# The loop's state lives while the cycle charge runs: each tick of the pull-back keeps it.
	var ours := _pulling_back()
	var foe: Unit = ours.target_enemy
	foe.position = AT + Vector2(0, 60)
	foe._sim_soldier_pos[0] = AT + Vector2(0, 40)
	var start: Vector2 = ours.position
	for i in range(5):
		ours._physics_process(1.0 / 60.0)
		assert_true(ours._cycle_recharging, "the pull-back goes on, tick %d" % i)
		assert_eq(ours._cycle_foe_uid, foe.uid, "against the foe it struck, tick %d" % i)
	assert_lt(ours.position.y, start.y, "the riders ride back, up off the foe")


func test_a_hold_through_the_cooldown_keeps_the_way_back() -> void:
	# In contact with the strike not yet due, the riders hold and fight: the loop runs, so the way
	# back noted as they met is kept until the strike starts the pull-back.
	var ours := _pulling_back()
	var foe: Unit = ours.target_enemy
	foe.position = AT + Vector2(0, 30)
	foe._sim_soldier_pos[0] = AT + Vector2(0, 10)
	ours._cycle_recharging = false
	ours._cycle_back = Vector2.UP
	ours._attack_cd = 10.0
	for i in range(3):
		ours._physics_process(1.0 / 60.0)
		assert_eq(ours.state, Unit.State.FIGHTING, "precondition: the riders hold in contact")
		assert_false(ours._cycle_recharging, "no strike yet, tick %d" % i)
		assert_eq(ours._cycle_back, Vector2.UP, "the way back is kept, tick %d" % i)


func test_a_pull_back_held_by_the_orders_response_beat_is_kept() -> void:
	# Riders fighting when the cycle-charge order reaches them act on it at once, as a fighting
	# unit does; once they peel off into the pull-back they are no longer fighting, and the order's
	# response beat holds them. The beat holds the pull-back where it stands: it does not end it.
	var ours := _pulling_back()
	var foe: Unit = ours.target_enemy
	foe.position = AT + Vector2(0, 30)
	foe._sim_soldier_pos[0] = AT + Vector2(0, 10)
	ours._cycle_recharging = false
	ours._cycle_back = Vector2.ZERO
	ours._attack_cd = 0.0
	ours.state = Unit.State.FIGHTING
	ours.start_order_response()
	ours._physics_process(1.0 / 60.0)
	assert_true(ours._cycle_recharging, "precondition: the fighting riders strike at once")
	var ticks := 0
	while ours.state == Unit.State.FIGHTING and ticks < 5:
		ours._physics_process(1.0 / 60.0)
		ticks += 1
	assert_ne(ours.state, Unit.State.FIGHTING, "precondition: the riders peel off")
	var back: Vector2 = ours._cycle_back
	ours._physics_process(1.0 / 60.0)
	assert_gt(ours._order_response_timer, 0.0, "precondition: the response beat still holds them")
	assert_true(ours._cycle_recharging, "the held pull-back is kept")
	assert_eq(ours._cycle_back, back, "along its way back")
	assert_ne(back, Vector2.ZERO, "precondition: a way back was noted")


func test_a_foe_dying_within_the_response_beat_leaves_no_pull_back_for_the_next_foe() -> void:
	# As above, the beat holds the riders mid-pull-back; the foe they struck is cut down within it,
	# and another stands in range, off to the side and inside the standoff, when the beat runs out.
	# The pull-back was from the dead foe's men: the riders do not ride away from the new one.
	var ours := _pulling_back()
	var foe_a: Unit = ours.target_enemy
	foe_a.position = AT + Vector2(0, 30)
	foe_a._sim_soldier_pos[0] = AT + Vector2(0, 10)
	ours._cycle_recharging = false
	ours._cycle_back = Vector2.ZERO
	ours._attack_cd = 0.0
	ours.state = Unit.State.FIGHTING
	ours.start_order_response()
	ours._physics_process(1.0 / 60.0)
	assert_true(ours._cycle_recharging, "precondition: the fighting riders strike at once")
	var ticks := 0
	while ours.state == Unit.State.FIGHTING and ticks < 5:
		ours._physics_process(1.0 / 60.0)
		ticks += 1
	assert_ne(ours.state, Unit.State.FIGHTING, "precondition: the riders peel off")
	assert_gt(ours._order_response_timer, 0.0, "precondition: the response beat holds them")
	assert_true(ours._cycle_recharging, "precondition: the pull-back is under way")
	foe_a.free()   # as the death's queue_free lands between ticks
	var foe_b := _unit(1, AT + Vector2(150, 0), AT + Vector2(120, 0))
	foe_b.uid = 3
	ticks = 0
	while ours._order_response_timer > 0.0 and ticks < 120:
		ours._physics_process(1.0 / 60.0)
		ticks += 1
	assert_eq(ours._order_response_timer, 0.0, "precondition: the response beat ran out")
	ours._physics_process(1.0 / 60.0)
	assert_false(ours._cycle_recharging, "the new foe is not pulled back from")


## A cycle-charger under the bare stance mid-pull-back off foe uid 2 below it (no order, no foe
## committed, no march), so a standalone drill may be ordered. Returns [ours, foe]. Its IDLE state
## is a test convenience: in play a pull-back is never IDLE (see _forget_cycle_charge), but a drill
## asks only _can_drill, which refuses a FIGHTING block and not a MOVING one, so a moving
## pull-back takes the drill just the same.
func _idle_pulling_back() -> Array[Unit]:
	var ours := _pulling_back()
	var foe: Unit = ours.target_enemy
	ours.clear_orders()
	ours.target_enemy = null
	ours.state = Unit.State.IDLE
	ours._cycle_recharging = true
	ours._cycle_back = Vector2.UP
	ours._cycle_foe_uid = foe.uid
	return [ours, foe]


func test_every_standalone_drill_forgets_the_cycle_charge_pull_back() -> void:
	# A drill is a new order: no pull-back off the man the riders struck before it, nor its way
	# back, outlives it.
	var drills: Array[Callable] = [
		func(u: Unit) -> void: u.conversio(),
		func(u: Unit) -> void: u.quarter_turn(1),
		func(u: Unit) -> void: u.wheel(-1),
		func(u: Unit) -> void: u.countermarch(Unit.CountermarchVariant.CHORAL),
		func(u: Unit) -> void: u.begin_combo([Order.new_quarter_turn(1)] as Array[Order]),
	]
	for i in drills.size():
		var ours: Unit = _idle_pulling_back()[0]
		drills[i].call(ours)
		assert_not_null(ours.current_order, "precondition: drill %d is installed" % i)
		_assert_forgotten(ours, "drill %d" % i)
		assert_eq(ours._cycle_foe_uid, -1, "and no foe is held, drill %d" % i)


## Apply the B key's width order (Battle's frontage-only command) to `ours` alone: `files` files,
## drilled as `drill` (UnitFormation.ExplicatioDrill; NONE for a plain resize).
func _order_width(ours: Unit, files: int, drill: int) -> void:
	var b = BattleScript.new()
	autofree(b)
	b._by_uid[ours.uid] = ours
	b._apply_order_cmd({"units": [ours.uid], "target": BattleScript.ORDER_FRONTAGE_ONLY,
			"x": 0.0, "y": 0.0, "frontage": files, "explicatio": drill})


func test_a_b_key_widen_mid_pull_back_deals_no_explicatio_and_leaves_the_loop_to_the_gate() -> void:
	# The explicatio is dealt only to a file-major foot block standing IDLE, unengaged, with no
	# march and its grid square to its facing (_can_deal_explicatio). A pull-back is never IDLE in
	# play: it is set on a FIGHTING tick and every later tick that keeps it leaves the state
	# FIGHTING or MOVING. So a widen ordered as the drill mid-pull-back is a plain width: no man is
	# dealt, and the pull-back goes on as it does under any other width.
	# Control: a block holding the pull-back but set IDLE, which play never reaches and the code
	# relies on never reaching, is dealt the drill. Nothing but its state keeps the explicatio off.
	var standing: Unit = _idle_pulling_back()[0]
	standing.is_cavalry = false
	standing.file_major_reform_mode = Unit.ReformMode.FILE_MAJOR
	standing.set_frontage(2)
	assert_true(standing._cycle_recharging, "control: the block holds the pull-back")
	_order_width(standing, 4, UnitFormation.ExplicatioDrill.HALF_FILE)
	assert_true(standing.explicatio_drill_active(),
			"control: the same widen deals an IDLE block holding the pull-back")
	var pair := _idle_pulling_back()
	var ours: Unit = pair[0]
	var foe: Unit = pair[1]
	ours.is_cavalry = false
	ours.file_major_reform_mode = Unit.ReformMode.FILE_MAJOR
	foe.position = AT + Vector2(0, 60)
	foe._sim_soldier_pos[0] = AT + Vector2(0, 40)
	ours.set_frontage(2)
	# Faced along the way back up, so the pull-back needs no turn about and leaves the grid square
	# to the facing: the turn's fold, which would refuse the deal too, is kept out of the test.
	ours.facing = Vector2.UP
	for i in ours._sim_soldier_facing.size():
		ours._sim_soldier_facing[i] = Vector2.UP
	for i in range(2):
		ours._physics_process(1.0 / 60.0)
	assert_eq(ours.state, Unit.State.MOVING, "precondition: the pull-back moves the block")
	assert_true(ours._cycle_recharging, "precondition: the pull-back is under way")
	# Every other guard of the deal passes, so the MOVING state is what refuses it.
	assert_false(ours.has_move_target, "precondition: no march")
	assert_false(ours.is_engaged(), "precondition: not engaged")
	assert_almost_eq(cos(ours.grid_fold()), 1.0, 1e-6, "precondition: grid square to the facing")
	assert_false(ours.in_square(), "precondition: not in square")
	var back: Vector2 = ours._cycle_back
	_order_width(ours, 4, UnitFormation.ExplicatioDrill.HALF_FILE)
	assert_eq(UnitFormation.frontage(ours), 4, "precondition: the width is taken")
	assert_false(ours.explicatio_drill_active(), "no explicatio is dealt mid-pull-back")
	assert_true(ours._cycle_recharging, "the pull-back goes on")
	assert_eq(ours._cycle_back, back, "along its way back")
	assert_eq(ours._cycle_foe_uid, foe.uid, "off the foe it struck")


func test_a_formation_change_or_a_plain_width_leaves_the_pull_back_to_the_gate() -> void:
	# A formation change, the square included, and a width with no drill re-deal the men's slots
	# wherever the block stands, marching or not: they are not drills, and the pull-back goes on.
	var squared: Unit = _idle_pulling_back()[0]
	squared.set_formation(Unit.FORMATION_SQUARE)
	assert_true(squared._cycle_recharging, "the square leaves the pull-back under way")
	assert_eq(squared._cycle_back, Vector2.UP, "along its way back, after the square")
	var loosened: Unit = _idle_pulling_back()[0]
	loosened.set_formation(Unit.FORMATION_LOOSE)
	assert_true(loosened._cycle_recharging, "open order leaves the pull-back under way")
	var resized: Unit = _idle_pulling_back()[0]
	_order_width(resized, UnitFormation.frontage(resized) * 2, UnitFormation.ExplicatioDrill.NONE)
	assert_true(resized._cycle_recharging, "a plain resize leaves the pull-back under way")
	assert_eq(resized._cycle_back, Vector2.UP, "along its way back, after a plain resize")


func test_a_foe_dying_mid_pull_back_leaves_no_pull_back_for_the_next_foe() -> void:
	# The riders struck foe A and are pulling back up off him when he dies, with no other foe in
	# range: the attack order retires and they stand idle. A foe met later is not ridden away from.
	var ours := _pulling_back()
	var foe_a: Unit = ours.target_enemy
	foe_a.state = Unit.State.DEAD
	for i in range(3):
		ours._physics_process(1.0 / 60.0)
	assert_null(ours.current_order, "precondition: the attack order retired with its foe")
	assert_eq(ours.state, Unit.State.IDLE, "precondition: the riders stand idle")
	_assert_forgotten(ours, "standing with no foe")
	assert_eq(ours._cycle_foe_uid, -1, "and no foe is held")
	var foe_b := _unit(1, AT + Vector2(0, 150), AT + Vector2(0, 120))
	foe_b.uid = 3
	var before: Vector2 = ours.position
	for i in range(10):
		ours._physics_process(1.0 / 60.0)
	assert_false(ours._cycle_recharging, "the new foe is not pulled back from")
	assert_gte(ours.position.y, before.y, "the riders do not ride away from him")


func test_a_leg_promoted_as_the_foe_dies_marches_without_the_pull_backs_trot() -> void:
	# The foe is cut down and freed between ticks, mid-pull-back: the attack order retires at the
	# top of the next tick, promoting a queued cycle-charge leg that marches in that same tick. The
	# cycle-charge gate finds no foe and forgets the loop before the march, so the march takes its
	# own pace, not the pull-back's trot.
	var ours := _pulling_back()
	ours.append_order(Order.new_move(AT + Vector2(0, 400), Unit.ORDER_CYCLE_CHARGE))
	var foe: Unit = ours.target_enemy
	assert_true(ours._cycle_recharging, "precondition: the pull-back is under way")
	foe.free()   # as the death's queue_free lands between ticks
	ours._current_speed = ours.jog_speed
	ours._physics_process(1.0 / 60.0)
	assert_not_null(ours.current_order, "precondition: the queued leg was promoted")
	assert_eq(ours.current_order.type, Order.Type.MOVE, "precondition: and it is the march")
	assert_true(ours.has_move_target, "precondition: which marches this tick")
	assert_lt(ours._current_speed, ours.jog_speed, "the march does not hold the pull-back's trot")
	_assert_forgotten(ours, "a tick the loop did not run")


func test_a_leg_to_the_rear_promoted_as_the_foe_dies_forgets_the_pull_back() -> void:
	# The same, with the queued leg behind them: they turn about for it, and the turn ends the loop.
	var ours := _pulling_back()
	ours.append_order(Order.new_move(AT + Vector2(0, -400), Unit.ORDER_CYCLE_CHARGE))
	ours.target_enemy.free()
	ours._physics_process(1.0 / 60.0)
	assert_true(ours.is_order_turning(), "precondition: the riders turn about for the leg")
	_assert_forgotten(ours, "a turn about for the next leg")


func test_a_relieved_cycle_charger_leaves_its_pull_back_behind() -> void:
	# The relief replaces the tired unit's order with a retreat: under an order or under the bare
	# stance, the pull-back it was riding does not outlive it.
	var tired := _pulling_back()
	var reliever := _unit(0, AT + Vector2(0, -100), AT + Vector2(0, -100))
	reliever.uid = 5
	UnitRelief.begin(reliever, tired, Order.new_relief(tired.uid))
	assert_true(tired.has_move_target, "precondition: the relieved unit falls back")
	_assert_forgotten(tired, "a relief")
	tired.clear_orders()
	tired.has_move_target = false
	tired.target_enemy = reliever.target_enemy
	tired._cycle_recharging = true
	tired._cycle_back = Vector2.UP
	UnitRelief.begin(reliever, tired, Order.new_relief(tired.uid))
	assert_true(tired.has_move_target, "precondition: the idle relieved unit falls back")
	tired._physics_process(1.0 / 60.0)
	_assert_forgotten(tired, "an idle unit's relief")


func test_the_runway_is_the_ground_a_rider_needs_to_reach_his_sprint_from_a_halt() -> void:
	var rider: Unit = Unit.new()
	autofree(rider)
	rider.move_speed = 170.0   # the default cavalry's 8.5 m/s, in wu
	rider.accel = 40.0         # and its 2.0 m/s^2
	assert_almost_eq(rider.cycle_charge_runway_wu(), 170.0 * 170.0 / 80.0, 0.001,
			"move_speed^2 / (2 accel): 361 wu, 18 m")
	rider.cycle_charge_runway = 150.0
	assert_eq(rider.cycle_charge_runway_wu(), 150.0, "a runway set on the unit is kept")


func test_a_foe_whose_men_meet_is_adjacent_however_far_its_centre() -> void:
	# MULTIPLE_ENGAGE's "who presses me" list: a foe whose front man stands in reach of ours counts,
	# though its centre stands far outside the separation broad phase's radius.
	var ours := _unit(0, AT, AT + APART * 0.5)
	var foe := _unit(1, AT + APART, AT + APART * 0.5 + Vector2(0, ours.soldier_reach() - 1.0))
	SpatialHash.rebuild(get_tree(), Engine.get_physics_frames())
	ManContact.mark([ours, foe])
	var broad: bool = ours._separation_candidates(true).has(foe)
	var adjacent: bool = ours._adjacent_engaged_enemy_units().has(foe)
	# Leave no current grid of this test's (soon freed) units for a later test on the same frame.
	SpatialHash.reset()
	assert_false(broad, "precondition: the broad phase alone leaves the foe out")
	assert_true(adjacent, "the men decide: it is adjacent")


func test_an_order_being_applied_reads_no_marks() -> void:
	# Battle._apply_order_cmd holds the marks off (ManContact.applying_order): a live order would
	# read the last tick's marks and its replayed copy none, so both measure between the regiments.
	var ours := _unit(0, AT, AT + APART * 0.5)
	var foe := _unit(1, AT + APART, AT + APART * 0.5 + Vector2(0, ours.soldier_reach() - 1.0))
	ManContact.mark([ours, foe])
	assert_true(_meets(ours, foe), "control: as the units act, the men decide, and meet")
	ManContact.applying_order = true
	var held: bool = _meets(ours, foe)
	ManContact.applying_order = false
	assert_false(held, "while an order is applied, the regiments' range decides, and is not met")


## A unit that notes, each time an order is set on it, whether it could read its marks then.
class OrderProbe extends Unit:
	var marks_read: Array[bool] = []

	func set_current_order(order: Order) -> void:
		marks_read.append(reads_men_this_frame())
		super(order)


func test_battle_applies_every_order_with_the_marks_held_off_and_restores_them() -> void:
	var probe := OrderProbe.new()
	probe.max_soldiers = 1
	add_child_autofree(probe)
	probe.uid = 1
	probe.team = 0
	probe.position = AT
	probe.reform_before_move = false
	probe.seed_sim_soldiers()
	var foe := _unit(1, AT + APART, AT + APART)
	ManContact.mark([probe, foe])
	probe.set_current_order(Order.new_move(AT))
	assert_eq(probe.marks_read, [true] as Array[bool], "control: outside an order the marks read")
	var battle = load("res://scripts/Battle.gd").new()
	autofree(battle)
	battle._by_uid[1] = probe
	battle._apply_order_cmd({"units": [1], "x": AT.x, "y": AT.y + 50.0, "target": -1})
	assert_gt(probe.marks_read.size(), 1, "precondition: the order set an order on the unit")
	assert_false(probe.marks_read[1], "inside Battle._apply_order_cmd the marks are held off")
	assert_false(ManContact.applying_order, "and the hold is lifted once the order is applied")
	assert_true(probe.reads_men_this_frame(), "so the unit reads its marks again as it acts")


func test_a_pair_with_no_marks_this_frame_keeps_the_regiments_range() -> void:
	var ours := _unit(0, AT, AT)
	var foe := _unit(1, AT + Vector2(0, 20), AT + APART)
	ManContact.mark([ours, foe])
	ours._in_reach_frame -= 1
	assert_true(_meets(ours, foe), "on stale marks the regiments' range decides, and is met")


func test_contact_switches_once_at_the_longer_reach_whichever_way_the_men_move() -> void:
	# Continuity: stepping the foe man out from touching to twice the reach and back in, the fight
	# decision holds up to the longer of the two reaches and not past it, the same answer at each
	# distance on the way out and on the way in (no hysteresis), for both sides, and the same answer
	# the contact flag gives.
	var ours := _unit(0, AT, AT + APART * 0.5)
	var foe := _unit(1, AT + APART, AT + APART)
	ours.attack_range = 26.0
	foe.attack_range = 48.0
	var reach: float = maxf(maxf(ours.soldier_reach(), foe.soldier_reach()),
			ours.soldier_body_radius() + foe.soldier_body_radius())
	var out: Array[bool] = []
	var d: float = 0.0
	while d <= 2.0 * reach:
		var seen: Array[bool] = _at(ours, foe, d)
		assert_eq(seen[0], seen[1], "both sides read the pair alike at %.1f wu" % d)
		assert_eq(seen[0], d <= reach, "in contact at %.1f wu exactly when within the reach %.1f" % [d, reach])
		ours._refresh_enemy_contact()
		assert_eq(seen[0], ours._in_enemy_contact, "the fight and the contact flag agree at %.1f wu" % d)
		out.append(seen[0])
		d += 0.5
	for i in range(out.size() - 1, -1, -1):
		assert_eq(_at(ours, foe, i * 0.5)[0], out[i], "the same answer at %.1f wu on the way back" % (i * 0.5))
