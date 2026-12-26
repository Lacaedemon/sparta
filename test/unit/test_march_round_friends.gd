extends GutTest
## A block ordered past a friendly block standing across its way (MarchRoundFriends): its guide
## leads it by the shortest way past all of them, its men all come up on their places, and its order
## ends. Where no way is open, or its mark lies in among the friends, it halts as it comes up on them
## and its order ends there.

const SEED := 2103

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## A drill with a 30-man block, 8 files wide, at (600, 700) and a friendly block across its way
## south, a little to the east, so its west flank is the nearer.
const ONE_FRIEND := [
		{"team": 0, "type": "Infantry", "x": 600, "y": 700, "count": 30, "facing": [0, 1]},
		{"team": 0, "type": "Infantry", "x": 640, "y": 900, "count": 120, "facing": [0, 1]}]


func _start(scenario: Array = ONE_FRIEND, map: Dictionary = {}) -> Array[Unit]:
	Replay.forced_seed = SEED
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.scenario = scenario
	for part: String in map:
		_battle.set(part, map[part])
	add_child(_battle)
	for _i in range(8):
		await get_tree().physics_frame
	var out: Array[Unit] = []
	for child in _battle._units.get_children():
		if child is Unit:
			out.append(child)
	out.sort_custom(func(a: Unit, b: Unit) -> bool: return a.uid < b.uid)
	return out


## Order `u` to `dest` and watch it (_watch).
func _march(u: Unit, dest: Vector2, ticks: int, after: int, ground: Array[Rect2] = []) -> Dictionary:
	_battle.enqueue_order([u.uid], dest, -1)
	return await _watch(u, ticks, after, ground)


## Run until `u`'s order ends or `ticks` have passed, then `after` more: the tick it ended (`ticks` if
## not), the furthest west and east `u` stood, the most of its men ever on one of `ground` at once, and
## how often its guide turned back, heading for a point over 90 degrees from the last and more than a
## file's space off: a shorter way is a step aside, as one clears a corner on a deeper front. Backing off
## for room to turn (StepOff) is no turn.
func _watch(u: Unit, ticks: int, after: int, ground: Array[Rect2] = []) -> Dictionary:
	var out := {"took": ticks, "west": u.position.x, "east": -INF, "most": 0, "back": 0}
	var last := Vector2.ZERO
	for t in range(ticks):
		await get_tree().physics_frame
		out["west"] = minf(out["west"], u.position.x)
		out["east"] = maxf(out["east"], u.position.x)
		for box in ground:
			out["most"] = maxi(out["most"], Array(u._sim_soldier_pos).filter(box.has_point).size())
		if u.has_move_target:
			var way: PackedVector2Array = u._kept_way.get("points", PackedVector2Array())
			var to: Vector2 = (u.move_target if way.is_empty() else way[0]) - u.position
			if to.length() > u.file_pitch_wu() and not StepOff.on_leg(u):
				out["back"] += int(to.dot(last) < 0.0)
				last = to
		elif u.current_order == null:
			out["took"] = t
			break
	for _t in range(after):
		await get_tree().physics_frame
	return out


## Order `u` to `dest` and run until its guide has looked for his way, once its men have the word.
func _set_off(u: Unit, dest: Vector2) -> void:
	_battle.enqueue_order([u.uid], dest, -1)
	for _t in range(120):
		if not u._kept_way.is_empty():
			return
		await get_tree().physics_frame


## The field ground the men of `f`, who faces straight along the field, stand on, bodies and all.
func _ground(f: Unit) -> Rect2:
	var out := Rect2(f._sim_soldier_pos[0], Vector2.ZERO)
	for p in f._sim_soldier_pos:
		out = out.expand(p)
	return out.grow(f.soldier_body_radius())


## A 60-man block at each of `places`, facing south.
func _blocks(places: Array) -> Array[Unit]:
	return await _start(places.map(func(at: Vector2) -> Dictionary:
			return {"team": 0, "type": "Infantry", "x": at.x, "y": at.y, "count": 60, "facing": [0, 1]}))


## March the first of 60-man blocks standing at `places` to `dest`, the rest standing friends, and see
## that its order ends there within `ticks`, its men on their places, that no more than `crowded` of
## them were ever on a friend's ground at once, and that its guide never turned back: no point he heads
## for lies over 90 degrees from the last.
func _march_past(places: Array, dest: Vector2, ticks: int, crowded: int = 0, gait: int = -1,
		after: int = 120) -> void:
	var units: Array[Unit] = await _blocks(places)
	var u: Unit = units[0]
	var ground: Array[Rect2] = []
	for f in units.slice(1):
		ground.append(_ground(f))
	_battle.enqueue_order([u.uid], dest, -1, _battle.OrderMode.NORMAL, _battle.GroupAttackMode.FOCUSED, gait)
	var run: Dictionary = await _watch(u, ticks, after, ground)
	gut.p("past %d friends: %s, at %s, furthest off %.1f" % [ground.size(), run, u.position, _furthest_off(u)])
	assert_lt(run["took"], ticks, "its order ended")
	assert_lt(u.position.distance_to(dest), 2.0 * u.soldier_body_radius(), "at its mark")
	assert_lt(_furthest_off(u), u.file_pitch_wu(), "its men on their places")
	assert_eq(run["back"], 0, "its guide never turned back")
	assert_lte(run["most"], crowded, "its men kept off the friends' ground")


