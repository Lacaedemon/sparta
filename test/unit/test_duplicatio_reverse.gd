extends GutTest
## The duplicatio as the explicatio in reverse (DuplicatioDrill): a block whose files an
## explicatio dealt halves its front by sending the men who went up the intervals back to the
## stations they left (Asclepiodotus 10.20, Aelian 29.3). The front rank holds its line, the men
## of each interval fall back down it and step in behind the man they will follow, and nobody
## walks to a slot. Men who have changed places since go back with the places they hold. A block with
## no explicatio to undo keeps the lateral deal.

const CoverageLength = preload("res://test/helpers/coverage_length.gd")
const SPAWN := Vector2(500, 300)
const SPEARMEN := 140
## The drill is done in open order (CloseOrderDrill), so the block stands in it from spawn
## ("formation" in _stage). Its pitch is 36 wu, 4 x the 9 wu close pitch the old limit of 1200 was
## set at, and every walk in the drill is a whole number of pitches: 4 x 1200 = 4800.
const DRILL_TICKS := 4800
const HALF_FILE := UnitFormation.ExplicatioDrill.HALF_FILE
const ALTERNATE_RANK := UnitFormation.ExplicatioDrill.ALTERNATE_RANK
const CENTRE := UnitFormation.Anchor.CENTRE
const OUTWARD := UnitFormation.ExplicatioSide.OUTWARD
const LENGTHEN := UnitFormation.ExplicatioGround.LENGTHEN
const SAME_GROUND := UnitFormation.ExplicatioGround.SAME_GROUND
const DrillFields = preload("res://test/helpers/drill_fields_copy.gd")

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


func _stage(count: int = SPEARMEN) -> Unit:
	Replay.forced_seed = 1966
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.scenario = [{"team": 0, "type": "Spearmen", "x": SPAWN.x, "y": SPAWN.y,
			"count": count, "facing": [0, 1], "formation": Unit.FORMATION_LOOSE}]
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


## Run the drill under way to its end, or `ticks` ticks; the tick it ended, -1 if it did not.
func _settle(u: Unit, ticks: int = DRILL_TICKS) -> int:
	for t in range(ticks):
		await get_tree().physics_frame
		if not u.explicatio_drill_active():
			return t
	return -1


## Each man's rank: the held ranks, or his order among the earlier men of his file.
func _ranks(u: Unit) -> PackedInt32Array:
	if u._sim_soldier_rank.size() == u.soldiers:
		return u._sim_soldier_rank.duplicate()
	var seen: Dictionary = {}
	var out := PackedInt32Array()
	for i in range(u.soldiers):
		var f: int = u._sim_soldier_file[i]
		out.append(int(seen.get(f, 0)))
		seen[f] = int(seen.get(f, 0)) + 1
	return out


## The block's bodies' extent across its front.
func _width(u: Unit) -> float:
	var right: Vector2 = SoldierFollow.right_of(u.facing.normalized())
	var lo: float = INF
	var hi: float = -INF
	for p in u._sim_soldier_pos:
		lo = minf(lo, p.dot(right))
		hi = maxf(hi, p.dot(right))
	return hi - lo


func _front(u: Unit) -> float:
	var best: float = -INF
	for p in u._sim_soldier_pos:
		best = maxf(best, p.dot(u.facing))
	return best


# --- The deal back -----------------------------------------------------------------------


## The deal back of either drill's deal is the block it was dealt from: every man returns to his
## old file and rank, and the men of the intervals are the ones who return.
func test_the_deal_back_undoes_each_drill() -> void:
	var files := PackedInt32Array()
	var ranks := PackedInt32Array()
	for k in range(4):
		for r in range(7):
			files.append(k)
			ranks.append(r)
	for drill in [HALF_FILE, ALTERNATE_RANK]:
		for split in [0, 2, 4]:
			var dealt: Dictionary = UnitFormation.explicatio_assignment(files, ranks, 4, split, drill)
			var back: Dictionary = DuplicatioDrill.reverse_assignment(dealt["files"],
					dealt["ranks"], dealt["roles"], 4, split, false)
			assert_eq(back["files"], files, "drill %d split %d: the old files" % [drill, split])
			assert_eq(back["ranks"], ranks, "drill %d split %d: the old ranks" % [drill, split])
			assert_eq(back["drill"], drill, "drill %d: read off the roles" % drill)
			var returning: PackedByteArray = back["returning"]
			for i in range(files.size()):
				var stays: bool = UnitFormation.explicatio_file_stays(
						(dealt["files"] as PackedInt32Array)[i], split)
				assert_eq(returning[i], 0 if stays else 1, "drill %d: man %d returns" % [drill, i])


