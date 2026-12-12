extends GutTest
## A man who steps sideways onto his new file line in the explicatio stops on it, and does not run
## on past it into the next file's lane (SoldierFollowSteer.step_onto_line). He sheds his speed
## across his front within his own acceleration, judged by his own distance to his line and his
## own speed, before he spends what is left on coming up along it.
##
## The live tests stage 140 Spearmen, 9 files of 16, facing (0, 1) in drill mode on seed 1985, and
## widen them through the order the B key issues (Battle.enqueue_file_double). Each reads, every
## tick of the drill, how far each file head (the man at the head of a new file, who steps out of
## his old file into the interval) stands past his place's line across his front, on the far side
## from where he started.

const SPAWN := Vector2(500, 300)
const SPEARMEN := 140
const DRILL_TICKS := 800
const HALF_FILE := UnitFormation.ExplicatioDrill.HALF_FILE
const ALTERNATE_RANK := UnitFormation.ExplicatioDrill.ALTERNATE_RANK
const ANCHORS := [UnitFormation.Anchor.CENTRE, UnitFormation.Anchor.RIGHT,
		UnitFormation.Anchor.LEFT]

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


func _stage() -> Unit:
	Replay.forced_seed = 1985
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.scenario = [{"team": 0, "type": "Spearmen", "x": SPAWN.x, "y": SPAWN.y,
			"count": SPEARMEN, "facing": [0, 1]}]
	add_child(_battle)
	for _i in range(40):
		await get_tree().physics_frame
	for child in _battle._units.get_children():
		if child is Unit:
			return child
	return null


func _free_battle() -> void:
	_battle.free()
	_battle = null
	await get_tree().physics_frame


## Widen `u` with `drill` held at `anchor` and walk the drill: {"past": the farthest any file head
## stood past his place's line, "who": that man, "heads": how many file heads stepped out,
## "ended": the tick the drill ended, -1 if it did not}. A file head is the man of rank 0 in a file
## that does not stay (an interval file); one who starts within half a file pitch of his line
## does not step across it and is not read.
func _walk(u: Unit, drill: int, anchor: int) -> Dictionary:
	_battle.enqueue_file_double([u.uid], 1, anchor, drill)
	var forward: Vector2 = u.facing
	var right := Vector2(-forward.y, forward.x)
	u._refresh_explicatio_follow(u.soldiers)
	var places: PackedVector2Array = u._explicatio_places.duplicate()
	var side: Dictionary = {}
	for i in range(u.soldiers):
		if u._sim_soldier_rank[i] != 0 \
				or UnitFormation.explicatio_file_stays(u._sim_soldier_file[i], u._explicatio_lane_split):
			continue
		var off: float = (places[i] - u._sim_soldier_pos[i]).dot(right)
		if absf(off) >= 0.5 * u.file_pitch_wu():
			side[i] = signf(off)
	var out := {"past": 0.0, "who": -1, "heads": side.size(), "ended": -1}
	for t in range(DRILL_TICKS):
		await get_tree().physics_frame
		if not u.explicatio_drill_active():
			out["ended"] = t
			break
		u._refresh_explicatio_follow(u.soldiers)
		places = u._explicatio_places
		for i in side.keys():
			var past: float = (u._sim_soldier_pos[i] - places[i]).dot(right) * float(side[i])
			if past > out["past"]:
				out["past"] = past
				out["who"] = i
	return out


# --- Pure --------------------------------------------------------------------------------


## A man stepping sideways who is asked to come up along his front as well spends his
## acceleration on the step across first: all of it, while the step across still needs it.
func test_the_step_across_takes_the_acceleration_first() -> void:
	var right := Vector2(-1, 0)   # facing (0, 1)
	var vel := Vector2(-12, 0)    # 12 wu/s across his front, to his right
	var desired := Vector2(-2, 40)
	var accel := 30.0
	var delta := 1.0 / 60.0
	var v: Vector2 = SoldierFollowSteer.step_onto_line(vel, desired, right, accel, delta)
	assert_almost_eq(v.dot(right), 12.0 - accel * delta, 1e-4, "the whole step goes to slowing across")
	assert_almost_eq(v.dot(Vector2(0, 1)), 0.0, 1e-4, "none is left to come up along")


## Once the step across is within reach, the rest of the acceleration goes along his front, and
## the change never exceeds what his acceleration allows.
func test_what_is_left_goes_along_his_front() -> void:
	var right := Vector2(-1, 0)
	var vel := Vector2(-0.3, 0)
	var desired := Vector2(0, 40)
	var accel := 30.0
	var delta := 1.0 / 60.0
	var v: Vector2 = SoldierFollowSteer.step_onto_line(vel, desired, right, accel, delta)
	assert_almost_eq(v.x, 0.0, 1e-4, "he stops across")
	var budget: float = accel * delta
	assert_almost_eq(v.y, sqrt(budget * budget - 0.09), 1e-4, "and comes up with the rest")
	assert_almost_eq((v - vel).length(), budget, 1e-4, "his whole acceleration, no more")


