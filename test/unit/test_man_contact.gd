extends GutTest
## ManContact, and the contact and rally that read it (Unit._refresh_enemy_contact, Unit._can_rally):
## read off where the men of both sides stand, not where the regiments' centres are.

const AT := Vector2(500, 500)
const GALLOP: float = 200.0


func after_each() -> void:
	GroundField.active = null


func _unit(team: int, at: Vector2, count: int = 1) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = count
	add_child_autofree(u)
	u.team = team
	u.position = at
	u.seed_sim_soldiers()
	for i in range(count):
		u._sim_soldier_pos[i] = at
	return u


func _contact(u: Unit) -> bool:
	u._refresh_enemy_contact()
	return u._in_enemy_contact


func test_a_foe_man_within_the_longer_reach_puts_a_routing_man_in_contact() -> void:
	var ours := _unit(0, AT)
	ours.state = Unit.State.ROUTING
	ours._sim_flight_dir = PackedVector2Array([Vector2.ZERO])   # standing cornered, he fights
	var foe := _unit(1, AT + Vector2(ours.soldier_reach() - 1.0, 0))
	ManContact.mark([ours, foe])
	assert_eq(int(ours._sim_in_reach[0]), ManContact.HELD, "a formed foe man in reach holds him")
	assert_eq(int(foe._sim_in_reach[0]), ManContact.ROUTED_IN_REACH, "a routed man to the foe")
	assert_true(ours._contact_routed, "the mark notes that he was routing")
	assert_true(_contact(ours), "the unit is in contact while one of its men is")
	assert_true(_contact(foe), "and so is the formed foe, against a routing unit")
	foe._sim_soldier_pos[0] = AT + Vector2(ours.soldier_reach() + 1.0, 0)
	ManContact.mark([ours, foe])
	assert_eq(int(ours._sim_in_reach[0]), 0, "past the reach he is clear")
	assert_false(_contact(ours), "and so is the unit")


func test_a_tick_that_files_no_men_leaves_none_filed_from_an_earlier_one() -> void:
	# A tick with no close-tier men to file files none: the nearest pair is read off this tick's
	# men only (ManReach.nearest_pair), never off where an earlier tick filed them.
	var ours := _unit(0, AT)
	var foe := _unit(1, AT + Vector2(0, 100))
	ManContact.mark([ours, foe])
	assert_false(ManReach.nearest_pair(ours, foe).is_empty(), "control: both filed, a pair is read")
	ManContact.mark([])
	assert_true(ManReach.nearest_pair(ours, foe).is_empty(), "no man filed this tick, no pair read")


func test_the_foe_s_longer_weapon_reaches_a_man_whose_own_does_not() -> void:
	var ours := _unit(0, AT)
	ours.state = Unit.State.ROUTING
	var foe := _unit(1, AT + Vector2(46, 0))
	ours.attack_range = 26.0
	foe.attack_range = 48.0
	ManContact.mark([ours, foe])
	assert_eq(int(ours._sim_in_reach[0]), ManContact.HELD, "a spear point at 46 wu reaches a swordsman")


func test_foe_men_in_several_cells_set_the_bit_once() -> void:
	# Two formed foe men in reach on either side, in different cells: the bit, not their sum.
	var ours := _unit(0, AT)
	ours.state = Unit.State.ROUTING
	var foe := _unit(1, AT, 2)
	foe._sim_soldier_pos[0] = AT + Vector2(ours.soldier_reach() - 1.0, 0)
	foe._sim_soldier_pos[1] = AT - Vector2(ours.soldier_reach() - 1.0, 0)
	ManContact.mark([ours, foe])
	assert_eq(int(ours._sim_in_reach[0]), ManContact.HELD, "held by both, he is HELD")
	assert_true(_contact(ours), "and in contact")