## A file a casualty has shortened still deals back into one unbroken file.
func test_the_deal_back_closes_a_shortened_file() -> void:
	# Old file 0's interval opens on its right (split 0): file 0 stays, file 1 is its interval.
	var files := PackedInt32Array([0, 0, 0, 1])
	var ranks := PackedInt32Array([0, 1, 2, 0])
	var roles := PackedByteArray([0, 0, 0, UnitFormation.SoldierRole.EPISTATES])
	var back: Dictionary = DuplicatioDrill.reverse_assignment(files, ranks, roles, 1, 0, false)
	assert_eq(back["ranks"], PackedInt32Array([0, 2, 3, 1]), "alternate: the file and interval interleave")
	roles[3] = UnitFormation.SoldierRole.HEMILOCHITES
	back = DuplicatioDrill.reverse_assignment(files, ranks, roles, 1, 0, false)
	assert_eq(back["ranks"], PackedInt32Array([0, 1, 2, 3]), "half-file: the interval falls in behind")


## Only an explicatio's own deal is undone: no man with a role, a role off the head of an
## interval, a role in a file that stayed, or a file out of range is not one.
func test_the_deal_back_refuses_what_no_explicatio_dealt() -> void:
	var files := PackedInt32Array([0, 1, 1])
	var ranks := PackedInt32Array([0, 0, 1])
	var hemi: int = UnitFormation.SoldierRole.HEMILOCHITES
	for case in [[PackedByteArray([0, 0, 0]), files, "no roles"],
			[PackedByteArray([0, 0, hemi]), files, "a role off the head"],
			[PackedByteArray([hemi, 0, 0]), files, "a role in a file that stayed"],
			[PackedByteArray([0, hemi, 0]), PackedInt32Array([0, 1, 2]), "a file out of range"]]:
		var back: Dictionary = DuplicatioDrill.reverse_assignment(case[1], ranks, case[0], 1, 0,
				false)
		assert_true(back.is_empty(), case[2])
	assert_true(DuplicatioDrill.reverse_assignment(PackedInt32Array(), PackedInt32Array(),
			PackedByteArray(), 1, 0, false).is_empty(), "no men")
	assert_eq(Unit.nearest_led_file({}, 3), -1, "no leader, no file")
	assert_eq(Unit.nearest_led_file({2: 0, 4: 1}, 3), 2, "the lower of a tie")


## Every file closes on the file that stands: its leader holds his ground, each other leader
## follows the next one toward it a file pitch across, and every man behind follows the man
## ahead of him a rank pitch behind.
func test_the_follow_plan_closes_on_the_file_that_stands() -> void:
	var files := PackedInt32Array([0, 1, 2, 2, 0])
	var ranks := PackedInt32Array([0, 0, 0, 1, 2])
	var plan: Dictionary = DuplicatioDrill.follow_plan(files, ranks, 1, 9.0, 8.0)
	assert_eq(plan["leaders"], PackedInt32Array([1, SoldierFollow.STAND, 1, 2, 0]), "leaders")
	assert_eq(plan["offsets"][0], Vector2(-9.0, 0.0), "left of the guide's file")
	assert_eq(plan["offsets"][2], Vector2(9.0, 0.0), "right of it")
	assert_eq(plan["offsets"][4], Vector2(0.0, 16.0), "two ranks behind past a gap")
	assert_eq(plan["guides"], PackedInt32Array([1, SoldierFollow.STAND, 1,
			SoldierFollow.NOT_FOLLOWING, SoldierFollow.NOT_FOLLOWING]), "leaders dress on the guide")


# --- Live --------------------------------------------------------------------------------


