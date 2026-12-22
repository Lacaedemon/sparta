extends GutTest
## The traverse flank arcs bend exactly the men a hold-ground about-face sends walking the
## block's depth, each round his own flank, in a squared block as in a row-major one, and still
## do after a casualty during the reform hold.
##
## A hold-ground re-square composes the depth reflection's cell pairing onto the pairing the block
## holds. Every man takes the cell that inherits the ground he stands on, except the men whose
## cell the reflection leaves fixed outside the middle rank: they keep their file and walk the
## block's depth to its other end. Those are the walkers. The oracle here reads them off the two
## pairings, before and after the reflection, and then follows the men by identity through a
## casualty. Where the men's walk can be read from where they stood before the re-square, a test
## also checks the oracle against the geometry (_assert_walkers_walk): a walker's slot is the
## block's full depth away from where he stood, and every other man's is within a close-up step.
##
## How a man reads as arced: with every body at the block's centre, halfway through any walk, the
## arc is at full strength, so a man is arced exactly when his slot is bent sideways off the plain
## pairing's slot. Every arced man's bend must point out past his own flank (the side his plain
## slot stands on, measured from the block's centre) and carry him outside the widest rank's edge
## (_arced checks both).

## A slot bent sideways by more than this is arced. The arc at full strength moves a slot at
## least 2 file pitches (18 wu on foot here); float residue is under 0.001 wu.
const ARC_EPS := 0.01


func _killer() -> Unit:
	var k: Unit = Unit.new()
	k.max_soldiers = 10
	k.team = 1
	add_child_autofree(k)
	k.seed_sim_soldiers()
	return k


func _stand_on_slots(u: Unit) -> void:
	var slots: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	for i in range(slots.size()):
		u._sim_soldier_pos[i] = slots[i]


## A row-major block on 8 files, or the same men squared (60 and 61 men square onto 8 files).
func _make(count: int, square: bool) -> Unit:
	var u: Unit = Unit.new()
	u.max_soldiers = count
	add_child_autofree(u)
	u.position = Vector2.ZERO
	u.facing = Vector2.DOWN
	u.frontage_override = 8
	u.file_major_reform_mode = Unit.ReformMode.ROW_MAJOR
	u.seed_sim_soldiers()
	if square:
		u.set_formation(Unit.FORMATION_SQUARE)
	_stand_on_slots(u)
	return u


func _pairing(u: Unit, square: bool) -> PackedInt32Array:
	var held: PackedInt32Array = u._sim_soldier_square_slot if square else u._sim_soldier_row_slot
	if held.size() == u.soldiers:
		return held.duplicate()
	return UnitFormation.identity_assignment(u.soldiers)


func _grid(u: Unit, square: bool, n: int) -> PackedVector2Array:
	if square:
		return UnitFormation.block_slots(n, u.formation_files(n), u.file_pitch_wu())
	return UnitFormation.slots(u, n)


## Put a reform hold on: the about-face leaf a test settled, or a fresh one.
func _hold(u: Unit) -> void:
	if u.active_leaf() == null:
		u.set_current_order(Order.new_about_face())
	u.active_leaf().reform_timer = 1.0
	assert_true(u._reform_holding(), "precondition: the reform hold is on")


## Settle an about-face, run the hold-ground re-square under a live reform hold, and return the
## walkers the reflection made, read off the pairings before and after it.
func _re_square(u: Unit, square: bool) -> Array:
	var leaf: Order = Order.new_about_face()
	u.set_current_order(leaf)
	leaf.turn_start_facing = u.facing
	u.facing = u.facing.rotated(PI)
	u._settle_order_turn()
	_stand_on_slots(u)
	var n: int = u.soldiers
	var files: int = u.formation_files(n)
	var before: PackedInt32Array = _pairing(u, square)
	assert_true(u.reform_ranks(true), "precondition: the about-face fold re-squares")
	assert_not_null(u.active_leaf(), "precondition: the about-face leaf is still current")
	if u.active_leaf() == null:
		return []
	_hold(u)
	var after: PackedInt32Array = _pairing(u, square)
	var ranks: int = UnitFormation.ranks_for(n, files)
	var walkers: Array = []
	for i in range(n):
		var r: int = after[i] / files
		if after[i] == before[i] and r != ranks - 1 - r:
			walkers.push_back(i)
	assert_gt(walkers.size(), 0, "precondition: the reflection leaves walkers")
	return walkers


