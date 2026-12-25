extends GutTest
## Routed men rally on a leader of their own or on their standard (RallyLeaders): who holds which
## post, whom each reading of Unit.rally_on lets them rally on, that a unit with none left does not
## rally, and that it re-forms where he stops rather than at the middle of its scattered men.

const COUNT := 24
const FILES := 6
const TICK := 1.0 / 60.0


func _routed(on: int = RallyLeaders.On.LEADERS, cavalry := false) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = COUNT
	u.is_cavalry = cavalry
	u.rally_on = on
	add_child_autofree(u)
	u.position = Vector2(500, 500)
	u.facing = Vector2.UP
	u.frontage_override = FILES
	u.seed_sim_soldiers()
	u._rout()
	RallyLeaders.note_posts(u)
	return u


func _holder(u: Unit, post: int) -> int:
	return u._sim_rally_post.find(post)


func _fell(u: Unit, posts: Array) -> void:
	for i in range(u._sim_rally_post.size()):
		if u._sim_rally_post[i] in posts:
			u._sim_soldier_hp[i] = 0.0
	SoldierMelee.reap(u, null)


func test_the_front_rank_holds_the_posts() -> void:
	var u := _routed()
	assert_eq(u._sim_rally_post.count(RallyLeaders.Post.COMMANDER), 1, "one commander")
	assert_eq(u._sim_rally_post.count(RallyLeaders.Post.STANDARD), 1, "one standard")
	assert_eq(u._sim_rally_post.count(RallyLeaders.Post.FILE_LEADER), FILES - 2,
			"and the other files' first men")
	assert_eq(_holder(u, RallyLeaders.Post.COMMANDER), SoldierTakeUp._ilarch(u, COUNT),
			"the commander stands where the ilarch rides")
	var front: float = u._sim_soldier_pos[SoldierTakeUp._ilarch(u, COUNT)].y
	for i in range(COUNT):
		if u._sim_rally_post[i] != RallyLeaders.Post.NONE:
			assert_almost_eq(u._sim_soldier_pos[i].y, front, 0.01, "all of the front rank")


func test_men_all_together_rally_on_the_most_senior_left() -> void:
	var u := _routed()
	assert_eq(RallyLeaders.leader(u, 4), _holder(u, RallyLeaders.Post.COMMANDER), "the commander")
	_fell(u, [RallyLeaders.Post.COMMANDER])
	assert_eq(RallyLeaders.leader(u, 4), _holder(u, RallyLeaders.Post.STANDARD), "then the standard")
	_fell(u, [RallyLeaders.Post.STANDARD])
	assert_eq(u._sim_rally_post[RallyLeaders.leader(u, 4)], RallyLeaders.Post.FILE_LEADER,
			"then a file leader")
	assert_true(u._can_rally(), "so it may still rally")


func test_a_unit_with_no_leader_left_does_not_rally() -> void:
	var u := _routed()
	_fell(u, [RallyLeaders.Post.COMMANDER, RallyLeaders.Post.STANDARD,
			RallyLeaders.Post.FILE_LEADER])
	assert_eq(u.soldiers, COUNT - FILES, "setup: its front rank is cut down, the rest live")
	assert_false(u._can_rally(), "nobody takes up a post in the flight")
	u.rally_on = RallyLeaders.On.ANYWHERE
	assert_true(u._can_rally(), "a unit that rallies anywhere needs none")


func test_each_reading_names_its_man() -> void:
	for pair in [[RallyLeaders.On.COMMANDER, RallyLeaders.Post.COMMANDER],
			[RallyLeaders.On.STANDARD, RallyLeaders.Post.STANDARD]]:
		var u := _routed(pair[0])
		assert_eq(RallyLeaders.leader(u, 4), _holder(u, pair[1]))
		_fell(u, [pair[1]])
		assert_false(u._can_rally(), "he alone would do")


func test_a_leader_needs_his_men_near_him_and_must_be_on_his_feet() -> void:
	var u := _routed()
	var commander: int = _holder(u, RallyLeaders.Post.COMMANDER)
	var bearer: int = _holder(u, RallyLeaders.Post.STANDARD)
	u._sim_soldier_pos[commander] += Vector2(0, -u.rally_radius * 2.0)
	assert_eq(RallyLeaders.leader(u, 4), bearer, "a commander who has run off alone rallies nobody")
	u._sim_prone[bearer] = 1.0
	assert_eq(u._sim_rally_post[RallyLeaders.leader(u, 4)], RallyLeaders.Post.FILE_LEADER,
			"nor does a felled standard-bearer")
	for i in range(COUNT):
		u._sim_soldier_pos[i] = Vector2(500 + i * u.rally_radius * 2.0, 500)
	assert_false(u._can_rally(), "men each out of sight of the others do not rally")


