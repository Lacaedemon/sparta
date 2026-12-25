extends GutTest
## Files first (ExplicatioOpening.Reading.FILES_FIRST), the men held short of their places next to
## rock or another regiment: a man stopped where he stands settles by what his own body shows, the
## word he passes back is heard for good, and a man whose lane a standing man fills is held there.
## So every file goes, however the rock or the friend holds the men ahead of it.

const SPEARMEN := 140
## The drill is done in open order (CloseOrderDrill), so every block stands in it from spawn
## (Unit.FORMATION_LOOSE). Its pitch is 36 wu, 4 x the 9 wu close pitch the old limit of 2400 was
## set at, and every walk in the drill is a whole number of pitches: 4 x 2400 = 9600.
const DRILL_TICKS := 9600
## The block beside the field's hill (Battle.TERRAIN, x 1150, y 380 to 580), as it stood at the
## close pitch: SPEARMEN in ROCK_FILES files, 16 ranks, its east flank 1.5 wu off the rock and its
## front rank on the hill. It stands open (36 wu pitch), so its 16 ranks run 15 x 36 = 540 wu deep,
## past the hill's end, where at the 9 wu pitch they lay all along it; the front ranks stand by the
## rock and the rear ranks come up past them. Its front rank stands where it stood: facing south at
## y 470 + 7.5 x 9 (the close-order centre plus 7.5 rank pitches), so the open centre is 7.5 x 36
## behind that; facing north at y 480 - 7.5 x 9, the open centre 7.5 x 36 south of it.
const ROCK_FILES := 9
## The east flank stood at x 1108 + 4 x 9 = 1144, 1.5 wu off the rock at 1150; in open order the
## block's east file stands 4 x 36 = 144 wu out from its centre, so the centre is at 1144 - 144.
const ROCK_X := 1108.0 + 4.0 * 9.0 - 4.0 * 36.0
const ROCK_SOUTH := Vector2(ROCK_X, 470.0 + 7.5 * 9.0 - 7.5 * 36.0)
const ROCK_SOUTH_LOW := Vector2(ROCK_X, 460.0 + 7.5 * 9.0 - 7.5 * 36.0)
const ROCK_NORTH := Vector2(ROCK_X, 480.0 - 7.5 * 9.0 + 7.5 * 36.0)
const R := 4.5   # a Spearman's body radius, wu
const STILL := 0.5 / 60.0   # SoldierBodies.REST_SPEED carried in a tick at 60 ticks a second
const NO_ROCK: Array[Rect2] = []
const CoverageLength = preload("res://test/helpers/coverage_length.gd")
const DrillFields = preload("res://test/helpers/drill_fields_copy.gd")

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
	var near: Array = [PackedInt32Array([0, 1]), PackedInt32Array([0, 1])]
	var pressed: PackedByteArray = ExplicatioSettled.pressed(bodies,
			PackedVector2Array([touched, Vector2.ZERO]), rock, R, near)
	var out: PackedByteArray = ExplicatioSettled.stopped(bodies, places, seen_at,
			PackedByteArray([0, 1]), pressed, STILL)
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
			rest, PackedByteArray([1, 1]), STILL)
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


# --- Standing, read off another man's body -------------------------------------------


## Man 1 seen from man 0 at the origin: his body at `now`, where it was on the last tick `before`,
## his reading `standing` (1 at rest, 2 pressed); whether he stands in man 0's way.
func _stands(now: Vector2, before: Vector2, standing: int) -> bool:
	return ExplicatioSettled.stands(1, Vector2.ZERO, PackedVector2Array([Vector2.ZERO, now]),
			PackedVector2Array([Vector2.ZERO, before]), PackedByteArray([0, standing]), STILL)


## A man at rest stands; a man pressed stands unless his body draws away from the man reading him
## by more than a body at rest goes in a tick; a man neither does not. His place is never read.
func test_a_pressed_man_stands_unless_he_draws_away() -> void:
	var at := Vector2(0, 8)
	assert_true(_stands(at, at + Vector2(0, 3), 1), "at rest, wherever he came from")
	assert_true(_stands(at, at + Vector2(0.3, 0), 2), "pressed, shoved across: no further off")
	assert_false(_stands(at, at - Vector2(0, 0.3), 2), "pressed, drawing 0.3 wu away: going")
	assert_false(_stands(at, at, 0), "neither at rest nor pressed")
	assert_false(ExplicatioSettled.stands(1, Vector2.ZERO, PackedVector2Array([Vector2.ZERO, at]),
			PackedVector2Array(), PackedByteArray([0, 2]), STILL), "pressed, no last tick: no")