## B then N: the men who went up go back, the files close, and the block stands as it stood.
## The front rank holds its line, no man of the files that stayed steps forward, the men of each
## interval keep their order as they fall back, and nobody comes within a body radius of another.
func test_the_duplicatio_undoes_the_explicatio() -> void:
	for drill in [HALF_FILE, ALTERNATE_RANK]:
		var u: Unit = await _stage()
		var start_files: PackedInt32Array = u._sim_soldier_file.duplicate()
		var width0: float = u.file_pitch_wu() * 8.0
		_battle.enqueue_file_double([u.uid], 1, CENTRE, drill)
		assert_gte(await _settle(u), 0, "drill %d: precondition: the explicatio ended" % drill)
		var front0: float = _front(u)
		var stayed0: PackedVector2Array = u._sim_soldier_pos.duplicate()
		# Each man of an interval and the man ahead of him in it, as the explicatio left them.
		var dealt_at: Dictionary = {}
		for i in range(u.soldiers):
			dealt_at[Vector2i(u._sim_soldier_file[i], u._sim_soldier_rank[i])] = i
		var ahead := PackedInt32Array()
		for i in range(u.soldiers):
			ahead.append(int(dealt_at.get(Vector2i(u._sim_soldier_file[i],
					u._sim_soldier_rank[i] - 1), -1)))
		# The N key carries the player's drill choice, here the other one: the roles decide.
		_battle.enqueue_file_double([u.uid], -1, CENTRE,
				ALTERNATE_RANK if drill == HALF_FILE else HALF_FILE)
		assert_true(u._explicatio_reverse, "drill %d: the narrowing is the drill" % drill)
		assert_eq(UnitFormation.frontage(u), 9, "drill %d: 18 files back to 9" % drill)
		assert_eq(int((_battle._pending_orders.back() as Dictionary)["explicatio"]), drill,
			"drill %d: the order records the drill the roles say was done" % drill)
		var returning: PackedByteArray = u._duplicatio_returning.duplicate()
		var worst := {"front": 0.0, "forward": -INF, "order": -INF, "closest": INF, "pairs": 0}
		var ended: int = -1
		for t in range(DRILL_TICKS):
			await get_tree().physics_frame
			worst["front"] = maxf(worst["front"], absf(_front(u) - front0))
			for i in range(u.soldiers):
				if returning[i] == 0:
					worst["forward"] = maxf(worst["forward"],
							(u._sim_soldier_pos[i] - stayed0[i]).dot(u.facing))
				for j in range(i + 1, u.soldiers):
					worst["closest"] = minf(worst["closest"],
							u._sim_soldier_pos[i].distance_to(u._sim_soldier_pos[j]))
			for i in range(u.soldiers):
				var j: int = ahead[i]
				if returning[i] == 1 and j >= 0:
					worst["pairs"] += 1
					worst["order"] = maxf(worst["order"],
							(u._sim_soldier_pos[i] - u._sim_soldier_pos[j]).dot(u.facing))
			if not u.explicatio_drill_active():
				ended = t
				break
		var what: String = "drill %d" % drill
		assert_gte(ended, 0, "%s: the duplicatio ended" % what)
		assert_lt(worst["front"], 0.25 * u.rank_pitch_wu(),
			"%s: the front moved %.2f wu" % [what, worst["front"]])
		assert_lt(worst["forward"], 0.25 * u.rank_pitch_wu(),
			"%s: a man who stayed stepped %.2f wu forward" % [what, worst["forward"]])
		assert_gt(worst["pairs"], 0, "%s: precondition: the column order was read" % what)
		assert_lt(worst["order"], 0.0,
			"%s: a returning man came level with the man ahead of him in his interval" % what)
		assert_gte(worst["closest"], u.soldier_body_radius(),
			"%s: two men came within %.2f wu" % [what, worst["closest"]])
		assert_eq(u._sim_soldier_file, start_files, "%s: every man is back in his file" % what)
		var right: Vector2 = SoldierFollow.right_of(u.facing)
		var lo: float = INF
		var hi: float = -INF
		for p in u._sim_soldier_pos:
			lo = minf(lo, p.dot(right))
			hi = maxf(hi, p.dot(right))
		assert_almost_eq(hi - lo, width0, 0.25 * u.file_pitch_wu(),
			"%s: the line is as long as it was" % what)
		assert_true(u._sim_soldier_role.is_empty(), "%s: the roles are gone" % what)
		await _free_battle()


## The man at `file`, `rank` of `u`.
func _man_at(u: Unit, file: int, rank: int) -> int:
	for i in range(u.soldiers):
		if u._sim_soldier_file[i] == file and u._sim_soldier_rank[i] == rank:
			return i
	return -1


