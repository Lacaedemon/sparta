extends GutTest
## BorneAlong: a man on foot whom a foe's horse bears along before it steps out of its way, to the
## side of its path he is nearer to; one it has not moved, or who stands clear of it, does not.

const UP := Vector2(0.0, 80.0)   # a horse at a canter, going down the field
const WALK: float = 20.0
const JOG: float = 50.0

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()


# --- one man and one horse --------------------------------------------------------------

func test_he_steps_across_its_path_to_the_side_he_is_nearer_to() -> void:
	for side: float in [-1.0, 1.0]:
		var step: Vector2 = BorneAlong.aside(Vector2(3.0 * side, 14.0), UP, Vector2.ZERO, UP, WALK, JOG)
		assert_almost_eq(step.x, JOG * side, 0.001, "at his pace, to his own side")
		assert_almost_eq(step.y, 0.0, 0.001, "straight across the horse's path")


func test_a_man_dead_ahead_picks_a_side() -> void:
	var step: Vector2 = BorneAlong.aside(Vector2(0.0, 14.0), UP, Vector2.ZERO, UP, WALK, JOG)
	assert_almost_eq(absf(step.x), JOG, 0.001)


func test_a_man_it_does_not_bear_along_stays_as_he_was() -> void:
	var before := Vector2(3.0, 14.0)
	assert_eq(BorneAlong.aside(before, Vector2.ZERO, Vector2.ZERO, UP, WALK, JOG), Vector2.ZERO,
			"he stands to it")
	assert_eq(BorneAlong.aside(before, UP, Vector2.ZERO, Vector2(0.0, 10.0), WALK, JOG), Vector2.ZERO,
			"it is walking")
	assert_eq(BorneAlong.aside(-before, UP, Vector2.ZERO, UP, WALK, JOG), Vector2.ZERO,
			"he is behind it")
	assert_eq(BorneAlong.aside(before, -UP, Vector2.ZERO, UP, WALK, JOG), Vector2.ZERO,
			"he goes against it")


# --- whole units ------------------------------------------------------------------------

## A one-man unit at `at`, his body going at `vel`.
func _one(team: int, horse: bool, at: Vector2, vel: Vector2) -> Unit:
	var u := Unit.new()
	u.team = team
	u.is_cavalry = horse
	u.soldiers = 1
	u.max_soldiers = 1
	u.position = at
	add_child_autofree(u)
	u._sim_soldier_pos = PackedVector2Array([at])
	u._sim_body_vel = PackedVector2Array([vel])
	u._sim_steer = PackedVector2Array([Vector2.ZERO])
	return u


func test_the_pass_turns_only_a_foe_s_foot_aside() -> void:
	var rider: Unit = _one(0, true, Vector2.ZERO, UP)
	var man: Unit = _one(1, false, Vector2(3.0, 14.0), UP)
	var friend: Unit = _one(0, false, Vector2(3.0, 14.0), UP)
	var other_horse: Unit = _one(1, true, Vector2(3.0, 14.0), UP)
	var runner: Unit = _one(1, false, Vector2(3.0, 14.0), UP)
	runner.state = Unit.State.ROUTING
	BorneAlong.mark([rider, man, friend, other_horse, runner])
	assert_almost_eq(man._sim_steer[0].x, man.jog_speed, 0.001, "the foe on foot steps aside")
	assert_almost_eq(man._sim_steer[0].y, 0.0, 0.001)
	assert_eq(friend._sim_steer[0], Vector2.ZERO, "friends have their own ways of giving way")
	assert_eq(other_horse._sim_steer[0], Vector2.ZERO, "horse meets horse")
	assert_eq(runner._sim_steer[0], Vector2.ZERO, "a routed man picks his own way")


func test_the_pass_reads_a_man_just_touching_and_no_farther() -> void:
	var rider: Unit = _one(0, true, Vector2.ZERO, UP)
	var man: Unit = _one(1, false, Vector2.ZERO, UP)
	var touch: float = rider.soldier_body_radius() + man.soldier_body_radius()
	man._sim_soldier_pos[0] = Vector2(0.0, touch * 1.02)
	BorneAlong.mark([rider, man])
	assert_ne(man._sim_steer[0], Vector2.ZERO, "just parted from it, he is still before it")
	man._sim_steer[0] = Vector2.ZERO
	man._sim_soldier_pos[0] = Vector2(0.0, touch * 1.2)
	BorneAlong.mark([rider, man])
	assert_eq(man._sim_steer[0], Vector2.ZERO, "clear of it, he goes on as he was")


# --- in battle --------------------------------------------------------------------------

## The longest way, in world units, any of the men of `foot` is shoved before a horse over `ticks`.
func _longest_shove(foot: Unit, horse: Unit, ticks: int) -> float:
	var run := {}   # man -> how far he has been shoved without a break
	var longest: float = 0.0
	var touch: float = (foot.soldier_body_radius() + horse.soldier_body_radius()) * 1.15
	for _t in range(ticks):
		var was: PackedVector2Array = foot._sim_soldier_pos.duplicate()
		await get_tree().physics_frame
		if foot._sim_soldier_pos.size() != was.size():
			run.clear()   # a man fell, and the others' numbers moved
			continue
		for i in range(was.size()):
			var went: Vector2 = foot._sim_soldier_pos[i] - was[i]
			var shoved: bool = false
			if went.length() > foot.walk_speed / 60.0:
				for j in range(horse._sim_soldier_pos.size()):
					var way: Vector2 = horse._sim_body_vel[j]
					var off: Vector2 = foot._sim_soldier_pos[i] - horse._sim_soldier_pos[j]
					if off.length() < touch and off.dot(way) > 0.0 and went.dot(way) > 0.0 \
							and way.length() > foot.walk_speed:
						shoved = true
						break
			if shoved:
				run[i] = run.get(i, 0.0) + went.length()
				longest = maxf(longest, run[i])
			else:
				run.erase(i)
	return longest


func test_no_horse_carries_a_man_far_through_the_ranks() -> void:
	# From this start a horse used to carry one archer 113 wu (5.6 m) before it.
	Replay.forced_seed = 702
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.all_teams_control = true
	_battle.scenario = [
		{"team": 0, "type": "Cavalry", "x": 800, "y": 300, "count": 40, "frontage": 10, "facing": [0, 1]},
		{"team": 1, "type": "Archers", "x": 800, "y": 700, "count": 80, "frontage": 20, "facing": [0, -1]}]
	add_child(_battle)
	for _i in range(8):
		await get_tree().physics_frame
	var horse: Unit = null
	var foot: Unit = null
	for u in _battle._units.get_children():
		if u is Unit:
			if (u as Unit).is_cavalry:
				horse = u
			else:
				foot = u
	_battle.enqueue_order([horse.uid], foot.position, foot.uid)
	var longest: float = await _longest_shove(foot, horse, 1200)
	gut.p("longest shove %.0f wu" % longest)
	assert_lt(foot.soldiers, 80, "the horse got in among them")
	assert_lt(longest, 80.0, "no man is carried 4 m before a horse")