func test_a_block_goes_round_a_two_line_deployment() -> void:
	await _march_past([Vector2(700, 500), Vector2(480, 500), Vector2(920, 500), Vector2(480, 700),
			Vector2(700, 700), Vector2(920, 700)], Vector2(700, 1000), 5400)


## It stands nearer the first friends than its half-diagonal, so it backs off for room to wheel (StepOff),
## and no man comes over the edge of their ground.
func test_a_block_starting_close_up_to_friends_goes_round_all_of_them() -> void:
	await _march_past([Vector2(700, 200), Vector2(596, 319), Vector2(876, 404), Vector2(583, 697)],
			Vector2(700, 1000), 4800)


func test_a_block_keeps_to_one_way_past_friends_on_either_hand() -> void:
	await _march_past([Vector2(700, 200), Vector2(722, 844), Vector2(599, 638), Vector2(941, 253)],
			Vector2(700, 1000), 3600)


## Rock stands against the friends' west flank, the nearer, so the way is round the east one.
func test_a_hill_beside_the_friends_is_gone_round_with_them() -> void:
	const TICKS := 3000
	var units: Array[Unit] = await _start()
	var u: Unit = units[0]
	var theirs: Rect2 = _ground(units[1])
	var rock := Rect2(300, 860, theirs.position.x - 310.0, 80)
	PathField.active.block_rect(rock)
	var dest := Vector2(600, 1150)
	var run: Dictionary = await _march(u, dest, TICKS, 0, [rock, theirs])
	gut.p("hill and friends: %s, at %s" % [run, u.position])
	assert_lt(run["took"], TICKS, "its order ended")
	assert_lt(u.position.distance_to(dest), 2.0 * u.soldier_body_radius(), "at its mark")
	assert_gt(run["east"], theirs.end.x, "round the east flank, past the end of both")
	assert_eq(run["most"], 0, "and no man was on the rock or the friends' ground")


## Rock from either side of the field to 10 wu from the flanks of `f`, 80 wu deep: no way past it.
func _wall_off(f: Unit) -> void:
	var ground: Rect2 = _ground(f)
	var field: Rect2 = f.field_bounds
	for x: Array in [[field.position.x, ground.position.x - 10.0], [ground.end.x + 10.0, field.end.x]]:
		PathField.active.block_rect(Rect2(x[0], f.position.y - 40.0, x[1] - x[0], 80))


func test_a_block_with_no_way_past_halts_short_and_its_order_ends() -> void:
	const TICKS := 1200
	var units: Array[Unit] = await _start()
	var u: Unit = units[0]
	var ground: Rect2 = _ground(units[1])
	_wall_off(units[1])
	var run: Dictionary = await _march(u, Vector2(600, 1150), TICKS, 120)
	var front: float = Array(u._sim_soldier_pos).map(func(p: Vector2) -> float: return p.y).max()
	gut.p("no way: %s, at %s, front %.1f, friends from %.1f" % [run, u.position, front, ground.position.y])
	assert_lt(run["took"], TICKS, "its order ended")
	assert_lt(front, ground.position.y, "it halted short of them")
	assert_gt(front, ground.position.y - 4.0 * u.file_pitch_wu(), "where it came up on them")
	assert_lt(_furthest_off(u), u.file_pitch_wu(), "its men on their places")


## A gap in a line 4 wu wider than the block, which starts behind the next one along: it goes to the
## ground behind the gap, where it can wheel, and from there straight in.
func test_a_block_sent_from_the_side_fills_a_gap_in_a_line() -> void:
	const TICKS := 3600
	var units: Array[Unit] = await _blocks([Vector2(511, 450), Vector2(509, 700), Vector2(891, 700)])
	var u: Unit = units[0]
	var gap: float = _ground(units[2]).position.x - _ground(units[1]).end.x
	assert_almost_eq(gap, 2.0 * (u._formation_local_half_extents().x + u.soldier_body_radius()) + 4.0, 0.1,
			"precondition: 2 wu to spare on either hand")
	var run: Dictionary = await _march(u, Vector2(700, 700), TICKS, 120)
	gut.p("gap: %s, at %s, furthest off %.1f" % [run, u.position, _furthest_off(u)])
	assert_lt(run["took"], TICKS, "its order ended")
	assert_lt(u.position.distance_to(Vector2(700, 700)), 2.0 * u.soldier_body_radius(), "in its place in the line")


## Two walls of rock leave a gap of 200 wu, less than the block needs to wheel, so no way is open with
## room to spare, and it goes through as it does with nobody about. Friends stand on the straight line
## to its mark, off the way it walks to the gap: they do not end its march.
func test_friends_off_the_way_to_a_narrow_gap_in_the_rock_do_not_end_a_march() -> void:
	const TICKS := 1600
	var map: Dictionary = BattleMap.parse({"field": [800, 1000], "terrain": [
			{"rect": [0, 450, 300, 200], "type": "hill", "kind": "block"},
			{"rect": [500, 450, 300, 200], "type": "hill", "kind": "block"}]})
	var units: Array[Unit] = await _start([
			{"team": 0, "type": "Infantry", "x": 150, "y": 150, "count": 60, "facing": [0, 1]},
			{"team": 0, "type": "Infantry", "x": 100, "y": 395, "count": 60, "facing": [0, 1]}], map)
	var u: Unit = units[0]
	_battle.enqueue_order([u.uid], Vector2(150, 850), -1, _battle.OrderMode.NORMAL,
			_battle.GroupAttackMode.FOCUSED, Unit.GAIT_RUN)
	var past: int = TICKS
	for t in range(TICKS):
		await get_tree().physics_frame
		if u.position.y > 650.0:
			past = t
			break
	assert_lt(past, TICKS, "it went through the gap, past the far side of the rock")
	assert_true(u.has_move_target, "and is still on its way to its mark")