## On the march after an explicatio the leader of a column changes places with the man behind him.
## The lead is the place's, so the man now at the head of the column has it, and the duplicatio still
## undoes the explicatio: each of the two goes back with the place he holds.
func test_men_who_changed_places_on_the_march_go_back_with_the_places_they_hold() -> void:
	var u: Unit = await _stage()
	_battle.enqueue_file_double([u.uid], 1, CENTRE, HALF_FILE)
	assert_gte(await _settle(u), 0, "precondition: the explicatio ended")
	var leader: int = u._sim_soldier_role.find(UnitFormation.SoldierRole.HEMILOCHITES)
	var behind: int = _man_at(u, u._sim_soldier_file[leader], 1)
	assert_gte(behind, 0, "precondition: a man follows him")
	u.reform_before_move = false
	_battle.enqueue_order([u.uid], u.position + Vector2(0, 150), -1)
	for _t in range(DRILL_TICKS):
		await get_tree().physics_frame
		if u.has_move_target and u.state == Unit.State.MOVING:
			break
	assert_true(u.has_move_target, "precondition: on the march")
	# Each finds the other between him and his place, body to body.
	var apart: Vector2 = (u._sim_soldier_pos[leader] - u._sim_soldier_pos[behind]).normalized() \
			* u.soldier_body_radius()
	var mid: Vector2 = 0.5 * (u._sim_soldier_pos[leader] + u._sim_soldier_pos[behind])
	u._sim_soldier_pos[leader] = mid - apart
	u._sim_soldier_pos[behind] = mid + apart
	# Body to body, each felt the other on the last tick.
	u._sim_felt[leader] = PackedInt32Array([behind])
	u._sim_felt[behind] = PackedInt32Array([leader])
	NeighboursTrade.step(u, 1.0 / 60.0)
	assert_eq([u._sim_soldier_rank[leader], u._sim_soldier_rank[behind]], [1, 0],
			"precondition: they change places")
	assert_eq([u._sim_soldier_role[leader], u._sim_soldier_role[behind]],
			[UnitFormation.SoldierRole.NONE, UnitFormation.SoldierRole.HEMILOCHITES],
			"and the lead of the column goes with the place")
	for _t in range(DRILL_TICKS):
		await get_tree().physics_frame
		if u.current_order == null and u.state == Unit.State.IDLE:
			break
	assert_true(u.explicatio_undoable(), "the explicatio can be undone after the march")
	_battle.enqueue_file_double([u.uid], -1, CENTRE, HALF_FILE)
	assert_true(u._explicatio_reverse, "N undoes it")
	assert_gte(await _settle(u), 0, "and the duplicatio ends")
	assert_eq(UnitFormation.frontage(u), 9, "on the files it began with")


## Every man covers his file leader: his place's line across his front runs through where the
## leader stands, so the file closes as he does,
## even where the man he follows still stands in an interval (every second man, where each man of
## the file follows a man of the interval).
func test_each_man_covers_his_file_leader() -> void:
	var u: Unit = await _stage()
	_battle.enqueue_file_double([u.uid], 1, CENTRE, ALTERNATE_RANK)
	assert_gte(await _settle(u), 0, "precondition: the explicatio ended")
	_battle.enqueue_file_double([u.uid], -1, CENTRE, ALTERNATE_RANK)
	await get_tree().physics_frame
	assert_true(u._refresh_explicatio_follow(u.soldiers), "precondition: the reverse runs")
	var places: PackedVector2Array = u._explicatio_places
	var head: Dictionary = {}
	for i in range(u.soldiers):
		if u._sim_soldier_rank[i] == 0:
			head[u._sim_soldier_file[i]] = i
	var worst: float = 0.0
	for i in range(u.soldiers):
		var right: Vector2 = SoldierFollow.right_of(u._sim_soldier_facing[i].normalized())
		var h: int = head[u._sim_soldier_file[i]]
		if h == i:
			continue   # the leader himself closes on the next file, not on his own line
		worst = maxf(worst, absf((places[i] - u._sim_soldier_pos[h]).dot(right)))
	assert_lt(worst, 0.01, "a man's place stood %.2f wu off his file leader's line" % worst)