## Over how far a pressed man has drawn away since the last tick, from 2 wu toward the reader to
## 2 wu away, stands falls from true to false once, at a body at rest's tick of travel. Gentle case:
## drawing away by a thousandth of a wu, he stands.
func test_stands_switches_once_over_drawing_away() -> void:
	var at := Vector2(0, 8)
	var last: bool = true
	var falls: int = 0
	var fell_at: float = NAN
	for step in range(-2000, 2001):
		var d: float = float(step) / 1000.0
		var now: bool = _stands(at, at - Vector2(0, d), 2)
		if now != last:
			falls += 1
			fell_at = d
			assert_false(now, "drawn %.3f: it only ever falls" % d)
		last = now
	assert_eq(falls, 1, "one switch over drawing away")
	assert_almost_eq(fell_at, 0.009, 0.0011, "it falls just past %.4f wu a tick" % STILL)
	assert_true(_stands(at, at - Vector2(0, 0.001), 2), "drawing away 0.001 wu: he stands")


# --- Held, and in his file -------------------------------------------------------


## Man 0 leads, man 1 dresses on him; man 1 held short (blocked), pressed but at rest or not
## (`rest`), his body `behind` along his facing (+y) behind man 0's. Whether man 1 passes the word.
func _held_in_file(behind: float, rest: int) -> int:
	var seen: Dictionary = {"at_rest": PackedByteArray([1, rest]),
			"stopped": PackedByteArray([1, 1]), "moved": PackedByteArray([1, 1]),
			"blocked": PackedByteArray([0, 1]), "placed": PackedByteArray([0, 0]),
			"bodies": PackedVector2Array([Vector2(0, 10), Vector2(0, 10.0 - behind)]),
			"facings": PackedVector2Array([Vector2(0, 1), Vector2(0, 1)])}
	return ExplicatioSettled.men(PackedInt32Array([-1, 0]), PackedByteArray([0, 0]), seen, 2)[1]


## A man held short and pressed, not at rest, settles only with his body behind the man he
## dresses on: over his place along the file, from 9 wu behind that man to 9 wu ahead of him, it
## falls once, as his body comes level. At rest he settles wherever he stands. Gentle case: a
## thousandth of a wu behind, he settles.
func test_a_man_held_and_pressed_settles_only_behind_the_man_ahead() -> void:
	var last: int = 1
	var falls: int = 0
	var fell_at: float = NAN
	for step in range(900, -901, -1):
		var behind: float = float(step) / 100.0
		var now: int = _held_in_file(behind, 0)
		if now != last:
			falls += 1
			fell_at = behind
			assert_eq(now, 0, "%.2f behind: it only ever falls" % behind)
		last = now
	assert_eq(falls, 1, "one switch along the file")
	assert_almost_eq(fell_at, 0.0, 0.011, "it falls as he comes level")
	assert_eq(_held_in_file(0.001, 0), 1, "a thousandth of a wu behind: he settles")
	assert_eq(_held_in_file(-3.0, 1), 1, "at rest, 3 wu ahead of that man: he settles")


## Two leaders of files that stay, facing +y: man 0 stands, man 1 dresses level with him (his
## dealt offset (18, 0), no depth), held short of his place (gone, blocked), pressed and jostled,
## not at rest, his body `ahead` wu ahead of man 0's along his facing, with `offset` as his deal.
func _held_beside(ahead: float, offset: Vector2) -> int:
	var seen: Dictionary = {"at_rest": PackedByteArray([1, 0]),
			"stopped": PackedByteArray([1, 1]), "moved": PackedByteArray([0, 1]),
			"blocked": PackedByteArray([0, 1]), "placed": PackedByteArray([1, 0]),
			"bodies": PackedVector2Array([Vector2.ZERO, Vector2(15, ahead)]),
			"facings": PackedVector2Array([Vector2(0, 1), Vector2(0, 1)]),
			"offsets": PackedVector2Array([Vector2.ZERO, offset])}
	return ExplicatioSettled.men(PackedInt32Array([SoldierFollow.STAND, 0]),
			PackedByteArray([1, 1]), seen, 2)[1]