## A man cut off far from the rest is one man to go past, not ground his block holds.
func test_a_man_far_from_his_place_does_not_add_to_the_ground_his_block_holds() -> void:
	var units: Array[Unit] = await _start()
	var friends: Unit = units[1]
	var ground: Rect2 = friends._ground_box
	for i: int in [0, 60, 119]:
		var stood: Vector2 = friends._sim_soldier_pos[i]
		friends._sim_soldier_pos[i] = stood + Vector2(-300, -200)
		FriendsGround.take([friends])
		assert_true(ground.grow(0.01).encloses(friends._ground_box), "man %d adds no ground" % i)
		assert_almost_eq(friends._ground_box.get_area(), ground.get_area(),
				ground.size[ground.size.max_axis_index()] * friends.rank_pitch_wu(), "and takes his own place off it at most")
		friends._sim_soldier_pos[i] = stood


func test_a_block_goes_on_the_same_from_a_snapshot_taken_on_the_way_round() -> void:
	const TICKS := 300
	var units: Array[Unit] = await _start()
	var uid: int = units[0].uid
	units[0].relational_keeping = false   # a test of the slot grid
	_battle.enqueue_order([uid], Vector2(600, 1150), -1)
	for _t in range(600):
		await get_tree().physics_frame
	assert_true(units[0]._going_round_friends, "precondition: it is on its way round")
	var saved: Dictionary = _battle.capture_snapshot()
	var runs: Array[PackedVector2Array] = []
	for _run in range(2):
		for _t in range(TICKS):
			await get_tree().physics_frame
		var u: Unit = _battle._units.get_children().filter(func(c: Node) -> bool:
				return c is Unit and c.uid == uid)[0]
		runs.append(u._sim_soldier_pos.duplicate())
		_battle.restore_snapshot(saved)
	assert_eq(runs[1], runs[0], "every man where he was the first time")


## The furthest any man of `u` stands from his place.
func _furthest_off(u: Unit) -> float:
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	var out: float = 0.0
	for i in range(u.soldiers):
		out = maxf(out, u._sim_soldier_pos[i].distance_to(slots[i]))
	return out


func test_a_block_ordered_past_standing_friends_goes_round_their_nearer_flank() -> void:
	const TICKS := 2400
	var units: Array[Unit] = await _start()
	var u: Unit = units[0]
	var friends: Unit = units[1]
	var stood: Vector2 = friends.position
	var flank: float = INF
	for p in friends._sim_soldier_pos:
		flank = minf(flank, p.x)
	var dest := Vector2(600, 1150)
	var run: Dictionary = await _march(u, dest, TICKS, 120)
	gut.p("round: %s, at %s, furthest off %.1f" % [run, u.position, _furthest_off(u)])
	assert_lt(run["took"], TICKS, "its order ended")
	assert_lt(u.position.distance_to(dest), 2.0 * u.soldier_body_radius(), "at its mark")
	assert_lt(run["west"], flank, "it went round the west flank, the nearer")
	assert_lt(_furthest_off(u), u.file_pitch_wu(), "and no man was left behind")
	assert_lt(friends.position.distance_to(stood), friends.soldier_body_radius(),
			"the friends kept their ground")


func test_a_block_ordered_onto_ground_friends_hold_halts_short_and_its_order_ends() -> void:
	const TICKS := 1200
	var units: Array[Unit] = await _start()
	var u: Unit = units[0]
	var friends: Unit = units[1]
	var run: Dictionary = await _march(u, friends.position, TICKS, 120)
	var front: float = Array(u._sim_soldier_pos).map(func(p: Vector2) -> float: return p.y).max()
	var rear: float = Array(friends._sim_soldier_pos).map(func(p: Vector2) -> float: return p.y).min()
	gut.p("onto: %s, at %s, front %.1f, friends' rear %.1f, furthest off %.1f" % [run, u.position,
			front, rear, _furthest_off(u)])
	assert_lt(run["took"], TICKS, "its order ended")
	assert_lt(front, rear, "none of its men went in among the friends")
	assert_gt(front, rear - 4.0 * u.file_pitch_wu(), "and it came up on them")
	assert_lt(_furthest_off(u), u.file_pitch_wu(), "its men on their places")


func test_a_block_rubbing_shoulders_with_its_neighbour_in_the_line_can_march_off() -> void:
	const TICKS := 1200
	var units: Array[Unit] = await _start()
	var u: Unit = units[0]
	var friends: Unit = units[1]
	var apart: float = u._formation_local_half_extents().x + friends._formation_local_half_extents().x \
			+ u.soldier_body_radius() + friends.soldier_body_radius()
	u.position = friends.position - Vector2(apart - 1.0, 0)   # their end files overlap by 1 wu
	u.seed_sim_soldiers()
	await get_tree().physics_frame
	var dest: Vector2 = u.position + Vector2(0, 30)
	assert_eq(MarchRoundFriends.way(u, dest)[0], dest, "its mark is its own, though bodies rub there")
	var run: Dictionary = await _march(u, dest, TICKS, 0)
	assert_lt(run["took"], TICKS, "its order ended")
	assert_lt(u.position.distance_to(dest), 2.0 * u.soldier_body_radius(), "at its mark")


