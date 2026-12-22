extends GutTest
## Battle AI phase 2 (docs/battle-ai-design.md): Subcommander.decide_group's three
## behaviours -- line integrity, mutual support, flank coverage -- and their priority
## ordering. Exercised at the same level as test_unit_leader.gd: units built directly via
## the script (add_child_autofree so _ready() joins "units"), no full Battle scene needed
## since Subcommander reads only unit fields and the arrays it's handed. Each test checks
## the returned {uid: directive} Dictionary shape, not sim side effects -- those are
## UnitLeader's own contract (test_unit_leader.gd) plus _apply_order_cmd's
## (test_battle.gd).

const UnitScript = preload("res://scripts/Unit.gd")
const SubcommanderScript = preload("res://scripts/Subcommander.gd")


func _unit(uid: int, pos: Vector2, team: int = 1) -> Unit:
	var u: Unit = UnitScript.new()
	add_child_autofree(u)   # runs _ready(): joins "units", sets the footprint
	u.uid = uid
	u.position = pos
	u.team = team
	return u


# --- trivial / degenerate cases -------------------------------------------------

func test_a_group_of_fewer_than_two_units_gets_no_directives() -> void:
	var solo := _unit(1, Vector2(600, 700))
	var cmd: Dictionary = SubcommanderScript.decide_group([solo], [solo])
	assert_true(cmd.is_empty(), "nothing to coordinate with only one (or zero) units")


func test_an_empty_group_gets_no_directives() -> void:
	var cmd: Dictionary = SubcommanderScript.decide_group([], [])
	assert_true(cmd.is_empty())


# --- line integrity ---------------------------------------------------------------

func test_line_integrity_holds_a_unit_that_races_ahead_of_the_group() -> void:
	var a := _unit(1, Vector2(600, 400))   # far closer to the enemy than its allies
	var b := _unit(2, Vector2(500, 700))
	var c := _unit(3, Vector2(700, 700))
	var enemy := _unit(4, Vector2(600, 100), 0)
	var group: Array = [a, b, c]
	var all_units: Array = [a, b, c, enemy]

	var directives: Dictionary = SubcommanderScript.decide_group(group, all_units)

	assert_true(directives.has(a.uid), "the unit far ahead of the line's median gets held")
	assert_eq(directives[a.uid]["type"], SubcommanderScript.DIRECTIVE_HOLD_LINE)
	# Held back to the line's own median depth (y=700, matching b/c) at its own
	# lateral (x) position -- rejoins the line rather than jumping to another unit's spot.
	assert_almost_eq(float(directives[a.uid]["x"]), 600.0, 0.1)
	assert_almost_eq(float(directives[a.uid]["y"]), 700.0, 0.1)
	assert_false(directives.has(b.uid), "b is already at the line's own depth")
	assert_false(directives.has(c.uid), "c is already at the line's own depth")


func test_line_integrity_leaves_a_unit_within_threshold_alone() -> void:
	var a := _unit(1, Vector2(600, 650))   # only a modest lead, under LINE_AHEAD_THRESHOLD
	var b := _unit(2, Vector2(500, 700))
	var c := _unit(3, Vector2(700, 700))
	var enemy := _unit(4, Vector2(600, 100), 0)
	var directives: Dictionary = SubcommanderScript.decide_group(
		[a, b, c], [a, b, c, enemy])
	assert_true(directives.is_empty(), "a routine few-step lead doesn't trigger a hold")


func test_line_integrity_exempts_a_unit_already_in_contact() -> void:
	var a := _unit(1, Vector2(600, 400))   # same far lead as the first test...
	a.state = Unit.State.FIGHTING           # ...but already fighting: not held back
	var b := _unit(2, Vector2(500, 700))
	var c := _unit(3, Vector2(700, 700))
	var enemy := _unit(4, Vector2(600, 100), 0)
	var directives: Dictionary = SubcommanderScript.decide_group(
		[a, b, c], [a, b, c, enemy])
	assert_false(directives.has(a.uid),
		"a unit already in a fight is left to that fight, not yanked back")


func test_no_living_enemies_means_no_line_integrity_directives() -> void:
	# No enemy anywhere -- there's no axis to advance along, so line integrity (and flank
	# coverage, which also depends on the axis) both no-op; only mutual support can still fire.
	var a := _unit(1, Vector2(600, 400))
	var b := _unit(2, Vector2(500, 700))
	var c := _unit(3, Vector2(700, 700))
	var directives: Dictionary = SubcommanderScript.decide_group([a, b, c], [a, b, c])
	assert_true(directives.is_empty())