## The walkers after the men at `dead` (indices before the casualty) fall, renumbered as the
## per-soldier arrays are.
func _survivors_of(walkers: Array, dead: Array) -> Array:
	var out: Array = []
	for w in walkers:
		if dead.has(w):
			continue
		var below: int = 0
		for d in dead:
			if d < w:
				below += 1
		out.push_back(w - below)
	return out


## The men whose slot the arcs bend, with every body at the block's centre. Each bend must point
## out past the man's own flank: the side of the block's centre his plain slot stands on (a man
## on the centre line may go either way). It must carry him at least half a pitch outside the
## widest rank's outermost man, and its size must be that rank's half-width plus the unit's
## configured clearance, whatever rank he stands in.
func _arced(u: Unit, square: bool) -> Array:
	var n: int = u.soldiers
	var saved: PackedVector2Array = u._sim_soldier_pos.duplicate()
	for i in range(n):
		u._sim_soldier_pos[i] = u.position
	var arced_slots: PackedVector2Array = u.formation_slots(n, false)
	var plain: PackedVector2Array = UnitFormation.permute_slots(_grid(u, square, n),
			_pairing(u, square))
	u._sim_soldier_pos = saved
	# The widest rank's outermost men stand (files - 1) / 2 pitches off the centre line.
	var p: float = u.file_pitch_wu()
	var edge: float = float(u.formation_files(n) - 1) * 0.5 * p
	# Read by name, so this file loads on a tree without the field.
	var configured = u.get("traverse_arc_clearance")
	var clearance: float = float(configured) if configured != null else 2.0
	var out: Array = []
	var inward: Array = []
	var inside: Array = []
	var off_distance: Array = []
	for i in range(n):
		var bend: float = arced_slots[i].x - plain[i].x
		if absf(bend) <= ARC_EPS:
			continue
		out.push_back(i)
		if absf(plain[i].x) > ARC_EPS and signf(bend) != signf(plain[i].x):
			inward.push_back(i)
		# Outside the widest rank's outermost man by at least half a pitch, so his path does
		# not run through the men standing at that edge.
		if absf(arced_slots[i].x) < edge + p * 0.5:
			inside.push_back(i)
		if absf(absf(bend) - (edge + clearance * p)) > ARC_EPS:
			off_distance.push_back(i)
	assert_eq(inward, [], "every arced man swings out round his own flank")
	assert_eq(inside, [], "every arced man's path clears the widest rank's edge")
	assert_eq(off_distance, [],
		"every arced man is moved out by the widest rank's half-width plus the clearance")
	return out


## The oracle against the geometry. `stood` is where each of the first `count` men (every man,
## by default) stood before the re-square, indexed as the live arrays are now. In these fixtures
## the walkers hold the front rank and the rear rank, so a walker's slot is the block's whole
## depth, (ranks - 1) pitches, from where he stood. Any other man's slot is where he stood, or a
## close-up step from it: at most one rank pitch and half a file sideways, or a file pitch and
## half a rank. Half the depth span separates the two.
func _assert_walkers_walk(u: Unit, square: bool, stood: PackedVector2Array, walkers: Array,
		count: int = -1) -> void:
	var n: int = u.soldiers
	var files: int = u.formation_files(n)
	var depth: float = u.file_pitch_wu() if square else u.rank_pitch_wu()
	var span: float = float(UnitFormation.ranks_for(n, files) - 1) * depth
	var slots: PackedVector2Array = u.soldier_world_slots(n)
	var far: Array = []
	for i in range(n if count < 0 else count):
		if stood[i].distance_to(slots[i]) > span * 0.5:
			far.push_back(i)
	assert_eq(far, walkers, "precondition: the oracle's walkers are the men whose slot is far off")


