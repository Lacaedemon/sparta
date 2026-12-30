extends "res://test/helpers/explicatio_drill_case.gd"
## The explicatio drill (test_explicatio_drill.gd) of a block that is pressed or held off its places, by a
## friend, by rock or by its own men, and how the drill ends. A script of its own, so that neither fills a
## coverage shard by itself.


## A friendly block standing where the right wing opens out crowds the drill: the men it presses
## off their places stay in the drill, and the drill goes on while it stands there. On main a man
## the press held stopped following for good and the drill ended with him short. The friend stands
## FRIEND_OFF west, where the wing opens.
func test_a_drill_crowded_by_a_friendly_block_stays_in_it() -> void:
	var units: Array = await _stage_crowded()
	var u: Unit = units[0]
	_battle.enqueue_file_double([u.uid], 1)
	assert_true(u.explicatio_drill_active(), "precondition: the widen is the drill")
	assert_eq(UnitFormation.frontage(u), 18, "precondition: widened to the 18 files FRIEND_OFF reads")
	var walk: Dictionary = await _walk(u, CoverageLength.ticks(2 * DRILL_TICKS, 1600))
	assert_gt(walk["pressed"], 0, "precondition: the friend pressed men of the drill")
	assert_eq(walk["ended"], -1, "the drill goes on while it stands there")
	assert_gt(u._explicatio_following.count(1), 0, "with men still following")


## A block widened beside the field's hill (Battle.TERRAIN's block patch at x 1150), with a second hill
## to its west, has no ground for its east files to open on: their men stay in them, and the block stays
## in the drill, its front on its line and nobody crowded (TERRAIN_FELL, TERRAIN_CLOSEST). The grid is
## never laid on men still in their files, so nobody presses on for a slot on the rock and the block
## never walks back after them.
func test_a_drill_held_off_its_places_by_terrain_stays_in_it() -> void:
	await _held_by_terrain(ExplicatioOpening.Reading.TOGETHER)


## The same block widened files first: the files that have the ground open and their men go on, and the
## block stays in the drill likewise.
func test_a_files_first_drill_held_off_its_places_by_terrain_stays_in_it() -> void:
	await _held_by_terrain(ExplicatioOpening.Reading.FILES_FIRST)


## The block held short by the rock, freed of it (the field's block terrain lifted), goes
## on to its places and the drill ends, laying the grid where the men already stand: no man's
## target moves further than the reform settle distance as it ends, and nobody ends short.
func test_a_block_freed_from_the_rock_ends_its_drill_as_a_readout() -> void:
	var units: Array = await _stage([_by_the_rock()], [FAR_HILL])
	var u: Unit = units[0]
	_battle.enqueue_file_double([u.uid], 1)
	await _run(600)
	assert_true(u.explicatio_drill_active(), "precondition: the rock holds the drill")
	var field: PathField = PathField.active
	PathField.active = null
	var walk: Dictionary = await _walk(u, 2 * DRILL_TICKS)
	PathField.active = field
	assert_gte(walk["ended"], 0, "freed, the drill ended")
	assert_eq(walk["short"], 0, "with nobody short of his place")
	assert_lte(walk["jump"], Unit.REFORM_SETTLE_EPS,
			"no man's target moved more than %.3f wu as it ended" % walk["jump"])