## A file leader dresses level with the man beside him, not behind a man of his own file, so a
## leader held short and jostled settles level with that man or a little ahead of him; a man who
## dresses on the man ahead of him in his file, at a rank pitch, still settles only behind him.
func test_a_leader_held_level_with_the_man_beside_him_settles() -> void:
	assert_eq(_held_beside(0.0, Vector2(18, 0)), 1, "level with the man beside him: he settles")
	assert_eq(_held_beside(0.2, Vector2(18, 0)), 1, "nudged 0.2 wu ahead of him: he settles")
	assert_eq(_held_beside(0.2, Vector2(0, 9)), 0, "dressing in his file, ahead of that man: no")
	assert_eq(_held_beside(-0.2, Vector2(0, 9)), 1, "dressing in his file, behind that man: yes")


## The same through the drill's own hold (ExplicatioOpening.hold_unopened), which must hand men
## the deal's offsets: in two old files the leader of a file that stays, not standing, dresses
## level with the man beside him. Held short (blocked), jostled off rest, his body level with
## that man's or 0.2 wu ahead of it, while every other man stands at rest on his place.
func test_the_hold_settles_a_leader_held_level_with_the_man_beside_him() -> void:
	var f: Dictionary = _two_old_files()
	var plan: Dictionary = f["plan"]
	var leaders: PackedInt32Array = plan["leaders"]
	var offsets: PackedVector2Array = plan["offsets"]
	var files: PackedInt32Array = f["files"]
	var ranks: PackedInt32Array = f["ranks"]
	var h: int = -1
	for i in range(files.size()):
		if ranks[i] == 0 and UnitFormation.explicatio_file_stays(files[i], 0, false) \
				and leaders[i] >= 0 and is_zero_approx(offsets[i].y):
			h = i
	assert_gte(h, 0, "precondition: a leader of a file that stays dresses beside a man")
	if h < 0:
		return
	for ahead in [0.0, 0.2]:
		var bodies: PackedVector2Array = (f["bodies"] as PackedVector2Array).duplicate()
		bodies[h] = Vector2(bodies[h].x, bodies[leaders[h]].y + ahead)
		var seen: Dictionary = _seen([])
		var ones: PackedByteArray = seen["at_rest"]
		var rest: PackedByteArray = ones.duplicate()
		rest[h] = 0
		var blocked: PackedByteArray = (seen["blocked"] as PackedByteArray).duplicate()
		blocked[h] = 1
		var placed: PackedByteArray = ones.duplicate()
		placed[h] = 0
		seen.merge({"at_rest": rest, "stopped": ones, "blocked": blocked, "placed": placed}, true)
		var held: Dictionary = ExplicatioOpening.hold_unopened(plan.duplicate(true), files, ranks,
				bodies, f["facings"], 0, false, PackedByteArray([1, 1, 1, 1, 1, 1, 1, 1]), seen,
				PackedByteArray(), 9.0, 9.0)
		assert_eq((held["word_passed"] as PackedByteArray)[h], 1,
				"man %d, %.1f wu ahead of the man beside him: he settles" % [h, ahead])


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