func _stood(u: Unit) -> PackedVector2Array:
	return u._sim_soldier_pos.duplicate()


func _reap(u: Unit, dead: Array) -> void:
	for i in dead:
		u._sim_soldier_hp[i] = 0.0
	SoldierMelee.reap(u, _killer())


## A squared block holds a pairing dealt from where its men stood when it formed, not the
## identity, so a man's index does not say whether the reflection left him on his own cell.
## Main read it by index: it arced 7 men, 4 of them not walking, and missed walker 2.
func test_a_square_re_square_arcs_exactly_its_walkers() -> void:
	var u := _make(60, true)
	assert_eq(u.formation_files(60), 8, "precondition: 60 men square onto 8 files")
	var walkers: Array = _re_square(u, true)
	assert_ne(u._sim_soldier_square_slot, UnitFormation.identity_assignment(60),
		"precondition: the square's pairing is not the identity")
	_assert_walkers_walk(u, true, _stood(u), walkers)
	assert_eq(_arced(u, true), walkers, "the arcs bend exactly the walkers")


## A casualty during the square's reform hold renumbers the square pairing (drop_slot_assignment),
## so neither an index read nor the fixed cells of the smaller grid's reflection name the walkers.
func test_a_square_casualty_during_the_hold_keeps_the_arcs_on_the_walkers() -> void:
	var u := _make(60, true)
	var walkers: Array = _re_square(u, true)
	_reap(u, [3])
	assert_eq(u.soldiers, 59, "precondition: the reap took the man")
	assert_eq(u.formation_files(59), 8, "precondition: the square keeps its 8 files")
	var left: Array = _survivors_of(walkers, [3])
	_assert_walkers_walk(u, true, _stood(u), left)
	assert_eq(_arced(u, true), left, "the arcs still bend exactly the walkers")


## A row-major casualty during the hold closes the pairing up after the reflection was composed.
## Read by the fixed cells of the smaller grid's reflection, the gate arced 11 men while 4 walked
## (60 men), and 4 while 12 walked (61 men). The 61-man block's rear rank holds 5 men, centred, so
## its walkers also check that each swings out round his own flank, not the flank his file index
## falls on in a full rank.
func test_a_row_major_casualty_during_the_hold_keeps_the_arcs_on_the_walkers() -> void:
	for count in [60, 61]:
		var u := _make(count, false)
		var walkers: Array = _re_square(u, false)
		_reap(u, [3])
		assert_eq(u.soldiers, count - 1, "precondition: the reap took the man")
		var left: Array = _survivors_of(walkers, [3])
		_assert_walkers_walk(u, false, _stood(u), left)
		assert_eq(_arced(u, false), left,
			"%d men, one lost in the hold: the arcs bend exactly the walkers" % count)


## A regiment-path casualty (UnitCombat.take_casualties) during the hold: the body layer trims
## the tail men, and the next slot query closes the pairing up over them.
func test_a_regiment_path_casualty_during_the_hold_keeps_the_arcs_on_the_walkers() -> void:
	var u := _make(61, false)
	var walkers: Array = _re_square(u, false)
	var tail: Array = [58, 59, 60]
	u.soldiers -= 3
	u._sim_soldier_pos = u._sim_soldier_pos.slice(0, u.soldiers)
	var left: Array = _survivors_of(walkers, tail)
	_assert_walkers_walk(u, false, _stood(u), left)
	assert_eq(_arced(u, false), left, "the arcs bend exactly the surviving walkers")