## Whether `u`'s guide leads it round friends on a march to `dest`.
func _goes_round(u: Unit, dest: Vector2) -> bool:
	return MarchRoundFriends.way(u, dest)[1].is_finite()


## A guide among the friends' ranks can only go out through them, so he leads straight on.
func test_friends_its_guide_stands_among_are_not_marched_round() -> void:
	var units: Array[Unit] = await _start()
	var u: Unit = units[0]
	var dest := Vector2(600, 1150)
	assert_true(_goes_round(u, dest), "clear of them: round them")
	u.position = units[1].position
	assert_false(_goes_round(u, dest), "among them: straight on")


## Show `f` as having gone on a wu this tick, as when the block steps off, and take its ground then.
func _step_off(f: Unit) -> void:
	f._approach_velocity = Vector2(0, Engine.physics_ticks_per_second)
	FriendsGround.take([f])


## Friends told to march off are not gone round, though their men have not stepped off yet: the signal
## is heard by all. Told to turn where they stand, they stay, and are gone round.
func test_friends_about_to_march_off_are_not_marched_round() -> void:
	var units: Array[Unit] = await _start()
	var u: Unit = units[0]
	var friends: Unit = units[1]
	var dest := Vector2(600, 1150)
	assert_true(_goes_round(u, dest), "standing: round them")
	friends.quarter_turn(1)
	FriendsGround.take([friends])
	assert_true(_goes_round(u, dest), "turning where they stand: round them")
	_battle.enqueue_order([friends.uid], Vector2(1200, 900), -1)
	FriendsGround.take([friends])
	assert_eq(friends._approach_velocity, Vector2.ZERO, "precondition: they have not stepped off")
	assert_false(_goes_round(u, dest), "told to go: straight on")
	_step_off(friends)
	assert_false(_goes_round(u, dest), "stepping off: straight on")


## A block held up behind a friend is about to go, whether that one goes on or stays; two that hold back
## for each other stand.
func test_blocks_that_hold_back_for_each_other_stand() -> void:
	var units: Array[Unit] = await _start()
	for u in units:
		u.set_current_order(Order.new_move(u.position + Vector2(300, 0)))
		u.has_move_target = true
	units[0]._held_up_by = units[1].uid
	assert_true(MarchingOff.about_to(units[0], units), "behind one that goes on")
	units[1].has_move_target = false
	assert_true(MarchingOff.about_to(units[0], units), "behind one that stays, till he has looked again")
	assert_false(MarchingOff.about_to(units[1], units), "one with no march in hand")
	units[1].has_move_target = true
	units[1]._held_up_by = units[0].uid
	assert_false(MarchingOff.about_to(units[0], units), "each behind the other")
	units[1]._held_up_by = -1
	units[1]._kept_way = {"points": PackedVector2Array()}
	assert_false(MarchingOff.about_to(units[1], units), "with no way open")


## A line of unlike blocks ordered off sideways together, each onto the ground of the next or beyond it.
## Each turns and steps off in its own time, and none takes the rest for blocks that stay.
func test_a_line_ordered_off_together_marches_off_together() -> void:
	const TICKS := 1500
	const SHIFT := Vector2(220, 52)
	var units: Array[Unit] = await _start([
			{"team": 0, "type": "Spearmen", "x": 400, "y": 700, "count": 140, "facing": [0, 1]},
			{"team": 0, "type": "Infantry", "x": 571, "y": 705, "count": 120, "facing": [0, 1]},
			{"team": 0, "type": "Archers", "x": 922, "y": 660, "count": 90, "facing": [0, 1]}])
	var dests: Array = units.map(func(u: Unit) -> Vector2: return u.position + SHIFT)
	for i in range(units.size()):
		_battle.enqueue_order([units[i].uid], dests[i], -1)
	# The archers lead, with nobody before them; the two behind are the ones who might give up.
	var short: Array = []
	for _t in range(TICKS):
		await get_tree().physics_frame
		short = range(2).map(func(i: int) -> float: return units[i].position.distance_to(dests[i]))
		if short.max() < 2.0 * units[0].soldier_body_radius():
			break
	assert_lt(short.max(), 2.0 * units[0].soldier_body_radius(), "each at its mark, off by %s" % [short])


## A guide keeps to the way he found while the friends stand, and it stays the one he would find if he
## looked again. Once they close it he finds another.
func test_a_guide_keeps_to_his_way_until_it_closes() -> void:
	var units: Array[Unit] = await _start()
	var u: Unit = units[0]
	var dest := Vector2(600, 1150)
	await _set_off(u, dest)
	assert_false(u._kept_way.is_empty(), "precondition: he has looked")
	for t in range(600):
		await get_tree().physics_frame
		var kept: Vector2 = MarchRoundFriends.way(u, dest, true)[1]
		if kept.distance_to(MarchRoundFriends.way(u, dest)[1]) > 1.0:
			fail_test("tick %d: he heads for %s, and would find %s" % [t, kept, MarchRoundFriends.way(u, dest)[1]])
			return
	var points: PackedVector2Array = u._kept_way["points"]
	assert_gt(points.size(), 1, "precondition: he is still on his way round")
	units[1]._ground_box = units[1]._ground_box.expand(points[0].rotated(-units[1]._grid_angle_at_step))
	var after: Vector2 = MarchRoundFriends.way(u, dest, true)[1]
	assert_gt(after.distance_to(points[0]), u.corner_clearance() - 1.0, "closed: he keeps off their new ground")


