extends GutTest
## The readers that ask whether two units' men are in contact read it as the contact flag does
## (Unit.in_physical_contact): off the men for a pair with men to read, wherever the two regiments'
## centres stand. Each test sets a pair with one man each, the men in reach of each other while the
## centres stand far apart, against the control of the same centres with the men out of reach.

const AT := Vector2(500, 500)


## Our unit at AT, its man `ahead` wu straight below its centre; the foe's centre `apart` wu below
## ours, its man the longer reach less 1 wu below ours, or out of reach by 200 wu. The control pair
## stands 5000 wu to the side, clear of the other pair, which lives on until the test ends.
func _pair(in_reach: bool, apart: float = 600.0, ahead: float = 300.0) -> Array[Unit]:
	var at: Vector2 = AT if in_reach else AT + Vector2(5000, 0)
	var ours := _unit(0, at, at + Vector2(0, ahead))
	var gap: float = ours.soldier_reach() - 1.0 if in_reach else ours.soldier_reach() + 200.0
	var foe := _unit(1, at + Vector2(0, apart), at + Vector2(0, ahead + gap))
	ManContact.mark([ours, foe])
	assert_eq(ours._men_meet(foe), in_reach, "precondition: the men meet exactly when in reach")
	return [ours, foe]


func _unit(team: int, at: Vector2, man_at: Vector2) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = 1
	add_child_autofree(u)
	u.team = team
	u.position = at
	u.seed_sim_soldiers()
	u._sim_soldier_pos[0] = man_at
	return u


func test_a_foe_whose_men_meet_ours_from_behind_is_a_flank_threat() -> void:
	for in_reach: bool in [true, false]:
		var p := _pair(in_reach)
		p[0].facing = Vector2.UP   # the foe stands behind
		var threat: Unit = UnitLeader._flank_threat(p[0], p)
		assert_eq(threat, p[1] if in_reach else null,
				"in reach %s: a threat exactly when the men meet" % in_reach)


func test_the_march_yields_to_a_foe_whose_men_meet_ours() -> void:
	for in_reach: bool in [true, false]:
		var p := _pair(in_reach)
		var step: Vector2 = p[0]._yield_step_away_from_contact(Vector2.DOWN)
		if in_reach:
			assert_lt(step.length(), 0.001, "in reach: no step into the foe")
		else:
			assert_eq(step, Vector2.DOWN, "out of reach: the march goes on")


func test_the_engaged_fraction_counts_men_in_reach_however_far_the_centres() -> void:
	for in_reach: bool in [true, false]:
		var p := _pair(in_reach)
		for u: Unit in p:   # both sides fighting, as a real melee has them
			u._refresh_enemy_contact()
			u.state = Unit.State.FIGHTING
		var frac: float = OrderGuards.current_engaged_fraction(p[0])
		if in_reach:
			assert_gt(frac, 0.0, "in reach: the man is engaged")
		else:
			assert_eq(frac, 0.0, "out of reach: none is")


func test_the_engaged_fraction_counts_a_router_whose_runner_stands_in_reach() -> void:
	# A runner who only runs is filed for no one, so our man reads no mark off him, but the runner
	# reads ours: the two men meet (Unit._men_meet), and the router counts as the candidates are
	# listed, though its centre stands far past the broad phase's radius.
	var ours := _unit(0, AT, AT)
	var foe := _unit(1, AT + Vector2(0, 5000), AT + Vector2(0, ours.soldier_reach() - 1.0))
	foe.state = Unit.State.ROUTING
	ours.state = Unit.State.FIGHTING
	SpatialHash.reset()
	SpatialHash.rebuild(get_tree(), Engine.get_physics_frames())
	ManContact.mark([ours, foe])
	for u: Unit in [ours, foe]:   # each unit's contact as it acts this tick
		u._refresh_enemy_contact()
	var met: bool = ours._men_meet(foe)
	var broad: bool = ours._separation_candidates(true).has(foe)
	var listed: bool = ours._adjacent_candidates().has(foe)
	var frac: float = OrderGuards.current_engaged_fraction(ours)
	# Leave no current grid of this test's (soon freed) units for a later test on the same frame.
	SpatialHash.reset()
	assert_true(met, "precondition: the men meet, off the runner's read")
	assert_false(broad, "precondition: the broad phase alone leaves the router out")
	assert_true(listed, "the router whose runner met ours is a candidate")
	assert_gt(frac, 0.0, "and our man in reach of the runner is engaged")


func test_a_foe_whose_men_meet_ours_counts_against_the_local_force_ratio() -> void:
	# One man against five, centres 600 wu apart, past the local radius: outnumbered five to one
	# while the foe's men meet ours, unopposed while they do not.
	for in_reach: bool in [true, false]:
		var p := _pair(in_reach)
		p[1].soldiers = 5
		assert_almost_eq(UnitMorale.local_force_ratio_of(p[0]), 0.2 if in_reach else 1.0, 0.001,
				"in reach %s" % in_reach)


func test_a_flank_foe_whose_men_meet_already_is_not_an_outflanking_one() -> void:
	# The subcommander covers a flank an enemy has not yet closed on; one whose men stand in reach
	# of the flank unit's has closed, though the centres stand 200 wu apart.
	for in_reach: bool in [true, false]:
		var p := _pair(in_reach, 200.0, 100.0)
		var outflanked: bool = Subcommander._flank_is_outflanked(p[0], Vector2.DOWN, p, 0)
		assert_eq(outflanked, not in_reach, "in reach %s" % in_reach)


func test_a_foot_block_is_in_contact_with_a_foe_whose_men_meet_its_own() -> void:
	for in_reach: bool in [true, false]:
		var p := _pair(in_reach)
		assert_eq(SoldierFootPursuit.in_contact_with(p[0], p[1]), in_reach,
				"in reach %s" % in_reach)