func test_bodies_touching_are_in_contact_whatever_the_reach() -> void:
	var ours := _unit(0, AT)
	ours.state = Unit.State.ROUTING
	var foe := _unit(1, AT + Vector2(8.0, 0))
	ours.attack_range = 1.0
	foe.attack_range = 1.0
	ManContact.mark([ours, foe])
	assert_eq(int(ours._sim_in_reach[0]), ManContact.HELD, "two bodies within their radii touch")


func test_a_dead_man_neither_holds_nor_is_held() -> void:
	var ours := _unit(0, AT)
	ours.state = Unit.State.ROUTING
	ours._sim_flight_dir = PackedVector2Array([Vector2.ZERO])   # standing cornered, he fights
	var foe := _unit(1, AT + Vector2(10, 0))
	foe._sim_soldier_hp[0] = 0.0
	ManContact.mark([ours, foe])
	assert_eq(int(ours._sim_in_reach[0]), 0, "a fallen foe holds no one")
	assert_eq(int(foe._sim_in_reach[0]), 0, "and no one holds him")


func test_a_router_clear_of_every_foe_man_is_out_of_contact() -> void:
	# A split rout: its centre stands among the foe's while each of its men is clear of them.
	var ours := _unit(0, AT, 2)
	ours.state = Unit.State.ROUTING
	ours._sim_soldier_pos[0] = AT + Vector2(-200, 0)
	ours._sim_soldier_pos[1] = AT + Vector2(200, 0)
	var foe := _unit(1, AT + Vector2(0, 20))
	ManContact.mark([ours, foe])
	assert_false(_contact(ours), "no man of it is in reach")
	assert_true(ours._can_rally(), "so nothing holds its rally")


func test_two_formed_units_are_read_off_the_men_not_the_centres() -> void:
	# The split block of test_a_router_clear_of_every_foe_man_is_out_of_contact, neither side routing.
	var ours := _unit(0, AT, 2)
	ours._sim_soldier_pos[0] = AT + Vector2(-200, 0)
	ours._sim_soldier_pos[1] = AT + Vector2(200, 0)
	var foe := _unit(1, AT + Vector2(0, 20))
	ManContact.mark([ours, foe])
	assert_false(_contact(ours), "no man of it is in reach, though the centres all but meet")
	assert_false(_contact(foe), "nor of the foe")
	foe._sim_soldier_pos[0] = ours._sim_soldier_pos[1] + Vector2(0, ours.soldier_reach() - 1.0)
	ManContact.mark([ours, foe])
	assert_eq(int(ours._sim_in_reach[1]), ManContact.HELD, "a formed foe man in reach holds him")
	assert_true(_contact(ours), "so the unit is in contact")
	assert_true(_contact(foe), "and the foe, whose man stands in the same reach")


func test_a_routed_foe_s_man_who_fights_is_contact_but_does_not_hold_a_rally() -> void:
	var ours := _unit(0, AT)
	var foe := _unit(1, AT + Vector2(10, 0))
	foe.state = Unit.State.ROUTING
	foe._sim_flight_dir = PackedVector2Array([Vector2.ZERO])   # standing cornered, he fights
	ManContact.mark([ours, foe])
	assert_eq(int(ours._sim_in_reach[0]), ManContact.ROUTED_IN_REACH, "a routed man fighting in reach")
	assert_true(_contact(ours), "puts the formed man in contact")
	assert_true(ours._can_rally(), "but he holds no one from rallying")
	foe.state = Unit.State.IDLE
	ours.state = Unit.State.ROUTING
	ManContact.mark([ours, foe])
	assert_false(ours._can_rally(), "a formed foe man in reach holds a routed man's rally")