## When friends he went round march off he looks again, and may then pass others the other
## way: here the first block sends him west, and the second is shorter to pass on its east without it.
func test_a_guide_looks_again_when_friends_he_goes_round_march_off() -> void:
	var units: Array[Unit] = await _start(ONE_FRIEND + [
			{"team": 0, "type": "Infantry", "x": 560, "y": 1250, "count": 60, "facing": [0, 1]}])
	var u: Unit = units[0]
	var dest := Vector2(600, 1550)
	await _set_off(u, dest)
	var west: Vector2 = MarchRoundFriends.way(u, dest, true)[1]
	assert_lt(west.x, u.position.x, "precondition: he goes round the first block by its west")
	_step_off(units[1])
	var kept: Vector2 = MarchRoundFriends.way(u, dest, true)[1]
	assert_lt(kept.distance_to(MarchRoundFriends.way(u, dest)[1]), 1.0, "the way he would find afresh")
	assert_gt(kept.x, u.position.x, "by the east of the second")


## When the one friend he went round steps off he has no way left to keep to, so when it halts again,
## a little to the east, he goes the way he would find afresh.
func test_a_guide_looks_afresh_when_a_friend_he_went_round_halts_again() -> void:
	var units: Array[Unit] = await _start()
	var u: Unit = units[0]
	var dest := Vector2(600, 1150)
	await _set_off(u, dest)
	assert_true(MarchRoundFriends.way(u, dest, true)[1].is_finite(), "precondition: he goes round them")
	var stood: Rect2 = units[1]._ground_box
	_step_off(units[1])
	assert_false(MarchRoundFriends.way(u, dest, true)[1].is_finite(), "stepping off: straight on")
	assert_true(u._kept_way.is_empty(), "with no way kept")
	units[1]._ground_box = Rect2(stood.position + Vector2(40, 150).rotated(-units[1]._grid_angle_at_step),
			stood.size)
	var kept: Vector2 = MarchRoundFriends.way(u, dest, true)[1]
	assert_lt(kept.distance_to(MarchRoundFriends.way(u, dest)[1]), 1.0, "halted again: the way afresh")


## A block sent to relieve one in a line comes up through the line by the relief's own drill: it is led
## round a friend who stands short of the line, not round the blocks beside the one it relieves.
func test_a_block_sent_to_relieve_another_is_not_led_round_the_line() -> void:
	var units: Array[Unit] = await _blocks([Vector2(700, 700), Vector2(503, 700), Vector2(897, 700),
			Vector2(546, 200), Vector2(620, 420)])
	_battle.enqueue_order([units[3].uid], units[0].position, units[0].uid)
	for _t in range(60):
		await get_tree().physics_frame
	assert_eq(units[3].current_order.type, Order.Type.RELIEF, "precondition: it is on its relief")
	assert_true(FriendsGround.standing(units[4]).has(units[1]) and FriendsGround.standing(units[4]).has(units[2]),
			"precondition: the line stands")
	assert_eq(FriendsGround.standing(units[3]), [units[4]] as Array[Unit], "it goes round the one on the way alone")
	units[3].has_move_target = false
	assert_true(FriendsGround.standing(units[3]).is_empty(), "sent into a fight, it goes at the foe")


## A relief and a reinforcement past a friend who stands on the way: none of its men walk among his, and it
## comes up to the friend it was sent to.
func test_a_block_sent_to_a_friend_goes_round_another_on_the_way() -> void:
	for reinforce: bool in [false, true]:
		var units: Array[Unit] = await _blocks([Vector2(700, 800), Vector2(503, 800), Vector2(870, 555),
				Vector2(1000, 350)])
		var u: Unit = units[3]
		var host: Unit = units[0]
		var cmd: Dictionary = {"units": [u.uid], "x": host.position.x, "y": host.position.y,
				"target": host.uid, "mode": _battle.OrderMode.NORMAL}
		if reinforce:
			cmd["reinforce"] = _battle.ReinforceAxis.FILES
		_battle._apply_order_cmd(cmd)
		var among: int = 0
		var ended: bool = false
		for _t in range(3000):
			await get_tree().physics_frame
			ended = not is_instance_valid(u) or u.current_order == null and not u.has_move_target
			if ended:
				break
			var ground: Rect2 = units[2]._ground_box
			for p in u._sim_soldier_pos:
				among += int(ground.has_point(p.rotated(-units[2]._grid_angle_at_step)))
		assert_true(ended, "it gets there")
		assert_eq(among, 0, "and walks through nobody on the way")
		if reinforce:
			assert_eq(host.soldiers, 120, "and its men file in")
		await after_each()


## A friend sent to a block makes his own way to it, so its guide does not hold back for him: the men of a
## relief pass through each other.
func test_a_block_does_not_hold_back_for_the_one_relieving_it() -> void:
	await _keeps_pace_before_a_friend_sent("NORMAL")


## A supporter comes up to a block that goes on with its march: each would wait for the other for good.
func test_a_block_does_not_hold_back_for_the_one_supporting_it() -> void:
	await _keeps_pace_before_a_friend_sent("SUPPORT", Vector2(1100, 800))