# --- mutual support ----------------------------------------------------------------

func test_mutual_support_directs_the_nearest_idle_ally_to_the_fighting_unit() -> void:
	var fighter := _unit(1, Vector2(600, 600))
	fighter.state = Unit.State.FIGHTING
	var near_ally := _unit(2, Vector2(650, 600))   # 50 away
	var far_ally := _unit(3, Vector2(600, 750))     # 150 away
	var group: Array = [fighter, near_ally, far_ally]

	var directives: Dictionary = SubcommanderScript.decide_group(group, group)

	assert_eq(directives, {
		near_ally.uid: {"type": SubcommanderScript.DIRECTIVE_SUPPORT, "ward_uid": fighter.uid},
	}, "the nearer idle ally is sent to support -- the farther one gets nothing")


func test_mutual_support_skips_an_ally_already_committed_elsewhere() -> void:
	var fighter := _unit(1, Vector2(600, 600))
	fighter.state = Unit.State.FIGHTING
	var near_ally := _unit(2, Vector2(650, 600))
	near_ally.support_target = fighter   # already guarding a (any) ward
	var far_ally := _unit(3, Vector2(600, 750))
	var group: Array = [fighter, near_ally, far_ally]

	var directives: Dictionary = SubcommanderScript.decide_group(group, group)

	assert_eq(directives, {
		far_ally.uid: {"type": SubcommanderScript.DIRECTIVE_SUPPORT, "ward_uid": fighter.uid},
	}, "an already-committed ally is skipped in favour of the next nearest")


func test_mutual_support_skips_an_ally_mid_relief_swap() -> void:
	var fighter := _unit(1, Vector2(600, 600))
	fighter.state = Unit.State.FIGHTING
	var near_ally := _unit(2, Vector2(650, 600))
	near_ally.set_current_order(Order.new_relief(99))   # mid-swap for someone else
	var far_ally := _unit(3, Vector2(600, 750))
	var group: Array = [fighter, near_ally, far_ally]

	var directives: Dictionary = SubcommanderScript.decide_group(group, group)

	assert_eq(directives[far_ally.uid]["ward_uid"], fighter.uid)
	assert_false(directives.has(near_ally.uid))


func test_mutual_support_skips_an_ally_already_chasing_a_live_target() -> void:
	# The subcommander's own defense-in-depth counterpart to
	# UnitLeader.is_chasing_live_target: a unit mid-pursuit of a live foe is never even
	# offered as a directive candidate, so it's skipped in favour of the next-nearest
	# ally even though it's physically closer.
	var fighter := _unit(1, Vector2(600, 600))
	fighter.state = Unit.State.FIGHTING
	var chasing_ally := _unit(2, Vector2(640, 600))   # nearest by distance, but mid-chase
	var foe := _unit(3, Vector2(900, 600), 0)         # chasing_ally's live target
	chasing_ally.set_current_order(Order.new_attack(foe.uid))
	chasing_ally.target_enemy = foe
	var near_ally := _unit(4, Vector2(650, 600))      # next-nearest, free to be sent
	var group: Array = [fighter, chasing_ally, near_ally]

	var directives: Dictionary = SubcommanderScript.decide_group(group, group)

	assert_eq(directives, {
		near_ally.uid: {"type": SubcommanderScript.DIRECTIVE_SUPPORT, "ward_uid": fighter.uid},
	}, "an ally already chasing a live target of its own is skipped, even though nearest")


func test_no_idle_ally_in_range_means_no_support_directive() -> void:
	var fighter := _unit(1, Vector2(600, 600))
	fighter.state = Unit.State.FIGHTING
	var distant_ally := _unit(2, Vector2(600, 600 + SubcommanderScript.SUPPORT_CALL_RANGE + 50))
	var directives: Dictionary = SubcommanderScript.decide_group(
		[fighter, distant_ally], [fighter, distant_ally])
	assert_true(directives.is_empty(), "no ally close enough to call on")


# --- flank coverage -----------------------------------------------------------------