func test_a_routed_man_who_only_runs_puts_no_one_in_contact() -> void:
	# As SoldierTouch files him: brushing past, a runner holds no one in a fight.
	var ours := _unit(0, AT)
	var foe := _unit(1, AT + Vector2(10, 0))
	foe.state = Unit.State.ROUTING
	foe._sim_flight_dir = PackedVector2Array([Vector2.RIGHT])   # running away from ours
	ManContact.mark([ours, foe])
	assert_eq(int(ours._sim_in_reach[0]), 0, "a runner in reach marks no one")
	assert_false(_contact(ours), "so the formed unit is out of contact with the rout")
	assert_eq(int(foe._sim_in_reach[0]), ManContact.HELD, "while the formed man still holds him")
	assert_true(_contact(foe), "and the rout is in contact")
	assert_true(ours._holds_rout, "the formed unit notes that its man holds a routed man")


func test_a_formed_man_s_body_resists_a_runner_who_holds_no_one() -> void:
	# The one-sided contact of test_a_routed_man_who_only_runs_puts_no_one_in_contact, the two
	# bodies overlapping: both still enter the enemy body pass, so the pair is pushed apart.
	var ours := _unit(0, AT)
	var foe := _unit(1, AT + Vector2(4, 0))
	foe.state = Unit.State.ROUTING
	foe._sim_flight_dir = PackedVector2Array([Vector2.RIGHT])
	ManContact.mark([ours, foe])
	assert_false(_contact(ours), "the formed unit is out of contact")
	assert_true(_contact(foe), "the rout is in contact")
	assert_eq(ours.contact_soldier_indices(1, true), PackedInt32Array([0]), "but its man's body still counts")
	assert_true(ours.contact_soldier_indices(1).is_empty(), "in the body pass only: contact readers see none")
	ours.uid = 1   # each body pair is resolved once, keyed on the soldiers' ids
	foe.uid = 2
	ours._sim_body_vel = PackedVector2Array([Vector2.ZERO])
	foe._sim_body_vel = PackedVector2Array([Vector2.ZERO])
	SoldierEnemyContact.accumulate([ours, foe], 1)
	assert_lt(ours._sim_body_vel[0].x, 0.0, "the formed man is pushed off the runner")
	assert_gt(foe._sim_body_vel[0].x, 0.0, "and the runner off him: neither walks through")


## One man standing at AT, run into by a foe man at a gallop. Returns whether the blow fells him,
## with the draws taken from `draws`: his is the first.
func _is_felled(draws: int) -> bool:
	var ours := _unit(0, AT)
	var foe := _unit(1, AT + Vector2(8, 0))
	ours.uid = 1   # each body pair is resolved once, keyed on the soldiers' ids
	foe.uid = 2
	ours._sim_body_vel = PackedVector2Array([Vector2.ZERO])
	foe._sim_body_vel = PackedVector2Array([Vector2(-GALLOP, 0)])
	for u: Unit in [ours, foe]:
		u._sim_soldier_hp[0] = 1.0e6   # neither dies of the blow
	ManContact.mark([ours, foe])
	_contact(ours)
	_contact(foe)
	Replay.rng.seed = draws
	SoldierEnemyContact.accumulate([ours, foe], 1)
	assert_ne(ours._sim_body_vel[0], Vector2.ZERO, "setup: the blow lands")
	return ours._sim_prone[0] > 0.0


## His footing is the ground under him: a draw that fells him on firm ground leaves him standing on
## ground of far firmer footing laid under him alone, not under the man who strikes him.
func test_the_ground_under_the_struck_man_holds_his_footing() -> void:
	var fells: int = -1
	for draws in range(1, 201):
		if _is_felled(draws):
			fells = draws
			break
	assert_gt(fells, 0, "precondition: some seed of the first 200 fells him on firm ground")
	var gripped := GroundField.new(GroundTypes.default_ground())
	gripped.add_rect(Rect2(AT - Vector2(3, 3), Vector2(6, 6)), {"id": "grip", "name": "grip",
			"terrain_factor": 1.0, "water_depth": 0.0, "obstacle_spacing": 0.0, "foot_friction": 100.0})
	GroundField.active = gripped
	assert_eq(GroundField.foot_friction_at(AT), 100.0, "precondition: he stands on the firmer ground")
	assert_eq(GroundField.foot_friction_at(AT + Vector2(8, 0)), 1.0, "precondition: his foe does not")
	assert_false(_is_felled(fells), "the same draw leaves him standing there")