## A man stepping onto his line at the speed he can shed in the distance left, asked at every tick
## for that speed across and his full pace along his front, stops on his line.
func test_he_stops_on_his_line_while_asked_to_come_up() -> void:
	var front := Vector2(0, 1)
	var right := SoldierFollow.right_of(front)
	var accel := 30.0
	var delta := 1.0 / 60.0
	var across_left := 2.2    # wu to his line
	var v: Vector2 = right * sqrt(2.0 * accel * across_left)
	var gone: float = 0.0
	var farthest: float = -INF
	for _t in range(120):
		var left: float = across_left - gone
		var want_across: float = signf(left) * sqrt(2.0 * accel * absf(left))
		var desired: Vector2 = right * signf(left) * minf(absf(want_across), absf(left) / delta) \
				+ front * 40.0
		v = SoldierFollowSteer.step_onto_line(v, desired, right, accel, delta)
		gone += v.dot(right) * delta
		farthest = maxf(farthest, gone - across_left)
	assert_lt(farthest, 0.1, "he ran %.2f wu past his line" % farthest)


## A man still shedding speed across his front who must also stop coming up along it (a man of
## another file has come into his lane) slows both at once, not along only after across.
func test_a_stop_along_his_front_does_not_wait_on_the_step_across() -> void:
	var right := Vector2(-1, 0)   # facing (0, 1)
	var vel := Vector2(-8, 12)    # 8 wu/s across, 12 wu/s coming up
	var desired := Vector2(-7.5, 0)
	var accel := 30.0
	var delta := 1.0 / 60.0
	var v: Vector2 = SoldierFollowSteer.step_onto_line(vel, desired, right, accel, delta)
	assert_eq(v, vel.move_toward(desired, accel * delta), "the change goes straight for what he wants")
	assert_lt(v.y, 12.0 - 0.4, "he slows along his front with most of his acceleration")


## A zero `right` has no line to step onto: the plain bounded step toward what he wants.
func test_no_line_is_the_plain_step() -> void:
	var v: Vector2 = SoldierFollowSteer.step_onto_line(Vector2(3, 4), Vector2(0, 0), Vector2.ZERO,
			60.0, 1.0 / 60.0)
	assert_eq(v, Vector2(3, 4).move_toward(Vector2.ZERO, 1.0), "move_toward by the budget")


# --- Live ---------------------------------------------------------------------------------


## The half-file drill: no file head stands more than half a file pitch past his line, where the
## next file's lane begins, centred or held on either flank. On main the head of file 15 ran 5.23 wu
## past his line centred (tick 218), and heads ran 6.79 and 6.80 wu past held on the right and
## the left, across into the next file's lane. This build measures 1.78, 3.54 and 3.55 wu: each
## head now stops on his line, and the rest is the press of a rear man of the next file crossing
## his lane, which pushes him off it after he has stopped. Giving his stop across what his own
## distance needs (v^2 / 2d) while he also slows along his front left these figures unchanged
## (measured 2026-12-12), so his own steering is not what carries him past.
func test_no_file_head_runs_into_the_next_lane() -> void:
	for anchor in ANCHORS:
		var u: Unit = await _stage()
		var walk: Dictionary = await _walk(u, HALF_FILE, anchor)
		assert_gt(walk["heads"], 0, "anchor %d: precondition: file heads step out" % anchor)
		assert_gte(walk["ended"], 0, "anchor %d: the drill ended" % anchor)
		gut.p("half-file, anchor %d: file head %d ran %.2f wu past his line"
				% [anchor, walk["who"], walk["past"]])
		assert_lt(walk["past"], 0.5 * u.file_pitch_wu(),
			"anchor %d: file head %d ran %.2f wu past his line" % [anchor, walk["who"], walk["past"]])
		await _free_battle()


## The alternate-rank drill, where no rear man crosses a file head's lane while he steps: no head
## stands past his line by more than the reform settle distance (Unit.REFORM_SETTLE_EPS), the
## distance a man counts as on his place. On main heads ran 1.34 wu past centred and 1.28 wu held
## on either flank; this build measures none past centred and 0.02 and 0.01 wu held (2026-12-12).
func test_a_file_head_stops_on_his_line() -> void:
	for anchor in ANCHORS:
		var u: Unit = await _stage()
		var walk: Dictionary = await _walk(u, ALTERNATE_RANK, anchor)
		assert_gt(walk["heads"], 0, "anchor %d: precondition: file heads step out" % anchor)
		assert_gte(walk["ended"], 0, "anchor %d: the drill ended" % anchor)
		gut.p("alternate-rank, anchor %d: file head %d ran %.2f wu past his line"
				% [anchor, walk["who"], walk["past"]])
		assert_lt(walk["past"], Unit.REFORM_SETTLE_EPS,
			"anchor %d: file head %d ran %.2f wu past his line" % [anchor, walk["who"], walk["past"]])
		await _free_battle()
