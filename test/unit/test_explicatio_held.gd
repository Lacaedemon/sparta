extends GutTest
## Files first (ExplicatioOpening.Reading.FILES_FIRST), the men held short of their places next to
## rock or another regiment: a man stopped where he stands settles by what his own body shows, the
## word he passes back is heard for good, and a man whose lane a standing man fills is held there.
## So every file goes, however the rock or the friend holds the men ahead of it.

const SPEARMEN := 140
const DRILL_TICKS := 2400
const R := 4.5   # a Spearman's body radius, wu
const STILL := 0.5 / 60.0   # SoldierBodies.REST_SPEED carried in a tick at 60 ticks a second
const NO_ROCK: Array[Rect2] = []

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


# --- Stopped: his own body's contact and progress ----------------------------------


## Man 0 at the origin making for (0, 20), not at rest, his body where `before` says on the last
## tick, and man 1 at `other`; what ExplicatioSettled.stopped reads of man 0.
func _stopped(before: Vector2, other: Vector2, rock: Array[Rect2] = NO_ROCK,
		touched := Vector2.ZERO) -> int:
	var bodies := PackedVector2Array([Vector2.ZERO, other])
	var places := PackedVector2Array([Vector2(0, 20), other])
	var seen_at := PackedVector2Array([before, other])
	var out: PackedByteArray = ExplicatioSettled.stopped(bodies, places, seen_at,
			PackedByteArray([0, 1]), PackedVector2Array([touched, Vector2.ZERO]), rock, R, STILL)
	return out[0]


## A man shoved about where he stands by a body pressed into his never reads at rest, but he gets
## no nearer his place, so he has stopped; the same jostle with nothing pressing him, or a step
## nearer his place with it, is no stop.
func test_a_man_pressed_and_shoved_in_place_has_stopped() -> void:
	var ahead := Vector2(0, 8)   # pressed into him, nearer than two radii
	var jostled := Vector2(0.3, 0)   # shoved 0.3 wu across his way since the last tick
	assert_gt(jostled.length(), STILL, "precondition: the jostle is no rest")
	assert_eq(_stopped(jostled, ahead), 1, "pressed and no nearer his place: stopped")
	assert_eq(_stopped(jostled, Vector2(0, 30)), 0, "nothing pressing him: the jostle is his own")
	assert_eq(_stopped(Vector2(0, -0.1), ahead), 0, "a tenth of a wu nearer his place: not stopped")
	assert_eq(_stopped(jostled, Vector2(0, 9.0)), 0, "a body that only touches presses nothing")
	var face: Array[Rect2] = [Rect2(-10, -2, 20, 4)]
	assert_eq(_stopped(jostled, Vector2(0, 30), face), 1, "against a rock face")
	assert_eq(_stopped(jostled, Vector2(0, 30), NO_ROCK, Vector2(0, 9)),
			1, "a body of another regiment touching him in his way")


## With no reading of the last tick that lines up with the men, stopped is at rest and no more.
func test_stopped_fails_closed_to_at_rest() -> void:
	var bodies := PackedVector2Array([Vector2.ZERO, Vector2(0, 8)])
	var rest := PackedByteArray([0, 1])
	var out: PackedByteArray = ExplicatioSettled.stopped(bodies, bodies, PackedVector2Array(),
			rest, PackedVector2Array(), NO_ROCK, R, STILL)
	assert_eq(out, rest, "no last tick: only the man at rest")


## Over the whole range of a pressed man's progress toward his place since the last tick, from 2
## wu away from it to 2 wu toward it, stopped falls from 1 to 0 once and only once, at a body at
## rest's tick of travel; and over the whole range of the nearest body's distance, from 0.1 wu to
## 12 wu, it falls once, at two radii. Gentle case: a creep of a thousandth of a wu toward his
## place, pressed, is stopped; the same creep free of every body is not.
func test_stopped_switches_once_over_progress_and_over_contact() -> void:
	var ahead := Vector2(0, 8)
	var last: int = 1
	var falls: int = 0
	var fell_at: float = NAN
	for step in range(-2000, 2001):
		var p: float = float(step) / 1000.0
		var now: int = _stopped(Vector2(0, -p), ahead)
		if now != last:
			falls += 1
			fell_at = p
			assert_eq(now, 0, "progress %.3f: it only ever falls" % p)
		last = now
	assert_eq(falls, 1, "one switch over progress")
	assert_almost_eq(fell_at, 0.009, 0.0011, "it falls just past %.4f wu a tick" % STILL)
	last = 1
	falls = 0
	for step in range(1, 121):
		var d: float = float(step) / 10.0
		var now: int = _stopped(Vector2(0.3, 0), Vector2(0, d))
		if now != last:
			falls += 1
			assert_gte(d, 2.0 * R, "it falls at two radii, not at %.1f" % d)
		last = now
	assert_eq(falls, 1, "one switch over the nearest body's distance")
	assert_eq(_stopped(Vector2(0, -0.001), ahead), 1, "a pressed creep of 0.001 wu: stopped")
	assert_eq(_stopped(Vector2(0.3, -0.001), Vector2(0, 30)), 0, "the same creep, free: not")