## 140 Spearmen, standing open in `frontage` files (0: the default frontage),
## facing `face` (south by default) at `at`, with a second block of 140 `friend_dx` east of
## them if it is not 0, widened files first by `drill` opening on `side`, walked until nobody waits
## in his file (or, `whole`, until the drill ends or the walk does): "cleared", the tick nobody
## waits, -1 if that does not happen within the walk; "waited", the most men waiting on any tick;
## and "crossing", the longest run of samples, a second apart, on which more than
## DemoDefects.CROSS_MAX_FRAC of one file's men crossed another man's path since the last sample
## (DemoDefects.crossing_indices, files by the finished grid, DemoState.relations), as the demo
## analyzer judges file_crossing.
func _walk(at: Vector2, drill: int, side: int, friend_dx: float = 0.0, face: Array = [0, 1],
		whole: bool = false, frontage: int = 0) -> Dictionary:
	Replay.forced_seed = 1948
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	var block: Dictionary = {"team": 0, "type": "Spearmen", "x": at.x, "y": at.y,
			"count": SPEARMEN, "facing": face, "formation": Unit.FORMATION_LOOSE}
	if frontage > 0:
		block["frontage_override"] = frontage
	var blocks: Array = [block]
	if friend_dx != 0.0:
		blocks.append({"team": 0, "type": "Spearmen", "x": at.x + friend_dx, "y": at.y,
				"count": SPEARMEN, "facing": face, "formation": Unit.FORMATION_LOOSE})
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
	var out := {"cleared": -1, "waited": 0, "unit": u, "crossing": 0}
	var prev: Array = []
	var run: int = 0
	for t in range(DRILL_TICKS):
		await get_tree().physics_frame
		var active: bool = u.explicatio_drill_active()
		var now: int = u._explicatio_waiting.count(1) if active else 0
		out["waited"] = maxi(out["waited"], now)
		if now == 0 and out["waited"] > 0 and out["cleared"] < 0:
			out["cleared"] = t
			if not whole or CoverageLength.under_coverage():
				break
		if whole and not active:
			break
		if not whole or t % 60 != 0:
			continue
		var cur: Array = []
		for j in range(u.soldiers):
			cur.append([u._sim_soldier_pos[j].x, u._sim_soldier_pos[j].y])
		var files: Array = DemoRelations.files(DemoState.relations(u)["leaders"])
		if not prev.is_empty():
			var share: float = DemoDefects._worst_file_share(DemoDefects.crossing_indices(prev, cur,
					u.file_pitch_wu() * DemoDefects.CROSS_MIN_TRAVEL_FRAC, files), files)
			run = run + 1 if share > DemoDefects.CROSS_MAX_FRAC else 0
			out["crossing"] = maxi(out["crossing"], run)
		prev = cur
	return out


## Alternate rank, intervals opening outward, the block's east flank 1.5 wu off the rock face (x
## 1150): the rock and the men it holds shove the east files' men about where they stand, short of
## their places or on them, never at rest; stopped, each lets the men behind him go. (Staged open
## at ROCK_SOUTH: the centre at x 1000 and y 267.5 keeps the flank's distance from the rock and the
## front rank's place on the hill; at close order it stood at x 1108, y 470.)
func test_alternate_rank_outward_by_rock_lets_every_file_go() -> void:
	var walk: Dictionary = await _walk(ROCK_SOUTH,
			UnitFormation.ExplicatioDrill.ALTERNATE_RANK, UnitFormation.ExplicatioSide.OUTWARD,
			0.0, [0, 1], false, ROCK_FILES)
	assert_gt(walk["waited"], 0, "precondition: men waited in their files")
	assert_gte(walk["cleared"], 0, "every man who waited in his file went on within the walk")


## The same with the intervals opening inward.
func test_alternate_rank_inward_by_rock_lets_every_file_go() -> void:
	var walk: Dictionary = await _walk(ROCK_SOUTH,
			UnitFormation.ExplicatioDrill.ALTERNATE_RANK, UnitFormation.ExplicatioSide.INWARD,
			0.0, [0, 1], false, ROCK_FILES)
	assert_gt(walk["waited"], 0, "precondition: men waited in their files")
	assert_gte(walk["cleared"], 0, "every man who waited in his file went on within the walk")


## Half file, intervals opening outward, by the rock (staged as above, ROCK_SOUTH): an interval
## file's leader comes up a lane men of other files stand in, so he is held there and lets his
## file go.
func test_half_file_outward_by_rock_lets_every_file_go() -> void:
	var walk: Dictionary = await _walk(ROCK_SOUTH, UnitFormation.ExplicatioDrill.HALF_FILE,
			UnitFormation.ExplicatioSide.OUTWARD, 0.0, [0, 1], false, ROCK_FILES)
	assert_gt(walk["waited"], 0, "precondition: men waited in their files")
	assert_gte(walk["cleared"], 0, "every man who waited in his file went on within the walk")


## Alternate rank, a friendly block's flank file 1.17 pitches off the east flank file: its bodies
## hold the east files' men as the rock does, and they let their files go. (The friend stood
## 82.5 wu east at the 9 wu close pitch, 10.5 wu between the flank files; in open order it
## stands 4 x 82.5 = 330 wu east, 42 wu between them, the same 1.17 pitches.)
func test_alternate_rank_beside_a_friend_lets_every_file_go() -> void:
	var walk: Dictionary = await _walk(Vector2(500, 300),
			UnitFormation.ExplicatioDrill.ALTERNATE_RANK, UnitFormation.ExplicatioSide.OUTWARD,
			4.0 * 82.5)
	var u: Unit = walk["unit"]
	var friend: Unit = null
	for child in _battle._units.get_children():
		if child is Unit and child != u:
			friend = child
	assert_not_null(friend, "precondition: the friend stands")
	assert_gt(walk["waited"], 0, "precondition: men waited in their files")
	assert_gte(walk["cleared"], 0, "every man who waited in his file went on within the walk")