func test_flank_coverage_sends_a_unit_to_cover_an_outflanked_edge() -> void:
	var left := _unit(1, Vector2(400, 700))
	var mid := _unit(2, Vector2(600, 700))
	var right := _unit(3, Vector2(800, 700))
	var enemy_front := _unit(4, Vector2(600, 300), 0)
	# Sits 150 further out (in x) than the left flank, well within FLANK_ENEMY_RANGE and
	# well outside melee contact -- outflanking, not yet closed.
	var enemy_flanker := _unit(5, Vector2(250, 700), 0)
	# A third enemy that keeps the enemy team's centroid -- and so the axis this test's
	# expected coordinates are computed from -- directly north of the group, unskewed by
	# enemy_flanker's own sideways pull (its x offset from center exactly cancels
	# enemy_flanker's, keeping the axis vertical). It sits well outside FLANK_ENEMY_RANGE
	# of both flanks, so it never itself registers as a threat.
	var enemy_counterweight := _unit(6, Vector2(950, 300), 0)
	var group: Array = [left, mid, right]
	var all_units: Array = [left, mid, right, enemy_front, enemy_flanker, enemy_counterweight]

	var directives: Dictionary = SubcommanderScript.decide_group(group, all_units)

	assert_eq(directives, {
		mid.uid: {"type": SubcommanderScript.DIRECTIVE_COVER_FLANK, "x": 130.0, "y": 700.0,
			"flank_uid": left.uid},
	}, "the nearest available (non-flank) ally covers the outflanked left edge")


func test_the_flank_cover_spot_puts_no_man_on_the_flank_units_men() -> void:
	var flank := _unit(1, Vector2(400, 700))
	var cover := _unit(2, Vector2(600, 700))
	cover.facing = Vector2.UP   # fronting as the line does, square to the way out
	for turn in [0.0, PI / 6.0, PI / 4.0, PI / 2.0]:
		flank.facing = Vector2.UP.rotated(turn)
		cover.position = Vector2(600, 700)
		var directives: Dictionary = {}
		SubcommanderScript._cover_one_flank(flank, Vector2.LEFT, [flank, cover],
			[flank, cover, _unit(3, Vector2(250, 700), 0)], 1, directives)
		cover.position = Vector2(directives[cover.uid]["x"], directives[cover.uid]["y"])
		var nearest: float = INF
		for a in flank.soldier_world_slots(flank.soldiers):
			for b in cover.soldier_world_slots(cover.soldiers):
				nearest = minf(nearest, a.distance_to(b))
		assert_gt(nearest, flank.soldier_body_radius() + cover.soldier_body_radius(),
			"no place of the covering unit touches a man of a flank unit turned by %.2f" % turn)


## Put `cover` on its way under `directive`, as Battle does with the leader's order.
func _set_off(cover: Unit, directive: Dictionary) -> void:
	var spot := Vector2(directive["x"], directive["y"])
	var order := Order.new_move(spot)
	order.cover_uid = int(directive["flank_uid"])
	cover.set_current_order(order)
	cover.move_target = spot
	cover.has_move_target = true


## The covering unit passes the end unit on its way out, and so stands farther out than it does.
func test_a_covering_unit_farther_out_than_the_end_unit_goes_on_to_its_spot() -> void:
	var flank := _unit(1, Vector2(400, 700))
	var cover := _unit(2, Vector2(600, 850))
	var far_end := _unit(3, Vector2(900, 700))
	var all: Array = [flank, cover, far_end, _unit(4, Vector2(250, 500), 0), _unit(5, Vector2(1000, 0), 0)]
	var group: Array = [flank, cover, far_end]
	var sent: Dictionary = SubcommanderScript.decide_group(group, all, General.PLAN_DEFEND)
	assert_eq(sent[cover.uid]["type"], SubcommanderScript.DIRECTIVE_COVER_FLANK, "the reserve is sent")
	assert_eq(int(sent[cover.uid]["flank_uid"]), flank.uid, "to the threatened end")
	_set_off(cover, sent[cover.uid])
	cover.position = Vector2(330, 850)
	var after: Dictionary = SubcommanderScript.decide_group(group, all, General.PLAN_DEFEND)
	assert_eq(after[cover.uid]["type"], SubcommanderScript.DIRECTIVE_COVER_FLANK, "it goes on")
	assert_eq(int(after[cover.uid]["flank_uid"]), flank.uid, "to the same end")
	assert_eq(after[far_end.uid]["type"], SubcommanderScript.DIRECTIVE_HOLD_LINE, "and nobody else is sent")
	cover.retire_current_order()
	cover.has_move_target = false
	after = SubcommanderScript.decide_group(group, all, General.PLAN_DEFEND)
	assert_ne(int(after[cover.uid].get("flank_uid", -1)), flank.uid,
			"with its march over it is the end of the line itself")


