extends GutTest
## A unit with no orders takes up a foe whose men stand in reach of its own before any it merely detects.

const AT := Vector2(500, 500)


func _unit(team: int, at: Vector2, man_at: Vector2) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = 1
	add_child_autofree(u)
	u.team = team
	u.position = at
	u.seed_sim_soldiers()
	u._sim_soldier_pos[0] = man_at
	return u


func test_a_unit_takes_up_the_foe_its_men_meet_before_a_nearer_one_it_only_detects() -> void:
	# A deep foe's front man stands in reach of ours, his regiment's centre past our detection range;
	# a second foe's centre lies well inside it, his man out of reach. Each man fights the foe in
	# front of him, so the unit takes up the first.
	var ours := _unit(0, AT, AT)
	var reach: float = ours.soldier_reach()
	var met := _unit(1, AT + Vector2(0, ours.detection_range + 60.0), AT + Vector2(0, reach - 1.0))
	var seen := _unit(1, AT + Vector2(120, 0), AT + Vector2(120, 0))
	ManContact.mark([ours, met, seen])
	assert_eq(UnitTargeting.nearest_enemy(ours), met, "the foe in reach")
	assert_eq(UnitTargeting.nearest_enemy_to(ours, AT, ours.detection_range), seen,
			"a search that does not ask who is in contact still goes by the centres")
	ours._think(1.0 / 60.0)
	assert_eq(ours.target_enemy, met, "and it fights him")
	assert_eq(ours.state, Unit.State.FIGHTING, "where it stands")
	met._sim_soldier_pos[0] = AT + Vector2(0, reach + 1.0)
	ManContact.mark([ours, met, seen])
	ours.target_enemy = null
	assert_eq(UnitTargeting.nearest_enemy(ours), seen, "out of reach, the nearest centre again")


func test_of_two_foes_met_the_nearer_centre_is_taken_and_a_runner_in_reach_ranks_by_his_centre() -> void:
	var ours := _unit(0, AT, AT)
	var reach: float = ours.soldier_reach() - 1.0
	var far := _unit(1, AT + Vector2(0, 90), AT + Vector2(0, reach))
	var near := _unit(1, AT + Vector2(80, 0), AT + Vector2(reach, 0))
	ManContact.mark([ours, far, near])
	assert_eq(UnitTargeting.nearest_enemy(ours), near, "both met: the nearer centre")
	near._sim_soldier_pos[0] = AT + Vector2(80, 0)
	far.state = Unit.State.ROUTING
	ManContact.mark([ours, far, near])
	assert_true(ours._men_meet(far), "precondition: the runner stands in reach")
	assert_eq(UnitTargeting.nearest_enemy(ours), near, "a runner in reach does not come first")
