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


## A walker coming up to his lane stands near where the arcs send him, but not on his place, so the
## hold that waits for the ranks to re-form (Unit._reform_bodies_settled) does not end there. At a
## clearance of half a pitch, 59 men on 8 files, the rear rank of three's centre man (cell 57) has
## his lane half a pitch outside the outermost file, within touching distance at this pitch, so he
## walks level all the way to it. The front rank's centre men (cells 3 and 4) have theirs a pitch
## out, past touching distance plus the half wu, so they are sent on to the foot. Every walker is
## set half a wu short of where he is sent along his rank. Those then sent on are set back on their
## places, as is every other man; only the man of cell 57 stands within the settle reading of
## where he is sent. With him then on his place, the ranks have re-formed.
func test_a_walker_near_his_lane_has_not_re_formed() -> void:
	var u := _make(59, false)
	u.set("traverse_arc_clearance", 0.5)
	var walkers: Array = _re_square(u, false)
	var pitch: float = u.file_pitch_wu()
	var contact: float = 2.0 * Unit.MARK_RADIUS
	assert_lte(0.5 * pitch, contact, "setup: cell 57's lane lies within touching distance")
	assert_gt(pitch - 0.5, contact, "setup: cells 3 and 4 are past it half a wu short of theirs")
	var cells: PackedInt32Array = _pairing(u, false)
	var expected: Array = []
	for w in walkers:
		if cells[w] == 57:
			expected.push_back(w)
	assert_eq(expected.size(), 1, "setup: the man of cell 57 walks")
	# Called by name, so this file loads on a tree whose soldier_world_slots takes no arcs flag.
	var places: PackedVector2Array = u.call("soldier_world_slots", u.soldiers, true, false)
	var sent: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	for w in walkers:
		var to_go: Vector2 = sent[w] - u._sim_soldier_pos[w]
		assert_gt(to_go.length(), Unit.REFORM_SETTLE_EPS, "setup: walker %d is sent out" % w)
		u._sim_soldier_pos[w] = sent[w] - to_go.normalized() * 0.5
	var near: Array = []
	var sent_now: PackedVector2Array = u.soldier_world_slots(u.soldiers)
	for w in walkers:
		if u._sim_soldier_pos[w].distance_to(sent_now[w]) <= Unit.REFORM_SETTLE_EPS:
			near.push_back(w)
		else:
			u._sim_soldier_pos[w] = places[w]
	assert_eq(near, expected, "setup: the man of cell 57 stands within the settle reading of his mark")
	assert_false(u._reform_bodies_settled(), "near his lane he has not re-formed")
	for w in near:
		u._sim_soldier_pos[w] = places[w]
	assert_true(u._reform_bodies_settled(), "on his place he has")


## A walker on the centre cell of an odd rank (the rear rank of three in 59 men on 8 files, his
## whole rank walking), stepping each tick a wu toward where the arcs send him from where he stands.
## With a clearance of half a pitch his lane lies half a pitch outside the outermost file; he walks
## out to it, then down the side, and reaches his place, as he does at the default clearance.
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
## at half a pitch his lane lies half a pitch outside the outermost file. Man 3 holds a centre cell
## of the front rank, half a pitch off the centre line, so at half a pitch his lane lies a pitch
## outside it. Neither reaches his lane exactly; both must still come round to their places.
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


## The x of the first place on walker `w`'s path, in a _walk_braked walk, off the far rank he set
## out along: one step on from where he turned down the side (_turn). NAN if he never left it.
func _column(walk: Dictionary, w: int) -> float:
	var path: PackedVector2Array = walk["paths"][w]
	for p in path:
		if p.y != path[0].y:
			return p.x
	return NAN


## Where walker `w` of a _walk_braked walk turned down the side: the x of the last place on his
## path on the far rank he set out along, from which the arcs sent him down. NAN if he never left
## it.
func _turn(walk: Dictionary, w: int) -> float:
	var path: PackedVector2Array = walk["paths"][w]
	for t in range(1, path.size()):
		if path[t].y != path[0].y:
			return path[t - 1].x
	return NAN


## Where walker `w` of a _walk_braked walk came down the side to: the x of the first place on his
## path within half a pitch of his own rank (WalkersGoIn.is_round), where he turns in. NAN if he
## never got there.
func _end_column(walk: Dictionary, slots: PackedVector2Array, pitch: float, w: int) -> float:
	for p in walk["paths"][w]:
		if WalkersGoIn.is_round(p, slots[w], pitch):
			return p.x
	return NAN


## The outermost file's slot line on a flank (`side` -1 left, 1 right), as a distance out from the
## block's centre line.
func _edge(slots: PackedVector2Array, side: float) -> float:
	var edge: float = -INF
	for s in slots:
		edge = maxf(edge, s.x * side)
	return edge