## An enemy farther out still threatens the end when the covering unit has taken its place there.
func test_the_old_end_unit_is_not_taken_out_of_the_line_to_go_round_the_new_one() -> void:
	var old_end := _unit(1, Vector2(400, 700))
	var cover := _unit(2, Vector2(270, 700))
	var spare := _unit(3, Vector2(700, 900))
	var enemy := _unit(4, Vector2(150, 550), 0)
	_set_off(cover, {"x": 270.0, "y": 700.0, "flank_uid": old_end.uid})
	cover.retire_current_order()
	cover.has_move_target = false
	for case: Array in [[[old_end, cover, spare], [spare.uid]], [[old_end, cover], []]]:
		var directives: Dictionary = {}
		SubcommanderScript._cover_one_flank(cover, Vector2.LEFT, case[0], case[0] + [enemy], 1, directives)
		assert_eq(directives.keys(), case[1], "only a unit that is not next in line to it may go")


func test_with_both_ends_threatened_neither_end_unit_is_sent_to_the_other() -> void:
	var left := _unit(1, Vector2(400, 700))
	var right := _unit(2, Vector2(900, 700))
	var reserve := _unit(3, Vector2(600, 900))
	var all: Array = [left, right, reserve, _unit(4, Vector2(250, 500), 0), _unit(5, Vector2(1050, 500), 0)]
	var group: Array = [left, right, reserve]
	var sent: Dictionary = SubcommanderScript.decide_group(group, all, General.PLAN_DEFEND)
	var to: int = int(sent[reserve.uid]["flank_uid"])
	for uid: int in [left.uid, right.uid]:
		assert_eq(sent[uid]["type"], SubcommanderScript.DIRECTIVE_HOLD_LINE, "an end unit stays")
	_set_off(reserve, sent[reserve.uid])
	var after: Dictionary = SubcommanderScript.decide_group(group, all, General.PLAN_DEFEND)
	assert_eq(int(after[reserve.uid].get("flank_uid", -1)), to, "and the reserve goes on to the same end")


func test_a_unit_on_its_way_to_one_end_is_not_called_off_to_the_other() -> void:
	var left := _unit(1, Vector2(400, 700))
	var right := _unit(2, Vector2(900, 700))
	var reserve := _unit(3, Vector2(600, 900))
	var group: Array = [left, right, reserve]
	_set_off(reserve, {"x": 1170.0, "y": 700.0, "flank_uid": right.uid})
	var directives: Dictionary = {}
	SubcommanderScript._cover_one_flank(left, Vector2.LEFT, group, group + [_unit(4, Vector2(250, 500), 0)],
			1, directives, {}, right)
	assert_true(directives.is_empty(), "the left goes without, and the right keeps its reserve")


func test_a_unit_bound_for_the_same_spot_under_another_units_name_is_on_its_way() -> void:
	var flank := _unit(1, Vector2(400, 700))
	var cover := _unit(2, Vector2(700, 900))
	var nearer := _unit(3, Vector2(600, 700))
	var group: Array = [flank, cover, nearer]
	cover.facing = Vector2.UP
	_set_off(cover, {"x": 130.0, "y": 700.0, "flank_uid": 77})
	var spot: Vector2 = SubcommanderScript._next_in_line(flank, cover, Vector2.LEFT, group, true)
	_set_off(cover, {"x": spot.x, "y": spot.y, "flank_uid": 77})
	var directives: Dictionary = {}
	SubcommanderScript._cover_one_flank(flank, Vector2.LEFT, group,
			group + [_unit(4, Vector2(250, 900), 0)], 1, directives)
	assert_eq(directives.keys(), [cover.uid], "it goes on, and nobody nearer is sent in its stead")


func test_a_unit_on_its_way_keeps_its_spot_while_that_shifts_only_a_little() -> void:
	assert_eq(SubcommanderScript.COVER_DRIFT, 60.0, "3 m")
	var flank := _unit(1, Vector2(400, 700))
	var cover := _unit(2, Vector2(300, 900))
	for case: Array in [[0.15, true], [0.6, false]]:
		var outward: Vector2 = Vector2.LEFT.rotated(case[0])
		_set_off(cover, {"x": 130.0, "y": 700.0, "flank_uid": flank.uid})
		var spot: Vector2 = SubcommanderScript._beside(flank, cover, outward, [flank, cover])
		assert_eq(spot == Vector2(130, 700), case[1], "the front has swung by %.2f" % case[0])