## Widen the SPEARMEN at BY_THE_ROCK, 24 wu short of the field's hill, by `opening`, walk it twice
## DRILL_TICKS, and assert it is still under way with some files unopened, the front within
## TERRAIN_FELL of its line, no two men nearer than TERRAIN_CLOSEST, and nobody on the rock.
func _held_by_terrain(opening: int) -> void:
	var units: Array = await _stage([_by_the_rock()], [FAR_HILL])
	var u: Unit = units[0]
	_battle.enqueue_file_double([u.uid], 1, UnitFormation.Anchor.CENTRE, HALF_FILE,
			UnitFormation.ExplicatioSide.OUTWARD, UnitFormation.ExplicatioGround.LENGTHEN,
			DuplicatioMarch.Reading.WALK, opening)
	assert_true(u.explicatio_drill_active(), "precondition: the widen is the drill")
	assert_eq(DemoState.explicatio_following(u), SPEARMEN, "the dump counts every man following")
	var walk: Dictionary = await _walk(u, CoverageLength.ticks(2 * DRILL_TICKS, 2400))
	assert_eq(walk["ended"], -1, "the drill is still under way")
	var short: int = 0
	for i in range(u.soldiers):
		if u._sim_soldier_pos[i].distance_to(u._explicatio_places[i]) > Unit.REFORM_SETTLE_EPS:
			short += 1
	assert_eq(short, 0, "with nobody pressed short of his place")
	var apart: float = INF
	for i in range(u.soldiers):
		for k in range(i):
			apart = minf(apart, u._sim_soldier_pos[i].distance_to(u._sim_soldier_pos[k]))
	assert_gt(apart, 0.9 * u.file_pitch_wu(), "nor nearer a comrade than open order")
	assert_gt(walk["last_waiting"], 0, "the men by the rock stay in their files")
	assert_lt(walk["last_waiting"], SPEARMEN / 2, "and most of the block has opened")
	if opening == ExplicatioOpening.Reading.FILES_FIRST:
		assert_gt(walk["waited"], walk["last_waiting"], "the others waited and went on")
	assert_lte(-walk["behind"], TERRAIN_FELL, "the front fell %.2f wu back" % -walk["behind"])
	assert_gte(walk["closest"], TERRAIN_CLOSEST, "the nearest two men came %.2f wu apart"
			% walk["closest"])
	# The rock is the hill's patch, x 1150 to 1400 and y 380 to 580. The open block's rear ranks
	# stand north of it (BY_THE_ROCK), where a man may go east of x 1150 without standing on it,
	# so it is the patch itself, not its west edge, that nobody may stand on.
	var rock := Rect2()
	for patch in _battle.TERRAIN:
		if patch["kind"] == "block":
			rock = patch["rect"]
	assert_eq(rock, Rect2(1150, 380, 250, 200), "precondition: the field's hill is the rock")
	var on_rock: int = 0
	var into_rock: int = 0
	var r: float = u.soldier_body_radius()
	for p in u._sim_soldier_pos:
		if rock.has_point(p):
			on_rock += 1
		var nearest := Vector2(clampf(p.x, rock.position.x, rock.end.x),
				clampf(p.y, rock.position.y, rock.end.y))
		if p.distance_to(nearest) < r:
			into_rock += 1
	assert_eq(on_rock, 0, "nobody stands on the rock")
	assert_eq(into_rock, 0, "nor does any man's body reach into it: at most he touches it")
	gut.p("opening %d: following %d, short %d, fell %.4f, closest %.4f" % [opening,
			u._explicatio_following.count(1), short, -walk["behind"], walk["closest"]])


## A drill ended from outside with men short of their places (one file's men still following,
## 40 wu back) lays the grid on every man where he stands, as main does
## (explicatio_grid_position): no rule picks the men it sits on.
func test_the_drill_ends_with_the_grid_on_every_man() -> void:
	var units: Array = await _stage([_spearmen()])
	var u: Unit = units[0]
	_battle.enqueue_file_double([u.uid], 1)
	assert_true(u.explicatio_drill_active(), "precondition: the widen is the drill")
	assert_true(u._refresh_explicatio_follow(u.soldiers), "precondition: a plan this tick")
	var file: int = u._sim_soldier_file[0]
	for i in range(u.soldiers):
		if u._sim_soldier_file[i] == file:
			u._sim_soldier_pos[i] -= u.facing * 40.0
		else:
			u._explicatio_following[i] = 0   # every other man has taken his place
	assert_gt(u._explicatio_following.count(1), 1, "precondition: the file's men still follow")
	var on_all: Vector2 = u.explicatio_grid_position()
	u._end_explicatio_drill()
	assert_almost_eq(u.position, on_all, Vector2(0.01, 0.01), "the grid is laid on every man")
	assert_gt(_short(u), 1, "and the file's men stand short of their slots")


