extends GutTest
## The decision to fight a foe reads the men (Unit.in_melee_contact): two units are in melee contact
## while a man of each stands within the longer of their two weapons' reach of the other, or touches
## him, wherever the two regiments' centres stand. A pair with a routing side, or with no men to
## read, keeps the regiments' range.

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


## Where `ours` stands after one tick fighting `foe`, a foe man body to body with ours's man.
func _after_pressing(foe_routs: bool) -> Vector2:
	var ours := _unit(0, AT, AT + Vector2(0, 20))
	ours.facing = Vector2.DOWN
	var foe := _unit(1, AT + Vector2(0, 40), AT + Vector2(0, 20 + ours.soldier_body_radius()))
	foe.facing = Vector2.UP
	if foe_routs:
		foe.state = Unit.State.ROUTING
	ManContact.mark([ours, foe])
	assert_true(ours._men_touch(foe), "precondition: the two men stand body to body")
	var before: Vector2 = ours.position
	ours._think(1.0 / 60.0)
	assert_eq(ours.target_enemy, foe, "precondition: the unit fights the foe")
	return ours.position - before


func test_the_press_stops_where_a_formed_foes_body_meets_its_own() -> void:
	assert_eq(_after_pressing(false), Vector2.ZERO, "the lines are closed, so the press stops")


func test_the_press_goes_on_after_a_runner_who_brushes_a_pursuer() -> void:
	assert_gt(_after_pressing(true).length(), 0.0,
			"one runner at a pursuer's body does not hold the pursuit, which presses on")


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