## Half file, intervals opening outward, a friendly block 110 wu west at the 9 wu close pitch (4 x
## 110 = 440 wu in open order, the same distance in pitches): its bodies hold the west files' men,
## and every file goes.
func test_half_file_with_a_friend_to_the_west_lets_every_file_go() -> void:
	var walk: Dictionary = await _walk(Vector2(500, 300), UnitFormation.ExplicatioDrill.HALF_FILE,
			UnitFormation.ExplicatioSide.OUTWARD, 4.0 * -110.0)
	assert_gt(walk["waited"], 0, "precondition: men waited in their files")
	assert_gte(walk["cleared"], 0, "every man who waited in his file went on within the walk")


# --- No man walks through his file ------------------------------------------------


## Alternate rank, intervals opening inward, facing south with the east flank by the rock (x
## 1108, y 460): a man held in his file is not carried past his own place's rank, so going on he
## does not come back through the men behind him, and no file walks through itself on any two
## samples running, as the analyzer judges file_crossing.
func test_alternate_rank_inward_by_rock_facing_south_walks_no_file_through_itself() -> void:
	var walk: Dictionary = await _walk(ROCK_SOUTH_LOW,
			UnitFormation.ExplicatioDrill.ALTERNATE_RANK, UnitFormation.ExplicatioSide.INWARD,
			0.0, [0, 1], true, ROCK_FILES)
	assert_gt(walk["waited"], 0, "precondition: men waited in their files")
	assert_gte(walk["cleared"], 0, "every man who waited in his file went on within the walk")
	assert_lt(walk["crossing"], DemoDefects.MIN_SUSTAIN, "no file crossed itself two samples running")


## The same facing north, the block's flank by the rock at x 1108, y 480: a man held
## short and shoved about, not at rest, passes the word only once his body is behind the body of
## the man he dresses on, so the man behind him does not walk on past him.
func test_alternate_rank_inward_by_rock_facing_north_walks_no_file_through_itself() -> void:
	var walk: Dictionary = await _walk(ROCK_NORTH,
			UnitFormation.ExplicatioDrill.ALTERNATE_RANK, UnitFormation.ExplicatioSide.INWARD,
			0.0, [0, -1], true, ROCK_FILES)
	assert_gt(walk["waited"], 0, "precondition: men waited in their files")
	assert_gte(walk["cleared"], 0, "every man who waited in his file went on within the walk")
	assert_lt(walk["crossing"], DemoDefects.MIN_SUSTAIN, "no file crossed itself two samples running")


# --- The demo's count of the men waiting -------------------------------------------


## The rock demo's block (facing south, seed 1948), 120 ticks into an alternate-rank explicatio
## opening outward, files first. It stands open (the drill is done in open order), its 140 men
## kept so the counts below are of the same men, at x ROCK_X (the close-order x 1108 moved by the
## open pitch, as ROCK_SOUTH) and y 470 as before. `friend` adds a second block of spearmen far
## off to its west, the battle's second unit.
func _rock_files_first(friend: bool = false) -> Unit:
	Replay.forced_seed = 1948
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.scenario = [{"team": 0, "type": "Spearmen", "x": ROCK_X, "y": 470, "count": SPEARMEN,
			"facing": [0, 1], "formation": Unit.FORMATION_LOOSE}]
	if friend:
		_battle.scenario.append({"team": 0, "type": "Spearmen", "x": 300, "y": 470, "count": 40,
				"facing": [0, 1]})
	add_child(_battle)
	for _i in range(40):
		await get_tree().physics_frame
	var u: Unit = _battle._units.get_child(0)
	_battle.enqueue_file_double([u.uid], 1, UnitFormation.Anchor.CENTRE,
			UnitFormation.ExplicatioDrill.ALTERNATE_RANK, UnitFormation.ExplicatioSide.OUTWARD,
			UnitFormation.ExplicatioGround.LENGTHEN, DuplicatioMarch.Reading.WALK,
			ExplicatioOpening.Reading.FILES_FIRST)
	for _i in range(120):
		await get_tree().physics_frame
	return u