## A friendly block standing where the drilling block's west wing opens presses its men off their
## places: each stays in the drill while it presses him. Marched off, it leaves them room, they go
## on to their places, and the drill ends with nobody short, the grid laid where every man already
## stands: no man's target moves further than the reform settle distance as it ends. A press by
## another regiment used to stop a man following for good. (A friendly block on the march passes
## through a drilling block without pressing it, so the friend stands, then goes.)
func test_a_friendly_block_that_presses_and_goes_leaves_nobody_short() -> void:
	var units: Array = await _stage_crowded()
	var u: Unit = units[0]
	var friend: Unit = units[1]
	_battle.enqueue_file_double([u.uid], 1)
	assert_eq(UnitFormation.frontage(u), 18, "precondition: widened to the 18 files FRIEND_OFF reads")
	var walk: Dictionary = await _walk(u, FRIEND_STANDS)
	assert_gt(walk["pressed"], 0, "precondition: the friend pressed men of the drill")
	assert_eq(walk["ended"], -1, "precondition: the drill went on while it pressed")
	_battle._apply_order_cmd({"units": [friend.uid], "x": SPAWN.x - 500.0, "y": SPAWN.y,
			"target": -1})
	var rest: Dictionary = await _walk(u, 2 * DRILL_TICKS)
	assert_gte(rest["ended"], 0, "the drill ended")
	assert_eq(rest["short"], 0, "nobody ended short of his place")
	assert_lte(rest["jump"], Unit.REFORM_SETTLE_EPS,
			"no man's target moved more than %.2f wu as it ended" % rest["jump"])


## The end of the drill is only a readout: it ends once every man stands on his place, so the grid
## laid on the men where they stand moves no man's target further than the reform settle distance,
## in the half-file and the alternate-rank drills, centred and held on a flank.
func test_the_drill_ends_only_as_a_readout() -> void:
	for drill in [HALF_FILE, ALTERNATE_RANK]:
		for anchor in [UnitFormation.Anchor.CENTRE, UnitFormation.Anchor.RIGHT]:
			var units: Array = await _stage([_spearmen()])
			var u: Unit = units[0]
			_battle.enqueue_file_double([u.uid], 1, anchor, drill)
			var walk: Dictionary = await _walk(u, 2 * DRILL_TICKS)
			assert_gte(walk["ended"], 0, "drill %d anchor %d: the drill ended" % [drill, anchor])
			assert_lte(walk["jump"], Unit.REFORM_SETTLE_EPS,
					"drill %d anchor %d: no man's target moved more than %.3f wu as it ended"
					% [drill, anchor, walk["jump"]])
			await _free_battle()


## A snapshot taken against the rock, men held short of their places, restores a drill that plays
## on exactly as before: what each man showed on the last tick (where he stood, the press) rides
## the snapshot, so the same men follow on every tick and every man stands where he stood.
func test_a_drill_held_short_plays_on_alike_after_a_restore() -> void:
	var units: Array = await _stage([_by_the_rock()], [FAR_HILL])
	var u: Unit = units[0]
	_battle.enqueue_file_double([u.uid], 1)
	await _run(300)
	assert_true(u.explicatio_drill_active(), "precondition: the drill is under way")
	var snap: Dictionary = u.to_snapshot_dict()
	var first: Dictionary = await _play_out(u)
	u.apply_snapshot_dict(snap)
	var again: Dictionary = await _play_out(u)
	assert_eq(again["following"], first["following"], "the same men follow on every tick")
	var worst: float = 0.0
	for i in range(u.soldiers):
		worst = maxf(worst, first["pos"][i].distance_to(u._sim_soldier_pos[i]))
	assert_lt(worst, 0.001, "every man stands where he stood the first time (%.4f wu off)" % worst)