func test_a_stale_hold_on_a_runner_puts_no_body_in_the_pass() -> void:
	var ours := _unit(0, AT)
	var foe := _unit(1, AT + Vector2(4, 0))
	foe.state = Unit.State.ROUTING
	foe._sim_flight_dir = PackedVector2Array([Vector2.RIGHT])
	ManContact.mark([ours, foe])
	assert_true(ours._holds_rout, "its man held the runner as the units began to act")
	ours._in_reach_frame -= 1
	assert_true(ours.contact_soldier_indices(1, true).is_empty(), "a hold from another frame is not read")


func test_a_one_sided_pair_meets_whichever_unit_acts_first() -> void:
	# The pair of test_a_formed_man_s_body_resists_a_runner_who_holds_no_one, read either way
	# round, and again after the units that acted first have changed state and contact this tick.
	var ours := _unit(0, AT)
	var foe := _unit(1, AT + Vector2(4, 0))
	foe.state = Unit.State.ROUTING
	foe._sim_flight_dir = PackedVector2Array([Vector2.RIGHT])
	ManContact.mark([ours, foe])
	assert_true(ours._men_meet(foe), "the formed side reads the pair in contact")
	assert_true(foe._men_meet(ours), "and so does the rout")
	foe.state = Unit.State.IDLE   # the rout rallies as it acts
	foe._in_enemy_contact = false
	ours._in_enemy_contact = true
	assert_true(ours._men_meet(foe), "a change made this tick does not move the answer")
	assert_true(foe._men_meet(ours), "for either unit")
	ours._in_reach_frame -= 1
	assert_false(foe._men_meet(ours), "on stale marks the pair is not read off the men")
	assert_false(ours._men_meet(foe), "whichever unit reads them")


func test_a_pair_meets_off_its_own_men_not_a_third_unit_s() -> void:
	# A runner held by a second formed unit, with no man of the first in reach of him: only the pair
	# whose men stand in reach of each other meets.
	var far := _unit(0, AT)
	var rout := _unit(1, AT + Vector2(60, 0))
	var near := _unit(0, AT + Vector2(65, 0))
	for u in [far, rout, near]:
		u.attack_range = 10.0
	rout.state = Unit.State.ROUTING
	rout._sim_flight_dir = PackedVector2Array([Vector2.RIGHT])
	ManContact.mark([far, rout, near])
	assert_eq(int(rout._sim_in_reach[0]), ManContact.HELD, "the runner is held, by the near unit")
	assert_true(near._men_meet(rout), "the near unit and the runner meet")
	assert_true(rout._men_meet(near), "either way round")
	assert_false(far._men_meet(rout), "the far unit, none of whose men stand in reach, does not")
	assert_false(rout._men_meet(far), "either way round")


func test_a_formed_pair_whose_men_meet_resists_alike_whichever_flag_leads() -> void:
	# The first tick of contact: ours has refreshed its flag, the foe not yet. The men meet, so the
	# foe's bodies resist at the front ranks rather than the regiments' circles pushing it off.
	for lead in [0, 1]:
		var at: Vector2 = AT + Vector2(0, 2000 * lead)   # each round's pair far from the other's
		var ours := _unit(0, at)
		var foe := _unit(1, at + Vector2(20, 0))
		assert_lt(20.0, ours.separation_radius + foe.separation_radius,
				"precondition: the circles would push the pair apart")
		ManContact.mark([ours, foe])
		assert_true(ours._men_meet(foe), "precondition: the men meet")
		var leader: Unit = ours if lead == 0 else foe
		var lagger: Unit = foe if lead == 0 else ours
		leader._in_enemy_contact = true
		lagger._in_enemy_contact = false
		var before: Vector2 = lagger.position
		lagger._separate(1.0 / 60.0)
		assert_eq(lagger.position, before,
				"the lagging side (team %d) is not pushed off by the circles" % lagger.team)
		# The negative control: the same pair with its men out of reach of each other (the foe's
		# man taken off to one side) is pushed apart by the circles, flags as before.
		var off: Unit = foe
		for i in range(off._sim_soldier_pos.size()):
			off._sim_soldier_pos[i] = at + Vector2(0, 400)
		ManContact.mark([ours, foe])
		assert_false(ours._men_meet(foe), "control precondition: the men do not meet")
		leader._in_enemy_contact = true
		lagger._in_enemy_contact = false
		lagger._separate(1.0 / 60.0)
		assert_ne(lagger.position, before,
				"control: with the men apart, the circles push the lagging side (team %d) off"
						% lagger.team)