## The demo record's waiting count reads the drill as it stands: restored from a snapshot taken
## with men waiting, it counts the men the snapshot kept waiting, not those the drill had waiting
## before the restore; and a man who falls is not counted.
func test_the_demo_waiting_count_reads_the_drill_as_it_stands() -> void:
	var u: Unit = await _rock_files_first()
	assert_eq(u._explicatio_follow_frame, Engine.get_physics_frames(),
			"precondition: the plan was read on this tick, the one the battle stepped")
	assert_eq(u._explicatio_waited, u._explicatio_waiting,
			"the advance kept this tick's waiting flags, man for man")
	var early: int = DemoState.explicatio_waiting(u)
	assert_gt(early, 0, "precondition: men wait")
	var snap: Dictionary = u.to_snapshot_dict()
	for _i in range(360):
		await get_tree().physics_frame
	var later: int = DemoState.explicatio_waiting(u)
	assert_lt(later, early, "precondition: fewer men wait 360 ticks on (%d, %d)" % [early, later])
	u.apply_snapshot_dict(snap)
	assert_eq(DemoState.explicatio_waiting(u), early, "restored: the men the snapshot kept wait")
	var victim: int = u._explicatio_waited.find(1)
	assert_gte(victim, 0, "precondition: a man waits")
	u._sim_soldier_hp[victim] = 0.0
	SoldierMelee.reap(u, null)
	assert_eq(u.soldiers, SPEARMEN - 1, "precondition: he fell")
	assert_eq(DemoState.explicatio_waiting(u), early - 1, "a waiting man fell: one fewer waits")


## The unit's drill state the plan read and the guide write (Unit._refresh_explicatio_follow,
## Unit._read_explicatio_guide), copied.
func _drill_state(u: Unit) -> Array:
	return [u._explicatio_follow_frame, u._explicatio_follow_count,
			u._explicatio_waiting.duplicate(), u._explicatio_waited.duplicate(),
			u._explicatio_leaders.duplicate(), u._explicatio_places.duplicate(),
			u._explicatio_rooms.duplicate(), u._explicatio_released_now.duplicate(),
			u._explicatio_word_now.duplicate(), u._explicatio_stand_file,
			u._explicatio_stand_point, u._explicatio_guide_file, u._explicatio_guide_point]


## Reading the demo's waiting count writes nothing: on a frame with no battle tick (the plan
## last read a frame before), after a restore and after a casualty (each leaving the plan unread
## for the next tick), the unit's plan caches and its guide stand as they were. The battle's
## soldier tick is disconnected, so it does not run on the next frame and the plan is not read for
## that frame. This covers this one reader, not a whole dump.
func test_reading_the_demo_waiting_count_writes_nothing() -> void:
	var u: Unit = await _rock_files_first()
	get_tree().physics_frame.disconnect(_battle._on_soldier_tick)
	await get_tree().physics_frame
	assert_lt(u._explicatio_follow_frame, Engine.get_physics_frames(),
			"precondition: a frame with no tick, the plan unread on it")
	var before: Array = _drill_state(u)
	assert_gt(DemoState.explicatio_waiting(u), 0, "precondition: men wait")
	assert_eq(_drill_state(u), before, "with no tick: the read left the drill state as it was")
	u.apply_snapshot_dict(u.to_snapshot_dict())
	before = _drill_state(u)
	DemoState.explicatio_waiting(u)
	assert_eq(_drill_state(u), before, "after a restore: the read left the drill state as it was")
	u._sim_soldier_hp[u._explicatio_waited.find(1)] = 0.0
	SoldierMelee.reap(u, null)
	before = _drill_state(u)
	DemoState.explicatio_waiting(u)
	assert_eq(_drill_state(u), before, "after a casualty: the read left the drill state as it was")
	get_tree().physics_frame.connect(_battle._on_soldier_tick)