## A gain during the hold (an absorb appends men at the tail): the pairing is extended at the
## larger size, and the walkers are still the four men the reflection sent. The newcomers take
## the tail cells and walk in from wherever they joined, not the block's depth. Read by the fixed
## cells of the larger grid's reflection, main also arced old men 56 and 59, who hold their ground.
func test_an_absorb_during_the_hold_keeps_the_arcs_on_the_walkers() -> void:
	var u := _make(60, false)
	var walkers: Array = _re_square(u, false)
	var stood: PackedVector2Array = _stood(u)
	var other: Unit = Unit.new()
	other.max_soldiers = 6
	add_child_autofree(other)
	other.position = Vector2(0.0, 200.0)
	other.facing = Vector2.DOWN
	other.file_major_reform_mode = Unit.ReformMode.ROW_MAJOR
	other.seed_sim_soldiers()
	u.absorb(other)
	assert_eq(u.soldiers, 66, "precondition: the newcomers joined")
	# The body layer appends the newcomers' bodies on its next steps.
	for _k in range(3):
		SoldierBodies.step(u, 1.0 / 60.0)
	assert_eq(u._sim_soldier_pos.size(), 66, "precondition: the body layer holds them")
	assert_true(u._reform_holding(), "precondition: the reform hold is still on")
	_assert_walkers_walk(u, false, stood, walkers, 60)
	assert_eq(_arced(u, false), walkers, "the arcs bend the walkers and nobody else")


## A second hold-ground re-square composes the reflection again, onto a closed-up pairing, and a
## second casualty then falls during its hold. The walkers are the men the second reflection
## sent, followed through that casualty: not the first reflection's walkers carried over, and not
## the fixed cells of the smaller grid's reflection, which main read.
func test_a_second_re_square_arcs_its_own_walkers() -> void:
	var u := _make(61, false)
	var first: Array = _re_square(u, false)
	_reap(u, [3])
	var carried: Array = _survivors_of(first, [3])
	_stand_on_slots(u)
	var walkers: Array = _re_square(u, false)
	assert_ne(walkers, carried, "precondition: the second reflection sends other men")
	_reap(u, [10])
	var left: Array = _survivors_of(walkers, [10])
	_assert_walkers_walk(u, false, _stood(u), left)
	assert_eq(_arced(u, false), left, "the second re-square arcs its own walkers")


## The walker set rides the snapshot, so a restore mid re-square arcs the same men.
func test_the_walkers_survive_a_snapshot() -> void:
	var u := _make(61, false)
	u.set("traverse_arc_clearance", 3.0)
	var walkers: Array = _re_square(u, false)
	_reap(u, [3])
	var left: Array = _survivors_of(walkers, [3])
	var restored := Unit.new()
	add_child_autofree(restored)
	restored.apply_snapshot_dict(u.to_snapshot_dict())
	assert_eq(restored.get("traverse_arc_clearance"), 3.0, "the configured clearance round-trips")
	_hold(restored)
	assert_eq(_arced(restored, false), left, "the restored block arcs the same walkers")


## A later re-square that is not a depth reflection (a quarter-turn, here of a square, which keeps
## its own pairing through one) sends nobody walking the depth, so the walkers an earlier
## reflection recorded are dropped rather than arced again.
func test_a_later_quarter_turn_re_square_drops_the_walkers() -> void:
	var u := _make(60, true)
	_re_square(u, true)
	_stand_on_slots(u)
	u._formation_angle = PI * 0.5
	assert_true(u.reform_ranks(true), "precondition: the quarter fold re-squares")
	assert_true(u._reform_holding(), "precondition: the reform hold is still on")
	assert_eq(_arced(u, true), [], "nobody is arced")


## A square that re-pairs from where its men stand (here the freshness key is dropped, as a
## formation change leaves it) hands every man a cell near him, so nobody walks the depth.
func test_a_square_re_pair_from_the_bodies_drops_the_walkers() -> void:
	var u := _make(60, true)
	_re_square(u, true)
	u._square_slot_files = -1
	u.formation_slots(u.soldiers, false)
	assert_eq(u._square_slot_files, 8, "precondition: the square re-paired from the bodies")
	assert_eq(_arced(u, true), [], "nobody is arced")


## The walker rule on its own, called by name so this file loads on a tree without it. A 20-man
## block on 8 files has a full middle rank, which the reflection maps onto itself, so its men hold
## their ground; the front rank's middle four pair into the 4-man rear rank, which pairs back,
## and only the front rank's four outer men keep their cells and walk.
func test_the_middle_rank_holds_its_ground() -> void:
	var formation: Script = load("res://scripts/UnitFormation.gd")
	var found: bool = false
	for m in formation.get_script_method_list():
		if m["name"] == "depth_reflection_walkers":
			found = true
	assert_true(found, "UnitFormation.depth_reflection_walkers exists")
	if not found:
		return
	var flags: PackedByteArray = formation.call("depth_reflection_walkers",
			UnitFormation.identity_assignment(20), 8)
	var walkers: Array = []
	for i in range(flags.size()):
		if flags[i] != 0:
			walkers.push_back(i)
	assert_eq(walkers, [0, 1, 6, 7], "only the front rank's outer men walk")


