extends GutTest
## SoldierFootPursuit: under SHORT a foot unit breaks off a routed target once the runners are out
## of its reach; under FOLLOW (the default) it follows on, and horse always ride the rout down.

const AT := Vector2(500, 500)


func _unit(team: int, count: int, at: Vector2) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = count
	u.team = team
	u.uid = team
	add_child_autofree(u)
	u.position = at
	u.seed_sim_soldiers()
	return u


func _foot_after_a_rout() -> Array:
	var r := _unit(1, 4, AT + Vector2(0, -100))   # within the block's detection range
	r._rout()
	var f := _unit(0, 12, AT)
	f.target_enemy = r
	f._in_enemy_contact = false
	return [f, r]


func test_foot_follow_a_rout_by_default() -> void:
	var pair: Array = _foot_after_a_rout()
	assert_eq(pair[0].foot_pursuit, SoldierFootPursuit.Mode.FOLLOW, "FOLLOW is the default")
	assert_eq(UnitTargeting.current_target(pair[0]), pair[1], "it keeps after the runners")


func test_under_short_foot_break_off_once_the_runners_are_out_of_reach() -> void:
	var pair: Array = _foot_after_a_rout()
	var f: Unit = pair[0]
	var r: Unit = pair[1]
	f.foot_pursuit = SoldierFootPursuit.Mode.SHORT
	r.position = AT + Vector2(0, -0.5 * (maxf(f.attack_range, r.attack_range) + 2.0 * Unit.RADIUS))
	f._in_enemy_contact = true
	assert_eq(UnitTargeting.current_target(f), pair[1], "in reach of them it fights on")
	r.position = AT + Vector2(0, -100)
	f._in_enemy_contact = false
	assert_null(UnitTargeting.current_target(f), "out of reach it breaks off")
	assert_null(f.target_enemy, "and does not take that rout up again")
	f.target_enemy = pair[1]
	f.is_cavalry = true
	assert_eq(UnitTargeting.current_target(f), pair[1],
			"horse ride the rout down whatever the reading")


func test_under_short_foot_break_off_a_rout_they_fought_while_they_fight_another() -> void:
	var pair: Array = _foot_after_a_rout()
	var f: Unit = pair[0]
	var r: Unit = pair[1]
	r.position = AT + Vector2(0, -0.5 * (maxf(f.attack_range, r.attack_range) + 2.0 * Unit.RADIUS))
	f._in_enemy_contact = true
	assert_eq(UnitTargeting.current_target(f), r, "setup: it fights the runners in reach")
	r.position = AT + Vector2(0, -500)   # they run off while its front holds another foe
	assert_true(f._in_enemy_contact, "setup: still in contact, with that other foe")
	assert_eq(UnitTargeting.current_target(f), r, "under FOLLOW it keeps after the runners")
	f.foot_pursuit = SoldierFootPursuit.Mode.SHORT
	assert_null(UnitTargeting.current_target(f), "under SHORT it breaks off the runners out of reach")


func test_under_short_foot_follow_a_target_that_routs_before_they_reach_it() -> void:
	var pair: Array = _foot_after_a_rout()
	var f: Unit = pair[0]
	f.foot_pursuit = SoldierFootPursuit.Mode.SHORT
	assert_eq(UnitTargeting.current_target(f), pair[1],
			"a target that broke before the block closed is not one it has fought: it closes on")
	f.target_enemy = null
	assert_eq(UnitTargeting.current_target(f), pair[1], "and a rout it never fought may be taken up")


func test_under_short_foot_have_not_fought_a_rout_they_touched_only_while_fighting_another() -> void:
	var pair: Array = _foot_after_a_rout()
	var f: Unit = pair[0]
	f.foot_pursuit = SoldierFootPursuit.Mode.SHORT
	f._in_enemy_contact = true   # its front is in contact with some other foe, not the runners
	assert_eq(UnitTargeting.current_target(f), pair[1], "setup: it keeps its target")
	f._in_enemy_contact = false
	assert_eq(UnitTargeting.current_target(f), pair[1],
			"the runners it never reached are no rout it has fought: it closes on them")