# --- The word, heard for good ------------------------------------------------------


## Two old files of four men, as test_explicatio_opening.gd's _two_old_files.
func _two_old_files() -> Dictionary:
	var files := PackedInt32Array([0, 1, 0, 1, 2, 3, 2, 3])
	var ranks := PackedInt32Array([0, 0, 1, 1, 0, 0, 1, 1])
	var roles := PackedByteArray([0, 2, 0, 0, 0, 2, 0, 0])
	var bodies := PackedVector2Array()
	var facings := PackedVector2Array()
	for i in range(8):
		bodies.append(Vector2(9.0 * float(i >> 2), -9.0 * float(i & 3)))
		facings.append(Vector2(0, 1))
	var plan: Dictionary = UnitFormation.explicatio_follow_plan(files, ranks, roles, 0, 0, 9.0,
			9.0)
	return {"files": files, "ranks": ranks, "bodies": bodies, "facings": facings, "plan": plan}


## Every man at rest where he stood, nobody placed or held, the men of `word` having passed it.
func _seen(word: Array) -> Dictionary:
	var ones := PackedByteArray()
	ones.resize(8)
	ones.fill(1)
	var zeros := PackedByteArray()
	zeros.resize(8)
	var told := zeros.duplicate()
	for i in word:
		told[i] = 1
	return {"at_rest": ones, "moved": zeros, "blocked": zeros, "placed": zeros, "word": told}


## A man who has had the word from the man ahead of him goes for good: on the next tick the word
## has dropped (the man ahead jostled off rest, say) and he stands where he stood, still in his
## file's line, and he does not wait again.
func test_a_man_told_to_go_never_waits_again() -> void:
	var f: Dictionary = _two_old_files()
	var following := PackedByteArray([1, 1, 1, 1, 1, 1, 1, 1])
	var hold := func(seen: Dictionary, released: PackedByteArray) -> Dictionary:
		return ExplicatioOpening.hold_unopened((f["plan"] as Dictionary).duplicate(true),
				f["files"], f["ranks"], f["bodies"], f["facings"], 0, false, following, seen,
				released, 9.0, 9.0)
	var told: Dictionary = hold.call(_seen([0]), PackedByteArray())
	assert_eq((told["waiting"] as PackedByteArray)[1], 0, "precondition: told, he goes")
	var dropped: Dictionary = hold.call(_seen([]), told["released"])
	assert_eq((dropped["waiting"] as PackedByteArray)[1], 0,
			"the word dropped, still in his file's line: he goes on")
	var fresh: Dictionary = hold.call(_seen([]), PackedByteArray())
	assert_eq((fresh["waiting"] as PackedByteArray)[1], 1,
			"precondition: never told, the same man waits")


# --- A lane a standing man fills --------------------------------------------------


## A man at the origin facing +y comes up his lane to (0, 20); man 1 stands at `other`, of file
## `file` (his is file 1), standing or not.
func _lane(other: Vector2, file: int, stands: int) -> bool:
	return ExplicatioSettled.lane_stood(Vector2.ZERO, Vector2(0, 1), Vector2(0, 20),
			PackedVector2Array([Vector2.ZERO, other]), PackedInt32Array([0, 1]),
			PackedInt32Array([1, file]), 1, PackedByteArray([0, stands]), 4.0, 9.0, R)


## A man of another file standing in the lane a man comes up holds him there; one of his own file
## (the column he leads), one not standing, or one off the lane or past its reach, does not.
func test_a_man_standing_in_his_lane_holds_him() -> void:
	assert_true(_lane(Vector2(1, 6), 2, 1), "another file's man standing in the lane")
	assert_false(_lane(Vector2(1, 6), 2, 0), "the same man not standing: he will clear it")
	assert_false(_lane(Vector2(1, 6), 1, 1), "a man of his own file")
	assert_false(_lane(Vector2(6, 6), 2, 1), "off the lane, 6 wu across it")
	assert_false(_lane(Vector2(0, 12), 2, 1), "past the lane's reach")