## Walk `u`'s drill 400 ticks, recording who follows on every tick; return that and where each
## man then stands.
func _play_out(u: Unit) -> Dictionary:
	var out := {"following": []}
	for _t in range(400):
		await get_tree().physics_frame
		out["following"].append(u._explicatio_following.duplicate())
	out["pos"] = u._sim_soldier_pos.duplicate()
	return out


## A man killed while the rock holds men short leaves every per-man array of the drill lined up
## with the men left, where each stood on the last tick and whether he was pressed closed up with
## them, and the drill plays on.
func test_a_casualty_while_men_are_held_keeps_the_drill_lined_up() -> void:
	var units: Array = await _stage([_by_the_rock()], [FAR_HILL])
	var u: Unit = units[0]
	_battle.enqueue_file_double([u.uid], 1)
	await _run(300)
	assert_true(u.explicatio_drill_active(), "precondition: the drill is under way")
	var victim: int = u._explicatio_following.find(1)
	var seen: PackedVector2Array = u._explicatio_seen_at.duplicate()
	assert_eq(u._explicatio_touched.size(), u.soldiers, "precondition: one touch for each man")
	# A different touch for each man, so a reap that closed up the wrong entry would show: alone on
	# the field every man's touch reads zero and any entry would do.
	for i in range(u.soldiers):
		u._explicatio_touched[i] = Vector2(float(i + 1), 1.0)
	var pressed: PackedVector2Array = u._explicatio_touched.duplicate()
	u._sim_soldier_hp[victim] = 0.0
	SoldierMelee.reap(u, null)
	assert_eq(u.soldiers, SPEARMEN - 1, "precondition: a man fell")
	seen.remove_at(victim)
	pressed.remove_at(victim)
	assert_eq(u._explicatio_seen_at, seen, "where each stood on the last tick closes up")
	assert_eq(u._explicatio_touched, pressed, "and whether he was pressed")
	await get_tree().physics_frame
	assert_eq(u._explicatio_following.size(), u.soldiers, "one following flag for each man left")
	assert_eq(u._explicatio_seen_at.size(), u.soldiers, "one place seen for each man left")
	await _run(200)
	assert_true(u.explicatio_drill_active(), "the drill plays on")


## A block widened 400 or 440 ticks into a duplicatio: men still walking from the duplicatio jostle
## men of their own block who are still following, and nobody ends the drill short of his place. A
## man held for a tick by the jostle stands only while it holds him, so it does not keep him off
## his place. The drill is done in open order (CloseOrderDrill), so the block is staged standing
## open (_spearmen), alone; it was the file-doubling clip's block (the default army's Spearmen on
## seed 12345), whose army stands too close for one block to stand open beside the others. The
## gaps were 100 and 110 ticks at the 9 wu close pitch, and the men walk 4 times as far at the
## 36 wu open pitch, so 400 and 440.
func test_men_jostled_by_their_own_block_do_not_take_their_places_short() -> void:
	for gap in [400, 440]:
		var units: Array = await _stage([_spearmen()])
		var u: Unit = units[0]
		_battle.enqueue_file_double([u.uid], -1)
		await _run(gap)
		assert_false(u._reform_bodies_settled(),
				"precondition, gap %d: men still walk from the duplicatio" % gap)
		_battle.enqueue_file_double([u.uid], 1)
		assert_true(u.explicatio_drill_active(), "precondition, gap %d: the widen is the drill" % gap)
		var walk: Dictionary = await _walk(u, 2 * DRILL_TICKS)
		assert_gte(walk["ended"], 0, "gap %d: the drill ended" % gap)
		assert_eq(walk["short"], 0, "gap %d: nobody ended short of his place" % gap)
		await _free_battle()