## The clearance is the unit's own setting: a wider one swings the same walkers further out
## (_arced checks the distance against the configured value). Set by name, so this file loads on
## a tree without the field.
func test_a_configured_clearance_sets_how_far_the_walkers_swing_out() -> void:
	for square in [false, true]:
		var u := _make(61, square)
		u.set("traverse_arc_clearance", 3.5)
		assert_eq(u.get("traverse_arc_clearance"), 3.5, "the clearance is configurable")
		var walkers: Array = _re_square(u, square)
		assert_eq(_arced(u, square), walkers, "square %s: the arcs bend exactly the walkers" % square)


## A walker on the centre cell of an odd rank (the rear rank of three in 59 men on 8 files, his
## whole rank walking), stepping each tick a wu toward where the arcs send him from where he stands.
## With a clearance under a pitch his lane lies inside the point where he is clear of the outermost
## file; he walks out as far as his lane, then down the side, and reaches his place, as he does at
## the default clearance.
func test_a_centre_walker_comes_round_at_a_clearance_under_a_pitch() -> void:
	var n: int = 59
	var files: int = 8
	var pitch: float = 9.0
	var slots: PackedVector2Array = UnitFormation.block_slots(n, files, pitch)
	var walkers := PackedByteArray()
	walkers.resize(n)
	walkers[57] = 1
	assert_eq(slots[57].x, 0.0, "setup: man 57 holds the centre cell of the rear rank of three")
	for clearance in [0.5, UnitFormation.TRAVERSE_ARC_CLEARANCE]:
		var pos := PackedVector2Array(slots)
		pos[57] = Vector2(0.0, -slots[57].y)   # at the far end of the block from his place
		var home: int = -1
		for t in range(3000):
			var out: PackedVector2Array = UnitFormation.apply_traverse_flank_arcs(slots, pos,
					Vector2.ZERO, 0.0, UnitFormation.identity_assignment(n), files, pitch, walkers,
					clearance)
			pos[57] += (out[57] - pos[57]).limit_length(1.0)
			if pos[57].is_equal_approx(slots[57]):
				home = t
				break
		assert_gt(home, -1, "clearance %s: he reaches his place" % clearance)


## The same walkers of 59 men on 8 files, each at the far end of the block from his place, under
## a block turned and moved off the origin, and stepping as a real body does: half the way to where
## he is sent each tick, at most a wu, and not at all once within SoldierBodies.ARRIVE_EPS of it,
## where a body counts as on its mark. Man 57 holds the centre cell of the rear rank of three, so
## at half a pitch his lane lies inside the point a pitch outside the outermost file. Man 3 holds a
## centre cell of the front rank, half a pitch off the centre line, so at half a pitch his lane is
## that very point. Neither reaches his lane exactly; both must still come round to their places.
func test_a_braking_walker_comes_round_at_a_clearance_under_a_pitch() -> void:
	var n: int = 59
	var files: int = 8
	var pitch: float = 9.0
	var unit_pos := Vector2(310.0, -125.0)
	var unit_ang: float = 0.7
	var slots: PackedVector2Array = UnitFormation.block_slots(n, files, pitch)
	var walkers := PackedByteArray()
	walkers.resize(n)
	walkers[57] = 1
	walkers[3] = 1
	assert_eq(slots[57].x, 0.0, "setup: man 57 holds the centre cell of the rear rank of three")
	assert_eq(slots[3].x, -0.5 * pitch, "setup: man 3 holds a centre cell of the front rank")
	for clearance in [0.5, UnitFormation.TRAVERSE_ARC_CLEARANCE]:
		var pos := PackedVector2Array()
		for s in slots:
			pos.append(unit_pos + s.rotated(unit_ang))
		for w in [57, 3]:
			pos[w] = unit_pos + Vector2(slots[w].x, -slots[w].y).rotated(unit_ang)
		var home := {}
		for _t in range(3000):
			var out: PackedVector2Array = UnitFormation.apply_traverse_flank_arcs(slots, pos,
					unit_pos, unit_ang, UnitFormation.identity_assignment(n), files, pitch, walkers,
					clearance)
			for w in [57, 3]:
				var to_go: Vector2 = unit_pos + out[w].rotated(unit_ang) - pos[w]
				if to_go.length() > SoldierBodies.ARRIVE_EPS:
					pos[w] += (to_go * 0.5).limit_length(1.0)
				if pos[w].distance_to(unit_pos + slots[w].rotated(unit_ang)) \
						<= SoldierBodies.ARRIVE_EPS:
					home[w] = true
			if home.size() == 2:
				break
		var got: Array = home.keys()
		got.sort()
		assert_eq(got, [3, 57], "clearance %s: both reach their places" % clearance)