## Send one block to another in `mode`, and that one to `mark` if given: while he comes on over the ground ahead of it, it keeps a pace so
## high that a friend it kept behind there would slow it.
func _keeps_pace_before_a_friend_sent(mode: String, mark: Vector2 = Vector2.INF) -> void:
	var units: Array[Unit] = await _blocks([Vector2(700, 800), Vector2(700, 400)])
	var host: Unit = units[0]
	_battle.enqueue_order([units[1].uid], host.position, host.uid, _battle.OrderMode[mode])
	if mark.is_finite():
		_battle.enqueue_order([host.uid], mark, -1)
	var in_the_way: bool = false
	for _t in range(240):
		await get_tree().physics_frame
		if not FriendsMarching.near(host).has(units[1]):
			continue
		var to := Vector2(host.position.x, host.position.y - 600.0)
		var extents: Vector2 = host._formation_local_half_extents()
		if is_finite(KeepBehind.room_behind(host, units[1], Vector2.UP, extents, units[1]._march_box)):
			in_the_way = true
			assert_eq(KeepBehind.pace(host, to, extents, 1e4), 1e4, "it keeps its pace")
			break
	assert_true(in_the_way, "precondition: he comes on over the ground ahead of it")


## Two blocks whose ranks are among each other's can only march on: neither waits for the other.
func test_blocks_whose_ranks_are_mixed_do_not_hold_each_other_up() -> void:
	var units: Array[Unit] = await _blocks([Vector2(700, 300), Vector2(790, 310)])
	var u: Unit = units[0]
	var f: Unit = units[1]
	f._march_box = f._ground_box
	assert_eq(KeepBehind.room_behind(u, f, Vector2.DOWN, u._formation_local_half_extents(), f._march_box), INF, "not ahead of him")
	_battle.enqueue_order([u.uid], Vector2(700, 700), -1)
	_battle.enqueue_order([f.uid], Vector2(790, 710), -1)
	for _t in range(500):
		await get_tree().physics_frame
	assert_gt(u.position.y, 440.0, "the one behind marches with the other")


## A reserve sent to reinforce a host goes by its order and joins the host's men: it does not go round him.
func test_a_reserve_does_not_go_round_the_host_it_reinforces() -> void:
	var units: Array[Unit] = await _blocks([Vector2(700, 700), Vector2(700, 450)])
	_battle._apply_order_cmd({"units": [units[1].uid], "x": units[0].position.x, "y": units[0].position.y,
			"target": units[0].uid, "mode": _battle.OrderMode.NORMAL, "reinforce": _battle.ReinforceAxis.FILES})
	assert_eq(units[1].current_order.type, Order.Type.REINFORCE, "precondition: it is on its way to reinforce")
	assert_true(FriendsGround.standing(units[1]).is_empty(), "the reserve goes round no friend")


## Every guide reads the ground as it was when the bodies came to rest, whatever moves men since.
func test_friends_ground_is_the_same_all_tick() -> void:
	var units: Array[Unit] = await _start()
	var u: Unit = units[0]
	var dest := Vector2(600, 1150)
	var way: PackedVector2Array = MarchRoundFriends.way(u, dest)
	for i in range(units[1]._sim_soldier_pos.size()):
		units[1]._sim_soldier_pos[i] += Vector2(0, 300)
	assert_eq(MarchRoundFriends.way(u, dest), way, "as it was till the next tick")
	FriendsGround.take([units[1]])
	assert_ne(MarchRoundFriends.way(u, dest), way, "and read again then")


## Two blocks told to march together, the first onto the ground the second is to leave: the second
## stands on its mark until its men step off, and then it is clear.
func test_a_block_marches_on_to_ground_its_friends_have_marched_off() -> void:
	const TICKS := 2400
	var units: Array[Unit] = await _start()
	var u: Unit = units[0]
	var friends: Unit = units[1]
	friends.reform_before_move = false
	var dest: Vector2 = friends.position
	_battle.enqueue_order([friends.uid], friends.position + Vector2(0, 400), -1)
	assert_ne(MarchRoundFriends.way(u, dest)[0], dest, "precondition: standing there, they hold its mark")
	var run: Dictionary = await _march(u, dest, TICKS, 0)
	assert_lt(run["took"], TICKS, "its order ended")
	assert_lt(u.position.distance_to(dest), 2.0 * u.soldier_body_radius(), "at its mark")


## Past the friends, a mark on the ground the block covers is gone to as it faces; a farther one is
## turned to.
func test_a_block_past_the_friends_goes_to_a_mark_beside_it_as_it_faces() -> void:
	var units: Array[Unit] = await _start()
	var u: Unit = units[0]
	u.relational_keeping = false   # a test of the slot grid
	var half: Vector2 = u._formation_local_half_extents()
	var near: Vector2 = u.position + Vector2(half.x * 0.5, half.y * 0.5)
	var far: Vector2 = u.position + Vector2(0, -300)
	u.has_move_target = true
	for mark: Vector2 in [near, far]:
		u.march_front = Vector2.ZERO
		u.move_target = Vector2(600, 1150)
		u._think(0.0)
		assert_true(u._going_round_friends, "precondition: the friends stand across its way")
		var ground: Rect2 = u._ground_box
		assert_true(ground.has_area(), "precondition: it stands")
		var saved: Dictionary = u.to_snapshot_dict()
		u._going_round_friends = false
		u._ground_box = Rect2()
		u.apply_snapshot_dict(saved)
		assert_true(u._going_round_friends, "which its snapshot keeps")
		assert_eq(u._ground_box, ground, "with the ground it holds")
		assert_eq(u.march_front, Vector2.ZERO, "going round them it turns along its way")
		u.move_target = mark
		u._think(0.0)
		assert_false(u._going_round_friends, "and not across its way to %s" % mark)
		assert_eq(u.march_front, u.facing if mark == near else Vector2.ZERO, "its front to %s" % mark)