## On the same ground the men of the intervals go back out of the gaps and the block opens one
## order, the files that stayed keeping their places (Asclepiodotus 10.20 on 10.17). The block
## stands in open order, where the drill is done, so the explicatio closes it into compact and the
## duplicatio opens it back out, with no opening first: its reverse opens the order itself.
func test_the_same_ground_opens_the_order() -> void:
	var u: Unit = await _stage()
	_battle.enqueue_file_double([u.uid], 1, CENTRE, HALF_FILE, OUTWARD, SAME_GROUND)
	assert_gte(await _settle(u), 0, "precondition: the explicatio ended")
	assert_eq(u.formation_mode, Unit.FORMATION_NORMAL, "precondition: closed one order")
	var right: Vector2 = SoldierFollow.right_of(u.facing)
	var across0: Dictionary = {}
	for i in range(u.soldiers):
		if u._sim_soldier_rank[i] == 0 and u._sim_soldier_role[i] == 0 \
				and UnitFormation.explicatio_file_stays(u._sim_soldier_file[i],
				u._explicatio_lane_split):
			across0[i] = u._sim_soldier_pos[i].dot(right)
	_battle.enqueue_file_double([u.uid], -1, CENTRE, HALF_FILE, OUTWARD, SAME_GROUND)
	assert_true(u._explicatio_reverse, "the narrowing is the drill, with no opening first")
	assert_eq(u.formation_mode, Unit.FORMATION_LOOSE, "the block opens one order")
	assert_gte(await _settle(u), 0, "the duplicatio ended")
	var drift: float = 0.0
	for i in across0:
		drift = maxf(drift, absf(u._sim_soldier_pos[i].dot(right) - across0[i]))
	assert_lt(drift, 0.25 * u.file_pitch_wu(), "a file leader moved %.2f wu across" % drift)
	assert_eq(Unit.sparser_formation_mode(Unit.FORMATION_LOOSE), -1, "open order opens no further")
	assert_eq(Unit.sparser_formation_mode(Unit.FORMATION_NORMAL), Unit.FORMATION_LOOSE,
		"compact opens into open order")


## A man who falls while the files go back leaves the drill running: the man behind him closes
## up, and the rest still follow the men they can see until the block stands on 9 files.
func test_a_casualty_mid_drill_keeps_the_drill() -> void:
	var u: Unit = await _stage()
	_battle.enqueue_file_double([u.uid], 1, CENTRE, HALF_FILE)
	assert_gte(await _settle(u), 0, "precondition: the explicatio ended")
	_battle.enqueue_file_double([u.uid], -1, CENTRE, HALF_FILE)
	for _t in range(30):
		await get_tree().physics_frame
	var victim: int = -1
	for i in range(u.soldiers):
		if u._duplicatio_returning[i] == 1 and u._explicatio_following[i] == 1:
			victim = i
			break
	assert_gte(victim, 0, "precondition: a man of an interval is still on his way")
	var count: int = u.soldiers
	u._sim_soldier_hp[victim] = 0.0
	SoldierMelee.reap(u, null)
	assert_eq(u.soldiers, count - 1, "precondition: he fell")
	assert_eq(u._duplicatio_returning.size(), u.soldiers, "the drill's own record closes up")
	await get_tree().physics_frame
	assert_true(u.explicatio_drill_active(), "the drill runs on")
	assert_gte(await _settle(u), 0, "and ends")
	assert_eq(UnitFormation.frontage(u), 9, "on 9 files")


## A full state dump (DemoState.build_snapshot) in the duplicatio writes nothing: after a restore,
## and after the whole file that stands falls, each leaving the plan unread, every field of the
## unit's drill, the steering points and the guide included, and the unit's whole snapshot stand
## as they were, and the dump gives where each man is going.
func test_a_full_dump_in_the_duplicatio_writes_nothing() -> void:
	var u: Unit = await _stage()
	_battle.enqueue_file_double([u.uid], 1, UnitFormation.Anchor.RIGHT, HALF_FILE)
	assert_gte(await _settle(u), 0, "precondition: the explicatio ended")
	_battle.enqueue_file_double([u.uid], -1, CENTRE, HALF_FILE)
	for _t in range(20):
		await get_tree().physics_frame
	assert_true(u._explicatio_reverse and u.explicatio_drill_active(), "precondition: under way")
	get_tree().physics_frame.disconnect(_battle._on_soldier_tick)
	u.apply_snapshot_dict(u.to_snapshot_dict())
	assert_eq(u._explicatio_follow_frame, -1, "precondition: the restore left the plan unread")
	DrillFields.assert_a_dump_writes_nothing(self, u, "after a restore")
	assert_true(u._refresh_explicatio_follow(u.soldiers), "precondition: a plan to read")
	assert_false(u._duplicatio_steer.is_empty(), "precondition: the plan has steering points")
	for i in range(u.soldiers):
		if u._sim_soldier_file[i] == 8:
			u._sim_soldier_hp[i] = 0.0
	SoldierMelee.reap(u, null)
	DrillFields.assert_a_dump_writes_nothing(self, u, "its file fallen")
	assert_true(u._refresh_explicatio_follow(u.soldiers), "precondition: the plan reads on")
	assert_eq(u._explicatio_guide_file, 7, "precondition: the plan reads a new guide")
	assert_eq(u._explicatio_stand_file, 8, "but only a battle tick keeps him")
	get_tree().physics_frame.connect(_battle._on_soldier_tick)