## Walker `w`'s lane at `clearance`, as the arcs lay it: his place moved out round his own flank by
## the widest rank's half-width plus the clearance, in pitches.
func _lane(slots: PackedVector2Array, files: int, pitch: float, w: int, side: float,
		clearance: float) -> float:
	return slots[w].x + side * (float(files - 1) * 0.5 + clearance) * pitch


## The spacing between float32 values at `v`: 2 to the power of v's binary exponent less 23, the
## bits of a float32's fraction. A Vector2 coordinate is a float32, so it is stored to within half
## this of the value it was given.
func _f32_ulp(v: float) -> float:
	return pow(2.0, floorf(log(absf(v)) / log(2.0)) - 23.0)


## The pitch is the float32 value next above touching distance (a body's width), so at half a pitch
## of clearance man 3's lane, a pitch outside the outermost file, lies past the touching point by
## less than float32 rounding at his lane. A braking body stops within SoldierBodies.ARRIVE_EPS
## of where it is sent, so it never reaches the touching point; he turns down because his body
## reads arriving in his lane, inside touching distance by under ARRIVE_EPS, and must come round.
func test_a_braking_walker_comes_round_when_his_lane_lies_a_hair_past_the_turn() -> void:
	var files: int = 8
	var contact: float = 2.0 * Unit.MARK_RADIUS
	var pitch: float = contact + _f32_ulp(contact)
	var slots: PackedVector2Array = UnitFormation.block_slots(59, files, pitch)
	var lane: float = -_lane(slots, files, pitch, 3, -1.0, 0.5)
	var touch: float = _edge(slots, -1.0) + contact
	assert_gt(lane, touch, "setup: his lane lies past the touching point")
	assert_lte(lane - touch, _f32_ulp(lane), "setup: by no more than float32 rounding at his lane")
	var walk: Dictionary = _walk_braked(slots, files, pitch, [3], 0.5)
	assert_eq(walk["home"].keys(), [3], "he reaches his place")
	var turn: float = -_column(walk, 3)
	var end: float = -_end_column(walk, slots, pitch, 3)
	assert_between(turn, lane - SoldierBodies.ARRIVE_EPS, touch,
		"he turns down as his body reads arriving in his lane, inside touching distance")
	assert_between(end, turn, lane, "he comes down toward his lane, outward, never past it")


## At a clearance of a pitch, on a NORMAL pitch of two bodies' widths, the rear rank of three's
## centre man (57) has his lane a pitch outside the outermost file and a centre man of the front
## rank (3) a pitch and a half. Going down the side, neither comes within a body's width of a man
## standing in the outermost file. At half a pitch man 3's lane lies a pitch out, far past touching
## distance, and he too goes down clear. Man 57's lane at half a pitch lies exactly a body's width
## out, and his braking body may turn inside touching distance (the function's doc gives the
## boundary: he turns at touching distance or beyond where his lane lies touching distance plus
## ARRIVE_EPS or more out). Here his lane lies four float32 spacings past that boundary, the
## spacings taken at his lane, so float32 rounding of his place and his lane cannot carry it back
## inside. Walking level he is sent to his lane, so each step lands short of it; he turns at the
## first that stands at or past touching distance, which is then at least touching distance and
## less than touching distance plus ARRIVE_EPS plus those spacings out, short of his lane. He goes
## down clear.
func test_a_walker_goes_down_outside_the_outermost_file() -> void:
	var files: int = 8
	var pitch: float = 4.0 * Unit.MARK_RADIUS
	var contact: float = 2.0 * Unit.MARK_RADIUS
	var slots: PackedVector2Array = UnitFormation.block_slots(59, files, pitch)
	var touch: float = _edge(slots, -1.0) + contact
	var past: float = 4.0 * _f32_ulp(touch + SoldierBodies.ARRIVE_EPS)
	var boundary: float = (contact + SoldierBodies.ARRIVE_EPS + past) / pitch
	var cases: Array = [[[57, 3], 1.0], [[3], 0.5], [[57], boundary]]
	for c in cases:
		var who: Array = c[0]
		var walk: Dictionary = _walk_braked(slots, files, pitch, who, c[1])
		var got: Array = walk["home"].keys()
		got.sort()
		var want: Array = who.duplicate()
		want.sort()
		assert_eq(got, want, "clearance %s: they reach their places" % c[1])
		assert_eq(_brushes(slots, walk), [],
			"clearance %s: none brushes the outermost file going down" % c[1])
	var at: Dictionary = _walk_braked(slots, files, pitch, [57], boundary)
	var lane: float = -_lane(slots, files, pitch, 57, -1.0, boundary)
	assert_gte(lane, touch + SoldierBodies.ARRIVE_EPS, "setup: his lane lies past the boundary")
	assert_between(-_turn(at, 57), touch, lane,
		"at the boundary he turns at touching distance or beyond, short of his lane")