## A block in haste turns its heading without its grid. The room it keeps is not read off that heading,
## which would make the other way the shorter each time it turned onto one.
## Its outer files fall back to pass between the first two, and come up again where it halts.
## From this start one man of its last rank ends up with comrades between him and his place, and it goes
## into the gap without waiting for him: he is behind it.
func test_a_block_in_haste_keeps_to_one_way() -> void:
	await _march_past([Vector2(700.01, 200), Vector2(932, 493), Vector2(620, 375), Vector2(577, 737)],
			Vector2(700, 1000), 3600, 6, Unit.GAIT_RUN, 400)


## Friends stand before the one it is sent onto, with a way round either side. Where it will halt shifts
## as it goes, but the mark it was given does not, so it keeps to one way.
func test_a_block_sent_onto_friends_behind_others_keeps_to_one_way() -> void:
	const TICKS := 4000
	var units: Array[Unit] = await _blocks([Vector2(700, 200), Vector2(624, 355), Vector2(873, 386),
			Vector2(934, 502)])
	var u: Unit = units[0]
	var run: Dictionary = await _march(u, units[3].position, TICKS, 300)
	gut.p("behind others: %s, at %s" % [run, u.position])
	assert_lt(run["took"], TICKS, "its order ended")
	assert_eq(run["back"], 0, "its guide never turned back")
	assert_lt(u.position.distance_to(units[3].position), 2.0 * u.corner_clearance(), "beside the friends it was sent onto")
	assert_lt(_furthest_off(u), u.file_pitch_wu(), "its men on their places")


## Its first leg ends among friends, so it halts where it comes up on them, then sets off on the next.
func test_a_queued_leg_that_ends_short_of_friends_ends_in_a_halt() -> void:
	const TICKS := 3600
	var units: Array[Unit] = await _blocks([Vector2(700, 450), Vector2(700, 700)])
	var u: Unit = units[0]
	var theirs: Rect2 = _ground(units[1])
	var dest := Vector2(1000, 450)
	_battle.enqueue_order([u.uid], units[1].position, -1)
	_battle.enqueue_order([u.uid], dest, _battle.ORDER_APPEND_WAYPOINT)
	var pace: float = INF
	var took: int = TICKS
	var most: int = 0
	for t in range(TICKS):
		await get_tree().physics_frame
		most = maxi(most, Array(u._sim_soldier_pos).filter(theirs.has_point).size())
		if is_inf(pace) and u.has_move_target and not u._has_queued_move_leg():
			pace = u._sim_body_vel[SoldierKeepingGuide.guide_of(u)].length()
		if u.current_order == null and not u.has_move_target:
			took = t
			break
	gut.p("queued: took %d, at %s, pace at the turn %.1f, most on their ground %d" % [took, u.position, pace, most])
	assert_lt(pace, 2.0 * u.accel / 60.0, "it had come to a halt")
	assert_lt(took, TICKS, "its orders ended")
	assert_lt(u.position.distance_to(dest), 2.0 * u.soldier_body_radius(), "at the last mark")
	assert_eq(most, 0, "and no man went in among the friends")


## A leader who holds a line at a point among friends, or past them with no way open, sends his unit
## there once, and again only when the friends march off or the unit has been moved: not when distant
## friends, off its way, march off, nor once it has had an order to change its stance or formation.
func test_a_leader_gives_an_order_onto_friends_once() -> void:
	var leader: GDScript = load("res://scripts/UnitLeader.gd")
	for short: float in [0.0, 40.0, -300.0]:
		var units: Array[Unit] = await _blocks([Vector2(700, 450), Vector2(700, 700), Vector2(150, 150)])
		var u: Unit = units[0]
		if short < 0.0:   # past them, with no way open
			_wall_off(units[1])
		var point: Vector2 = units[1].position - Vector2(0, short)
		var directive := {"type": Subcommander.DIRECTIVE_HOLD_LINE, "x": point.x, "y": point.y}
		var given: int = 0
		for _second in range(30):
			if not leader._move_directive_cmd(u, directive).is_empty():
				given += 1
				_battle.enqueue_order([u.uid], point, -1)
			for _t in range(60):
				await get_tree().physics_frame
		assert_null(u.current_order, "precondition: its march is over")
		assert_gt(u.position.distance_to(point), u._formation_local_half_extents().y, "short of the point")
		assert_eq(given, 1, "the order is given once")
		var saved: Dictionary = u.to_snapshot_dict()
		u.march_seen = PackedInt32Array()
		u.march_ended_at = Vector2.INF
		u.apply_snapshot_dict(saved)
		assert_true(leader._move_directive_cmd(u, directive).is_empty(), "nor again from a snapshot")
		for order: int in [_battle.ORDER_STANCE_ONLY, _battle.ORDER_FORMATION_ONLY]:
			_battle._apply_order_cmd({"units": [u.uid], "target": order, "mode": -1,
					"formation": u.formation_mode})
			for _t in range(10):
				await get_tree().physics_frame
			assert_true(leader._move_directive_cmd(u, directive).is_empty(), "nor after order %d" % order)
		var stood: Vector2 = u.position
		u.position += Vector2(60, 0)
		assert_false(leader._move_directive_cmd(u, directive).is_empty(), "again once it has been moved")
		u.position = stood
		assert_true(FriendsGround.standing(u).has(units[2]), "precondition: the distant friends stand")
		_step_off(units[2])
		assert_true(leader._move_directive_cmd(u, directive).is_empty(), "nor once distant friends march off")
		_step_off(units[1])
		assert_false(leader._move_directive_cmd(u, directive).is_empty(), "and once the friends march off")
		await after_each()