## Steps the men in `who` from the far end of the block in their own files, as
## test_a_braking_walker_comes_round_at_a_clearance_under_a_pitch does: half the way to where the
## arcs send them each tick, at most a wu, and not at all once within SoldierBodies.ARRIVE_EPS of
## it. Every other man stands on his place. Returns each walker's path, in the block's frame.
func _walk_braked(slots: PackedVector2Array, files: int, pitch: float, who: Array,
		clearance: float) -> Dictionary:
	var n: int = slots.size()
	var walkers := PackedByteArray()
	walkers.resize(n)
	var pos := PackedVector2Array(slots)
	var paths := {}
	for w in who:
		walkers[w] = 1
		pos[w] = Vector2(slots[w].x, -slots[w].y)
		paths[w] = PackedVector2Array([pos[w]])
	var home := {}
	for _t in range(3000):
		var out: PackedVector2Array = UnitFormation.apply_traverse_flank_arcs(slots, pos,
				Vector2.ZERO, 0.0, UnitFormation.identity_assignment(n), files, pitch, walkers,
				clearance)
		for w in who:
			var to_go: Vector2 = out[w] - pos[w]
			if to_go.length() > SoldierBodies.ARRIVE_EPS:
				pos[w] += (to_go * 0.5).limit_length(1.0)
			paths[w].append(pos[w])
			if pos[w].distance_to(slots[w]) <= SoldierBodies.ARRIVE_EPS:
				home[w] = true
		if home.size() == who.size():
			break
	return {"paths": paths, "home": home}


## Where each walker in `walk` stood within a body's width of a man standing in a flank's outermost
## file, in any rank but the two he walks along (the far rank he sets out from and his own).
## Entries read "man@tick".
func _brushes(slots: PackedVector2Array, walk: Dictionary) -> Array:
	var width: float = 2.0 * Unit.MARK_RADIUS
	var outer_left: float = -INF
	var outer_right: float = -INF
	for s in slots:
		outer_left = maxf(outer_left, -s.x)
		outer_right = maxf(outer_right, s.x)
	var out: Array = []
	for w in walk["paths"]:
		var path: PackedVector2Array = walk["paths"][w]
		for s in slots:
			if s.x != -outer_left and s.x != outer_right:
				continue
			if s.y == slots[w].y or s.y == -slots[w].y:
				continue
			for t in range(path.size()):
				if path[t].distance_to(s) < width:
					out.push_back("%d@%d" % [w, t])
					break
	return out