## Where each walker in `walk`, going down the side (from leaving the far rank he set out along
## until within half a pitch of his own, WalkersGoIn.is_round), stood within a body's width of a
## man standing in a flank's outermost file, in any rank. Entries read "man@step", the step counted
## along his descent.
func _descent_brushes(slots: PackedVector2Array, pitch: float, walk: Dictionary) -> Array:
	var width: float = 2.0 * Unit.MARK_RADIUS
	var outer_left: float = _edge(slots, -1.0)
	var outer_right: float = _edge(slots, 1.0)
	var out: Array = []
	for w in walk["paths"]:
		var path: PackedVector2Array = walk["paths"][w]
		var descent := PackedVector2Array()
		for p in path:
			if WalkersGoIn.is_round(p, slots[w], pitch):
				break
			if p.y != path[0].y:
				descent.append(p)
		for s in slots:
			if s.x != -outer_left and s.x != outer_right:
				continue
			for t in range(descent.size()):
				if descent[t].distance_to(s) < width:
					out.push_back("%d@%d" % [w, t])
					break
	return out


## In shield wall and testudo a foot pitch is narrower than a body (0.75 and 0.6 of its width),
## so a man walking along a rank is within a body of the ranks beside it; only his descent is
## measured. At the default clearance of two pitches the rear rank of three's centre man (57) and
## a centre man of the front rank (3) turn down the side once a body's width clear of the
## outermost file (touching distance), and from there only edge outward toward their lanes, which
## lie (|lateral| + 2) pitches out, 1.2 bodies at the least: neither comes within a body of it.
func test_a_walker_in_a_tight_spacing_goes_down_clear_of_the_outermost_file() -> void:
	var files: int = 8
	for scale in [Unit.SHIELD_WALL_SPACING_SCALE, Unit.TESTUDO_SPACING_SCALE]:
		var pitch: float = Unit.FORMATION_SPACING * scale
		assert_lt(pitch, 2.0 * Unit.MARK_RADIUS, "setup: scale %s: a pitch is under a body" % scale)
		var slots: PackedVector2Array = UnitFormation.block_slots(59, files, pitch)
		var walk: Dictionary = _walk_braked(slots, files, pitch, [57, 3],
				UnitFormation.TRAVERSE_ARC_CLEARANCE)
		var got: Array = walk["home"].keys()
		got.sort()
		assert_eq(got, [3, 57], "scale %s: both reach their places" % scale)
		for w in [57, 3]:
			assert_false(is_nan(_column(walk, w)), "scale %s: man %d goes down the side" % [scale, w])
		assert_eq(_descent_brushes(slots, pitch, walk), [],
			"scale %s: neither comes within a body of the outermost file going down" % scale)


## The clearance sets the lane a walker heads down the side toward, (|lateral| + clearance) pitches
## outside the outermost file. Man 57 holds the centre cell of the rear rank of three. Standing at
## the touching point on his far rank he is sent exactly to the foot of that lane. Walking, he
## turns down where he is clear of the outermost file by touching distance, or in his lane where
## that lies no farther out, and comes down toward the foot, never past it: so the column he comes
## down to, where he turns in, moves out with the clearance.
func test_the_descent_column_moves_with_the_clearance() -> void:
	var n: int = 59
	var files: int = 8
	var pitch: float = 9.0
	var slots: PackedVector2Array = UnitFormation.block_slots(n, files, pitch)
	var walkers := PackedByteArray()
	walkers.resize(n)
	walkers[57] = 1
	var prev: float = -INF
	for clearance in [1.0, UnitFormation.TRAVERSE_ARC_CLEARANCE, 3.5]:
		var pos := PackedVector2Array(slots)
		pos[57] = Vector2(-(_edge(slots, -1.0) + 2.0 * Unit.MARK_RADIUS), -slots[57].y)
		var out: PackedVector2Array = UnitFormation.apply_traverse_flank_arcs(slots, pos,
				Vector2.ZERO, 0.0, UnitFormation.identity_assignment(n), files, pitch, walkers,
				clearance)
		var foot := Vector2(slots[57].x - (float(files - 1) * 0.5 + clearance) * pitch, slots[57].y)
		assert_eq(out[57], foot, "clearance %s: at the touching point, to his lane's foot" % clearance)
		var walk: Dictionary = _walk_braked(slots, files, pitch, [57], clearance)
		assert_eq(walk["home"].keys(), [57], "clearance %s: he reaches his place" % clearance)
		var lane: float = -_lane(slots, files, pitch, 57, -1.0, clearance)
		var turn: float = -_column(walk, 57)
		var end: float = -_end_column(walk, slots, pitch, 57)
		# At a pitch his lane lies exactly touching distance out: he turns there as his body
		# reads arriving (SoldierBodies.ARRIVE_EPS short of it at most).
		var touch: float = _edge(slots, -1.0) + 2.0 * Unit.MARK_RADIUS
		assert_gte(turn, minf(touch, lane) - SoldierBodies.ARRIVE_EPS,
			"clearance %s: he turns down clear by touching distance, or in his lane" % clearance)
		assert_between(end, turn, lane, "clearance %s: he comes down toward his lane, %s, to %s" \
				% [clearance, lane, end])
		assert_gt(end, prev, "clearance %s: farther out than at a smaller clearance" % clearance)
		prev = end