## A block that holds its front while it goes sideways needs only its depth between it and the line it
## goes along, as on a form-up; one that turns to its way needs its front.
func test_a_block_that_holds_its_front_goes_along_the_rear_of_a_line() -> void:
	const TICKS := 1800
	var units: Array[Unit] = await _blocks([Vector2(500, 600), Vector2(780, 705)])
	var u: Unit = units[0]
	var dest := Vector2(1040, 600)
	assert_true(_goes_round(u, dest), "turned to its way it would not clear them")
	_battle.enqueue_form_up([u.uid], dest, PI * 0.5, UnitFormation.frontage(u))
	var took: int = TICKS
	var strayed: float = 0.0
	for t in range(TICKS):
		await get_tree().physics_frame
		strayed = maxf(strayed, absf(u.position.y - dest.y))
		if t > 2 and u.current_order == null and not u.has_move_target:
			took = t
			break
	gut.p("along the rear: took %d, at %s, strayed %.1f" % [took, u.position, strayed])
	assert_lt(took, TICKS, "its order ended")
	assert_lt(u.position.distance_to(dest), 2.0 * u.soldier_body_radius(), "at its mark")
	assert_lt(strayed, u.file_pitch_wu(), "straight along the line's rear")


const CLEAR := 10.0
const TURN := 14.0
const BOX := Rect2(0, 0, 100, 40)


## The way past `boxes` from above BOX to below it, on a field reaching from `west` to x = 1000.
func _route(boxes: Array, from_x: float, west: float = -1000.0) -> PackedVector2Array:
	var ways := RouteRoundBoxes.new(CLEAR, TURN, Rect2(west, -1000, 1000.0 - west, 2000))
	for box: Rect2 in boxes:
		ways.add(box, 0.0)
	return ways.find(Vector2(from_x, -60), Vector2(from_x, 100))


func test_the_way_round_a_box_is_by_its_nearer_side_unless_that_is_shut() -> void:
	var left: PackedVector2Array = _route([BOX], 30.0)
	assert_lt(left[0].x, BOX.position.x, "by the left, the nearer")
	for i in range(left.size() - 1):
		assert_false(KeepOffBox.blocks(left[i], left[i + 1], BOX, CLEAR), "leg %d is clear" % i)
	assert_eq(left[-1], Vector2(30, 100), "and on to the goal")
	assert_gt(_route([BOX], 30.0, -20.0)[0].x, BOX.end.x, "by the right, no room on the field to the left")
	assert_true(_route([BOX, Rect2(-1000, 0, 995, 40), Rect2(105, 0, 895, 40)], 30.0).is_empty(),
			"both sides shut: no way")


func test_the_way_past_two_boxes_goes_between_them_only_with_room() -> void:
	var shut: PackedVector2Array = _route([BOX, Rect2(-100.0 - CLEAR - TURN + 2.0, 0, 100, 40)], 30.0)
	assert_gt(shut[0].x, BOX.end.x, "2 too near for a block that turns between them: round both")
	var open: PackedVector2Array = _route([BOX, Rect2(-100.0 - CLEAR - TURN, 0, 100, 40)], 30.0)
	assert_almost_eq(open[0].x, -TURN, 0.01, "just room: between them")


func test_a_box_at_an_angle_is_gone_round_in_its_own_frame() -> void:
	var ways := RouteRoundBoxes.new(CLEAR, TURN, Rect2(-1000, -1000, 2000, 2000))
	ways.add(BOX, 0.5)
	var points: PackedVector2Array = ways.find(Vector2(30, -60).rotated(0.5), Vector2(30, 100).rotated(0.5))
	var plain: PackedVector2Array = _route([BOX], 30.0)
	assert_eq(points.size(), plain.size())
	for i in range(mini(points.size(), plain.size())):
		assert_lt(points[i].distance_to(plain[i].rotated(0.5)), 0.01, "turn %d" % i)


func test_a_leg_past_a_corner_is_judged_by_its_distance_from_the_corner() -> void:
	var from := Vector2(-40, 25)
	var past := Vector2(25, -40)   # 10.6 from the corner at the origin
	assert_false(KeepOffBox.blocks(from, past, BOX, CLEAR), "clear of the corner by its room")
	var nearer := Vector2(5, 5)   # 7.1 from it
	assert_true(KeepOffBox.blocks(from + nearer * 0.5, past + nearer * 0.5, BOX, CLEAR), "too near it")


func test_a_block_off_a_corner_of_the_box_still_finds_its_way() -> void:
	for at: Vector2 in [Vector2(-4, -9), Vector2(-9, -4), Vector2(-12, -12), Vector2(-9, 20)]:
		var ways := RouteRoundBoxes.new(CLEAR, TURN, Rect2(-1000, -1000, 2000, 2000))
		ways.add(BOX, 0.0)
		assert_false(ways.find(at, Vector2(60, 100)).is_empty(), "a way from %s" % at)