# --- The drill walked next to rock and a friend -----------------------------------


## 140 Spearmen facing south at `at`, with a second block `friend_dx` east of them if it is not 0,
## widened files first by `drill` opening on `side`, walked until nobody waits in his file: the
## tick that happens, -1 if it does not within the walk; and the most men waiting on any tick.
func _walk(at: Vector2, drill: int, side: int, friend_dx: float = 0.0) -> Dictionary:
	Replay.forced_seed = 1948
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	var blocks: Array = [{"team": 0, "type": "Spearmen", "x": at.x, "y": at.y,
			"count": SPEARMEN, "facing": [0, 1]}]
	if friend_dx != 0.0:
		blocks.append({"team": 0, "type": "Spearmen", "x": at.x + friend_dx, "y": at.y,
				"count": SPEARMEN, "facing": [0, 1]})
	_battle.scenario = blocks
	add_child(_battle)
	for _i in range(40):
		await get_tree().physics_frame
	var u: Unit = null
	for child in _battle._units.get_children():
		if child is Unit and (child as Unit).position.distance_to(at) < 50.0:
			u = child
	_battle.enqueue_file_double([u.uid], 1, UnitFormation.Anchor.CENTRE, drill, side,
			UnitFormation.ExplicatioGround.LENGTHEN, DuplicatioMarch.Reading.WALK,
			ExplicatioOpening.Reading.FILES_FIRST)
	var out := {"cleared": -1, "waited": 0, "unit": u}
	for t in range(DRILL_TICKS):
		await get_tree().physics_frame
		var now: int = u._explicatio_waiting.count(1) if u.explicatio_drill_active() else 0
		out["waited"] = maxi(out["waited"], now)
		if now == 0 and out["waited"] > 0:
			out["cleared"] = t
			break
	return out


## Alternate rank, intervals opening outward, the block's east flank 1.5 wu off the rock face (x
## 1108): the rock and the men it holds shove the east files' men about where they stand, short of
## their places or on them, never at rest; stopped, each lets the men behind him go.
func test_alternate_rank_outward_by_rock_lets_every_file_go() -> void:
	var walk: Dictionary = await _walk(Vector2(1108, 470),
			UnitFormation.ExplicatioDrill.ALTERNATE_RANK, UnitFormation.ExplicatioSide.OUTWARD)
	assert_gt(walk["waited"], 0, "precondition: men waited in their files")
	assert_gte(walk["cleared"], 0, "every man who waited in his file went on within the walk")


## The same with the intervals opening inward.
func test_alternate_rank_inward_by_rock_lets_every_file_go() -> void:
	var walk: Dictionary = await _walk(Vector2(1108, 470),
			UnitFormation.ExplicatioDrill.ALTERNATE_RANK, UnitFormation.ExplicatioSide.INWARD)
	assert_gt(walk["waited"], 0, "precondition: men waited in their files")
	assert_gte(walk["cleared"], 0, "every man who waited in his file went on within the walk")


## Half file, intervals opening outward, at x 1108 by the rock: an interval file's leader comes up
## a lane men of other files stand in, so he is held there and lets his file go.
func test_half_file_outward_by_rock_lets_every_file_go() -> void:
	var walk: Dictionary = await _walk(Vector2(1108, 470), UnitFormation.ExplicatioDrill.HALF_FILE,
			UnitFormation.ExplicatioSide.OUTWARD)
	assert_gt(walk["waited"], 0, "precondition: men waited in their files")
	assert_gte(walk["cleared"], 0, "every man who waited in his file went on within the walk")


## Alternate rank, a friendly block standing 1.5 wu off the east flank: its bodies hold the east
## files' men as the rock does, and they let their files go.
func test_alternate_rank_beside_a_friend_lets_every_file_go() -> void:
	var walk: Dictionary = await _walk(Vector2(500, 300),
			UnitFormation.ExplicatioDrill.ALTERNATE_RANK, UnitFormation.ExplicatioSide.OUTWARD,
			82.5)
	var u: Unit = walk["unit"]
	var friend: Unit = null
	for child in _battle._units.get_children():
		if child is Unit and child != u:
			friend = child
	assert_not_null(friend, "precondition: the friend stands")
	assert_gt(walk["waited"], 0, "precondition: men waited in their files")
	assert_gte(walk["cleared"], 0, "every man who waited in his file went on within the walk")