## A walker does not stop at the corner. In _walk_braked a body steps half the way to where it is
## sent, at most a wu, so it slows only as it closes on that point. At the default clearance the
## rear rank of three's centre man (57) and a centre man of the front rank (3) are sent on past
## the point where they turn down the side, so from leaving the far rank until within half a pitch
## of their own (WalkersGoIn.is_round) every step is the full wu, the harness's own pace. A full
## step reads off its float32 positions within the sum of three roundings, u being half the
## float32 spacing at 1 (each float32 operation is off by at most u of its result):
## - limit_length cuts the stride to one wu as v / |v|: |v| is a square root of a sum of two
##   squares, off by at most 2u (u for each square and the sum, halved by the root, and u for
##   the root), and each divided coordinate by u more, so the stride's length is off by 3u.
## - path[t - 1] is the stored position itself; path[t] is it plus the stride, each coordinate
##   rounded to within half a float32 spacing at its size (_f32_ulp), so the step is off by at
##   most root two over two spacings at the larger coordinate of path[t].
## - distance_to subtracts the coordinates, each difference under two wu and so off by at most
##   half a spacing at 1 (root two over two in length), then takes a root of a sum of squares,
##   off by 2u more.
func test_a_walker_does_not_stop_at_the_corner() -> void:
	var u: float = 0.5 * _f32_ulp(1.0)
	var files: int = 8
	var pitch: float = 9.0
	var slots: PackedVector2Array = UnitFormation.block_slots(59, files, pitch)
	var walk: Dictionary = _walk_braked(slots, files, pitch, [57, 3],
			UnitFormation.TRAVERSE_ARC_CLEARANCE)
	var got: Array = walk["home"].keys()
	got.sort()
	assert_eq(got, [3, 57], "both reach their places")
	for w in [57, 3]:
		var path: PackedVector2Array = walk["paths"][w]
		var short := []
		for t in range(1, path.size()):
			if WalkersGoIn.is_round(path[t - 1], slots[w], pitch):
				break
			var step: float = path[t].distance_to(path[t - 1])
			var size: float = maxf(absf(path[t].x), absf(path[t].y))
			var rounding: float = 3.0 * u + sqrt(2.0) * 0.5 * _f32_ulp(size) \
					+ sqrt(2.0) * u + 2.0 * u
			if absf(step - 1.0) > rounding:
				short.push_back("%d: %.4f" % [t, step])
		assert_eq(short, [], "man %d keeps his full pace round the corner" % w)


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
## and its left flank's 1.5 pitches left. A man's lane is laid off his own place, so it lies
## (|lateral| + clearance) pitches outside the outermost file where that file stands: 5.5 pitches
## at the default clearance for the front rank's outer men, at 11 pitches right and 7 left of the
## centre line. The front rank's right-hand man, at the far end of the block in his own file, goes
## out along his rank toward his lane. Its left-hand man, 3 pitches left of the centre line, is
## clear of the left flank's outermost file by more than touching distance, though short of his
## lane, so he heads for its foot; standing in his lane he heads straight down it.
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
	assert_eq(out[7], Vector2(11.0 * pitch, pos[7].y), "to his lane, 5.5 pitches outside it")
	assert_gt(-pos[0].x, 1.5 * pitch + 2.0 * Unit.MARK_RADIUS, "setup: man 0 is clear by touching")
	assert_eq(out[0], Vector2(-7.0 * pitch, slots[0].y),
		"the man clear of the left flank but short of his lane heads for its foot")
	pos[0] = Vector2(-7.0 * pitch, -slots[0].y)
	out = UnitFormation.apply_traverse_flank_arcs(slots, pos, Vector2.ZERO, 0.0,
			UnitFormation.identity_assignment(n), files, pitch, walkers)
	assert_eq(out[0], Vector2(pos[0].x, slots[0].y), "in his lane he goes down")