## Spacing 9.3 is not a float32 value, so man 3's place, half a pitch left of the centre line, is
## stored a hair further out than that. At half a pitch of clearance his lane then lies under a
## millionth of a wu past the point a pitch outside the outermost file, and a body that brakes
## within SoldierBodies.ARRIVE_EPS of where it is sent must still come round.
func test_a_braking_walker_comes_round_when_his_lane_lies_a_hair_past_the_turn() -> void:
	var files: int = 8
	var pitch: float = 9.3
	var slots: PackedVector2Array = UnitFormation.block_slots(59, files, pitch)
	var lane: float = slots[3].x - (float(files - 1) * 0.5 + 0.5) * pitch
	var outer_left: float = -INF
	for s in slots:
		outer_left = maxf(outer_left, -s.x)
	assert_gt(-lane, outer_left + pitch, "setup: his lane lies past the point he is clear")
	assert_lt(-lane, outer_left + pitch + SoldierBodies.ARRIVE_EPS, "setup: by under a brake")
	var walk: Dictionary = _walk_braked(slots, files, pitch, [3], 0.5)
	assert_eq(walk["home"].keys(), [3], "he reaches his place")


## At half a pitch of clearance, on a NORMAL pitch of two bodies' widths, men near their rank's
## centre have their lanes inside the point a pitch outside the outermost file. Going down the
## side, neither the rear rank of three's centre man (57) nor a centre man of the front rank (3)
## comes within a body's width of a man standing in the outermost file.
func test_a_walker_goes_down_outside_the_outermost_file() -> void:
	var files: int = 8
	var pitch: float = 4.0 * Unit.MARK_RADIUS
	var slots: PackedVector2Array = UnitFormation.block_slots(59, files, pitch)
	var walk: Dictionary = _walk_braked(slots, files, pitch, [57, 3], 0.5)
	var got: Array = walk["home"].keys()
	got.sort()
	assert_eq(got, [3, 57], "both reach their places")
	assert_eq(_brushes(slots, walk), [], "neither brushes the outermost file going down")


## In a block two files wide every man stands in an outermost file. At half a pitch of clearance
## the front rank's walkers still step out of their files before they go down the side, and come
## round.
func test_a_two_file_walker_steps_out_of_his_file() -> void:
	var files: int = 2
	var pitch: float = 4.0 * Unit.MARK_RADIUS
	var slots: PackedVector2Array = UnitFormation.block_slots(8, files, pitch)
	var walk: Dictionary = _walk_braked(slots, files, pitch, [0, 1], 0.5)
	var got: Array = walk["home"].keys()
	got.sort()
	assert_eq(got, [0, 1], "both reach their places")
	assert_eq(_brushes(slots, walk), [], "neither brushes his file's men going down")


## A block that holds one flank fixed stands off its centre: here 24 men on 8 files shifted two
## pitches right, so its right flank's outermost file stands 5.5 pitches right of the centre line
## and its left flank's 1.5 pitches left. A man is clear of the outermost file a pitch outside it,
## measured where it stands. The front rank's right-hand man, at the far end of the block in his
## own file, is still in it and goes out along his rank; its left-hand man, 3 pitches left of the
## centre line and so outside the left flank by more than a pitch, goes down the side.
func test_a_block_holding_one_flank_is_cleared_where_it_stands() -> void:
	var n: int = 24
	var files: int = 8
	var pitch: float = 9.0
	var slots: PackedVector2Array = UnitFormation.apply_frontage_anchor_offset(
			UnitFormation.block_slots(n, files, pitch), 2.0 * pitch)
	assert_eq(slots[7].x, 5.5 * pitch, "setup: man 7 stands at the right of the front rank")
	assert_eq(slots[0].x, -1.5 * pitch, "setup: man 0 stands at the left of the front rank")
	var walkers := PackedByteArray()
	walkers.resize(n)
	walkers[7] = 1
	walkers[0] = 1
	var pos := PackedVector2Array(slots)
	pos[7] = Vector2(slots[7].x, -slots[7].y)
	pos[0] = Vector2(-3.0 * pitch, -slots[0].y)
	var out: PackedVector2Array = UnitFormation.apply_traverse_flank_arcs(slots, pos,
			Vector2.ZERO, 0.0, UnitFormation.identity_assignment(n), files, pitch, walkers)
	assert_eq(out[7].y, pos[7].y, "the man still in the right flank's outermost file goes level")
	assert_gt(out[7].x, pos[7].x, "and out past it")
	assert_eq(out[0], Vector2(pos[0].x, slots[0].y), "the man clear of the left flank goes down")