func test_men_run_apart_rally_on_the_leader_most_of_them_are_near() -> void:
	var u := _routed()
	var commander: int = _holder(u, RallyLeaders.Post.COMMANDER)
	var gone: int = 0
	for i in range(COUNT):   # the commander runs off with a few men, enough to rally on their own
		if i == commander or (u._sim_rally_post[i] == RallyLeaders.Post.NONE and gone < 5):
			u._sim_soldier_pos[i] += Vector2(u.rally_radius * 3.0, 0)
			gone += 1 if i != commander else 0
	assert_eq(RallyLeaders.leader(u, 4), _holder(u, RallyLeaders.Post.STANDARD), "with the many")
	u.rally_on = RallyLeaders.On.COMMANDER
	assert_eq(RallyLeaders.leader(u, 4), commander, "unless they rally on their commander alone")


func test_it_reforms_on_the_leader_not_at_the_middle_of_its_men() -> void:
	var u := _routed()
	for i in range(COUNT):
		u._sim_body_vel[i] = Vector2.ZERO
	var commander: int = _holder(u, RallyLeaders.Post.COMMANDER)
	for i in range(COUNT / 2, COUNT):
		u._sim_soldier_pos[i] += Vector2(400, 0)   # half the men have run off to the east
	var at: Vector2 = u._sim_soldier_pos[commander]
	u._rally()
	var places: PackedVector2Array = u.soldier_world_slots(COUNT)
	assert_almost_eq(places[commander], at, Vector2(0.01, 0.01), "his place lies under him")
	assert_eq(u._sim_riding_back.count(1), COUNT - 1, "and all the others are on their way to him")
	assert_true(u._sim_rally_post.is_empty(), "the posts are the front rank's again")
	for t in range(120):
		SoldierBodies.step(u, TICK)
		SoldierBodies.couple(u, TICK)
	assert_lt(u._sim_soldier_pos[commander].distance_to(at), u.soldier_body_radius() * 2.0,
			"he stands while they come")
	assert_gt(u._sim_riding_back.count(1), 0, "foot stay on their way until in their places")


func test_a_leader_still_running_draws_the_unit_to_where_he_stops() -> void:
	var u := _routed()
	var commander: int = _holder(u, RallyLeaders.Post.COMMANDER)
	for i in range(COUNT):
		u._sim_body_vel[i] = Vector2(0, -u.move_speed)
		if i >= COUNT / 2:
			u._sim_soldier_pos[i] += Vector2(400, 0)
	u._rally()
	var laid: Vector2 = u.position
	while u.pulling_up(commander):
		SoldierBodies.step(u, TICK)
		SoldierBodies.couple(u, TICK)
		if u.pulling_up(commander):
			assert_eq(u.position, laid, "the grid waits for him")
	for t in range(240):
		SoldierBodies.step(u, TICK)
		SoldierBodies.couple(u, TICK)
	assert_lt(u.soldier_world_slots(COUNT)[commander].distance_to(u._sim_soldier_pos[commander]),
			u.soldier_body_radius(), "he stands in his place")
	assert_lt(absf(u.position.x - 500.0), 100.0, "and the unit by him, not toward the others")


func test_anywhere_reforms_at_the_middle_of_the_men() -> void:
	var u := _routed(RallyLeaders.On.ANYWHERE)
	u._rally()
	assert_true(u._sim_riding_back.is_empty(), "nobody is on his way to a leader")


func test_posts_are_saved_with_the_battle() -> void:
	var u := _routed(RallyLeaders.On.STANDARD)
	u.rally_radius = 120.0
	var v: Unit = Unit.new()
	add_child_autofree(v)
	v.apply_snapshot_dict(u.to_snapshot_dict())
	assert_eq(v._sim_rally_post, u._sim_rally_post)
	assert_eq(v.rally_on, RallyLeaders.On.STANDARD)
	assert_eq(v.rally_radius, 120.0)