func test_a_formed_pair_meets_off_the_men_too() -> void:
	var ours := _unit(0, AT)
	var foe := _unit(1, AT + Vector2(4, 0))
	ManContact.mark([ours, foe])
	assert_true(ours._men_meet(foe), "neither side routs, and the pair is read off its men")
	assert_true(foe._men_meet(ours), "either way round")


func test_stale_marks_are_not_read_and_the_regiments_are_measured() -> void:
	# The split rout of test_a_router_clear_of_every_foe_man_is_out_of_contact, its marks a frame old.
	var ours := _unit(0, AT, 2)
	ours.state = Unit.State.ROUTING
	ours._sim_soldier_pos[0] = AT + Vector2(-200, 0)
	ours._sim_soldier_pos[1] = AT + Vector2(200, 0)
	var foe := _unit(1, AT + Vector2(0, 20))
	ManContact.mark([ours, foe])
	assert_true(ours.reads_men_this_frame(), "marks filled this frame are read")
	ours._in_reach_frame -= 1
	foe._in_reach_frame -= 1
	assert_false(ours.reads_men_this_frame(), "marks from another frame are not")
	assert_true(_contact(ours), "the centres, within the regiments' range, keep it in contact")
	assert_false(ours._can_rally(), "and hold its rally, never clear by default")
	ours._in_reach_frame += 1
	assert_true(_contact(ours), "a foe whose own marks are stale is measured between the regiments too")


func test_a_pair_with_no_men_to_read_is_measured_between_the_regiments() -> void:
	var ours := _unit(0, AT)
	ours.state = Unit.State.ROUTING
	var foe := _unit(1, AT + Vector2(30, 0))
	foe._sim_soldier_pos = PackedVector2Array()
	ManContact.mark([ours, foe])
	assert_true(ours._sim_in_reach.is_empty(), "no foe man to stand in reach of")
	assert_true(_contact(ours), "the regiments' own range still reads the menless foe")
	assert_false(ours._can_rally(), "and it holds the rally within RALLY_CONTACT_RADIUS")


func test_marks_are_cleared_each_time() -> void:
	var ours := _unit(0, AT)
	ours.state = Unit.State.ROUTING
	var foe := _unit(1, AT + Vector2(10, 0))
	ManContact.mark([ours, foe])
	ManContact.mark([ours])
	assert_true(ours._sim_in_reach.is_empty(), "with no foe on the field no man is marked")
	assert_false(_contact(ours), "and the unit is out of contact")


## A block of `files` by `ranks` men at `pitch` wu, its front rank's centre at `front`, deepening
## along `back`, each man jittered by up to 3 wu.
func _block_at(u: Unit, front: Vector2, back: Vector2, files: int, ranks: int, pitch: float,
		rng: RandomNumberGenerator) -> void:
	var side := Vector2(-back.y, back.x)
	for r in range(ranks):
		for f in range(files):
			var i: int = r * files + f
			var across: float = (f - (files - 1) * 0.5) * pitch
			u._sim_soldier_pos[i] = front + back * (r * pitch) + side * across \
					+ Vector2(rng.randf_range(-3, 3), rng.randf_range(-3, 3))