func test_the_unit_already_on_its_way_covers_the_flank_though_another_is_nearer() -> void:
	var flank := _unit(1, Vector2(400, 700))
	var cover := _unit(2, Vector2(700, 900))
	var nearer := _unit(3, Vector2(600, 700))
	var enemy := _unit(4, Vector2(250, 900), 0)
	var group: Array = [flank, cover, nearer]
	for case: Array in [[Vector2(130, 700), cover], [Vector2(670, 700), nearer]]:
		_set_off(cover, {"x": case[0].x, "y": case[0].y, "flank_uid": flank.uid})
		var directives: Dictionary = {}
		SubcommanderScript._cover_one_flank(flank, Vector2.LEFT, group, group + [enemy], 1, directives)
		assert_eq(directives.keys(), [case[1].uid],
				"a unit bound for the other side of the end unit is not on its way here")


## The spot a covering unit of 60 is sent to past a flank unit at (400, 700), on a field whose west
## edge is at `west`, with `others` standing about; Vector2.INF where it is sent nowhere.
func _cover_spot(west: float, others: Array) -> Vector2:
	var flank := _unit(1, Vector2(400, 700))
	var cover := _unit(2, Vector2(600, 700))
	cover.facing = Vector2.UP
	cover.field_bounds = Rect2(west, 0, 2000, 2000)
	var directives: Dictionary = {}
	SubcommanderScript._cover_one_flank(flank, Vector2.LEFT, [flank, cover],
			[flank, cover, _unit(3, Vector2(250, 900), 0)] + others, 1, directives)
	if not directives.has(cover.uid):
		return Vector2.INF
	return Vector2(directives[cover.uid]["x"], directives[cover.uid]["y"])


func test_the_flank_cover_spot_is_on_the_field_or_nobody_is_sent() -> void:
	var half: float = _unit(9, Vector2.ZERO)._formation_local_half_extents().x
	assert_eq(_cover_spot(130.0 - half - 5.0, []), Vector2(130, 700), "with room there it is sent")
	assert_eq(_cover_spot(130.0 - half, []), Vector2.INF,
			"with its end man's body over the edge it is not")


## The leader's order to a spot on rock is pulled back toward where the unit stands, maybe onto a friend.
func test_the_flank_cover_spot_is_clear_of_rock_or_nobody_is_sent() -> void:
	var before: PathField = PathField.active
	var cover := _unit(9, Vector2.ZERO)
	var deep: float = cover._formation_local_half_extents().y + cover.soldier_body_radius()
	PathField.active = PathField.new(Rect2(-2000, 0, 4000, 2000))
	PathField.active.block_rect(Rect2(90, 700 + deep + 1, 60, 60))
	assert_eq(_cover_spot(-500.0, []), Vector2(130, 700), "with rock behind its ground it is sent")
	PathField.active.block_rect(Rect2(90, 700 + deep - 1, 60, 60))
	assert_eq(_cover_spot(-500.0, []), Vector2.INF, "with rock on its ground it is not")
	PathField.active = before


func test_the_flank_cover_spot_goes_past_a_third_unit_standing_there() -> void:
	var third := _unit(4, Vector2(100, 690))
	var spot: Vector2 = _cover_spot(-2000.0, [third])
	assert_almost_eq(spot.x, -170.0, 0.01, "next in line to the unit standing there")
	assert_almost_eq(spot.y, 700.0, 0.01, "in the flank unit's line")
	third.position = Vector2(100, 1500)
	third.has_move_target = true
	third.move_target = Vector2(100, 690)
	assert_almost_eq(_cover_spot(-2000.0, [third]).x, -170.0, 0.01, "or on its way there")


## A friend come up with its grid still turning onto its heading (Unit._grid_lag) stands on the ground
## its grid covers, which its facing alone does not tell.
func test_the_flank_cover_spot_goes_past_a_friend_whose_grid_lags_its_heading() -> void:
	for deg: int in [-74, -60, 30, 60, 70, 90]:
		var third := _unit(4, Vector2(130, 700))
		third.facing = Vector2.DOWN.rotated(deg_to_rad(deg))
		third._grid_lag = -deg_to_rad(deg)
		var spot: Vector2 = _cover_spot(-2000.0, [third])
		assert_true(spot.is_finite(), "it is sent, with the grid %d degrees behind" % deg)
		var cover := _unit(5, spot)
		cover.facing = Vector2.UP
		var nearest: float = INF
		for a in third.soldier_world_slots(third.soldiers):
			for b in cover.soldier_world_slots(cover.soldiers):
				nearest = minf(nearest, a.distance_to(b))
		assert_almost_eq(nearest, 4.0 * cover.soldier_body_radius(), 0.01,
				"and a man's width of open ground lies between them")


