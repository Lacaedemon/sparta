extends GutTest
## When an explicatio's files open, against when its men step into the intervals
## (ExplicatioOpening.Reading; the sources are quoted there and in
## docs/historical-reshaping-maneuvers.md, "The explicatio drills"):
## - TOGETHER, the default: the files open out while the men step in, the sim's own inference.
## - FILES_FIRST: each old file opens out to its distance as a whole, its men keeping their places
##   in it, and only then do they step into the interval beside it, each once the man ahead of
##   him has gone (Bingham's note on Aelian 29.3, "must be done in open order"; Aelian 33 and
##   Bingham's note on it, the files "moue on till the first distance recouered").

const CoverageLength = preload("res://test/helpers/coverage_length.gd")
const SPAWN := Vector2(500, 300)
const SPEARMEN := 140
## The drill is done in open order (CloseOrderDrill), so the block stands in it from spawn
## ("formation" in _stage). Its pitch is 36 wu, 4 x the 9 wu close pitch the old limit of 2400 was
## set at, and every walk in the drill is a whole number of pitches: 4 x 2400 = 9600.
const DRILL_TICKS := 9600
## The block beside the field's hill (Battle.TERRAIN, y 380 to 580), as test_explicatio_drill's
## BY_THE_ROCK: SPEARMEN in ROCK_FILES files, whose 16 ranks, 135 wu deep at the close pitch, lay
## all along the hill with the front at y 537.5. It stands open, so its 16 ranks run 15 x 36 = 540
## wu deep, past the hill's end: the front ranks stand by the rock and the rear ranks come up past
## them. Its front rank stands where it stood: the centre stands 7.5 x 36 wu behind y 537.5.
const FRONT_ON_THE_HILL_Y := 470.0 + 7.5 * 9.0 - 7.5 * 36.0
const ROCK_FILES := 9
## A second hill off the west flank, so that the block has no ground to widen away from the field's hill
## (test_explicatio_drill.gd's FAR_HILL).
const FAR_HILL := {"rect": Rect2(500, 380, 80, 200), "type": "hill", "kind": "block"}
## Enough men gone from their files, of 131 who go, to have seen every file open out.
const MANY_GONE := 60
const HALF_FILE := UnitFormation.ExplicatioDrill.HALF_FILE
const ALTERNATE_RANK := UnitFormation.ExplicatioDrill.ALTERNATE_RANK
const TOGETHER := ExplicatioOpening.Reading.TOGETHER
const FILES_FIRST := ExplicatioOpening.Reading.FILES_FIRST
const OUTWARD := UnitFormation.ExplicatioSide.OUTWARD
const LENGTHEN := UnitFormation.ExplicatioGround.LENGTHEN

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## Stage `count` Spearmen at `at`, standing open, in `files` files (0: the default frontage).
func _stage(at: Vector2 = SPAWN, seed_run: int = 1967, count: int = SPEARMEN,
		files: int = 0, hills: Array[Dictionary] = []) -> Unit:
	Replay.forced_seed = seed_run
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true   # set before add_child so Battle._ready reads it
	var spec: Dictionary = {"team": 0, "type": "Spearmen", "x": at.x, "y": at.y,
			"count": count, "facing": [0, 1], "formation": Unit.FORMATION_LOOSE}
	if files > 0:
		spec["frontage_override"] = files
	_battle.scenario = [spec]
	_battle.terrain = _battle.TERRAIN + hills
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


func _front(u: Unit, forward: Vector2) -> float:
	var best: float = -INF
	for p in u._sim_soldier_pos:
		best = maxf(best, p.dot(forward))
	return best


func _nearest_pair(points: PackedVector2Array) -> float:
	var best: float = INF
	for i in range(points.size()):
		for j in range(i + 1, points.size()):
			best = minf(best, points[i].distance_to(points[j]))
	return best


## Widen `u` by `drill` held on `anchor` with `opening`, and walk the drill: the farthest the
## front stood ahead of where it began ("ahead") and behind it ("behind"), the closest two men
## came ("closest"), the tick the drill ended ("ended", -1 if it did not), the most men held in
## their old files on any tick ("held"), the farthest the leader of any file that stays, the
## front of an old file, stood ahead of where the front began ("leaders_ahead"), and the farthest
## any man's target moved as the drill ended, from his place on the last tick read to the slot the
## grid then lays for him ("jump", -1 if it did not end; _jump). Also, of the men who stepped out
## of their old files ("out", _stepped_out), how many did so while their old file still opened
## out across the front ("out_opening").
func _walk(u: Unit, drill: int, anchor: int, opening: int) -> Dictionary:
	var forward: Vector2 = u.facing
	var front0: float = _front(u, forward)
	var stood: PackedVector2Array = u._sim_soldier_pos.duplicate()
	var ahead_of: PackedInt32Array = _man_ahead(stood, forward, u.facing.orthogonal(),
			u.file_pitch_wu())
	_battle.enqueue_file_double([u.uid], 1, anchor, drill, OUTWARD, LENGTHEN,
			DuplicatioMarch.Reading.WALK, opening)
	var out := {"ahead": -INF, "behind": INF, "closest": INF, "ended": -1, "held": 0,
			"leaders_ahead": -INF, "jump": -1.0, "out": 0, "out_opening": 0}
	var places := PackedVector2Array()
	var gone := PackedByteArray()
	gone.resize(u.soldiers)
	for t in range(DRILL_TICKS):
		if u.explicatio_drill_active():
			places = u._explicatio_places.duplicate()
		var was: PackedVector2Array = u._sim_soldier_pos.duplicate()
		await get_tree().physics_frame
		_stepped_out(u, stood, was, ahead_of, gone, out)
		var front: float = _front(u, forward) - front0
		out["ahead"] = maxf(out["ahead"], front)
		out["behind"] = minf(out["behind"], front)
		for i in range(u.soldiers):
			if u.explicatio_drill_active() and u._sim_soldier_rank[i] == 0 \
					and UnitFormation.explicatio_file_stays(u._sim_soldier_file[i],
							u._explicatio_lane_split, u._explicatio_inward):
				out["leaders_ahead"] = maxf(out["leaders_ahead"],
						u._sim_soldier_pos[i].dot(forward) - front0)
		if t % 4 == 0:
			out["closest"] = minf(out["closest"], _nearest_pair(u._sim_soldier_pos))
		var held: int = 0
		for w in u._explicatio_waiting:
			held += w
		out["held"] = maxi(out["held"], held)
		if not u.explicatio_drill_active():
			out["ended"] = t
			out["jump"] = _jump(u, places)
			gut.p("ended %d, jump %.4f wu" % [t, out["jump"]])
			break
	return out