func test_the_nearest_pair_of_men_is_the_nearest_of_all_pairs() -> void:
	# The pruned search (ManReach.nearest_pair) against every pair measured, and the pairs it
	# measured (SimOps.CONTACT_PAIR, less the men it sorted) against every pair, on three layouts:
	# two blocks front to front with open ground between them, a block meeting a line offset well
	# to one side, and a single man (his box a point) off a block's corner.
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var layouts: Array = [
		# [our front, their front, their files, their ranks, the nearest gap expected, label]
		[AT, AT + Vector2(0, 60), 12, 6, 60.0, "front to front, 60 wu of open ground"],
		[AT, AT + Vector2(230, 40), 12, 6, 51.0, "a line offset to one side"],
		[AT, AT + Vector2(150, 90), 1, 1, 103.0, "a single man off a corner"],
	]
	for l: Array in layouts:
		var ours := _unit(0, AT, 72)
		var foe := _unit(1, l[1], int(l[2]) * int(l[3]))
		_block_at(ours, l[0], Vector2.UP, 12, 6, 18.0, rng)
		_block_at(foe, l[1], Vector2.DOWN, int(l[2]), int(l[3]), 18.0, rng)
		ManReach.file([ours, foe] as Array[Unit], 64.0)
		var best: float = INF
		for a in ours._sim_soldier_pos:
			for b in foe._sim_soldier_pos:
				best = minf(best, a.distance_squared_to(b))
		assert_almost_eq(sqrt(best), float(l[4]), 10.0,
				"precondition, %s: the blocks stand as laid, apart" % l[5])
		SimOps.enabled = true
		SimOps.reset()
		var pair: PackedVector2Array = ManReach.nearest_pair(ours, foe)
		var measured: int = SimOps.peek(SimOps.CONTACT_PAIR) - 72 - foe._sim_soldier_pos.size()
		SimOps.enabled = false
		assert_eq(pair.size(), 2, "%s: both sides have men filed" % l[5])
		assert_almost_eq(pair[0].distance_squared_to(pair[1]), best, 0.001,
				"%s: the nearest of all pairs" % l[5])
		assert_true(ours._sim_soldier_pos.has(pair[0]) and foe._sim_soldier_pos.has(pair[1]),
				"%s: one man of each side, ours first" % l[5])
		assert_lt(measured, 72 * foe._sim_soldier_pos.size() / 4,
				"%s: the search measured %d pairs, not all %d" % [l[5], measured,
					72 * foe._sim_soldier_pos.size()])


func test_the_nearest_pair_is_exact_among_men_mixed_in_each_others_ranks() -> void:
	# Riders mixed in among a foe's ranks: both boxes overlap, so the box bounds fall to 0 and prune
	# little; the result must still be the nearest of all pairs. Scattered over one shared square,
	# twenty times.
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for trial in range(20):
		var ours := _unit(0, AT, 24)
		var foe := _unit(1, AT, 40)
		for i in range(24):
			ours._sim_soldier_pos[i] = AT + Vector2(rng.randf_range(-120, 120),
					rng.randf_range(-120, 120))
		for i in range(40):
			foe._sim_soldier_pos[i] = AT + Vector2(rng.randf_range(-120, 120),
					rng.randf_range(-120, 120))
		ManReach.file([ours, foe] as Array[Unit], 64.0)
		var best: float = INF
		for a in ours._sim_soldier_pos:
			for b in foe._sim_soldier_pos:
				best = minf(best, a.distance_squared_to(b))
		var pair: PackedVector2Array = ManReach.nearest_pair(ours, foe)
		assert_almost_eq(pair[0].distance_squared_to(pair[1]), best, 0.001,
				"trial %d: the nearest of all pairs" % trial)
		assert_true(ours._sim_soldier_pos.has(pair[0]) and foe._sim_soldier_pos.has(pair[1]),
				"trial %d: one man of each side, ours first" % trial)