func test_flank_coverage_does_nothing_when_no_flank_is_threatened() -> void:
	var left := _unit(1, Vector2(400, 700))
	var mid := _unit(2, Vector2(600, 700))
	var right := _unit(3, Vector2(800, 700))
	var enemy_front := _unit(4, Vector2(600, 300), 0)   # only a frontal enemy, no flanker
	var directives: Dictionary = SubcommanderScript.decide_group(
		[left, mid, right], [left, mid, right, enemy_front])
	assert_true(directives.is_empty(), "no exposed flank: nothing to cover")


func test_flank_coverage_ignores_an_enemy_already_at_melee_contact() -> void:
	var left := _unit(1, Vector2(400, 700))
	var mid := _unit(2, Vector2(600, 700))
	var right := _unit(3, Vector2(800, 700))
	var enemy_front := _unit(4, Vector2(600, 300), 0)
	# Outflanking direction, but already within melee contact of `left` -- that unit's own
	# UnitLeader flank-threat reaction owns this case, not the subcommander.
	var contact: float = left.attack_range + Unit.RADIUS * 2.0 - 5.0
	var enemy_close := _unit(5, left.position + Vector2(-contact, 0.0), 0)
	# Same counterweight trick as the outflanked-edge test above: cancels enemy_close's
	# sideways pull on the enemy team's centroid, keeping the advance axis vertical so
	# this test's "nothing happens" expectation isn't confounded by line integrity also
	# firing off a diagonal axis (a real failure mode this test caught while it was being
	# written -- an unbalanced two-enemy setup skewed the axis enough that `left` read as
	# "ahead of the line" purely as a geometric artifact, independent of the contact check
	# this test actually means to exercise).
	var enemy_counterweight := _unit(6, Vector2(857, 300), 0)
	var directives: Dictionary = SubcommanderScript.decide_group(
		[left, mid, right], [left, mid, right, enemy_front, enemy_close, enemy_counterweight])
	assert_true(directives.is_empty(), "already in contact: the unit's own reaction handles it")


func test_flank_is_outflanked_at_exact_range_boundary() -> void:
	var flank := _unit(1, Vector2(600, 700))
	var outward := Vector2(-1.0, 0.0)
	# An enemy at exactly FLANK_ENEMY_RANGE along the outward axis is in range
	# because the reject threshold is strictly greater than (d > FLANK_ENEMY_RANGE).
	var enemy_exact := _unit(2, flank.position + outward * SubcommanderScript.FLANK_ENEMY_RANGE, 0)
	assert_true(SubcommanderScript._flank_is_outflanked(flank, outward, [enemy_exact], 1),
		"enemy at exact FLANK_ENEMY_RANGE is considered in range")
	# An enemy just beyond FLANK_ENEMY_RANGE is rejected.
	var enemy_outside := _unit(3, flank.position + outward * (SubcommanderScript.FLANK_ENEMY_RANGE + 0.1), 0)
	assert_false(SubcommanderScript._flank_is_outflanked(flank, outward, [enemy_outside], 1),
		"enemy just beyond FLANK_ENEMY_RANGE is rejected")
	# An enemy inside the skip band beyond FLANK_ENEMY_RANGE survives the squared reject;
	# without the exact check it would falsely evaluate to outflanked=true.
	var in_band_dist: float = SubcommanderScript.FLANK_ENEMY_RANGE * (
		1.0 + 0.4 * (sqrt(SoldierEnemyContact.SQRT_SKIP_BAND) - 1.0)
	)
	var enemy_in_band := _unit(4, flank.position + outward * in_band_dist, 0)
	assert_false(SubcommanderScript._flank_is_outflanked(flank, outward, [enemy_in_band], 1),
		"enemy inside skip band beyond FLANK_ENEMY_RANGE is rejected by exact check")


# --- priority ordering: support > flank coverage > line integrity ------------------