## For each man standing at `stood`, the man just ahead of him (along `forward`) in his old file,
## within a quarter of `file_pitch` of his line (along `across`); -1 for the front man of a file.
func _man_ahead(stood: PackedVector2Array, forward: Vector2, across: Vector2,
		file_pitch: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(stood.size())
	out.fill(-1)
	for i in range(stood.size()):
		var best: float = INF
		for j in range(stood.size()):
			var ahead: float = (stood[j] - stood[i]).dot(forward)
			if absf((stood[j] - stood[i]).dot(across)) < 0.25 * file_pitch \
					and ahead > 0.0 and ahead < best:
				best = ahead
				out[i] = j
	return out


## Count, into `out`, each man of `u` stepping out of his old file this tick: half a file pitch off
## the line of the man ahead of him in it (`ahead_of`), across the front, measured from where the
## two stood (`stood`) as the drill began; `gone` marks the men counted. "out_opening" counts those
## who stepped out while the man ahead still moved across the front (over 1 wu/s, from `was`, where
## he stood a tick before): while their old file still opened out.
func _stepped_out(u: Unit, stood: PackedVector2Array, was: PackedVector2Array,
		ahead_of: PackedInt32Array, gone: PackedByteArray, out: Dictionary) -> void:
	var across: Vector2 = u.facing.orthogonal()
	for i in range(u.soldiers):
		var a: int = ahead_of[i]
		if a < 0 or gone[i] == 1:
			continue
		var off: float = (u._sim_soldier_pos[i] - stood[i]).dot(across) \
				- (u._sim_soldier_pos[a] - stood[a]).dot(across)
		if absf(off) <= 0.5 * u.file_pitch_wu():
			continue
		gone[i] = 1
		out["out"] += 1
		var moving: float = absf((u._sim_soldier_pos[a] - was[a]).dot(across)) \
				* Engine.physics_ticks_per_second
		if moving > 1.0:
			out["out_opening"] += 1


## The farthest any man of `u`'s target moved as the drill ended: from his place on the last tick
## read (`places`, Unit._explicatio_places as the refresh left it) to the slot the grid lays for
## him; INF when the two do not line up.
func _jump(u: Unit, places: PackedVector2Array) -> float:
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	if places.size() != slots.size():
		return INF
	var worst: float = 0.0
	for i in range(slots.size()):
		worst = maxf(worst, slots[i].distance_to(places[i]))
	return worst


# --- The man ahead of him in his old file, and the hold ----------------------------


## Two old files of four men, standing in their columns 9 wu apart and facing south (+y), dealt
## alternate rank with every interval on the right: old file 0 is new files 0 (stays) and 1, old
## file 1 new files 2 and 3. Rank by rank down each column: file 0 r0, file 1 r0, file 0 r1,
## file 1 r1.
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


## hold_unopened on `f` (_two_old_files) with the men at `bodies`, `following`, what their
## bodies show (`seen`, _seen) and `released`, those readings held for two ticks: the word a man
## passes back on the first (a man waits on the word passed on the last tick) reaches the man
## behind him on the second, as when a man has been seen so for a tick. Returns the second.
func _hold(f: Dictionary, bodies: PackedVector2Array, following: PackedByteArray,
		seen: Dictionary = {}, released: PackedByteArray = PackedByteArray()) -> Dictionary:
	var first: Dictionary = _hold_once(f, bodies, following, seen, released)
	var next: Dictionary = seen.duplicate()
	next["word"] = first.get("word_passed", PackedByteArray())
	return _hold_once(f, bodies, following, next, released)


## hold_unopened on `f` for one tick (_hold).
func _hold_once(f: Dictionary, bodies: PackedVector2Array, following: PackedByteArray,
		seen: Dictionary = {}, released: PackedByteArray = PackedByteArray()) -> Dictionary:
	var plan: Dictionary = f["plan"]
	return ExplicatioOpening.hold_unopened(plan.duplicate(true), f["files"], f["ranks"], bodies,
			f["facings"], 0, false, following, seen, released, 9.0, 9.0)


## What `n` men's bodies show the men behind them (ExplicatioSettled.men): `placed` at rest on
## their places, `held` at rest off them and gone from where they stood, with nothing seen in their
## way (so only a file leader held settles); every other man at rest where he stood when the drill
## began. The men of `word` passed the word back on the last tick.
func _seen(n: int, placed: Array = [], held: Array = [], word: Array = []) -> Dictionary:
	var at_rest := PackedByteArray()
	at_rest.resize(n)
	at_rest.fill(1)
	var on := PackedByteArray()
	on.resize(n)
	var off := PackedByteArray()
	off.resize(n)
	var none := PackedByteArray()
	none.resize(n)
	for i in placed:
		on[i] = 1
	for i in held:
		off[i] = 1
	var told := PackedByteArray()
	told.resize(n)
	for i in word:
		told[i] = 1
	return {"at_rest": at_rest, "moved": off, "blocked": none, "placed": on, "word": told}


## While the front man of an old file has not settled, each man behind him follows the man ahead
## of him in it, a rank pitch behind, held from the drill; the front man keeps his own plan. Once
## he is seen at rest on his place only the man right behind him moves off: the man behind that man
## sees him ahead in his line, at rest where he stood when the drill began, and waits.
func test_the_men_of_a_file_not_yet_opened_keep_their_places_in_it() -> void:
	var f: Dictionary = _two_old_files()
	var drill_leaders: PackedInt32Array = (f["plan"]["leaders"] as PackedInt32Array).duplicate()
	var held: Dictionary = _hold(f, f["bodies"], PackedByteArray([1, 1, 1, 1, 1, 1, 1, 1]),
			_seen(8, [0]))
	var leaders: PackedInt32Array = held["leaders"]
	var offsets: PackedVector2Array = held["offsets"]
	assert_eq(held["waiting"], PackedByteArray([0, 0, 1, 1, 0, 1, 1, 1]),
		"behind the placed leader only his epistates moves off; behind the other leader all wait")
	assert_eq(leaders[1], drill_leaders[1], "the man behind the placed leader has the drill's plan")
	assert_eq(leaders[4], drill_leaders[4], "the other file's front man keeps his plan")
	assert_eq(leaders[5], 4, "the epistates stays behind his file leader")
	assert_eq(leaders[6], 5, "the next man behind the epistates")
	assert_eq(leaders[7], 6, "and the last behind him")
	for i in [5, 6, 7]:
		assert_eq(offsets[i], Vector2(0.0, 9.0), "man %d a rank behind the man ahead" % i)
	assert_eq((held["guides"] as PackedInt32Array)[5], SoldierFollow.NOT_FOLLOWING,
		"dressing on nobody's line")


## The word a man passes back reaches the man behind him on the next tick: a leader who settles
## this tick passes it, but the man behind him reads only the word passed on the last tick, so he
## goes a tick later, never on the tick the man ahead settles (ExplicatioOpening.hold_unopened).
func test_a_man_goes_the_tick_after_the_man_ahead_settles() -> void:
	var f: Dictionary = _two_old_files()
	var following := PackedByteArray([1, 1, 1, 1, 1, 1, 1, 1])
	var held: Dictionary = _hold_once(f, f["bodies"], following, _seen(8, [0]))
	assert_eq((held["word_passed"] as PackedByteArray)[0], 1, "the leader settles this tick")
	assert_eq((held["waiting"] as PackedByteArray)[1], 1,
		"the man behind him has no word from him yet: he waits")
	var word: Array = []
	for i in range(8):
		if (held["word_passed"] as PackedByteArray)[i] == 1:
			word.append(i)
	held = _hold_once(f, f["bodies"], following, _seen(8, [0], [], word))
	assert_eq((held["waiting"] as PackedByteArray)[1], 0, "the next tick he has it, and goes")
	assert_eq((held["waiting"] as PackedByteArray)[2], 1, "and the man behind him still waits")


## A man goes once he sees the man ahead of him in his line settle, on his place or held
## at rest off it, or step out. A man a file pitch out, in the interval, is no longer in the line,
## so the man behind him sees the next man ahead, here the placed leader; 4 wu out, within half a
## file pitch, he is still in it and holds him.
func test_each_man_moves_off_once_he_sees_the_man_ahead_of_him_stand() -> void:
	var f: Dictionary = _two_old_files()
	var bodies: PackedVector2Array = (f["bodies"] as PackedVector2Array).duplicate()
	bodies[1] += Vector2(10.0, 0.0)   # the epistates has stepped out into his interval
	var following := PackedByteArray([1, 1, 1, 1, 1, 1, 1, 1])
	var held: Dictionary = _hold(f, bodies, following, _seen(8, [0]))
	assert_eq((held["waiting"] as PackedByteArray).slice(0, 4), PackedByteArray([0, 0, 0, 1]),
		"the man behind the epistates sees the placed leader and goes; the last man waits")
	bodies[1] -= Vector2(6.0, 0.0)   # back to 4 wu out: within half a file pitch
	held = _hold(f, bodies, following, _seen(8, [0]))
	assert_eq((held["waiting"] as PackedByteArray)[2], 1, "a man still in the line holds him")
	held = _hold(f, bodies, following, _seen(8, [0, 2], [], [0]))   # the man behind him placed
	assert_eq((held["waiting"] as PackedByteArray)[3], 1,
		"placed, but held in his file behind the man in the line, he settles nothing: the last waits")
	assert_eq((held["waiting"] as PackedByteArray)[5], 1,
		"the man behind a leader at rest where he began waits")
	var told: Dictionary = _hold(f, bodies, following, _seen(8, [0, 2], [], [0, 1]))
	assert_eq((told["waiting"] as PackedByteArray)[3], 0,
		"the man in the line passed the word: placed with the word, he settles, and the last goes")
	held = _hold(f, bodies, following, _seen(8, [0, 2], [4], [0]))   # old file 1's leader held
	assert_eq((held["waiting"] as PackedByteArray).slice(4, 8), PackedByteArray([0, 0, 1, 1]),
		"the man behind a leader held off his place goes; the men behind him wait")


## A man of the file that stays only ever trails his file as it opens, so his stepping aside lets
## nobody go, and neither does the leader's; a man the deal put in the interval file who stands
## over half a file pitch off the line has stepped out, and the man behind him goes. Who stepped
## out is read from the deal, not from the man's own waiting or released flags.
func test_only_a_man_of_the_interval_file_steps_out() -> void:
	var f: Dictionary = _two_old_files()
	var following := PackedByteArray([1, 1, 1, 1, 1, 1, 1, 1])
	var bodies: PackedVector2Array = (f["bodies"] as PackedVector2Array).duplicate()
	bodies[4] += Vector2(5.0, 0.0)   # old file 1's leader, still following, has stepped aside
	var held: Dictionary = _hold(f, bodies, following)
	assert_eq((held["waiting"] as PackedByteArray)[5], 1, "the man behind the leader still waits")
	bodies = (f["bodies"] as PackedVector2Array).duplicate()
	bodies[6] += Vector2(5.0, 0.0)   # a man of the file that stays, trailing it sideways
	held = _hold(f, bodies, following)
	assert_eq((held["waiting"] as PackedByteArray)[7], 1, "the man behind him still waits on him")
	bodies = (f["bodies"] as PackedVector2Array).duplicate()
	bodies[5] += Vector2(5.0, 0.0)   # the epistates, of the interval file, steps out
	for released in [PackedByteArray(), PackedByteArray([0, 0, 0, 0, 0, 1, 0, 0])]:
		held = _hold(f, bodies, following, {}, released)
		assert_eq((held["waiting"] as PackedByteArray)[6], 0,
			"the man behind him sees him step out and goes, whatever the epistates' own flags")
	bodies[5] += Vector2(5.0, 0.0)   # now a file pitch out, in the interval, nearer than the leader
	held = _hold(f, bodies, following)
	assert_eq((held["waiting"] as PackedByteArray)[6], 1,
		"a man out in the interval is not in the line: the man behind waits on his leader")
	assert_eq((held["leaders"] as PackedInt32Array)[6], 4, "on the leader")


## As a file opens out sideways its men trail its leader, so each man ahead stands off the line of
## the man behind him. That is not stepping out: he stands between that man's line and the
## leader's, and the man behind waits on him. Past both their lines, to either side, he is out.
func test_a_man_trailing_his_leader_sideways_has_not_stepped_out() -> void:
	var f: Dictionary = _two_old_files()
	var following := PackedByteArray([1, 1, 1, 1, 1, 1, 1, 1])
	var slant: PackedVector2Array = (f["bodies"] as PackedVector2Array).duplicate()
	for k in range(4):
		slant[4 + k] += Vector2(-5.0 * k, 0.0)   # old file 1 slants back from its leader (man 4)
	var held: Dictionary = _hold(f, slant, following)
	assert_gt(slant[5].x - slant[6].x, 4.5, "setup: over half a file pitch off the next man's line")
	assert_eq((held["waiting"] as PackedByteArray).slice(5, 8), PackedByteArray([1, 1, 1]),
		"the men behind the leader wait, each on the man ahead of him")
	assert_eq((held["leaders"] as PackedInt32Array)[6], 5, "the third man on the second")
	for c in [[5.0, -7.0], [2.0, 8.0]]:   # the leader, and the man ahead, across from the man behind
		var bodies: PackedVector2Array = slant.duplicate()
		bodies[6].x = bodies[4].x - c[0]
		bodies[5].x = bodies[6].x + c[1]
		held = _hold(f, bodies, following)
		assert_eq((held["waiting"] as PackedByteArray)[6], 0,
			"%.0f wu over, past both their lines: he is out of the file" % c[1])


## How far a man stands out of his file, read across it from the man behind him and the leader.
func test_out_of_file_is_measured_past_both_the_other_mens_lines() -> void:
	var cases: Array = [   # man, leader (both across, the man behind at 0) -> how far out
		[3.0, 0.0, 3.0], [-3.0, 0.0, 3.0], [6.0, 10.0, -4.0], [12.0, 10.0, 2.0], [-2.0, 10.0, 2.0],
		[-6.0, -10.0, -4.0], [-12.0, -10.0, 2.0],
	]
	for c in cases:
		assert_almost_eq(ExplicatioOpening.out_of_file(Vector2(c[0], 5.0), Vector2.ZERO,
				Vector2(c[1], 20.0), Vector2.RIGHT), c[2], 0.0001, str(c))


## The drill itself, files first, with the left flank held so the files farthest off open the
## longest way: no man goes on a comrade who is still waiting in the file.
func test_no_man_leaves_his_file_because_the_man_ahead_trails() -> void:
	var u: Unit = await _stage(SPAWN, 1948)
	_battle.enqueue_file_double([u.uid], 1, 1, ALTERNATE_RANK, OUTWARD, LENGTHEN,
			DuplicatioMarch.Reading.WALK, FILES_FIRST)
	var early: int = 0
	var was := PackedByteArray()
	var ahead := PackedInt32Array()   # the man each waited on, on the last tick
	var word := PackedByteArray()
	for _t in range(DRILL_TICKS):
		await get_tree().physics_frame
		var now: PackedByteArray = u._explicatio_released.duplicate()
		var waiting: PackedByteArray = u._explicatio_waiting
		if was.size() == now.size() and waiting.size() == now.size():
			for i in range(now.size()):
				var a: int = ahead[i]
				if now[i] == 1 and was[i] == 0 and a >= 0 and waiting[a] == 1 and word[a] == 0:
					early += 1
		was = now
		ahead = u._explicatio_leaders.duplicate()
		word = u._explicatio_word_passed.duplicate()
		if now.count(1) >= MANY_GONE:
			break
	assert_gte(was.count(1), MANY_GONE, "setup: men have gone by now")
	assert_eq(early, 0, "every man who went saw the man ahead of him gone, or had his word")


## A man of the old file who has come up ahead of its leader is not in the line ahead of the men
## behind the leader: the man behind the leader still waits on the leader.
func test_a_man_ahead_of_his_file_leader_is_not_in_the_column() -> void:
	var f: Dictionary = _two_old_files()
	var bodies: PackedVector2Array = (f["bodies"] as PackedVector2Array).duplicate()
	bodies[5] += Vector2(0, 20)   # old file 1's epistates, up past his file leader
	var held: Dictionary = _hold(f, bodies, PackedByteArray([1, 1, 1, 1, 1, 1, 1, 1]))
	assert_eq((held["waiting"] as PackedByteArray)[5], 0, "the man ahead of the leader does not wait")
	assert_eq((held["waiting"] as PackedByteArray)[6], 1, "the man behind the leader waits")
	assert_eq((held["leaders"] as PackedInt32Array)[6], 4,
		"on the leader: the man up past him is not the man ahead of him")


## The man ahead is read the same whatever order the men are stored in: here the rear man comes
## before the man ahead of him, and still waits on him.
func test_the_man_ahead_is_read_the_same_in_any_order() -> void:
	var files := PackedInt32Array([0, 0, 0])   # the leader, the rear man, the man between
	var ranks := PackedInt32Array([0, 2, 1])
	var roles := PackedByteArray([0, 0, 0])
	var bodies := PackedVector2Array([Vector2(0, 0), Vector2(0, -18), Vector2(0, -9)])
	var facings := PackedVector2Array([Vector2(0, 1), Vector2(0, 1), Vector2(0, 1)])
	var plan: Dictionary = UnitFormation.explicatio_follow_plan(files, ranks, roles, 0, 0, 9.0,
			9.0)
	var held: Dictionary = ExplicatioOpening.hold_unopened(plan, files, ranks, bodies, facings,
			0, false, PackedByteArray([1, 1, 1]), _seen(3, [0], [], [0]), PackedByteArray(), 9.0,
			9.0)
	assert_eq(held["waiting"], PackedByteArray([0, 1, 0]),
		"the man between goes, the leader placed; the rear man, stored first, waits on him")


## Who has settled and passes the word back, from each man's body, the deal, and the word of the
## man he dresses on as passed on the last tick. Three men in a chain (man 1 dresses on man 0, the
## head, man 2 on man 1): a man at rest on his place settles once he has that man's word, the head
## needing none; a man at rest settles if he is the head gone from where he stood, or has a man
## of another file who has himself gone (ExplicatioSettled.body_in_way) in his way, whatever word he
## has; a man held short by rock or another regiment ("pinned") settles however little he has
## moved; a man of the column merely at rest behind it does not, nor a man still going.
func test_a_man_is_seen_settled_only_from_his_body_and_the_deal() -> void:
	var leaders := PackedInt32Array([-1, 0, 1])
	var head := PackedByteArray([1, 0, 0])
	var cases: Array = [   # at rest, gone, in his way, on his place, word last tick -> settled
		[[1, 1, 1], [0, 0, 0], [0, 0, 0], [1, 1, 1], [0, 0, 0], [1, 0, 0], "no word yet: the head"],
		[[1, 1, 1], [0, 0, 0], [0, 0, 0], [1, 1, 1], [1, 0, 0], [1, 1, 0], "the head's word heard"],
		[[1, 1, 1], [0, 0, 0], [0, 0, 0], [1, 1, 1], [1, 1, 0], [1, 1, 1], "and passed on"],
		[[1, 1, 1], [0, 0, 0], [0, 0, 0], [0, 1, 1], [0, 1, 0], [0, 0, 1], "only his dresser's word"],
		[[0, 0, 0], [0, 0, 0], [0, 0, 0], [1, 1, 1], [1, 1, 1], [0, 0, 0], "on their places, going"],
		[[1, 1, 1], [1, 0, 0], [0, 0, 0], [0, 1, 0], [0, 0, 0], [1, 0, 0], "the head held off his place"],
		[[0, 1, 1], [1, 0, 0], [0, 0, 0], [0, 0, 0], [0, 0, 0], [0, 0, 0], "the head gone, still going"],
		[[1, 1, 1], [0, 1, 0], [0, 0, 0], [0, 0, 0], [1, 1, 1], [0, 0, 0], "a column man at rest"],
		[[1, 1, 1], [0, 1, 0], [0, 1, 0], [0, 0, 0], [0, 0, 0], [0, 1, 0], "gone, a man in his way"],
		[[0, 0, 0], [0, 1, 0], [0, 1, 0], [0, 0, 0], [0, 0, 0], [0, 0, 0], "in his way, going"],
		[[1, 1, 1], [0, 0, 0], [0, 1, 0], [0, 0, 0], [0, 0, 0], [0, 1, 0], "where he began, in his way"],
		[[1, 1, 1], [0, 0, 0], [0, 0, 0], [0, 0, 0], [0, 0, 0], [0, 0, 0], "where he began, free"],
	]
	for c in cases:
		var seen := {"at_rest": PackedByteArray(c[0]), "moved": PackedByteArray(c[1]),
				"blocked": PackedByteArray(c[2]), "placed": PackedByteArray(c[3]),
				"word": PackedByteArray(c[4])}
		assert_eq(ExplicatioSettled.men(leaders, head, seen, 3), PackedByteArray(c[5]), c[6])
	var pinned := {"at_rest": PackedByteArray([0, 0, 1]), "moved": PackedByteArray([0, 0, 0]),
			"blocked": PackedByteArray([0, 0, 0]), "placed": PackedByteArray([0, 0, 0]),
			"pinned": PackedByteArray([1, 0, 1])}
	assert_eq(ExplicatioSettled.men(leaders, head, pinned, 3), PackedByteArray([1, 0, 1]),
		"rock or another regiment holds a man short however little he has moved, jostled or not")
	var led := {"at_rest": PackedByteArray([1, 1, 1]), "moved": PackedByteArray([1, 1, 1]),
			"blocked": PackedByteArray([0, 0, 0]), "placed": PackedByteArray([1, 1, 1]),
			"word": PackedByteArray([0, 0, 0])}
	assert_eq(ExplicatioSettled.men(leaders, PackedByteArray([0, 1, 0]), led, 3)[1], 0,
		"a file leader gone and now on his place still waits for the word of the man he dresses on")
	var unheard := {"at_rest": PackedByteArray([1, 1, 1]), "moved": PackedByteArray([0, 0, 0]),
			"blocked": PackedByteArray([0, 0, 0]), "placed": PackedByteArray([1, 1, 1]),
			"word": PackedByteArray([1])}
	assert_eq(ExplicatioSettled.men(leaders, head, unheard, 3), PackedByteArray([1, 0, 0]),
		"a word that does not line up tells nobody")
	for key in ["at_rest", "moved", "blocked", "placed"]:
		var short := {"at_rest": PackedByteArray([1, 1, 1]), "moved": PackedByteArray([1, 1, 1]),
				"blocked": PackedByteArray([1, 1, 1]), "placed": PackedByteArray([1, 1, 1])}
		short[key] = PackedByteArray([1])
		assert_eq(ExplicatioSettled.men(leaders, head, short, 3), PackedByteArray([0, 0, 0]),
			"a reading whose %s does not line up settles nobody" % key)
	var all := {"at_rest": PackedByteArray([1, 1, 1]), "moved": PackedByteArray([1, 1, 1]),
			"blocked": PackedByteArray([1, 1, 1]), "placed": PackedByteArray([1, 1, 1])}
	assert_eq(ExplicatioSettled.men(leaders, PackedByteArray([1]), all, 3),
		PackedByteArray([0, 0, 0]), "nor one whose heads do not")
	assert_eq(ExplicatioSettled.men(PackedInt32Array([-1]), head, all, 3),
		PackedByteArray([0, 0, 0]), "nor one whose leaders do not")
	var placed_men := {"at_rest": PackedByteArray([1, 1, 1]), "moved": PackedByteArray([0, 0, 0]),
			"blocked": PackedByteArray([0, 0, 0]), "placed": PackedByteArray([1, 1, 1]),
			"word": PackedByteArray([1, 1, 1])}
	assert_eq(ExplicatioSettled.men(PackedInt32Array([-1, 7, 1]), head, placed_men, 3),
		PackedByteArray([1, 0, 1]), "a man whose leader is out of range has no word from him")


## The word goes back a man a tick: six men of a file, every one at rest on his place, each
## dressing on the man ahead, and each tick's word is the last tick's settling. The rear man has it
## on the sixth tick and not before, one man more each tick.
func test_the_word_reaches_the_rear_man_one_man_a_tick() -> void:
	var leaders := PackedInt32Array([-1, 0, 1, 2, 3, 4])
	var head := PackedByteArray([1, 0, 0, 0, 0, 0])
	var ones := PackedByteArray([1, 1, 1, 1, 1, 1])
	var zeros := PackedByteArray([0, 0, 0, 0, 0, 0])
	var word := PackedByteArray()
	for t in range(6):
		var seen := {"at_rest": ones, "moved": zeros, "blocked": zeros, "placed": ones,
				"word": word}
		word = ExplicatioSettled.men(leaders, head, seen, 6)
		assert_eq(word.count(1), t + 1, "tick %d: %d men have the word" % [t, t + 1])
		assert_eq(word[5], 1 if t == 5 else 0, "tick %d: the rear man" % t)


## Whether a man stands at rest is read from his body alone, against where he stood on the last
## tick (Unit._explicatio_rest), however a press holds him; with no reading of the last tick that
## lines up with the men (a casualty, an older snapshot), it fails closed and nobody is at rest,
## pressed or not, rather than every man at rest against his own body.
func test_nobody_is_at_rest_without_a_reading_of_the_last_tick() -> void:
	var u: Unit = await _stage()
	_battle.enqueue_file_double([u.uid], 1, UnitFormation.Anchor.CENTRE, HALF_FILE, OUTWARD,
			LENGTHEN, DuplicatioMarch.Reading.WALK, FILES_FIRST)
	await get_tree().physics_frame
	var n: int = u.soldiers
	u._explicatio_seen_at = u._sim_soldier_pos.slice(0, n)
	u._explicatio_touched = PackedVector2Array()
	assert_eq(u._explicatio_rest(n).count(1), n, "precondition: seen where they stand, all at rest")
	u._explicatio_seen_at = u._sim_soldier_pos.slice(0, n - 1)
	u._explicatio_touched.resize(n)
	u._explicatio_touched.fill(Vector2(1, 0))
	assert_eq(u._explicatio_rest(n).count(1), 0, "out of line with the men, nobody is at rest")
	assert_eq((u._explicatio_seen(n)["at_rest"] as PackedByteArray).count(1), 0,
			"nor does the files-first reading see anybody at rest")


## A body is in a man's way to his place only when it is a man of another file standing ahead
## of him along that way, within a body's breadth of it, and touching him; never the man himself or
## a man of his own file, whose column he trails, nor a man behind him, one beside the way, or
## one further off.
func test_a_body_in_his_way_is_ahead_of_him_and_touching() -> void:
	var place := Vector2(10, 0)
	var cases: Array = [
		[Vector2(2.5, 0), true, "a man touching him straight ahead"],
		[Vector2(-2.5, 0), false, "a man touching him from behind"],
		[Vector2(1.0, 2.5), false, "a man touching him beside the way"],
		[Vector2(3.5, 0), false, "a man ahead, not touching"],
	]
	var other := PackedInt32Array([0, 1])
	var gone := PackedByteArray([1, 1])
	for c in cases:
		var bodies := PackedVector2Array([Vector2.ZERO, c[0]])
		assert_eq(ExplicatioSettled.body_in_way(0, place, bodies, other, gone, 1.0, 1.0), c[1],
			c[2])
	var ahead := PackedVector2Array([Vector2.ZERO, Vector2(2.5, 0)])
	assert_false(ExplicatioSettled.body_in_way(0, place, ahead, PackedInt32Array([0, 0]), gone,
			1.0, 1.0), "nor a man of his own file, touching him straight ahead")
	assert_false(ExplicatioSettled.body_in_way(0, place, ahead, other, PackedByteArray([1, 0]),
			1.0, 1.0), "nor a man still on his own starting ground, who will go as his file opens")
	assert_false(ExplicatioSettled.body_in_way(0, place, PackedVector2Array([Vector2.ZERO]),
			PackedInt32Array([0]), PackedByteArray([1]), 1.0, 1.0), "nor himself")


## A man at rest whose body is pressed into his, ahead of him on his way, stands in his way however
## little he has gone from his ground, a man of the other half of his old file too; one that only
## touches him at two radii, one moving, one of his own file, and one behind him do not.
func test_a_body_pressed_into_his_in_his_way_holds_him_wherever_its_ground() -> void:
	var place := Vector2(10, 0)
	var other := PackedInt32Array([0, 1])
	var rest := PackedByteArray([1, 1])
	var cases: Array = [
		[Vector2(1.5, 0), rest, other, true, "a man at rest pressed into him straight ahead"],
		[Vector2(2.0, 0), rest, other, false, "a man at rest only touching him, two radii off"],
		[Vector2(1.5, 0), PackedByteArray([1, 0]), other, false, "a man pressed in but moving"],
		[Vector2(1.5, 0), rest, PackedInt32Array([6, 7]), true,
			"a man of the other half of his old file, pressed into him straight ahead"],
		[Vector2(1.5, 0), rest, PackedInt32Array([7, 7]), false, "a man of his own file"],
		[Vector2(-1.5, 0), rest, other, false, "a man pressed into him from behind"],
	]
	for c in cases:
		var bodies := PackedVector2Array([Vector2.ZERO, c[0]])
		assert_eq(ExplicatioSettled.pressed_in_way(0, place, bodies, c[2], c[1], 1.0), c[3], c[4])


## Rock holds a man from his place only when he stands against it (on or inside the rock grown by
## his radius, where the push-out leaves a body pressed on a face) and his place lies across the
## face nearest him and within its length: walking along a face he has no rock in his way, on the
## near side of the rock or the far side alike, nor sliding along it toward a place just past its
## corner, nor standing clear of it, even a step off the face or just off a corner; heading
## through it he has. A body on or inside the grown rock stands against it, whatever his way.
func test_rock_holds_a_man_only_with_his_place_across_the_face_he_is_against() -> void:
	var r: float = 4.5
	var rock: Array[Rect2] = [Rect2(100, 0, 50, 50).grow(r)]   # x 95.5 to 154.5, y -4.5 to 54.5
	var cases: Array = [
		[Vector2(95.5, 20), Vector2(95.5, 60), false, "on the near face, walking along it"],
		[Vector2(154.5, 20), Vector2(154.5, -20), false, "on the far face, walking along it"],
		[Vector2(95.5, 20), Vector2(130, 20), true, "on the near face, heading across it"],
		[Vector2(154.5, 20), Vector2(120, 20), true, "on the far face, heading across it"],
		[Vector2(95.5, 20), Vector2(60, 20), false, "on the near face, heading away from it"],
		[Vector2(50, 20), Vector2(130, 20), false, "far off, heading toward it"],
		[Vector2(95.5, 50), Vector2(110, 62), false, "near the corner, his place just past it"],
		[Vector2(95.5, 50), Vector2(110, 50), true, "near the corner, his place across the face"],
		[Vector2(154.5, 50), Vector2(140, 62), false, "the far face's corner, his place past it"],
		[Vector2(92.0, 20), Vector2(130, 20), false, "3.5 wu clear of the face, heading across it"],
		[Vector2(93.5, -6.5), Vector2(130, 20), false, "just off a corner, heading in diagonally"],
	]
	for c in cases:
		assert_eq(ExplicatioRock.in_way(c[0], c[1], rock), c[2], c[3])
	assert_true(ExplicatioRock.against(Vector2(95.5, 20), rock), "on the grown edge")
	assert_true(ExplicatioRock.against(Vector2(97.0, 20), rock), "pressed into it")
	assert_false(ExplicatioRock.against(Vector2(94.0, 20), rock), "a step clear of it")


## On a corner of the rock both faces are nearest him: walking along either face away from the
## corner, the rock is not in his way, whichever corner and whichever face; heading in across both,
## diagonally into the rock, it is.
func test_on_a_corner_the_rock_is_in_his_way_only_across_both_faces() -> void:
	var g := Rect2(100, 0, 50, 50).grow(4.5)   # x 95.5 to 154.5, y -4.5 to 54.5
	var rock: Array[Rect2] = [g]
	for corner in [g.position, Vector2(g.end.x, g.position.y), g.end, Vector2(g.position.x, g.end.y)]:
		var inward := Vector2(signf(g.get_center().x - corner.x), signf(g.get_center().y - corner.y))
		var along_x: Vector2 = corner + Vector2(inward.x * 20.0, 0)
		var along_y: Vector2 = corner + Vector2(0, inward.y * 20.0)
		assert_false(ExplicatioRock.in_way(corner, along_x, rock),
			"corner %s: walking along the face running across, the rock is clear" % str(corner))
		assert_false(ExplicatioRock.in_way(corner, along_y, rock),
			"corner %s: walking along the face running down, the rock is clear" % str(corner))
		assert_true(ExplicatioRock.in_way(corner, corner + inward * 20.0, rock),
			"corner %s: heading diagonally into the rock, it is in his way" % str(corner))


## A man of the other half of his own old file (the same old file, another new file) standing
## touching him straight ahead on his way, gone from his ground, holds him short as any other
## man does (Unit._explicatio_seen "blocked", ExplicatioSettled.body_in_way by new file): only
## the men of his own new file are the column he leads or trails.
func test_the_other_half_of_his_old_file_standing_in_his_way_holds_him() -> void:
	var u: Unit = await _stage()
	_battle.enqueue_file_double([u.uid], 1, UnitFormation.Anchor.CENTRE, HALF_FILE, OUTWARD,
			LENGTHEN, DuplicatioMarch.Reading.WALK, FILES_FIRST)
	for _t in range(5):
		await get_tree().physics_frame
	assert_true(u.explicatio_drill_active(), "precondition: the drill is under way")
	var n: int = u.soldiers
	var plan: Dictionary = UnitFormation.explicatio_follow_plan(u._sim_soldier_file,
			u._sim_soldier_rank, u._sim_soldier_role, u._explicatio_lane_split,
			u._explicatio_stand_file, u.file_pitch_wu(), u.rank_pitch_wu(), u._explicatio_inward)
	var points := PackedVector2Array()
	points.resize(n)
	points.fill(u._explicatio_stand_point)
	var own: PackedVector2Array = SoldierFollow.places(u._sim_soldier_pos.slice(0, n),
			u._sim_soldier_facing.slice(0, n), plan["leaders"], plan["offsets"], points,
			plan["guides"])
	var j: int = -1
	for i in range(n):
		if own[i].distance_to(u._sim_soldier_pos[i]) > 4.0 * Unit.REFORM_SETTLE_EPS:
			j = i
			break
	assert_gte(j, 0, "precondition: a man well off his place")
	var k: int = -1
	for i in range(n):
		if u._sim_soldier_file[i] >> 1 == u._sim_soldier_file[j] >> 1 \
				and u._sim_soldier_file[i] != u._sim_soldier_file[j]:
			k = i
			break
	assert_gte(k, 0, "precondition: a man of the other half of his old file")
	var r: float = u.soldier_body_radius()
	var way: Vector2 = (own[j] - u._sim_soldier_pos[j]).normalized()
	u._sim_soldier_pos[k] = u._sim_soldier_pos[j] + way * 1.9 * r   # touching, straight ahead
	u._explicatio_start[k] = u._sim_soldier_pos[k] - way * 4.0 * r   # gone from his ground
	u._explicatio_touched = PackedVector2Array()
	var seen_at: PackedVector2Array = u._sim_soldier_pos.slice(0, n)
	for i in range(n):
		if i != j and i != k:
			seen_at[i] += Vector2(0, 5)   # every other man moving; k stands
	u._explicatio_seen_at = seen_at
	assert_eq((u._explicatio_seen(n)["blocked"] as PackedByteArray)[j], 1,
		"the other half of his old file, standing in his way, holds him short")


## A man of another file who has gone from his ground and walks past in front of a man at rest
## is no stop: only one standing there, at rest (or held by rock), holds the man behind him short
## (Unit._explicatio_seen "blocked"). The same body, one tick moving and one at rest, read live.
func test_a_man_walking_past_in_front_of_him_does_not_hold_him() -> void:
	var u: Unit = await _stage()
	_battle.enqueue_file_double([u.uid], 1, UnitFormation.Anchor.CENTRE, HALF_FILE, OUTWARD,
			LENGTHEN, DuplicatioMarch.Reading.WALK, FILES_FIRST)
	for _t in range(5):
		await get_tree().physics_frame
	assert_true(u.explicatio_drill_active(), "precondition: the drill is under way")
	var n: int = u.soldiers
	var plan: Dictionary = UnitFormation.explicatio_follow_plan(u._sim_soldier_file,
			u._sim_soldier_rank, u._sim_soldier_role, u._explicatio_lane_split,
			u._explicatio_stand_file, u.file_pitch_wu(), u.rank_pitch_wu(), u._explicatio_inward)
	var points := PackedVector2Array()
	points.resize(n)
	points.fill(u._explicatio_stand_point)
	var own: PackedVector2Array = SoldierFollow.places(u._sim_soldier_pos.slice(0, n),
			u._sim_soldier_facing.slice(0, n), plan["leaders"], plan["offsets"], points,
			plan["guides"])
	var j: int = -1
	for i in range(n):
		if own[i].distance_to(u._sim_soldier_pos[i]) > 4.0 * Unit.REFORM_SETTLE_EPS:
			j = i
			break
	assert_gte(j, 0, "precondition: a man well off his place")
	var k: int = -1
	for i in range(n):
		if u._sim_soldier_file[i] >> 1 != u._sim_soldier_file[j] >> 1:
			k = i
			break
	var r: float = u.soldier_body_radius()
	var way: Vector2 = (own[j] - u._sim_soldier_pos[j]).normalized()
	u._sim_soldier_pos[k] = u._sim_soldier_pos[j] + way * 2.0 * r   # touching, straight ahead
	u._explicatio_start[k] = u._sim_soldier_pos[k] - way * 4.0 * r   # gone from his ground
	u._explicatio_touched = PackedVector2Array()
	var seen_at: PackedVector2Array = u._sim_soldier_pos.slice(0, n)
	for i in range(n):
		if i != j:
			seen_at[i] += Vector2(0, 5)   # every other man moving
	u._explicatio_seen_at = seen_at
	assert_eq((u._explicatio_seen(n)["blocked"] as PackedByteArray)[j], 0,
		"a man walking past in front of him is no stop")
	seen_at[k] = u._sim_soldier_pos[k]   # the same man, standing
	u._explicatio_seen_at = seen_at
	assert_eq((u._explicatio_seen(n)["blocked"] as PackedByteArray)[j], 1,
		"a man standing there holds him short")
	# Touching is two radii, no more: the same man standing half a wu clear of him is no stop.
	var touching: Vector2 = u._sim_soldier_pos[k]
	u._sim_soldier_pos[k] = u._sim_soldier_pos[j] + way * (2.0 * r + 0.5)
	u._explicatio_start[k] = u._sim_soldier_pos[k] - way * 4.0 * r
	seen_at[k] = u._sim_soldier_pos[k]
	u._explicatio_seen_at = seen_at
	assert_eq((u._explicatio_seen(n)["blocked"] as PackedByteArray)[j], 0,
		"standing half a wu clear of him, not touching, he does not hold him")
	u._sim_soldier_pos[k] = touching
	u._explicatio_start[k] = touching - way * 4.0 * r
	seen_at[k] = touching
	u._explicatio_seen_at = seen_at
	# Against rock, a man of another file still on his own ground stops him only standing still:
	# one sliding along the rock face in front of him is gone the next moment.
	var field: PathField = PathField.active
	var scratch := PathField.new(Rect2(0, 0, 2000, 2000))
	scratch.block_rect(Rect2(u._sim_soldier_pos[k] - Vector2(0.5, 0.5), Vector2(1, 1)))
	PathField.active = scratch
	u._explicatio_start[k] = u._sim_soldier_pos[k]   # never left his ground
	seen_at[k] = u._sim_soldier_pos[k] + Vector2(0, 5)   # sliding along the face
	u._explicatio_seen_at = seen_at
	var slid: int = (u._explicatio_seen(n)["blocked"] as PackedByteArray)[j]
	seen_at[k] = u._sim_soldier_pos[k]   # standing still against the rock
	u._explicatio_seen_at = seen_at
	var stood: int = (u._explicatio_seen(n)["blocked"] as PackedByteArray)[j]
	PathField.active = field
	assert_eq(slid, 0, "a man sliding along the rock face in front of him is no stop")
	assert_eq(stood, 1, "standing still against the rock there, he holds him short")
	# Another regiment holds him short only from the side of his way to his place: a body against
	# him there, while he stands at rest, pins him; the same body on his far flank, behind him on
	# his way, does not (Unit._explicatio_seen "pinned", ExplicatioTouch's offsets).
	u._sim_soldier_pos[k] = u._explicatio_start[k]   # the other file's man out of his way again
	var touched := PackedVector2Array()
	touched.resize(n)
	touched[j] = way * 2.0 * r
	u._explicatio_touched = touched
	assert_eq((u._explicatio_seen(n)["pinned"] as PackedByteArray)[j], 1,
		"another regiment's body on his way pins him")
	touched[j] = -way * 2.0 * r
	u._explicatio_touched = touched
	assert_eq((u._explicatio_seen(n)["pinned"] as PackedByteArray)[j], 0,
		"the same body on his far flank, behind him on his way, does not")


## A man still waiting in his unopened file follows the man ahead of him (his held place), but his
## touch is read along his way to his dealt place, the way his files-first readings pin him along
## (Unit.explicatio_dealt_places): a friend's body on his dealt way, sideways out of his file,
## touches him, and the same body on his held way, down his file, does not.
func test_a_waiting_mans_touch_is_read_along_his_dealt_way() -> void:
	var u: Unit = await _stage_pressed_by_a_friend()
	var friend: Unit = null
	for child in _battle._units.get_children():
		if child is Unit and child != u:
			friend = child
	var n: int = u.soldiers
	var dealt := PackedVector2Array()
	var held := PackedVector2Array()
	var w: int = -1   # a waiting man whose held way turns off his dealt one, once files open
	for _t in range(DRILL_TICKS):
		await get_tree().physics_frame
		if not u.explicatio_drill_active() or u._explicatio_waiting.size() != n:
			continue
		dealt = u.explicatio_dealt_places(n)
		held = u._explicatio_places
		for i in range(n):
			var dw: Vector2 = dealt[i] - u._sim_soldier_pos[i]
			var hw: Vector2 = held[i] - u._sim_soldier_pos[i]
			if w < 0 and u._explicatio_waiting[i] == 1 and dw.length() > 1.0 \
					and hw.length() > 1.0 and absf(dw.angle_to(hw)) > 0.1:
				w = i
		if w >= 0:
			break
	assert_gte(w, 0, "precondition: a waiting man whose held way turns off his dealt one")
	var reach: float = u.soldier_body_radius() + friend.soldier_body_radius()
	var at: Vector2 = u._sim_soldier_pos[w]
	var dw: Vector2 = (dealt[w] - at).normalized()
	var hw: Vector2 = (held[w] - at).normalized()
	# A body ahead on his dealt way and behind him on his held one: turned off the dealt way, away
	# from the held one, by a little under a right angle.
	var turn: float = (PI / 2.0 - absf(dw.angle_to(hw)) / 2.0) * -signf(dw.angle_to(hw))
	var d: Vector2 = dw.rotated(turn) * 0.9 * reach
	assert_true(d.dot(dw) > 0.0 and d.dot(hw) < 0.0, "precondition: ahead on one, behind on other")
	friend._sim_soldier_pos[0] = at + d
	ExplicatioTouch.read_all([u, friend])
	# Stored positions are 32-bit floats, so the offset read back differs from d by rounding.
	assert_almost_eq(u._explicatio_touch_now[w], d, Vector2(0.001, 0.001),
		"the body is read along his dealt way: it touches him")
	assert_eq(ExplicatioTouch.men(u, [u, friend], held)[w], Vector2.ZERO,
		"read along his held way it would not")


## A man still waiting in his unopened file stands on his held place there, and once released
## crosses to the place he is dealt, so the lane rule reads the dealt one: those are the lanes he
## walks across. Through a files-first alternate-rank drill opening inward, whose waiting men's
## held and dealt places lie either side of other files' lanes, the room the follow plan gives
## each man (Unit._explicatio_rooms, from Unit._refresh_explicatio_follow) is on every tick the
## room the lane rule gives him read off the dealt places (Unit._explicatio_lane_rooms), and on
## some tick it is not the room read off the held places: there a man of an interval waits for a
## waiting man still to cross his lane.
func test_the_lane_rule_reads_a_waiting_mans_dealt_place() -> void:
	var u: Unit = await _stage()
	_battle.enqueue_file_double([u.uid], 1, UnitFormation.Anchor.CENTRE, ALTERNATE_RANK,
			UnitFormation.ExplicatioSide.INWARD, LENGTHEN, DuplicatioMarch.Reading.WALK, FILES_FIRST)
	var n: int = u.soldiers
	var read: int = 0       # ticks the follow plan was read with men waiting
	var off_dealt: int = 0  # of those, ticks its rooms were not the rooms read off the dealt places
	var differ: int = 0     # of those, ticks the dealt and held places give different rooms
	for _t in range(DRILL_TICKS):
		await get_tree().physics_frame
		if not u.explicatio_drill_active():
			break
		# Read the plan afresh from where the men stand now, so the places below are read off the
		# same bodies (a read; only the advance moves the drill on).
		u._explicatio_follow_frame = -1
		if not u._refresh_explicatio_follow(n) or u._explicatio_waiting.count(1) == 0:
			continue
		read += 1
		var rooms: PackedFloat32Array = u._explicatio_rooms
		var dealt: PackedFloat32Array = u._explicatio_lane_rooms(n, u.explicatio_dealt_places(n))
		var held: PackedFloat32Array = u._explicatio_lane_rooms(n, u._explicatio_places)
		if rooms != dealt:
			off_dealt += 1
		if dealt != held:
			differ += 1
	gut.p("ticks read %d, off the dealt places %d, dealt and held differ %d"
			% [read, off_dealt, differ])
	assert_gt(read, 0, "precondition: the plan was read with men waiting")
	assert_gt(differ, 0, "precondition: on some tick the held places would give other rooms")
	assert_eq(off_dealt, 0, "the room each man has is read off the dealt places")


## Two men facing each other are not each the man ahead of the other: a man is ahead of another
## only when each is behind the other by his own facing too, so they cannot wait on each other and
## hold the drill for ever. The man facing the front still waits on his leader.
func test_two_men_cannot_wait_on_each_other() -> void:
	var files := PackedInt32Array([0, 0, 0])
	var ranks := PackedInt32Array([0, 1, 2])
	var roles := PackedByteArray([0, 0, 0])
	var bodies := PackedVector2Array([Vector2(0, 0), Vector2(0, -9), Vector2(0, -18)])
	var facings := PackedVector2Array([Vector2(0, 1), Vector2(0, -1), Vector2(0, 1)])
	var plan: Dictionary = UnitFormation.explicatio_follow_plan(files, ranks, roles, 0, 0, 9.0,
			9.0)
	var held: Dictionary = ExplicatioOpening.hold_unopened(plan, files, ranks, bodies, facings,
			0, false, PackedByteArray([1, 1, 1]), {}, PackedByteArray(), 9.0, 9.0)
	assert_eq(held["waiting"], PackedByteArray([0, 0, 1]),
		"the man faced about sees nobody ahead; the man behind him waits on the leader")
	assert_eq((held["leaders"] as PackedInt32Array)[2], 0,
		"on the leader: the man faced about is not the man ahead of him")


## A man jostled across his file for a tick sees nobody ahead and does not wait, but he has not
## stepped out: faced to the front again, in his line, he waits again. Only standing off his
## leader's line once he has gone marks him out of his file for good.
func test_a_man_jostled_across_his_file_is_not_out_of_it() -> void:
	var f: Dictionary = _two_old_files()
	var facings: PackedVector2Array = (f["facings"] as PackedVector2Array).duplicate()
	facings[5] = Vector2(1, 0)   # old file 1's epistates faces east, across his file
	f["facings"] = facings
	var held: Dictionary = _hold(f, f["bodies"], PackedByteArray([1, 1, 1, 1, 1, 1, 1, 1]))
	assert_eq((held["waiting"] as PackedByteArray)[5], 0, "faced across, he sees nobody ahead")
	assert_eq((held["released"] as PackedByteArray)[5], 0, "but he has not stepped out")
	f["facings"] = _two_old_files()["facings"]
	held = _hold(f, f["bodies"], PackedByteArray([1, 1, 1, 1, 1, 1, 1, 1]), {}, held["released"])
	assert_eq((held["waiting"] as PackedByteArray)[5], 1, "faced front again, he waits")
	# Jostled across his file and trailing well off his leader's line, his leader not yet gone: he
	# sees nobody ahead, but he has not stepped out either.
	var off: PackedVector2Array = (f["bodies"] as PackedVector2Array).duplicate()
	off[5] += Vector2(6.0, 0.0)
	f["facings"] = facings
	held = _hold(f, off, PackedByteArray([1, 1, 1, 1, 1, 1, 1, 1]))
	assert_eq((held["waiting"] as PackedByteArray)[5], 0, "faced across, off his line: nobody ahead")
	assert_eq((held["released"] as PackedByteArray)[5], 0, "nor has he stepped out, not having gone")
	f["facings"] = _two_old_files()["facings"]
	var bodies: PackedVector2Array = (f["bodies"] as PackedVector2Array).duplicate()
	bodies[5] += Vector2(6.0, 0.0)   # gone, the leader held off his place, out of his line
	held = _hold(f, bodies, PackedByteArray([1, 1, 1, 1, 1, 1, 1, 1]), _seen(8, [], [4]))
	assert_eq((held["released"] as PackedByteArray)[5], 1, "he has stepped out")
	held = _hold(f, f["bodies"], PackedByteArray([1, 1, 1, 1, 1, 1, 1, 1]), {}, held["released"])
	assert_eq((held["waiting"] as PackedByteArray)[5], 0, "and never waits again")


## Live, files first, alternate rank: in every old file the last man moves off some ticks after the
## man right behind its leader, not on the same tick, since each man moves off only once he sees
## the man ahead of him settle and pass the word back, or step out.
func test_the_rear_of_a_file_moves_off_after_its_front() -> void:
	var u: Unit = await _stage()
	_battle.enqueue_file_double([u.uid], 1, UnitFormation.Anchor.CENTRE, ALTERNATE_RANK,
			OUTWARD, LENGTHEN, DuplicatioMarch.Reading.WALK, FILES_FIRST)
	var forward: Vector2 = u.facing
	var columns: Dictionary = {}   # old file -> its men, front to rear, as they stand at the start
	for i in range(u.soldiers):
		var k: int = u._sim_soldier_file[i] >> 1
		if not columns.has(k):
			columns[k] = []
		columns[k].append(i)
	var first: Dictionary = {}   # old file -> the man right behind its leader
	var last: Dictionary = {}    # old file -> its rear man
	for k in columns:
		var men: Array = columns[k]
		men.sort_custom(func(a: int, b: int) -> bool:
			return u._sim_soldier_pos[a].dot(forward) > u._sim_soldier_pos[b].dot(forward))
		if men.size() > 2:
			first[k] = men[1]
			last[k] = men[men.size() - 1]
	var gone := PackedInt32Array()
	gone.resize(u.soldiers)
	gone.fill(-1)
	var waited := PackedByteArray()
	waited.resize(u.soldiers)
	for t in range(DRILL_TICKS):
		await get_tree().physics_frame
		if not u.explicatio_drill_active():
			break
		if u._explicatio_waiting.size() != u.soldiers:
			continue
		for i in range(u.soldiers):
			if u._explicatio_waiting[i] == 1:
				waited[i] = 1
			elif waited[i] == 1 and gone[i] < 0:
				gone[i] = t
	var later: int = 0
	for k in last:
		if waited[first[k]] == 0:
			continue
		assert_gte(gone[first[k]], 0, "old file %d: the man behind the leader moved off" % k)
		assert_gt(gone[last[k]], gone[first[k]],
			"old file %d: its rear man moved off after the man behind its leader" % k)
		later += 1
	assert_gt(later, 0, "precondition: files whose men waited")


## Live, files first, alternate rank: a man who has stepped out of his old file never waits in it
## again. The test keeps its own record of who has stepped out
## (Unit._explicatio_released as it was each tick), closed up by hand when a man falls, so a reap
## that left the drill's own flags out of step could not hide a man waiting again. With `kill_after`
## men out, a man still waiting is killed then (SoldierMelee.reap).
func _assert_nobody_waits_again(kill_after: int) -> void:
	var u: Unit = await _stage()
	_battle.enqueue_file_double([u.uid], 1, UnitFormation.Anchor.CENTRE, ALTERNATE_RANK,
			OUTWARD, LENGTHEN, DuplicatioMarch.Reading.WALK, FILES_FIRST)
	var out := PackedByteArray()
	out.resize(u.soldiers)
	var again: int = 0
	var killed: bool = kill_after < 0
	for _t in range(DRILL_TICKS):
		await get_tree().physics_frame
		if not u.explicatio_drill_active():
			break
		if u._explicatio_waiting.size() != u.soldiers or out.size() != u.soldiers:
			continue
		for i in range(u.soldiers):
			if u._explicatio_waiting[i] == 1:
				if out[i] == 1:
					again += 1
			if u._explicatio_released.size() == u.soldiers and u._explicatio_released[i] == 1:
				out[i] = 1
		if not killed and out.count(1) >= kill_after:
			var victim: int = u._explicatio_waiting.find(1)
			u._sim_soldier_hp[victim] = 0.0
			SoldierMelee.reap(u, null)
			out.remove_at(victim)
			killed = true
			assert_eq(u._explicatio_released.size(), u.soldiers, "the flags close up with the men")
	assert_gt(out.count(1), 0, "precondition: men stepped out of their files")
	assert_true(killed, "precondition: the man was killed while men waited")
	assert_eq(again, 0, "no man who had stepped out of his file waited in it again")
	assert_false(u.explicatio_drill_active(), "the drill ended")


func test_no_man_waits_again_once_he_has_left_his_file() -> void:
	await _assert_nobody_waits_again(-1)


func test_a_casualty_after_men_have_stepped_out_brings_none_of_them_back() -> void:
	await _assert_nobody_waits_again(20)


## A snapshot taken files first while men wait in their old files restores a drill that plays on
## exactly as before: who waits and who follows on every tick, the tick it ends (if it does), and
## where every man stands after. What the men behind remember of each man's body, where he stood
## when the drill began and on the last tick, rides the snapshot, and so do the release flags: the
## snapshot is taken on a tick when each decides the next (_run_until_standing_and_waiting).
func test_a_files_first_drill_with_men_waiting_plays_on_alike_after_a_restore() -> void:
	await _assert_plays_on_alike("seen")


func test_a_files_first_drill_with_men_out_plays_on_alike_after_a_restore() -> void:
	await _assert_plays_on_alike("flags")


func _assert_plays_on_alike(want: String) -> void:
	var u: Unit = null
	if want == "seen":
		u = await _stage_against_rock()
	else:
		u = await _stage_alternate_rank()
	await _run_until_standing_and_waiting(u, want)
	assert_gt(u._explicatio_waiting.count(1), 0, "precondition: men wait in their files")
	var snap: Dictionary = u.to_snapshot_dict()
	var first: Dictionary = await _play_out(u)
	u.apply_snapshot_dict(snap)
	var again: Dictionary = await _play_out(u)
	assert_eq(again["ended"], first["ended"], "the drill ends on the same tick, or goes on alike")
	var unlike: int = -1
	for t in range(mini(first["waiting"].size(), again["waiting"].size())):
		if first["waiting"][t] != again["waiting"][t] \
				or first["following"][t] != again["following"][t]:
			unlike = t
			break
	assert_eq(unlike, -1, "the same men wait and follow on every tick")
	var worst: float = 0.0
	for i in range(u.soldiers):
		worst = maxf(worst, first["pos"][i].distance_to(u._sim_soldier_pos[i]))
	assert_lt(worst, 0.001, "every man stands where he stood the first time (%.4f wu off)" % worst)


## A centred files-first alternate-rank drill under way.
func _stage_alternate_rank() -> Unit:
	var u: Unit = await _stage()
	_battle.enqueue_file_double([u.uid], 1, UnitFormation.Anchor.CENTRE, ALTERNATE_RANK,
			OUTWARD, LENGTHEN, DuplicatioMarch.Reading.WALK, FILES_FIRST)
	return u


## A centred files-first half-file drill under way 24 wu short of the field's hill, so the rock
## holds file leaders short of their places and the men behind them see them held there
## (test_explicatio_drill.gd's terrain drill, staged at its BY_THE_ROCK): what the men remember of
## where each man stood decides who goes.
func _stage_against_rock() -> Unit:
	var u: Unit = await _stage(Vector2(1150.0 - 24.0 - 4.0 * 36.0, FRONT_ON_THE_HILL_Y), 1948,
			SPEARMEN, ROCK_FILES, [FAR_HILL])
	_battle.enqueue_file_double([u.uid], 1, UnitFormation.Anchor.CENTRE, HALF_FILE,
			OUTWARD, LENGTHEN, DuplicatioMarch.Reading.WALK, FILES_FIRST)
	return u


## Run `u`'s files-first drill until the snapshot it would take carries state the next tick
## needs: `want` "seen", men whose memory of the men ahead decides whether they wait
## (_memory_matters); "flags", men whose release flags decide it (_release_flags_matter).
func _run_until_standing_and_waiting(u: Unit, want: String) -> void:
	for _t in range(DRILL_TICKS):
		await get_tree().physics_frame
		if (want == "seen" and _memory_matters(u)) \
				or (want == "flags" and _release_flags_matter(u)):
			return
	fail_test("precondition: no tick on which the %s decide the next" % want)


## Whether reading `u`'s files-first hold now without what the men remember of the men ahead,
## where each stood when the drill began and on the last tick, would set other men waiting: then a
## restore that lost it would play on otherwise.
func _memory_matters(u: Unit) -> bool:
	if not u.explicatio_drill_active() or u._explicatio_waiting.size() != u.soldiers:
		return false
	var with: PackedByteArray = _hold_now(u, u._explicatio_released)["waiting"]
	var start: PackedVector2Array = u._explicatio_start
	var last: PackedVector2Array = u._explicatio_seen_at
	var word: PackedByteArray = u._explicatio_word_passed
	u._explicatio_start = PackedVector2Array()
	u._explicatio_seen_at = PackedVector2Array()
	u._explicatio_word_passed = PackedByteArray()
	var without: PackedByteArray = _hold_now(u, u._explicatio_released)["waiting"]
	u._explicatio_start = start
	u._explicatio_seen_at = last
	u._explicatio_word_passed = word
	return with != without


## `u`'s files-first hold read now, from where its men stand, with `released`.
func _hold_now(u: Unit, released: PackedByteArray) -> Dictionary:
	var n: int = u.soldiers
	var plan: Dictionary = UnitFormation.explicatio_follow_plan(u._sim_soldier_file,
			u._sim_soldier_rank, u._sim_soldier_role, u._explicatio_lane_split,
			u._explicatio_stand_file, u.file_pitch_wu(), u.rank_pitch_wu(), u._explicatio_inward)
	return ExplicatioOpening.hold_unopened(plan, u._sim_soldier_file, u._sim_soldier_rank,
			u._sim_soldier_pos.slice(0, n), u._sim_soldier_facing.slice(0, n),
			u._explicatio_lane_split, u._explicatio_inward, u._explicatio_following,
			_seen_now(u, n), released, u.file_pitch_wu(), u.rank_pitch_wu())


## What `u`'s first `n` men show now, with the word each passed on the last tick.
func _seen_now(u: Unit, n: int) -> Dictionary:
	var seen: Dictionary = u._explicatio_seen(n)
	seen["word"] = u._explicatio_word_passed
	return seen


## Whether reading `u`'s files-first hold now without its release flags would set men waiting
## whom the flags keep out of their files: then a restore that lost them would play on otherwise.
func _release_flags_matter(u: Unit) -> bool:
	if u._explicatio_released.count(1) == 0 or not u.explicatio_drill_active():
		return false
	var bare: Dictionary = _hold_now(u, PackedByteArray())
	return (bare["waiting"] as PackedByteArray).count(1) > u._explicatio_waiting.count(1)


## A man killed while what the men remember of the men ahead decides who waits: reap closes that
## memory up with the men (SoldierMelee.reap), each man keeping where he stood when the drill began
## and on the last tick, whether he had passed the word back, and whether he was pressed.
func test_a_casualty_keeps_last_ticks_standing_lined_up() -> void:
	var u: Unit = await _stage_against_rock()
	await _run_until_standing_and_waiting(u, "seen")
	var start: PackedVector2Array = u._explicatio_start.duplicate()
	var last: PackedVector2Array = u._explicatio_seen_at.duplicate()
	var word: PackedByteArray = u._explicatio_word_passed.duplicate()
	assert_eq(u._explicatio_touched.size(), u.soldiers, "precondition: one press flag for each man")
	# A different touch for each man, so a reap that closed up the wrong entry would show: with no
	# other regiment on the field every man's touch would read zero and any entry would do.
	for i in range(u.soldiers):
		u._explicatio_touched[i] = Vector2(float(i + 1), 1.0)
	var pressed: PackedVector2Array = u._explicatio_touched.duplicate()
	assert_eq(start.size(), u.soldiers, "precondition: the memory lines up with the men")
	u._sim_soldier_hp[0] = 0.0   # the first man stored falls
	SoldierMelee.reap(u, null)
	start.remove_at(0)
	last.remove_at(0)
	word.remove_at(0)
	pressed.remove_at(0)
	assert_eq(u._explicatio_start, start, "where each man stood when the drill began closes up")
	assert_eq(u._explicatio_seen_at, last, "and where each stood on the last tick")
	assert_eq(u._explicatio_word_passed, word, "and who had passed the word back")
	assert_eq(u._explicatio_touched, pressed, "and who was pressed")


## Walk `u`'s drill to its end, or DRILL_TICKS (`fewer` under coverage), recording who waits and who follows on every
## tick, then 30 ticks more; return them, the tick it ended (-1 if it did not) and where each man
## stood.
func _play_out(u: Unit, fewer: int = 600) -> Dictionary:
	var out := {"waiting": [], "following": [], "ended": -1}
	for t in range(CoverageLength.ticks(DRILL_TICKS, fewer)):
		await get_tree().physics_frame
		if not u.explicatio_drill_active():
			out["ended"] = t
			break
		out["waiting"].append(u._explicatio_waiting.duplicate())
		out["following"].append(u._explicatio_following.duplicate())
	for _t in range(30):
		await get_tree().physics_frame
	out["pos"] = u._sim_soldier_pos.duplicate()
	return out


## A casualty closes up each file's ranks (SoldierMelee.reap, UnitFormation.drop_rank_assignment),
## so a man's rank in his new file no longer says who stood ahead of him. The man ahead is read
## from where the men stand: with the epistates of old file 0 fallen and the ranks closed up, the
## man behind him follows the file leader, and the interval man behind that man follows him; a
## plan whose flags do not line up holds nobody.
func test_a_man_whose_man_ahead_fell_follows_the_next_man_ahead() -> void:
	# Old file 0 of six, alternate rank: A0 A2 A4 stay (file 0), A1 A3 A5 go (file 1). A1 has
	# fallen: file 1's ranks closed up, so A3 is its rank 0 and A5 its rank 1.
	var files := PackedInt32Array([0, 0, 0, 1, 1])        # A0 A2 A4 A3 A5
	var ranks := PackedInt32Array([0, 1, 2, 0, 1])
	var roles := PackedByteArray([0, 0, 0, 2, 0])
	var bodies := PackedVector2Array([Vector2(0, 0), Vector2(0, -18), Vector2(0, -36),
			Vector2(0, -27), Vector2(0, -45)])
	var facings := PackedVector2Array()
	for _i in range(5):
		facings.append(Vector2(0, 1))
	var plan: Dictionary = UnitFormation.explicatio_follow_plan(files, ranks, roles, 0, 0, 9.0,
			9.0)
	var held: Dictionary = ExplicatioOpening.hold_unopened(plan.duplicate(true), files, ranks,
			bodies, facings, 0, false, PackedByteArray([1, 1, 1, 1, 1]), {}, PackedByteArray(),
			9.0, 9.0)
	var leaders: PackedInt32Array = held["leaders"]
	assert_eq(held["waiting"], PackedByteArray([0, 1, 1, 1, 1]), "every man behind A0 waits")
	assert_eq(leaders[1], 0, "A2 follows A0, the man now ahead of him")
	assert_eq(leaders[3], 1, "A3 follows A2, not the other way round")
	assert_eq(leaders[2], 3, "A4 follows A3")
	assert_eq(leaders[4], 2, "and A5 follows A4")
	var unlined: Dictionary = ExplicatioOpening.hold_unopened(plan.duplicate(true), files, ranks,
			bodies, facings, 0, false, PackedByteArray([1]), {}, PackedByteArray(), 9.0, 9.0)
	assert_eq(unlined["waiting"], PackedByteArray([0, 0, 0, 0, 0]),
		"flags that do not line up hold nobody")


# --- The reading rides the order, the replay, the snapshot and the demo ----------


func test_the_reading_rides_the_order_the_replay_and_the_demo() -> void:
	assert_eq(Order.new_file_double(1).explicatio_opening, TOGETHER, "together by default")
	var o: Order = Order.new_file_double(1, HALF_FILE, OUTWARD, LENGTHEN, FILES_FIRST)
	assert_eq(Order.from_dict(o.to_dict()).explicatio_opening, FILES_FIRST,
		"the order carries it through to_dict and back")
	assert_eq(Order.from_dict({"type": Order.Type.FRONTAGE}).explicatio_opening, TOGETHER,
		"an order saved before the reading is together")
	var entry: Dictionary = Replay.ReplayOrderEntryRef.build(5, [1], Vector2.ZERO, -4, 0, 0, 18,
			INF, 0, 0.0, -1, 0, 0, -1, -1, 0, HALF_FILE, 0, 0, 0, 0, FILES_FIRST)
	assert_eq(entry["explicatio_opening"], FILES_FIRST, "the replay entry names it")
	var plain: Dictionary = Replay.ReplayOrderEntryRef.build(5, [1], Vector2.ZERO, -4, 0, 0, 18,
			INF, 0, 0.0, -1, 0, 0, -1, -1, 0, HALF_FILE)
	assert_false(plain.has("explicatio_opening"), "and leaves the default out")
	assert_eq(DemoExplicatio.parse({"opening": "files_first"})["opening"], FILES_FIRST,
		"a demo names it")
	assert_eq(DemoExplicatio.parse({})["opening"], TOGETHER, "together by default")
	assert_true(DemoExplicatio.parse({"opening": "later"}).has("error"),
		"a reading that does not exist")
	assert_eq(ExplicatioChoice.summary(HALF_FILE, OUTWARD, LENGTHEN, FILES_FIRST),
		"half-file, outward, lengthen, files first", "the HUD words it")


func test_the_reading_rides_the_live_order_and_a_snapshot() -> void:
	var u: Unit = await _stage()
	_battle.enqueue_file_double([u.uid], 1, UnitFormation.Anchor.CENTRE, ALTERNATE_RANK,
			OUTWARD, LENGTHEN, DuplicatioMarch.Reading.WALK, FILES_FIRST)
	var cmd: Dictionary = _battle._pending_orders.back()
	assert_eq(int(cmd["explicatio_opening"]), FILES_FIRST, "the recorded order names it")
	assert_eq(u._explicatio_opening, FILES_FIRST, "the drill under way reads it")
	var snap: Dictionary = u.to_snapshot_dict()
	u._explicatio_opening = TOGETHER
	u.apply_snapshot_dict(snap)
	assert_eq(u._explicatio_opening, FILES_FIRST, "a snapshot carries it")


# --- Live ---------------------------------------------------------------------------


## Files first, each file of the alternate-rank drill opens out with its men still in it and only
## then does its epistates step in beside the leader, so no file leader gets a fortieth of a rank
## pitch ahead. The column leaders come up into line within a quarter of a rank pitch, the bound
## every other reading keeps. The men wait in their files on the way, and the drill ends with the
## files doubled and nobody closer than a body radius to another man. (In close order, together,
## each epistates pressed his leader forward, an eighth of the 9 wu pitch; the drill is done in
## open order, where he comes up with room, so there is no such press to compare against.) So the
## same drill is walked together first, to show the walk tells the two readings apart: together,
## most men step out of their old files while those files still open out across the front; files
## first, most wait until theirs has opened.
# TODO(#1989): a man coming up into line with way on across his front still overshoots it.
func test_files_first_keeps_the_alternate_rank_file_leaders_on_their_line() -> void:
	for anchor in CoverageLength.cases([UnitFormation.Anchor.CENTRE, UnitFormation.Anchor.RIGHT], [1]):
		var together: Dictionary = await _walk(await _stage(), ALTERNATE_RANK, anchor, TOGETHER)
		await _free_battle()
		assert_gt(together["out_opening"], 0.5 * together["out"],
				"precondition, anchor %d: together, %d of %d men stepped out as their files opened"
				% [anchor, together["out_opening"], together["out"]])
		var u: Unit = await _stage()
		var walk: Dictionary = await _walk(u, ALTERNATE_RANK, anchor, FILES_FIRST)
		assert_lt(walk["out_opening"], 0.5 * walk["out"],
				"anchor %d: files first, %d of %d men stepped out as their files opened"
				% [anchor, walk["out_opening"], walk["out"]])
		assert_gte(walk["ended"], 0, "anchor %d: the drill ended" % anchor)
		assert_lte(walk["jump"], Unit.REFORM_SETTLE_EPS,
				"anchor %d: no man's target moved more than %.3f wu as it ended" % [anchor, walk["jump"]])
		assert_eq(UnitFormation.frontage(u), 18, "the explicatio doubled 9 files to 18")
		assert_gt(walk["held"], 0, "anchor %d: men waited in their files" % anchor)
		assert_lt(walk["leaders_ahead"], 0.025 * u.rank_pitch_wu(),
			"anchor %d: a file leader went %.2f wu ahead" % [anchor, walk["leaders_ahead"]])
		assert_lt(walk["ahead"], 0.25 * u.rank_pitch_wu(),
			"anchor %d: the front went %.2f wu ahead" % [anchor, walk["ahead"]])
		assert_gt(walk["behind"], -0.25 * u.rank_pitch_wu(),
			"anchor %d: the front fell %.2f wu back" % [anchor, -walk["behind"]])
		assert_gte(walk["closest"], u.soldier_body_radius(),
			"anchor %d: the nearest two men came within %.2f wu" % [anchor, walk["closest"]])
		await _free_battle()


## A man killed mid-drill files first, the epistates of an old file still waiting to open: the
## ranks close up behind him, and every man still waiting goes on following the man actually
## ahead of him in his old file, never a man behind him, so nobody has to pass through his file.
## The drill ends with nobody closer than a body radius to another man.
func test_files_first_with_a_man_killed_mid_drill_follows_the_man_actually_ahead() -> void:
	var u: Unit = await _stage()
	_battle.enqueue_file_double([u.uid], 1, UnitFormation.Anchor.CENTRE, ALTERNATE_RANK,
			OUTWARD, LENGTHEN, DuplicatioMarch.Reading.WALK, FILES_FIRST)
	await get_tree().physics_frame
	var victim: int = -1
	for i in range(u.soldiers):
		if u._explicatio_waiting.size() == u.soldiers and u._explicatio_waiting[i] == 1 \
				and u._sim_soldier_rank[i] == 0:
			victim = i   # an interval's first man, still in his old file behind its leader
			break
	assert_gte(victim, 0, "precondition: an epistates waits in his old file")
	u._sim_soldier_hp[victim] = 0.0
	SoldierMelee.reap(u, null)
	var forward: Vector2 = u.facing
	var checked: int = 0
	var behind: int = 0
	var closest: float = INF
	var ended: int = -1
	var places := PackedVector2Array()
	for t in range(DRILL_TICKS):
		places = u._explicatio_places.duplicate()
		await get_tree().physics_frame
		if not u.explicatio_drill_active():
			ended = t
			break
		for i in range(u.soldiers):
			if u._explicatio_waiting.size() != u.soldiers or u._explicatio_waiting[i] == 0:
				continue
			checked += 1
			var j: int = u._explicatio_leaders[i]
			if u._sim_soldier_pos[j].dot(forward) <= u._sim_soldier_pos[i].dot(forward):
				behind += 1
		if t % 4 == 0:
			closest = minf(closest, _nearest_pair(u._sim_soldier_pos))
	assert_gt(checked, 0, "precondition: men waited after the casualty")
	assert_eq(behind, 0, "no waiting man followed a man behind him")
	assert_gte(ended, 0, "the drill ended")
	var jump: float = _jump(u, places)
	assert_lte(jump, Unit.REFORM_SETTLE_EPS,
			"no man's target moved more than %.3f wu as it ended" % jump)
	assert_gte(closest, u.soldier_body_radius(), "the nearest two men came within %.2f wu" % closest)


## Files first, with a friendly block standing where the west wing opens and pressing its men: a
## man held short of his place by the press, not his file's leader, is held there by what he
## feels, settles, and passes the word back, so the men behind him go on: every file opens, though
## the drill goes on while the press holds him short. Who was pressed on the last tick rides a
## snapshot: taken while a man waits on a man pressed, the restored battle (both blocks) plays on
## alike.
func test_files_first_a_man_pressed_short_lets_the_men_behind_him_go() -> void:
	var u: Unit = await _stage_pressed_by_a_friend()
	var waited_on_pressed: int = 0
	var snap: Dictionary = {}
	for _t in range(DRILL_TICKS):
		await get_tree().physics_frame
		if not u.explicatio_drill_active():
			break
		var n: int = _waiting_on_a_pressed_man(u)
		waited_on_pressed += n
		if n > 0:
			for other in _battle._units.get_children():
				if other is Unit:
					snap[other] = (other as Unit).to_snapshot_dict()
			break
	assert_gt(waited_on_pressed, 0, "precondition: men waited on a man of their file pressed")
	# The pressed file opens after some 760 ticks, and the drill ends after some 940.
	var first: Dictionary = await _play_out(u, 1200)
	var opened: bool = false
	for waiting in first["waiting"]:
		opened = opened or (waiting as PackedByteArray).count(1) == 0
	assert_true(opened, "every man who waited went on, the file behind the pressed man too")
	for other in snap:
		(other as Unit).apply_snapshot_dict(snap[other])
	var again: Dictionary = await _play_out(u, 1200)
	assert_eq(again["ended"], first["ended"], "restored, it ends on the same tick or goes on alike")
	assert_eq(again["waiting"], first["waiting"], "with the same men waiting on every tick")


## What `u`'s files-first drill keeps from tick to tick: only the advance writes it
## (Unit._advance_explicatio_drill).
func _kept(u: Unit) -> Array:
	return [u._explicatio_released.duplicate(), u._explicatio_word_passed.duplicate(),
			u._explicatio_seen_at.duplicate(), u._explicatio_touched.duplicate(),
			u._explicatio_following.duplicate(), u._explicatio_start.duplicate()]


## The plan `u` read this tick, files first: who waits, and who steps out and passes the word.
func _read(u: Unit) -> Array:
	return [u._explicatio_waiting.duplicate(), u._explicatio_released_now.duplicate(),
			u._explicatio_word_now.duplicate(), u._explicatio_places.duplicate()]


## Reading the slots with no battle tick (a paused preview, a demo dump, a read after a restore)
## moves no drill on: what the drill keeps from tick to tick stays as the last battle tick left it,
## however many physics frames pass and however often the slots are read. The battle's soldier
## tick is disconnected and its processing held, so the frames pass with no tick, as when paused.
func test_reading_the_slots_with_no_battle_tick_moves_no_drill_on() -> void:
	var u: Unit = await _stage_against_rock()
	var word_seen: bool = false
	for _t in range(DRILL_TICKS):
		await get_tree().physics_frame
		if u._explicatio_word_passed.count(1) > 0 and u._explicatio_waiting.count(1) > 0:
			word_seen = true
			break
	assert_true(word_seen, "precondition: the word is going back with men still waiting")
	_battle.set_physics_process(false)
	get_tree().physics_frame.disconnect(_battle._on_soldier_tick)
	var kept: Array = _kept(u)
	var snap: Dictionary = u.to_snapshot_dict()
	for _f in range(4):
		await get_tree().physics_frame
		u.formation_slots(u.soldiers)
		u.soldier_world_slots(u.soldiers)
	assert_eq(_kept(u), kept, "frames with no tick, the slots read each frame: nothing moves on")
	u.apply_snapshot_dict(snap)
	for _f in range(4):
		u.soldier_world_slots(u.soldiers)
		await get_tree().physics_frame
		u.formation_slots(u.soldiers)
	assert_eq(_kept(u), kept, "restored and read before the next tick: nothing moves on")
	get_tree().physics_frame.connect(_battle._on_soldier_tick)
	_battle.set_physics_process(true)


## A read of the plan after the battle step in the same frame (a casualty changes the count, or an
## observer reads afresh) writes nothing the drill keeps, and reads from what the advance kept, so
## it reads the next tick's plan: the step on the next frame, before anything has moved, reads the
## same, who waits, who steps out, the word and every place.
func test_a_read_after_the_step_reads_what_the_next_tick_reads() -> void:
	var u: Unit = await _stage_against_rock()
	var moving: int = 0
	var compared: int = 0
	var unlike: int = 0
	var ahead: Array = []
	for _t in range(CoverageLength.ticks(DRILL_TICKS, 600)):
		await get_tree().physics_frame
		if not u.explicatio_drill_active() or u._explicatio_places.size() != u.soldiers:
			break
		if not ahead.is_empty():
			compared += 1
			if _read(u) != ahead:
				unlike += 1
		if (u._explicatio_rest(u.soldiers)).count(0) > 0:
			moving += 1
		var kept: Array = _kept(u)
		u._explicatio_follow_frame = -1
		if not u._refresh_explicatio_follow(u.soldiers):
			break
		assert_eq(_kept(u), kept, "a second read in the frame keeps nothing")
		ahead = _read(u)
	assert_gt(moving, 0, "precondition: men were seen moving")
	assert_gt(compared, 100, "precondition: the drill ran on")
	assert_eq(unlike, 0, "the read after the step is the next tick's read")


## A man still waiting in his unopened old file settles nothing: his file holds him, so neither a
## rock face or another regiment's body against him (pinned), nor a man of another file in his
## way (blocked), nor standing on his place with the word, settles him and passes the word to the
## man behind (ExplicatioSettled.men "waiting"). The same man out of his file settles on each.
func test_a_man_waiting_in_his_file_settles_nothing() -> void:
	var leaders := PackedInt32Array([SoldierFollow.STAND, 0])
	var head := PackedByteArray([1, 0])
	var zeros := PackedByteArray([0, 0])
	var him := PackedByteArray([0, 1])
	var rest := PackedByteArray([1, 1])
	var cases: Array = [
		[{"at_rest": zeros, "placed": zeros, "pinned": him, "blocked": zeros, "word": zeros},
				"pinned"],
		[{"at_rest": rest, "placed": zeros, "pinned": zeros, "blocked": him, "word": zeros},
				"blocked by a man of another file standing in his way"],
		[{"at_rest": rest, "placed": him, "pinned": zeros, "blocked": zeros,
				"word": PackedByteArray([1, 0])}, "on his place with the word"],
	]
	for c in cases:
		var seen: Dictionary = (c[0] as Dictionary).merged({"moved": zeros})
		assert_eq(ExplicatioSettled.men(leaders, head, seen, 2)[1], 1, "out of his file: " + c[1])
		seen["waiting"] = him
		assert_eq(ExplicatioSettled.men(leaders, head, seen, 2)[1], 0, "waiting in it: " + c[1])


## Rock pins a man only while, however he jostles on it, he gets no nearer his place: his own
## progress since the last tick (Unit._explicatio_seen "pinned"). One sliding along the face toward
## a place across it gets nearer, and is not held; the same man standing there is.
func test_rock_pins_a_man_only_while_he_gets_no_nearer_his_place() -> void:
	var u: Unit = await _stage()
	_battle.enqueue_file_double([u.uid], 1, UnitFormation.Anchor.CENTRE, HALF_FILE, OUTWARD,
			LENGTHEN, DuplicatioMarch.Reading.WALK, FILES_FIRST)
	for _t in range(5):
		await get_tree().physics_frame
	var n: int = u.soldiers
	var own: PackedVector2Array = u.explicatio_dealt_places(n)
	var j: int = -1
	for i in range(n):
		if own[i].distance_to(u._sim_soldier_pos[i]) > 4.0 * Unit.REFORM_SETTLE_EPS:
			j = i
			break
	assert_gte(j, 0, "precondition: a man well off his place")
	var r: float = u.soldier_body_radius()
	var at: Vector2 = u._sim_soldier_pos[j]
	var way: Vector2 = (own[j] - at).normalized()
	# A rock whose grown face runs through him, square across his way's main axis, reaching past
	# his place and far to either side of it.
	var axis := Vector2(signf(way.x), 0) if absf(way.x) >= absf(way.y) else Vector2(0, signf(way.y))
	var side := Vector2(absf(axis.y), absf(axis.x))
	var far: float = (own[j] - at).dot(axis)
	var block := Rect2(at + axis * (r - 0.01) - side * 200.0, Vector2.ZERO).expand(
			at + axis * (far + 50.0) + side * 200.0)
	var field: PathField = PathField.active
	var scratch := PathField.new(Rect2(-2000, -2000, 6000, 6000))
	scratch.block_rect(block)
	PathField.active = scratch
	var seen_at: PackedVector2Array = u._sim_soldier_pos.slice(0, n)
	seen_at[j] = at - way * 2.0   # 2 wu further from his place on the last tick
	u._explicatio_seen_at = seen_at
	var slid: int = (u._explicatio_seen(n)["pinned"] as PackedByteArray)[j]
	seen_at[j] = at   # no nearer
	u._explicatio_seen_at = seen_at
	var stood: int = (u._explicatio_seen(n)["pinned"] as PackedByteArray)[j]
	u._explicatio_seen_at = PackedVector2Array()
	var unseen: int = (u._explicatio_seen(n)["pinned"] as PackedByteArray)[j]
	PathField.active = field
	assert_true(ExplicatioRock.in_way(at, own[j], scratch.grown_block_rects(r)),
		"precondition: the rock lies across his way, against him")
	assert_eq(slid, 0, "getting nearer his place along the face, he is not pinned")
	assert_eq(stood, 1, "no nearer it, against the rock across his way, he is")
	assert_eq(unseen, 0, "with no reading of the last tick, nobody is pinned by the rock")


## A centred files-first half-file drill under way with a friendly block standing where its west
## wing opens, pressing its men (test_explicatio_drill.gd's crowded drill).
func _stage_pressed_by_a_friend() -> Unit:
	Replay.forced_seed = 1948
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.scenario = [
		{"team": 0, "type": "Spearmen", "x": SPAWN.x, "y": SPAWN.y, "count": SPEARMEN,
				"facing": [0, 1], "formation": Unit.FORMATION_LOOSE},
		# 110 wu at the 9 wu close pitch, times 4 for the 36 wu open pitch.
		{"team": 0, "type": "Spearmen", "x": SPAWN.x - 4.0 * 110.0, "y": SPAWN.y,
				"count": SPEARMEN, "facing": [0, 1], "formation": Unit.FORMATION_LOOSE}]
	add_child(_battle)
	for _i in range(40):
		await get_tree().physics_frame
	var u: Unit = null
	for child in _battle._units.get_children():
		if child is Unit and (child as Unit).position.distance_to(SPAWN) < 50.0:
			u = child
	_battle.enqueue_file_double([u.uid], 1, UnitFormation.Anchor.CENTRE, HALF_FILE, OUTWARD,
			LENGTHEN, DuplicatioMarch.Reading.WALK, FILES_FIRST)
	return u


## How many men of `u` wait on a man of their file, not its leader, whom another regiment
## pressed on the last tick.
func _waiting_on_a_pressed_man(u: Unit) -> int:
	var n: int = 0
	if u._explicatio_waiting.size() != u.soldiers or u._explicatio_touched.size() != u.soldiers:
		return n
	for i in range(u.soldiers):
		var a: int = u._explicatio_leaders[i]
		if u._explicatio_waiting[i] == 1 and a >= 0 and u._sim_soldier_rank[a] > 0 \
				and u._explicatio_touched[a] != Vector2.ZERO:
			n += 1
	return n


## Files first, a block whose east flank stands 1.5 wu clear of the rock, its intervals opening
## toward the middle: the rock stops the leaders of the east files within a body radius of where
## they began, so they never count as gone from their ground. The rock in a man's way holds him
## however little he has moved, and a man of another file who has gone and stands in his way does
## too, so every file still opens: within the walk no man is left waiting in his file. At the 9 wu
## close pitch the block stood at x 1108 (1108 + 4 x 9 = 1144, its east file, a body radius and
## 1.5 wu short of the rock at 1150); in open order its east file stands 4 x 36 = 144 wu out, so
## the block stands at 1144 - 144 = 1000, its front rank on the hill's flank (FRONT_ON_THE_HILL_Y).
# TODO(#2102): when restaged at 140 men the deal still gave three interval leaders one place,
# with no file waiting for good behind them; neither that nor the issue's 36 men is re-measured.
func test_files_first_leaders_the_rock_stops_at_once_still_let_their_files_go() -> void:
	var u: Unit = await _stage(Vector2(1108.0 + 4.0 * 9.0 - 4.0 * 36.0, FRONT_ON_THE_HILL_Y), 1948,
			SPEARMEN, ROCK_FILES, [FAR_HILL])
	var r: float = u.soldier_body_radius()
	var east: int = 0
	for i in range(u.soldiers):
		if u._sim_soldier_pos[i].x > u._sim_soldier_pos[east].x:
			east = i
	assert_not_null(PathField.active, "precondition: the field has its rock")
	assert_true(PathField.active.is_blocked(u._sim_soldier_pos[east] + Vector2(r, 0), r),
		"precondition: the east flank stands within a body radius of the rock")
	_battle.enqueue_file_double([u.uid], 1, UnitFormation.Anchor.CENTRE, HALF_FILE,
			UnitFormation.ExplicatioSide.INWARD, LENGTHEN, DuplicatioMarch.Reading.WALK,
			FILES_FIRST)
	await get_tree().physics_frame
	var start: PackedVector2Array = u._explicatio_start.duplicate()
	var waited: int = 0
	var left: int = -1
	for t in range(DRILL_TICKS):
		await get_tree().physics_frame
		var now: int = u._explicatio_waiting.count(1) if u.explicatio_drill_active() else 0
		waited = maxi(waited, now)
		if now == 0 and waited > 0:
			left = t
			break
	assert_gt(waited, 0, "precondition: men waited in their files")
	# File leaders, not the guide's, the rock stopped off their places within a body radius of
	# their ground.
	var stuck: int = 0
	var places: PackedVector2Array = u._explicatio_places
	for i in range(u.soldiers if places.size() == u.soldiers else 0):
		if u._sim_soldier_rank[i] == 0 and u._sim_soldier_file[i] != u._explicatio_stand_file \
				and start.size() == u.soldiers and u._sim_soldier_pos[i].distance_to(start[i]) <= r \
				and u._sim_soldier_pos[i].distance_to(places[i]) > Unit.REFORM_SETTLE_EPS:
			stuck += 1
	assert_gt(stuck, 0, "precondition: a file leader stopped within a body radius of his ground")
	assert_gte(left, 0, "every man who waited in his file has gone on")


## Together, the default, nobody waits in his old file.
func test_together_holds_nobody_in_his_file() -> void:
	var u: Unit = await _stage()
	var walk: Dictionary = await _walk(u, ALTERNATE_RANK, UnitFormation.Anchor.CENTRE, TOGETHER)
	assert_gte(walk["ended"], 0, "the drill ended")
	assert_lte(walk["jump"], Unit.REFORM_SETTLE_EPS,
			"no man's target moved more than %.3f wu as it ended" % walk["jump"])
	assert_eq(walk["held"], 0, "nobody waited in his file")


## Files first, the half-file drill opens its files with their rear halves in them and still ends
## with the front on its line.
func test_files_first_half_file_ends_with_the_front_on_its_line() -> void:
	var u: Unit = await _stage()
	var walk: Dictionary = await _walk(u, HALF_FILE, UnitFormation.Anchor.CENTRE, FILES_FIRST)
	assert_gte(walk["ended"], 0, "the drill ended")
	assert_lte(walk["jump"], Unit.REFORM_SETTLE_EPS,
			"no man's target moved more than %.3f wu as it ended" % walk["jump"])
	assert_gt(walk["held"], 0, "men waited in their files")
	assert_lt(walk["ahead"], 0.25 * u.rank_pitch_wu(), "the front went %.2f wu ahead"
			% walk["ahead"])
	assert_gte(walk["closest"], u.soldier_body_radius(),
		"the nearest two men came within %.2f wu" % walk["closest"])


## A man within one tick's step of his place has come to it, though a comrade or a place that moves
## with his leader keeps him from standing dead still there: he reads as stopped, so the men behind
## him get the word. Not at rest, for his body does move; and one a hair farther off is still coming.
func test_a_man_jostled_on_his_own_place_has_come_to_it() -> void:
	var u: Unit = await _stage()
	_battle.enqueue_file_double([u.uid], 1, UnitFormation.Anchor.CENTRE, HALF_FILE, OUTWARD,
			LENGTHEN, DuplicatioMarch.Reading.WALK, FILES_FIRST)
	await get_tree().physics_frame
	var n: int = u.soldiers
	var own: PackedVector2Array = u.explicatio_dealt_places(n)
	var step: float = u.walk_speed / float(Engine.physics_ticks_per_second)
	var j: int = n - 1
	u._explicatio_touched = PackedVector2Array()
	for far: float in [0.5, 0.99, 1.01, 2.0]:
		var place: Vector2 = u._sim_soldier_pos[j] + Vector2(far * step, 0)
		own[j] = place
		var seen_at: PackedVector2Array = u._sim_soldier_pos.slice(0, n)
		seen_at[j] += Vector2(0, 0.04)   # he moved 2.4 wu/s since the last tick
		u._explicatio_seen_at = seen_at
		var seen: Dictionary = u._explicatio_seen(n, own)
		assert_eq((seen["at_rest"] as PackedByteArray)[j], 0, "precondition: he is not at rest")
		assert_eq((seen["stopped"] as PackedByteArray)[j], 1 if far < 1.0 else 0,
				"%.2f of a step from his place" % far)