## Held on the right flank, the right corner file stands and the order records the held flank. If
## that whole file falls, the leader of the nearest file left becomes the guide where he stands,
## as in the explicatio, and the other files close on him by their relations: 8 files at their
## pitch, the front straight, the new corner file on the right flank, and the drill ending.
func test_a_held_flank_stands_and_its_fall_passes_the_guide() -> void:
	var u: Unit = await _stage()
	var right_anchor: int = UnitFormation.Anchor.RIGHT
	_battle.enqueue_file_double([u.uid], 1, right_anchor, HALF_FILE)
	assert_gte(await _settle(u), 0, "precondition: the explicatio ended")
	_battle.enqueue_file_double([u.uid], -1, CENTRE, HALF_FILE)   # N holds no flank of its own
	assert_false((_battle._pending_orders.back() as Dictionary).has("explicatio_held"),
		"the order carries no flank: the explicatio's is the one that stands")
	assert_true(u._explicatio_reverse, "the narrowing is the drill")
	assert_eq(u._explicatio_stand_file, 8, "the right corner file stands")
	for _t in range(20):
		await get_tree().physics_frame
	for i in range(u.soldiers):
		if u._sim_soldier_file[i] == 8:
			u._sim_soldier_hp[i] = 0.0
	SoldierMelee.reap(u, null)
	await get_tree().physics_frame
	assert_true(u.explicatio_drill_active(), "the drill runs on")
	assert_eq(u._explicatio_stand_file, 7, "the nearest file left stands")
	assert_gte(await _settle(u), 0, "and ends")
	var right: Vector2 = SoldierFollow.right_of(u.facing.normalized())
	var front: Vector2 = u.facing.normalized()
	var head: Dictionary = {}
	for i in range(u.soldiers):
		if u._sim_soldier_rank[i] == 0:
			head[u._sim_soldier_file[i]] = i
	assert_eq(head.size(), 8, "8 files have a leader")
	var quarter: float = 0.25 * u.file_pitch_wu()
	var worst_pitch: float = 0.0
	var depth_lo: float = INF
	var depth_hi: float = -INF
	var flank: int = -1
	for f in head:
		var p: Vector2 = u._sim_soldier_pos[head[f]]
		depth_lo = minf(depth_lo, p.dot(front))
		depth_hi = maxf(depth_hi, p.dot(front))
		if flank < 0 or p.dot(right) > u._sim_soldier_pos[head[flank]].dot(right):
			flank = f
		if head.has(f + 1):
			var gap: float = (u._sim_soldier_pos[head[f + 1]] - p).dot(right)
			worst_pitch = maxf(worst_pitch, absf(gap - u.file_pitch_wu()))
	assert_lt(worst_pitch, quarter,
		"a file leader stood %.2f wu off a pitch from the next file's" % worst_pitch)
	assert_lt(depth_hi - depth_lo, 0.25 * u.rank_pitch_wu(),
		"the front is %.2f wu out of straight" % (depth_hi - depth_lo))
	assert_eq(flank, 7, "file 7 is the right flank file")
	assert_almost_eq(_width(u), 7.0 * u.file_pitch_wu(), quarter, "8 files at their pitch")