func test_support_takes_priority_over_a_hold_line_directive_on_the_same_unit() -> void:
	# `a` is simultaneously (1) the nearest idle ally to a fighting unit, so it qualifies
	# for a SUPPORT directive, and (2) far enough ahead of the group's own median to
	# qualify for a HOLD_LINE directive on its own. Support must win -- an ally already
	# needed for an active fight outranks ordinary line discipline.
	var fighter := _unit(1, Vector2(600, 420))
	fighter.state = Unit.State.FIGHTING
	var a := _unit(2, Vector2(600, 400))     # right next to the fighter; also "ahead"
	var b := _unit(3, Vector2(500, 700))
	var c := _unit(4, Vector2(700, 700))
	var enemy := _unit(5, Vector2(600, 100), 0)
	var group: Array = [fighter, a, b, c]
	var all_units: Array = [fighter, a, b, c, enemy]

	var directives: Dictionary = SubcommanderScript.decide_group(group, all_units)

	assert_eq(directives, {
		a.uid: {"type": SubcommanderScript.DIRECTIVE_SUPPORT, "ward_uid": fighter.uid},
	}, "a claimed by support, not also (or instead) held back for line integrity")


# --- defend plan directives --------------------------------------------------------

func test_defend_plan_holds_idle_units_at_their_positions() -> void:
	var a := _unit(1, Vector2(500, 700))
	var b := _unit(2, Vector2(600, 700))
	var c := _unit(3, Vector2(700, 700))
	var enemy := _unit(4, Vector2(600, 200), 0)
	var group: Array = [a, b, c]
	var all_units: Array = [a, b, c, enemy]

	var directives: Dictionary = SubcommanderScript.decide_group(
		group, all_units, "defend")

	assert_eq(directives.size(), 3, "every idle unit receives a defensive hold directive")
	assert_eq(directives[a.uid], {"type": SubcommanderScript.DIRECTIVE_HOLD_LINE, "x": 500.0, "y": 700.0})
	assert_eq(directives[b.uid], {"type": SubcommanderScript.DIRECTIVE_HOLD_LINE, "x": 600.0, "y": 700.0})
	assert_eq(directives[c.uid], {"type": SubcommanderScript.DIRECTIVE_HOLD_LINE, "x": 700.0, "y": 700.0})


func test_defend_plan_preserves_mutual_support_priority() -> void:
	var fighter := _unit(1, Vector2(500, 700))
	fighter.state = Unit.State.FIGHTING
	var supporter := _unit(2, Vector2(550, 700))
	var idle := _unit(3, Vector2(700, 700))
	var enemy := _unit(4, Vector2(500, 680), 0)
	var group: Array = [fighter, supporter, idle]
	var all_units: Array = [fighter, supporter, idle, enemy]

	var directives: Dictionary = SubcommanderScript.decide_group(
		group, all_units, "defend")

	assert_eq(directives[supporter.uid], {
		"type": SubcommanderScript.DIRECTIVE_SUPPORT,
		"ward_uid": fighter.uid,
	}, "supporter is dispatched to help the fighting neighbor")
	assert_eq(directives[idle.uid], {
		"type": SubcommanderScript.DIRECTIVE_HOLD_LINE,
		"x": 700.0,
		"y": 700.0,
	}, "unengaged idle unit continues holding position")


func test_reinforce_and_relief_orders_are_excluded_from_directives() -> void:
	var fighter := _unit(1, Vector2(500, 700))
	fighter.state = Unit.State.FIGHTING
	var reliever := _unit(2, Vector2(550, 700))
	reliever.current_order = Order.new_relief(fighter.uid)
	var host := _unit(42, Vector2(650, 700))
	var reserve := _unit(99, Vector2(650, 750))
	var reinforce := Order.new_reinforce(host.uid, 1)
	reinforce.friendly_target = host
	reserve.current_order = reinforce
	var idle := _unit(3, Vector2(700, 700))
	var enemy := _unit(4, Vector2(500, 680), 0)
	var group: Array = [fighter, reliever, host, reserve, idle]
	var all_units: Array = [fighter, reliever, host, reserve, idle, enemy]

	var directives: Dictionary = SubcommanderScript.decide_group(
		group, all_units, "defend")

	assert_false(directives.has(reliever.uid),
		"reliever with live RELIEF order is excluded from directives")
	assert_false(directives.has(reserve.uid),
		"reserve with live REINFORCE order is excluded from directives")