## A full state dump writes nothing: after a restore and after a casualty, each leaving the plan
## unread, and after the guide's whole file falls, the dump leaves every field of the unit's drill
## as it was, its plan caches and its guide included, and dumps where each man is going.
func test_a_full_dump_writes_nothing() -> void:
	var u: Unit = await _rock_files_first()
	get_tree().physics_frame.disconnect(_battle._on_soldier_tick)
	u.apply_snapshot_dict(u.to_snapshot_dict())
	assert_eq(u._explicatio_follow_frame, -1, "precondition: the restore left the plan unread")
	DrillFields.assert_a_dump_writes_nothing(self, u, "after a restore")
	var waiting: int = u._explicatio_waited.find(1)
	assert_gte(waiting, 0, "precondition: a man waits")
	u._sim_soldier_hp[waiting] = 0.0
	SoldierMelee.reap(u, null)
	DrillFields.assert_a_dump_writes_nothing(self, u, "after a casualty")
	var dead_file: int = u._explicatio_stand_file
	while u._sim_soldier_file.has(dead_file):
		u._sim_soldier_hp[u._sim_soldier_file.find(dead_file)] = 0.0
		SoldierMelee.reap(u, null)
	DrillFields.assert_a_dump_writes_nothing(self, u, "the guide's file fallen")
	assert_ne(u._explicatio_guide_file, dead_file, "precondition: the plan reads a new guide")
	get_tree().physics_frame.connect(_battle._on_soldier_tick)


## A read of the unit's slots with no battle tick, such as the preview of its form-up in a paused
## battle (SelectionManager._draw_formation_preview), keeps nothing: after the guide's whole file
## falls, whatever a snapshot carries of the drill stands as it was, and the next tick takes up the new guide.
func test_a_slot_read_with_no_battle_tick_takes_up_no_guide() -> void:
	var u: Unit = await _rock_files_first()
	get_tree().physics_frame.disconnect(_battle._on_soldier_tick)
	var dead_file: int = u._explicatio_stand_file
	while u._sim_soldier_file.has(dead_file):
		u._sim_soldier_hp[u._sim_soldier_file.find(dead_file)] = 0.0
		SoldierMelee.reap(u, null)
	var before: Dictionary = u.to_snapshot_dict().duplicate(true)
	assert_eq(before["explicatio_stand_file"], dead_file, "precondition: no guide taken up yet")
	await get_tree().physics_frame   # whatever reads the unit between ticks may read its slots too
	assert_eq(u.formation_slots(u.soldiers).size(), u.soldiers, "precondition: the slots are read")
	assert_ne(u._explicatio_guide_file, dead_file, "precondition: the men have a new guide")
	var after: Dictionary = u.to_snapshot_dict()
	for key in before:
		if key.begins_with("explicatio_") or key.begins_with("duplicatio_"):
			assert_eq(after[key], before[key], "the read left %s as it was" % key)
	get_tree().physics_frame.connect(_battle._on_soldier_tick)
	await get_tree().physics_frame
	assert_ne(u._explicatio_stand_file, dead_file, "the next tick keeps the new guide")


## A block in open order whose relief partner is mid-drill reads the partner's plan for its own
## corridor (Unit.soldier_block_extent). Its record read first in the dump, the dump still leaves
## the partner's drill and whole snapshot as they were, and gives where each of his men is going.
func test_a_dump_leaves_a_relief_partners_drill_as_it_was() -> void:
	var u: Unit = await _rock_files_first(true)
	var friend: Unit = null
	for child in _battle._units.get_children():
		if child is Unit and child != u:
			friend = child
	get_tree().physics_frame.disconnect(_battle._on_soldier_tick)
	_battle._units.move_child(friend, 0)
	assert_eq(get_tree().get_nodes_in_group("units")[0], friend,
			"precondition: the friend's record is read first")
	friend.set_formation(Unit.FORMATION_LOOSE)
	friend.current_order = Order.new_relief(u.uid)
	friend.current_order.friendly_target = u
	assert_gt(friend.file_clearance_wu(), 0.0, "precondition: the friend's files are open")
	assert_eq(friend._relief_swap_partner(), u, "precondition: the drilling block is his partner")
	u.apply_snapshot_dict(u.to_snapshot_dict())
	assert_eq(u._explicatio_follow_frame, -1, "precondition: the restore left the plan unread")
	var count_before: int = u._formation_slots_call_count
	var drill: Dictionary = DrillFields.copy(u)
	DemoState.motion_ref(friend)
	assert_gt(u._formation_slots_call_count, count_before,
			"precondition: the friend's record reads the partner's slots")
	assert_ne(DrillFields.copy(u), drill, "precondition: that read alone keeps the partner's plan")
	u.apply_snapshot_dict(u.to_snapshot_dict())
	DrillFields.assert_a_dump_writes_nothing(self, u, "with a relief partner")
	get_tree().physics_frame.connect(_battle._on_soldier_tick)