## The duplicatio undoes the ground the explicatio kept, whatever the order's ground reads at N:
## every man goes back to his old file and rank, and the block to its old order and length.
func test_the_duplicatio_undoes_the_explicatios_own_ground() -> void:
	for grounds in [[LENGTHEN, SAME_GROUND], [SAME_GROUND, LENGTHEN]]:
		var what: String = "widen %d, N reading %d" % grounds
		var u: Unit = await _stage()
		var files0: PackedInt32Array = u._sim_soldier_file.duplicate()
		var ranks0: PackedInt32Array = _ranks(u)
		var width0: float = _width(u)
		_battle.enqueue_file_double([u.uid], 1, CENTRE, HALF_FILE, OUTWARD, grounds[0])
		assert_gte(await _settle(u, 2 * DRILL_TICKS), 0, "%s: precondition: the explicatio ended" % what)
		var snap: Dictionary = u.to_snapshot_dict()
		assert_eq(int(snap["explicatio_ground"]), grounds[0], "%s: the snapshot carries the ground" % what)
		u._explicatio_ground = grounds[1]
		u.apply_snapshot_dict(snap)
		assert_eq(u._explicatio_ground, grounds[0], "%s: and a restore brings it back" % what)
		assert_eq(int(snap["explicatio_held"]), CENTRE, "%s: the snapshot carries the flank held" % what)
		u._explicatio_held = UnitFormation.Anchor.RIGHT
		u.apply_snapshot_dict(snap)
		assert_eq(u._explicatio_held, CENTRE, "%s: and a restore brings it back" % what)
		_battle.enqueue_file_double([u.uid], -1, CENTRE, HALF_FILE, OUTWARD, grounds[1])
		assert_true(u._explicatio_reverse, "%s: the narrowing is the drill" % what)
		assert_false((_battle._pending_orders.back() as Dictionary).has("explicatio_ground"),
			"%s: the order carries no ground of its own" % what)
		assert_gte(await _settle(u, 2 * DRILL_TICKS), 0, "%s: the duplicatio ended" % what)
		assert_eq(u._sim_soldier_file, files0, "%s: every man is back in his file" % what)
		assert_eq(_ranks(u), ranks0, "%s: and at his rank" % what)
		assert_eq(u.formation_mode, Unit.FORMATION_LOOSE, "%s: at the old order" % what)
		assert_almost_eq(_width(u), width0, 0.25 * u.file_pitch_wu(),
			"%s: the line is as long as it was" % what)
		await _free_battle()


## A plain about-face, the reform after it reading the grid turned about, takes the roles away
## and leaves every man's file and rank as they were: on a grid with a short rear rank (140 men on
## 18 files) and on a full one (144 on 18), where the reform has nothing to re-deal.
func test_an_about_face_takes_the_roles_and_keeps_the_files() -> void:
	for count in [SPEARMEN, 144]:
		var u: Unit = await _stage(count)
		_battle.enqueue_file_double([u.uid], 1, CENTRE, HALF_FILE)
		assert_gte(await _settle(u), 0, "%d men: precondition: the explicatio ended" % count)
		assert_eq(count % UnitFormation.frontage(u) == 0, count == 144,
			"%d men: precondition: the grid is full only for 144" % count)
		var files_sq: PackedInt32Array = u._sim_soldier_file.duplicate()
		var ranks_sq: PackedInt32Array = u._sim_soldier_rank.duplicate()
		u.reform_ranks()   # square to its facing: nobody turned, nobody moved
		assert_eq(u._sim_soldier_file, files_sq, "%d men: a square re-square keeps the files" % count)
		assert_eq(u._sim_soldier_rank, ranks_sq, "%d men: and the ranks" % count)
		assert_false(u._sim_soldier_role.is_empty(),
			"%d men: and the roles, the block not being turned" % count)
		u.conversio()
		for _t in range(120):
			await get_tree().physics_frame
		assert_false(u._sim_soldier_role.is_empty(),
			"%d men: precondition: the turn alone keeps the roles" % count)
		var files0: PackedInt32Array = u._sim_soldier_file.duplicate()
		var ranks0: PackedInt32Array = u._sim_soldier_rank.duplicate()
		u.reform_ranks()
		assert_true(u._sim_soldier_role.is_empty(),
			"%d men: the about-face's reform took the roles away" % count)
		assert_eq(u._sim_soldier_file, files0, "%d men: every man keeps his file" % count)
		assert_eq(u._sim_soldier_rank, ranks0, "%d men: and his rank" % count)
		assert_false(u.explicatio_undoable(), "%d men: nothing left to undo" % count)
		await _free_battle()


## A countermarch since the explicatio turns the block about and numbers its files from the other
## end: the roles go, and N narrows with the lateral deal. Nor is a block undone while an
## about-face's mirror still stands over its files.
func test_a_turned_block_is_not_undone() -> void:
	var u: Unit = await _stage()
	_battle.enqueue_file_double([u.uid], 1, CENTRE, HALF_FILE)
	assert_gte(await _settle(u), 0, "precondition: the explicatio ended")
	assert_true(u.explicatio_undoable(), "precondition: undoable before the turn")
	u._formation_mirror_x = true
	assert_false(u.explicatio_undoable(), "not while the mirror stands")
	u._formation_mirror_x = false
	_battle.enqueue_countermarch([u.uid], Unit.CountermarchVariant.CHORAL)
	var turned: bool = false
	for _t in range(2400):   # the men open out first and go round one after another
		await get_tree().physics_frame
		turned = turned or u._sim_soldier_role.is_empty()
		if turned and u.state == Unit.State.IDLE and not u.has_move_target:
			break
	assert_true(u._sim_soldier_role.is_empty(), "the countermarch took the roles away")
	assert_false(u.explicatio_undoable(), "nothing left to undo")
	_battle.enqueue_file_double([u.uid], -1)
	assert_false(u.explicatio_drill_active(), "N narrows with the lateral deal")


## A key press as the SelectionManager reads it.
func _key(keycode: int, alt: bool = false, ctrl: bool = false, shift: bool = false) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.physical_keycode = keycode
	ev.pressed = true
	ev.alt_pressed = alt
	ev.ctrl_pressed = ctrl
	ev.shift_pressed = shift
	return ev


## The explicatio and its undoing through the real keys: the chords that choose a reading, then B
## (or Shift+B, holding the right flank), then N. Every man ends at his pre-explicatio file and
## rank, the line's flanks stand where they stood before B (the held one never moving), and the
## drill ends: for an inward widen (Alt+Shift+B), one held on the right flank (Shift+B), and the
## alternate-rank drill (Alt+B).
func test_the_keys_undo_each_reading() -> void:
	var cases: Array = [
		["inward", [_key(KEY_B, true, false, true)], _key(KEY_B)],
		["held right", [], _key(KEY_B, false, false, true)],
		["alternate rank", [_key(KEY_B, true)], _key(KEY_B)],
	]
	for case in CoverageLength.cases(cases, [1]):
		var what: String = case[0]
		var u: Unit = await _stage()
		var sm: Node = _battle.get_node("SelectionManager")
		sm._select(u)
		for chord in case[1]:
			assert_true(sm._dispatch_key(chord), "%s: the chord is handled" % what)
		var files0: PackedInt32Array = u._sim_soldier_file.duplicate()
		var ranks0: PackedInt32Array = _ranks(u)
		var right: Vector2 = SoldierFollow.right_of(u.facing.normalized())
		var lo0: float = INF
		var hi0: float = -INF
		for p in u._sim_soldier_pos:
			lo0 = minf(lo0, p.dot(right))
			hi0 = maxf(hi0, p.dot(right))
		assert_true(sm._dispatch_key(case[2]), "%s: B is handled" % what)
		assert_gte(await _settle(u), 0, "%s: precondition: the explicatio ended" % what)
		var hi_wide: float = -INF
		for p in u._sim_soldier_pos:
			hi_wide = maxf(hi_wide, p.dot(right))
		assert_true(sm._dispatch_key(_key(KEY_N)), "%s: N is handled" % what)
		assert_true(u._explicatio_reverse, "%s: N undoes the explicatio" % what)
		var held_worst: float = 0.0
		var ended: int = -1
		for t in range(DRILL_TICKS):
			await get_tree().physics_frame
			if what == "held right":
				var hi: float = -INF
				for p in u._sim_soldier_pos:
					hi = maxf(hi, p.dot(right))
				held_worst = maxf(held_worst, absf(hi - hi_wide))
			if not u.explicatio_drill_active():
				ended = t
				break
		var quarter: float = 0.25 * u.file_pitch_wu()
		assert_gte(ended, 0, "%s: the drill ended" % what)
		assert_eq(u._sim_soldier_file, files0, "%s: every man is back in his file" % what)
		assert_eq(_ranks(u), ranks0, "%s: and at his rank" % what)
		var lo: float = INF
		var hi_end: float = -INF
		for p in u._sim_soldier_pos:
			lo = minf(lo, p.dot(right))
			hi_end = maxf(hi_end, p.dot(right))
		assert_almost_eq(lo, lo0, quarter, "%s: the left flank stands where it stood" % what)
		assert_almost_eq(hi_end, hi0, quarter, "%s: the right flank stands where it stood" % what)
		assert_lt(held_worst, quarter,
			"%s: the held flank moved %.2f wu while the files went back" % [what, held_worst])
		await _free_battle()


## A block no explicatio dealt keeps the lateral deal, and its narrowing records no drill.
func test_a_block_with_no_explicatio_keeps_the_lateral_deal() -> void:
	var u: Unit = await _stage()
	assert_false(u.explicatio_undoable(), "precondition: nothing to undo")
	assert_eq(u.explicatio_undo_drill(), UnitFormation.ExplicatioDrill.NONE, "no drill to undo")
	_battle.enqueue_file_double([u.uid], -1)
	assert_false(u.explicatio_drill_active(), "no drill")
	assert_false((_battle._pending_orders.back() as Dictionary).has("explicatio"),
		"the order is the plain narrowing")
