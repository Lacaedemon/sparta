class_name DemoDefects
extends RefCounted
## Deterministic defect metrics over a dumped state transcript: the algorithmic core of
## demo review. Every function here is pure (plain values in, plain values out -- no
## SceneTree, no RNG, no wall clock), so the whole module is directly GUT-testable and
## produces identical verdicts on every run of the same transcript.
##
## Must not reference Unit (or any script that uses the Settings autoload): this file
## is loaded by analyze_transcript.gd under bare `godot -s`, which has no autoloads.
## DistanceLegend is a leaf (WorldScale only) and is safe to preload. The HUD
## caption rebuild preloads it at the formation-label helpers below, not here,
## so this class docstring stays one block.
##
## The input is the per-tick snapshot series a FULL state dump produces
## (SPARTA_DEMO_STATE_FULL=1 -- see tools/demo/DemoState.gd): each unit carries its
## actual body positions (`soldiers_full.pos`), the relations of its grid
## (`soldiers_full.relations` -- who stands behind and beside whom, see DemoRelations), its slot
## grid (`soldiers_full.slots`, read only by the slot-based `expect` fields), and the
## per-unit motion constants thresholds derive from (`motion_ref`). A man's place is his
## identity, not a point of the world, so the men are judged against the men they follow:
##
##   1. FOLLOW ERROR: the RMS error of each man from the place behind his leader and of
##      each man's interval to his dressing man, after the one rotation the men's relations
##      share is fitted from the men themselves (DemoRelational) -- smear and scramble
##      irrespective of any turn, shift or fold of the grid.
##   2. MISSLOT: men standing behind another man than their own leader, once the men stand
##      in their places.
##   3. SPACING: nearest-neighbour distances against the unit's own formation spacing --
##      compression (blobbing) and body overlap.
##
## plus per-series checks that need no reference geometry: facing whipsaw (direction
## reversals while marching), facing flutter (back-to-back small reversals on dense
## samples while marching out of contact), sustained super-physical per-soldier speed vs the
## unit's own gait caps, men who turn their bodies faster than a man can (DemoTurns), and route
## crossings (men swapping sides, and men of one file walking through each other).
##
## Thresholds are expressed as fractions of the unit's OWN dumped constants (body
## radius for the physical-contact floors, grid pitch for the grid-deviation ones,
## gaits for speed), never absolute world-unit literals, so a retune of the sim
## retunes the verdicts with it. The grid/spacing checks -- and path_crossing,
## which needs both ends of a step admitted -- judge only the samples
## judged_mask() admits: samples in enemy CONTACT are exempt (melee press
## legitimately compresses and scrambles a block), as are ROUTING samples,
## samples adjacent to a contact flip, the sample right after a casualty
## compaction, and lone survivors -- see judged_mask's own doc for each
## rationale, including why contact reads `engaged` OR `in_enemy_contact`
## rather than `engaged` alone.

## Spacing floors derive from BODY GEOMETRY, not grid pitch: pitch is where the
## formation posts its slots, the body radius is how close two men can physically
## stand, and the two only coincide on isotropic foot grids (0.45 m pitch, 0.45 m
## body). Deriving from pitch scaled the floors up with cavalry's roomy grid and
## flagged ordinary combat press as defects. `two_bodies` below is the summed
## radii of a touching pair (2r) read from motion_ref, with a spacing/2-per-radius
## fallback for transcripts dumped before the field existed (exact for every
## current type, where min-pitch happens to equal the body diameter).
##
## Median-neighbour compression below this fraction of two touching bodies'
## summed radii, sustained for MIN_SUSTAIN consecutive judged samples, is a blob
## verdict -- bodies stacked well inside each other on MEDIAN, not merely packed.
const BLOB_BODY_FRAC := 0.5
## ...floored at this fraction of the grid pitch, so a genuine collapse on a
## roomy grid still fires even for hypothetical types with bodies much smaller
## than their pitch.
const BLOB_PITCH_FRAC := 0.25
## Min-neighbour distance below this fraction of two touching bodies' summed
## radii means two soldiers effectively share ground -- an overlap verdict on
## any single judged sample.
const OVERLAP_BODY_FRAC := 0.25
## Follow error (RMS of every man's error from his place behind his leader and beside his
## dressing man) above this fraction of formation spacing, sustained pre-contact, is a
## scramble/smear verdict.
const FOLLOW_RMS_FRAC := 0.75
## Facing direction reversals (sign flips of the per-sample rotation, each at least
## WHIPSAW_MIN_SWING) beyond this count, over samples where the unit is MOVING, is a
## whipsaw verdict. Calibrated against a legitimate S-shaped terrain detour, which
## produces up to three genuine direction changes over a march (onto the corridor,
## around the far corner, back onto the target); pathological whipsaw (the march-swirl
## signature) oscillates well past that.
const WHIPSAW_MAX_REVERSALS := 4
const WHIPSAW_MIN_SWING_DEG := 10.0
## Facing flutter: the small-amplitude counterpart of whipsaw. A defect can flip the facing
## back and forth every tick by well under WHIPSAW_MIN_SWING_DEG (a wide block's throttled
## pivot caps each swing near half a degree), which the whipsaw count never sees. Over
## MOVING samples out of contact (engaged or in enemy contact samples are skipped, as
## contact jitter is not a steering defect) no more than FLUTTER_MAX_GAP_TICKS apart, more
## than FLUTTER_MAX_RUN reversals in a row, each step at least FLUTTER_MIN_SWING_DEG, is a
## flutter verdict. A turn, or an S-curve's few direction changes, rarely reverses on
## consecutive samples; calibrated on the dense (per-tick) march transcripts the demo
## inputs carry. A sub-floor step pauses a run rather than ending it, for as long as the gap
## allows: a dump rounds the facing to 0.01 (about 0.57 degrees), so a block on a slow curve
## shows single steps of that size far apart, now one way and now the other. A heading that rests
## on such an edge shows them back to back, so a step no larger than the rounding can make is read
## off the slot grid's front instead, which the dump writes to 0.0001 (finer_headings). Sparse transcripts
## (60-tick samples) never qualify, and a period-2 flip only shows on per-tick samples.
const FLUTTER_MIN_SWING_DEG := 0.1
const FLUTTER_MAX_GAP_TICKS := 4
const FLUTTER_MAX_RUN := 3
## The largest step (degrees) that rounding alone can put between two facings dumped to 0.01: each is off
## by up to half of that on both axes.
const FACING_ROUNDING_DEG := 0.82
## A soldier moving faster than this multiple of the unit's own sprint, sustained for
## MIN_SUSTAIN consecutive samples, is super-physical (a single-sample spike is a
## legitimate knockback/contact impulse and exempt). Read from GaitLimits.gd -- the leaf
## script SoldierBodies.step()'s own engine-side clamp reads too -- rather than a second
## hand-kept copy of the fraction, so the metric's threshold and the engine's physical
## ceiling can never drift apart.
## Positions in transcripts round to DemoState's coordinate precision, which can add up to
## speed_quantization_margin(dt) worst-case measurement error to a soldier moving at the cap;
## the check admits that rounding allowance before judging speed super-physical, and the
## reported threshold includes it.
const GaitLimitsRef = preload("res://scripts/GaitLimits.gd")
const SUPERPHYSICAL_SPEED_FRAC := GaitLimitsRef.SUPERPHYSICAL_SPEED_FRAC
## Must match DemoState.POSITION_DECIMAL_PLACES; cannot preload DemoState here because it pulls Unit.gd and Settings autoload into bare godot -s.
const POSITION_DECIMAL_PLACES := 2
## Dump position quantum (wu) derived from DemoState's coordinate rounding.
const POSITION_QUANTUM: float = pow(10.0, -float(POSITION_DECIMAL_PLACES))
## Samples after the last contact sample that stay exempt from grid-shape judgments,
## allowing a disengaging unit time to re-form.
const CONTACT_SETTLE_SAMPLES := 2
## More than this fraction of a unit's soldiers standing behind some OTHER man than their own
## leader (the nearest man ahead in their column), or in the place of their dressing man as he
## stands in theirs, sustained pre-contact, is a misslot verdict: the men settled behind the wrong
## men (rank/flank swapping). Each man's column and places are read in the frame his own
## neighbours' relations fit (DemoRelational.local_turns), so a turn the whole block shares cannot
## fire it, nor can a grid that looks the same half a turn round. A man still walking to his
## place in a drill under way is left out of the fraction until he has taken it.
## Identity is only meaningful once the men are actually STANDING on their grid: while a block is
## in transit (a reshape, a march re-form) each man is between places and "whose place is
## nearest" is noise. So the fraction only counts on samples where the men stand on the grid
## whoever stands where (the mean distance from each man to the nearest place, and from each
## place to the nearest man, is within MISSLOT_SETTLED_FRAC of the spacing: DemoGridMatch), and
## so can still read a scramble, which a gate on each man's own error would hide.
const MISSLOT_MAX_FRAC := 0.25
const MISSLOT_SETTLED_FRAC := 0.25
## A drill whose men still following have all stayed so and have all stood still, over at least
## this many seconds at the end of the clip (so across two samples or more) is reported stalled
## (drill_stalled_verdict). Shorter, the clip may only have stopped sampling between two men
## taking their places. Measured on seed run 0 over all 263 clips, and on seed runs 1-4 over every
## clip where men still walk in a drill and every clip whose misslotted reading changed: only
## explicatio-held-against-rock-1967 (men the rock holds short, as its clip comment says)
## was reported, on every seed run. explicatio-files-first-rock-2011, added since, is reported too
## (men the rock holds short, as its clip comment says); both were re-measured on seed run 0
## on 2026-12-13.
const DRILL_STALL_SECONDS := 1.0
## How far a man may move, as a fraction of the grid pitch, and still count as standing while a
## drill is judged stalled (DemoDrill.stalled_out_of_place, drill_stalled_verdict).
const DRILL_STILL_FRAC := 0.05
## ...and only while the men stand still among themselves: the median speed of a man relative to
## the block's own drift (wu/s) is within this fraction of the unit's walk speed. Men walking up
## into the places a reflow or a re-deal gave them stand on the grid, behind other men than
## their leaders, for as long as they walk; men who stay there are the swap.
const MISSLOT_STILL_FRAC := 0.25
## Two soldiers whose routes cross swapped sides on the way to wherever they were going,
## rather than each walking to the nearest place that needed filling. Routes are measured
## in the block's own co-rotating frame (the rigid motion the whole block shares is
## removed first), so a wheel, a march, or an about-face cannot manufacture crossings.
## Only residual travel beyond this fraction of the grid pitch counts as a route at all --
## shorter residuals are jostle under press, not a journey across the block.
const CROSS_MIN_TRAVEL_FRAC := 0.5
## More than this fraction of a unit's soldiers taking crossing routes between two
## consecutive judged samples is a crossing verdict. An assignment minimizing total travel
## provably has no crossing straight-line paths -- swapping any crossing pair shortens the
## total -- so this is a direct reading of how far a reshape's slot assignment sits from
## optimal, not a proxy for it.
## Sized against the catalog rather than guessed: a legitimate big reshape (a schiltron
## forming, a square reform under the proximity pairing that fixed it) peaks around 0.14
## of the block and then goes quiet, while a reshape whose slots are dealt by array index
## holds a fifth to a half of the block on crossing routes for sample after sample. Pure
## translations and turns read a flat zero. Hence a threshold just above the healthy peak,
## plus MIN_SUSTAIN: both discriminators have to agree before a verdict fails.
const CROSS_MAX_FRAC := 0.15
## Consecutive-sample count that turns a transient reading into a sustained verdict.
const MIN_SUSTAIN := 2


## Nearest-neighbour distance stats for one body array. O(n^2), fine at regiment sizes.
static func nnd_stats(positions: Array) -> Dictionary:
	var n: int = positions.size()
	if n < 2:
		return {"min": 0.0, "median": 0.0}
	var nnds: Array = []
	for i in range(n):
		var best := INF
		for j in range(n):
			if i == j:
				continue
			var d: float = _vec(positions[i]).distance_to(_vec(positions[j]))
			best = minf(best, d)
		nnds.append(best)
	nnds.sort()
	return {"min": nnds[0], "median": nnds[floori(n / 2.0)]}


## Best-fit rigid transform (2-D Kabsch/Procrustes, rotation + translation, no scale)
## from `slots` onto `positions`: the fitted angle is the block's true physical
## orientation relative to its ordered grid, and the residual RMS is the shape error
## that remains after granting the block that rotation -- scramble, not turning.
static func kabsch_fit(slots: Array, positions: Array) -> Dictionary:
	var n: int = mini(slots.size(), positions.size())
	if n == 0:
		return {"angle": 0.0, "residual_rms": 0.0}
	var slot_c := Vector2.ZERO
	var pos_c := Vector2.ZERO
	for i in range(n):
		slot_c += _vec(slots[i])
		pos_c += _vec(positions[i])
	slot_c /= n
	pos_c /= n
	# Optimal rotation maximizes sum(dot(R*s_i, p_i)) -> theta = atan2(sum cross, sum dot).
	var dot_sum := 0.0
	var cross_sum := 0.0
	for i in range(n):
		var s: Vector2 = _vec(slots[i]) - slot_c
		var p: Vector2 = _vec(positions[i]) - pos_c
		dot_sum += s.dot(p)
		cross_sum += s.cross(p)
	var angle: float = atan2(cross_sum, dot_sum)
	var sq_err := 0.0
	for i in range(n):
		var s: Vector2 = (_vec(slots[i]) - slot_c).rotated(angle) + pos_c
		sq_err += s.distance_squared_to(_vec(positions[i]))
	return {"angle": angle, "residual_rms": sqrt(sq_err / n)}


## How many soldiers stand strictly closer to some OTHER soldier's slot than to their
## own. The slot-based count, kept as an informational reading of a slot grid: the relief
## corridor's spread budget is tuned against it (test_relief_corridor.gd). The misslotted
## verdict does not read it; it reads the men behind the wrong man (DemoRelational), which
## a fold or an anchor shift of the grid cannot disturb (a re-deal it forgives only by the transit window). Callers that want
## turning-tolerant counts pass FIT-ALIGNED slots (see aligned_slots).
static func misslotted_count(slots: Array, positions: Array) -> int:
	var n: int = mini(slots.size(), positions.size())
	var count := 0
	for i in range(n):
		var own: float = _vec(positions[i]).distance_squared_to(_vec(slots[i]))
		for j in range(n):
			if j == i:
				continue
			if _vec(positions[i]).distance_squared_to(_vec(slots[j])) < own:
				count += 1
				break
	return count


## The slot grid carried onto the bodies by kabsch_fit's own best rigid transform:
## rotate about the slot centroid by the fitted angle, then translate the centroid onto
## the body centroid. Comparing bodies against THESE slots isolates identity questions
## (who stands where) from the block's overall rotation/translation state.
static func aligned_slots(slots: Array, positions: Array, fit: Dictionary) -> Array:
	var n: int = mini(slots.size(), positions.size())
	if n == 0:
		return []
	var slot_c := Vector2.ZERO
	var pos_c := Vector2.ZERO
	for i in range(n):
		slot_c += _vec(slots[i])
		pos_c += _vec(positions[i])
	slot_c /= n
	pos_c /= n
	var out: Array = []
	var angle: float = float(fit["angle"])
	for i in range(n):
		var p: Vector2 = (_vec(slots[i]) - slot_c).rotated(angle) + pos_c
		out.append([p.x, p.y])
	return out


## Direction reversals in a facing-angle series: sign flips between consecutive
## rotation steps, counting only swings of at least `min_swing` radians on each side
## of the flip (sub-threshold jitter is not a reversal). `running` is filled with the count up to
## each angle.
static func facing_reversals(angles: Array, min_swing: float, running: Array = []) -> int:
	var reversals := 0
	running.resize(angles.size())
	running.fill(0)
	var prev_step := 0.0
	for i in range(1, angles.size()):
		running[i] = reversals
		var step: float = angle_difference(float(angles[i - 1]), float(angles[i]))
		if absf(step) < min_swing:
			continue
		if prev_step != 0.0 and signf(step) != signf(prev_step):
			reversals += 1
		running[i] = reversals
		prev_step = step
	return reversals


## The headings `angles` (rad), each step between them no larger than the dump's rounding can make replaced
## by the step the slot grid's front took (`fronts`, rad, NAN where a dump has none), if that is as small.
## The grid turns with the heading while a block marches, and its front is written much more finely. A
## larger step of the front is a new deal of the men's places, not a turn, and a front that has not moved
## at all is held while the heading turns.
static func finer_headings(angles: Array, fronts: Array, rounding: float = deg_to_rad(FACING_ROUNDING_DEG)) -> Array:
	var out: Array = angles.slice(0, 1)
	for i in range(1, angles.size()):
		var step: float = angle_difference(float(angles[i - 1]), float(angles[i]))
		var finer: float = angle_difference(float(fronts[i - 1]), float(fronts[i]))
		if absf(step) <= rounding and finer != 0.0 and absf(finer) <= rounding:   # false for NAN
			step = finer
		out.append(float(out[i - 1]) + step)
	return out


## Longest run of back-to-back facing reversals (each rotation step at least `min_swing`,
## alternating sign with the last step that cleared the floor) across consecutive samples
## no more than `max_gap` ticks apart. A gap wider than `max_gap` ends a run, whether between
## two samples or between two steps: a sub-floor step is skipped without ending the run, but a
## block that holds its facing for longer than that, and then turns the other way, does not flip.
## `ticks` and `angles` are index-aligned. `running` is filled with the longest run up to each sample.
static func longest_flutter_run(ticks: Array, angles: Array, min_swing: float, max_gap: int,
		running: Array = []) -> int:
	var best := 0
	running.resize(angles.size())
	running.fill(0)
	var run := 0
	var prev_step := 0.0
	var prev_tick := 0
	for i in range(1, angles.size()):
		running[i] = best
		if int(ticks[i]) - int(ticks[i - 1]) > max_gap:
			run = 0
			prev_step = 0.0
			continue
		var step: float = angle_difference(float(angles[i - 1]), float(angles[i]))
		if absf(step) < min_swing:
			continue   # a held or sub-floor step pauses the run; it does not end it
		if prev_step != 0.0 and signf(step) != signf(prev_step) \
				and int(ticks[i]) - prev_tick <= max_gap:
			run += 1
			best = maxi(best, run)
			running[i] = best
		else:
			run = 0
		prev_step = step
		prev_tick = int(ticks[i])
	return best


## Fastest per-soldier speed (wu/s) between two consecutive body arrays sampled
## `dt_ticks` physics ticks apart. Index-aligned; a casualty compaction between the two
## samples makes indexes disagree, so callers skip sample pairs whose counts differ.
static func max_soldier_speed(prev: Array, cur: Array, dt_ticks: int, tps: float = 60.0) -> float:
	var n: int = mini(prev.size(), cur.size())
	if n == 0 or dt_ticks <= 0:
		return 0.0
	var dt: float = float(dt_ticks) / tps
	var best := 0.0
	for i in range(n):
		best = maxf(best, _vec(prev[i]).distance_to(_vec(cur[i])) / dt)
	return best


## Whether a drill under way at the clip's end has stalled, as a reported status, never a failure:
## a verdict that passes and carries `warn` true when the men still following (`following_men`)
## number the same, more than none, at every sample of a run that ends the clip and spans at least
## DRILL_STALL_SECONDS at `tps` ticks a second (so two samples or more), and no man of the block stands
## more than `still` (wu) from where he stands at the end: the last men of a drill under way may walk
## for longer than that before one of them arrives. Its men are left out of
## misslotted, and are judged by drill_out_of_place (DemoDrill), which fails for men out of their
## places; a stall with every man on his place is only reported here. A drill
## that began at the last sample, a single sample, or final samples closer than DRILL_STALL_SECONDS
## say nothing of a stall and are not reported. `worst` is the men still following at the end.
static func drill_stalled_verdict(uid: int, s: Dictionary, still: float, tps: float = 60.0) -> Dictionary:
	var fm: Array = s["following_men"]
	var ticks: Array = s["ticks"]
	var last: int = int(fm[-1]) if not fm.is_empty() else 0
	var first: int = fm.size() - 1
	while first > 0 and int(fm[first - 1]) == last \
			and DemoDrill.all_still(s["pos"][first - 1], s["pos"][-1], still):
		first -= 1
	var stalled: bool = last > 0 \
			and float(int(ticks[-1]) - int(ticks[first])) / tps >= DRILL_STALL_SECONDS
	return {"uid": uid, "metric": "drill_stalled", "pass": true, "warn": stalled,
			"worst": last, "threshold": 0}


## The median speed (wu/s) of a man relative to the block's drift between two index-aligned body
## samples `dt_ticks` apart: 0 for men standing still among themselves, whatever the block does.
static func median_relative_speed(prev: Array, cur: Array, dt_ticks: int, tps: float = 60.0) -> float:
	var n: int = mini(prev.size(), cur.size())
	if n == 0 or dt_ticks <= 0:
		return 0.0
	var drift := Vector2.ZERO
	for i in range(n):
		drift += _vec(cur[i]) - _vec(prev[i])
	drift /= float(n)
	var speeds: Array = []
	for i in range(n):
		speeds.append((_vec(cur[i]) - _vec(prev[i]) - drift).length() * tps / float(dt_ticks))
	speeds.sort()
	return speeds[floori(n / 2.0)]


## Worst-case speed error (wu/s) introduced by two rounded position endpoints sampled
## `dt_ticks` physics ticks apart. Each coordinate rounds to POSITION_QUANTUM, so each
## endpoint can drift by up to half a quantum in x and y (worst-case Euclidean error
## sqrt(2) * 0.5 * quantum). Two endpoints drifting in opposite directions introduce up
## to sqrt(2) * quantum displacement error over dt.
static func speed_quantization_margin(dt_ticks: int, tps: float = 60.0) -> float:
	if dt_ticks <= 0:
		return 0.0
	var dt: float = float(dt_ticks) / tps
	return (POSITION_QUANTUM * sqrt(2.0)) / dt


## Do two open segments properly cross? Orientation (cross-product sign) test on both
## pairs. Collinear and endpoint-touching cases are not crossings worth reporting, and
## exact zeros are measure-zero in float body data anyway.
static func _segments_cross(a1: Vector2, a2: Vector2, b1: Vector2, b2: Vector2) -> bool:
	var d1: float = (a2 - a1).cross(b1 - a1)
	var d2: float = (a2 - a1).cross(b2 - a1)
	var d3: float = (b2 - b1).cross(a1 - b1)
	var d4: float = (b2 - b1).cross(a2 - b1)
	return ((d1 > 0.0) != (d2 > 0.0)) and ((d3 > 0.0) != (d4 > 0.0))


## `prev` carried onto `cur` by the best-fit rigid transform (kabsch_fit) of the men `men` alone.
static func _aligned_on(prev: Array, cur: Array, men: Array) -> Array:
	var p_men: Array = men.map(func(k: int) -> Array: return prev[k])
	var c_men: Array = men.map(func(k: int) -> Array: return cur[k])
	var fit: Dictionary = kabsch_fit(p_men, c_men)
	var p_c := Vector2.ZERO
	var c_c := Vector2.ZERO
	for k in men:
		p_c += _vec(prev[k])
		c_c += _vec(cur[k])
	p_c /= men.size()
	c_c /= men.size()
	var angle: float = float(fit["angle"])
	var out: Array = []
	for q in prev:
		var p: Vector2 = (_vec(q) - p_c).rotated(angle) + c_c
		out.append([p.x, p.y])
	return out


## Whether two men have passed through each other: their separation `before` and `after` swung
## round to the far side of where it pointed, and they stand within `width` of each other's line
## after. Routes along one file never cross (they are collinear), so a pair of one file is judged
## by this as well.
static func _passed_through(before: Vector2, after: Vector2, width: float) -> bool:
	if before.length_squared() == 0.0:
		return false
	var axis: Vector2 = before.normalized()
	return after.dot(axis) < 0.0 and absf(after.cross(axis)) < width


## Whether two men went one behind the other: both the same way, `going_a` and `going_b`, the same man
## ahead at either end, and neither ever more than `width` to the side of the other (their separation
## `before` and `after`, read across their way). Where such a line bends, the second man's route cuts
## across the first's, yet neither came to the other's side.
static func _one_behind_the_other(before: Vector2, after: Vector2, going_a: Vector2,
		going_b: Vector2, width: float) -> bool:
	if going_a.dot(going_b) <= 0.0:
		return false
	var way: Vector2 = (going_a + going_b).normalized()
	return before.dot(way) * after.dot(way) > 0.0 \
			and absf(before.cross(way)) < width and absf(after.cross(way)) < width


## Which soldiers take a CROSSING route between two consecutive body samples -- the
## route-quality question every other metric here structurally cannot ask, because the
## rest all score where the men END UP and a bad route still reaches a good end state.
##
## The block's own rigid motion between the two samples is removed first (the same
## best-fit transform kabsch_fit and aligned_slots already use), so what remains per
## soldier is his travel WITHIN his own formation. A rigid rotation or translation of the
## whole block therefore leaves every residual path empty and can never register a
## crossing. Paths shorter than `min_travel` are dropped before any pairing, so ordinary
## press-jitter cannot accumulate into a verdict.
##
## Index-aligned: both samples must describe the same men in the same order, so callers
## skip pairs spanning a casualty compaction (which renumbers everyone). Men who go one behind the
## other, within half of `min_travel` of one line, swap no sides and do not count. O(n^2) in the
## routed subset, which is empty for a block that is merely marching.
## With `groups` (one group id per man, such as his file), only men of one group are paired:
## two men of one file whose routes cross have walked through each other.
## With `fit_men` (indices), the block's rigid motion is read off those men alone and applied
## to every man: men riding their own way (a chase) would otherwise swing it.
static func crossing_indices(prev: Array, cur: Array, min_travel: float,
		groups: Array = [], fit_men: Array = []) -> Array:
	var n: int = mini(prev.size(), cur.size())
	if n < 2:
		return []
	var start: Array = aligned_slots(prev, cur, kabsch_fit(prev, cur)) if fit_men.is_empty() \
			else _aligned_on(prev, cur, fit_men)
	var routed: Array = []
	for i in range(n):
		if _vec(start[i]).distance_to(_vec(cur[i])) >= min_travel:
			routed.append(i)
	var crossed: Dictionary = {}
	for a in range(routed.size()):
		var i: int = routed[a]
		for b in range(a + 1, routed.size()):
			var j: int = routed[b]
			if crossed.has(i) and crossed.has(j):
				continue
			if not groups.is_empty() and groups[i] != groups[j]:
				continue
			var before: Vector2 = _vec(start[i]) - _vec(start[j])
			var after: Vector2 = _vec(cur[i]) - _vec(cur[j])
			var met: bool = _segments_cross(_vec(start[i]), _vec(cur[i]), _vec(start[j]), _vec(cur[j])) \
					and not _one_behind_the_other(before, after, _vec(cur[i]) - _vec(start[i]),
							_vec(cur[j]) - _vec(start[j]), min_travel * 0.5)
			if not met and not groups.is_empty():
				met = _passed_through(before, after, min_travel * 2.0)
			if met:
				crossed[i] = true
				crossed[j] = true
	var out: Array = crossed.keys()
	out.sort()
	return out


## Analyze a whole transcript: `snapshots` is an Array of parsed state-dump Dictionaries
## (each with "tick" and "units", the units carrying soldiers_full + motion_ref -- i.e. a
## FULL dump). Returns per-uid metric series and a flat `verdicts` array; every verdict
## carries {uid, metric, pass, worst, threshold} so a caller (CI step, local runner) can
## gate or report without re-deriving anything.
static func analyze(snapshots: Array) -> Dictionary:
	var series: Dictionary = {}   # uid -> {ticks, nnd_min, nnd_med, follow_rms, ...}
	for snap in snapshots:
		for u in snap["units"]:
			if not u.has("soldiers_full") or not u.has("motion_ref"):
				continue
			var uid: int = int(u["uid"])
			if not series.has(uid):
				series[uid] = {
					"ticks": [], "engaged": [], "in_enemy_contact": [],
					"moving": [], "routing": [], "rally_halting": [], "counts": [],
					"formation": [], "frontage": [],
					"last_reshape_tick": [], "last_redeal_tick": [], "anchor_held": [],
					"nnd_min": [], "nnd_med": [], "facing_angle": [], "front_angle": [], "pos": [],
					"men_facing": [],
					"edges": [], "follow_rms": [], "follow_far": [], "misslotted": [], "files": [], "deal": [], "pieces": [],
					"misslot_judged": [], "walking": [], "following_men": [], "drill": [],
					"front_missing": [], "opened_aside": [], "wading": [],
					"chasing_men": [], "riding_back_men": [],
					"motion_ref": u["motion_ref"],
				}
			var s: Dictionary = series[uid]
			var bodies: Array = u["soldiers_full"]["pos"]
			var nnd: Dictionary = nnd_stats(bodies)
			s["ticks"].append(int(snap["tick"]))
			s["engaged"].append(bool(u.get("engaged", false)))
			# Physical press, not the combat-state decision: the two drop at different
			# moments (see judged_mask). Absent from transcripts dumped before the field
			# existed, where false leaves the mask exactly as `engaged` alone made it.
			s["in_enemy_contact"].append(bool(u.get("in_enemy_contact", false)))
			s["moving"].append(String(u.get("state", "")) == "MOVING")
			s["routing"].append(String(u.get("state", "")) == "ROUTING")
			# Absent from transcripts dumped before the field existed: false there.
			s["rally_halting"].append(bool(u.get("rally_halting", false)))
			s["counts"].append(bodies.size())
			s["chasing_men"].append(u["soldiers_full"].get("chasing", []))
			s["riding_back_men"].append(u["soldiers_full"].get("riding_back", []))
			s["formation"].append(String(u.get("formation", "")))
			s["frontage"].append(int(u.get("frontage", 0)))
			s["last_reshape_tick"].append(int(u.get("last_reshape_tick", -1)))
			# Absent from transcripts dumped before the field existed: never re-dealt there.
			s["last_redeal_tick"].append(int(u.get("last_redeal_tick", -1)))
			s["anchor_held"].append(bool(u.get("anchor_held", false)))
			s["nnd_min"].append(nnd["min"])
			s["nnd_med"].append(nnd["median"])
			# The men against the men they follow (DemoRelational), read off the dump's relations:
			# the unit's grid in its own frame, so a turn, a fold or a shift of the grid cannot
			# read as an error. A dump without relations carries no edges and is not judged.
			var spacing_now: float = float(u["motion_ref"]["formation_spacing"])
			var rel = u["soldiers_full"].get("relations", {})
			# A rider riding a runner down or riding back from one, or a rallied man still pulling
			# up, is off his place by design: the shape is read off the rest (DemoChasers).
			var kept: Array = DemoChasers.drop(bodies, rel, DemoChasers.off_place(u["soldiers_full"]))
			# The direction the grid's front rank faces, which the relations' frame is read by
			# (DemoRelational.fronted_turns): absent from dumps before the field, read as none.
			var front_pair: Array = u["motion_ref"].get("slot_grid", {}).get("front", [0.0, 0.0])
			s["front_angle"].append(atan2(float(front_pair[1]), float(front_pair[0]))
					if front_pair != [0.0, 0.0] else NAN)
			var rd: Dictionary = DemoRelational.read(kept[0], kept[1],
					spacing_now * MISSLOT_SETTLED_FRAC,
					0.5 * float(u["motion_ref"].get("file_pitch", spacing_now)),
					Vector2(float(front_pair[0]), float(front_pair[1])))
			# Without the front, a part of the block standing half a turn round in place cannot be
			# told from men in their places: count the samples, so the verdict says so.
			s["front_missing"].append(int(rd["edges"]) > 0 and float(front_pair[0]) == 0.0
					and float(front_pair[1]) == 0.0)
			var following_men: int = 0
			for flag in kept[1].get("following", []):   # of the men `walking` counts, no others
				following_men += 1 if int(flag) != 0 else 0
			s["following_men"].append(following_men)
			s["drill"].append(rel.get("drill", {}))
			# Absent with the files closed, and from transcripts dumped before the field existed.
			s["opened_aside"].append(float(rel.get("opened_aside", 0.0)))
			# Absent from transcripts dumped before the field existed.
			s["wading"].append(int(u.get("soldiers_wading", 0)))
			s["edges"].append(rd["edges"])
			s["follow_rms"].append(rd["rms"])
			s["follow_far"].append(rd["far"])
			# Behind the wrong man counts only once the men stand in their places (see
			# MISSLOT_SETTLED_FRAC): a man still walking is near no man's place, so who he
			# stands behind is noise, not a swap.
			var restless: float = 0.0
			if not s["pos"].is_empty() and s["pos"][-1].size() == bodies.size():
				restless = median_relative_speed(s["pos"][-1], bodies,
						int(s["ticks"][-1]) - int(s["ticks"][-2]))
			var still: bool = restless <= MISSLOT_STILL_FRAC * float(u["motion_ref"].get("walk_speed", 34.0))
			# A man still walking to his place in a drill, or behind a man who is, is left out of
			# both the men judged (the denominator) and the men counted wrong
			# (DemoRelational.left_out_mask), and counted in `walking`: the finished grid is not yet
			# his. A man no relation between placed men reaches is not judged either. A sample with no
			# man judged is not judged at all (_unit_verdicts).
			var judged_men: int = int(rd["judged"])
			s["misslot_judged"].append(judged_men > 0)
			s["walking"].append(int(rd["walking"]))
			s["misslotted"].append(
					float(rd["behind_wrong"]) / float(maxi(1, judged_men))
					if still and float(rd["settled"]) <= spacing_now * MISSLOT_SETTLED_FRAC else 0.0)
			s["files"].append(DemoRelations.files(rel.get("leaders", [])))
			s["deal"].append(rel.get("leaders", []))
			s["pieces"].append(rd["pieces"])
			var fa: Array = u.get("facing", [0.0, 1.0])
			s["facing_angle"].append(atan2(float(fa[1]), float(fa[0])))
			s["pos"].append(u["soldiers_full"]["pos"])
			s["men_facing"].append(u["soldiers_full"].get("facing", []))
	var verdicts: Array = []
	for uid in series:
		verdicts.append_array(_unit_verdicts(int(uid), series[uid]))
	if not series.is_empty():
		verdicts.append_array(check_hud_consistency(snapshots))
	return {"series": series, "verdicts": verdicts}


## Which samples the grid/spacing-reference verdicts (blob, overlap, shape,
## misslot) actually judge -- and, one step removed, path_crossing, which
## measures a route between two samples and so needs BOTH of them admitted.
## The exemption those checks are built around is
## CONTACT -- a block with enemy bodies in among its own is legitimately
## compressed and scrambled, so the grid spacing it reads there says nothing
## about the formation code. Contact is `engaged` OR `in_enemy_contact`, not
## `engaged` alone: the first is a combat-state decision, the second is
## physical proximity, and they do not drop together. A regiment relieved out
## of a melee stops being `engaged` the moment the bookkeeping hands the fight
## over, while its men stay pressed against the enemy for tens of ticks
## afterwards as they back out -- so keying on `engaged` alone judged that
## whole window, reading the melee's own compression as a formation defect.
##
## Beyond contact, a sample is also exempt when:
## - the unit is ROUTING: a fleeing mob is legitimately not on any slot grid,
##   so grid-referenced geometry there is noise, not a defect;
## - it sits NEXT TO a contact sample in the series (the transition window):
##   a block charging into or peeling out of contact legitimately compresses
##   in the sampled moments just before contact flips, and judging one side
##   of the flip while exempting the other made verdicts a lottery on where
##   the sample landed relative to first contact; the post-contact buffer extends
##   to CONTACT_SETTLE_SAMPLES because a unit disengaging between two bouts needs
##   more than one sampled second to re-form;
## - the soldier count dropped since the previous sample: casualties compact
##   the arrays and the survivors converge on re-dealt slots, a legitimate
##   transient the superphysical check already skips for the same reason;
## - the unit reshaped (formation mode or frontage change) on the current or
##   preceding sample: ranks expanding, contracting, or wheeling to new slots
##   are in physical transit during the transition window;
## - fewer than 2 bodies remain: nnd_stats returns zeros for a lone survivor,
##   which would read as maximal compression forever.
static func judged_mask(s: Dictionary) -> Array:
	var n: int = s["ticks"].size()
	var contact: Array = []
	for i in range(n):
		contact.append(bool(s["engaged"][i]) or bool(s["in_enemy_contact"][i]))
	var reshaped: Array = []
	for i in range(n):
		reshaped.append(i > 0 and (
				(s.has("formation") and s["formation"].size() > i and String(s["formation"][i]) != String(s["formation"][i - 1]))
				or (s.has("frontage") and s["frontage"].size() > i and int(s["frontage"][i]) != int(s["frontage"][i - 1]))
		))
	var mask: Array = []
	for i in range(n):
		var ok: bool = not contact[i] and not s["routing"][i] \
				and int(s["counts"][i]) >= 2
		var post_contact := false
		for k in range(1, CONTACT_SETTLE_SAMPLES + 1):
			if i - k >= 0 and contact[i - k]:
				post_contact = true
				break
		if ok and (post_contact or (i > 0 and (int(s["counts"][i]) < int(s["counts"][i - 1]) or reshaped[i] or reshaped[i - 1]))):
			ok = false
		if ok and i + 1 < n and contact[i + 1]:
			ok = false
		mask.append(ok)
	return mask


## Reshape transit timeout (seconds) matching Unit._reshape_timeout(): upper bound on the time
## bodies need to walk from an old slot configuration to a new one across the formation diagonals.
static func reshape_timeout(old_files: int, new_files: int, soldiers: int,
		file_pitch: float, rank_pitch: float, jog_speed: float,
		back_speed_fraction: float = 0.5) -> float:
	new_files = maxi(1, new_files)
	var new_ranks: int = int(ceil(float(soldiers) / float(new_files)))
	var new_crossing: float = Vector2(
			float(maxi(0, new_files - 1)) * file_pitch,
			float(maxi(0, new_ranks - 1)) * rank_pitch).length()
	var old_crossing: float = 0.0
	if old_files != new_files and old_files > 0:
		var old_ranks: int = int(ceil(float(soldiers) / float(maxi(1, old_files))))
		old_crossing = Vector2(
				float(maxi(0, old_files - 1)) * file_pitch,
				float(maxi(0, old_ranks - 1)) * rank_pitch).length()
	var slowest: float = maxf(1.0, jog_speed * back_speed_fraction)
	return (old_crossing + new_crossing) / slowest * 2.0 + 1.0


## Transit timeout (seconds) after a near-quarter re-deal: twice the time the man farthest from
## his place (`farthest`, wu: the walk to his fitted relational place, DemoRelationalFit, read at
## the first sample after the re-deal) needs at jog speed,
## plus a second, as reshape_timeout allows. reshape_timeout's crossing of the whole old and new
## grids is far longer for a deep block, and would keep the window open well past the men's own
## walk: 58.8 s for an 80-horse squadron of 9 files 40 wu and 9 ranks 120 wu apart, against
## 14.6 s here for its farthest man 475 wu from his place.
static func redeal_timeout(farthest: float, jog_speed: float) -> float:
	return farthest / maxf(1.0, jog_speed) * 2.0 + 1.0


## Which samples are judged for follow_error: starts with judged_mask(), and additionally
## exempts samples inside a unit's post-reshape transit window (e.g. while men walk into the
## places of a new frontage, formation change, reinforcement insertion, or near-quarter
## re-deal). The exemption window extends from the reshape tick for reshape_timeout() seconds
## (or while anchor_held is true), ending early once the men settle into their new places.
## With `casualties`, a drop in the headcount or a change of the deal (who follows whom) opens a
## window too: the men close up into the places they are dealt, and until they have, who stands
## behind whom is the reflow's, not a swap.
## While its files are opened for a relief to pass through, a block's men are judged against the
## opened places. Each rank closes as soon as the relief has gone by it, faster than its men can
## walk: see closing_files.
static func follow_error_mask(s: Dictionary, base_mask: Array = [], casualties: bool = false) -> Array:
	var n: int = s["ticks"].size()
	var mask: Array = base_mask.duplicate() if not base_mask.is_empty() else judged_mask(s)
	if n == 0:
		return mask

	var spacing: float = float(s["motion_ref"]["formation_spacing"])
	var threshold: float = spacing * FOLLOW_RMS_FRAC
	var fp: float = float(s["motion_ref"].get("file_pitch", spacing))
	var rp: float = float(s["motion_ref"].get("rank_pitch", spacing))
	var jog: float = float(s["motion_ref"].get("jog_speed", 64.0))
	var back_frac: float = float(s["motion_ref"].get("back_speed_fraction", 0.5))

	var transit_until_tick: int = -1
	var transit_active := false

	for i in range(n):
		var tick: int = int(s["ticks"][i])
		var has_last_tick: bool = s.has("last_reshape_tick") and s["last_reshape_tick"].size() > i
		var cur_last_tick: int = int(s["last_reshape_tick"][i]) if has_last_tick else -1
		var prev_last_tick: int = int(s["last_reshape_tick"][i - 1]) if (has_last_tick and i > 0) else -1

		var reshape_event := false
		var own_tick := false
		var old_files: int = int(s["frontage"][i - 1]) if (i > 0 and s.has("frontage") and s["frontage"].size() > i) else 1
		var new_files: int = int(s["frontage"][i]) if (s.has("frontage") and s["frontage"].size() > i) else old_files

		# A near-quarter re-deal (Unit._last_redeal_tick) swaps the grid's axes under the men, so
		# they walk to a reshaped footprint as after a frontage change, at an unchanged file count.
		var has_redeal: bool = s.has("last_redeal_tick") and s["last_redeal_tick"].size() > i
		var cur_redeal: int = int(s["last_redeal_tick"][i]) if has_redeal else -1
		var prev_redeal: int = int(s["last_redeal_tick"][i - 1]) if (has_redeal and i > 0) else -1

		var redeal_event: bool = cur_redeal >= 0 and cur_redeal != prev_redeal
		if redeal_event:
			reshape_event = true
			cur_last_tick = maxi(cur_last_tick, cur_redeal)
		elif cur_last_tick >= 0 and cur_last_tick != prev_last_tick:
			reshape_event = true
		elif i > 0:
			if (s.has("frontage") and s["frontage"].size() > i and int(s["frontage"][i]) != int(s["frontage"][i - 1])):
				reshape_event = true
				own_tick = true
			elif (s.has("formation") and s["formation"].size() > i and String(s["formation"][i]) != String(s["formation"][i - 1])):
				reshape_event = true
				own_tick = true
			elif casualties and (int(s["counts"][i]) < int(s["counts"][i - 1])
					or s["deal"][i] != s["deal"][i - 1]):
				reshape_event = true
				own_tick = true

		if reshape_event:
			# A change seen only in the samples (a frontage or formation change with no new stamp, a
			# casualty, a new deal) starts its window at its own sample, not at the unit's last
			# stamped reshape, which may be long past. A new stamp or a re-deal belongs to its event.
			var start_tick: int = cur_last_tick if cur_last_tick >= 0 and not own_tick else tick
			var count: int = int(s["counts"][i]) if (s.has("counts") and s["counts"].size() > i) else 1
			var timeout_sec: float = reshape_timeout(old_files, new_files, count, fp, rp, jog, back_frac)
			if redeal_event and s.has("follow_far") and s["follow_far"].size() > i:
				timeout_sec = redeal_timeout(float(s["follow_far"][i]), jog)
			var timeout_ticks: int = int(ceil(timeout_sec * 60.0))
			transit_until_tick = start_tick + timeout_ticks
			transit_active = true

		var anchor: bool = s.has("anchor_held") and s["anchor_held"].size() > i and bool(s["anchor_held"][i])
		if anchor:
			transit_active = true

		if transit_active:
			if tick <= transit_until_tick or anchor:
				var res_val: float = float(s["follow_rms"][i]) if (s.has("follow_rms") and s["follow_rms"].size() > i) else 0.0
				# At the change itself the men have not moved yet, and men who are called back
				# halfway walk on a little before they turn: in their places means standing near
				# them and no longer drawing away.
				var before: float = float(s["follow_rms"][i - 1]) if (i > 0 and s.has("follow_rms") and s["follow_rms"].size() > i) else INF
				if res_val <= threshold and not anchor and (i == 0 or not reshape_event and res_val <= before):
					transit_active = false
				else:
					mask[i] = false
			else:
				transit_active = false
		if mask[i] and s.has("follow_rms") and float(s["follow_rms"][i]) > threshold \
				and (closing_files(s, i, threshold, jog) or closing_up_from_water(s, i, jog) \
					or stepping_up(s, i, rp, threshold, jog)):
			mask[i] = false

	return mask


## Whether the men at sample `i` may still be walking back in after stepping aside for a relief: the
## files stood open no longer ago than the walk takes (redeal_timeout), and no man is farther from
## his place than they had put him, give or take `slack` (wu). A block that strays farther than that,
## or for longer, is judged.
static func closing_files(s: Dictionary, i: int, slack: float, jog_speed: float) -> bool:
	if not s.has("opened_aside") or s["opened_aside"].size() <= i or s["follow_far"].size() <= i:
		return false
	for k in range(i, -1, -1):
		var aside: float = float(s["opened_aside"][k])
		var since: float = float(int(s["ticks"][i]) - int(s["ticks"][k])) / 60.0
		if aside > 0.0 and since <= redeal_timeout(aside, jog_speed) \
				and float(s["follow_far"][i]) <= aside + slack:
			return true
	return false


## Seconds a man has to see the man before him fall and set off after him (tuned).
const STEP_UP_NOTICE: float = 1.0


## Whether the men at sample `i` may still be stepping up into the places of the fallen: no man is farther
## from his place than one rank's depth (`rank_pitch`, wu) for each man lost of late, give or take `slack`
## (wu), and the last loss is no longer ago than the farthest man's walk takes at `jog_speed` (wu/s) and
## `notice` seconds. Horse stand 6 m deep by rank, so a rider whose front man falls is that far from his new
## place at once, and rides it in about 2 s. A block astray for longer, or farther, is judged.
static func stepping_up(s: Dictionary, i: int, rank_pitch: float, slack: float, jog_speed: float,
		notice: float = STEP_UP_NOTICE) -> bool:
	if not s.has("counts") or s["counts"].size() <= i or s["follow_far"].size() <= i:
		return false
	var far: float = float(s["follow_far"][i])
	var walk: float = far / maxf(1.0, jog_speed) + notice
	var lost: int = 0
	for k in range(i, 0, -1):
		if float(int(s["ticks"][i]) - int(s["ticks"][k])) / 60.0 > walk:
			break
		lost += maxi(0, int(s["counts"][k - 1]) - int(s["counts"][k]))
	return lost > 0 and far <= rank_pitch * float(lost) + slack


## Whether the men at sample `i` are strung out by a river: some of them are still wading, each at his own
## pace, or the last of them came out no longer ago than the farthest man's walk up to his place takes
## (redeal_timeout). A block still astray after that is judged.
static func closing_up_from_water(s: Dictionary, i: int, jog_speed: float) -> bool:
	if not s.has("wading") or s["wading"].size() <= i or s["follow_far"].size() <= i:
		return false
	for k in range(i, -1, -1):
		if int(s["wading"][k]) > 0:
			return float(int(s["ticks"][i]) - int(s["ticks"][k])) / 60.0 <= redeal_timeout(float(s["follow_far"][i]), jog_speed)
	return false


static func _unit_verdicts(uid: int, s: Dictionary) -> Array:
	var out: Array = []
	var spacing: float = float(s["motion_ref"]["formation_spacing"])
	# Two touching bodies' summed radii (2r): the physical floor basis. Older
	# transcripts predate the soldier_body_radius field; spacing/2 per radius is
	# exact for every current type (min-pitch equals the body diameter), so the
	# fallback keeps merge-base sides of a defect delta comparable.
	var two_bodies: float = 2.0 * float(s["motion_ref"].get(
			"soldier_body_radius", spacing * 0.5))
	var sprint: float = float(s["motion_ref"]["move_speed"])
	var n: int = s["ticks"].size()
	var mask: Array = judged_mask(s)
	var judged_relations: bool = int(s["edges"].max()) > 0

	# Blob: median-neighbour compression, sustained -- bodies stacked well inside
	# each other on median, floored at a pitch fraction for roomy-grid collapse.
	out.append(_sustained_verdict(uid, "blob", s, "nnd_med",
			maxf(two_bodies * BLOB_BODY_FRAC, spacing * BLOB_PITCH_FRAC), mask, MIN_SUSTAIN))
	# Overlap: any single judged sample with two soldiers effectively co-located.
	out.append(_sustained_verdict(uid, "overlap", s, "nnd_min",
			two_bodies * OVERLAP_BODY_FRAC, mask, 1))
	# The men against the men they follow (DemoRelational), judged only for a dump that
	# carries relations. Follow error is the scramble/smear check: RMS error from the place
	# behind each man's leader and from his interval to his dressing man, sustained. Pitch-based
	# deliberately, since the pitch is the basis the relations are laid out on.
	if judged_relations:
		var follow: Dictionary = _sustained_verdict(uid, "follow_error", s, "follow_rms",
				spacing * FOLLOW_RMS_FRAC, follow_error_mask(s, mask), MIN_SUSTAIN, true)
		# Men no relation connects are fitted as separate pieces: say when there is more than one.
		follow["pieces"] = int(s["pieces"].max())
		out.append(follow)
		# Misslot: the fraction of soldiers standing behind another man than their leader.
		# A sample where no man is judged (every man left out in a drill) holds no reading: it is
		# passed over, so it neither reads 0 nor ends a run of failing samples around it.
		var nothing_read: Array = []
		for judged_any in s["misslot_judged"]:
			nothing_read.append(not bool(judged_any))
		var misslot: Dictionary = _sustained_verdict(uid, "misslotted", s, "misslotted",
				MISSLOT_MAX_FRAC, follow_error_mask(s, mask, true), MIN_SUSTAIN, true, nothing_read)
		# The men left out, walking to their places in a drill: the most at any sample, and how
		# many still were at the last.
		misslot["walking_max"] = int(s["walking"].max()) if not s["walking"].is_empty() else 0
		misslot["walking_last"] = int(s["walking"][-1]) if not s["walking"].is_empty() else 0
		# Samples read without the grid's front, which cannot see a part of the block standing
		# turned round in place: the reading is weaker there, and the verdict says so.
		misslot["front_missing"] = s["front_missing"].count(true)
		if int(misslot["front_missing"]) > 0:
			push_warning("DemoDefects: uid %d has %d sample(s) with relations but no slot_grid front; misslotted cannot read a part of the block turned round in place there" % [
					uid, int(misslot["front_missing"])])
		out.append(misslot)
		out.append(drill_stalled_verdict(uid, s, spacing * DRILL_STILL_FRAC))
		# The men of a stalled drill against what the drill gives them: none may stand anywhere
		# but his own place. A clip that shows men held short by rock says so in an exemption.
		var astray_at: Array = []
		var astray: int = DemoDrill.stalled_out_of_place(s["ticks"], s["pos"], s["drill"],
				spacing * MISSLOT_SETTLED_FRAC, spacing * DRILL_STILL_FRAC, DRILL_STALL_SECONDS,
				60.0, astray_at)
		out.append(DemoWhen.stamp({"uid": uid, "metric": "drill_out_of_place",
				"pass": astray == 0, "worst": astray, "threshold": 0}, astray_at))

	# Facing whipsaw while marching.
	var moving_angles: Array = []
	var moving_ticks: Array = []
	var flutter_angles: Array = []
	var flutter_fronts: Array = []
	var flutter_ticks: Array = []
	for i in range(n):
		if s["moving"][i]:
			moving_angles.append(s["facing_angle"][i])
			moving_ticks.append(s["ticks"][i])
			if not (bool(s["engaged"][i]) or bool(s["in_enemy_contact"][i])):
				flutter_angles.append(s["facing_angle"][i])
				flutter_fronts.append(s["front_angle"][i])
				flutter_ticks.append(s["ticks"][i])
	var turns_back: Array = []
	var reversals: int = facing_reversals(moving_angles, deg_to_rad(WHIPSAW_MIN_SWING_DEG), turns_back)
	out.append(DemoWhen.stamp({"uid": uid, "metric": "facing_whipsaw",
			"pass": reversals <= WHIPSAW_MAX_REVERSALS, "worst": reversals,
			"threshold": WHIPSAW_MAX_REVERSALS},
			DemoWhen.readings(moving_ticks, turns_back, WHIPSAW_MAX_REVERSALS)))
	var flips: Array = []
	var flutter: int = longest_flutter_run(flutter_ticks,
			finer_headings(flutter_angles, flutter_fronts),
			deg_to_rad(FLUTTER_MIN_SWING_DEG), FLUTTER_MAX_GAP_TICKS, flips)
	out.append(DemoWhen.stamp({"uid": uid, "metric": "facing_flutter",
			"pass": flutter <= FLUTTER_MAX_RUN, "worst": flutter, "threshold": FLUTTER_MAX_RUN},
			DemoWhen.readings(flutter_ticks, flips, FLUTTER_MAX_RUN)))

	# Sustained super-physical soldier speed (index-aligned samples only). A routing
	# unit's top pace is its flee pace (Unit.flee_speed(): move_speed *
	# GaitLimits.FLEE_SPEED_MULTIPLIER), above its sprint by design, and SoldierFlightStep
	# measures a router's body-speed ceiling from it. An interval is held to that flee-pace
	# cap when its START sample is routing: the men carry their flight speed into the
	# interval, and a router that rallies inside it was running at flee pace up to then. A unit
	# that only starts routing at the interval's end spent that interval under its ordinary
	# gaits, and each man's flight then builds up at his own accel from the speed he was
	# carrying, so over that interval its sprint ceiling still applies. A rallied unit whose men
	# still carry their flight's speed (rally_halting, Unit.shedding_flight, at the interval's
	# start) keeps the router's flee-pace ceiling: each man sheds that speed at his braking rate
	# rather than all at once, and the allowance ends once none of them is faster than his own
	# steering could make him.
	var halting: Array = s.get("rally_halting", [])
	var cap: float = sprint * SUPERPHYSICAL_SPEED_FRAC
	var flee_cap: float = cap * GaitLimitsRef.FLEE_SPEED_MULTIPLIER
	var over_run := 0
	var worst_speed := 0.0
	var worst_run := 0
	# The threshold reported is the one the verdict was decided against: the cap and margin
	# of the interval that set the longest over-cap run, or, with no interval over its cap,
	# those of the fastest interval.
	var run_threshold := 0.0
	var worst_run_threshold := 0.0
	var fastest_threshold := cap
	var speeds: Array = []
	for i in range(1, n):
		if s["counts"][i] != s["counts"][i - 1]:
			over_run = 0   # casualty compaction: indexes no longer align across the gap
			continue
		var dt: int = int(s["ticks"][i]) - int(s["ticks"][i - 1])
		var v: float = max_soldier_speed(s["pos"][i - 1], s["pos"][i], dt)
		var fleeing: bool = bool(s["routing"][i - 1]) \
				or (halting.size() > i - 1 and bool(halting[i - 1]))
		var interval_threshold: float = (flee_cap if fleeing else cap) \
				+ speed_quantization_margin(dt)
		speeds.append([s["ticks"][i], v, v > interval_threshold])
		if v > worst_speed:
			worst_speed = v
			fastest_threshold = interval_threshold
		if v > interval_threshold:
			over_run += 1
			run_threshold = interval_threshold
		else:
			over_run = 0
		if over_run > worst_run:
			worst_run = over_run
			worst_run_threshold = run_threshold
	out.append(DemoWhen.stamp({"uid": uid, "metric": "superphysical_speed",
			"pass": worst_run < MIN_SUSTAIN, "worst": worst_speed,
			"threshold": worst_run_threshold if worst_run > 0 else fastest_threshold}, speeds))

	# Men who turn faster than a man can. No sample is let off: a fight, a rout or a drill changes where a man
	# is to face, never how fast he can turn.
	out.append(DemoTurns.verdict(uid, s["ticks"], s.get("men_facing", []), FACING_ROUNDING_DEG))

	# Crossing routes: soldiers swapping sides on the way to wherever they are going.
	# Deliberately NOT routed through _sustained_verdict. That helper forgives a series
	# that steadily improves, which is exactly the shape a reshape's crossing count has --
	# it falls to zero as the men arrive. Forgiving convergence here would forgive the
	# very defect this metric exists to catch, since a bad route still converges on a
	# correct end state; that is why the settled-state metrics cannot see this at all.
	# Read between every two samples, and again over windows a man at a walk can clear the travel
	# floor in (DemoRouteWindows): on closely spaced samples the first reading looks at nobody.
	# Men on walks of several seconds do not all meet in the same one, so over the windows crossings
	# a few at a time fail as well, once as many add up as a second bad window would hold.
	var path := {"worst": 0.0, "run": 0, "at": []}
	var file := {"worst": 0.0, "run": 0, "at": []}
	for stretch: Array in DemoRouteWindows.stretches(s["counts"], mask):
		_read_crossings(uid, s, stretch, judged_relations, path, file)
		var ends: Array = DemoRouteWindows.ends(stretch, s["ticks"])
		var met: Dictionary = _read_crossings(uid, s, ends, judged_relations, path, file)
		for reading: Array in [[path, met["path"], {0: s["counts"][stretch[0]]}],
				[file, met["file"], met["file_sizes"]]]:
			var added_up: Array = []
			var spread: float = DemoRouteWindows.spread(reading[1], ends, s["ticks"], reading[2],
					DemoRouteWindows.SPREAD_SECONDS, 60.0, added_up)
			if spread > CROSS_MAX_FRAC:
				reading[0]["run"] = maxi(reading[0]["run"], MIN_SUSTAIN)
				reading[0]["worst"] = maxf(reading[0]["worst"], spread)
				reading[0]["at"].append_array(added_up.map(func(share: Array) -> Array:
					return [share[0], share[1], float(share[1]) > CROSS_MAX_FRAC]))
	out.append(_crossing_verdict(uid, "path_crossing", path))
	if judged_relations:
		out.append(_crossing_verdict(uid, "file_crossing", file))
	return out


## The verdict on what _read_crossings raised in `read`. The windows are read after the closer samples of
## their stretch, so the readings are put in the order of their ticks.
static func _crossing_verdict(uid: int, metric: String, read: Dictionary) -> Dictionary:
	var at: Array = read["at"]
	at.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) < int(b[0]))
	return DemoWhen.stamp({"uid": uid, "metric": metric, "pass": int(read["run"]) < MIN_SUSTAIN,
			"worst": read["worst"], "threshold": CROSS_MAX_FRAC}, at)


## The men's routes from each of `samples` (indices, one stretch of the same men) to the next: raises
## `path` and `file` (the worst share crossing, the longest run of intervals over CROSS_MAX_FRAC, and
## each interval's share "at" the tick it ends on)
## to what is read there, over the whole block and within any one file. Returns the men who crossed
## in each interval as man -> 0 (the block) under "path" and man -> his file under "file", and each
## file's size under "file_sizes".
static func _read_crossings(uid: int, s: Dictionary, samples: Array, by_file: bool,
		path: Dictionary, file: Dictionary) -> Dictionary:
	var min_travel: float = float(s["motion_ref"]["formation_spacing"]) * CROSS_MIN_TRAVEL_FRAC
	var path_run := 0
	var file_run := 0
	var met := {"path": [], "file": [], "file_sizes": {}}
	for at in range(1, samples.size()):
		var h: int = samples[at - 1]
		var i: int = samples[at]
		# A rider riding a runner down at any sample of the interval rides his own way
		# (SoldierPursuitStep.step), not a route his slot sends him on, so his route is not judged.
		# Nor is the rigid fit the routes are read against taken off him or off a rider riding back,
		# who has yet to rejoin the block: in the 2018 demo, 300 to 520, a 40.8 degree fit off 23
		# chasers crossed two riders standing in their places. A rider riding back is stepped to his
		# slot, so his route is judged against the fit of the men standing in theirs. With none
		# standing in his place (every man kept is riding back), the fit is read off them all, as
		# before any rode.
		var kept: Array = _men_not_flagged(s, "chasing_men", h, i, range(int(s["counts"][i])))
		var settled: Array = _men_not_flagged(s, "riding_back_men", h, i, kept)
		var fit_men: Array = []
		for k in range(kept.size()):
			if settled.has(kept[k]):
				fit_men.append(k)
		var prev: Array = kept.map(func(k: int) -> Array: return s["pos"][h][k])
		var cur: Array = kept.map(func(k: int) -> Array: return s["pos"][i][k])
		var crossed: Array = crossing_indices(prev, cur, min_travel, [], fit_men)
		var frac: float = float(crossed.size()) / maxf(1.0, float(kept.size()))
		var in_block: Dictionary = {}
		for k in crossed:
			in_block[kept[k]] = 0
		met["path"].append(in_block)
		path["worst"] = maxf(path["worst"], frac)
		path["at"].append([s["ticks"][i], frac, frac > CROSS_MAX_FRAC])
		path_run = path_run + 1 if frac > CROSS_MAX_FRAC else 0
		path["run"] = maxi(path["run"], path_run)
		met["file"].append({})
		if not by_file:
			continue
		var all_files: Array = s["files"][i]
		if not all_files.is_empty() and all_files.size() != s["pos"][i].size():
			# One file per man or none: a list of another length would read each man in another's.
			push_error("uid %d tick %d: %d files for %d men; file_crossing skips the interval"
					% [uid, int(s["ticks"][i]), all_files.size(), s["pos"][i].size()])
			file_run = 0
			continue
		var files: Array = kept.map(func(k: int) -> int: return int(all_files[k])) \
				if not all_files.is_empty() else []
		var in_file: Array = crossing_indices(prev, cur, min_travel, files, fit_men)
		var file_frac: float = _worst_file_share(in_file, files)
		for k in in_file:
			met["file"][-1][kept[k]] = files[k]
			met["file_sizes"][files[k]] = files.count(files[k])
		file["worst"] = maxf(file["worst"], file_frac)
		file["at"].append([s["ticks"][i], file_frac, file_frac > CROSS_MAX_FRAC])
		file_run = file_run + 1 if file_frac > CROSS_MAX_FRAC else 0
		file["run"] = maxi(file["run"], file_run)
	return met


## Those of the men `men` (indices) of series `s` whom the per-man flag series `key` marks at none
## of the samples `from` to `to`, in order. Every one of them when a sample carries no flags (a
## dump taken before the field existed).
static func _men_not_flagged(s: Dictionary, key: String, from: int, to: int, men: Array) -> Array:
	var flags: Array = s.get(key, []).slice(from, to + 1)
	return men.filter(func(k: int) -> bool:
		return not flags.any(func(f: Array) -> bool: return k < f.size() and int(f[k]) == 1))


## The largest share of any one file's men among `crossed` (indices of men), `files` giving each
## man's file: one file walking through itself reads whole however large the block is.
static func _worst_file_share(crossed: Array, files: Array) -> float:
	var sizes: Dictionary = {}
	for f in files:
		sizes[f] = int(sizes.get(f, 0)) + 1
	var hits: Dictionary = {}
	for i in crossed:
		hits[files[i]] = int(hits.get(files[i], 0)) + 1
	var worst: float = 0.0
	for f in hits:
		worst = maxf(worst, float(hits[f]) / float(sizes[f]))
	return worst


## Fraction of meaningful improvement between consecutive failing samples below which
## a transition no longer counts as converging (see _sustained_verdict).
const CONVERGING_IMPROVEMENT_FRAC := 0.05


## Shared shape for threshold-over-a-series verdicts. `below` chooses the failing side
## (true = failing when the value drops BELOW the threshold). `mask` marks which
## samples are judged (see judged_mask; an empty mask judges everything);
## `sustain` consecutive failing samples fail the verdict -- but a
## failing sample that meaningfully IMPROVES on its predecessor resets the run rather
## than extending it. A legitimate long transition (a drag-widen reshape walking sixty
## men onto a new grid, a big commanded turn) reads far out of tolerance for many
## samples while steadily converging on it; a genuine defect holds or worsens. The
## convergence test is what separates them without any knowledge of maneuvers.
## `carry` marks samples that hold no reading at all (true) and are passed over: unlike a masked
## sample, which ends a run, a run carries across them, so readings that fail on both sides of
## a sample with nothing to read still sustain. The mask comes first: a masked sample ends the
## run whether or not it holds a reading.
static func _sustained_verdict(uid: int, metric: String, s: Dictionary, key: String,
		threshold: float, mask: Array, sustain: int, above: bool = false,
		carry: Array = []) -> Dictionary:
	var run := 0
	var worst_run := 0
	var worst := INF if not above else 0.0
	var prev_v := NAN
	# The tick of the sample `prev_v` was read at: the last sample read, which a carried sample
	# (no reading) leaves several samples back, so the improvement is judged over its true span.
	var prev_tick := 0
	var read: Array = []
	for i in range(s["ticks"].size()):
		if not mask.is_empty() and not bool(mask[i]):
			run = 0
			prev_v = NAN
			continue
		if i < carry.size() and bool(carry[i]):
			continue
		var v: float = float(s[key][i])
		worst = maxf(worst, v) if above else minf(worst, v)
		var failing: bool = v > threshold if above else v < threshold
		read.append([s["ticks"][i], v, failing])
		if not failing:
			run = 0
		else:
			var improving := false
			if not is_nan(prev_v):
				var dt: float = float(int(s["ticks"][i]) - prev_tick)
				var dt_scale: float = maxf(0.1, dt / 60.0)
				var margin: float = absf(prev_v) * CONVERGING_IMPROVEMENT_FRAC * dt_scale
				improving = (v < prev_v - margin) if above else (v > prev_v + margin)
			run = 1 if improving else run + 1
		worst_run = maxi(worst_run, run)
		prev_v = v
		prev_tick = int(s["ticks"][i])
	if worst == INF:
		worst = 0.0
	return DemoWhen.stamp({"uid": uid, "metric": metric, "pass": worst_run < sustain,
			"worst": worst, "threshold": threshold}, read, above)


## Every tick an `expect` list needs a snapshot at: scalar ticks verbatim, [lo, hi]
## ranges contribute both ends (range expectations are evaluated against whatever
## snapshots exist inside the range, so the ends guarantee at least two probes). The
## recorder merges these into its state-dump tick set, so declaring an expectation is
## enough to make the data it checks exist. Malformed entries (a bare number where an
## object belongs -- the adjacent `state` field's shape, an easy slip) contribute no
## ticks rather than crashing the live recording; their loud failure is the
## analyzer's validation, which the recorder cannot reach mid-record.
static func expect_ticks(expects: Array) -> Array:
	var out: Array = []
	for e in expects:
		if expect_entry_error(e) != "":
			continue
		var t = e.get("tick")
		var ticks: Array = t if t is Array else [t]
		for v in ticks:
			var tick: int = int(v)
			if not out.has(tick):
				out.append(tick)
	out.sort()
	return out


## Shape-validate one `expect` entry: returns an empty string when usable, else a
## message naming what's wrong. Pure, so the CLI can reject a malformed script with
## the exit-2 usage contract BEFORE evaluation, and check_expectations can stay
## crash-free on entries that reach it anyway (a [480] range typo must surface as an
## error, never as an out-of-bounds abort).
static func expect_entry_error(e) -> String:
	if not (e is Dictionary):
		return "entry is not an object"
	var t = e.get("tick")
	var tick_ok: bool = (t is float or t is int) \
			or (t is Array and (t as Array).size() == 2 \
				and (t[0] is float or t[0] is int) and (t[1] is float or t[1] is int))
	if not tick_ok:
		return "tick must be a number or a [lo, hi] pair"
	if e.has("selected"):
		return DemoSelection.entry_error(e)
	if not (e.get("uid") is float or e.get("uid") is int):
		return "missing numeric uid"
	if e.has("absent"):
		# An absence claim ("this unit is gone by then") names no field or value.
		if not (e.get("absent") is bool) or not bool(e.get("absent")):
			return "absent must be true"
		if e.has("field") or e.has("value") or e.has("tol"):
			return "an absent entry takes no field, value or tol"
		return ""
	if str(e.get("field", "")) == "":
		return "missing field"
	if e.has("min") or e.has("max"):
		# A bound claim ("past this line"): the reading at or above `min` and at or below `max`.
		if e.has("value") or e.has("tol"):
			return "a min/max entry takes no value or tol"
		for key in ["min", "max"]:
			if e.has(key) and not _is_bound_value(e.get(key)):
				return "%s must be a number or an array of numbers and nulls" % key
		return ""
	if not e.has("value"):
		return "missing value"
	if e.has("tol"):
		var tol = e.get("tol")
		if not (tol is float or tol is int) or float(tol) < 0.0:
			return "tol must be a non-negative number"
		if not _is_numeric_value(e.get("value")):
			return "tol applies only to a number or an array of numbers"
	return ""


## Whether `v` is a number or a non-empty array of numbers -- what a `tol` can compare.
static func _is_numeric_value(v) -> bool:
	if v is float or v is int:
		return true
	if not (v is Array) or (v as Array).is_empty():
		return false
	for x in v:
		if not (x is float or x is int):
			return false
	return true


## Whether `v` is a number, or a non-empty array of numbers and nulls (no bound on that component)
## -- what a `min` or `max` can bound.
static func _is_bound_value(v) -> bool:
	if v is float or v is int:
		return true
	if not (v is Array) or (v as Array).is_empty():
		return false
	for x in v:
		if not (x is float or x is int or x == null):
			return false
	return true


## The expectation fields derived_field supplies.
const DERIVED_FIELDS: Array[String] = [
	"slots_across_centreline", "slot_lateral_excess", "slots_beyond_flanks", "grid_off_heading",
	"slot_distance_max", "pairs_within_body_radius", "front_rank_line", "men_facing_about",
	"men_x_extent", "men_hp_total",
]


## Expectation fields derived offline from a FULL record (soldiers_full plus motion_ref), for
## claims about where each man is sent rather than where the unit is. The fields of
## DemoRelationalFields read the men against the men they follow (soldiers_full.relations) and
## are the ones to pin; the slot-based fields below stay only for the pins whose relational
## reading does not hold at the same bound. Null when the record
## cannot supply the field (not one of these names, or a dump without soldiers_full), which
## check_expectations reports as uncheckable. The first three measure sideways from the unit's
## position; grid_off_heading is an angle, slot_distance_max a distance in any direction, and
## the last two read the bodies themselves.
## The first two read every man's body against his own slot along the unit's lateral axis (its
## facing turned a quarter); the third reads every slot against the grid's own footprint, along
## the grid's own file axis:
##
## - slots_across_centreline: men whose slot lies across the centreline from them, each more
##   than half a file pitch off it -- the walk through the block a reshape must not send.
## - slot_lateral_excess: the farthest any man's slot lies sideways of the nearest point of the
##   block's own width to him (his own lateral position when he stands inside it), in world
##   units to 0.1. A man inside the block kept within a pitch of his place reads at most one
##   file pitch; one outside it is measured from the block's edge, which he has to reach anyway.
## - slots_beyond_flanks: men whose slot lies more than half a file pitch outside the slot grid's
##   own footprint -- the men a drill sends out round the block's flank rather than through it.
##   The footprint is motion_ref.slot_grid (DemoState.slot_grid_footprint): the grid's file axis
##   and its extent along it, read off the slots the unit lays out before a drill moves
##   one. It is measured against the grid, not the bodies: the men it counts are walking, so the
##   outermost bodies would move with them (or with a straggler) and the count would change with
##   how far they have got rather than with where they are sent. It is measured along the grid's
##   own axis, not the facing's, so a block whose grid is folded off its facing (a quarter-turn)
##   reads its own width. A dump without the footprint cannot supply it.
## - grid_off_heading: how far (degrees, 0 to 180, to 0.1) the slot grid's front rank faces off
##   the unit's heading: the angle between motion_ref.slot_grid.front and `facing`. A grid square
##   to its heading reads a few tenths of a degree rather than exactly 0, since the dump rounds
##   `facing` to 2 decimals (DemoState.POSITION_DECIMAL_PLACES), up to about 0.4 degrees on its
##   own; a fold the men turned in place (an engage re-face, a drill, a re-face absorbed on riders
##   inside the block) reads as its size. A dump without the footprint cannot supply it.
## - slot_distance_max: the farthest any man's slot lies from where he stands, in world units
##   to 0.1, in any direction. Unlike the lateral fields it sees a walk in depth, such as a
##   re-square that sends a man to the other end of his own file.
## - pairs_within_body_radius: how many pairs of the unit's men stand with their centres closer
##   than one body radius (motion_ref.soldier_body_radius), each overlapping the other by more
##   than half his body: a man walking through another rather than past him. An exact count.
## - front_rank_line: [nearest, farthest] the front rank stands along the unit's facing, in world
##   units to 0.01: the men whose slot lies within half a rank pitch (motion_ref.rank_pitch) of
##   the front-most slot, read off their bodies. A front rank standing on one line reads one
##   value twice; pin it with that value and a `tol` stated in rank pitches.
## - men_x_extent: [farthest west, farthest east] the unit's men stand along the world x axis, in
##   world units to 0.1, read off their bodies alone, so a rout with no slots reads it: a squadron
##   that has run round both sides of a block has men west of its west end and east of its east.
## - men_hp_total: the hit points the unit's living men have left between them
##   (soldiers_full.hp), to 0.1: below the unit's full strength once any blow has landed, whether
##   or not a man has fallen yet, so a claim that a unit took damage does not hang on when the
##   first man dies.
## - men_facing_about: how many of the unit's men face more than a right angle off its heading,
##   read off each man's own facing (soldiers_full.facing): the men of a countermarch on their way
##   back (DuplicatioMarch). An exact count.
##
## Sampled the tick after a reshape, before the men have walked, the first five measure the deal
## itself.
static func derived_field(u: Dictionary, field: String):
	if DemoRelationalFields.FIELDS.has(field):
		var men = u.get("soldiers_full")
		if not (men is Dictionary) or not (men.get("relations") is Dictionary) \
				or not (men.get("pos") is Array):
			return null
		# Facings that are not a list leave only rank_off_facing unreadable.
		var facings = men.get("facing", [])
		return DemoRelationalFields.read(field, men["pos"], facings if facings is Array else [],
				men["relations"])
	if not DERIVED_FIELDS.has(field):
		return null
	if field == "grid_off_heading":
		return _grid_off_heading(u)
	var full = u.get("soldiers_full")
	var ref = u.get("motion_ref")
	if not (full is Dictionary) or not (ref is Dictionary):
		return null
	var pos: Array = full.get("pos", [])
	if field == "men_x_extent":
		if pos.is_empty():
			return null
		var xs: Array = pos.map(func(q: Array) -> float: return float(q[0]))
		return [snappedf(xs.min(), 0.1), snappedf(xs.max(), 0.1)]
	if field == "men_hp_total":
		var hp: Array = full.get("hp", [])
		if hp.is_empty():
			return null
		var total: float = 0.0
		for h in hp:
			total += float(h)
		return snappedf(total, 0.1)
	var slots: Array = full.get("slots", [])
	# Nothing to measure, or bodies and slots out of step (a dump taken while the body layer
	# lags the headcount): a claim about either would pass on nothing, so it is uncheckable.
	if pos.is_empty() or pos.size() != slots.size():
		return null
	if field == "slot_distance_max":
		var farthest: float = 0.0
		for i in range(pos.size()):
			farthest = maxf(farthest, Vector2(pos[i][0], pos[i][1]).distance_to(
					Vector2(slots[i][0], slots[i][1])))
		return snappedf(farthest, 0.1)
	if field == "pairs_within_body_radius":
		return _pairs_within_body_radius(pos, ref)
	var centre_pair: Array = u.get("position", [])
	var facing_pair: Array = u.get("facing", [])
	if centre_pair.size() != 2 or facing_pair.size() != 2:
		return null
	if field == "men_facing_about":
		return _men_facing_about(full.get("facing", []), Vector2(float(facing_pair[0]),
				float(facing_pair[1])), pos.size())
	if field == "front_rank_line":
		return _front_rank_line(pos, slots, Vector2(float(facing_pair[0]), float(facing_pair[1])),
				ref)
	var centre := Vector2(float(centre_pair[0]), float(centre_pair[1]))
	if field == "slots_beyond_flanks":
		return _slots_beyond_flanks(slots, centre, ref)
	var lateral: Vector2 = Vector2(float(facing_pair[0]), float(facing_pair[1])).normalized().orthogonal()
	var half: float = float(ref.get("file_pitch", 0.0)) * 0.5
	var n: int = pos.size()
	var width: float = 0.0
	for i in range(n):
		width = maxf(width, absf((Vector2(slots[i][0], slots[i][1]) - centre).dot(lateral)))
	var crossed: int = 0
	var excess: float = 0.0
	for i in range(n):
		var a: float = (Vector2(pos[i][0], pos[i][1]) - centre).dot(lateral)
		var b: float = (Vector2(slots[i][0], slots[i][1]) - centre).dot(lateral)
		if a * b < 0.0 and absf(a) > half and absf(b) > half:
			crossed += 1
		excess = maxf(excess, absf(b - clampf(a, -width, width)))
	if field == "slots_across_centreline":
		return crossed
	return snappedf(excess, 0.1)


## men_facing_about (see derived_field): how many of the men's own `facings` point more than a
## right angle off the unit's `heading`. Null when the facings do not line up with the `n` bodies.
static func _men_facing_about(facings: Array, heading: Vector2, n: int):
	if facings.size() != n:
		return null
	var about: int = 0
	for f in facings:
		if Vector2(float(f[0]), float(f[1])).dot(heading) < 0.0:
			about += 1
	return about


## pairs_within_body_radius (see derived_field): how many pairs of the men at `pos` stand with
## their centres closer than one body radius, motion_ref.soldier_body_radius. Null with no body
## radius dumped.
static func _pairs_within_body_radius(pos: Array, ref: Dictionary):
	var r: float = float(ref.get("soldier_body_radius", 0.0))
	if r <= 0.0:
		return null
	var pairs: int = 0
	for i in range(pos.size()):
		var a := Vector2(pos[i][0], pos[i][1])
		for j in range(i + 1, pos.size()):
			if a.distance_to(Vector2(pos[j][0], pos[j][1])) < r:
				pairs += 1
	return pairs


## front_rank_line (see derived_field): [nearest, farthest] along `facing`, to 0.01, of the men
## at `pos` whose entry in `slots` lies within half a rank pitch, motion_ref.rank_pitch, of the
## front-most slot. Null with no rank pitch or no facing.
static func _front_rank_line(pos: Array, slots: Array, facing: Vector2, ref: Dictionary):
	var half: float = float(ref.get("rank_pitch", 0.0)) * 0.5
	if half <= 0.0 or facing == Vector2.ZERO:
		return null
	var f: Vector2 = facing.normalized()
	var front: float = -INF
	for s in slots:
		front = maxf(front, Vector2(s[0], s[1]).dot(f))
	var lo: float = INF
	var hi: float = -INF
	for i in range(pos.size()):
		if front - Vector2(slots[i][0], slots[i][1]).dot(f) < half:
			var d: float = Vector2(pos[i][0], pos[i][1]).dot(f)
			lo = minf(lo, d)
			hi = maxf(hi, d)
	return [snappedf(lo, 0.01), snappedf(hi, 0.01)]


## grid_off_heading (see derived_field): the angle in degrees, to 0.1, between the unit record's
## motion_ref.slot_grid.front and its facing. Null when either is missing or malformed.
static func _grid_off_heading(u: Dictionary):
	var ref = u.get("motion_ref")
	if not (ref is Dictionary) or not (ref.get("slot_grid") is Dictionary):
		return null
	var front_pair = ref["slot_grid"].get("front")
	var facing_pair = u.get("facing")
	if not (front_pair is Array) or (front_pair as Array).size() != 2 \
			or not (facing_pair is Array) or (facing_pair as Array).size() != 2:
		return null
	var front := Vector2(float(front_pair[0]), float(front_pair[1]))
	var heading := Vector2(float(facing_pair[0]), float(facing_pair[1]))
	if front.length_squared() == 0.0 or heading.length_squared() == 0.0:
		return null
	return snappedf(rad_to_deg(absf(heading.angle_to(front))), 0.1)


## slots_beyond_flanks (see derived_field): how many of `slots` lie more than half a file pitch
## outside motion_ref.slot_grid's extent along its axis, from `centre`. Null when the footprint
## is missing or malformed.
static func _slots_beyond_flanks(slots: Array, centre: Vector2, ref: Dictionary):
	var grid = ref.get("slot_grid")
	if not (grid is Dictionary):
		return null
	var axis_pair = grid.get("axis")
	var lo = grid.get("lateral_min")
	var hi = grid.get("lateral_max")
	if not (axis_pair is Array) or (axis_pair as Array).size() != 2 \
			or not (lo is float or lo is int) or not (hi is float or hi is int):
		return null
	var axis := Vector2(float(axis_pair[0]), float(axis_pair[1])).normalized()
	var half: float = float(ref.get("file_pitch", 0.0)) * 0.5
	var beyond: int = 0
	for s in slots:
		var b: float = (Vector2(s[0], s[1]) - centre).dot(axis)
		if b < float(lo) - half or b > float(hi) + half:
			beyond += 1
	return beyond


## Evaluate declared demo intent against a dumped transcript: each expectation is
## {tick: N or [lo, hi], uid, field, value} and passes when the named unit's dumped
## record field equals the value at that tick (or at ANY snapshot inside the range --
## ranges express drift-tolerant claims like "engages between 780 and 840"). An entry with
## `min` and/or `max` in place of `value` is a bound claim ("its westmost man stands west of
## the block"): it passes when the reading, component by component, is at or above `min` and at
## or below `max`, a null component or a missing key bounding nothing. Returns
## one verdict per expectation, shaped like analyze()'s own verdicts so callers gate
## the same way. A missing snapshot, unit, or field is a failure, not a skip: an
## expectation that cannot be checked is an authoring error the run must surface.
## A malformed entry likewise yields a FAILED verdict naming the shape problem (the
## CLI additionally rejects malformed scripts up front with its usage exit code).
static func check_expectations(expects: Array, snapshots: Array) -> Array:
	var out: Array = []
	for e in expects:
		var shape_error: String = expect_entry_error(e)
		if shape_error != "":
			out.append({"uid": -1, "metric": "expect:(malformed entry)", "pass": false,
					"worst": shape_error, "threshold": str(e)})
			continue
		var t = e.get("tick")
		var lo: int = int(t[0]) if t is Array else int(t)
		var hi: int = int(t[1]) if t is Array else int(t)
		var uid: int = int(e.get("uid", -1))
		var when: String = str(lo) if lo == hi else "%d-%d" % [lo, hi]
		if e.has("absent"):
			out.append(_check_absent(uid, lo, hi, when, snapshots))
			continue
		if e.has("selected"):
			out.append(DemoSelection.verdict(e, lo, hi, when, snapshots))
			continue
		var field: String = str(e.get("field", ""))
		var bounded: bool = e.has("min") or e.has("max")
		var expected = {"min": e.get("min"), "max": e.get("max")} if bounded else e.get("value")
		var tol: float = float(e.get("tol", 0.0))
		var probed := false
		var passed := false
		var actual = null
		for snap in snapshots:
			var tick: int = int(snap.get("tick", -1))
			if tick < lo or tick > hi:
				continue
			for u in snap.get("units", []):
				if int(u.get("uid", -1)) != uid:
					continue
				var value = null
				if u.has(field):
					value = u[field]
				else:
					value = derived_field(u, field)
					if value == null:
						continue
				probed = true
				actual = value
				if (bounded and _within_bounds(e.get("min"), e.get("max"), actual)) \
						or (not bounded and _values_match(expected, actual, tol)):
					passed = true
			if passed:
				break
		out.append({"uid": uid, "metric": "expect:%s@%s" % [field, when],
				"pass": probed and passed,
				"worst": actual if probed else "(no snapshot/unit/field in range)",
				"threshold": expected})
	return out


## The per-unit metrics `analyze` emits, the only names an exemption can forgive: an exemption
## keyed on any other name (a retired metric, a typo) forgives nothing and would sit unnoticed.
const EXEMPTABLE_METRICS: Array[String] = [
	"blob", "overlap", "follow_error", "misslotted", "facing_whipsaw", "facing_flutter",
	"superphysical_speed", "path_crossing", "file_crossing", "drill_out_of_place",
	"snapped_round",
]


## Shape-validate one `defect_exemptions` entry: empty string when usable, else a message
## naming what's wrong. An entry names the units it covers and states why:
##
##   "defect_exemptions": { "path_crossing": {"uids": [0], "reason": "..."} }
##
## Both fields are mandatory. The reason, because an exemption without a stated
## justification is indistinguishable from someone silencing a real defect, and the whole
## value of a deterministic scan is that suppressing it has to be argued in writing. The
## uid list, because most clips carry several units and a metric-wide exemption would
## forgive every one of them -- including a unit whose failure is genuine and unrelated to
## the maneuver being excused. Naming the units keeps an exemption as narrow as the claim
## behind it.
static func exemption_error(metric, entry) -> String:
	if not (metric is String) or String(metric).strip_edges().is_empty():
		return "exemption key must be a metric name"
	if not EXEMPTABLE_METRICS.has(String(metric)):
		return "'%s' is not a metric the analyzer emits (one of %s)" % [
				str(metric), ", ".join(EXEMPTABLE_METRICS)]
	if not (entry is Dictionary):
		return "exemption for '%s' must be an object with `uids` and `reason`" % str(metric)
	var uids = (entry as Dictionary).get("uids")
	if not (uids is Array) or (uids as Array).is_empty():
		return "exemption for '%s' needs a non-empty `uids` list" % str(metric)
	for u in uids:
		if not (u is float or u is int):
			return "exemption for '%s' has a non-numeric uid: %s" % [str(metric), str(u)]
	var reason = (entry as Dictionary).get("reason")
	if not (reason is String) or String(reason).strip_edges().is_empty():
		return "exemption for '%s' needs a non-empty reason" % str(metric)
	return ""


## Apply a demo script's declared `defect_exemptions` to its verdicts. A verdict is
## forgiven only when BOTH its metric and its uid are named, and it then carries the
## reason so the analyzer prints it as EXEMPT rather than silently dropping it -- an
## exemption stays visible in every run's output.
##
## The per-uid match is what keeps an exemption honest. `analyze` flattens every unit's
## verdicts into one array, so matching on metric alone would forgive a second unit's
## genuine, unrelated failure in the same clip, and that collapsed verdict set feeds the
## website demo-diff comparison as well as the gating scan.
##
## `stale_exempt` marks a named unit whose metric was passing anyway: that unit no longer
## trips the check, so its claim has outlived its reason and wants removing. Scoping by
## uid is what makes this readable on a multi-unit clip -- a metric-wide match would report
## STALE off whichever unit happened to be passing, and acting on it would delete the
## exemption another unit still needs. A stale exemption is reported, not failed: failing
## it would redden the very PR that fixed the underlying defect.
##
## A uid named here that has no verdict at all (a typo) simply matches nothing, so the
## clip stays red -- the fail-safe direction.
## With `ignore` the exemptions excuse nothing: a verdict keeps its own pass or fail, and one that an
## exemption names carries its reason as `exempt_ignored`. That is the reading to take before an
## exemption is added, dropped, or compared with another branch.
static func apply_exemptions(verdicts: Array, exemptions: Dictionary, ignore: bool = false) -> Array:
	var out: Array = []
	for v in verdicts:
		var entry = exemptions.get(String(v.get("metric", "")))
		if not (entry is Dictionary) or not _exempts_uid(entry, int(v.get("uid", -1))):
			out.append(v)
			continue
		var marked: Dictionary = (v as Dictionary).duplicate()
		if ignore:
			marked["exempt_ignored"] = String((entry as Dictionary).get("reason", ""))
			out.append(marked)
			continue
		marked["stale_exempt"] = bool(v["pass"])
		marked["exempt"] = String((entry as Dictionary).get("reason", ""))
		marked["pass"] = true
		out.append(marked)
	return out


## One verdict as the analyzer prints it. worst/threshold are numbers for the defect metrics but
## can be strings for expectation verdicts, so they print as-is. An exemption prints in place of
## the verdict, with its reason (STALE marks one the clip has outgrown). A passing verdict that
## carries a warning (a drill stalled at the clip's end) prints WARN. misslotted also names the
## men it left out, walking to their places in a drill. A metric read tick by tick says when it was at
## its worst and when it first went past its threshold (DemoWhen).
static func verdict_line(v: Dictionary) -> String:
	var label: String = "PASS" if v["pass"] else "FAIL"
	if v["pass"] and bool(v.get("warn", false)):
		label = "WARN"
	if v.has("exempt"):
		label = "STALE" if bool(v.get("stale_exempt", false)) else "EXEMPT"
	var walking_note: String = ""
	if int(v.get("walking_max", 0)) > 0:
		walking_note = " walking_max=%d walking_last=%d" % [int(v["walking_max"]),
				int(v.get("walking_last", 0))]
	return "%s uid%d %-20s worst=%s threshold=%s%s%s%s" % [
			label, v["uid"], v["metric"], str(v["worst"]), str(v["threshold"]),
			DemoWhen.note(v), walking_note,
			("  <- " + str(v["exempt"])) if v.has("exempt") else
			("  <- exemption not applied: " + str(v["exempt_ignored"])) if v.has("exempt_ignored") else ""]


## How many of `verdicts` pass only because an exemption excuses the fault.
static func excused(verdicts: Array) -> int:
	return verdicts.filter(func(v: Dictionary) -> bool:
			return v.has("exempt") and not bool(v.get("stale_exempt", false))).size()


## Does this exemption entry name `uid` among the units it covers?
static func _exempts_uid(entry: Dictionary, uid: int) -> bool:
	for u in entry.get("uids", []):
		if int(u) == uid:
			return true
	return false


## Whether `actual` (a number, or an array of numbers read component by component) is at or above
## `lo` and at or below `hi`, each null for no bound on that side.
static func _within_bounds(lo, hi, actual) -> bool:
	var vals: Array = actual if actual is Array else [actual]
	for side in [-1, 1]:
		var bound = lo if side < 0 else hi
		if bound == null:
			continue
		var bs: Array = bound if bound is Array else [bound]
		if bs.size() != vals.size():
			return false
		for i in range(vals.size()):
			if not (vals[i] is float or vals[i] is int):
				return false
			if bs[i] != null and float(side) * (float(vals[i]) - float(bs[i])) > 0.0:
				return false
	return true


static func _values_match(expected, actual, tol: float = 0.0) -> bool:
	if (expected is float or expected is int) and (actual is float or actual is int):
		# An explicit tol is inclusive; with none, the old exact-match slack applies.
		if tol > 0.0:
			return absf(float(expected) - float(actual)) <= tol
		return absf(float(expected) - float(actual)) < 0.001
	# A numeric [x, y] pair within `tol` on each component, for a position that may drift
	# by a fraction of a world unit across platforms.
	if tol > 0.0 and expected is Array and actual is Array \
			and (expected as Array).size() == (actual as Array).size():
		for i in range((expected as Array).size()):
			var a = expected[i]
			var b = actual[i]
			if not ((a is float or a is int) and (b is float or b is int)):
				return false
			if absf(float(a) - float(b)) > tol:
				return false
		return true
	return str(expected) == str(actual)


## An `absent` expectation: passes when some snapshot inside [lo, hi] carries no record
## for `uid` AND an earlier snapshot did -- the unit was in play and has left it
## (annihilated, escaped, merged) by then. A uid that never appears at all fails, as does a
## snapshot without a `units` list (unreadable, not empty), every snapshot in range still
## listing it, or no snapshot in range at all.
static func _check_absent(uid: int, lo: int, hi: int, when: String, snapshots: Array) -> Dictionary:
	var probed := false
	var gone := false
	var seen_before := false
	var malformed := false
	for snap in snapshots:
		var tick: int = int(snap.get("tick", -1))
		if tick > hi:
			continue
		if not (snap.get("units") is Array):
			if tick >= lo:
				malformed = true
			continue
		var present := false
		for u in snap["units"]:
			if int(u.get("uid", -1)) == uid:
				present = true
				break
		if tick < lo:
			seen_before = seen_before or present
			continue
		probed = true
		if present:
			seen_before = true
		elif seen_before:
			gone = true
		# No early exit: every snapshot up to `hi` is still read, so an unreadable one after
		# the unit is gone fails the claim too.
	var ok: bool = probed and gone and not malformed
	var worst: String = "absent"
	if malformed:
		worst = "(snapshot without a units list)"
	elif not probed:
		worst = "(no snapshot in range)"
	elif not seen_before:
		worst = "(never present -- nothing to have left)"
	elif not gone:
		worst = "present"
	return {"uid": uid, "metric": "expect:absent@%s" % when, "pass": ok,
			"worst": worst, "threshold": "absent"}


static func _vec(pair) -> Vector2:
	return Vector2(float(pair[0]), float(pair[1]))


## Map a sim formation name to the expected HUD display text. Optional
## `file_pitch_wu` / `rank_pitch_wu` are the dumped live slot-center pitches
## (already density-scaled). When omitted (or unknown mode) this returns "" so
## the HUD check skips rather than guessing. Does NOT import Unit -- this file
## runs under bare `godot -s` with no Settings autoload.
const DistanceLegendRef = preload("res://scripts/DistanceLegend.gd")
const _FORMATION_LABEL_SUFFIX := {
	"NORMAL": "",
	"TIGHT": " locked",
	"LOOSE": "",
	"SQUARE": " Square",
	"SHIELD_WALL": " Shield Wall",
	"TESTUDO": " Testudo",
	"SCHILTRON": " Schiltron",
}


static func hud_formation_name(sim_formation: String, file_pitch_wu: float = -1.0,
		rank_pitch_wu: float = -1.0) -> String:
	if not _FORMATION_LABEL_SUFFIX.has(sim_formation):
		return ""
	if file_pitch_wu < 0.0:
		return ""
	# Square/schiltron geometry is isotropic at file pitch (formation_slots
	# omits rank). Rebuild must match that, not the unused rank dump.
	var rank: float = rank_pitch_wu
	if sim_formation == "SQUARE" or sim_formation == "SCHILTRON":
		rank = -1.0
	var interval: String = DistanceLegendRef.interval_pair_label(file_pitch_wu, rank)
	return interval + _FORMATION_LABEL_SUFFIX[sim_formation]


## `caption` with a trailing faction historical-name parenthetical removed:
## "0.45 m locked (synaspismos)" -> "0.45 m locked". Once a battle side has a faction, the HUD
## appends that side's historical name for the mode (Faction.get_formation_display_name), so a
## raw string compare against the sim rebuild would report every faction battle as a HUD
## mismatch. Stripping it keeps this metric on the interval-and-stance caption, which is the
## part that carries sim state -- the historical name is keyed on the very formation mode the
## comparison already covers, and no rebuilt caption ever contains a parenthesis of its own
## (DistanceLegend.interval_pair_label emits digits, "x", and a unit only).
static func strip_historical_name(caption: String) -> String:
	if not caption.ends_with(")"):
		return caption
	var open: int = caption.rfind(" (")
	if open <= 0:
		return caption
	return caption.substr(0, open)


## Check consistency between the player-visible HUD readout and sim state across all snapshots.
## Emits verdicts for formation display and selection display whenever hud data is present.
## Mismatches must sustain across MIN_SUSTAIN consecutive samples to fail, accommodating
## 1-frame latency between a physics-tick sim write and the process-frame HUD text refresh.
static func check_hud_consistency(snapshots: Array) -> Array:
	var out: Array = []
	var has_hud_data: bool = false
	var formation_run := 0
	var worst_formation_run := 0
	var selection_run := 0
	var worst_selection_run := 0
	var worst_formation: String = ""
	var worst_selection: String = ""

	for snap in snapshots:
		if not (snap is Dictionary) or not (snap as Dictionary).has("hud"):
			continue
		has_hud_data = true
		var hud: Dictionary = snap["hud"]
		var shown_uid = hud.get("shown_unit_uid")
		var tick: int = int(snap.get("tick", 0))

		if shown_uid == null or int(shown_uid) < 0:
			# No unit selected: control bar should not be active
			if hud.get("ctrl_bar_visible", false) == true:
				selection_run += 1
				worst_selection_run = maxi(worst_selection_run, selection_run)
				if worst_selection == "":
					worst_selection = "tick %d: ctrl_bar visible with no unit selected" % tick
			else:
				selection_run = 0
			formation_run = 0
			continue

		var uid: int = int(shown_uid)
		var matching_unit: Dictionary = {}
		for u in snap.get("units", []):
			if int(u.get("uid", -1)) == uid:
				matching_unit = u
				break

		if matching_unit.is_empty():
			selection_run += 1
			worst_selection_run = maxi(worst_selection_run, selection_run)
			if worst_selection == "":
				worst_selection = "tick %d: shown uid %d not present in sim units" % [tick, uid]
		else:
			selection_run = 0

		# 1. Formation verification: HUD button text vs dumped caption, else rebuilt
		# from dumped pitches (never via Unit -- this analyzer has no autoloads).
		# When both the dump caption and the pitch rebuild exist, they must agree
		# -- suffix-map drift or a stale formation_summary is a real mismatch.
		# Fail closed: a selected unit whose mode is missing from the suffix map,
		# or whose HUD caption is blank while an expected label exists, is a
		# mismatch -- do not skip and reset the run.
		var sim_formation: String = str(matching_unit.get("formation", ""))
		var hud_formation: String = strip_historical_name(
				str(hud.get("formation_text", "")).strip_edges())
		if not matching_unit.is_empty():
			var pitch: float = float(matching_unit.get("file_pitch", -1.0))
			var rank: float = float(matching_unit.get("rank_pitch", -1.0))
			if pitch < 0.0 and matching_unit.has("motion_ref"):
				var ref: Dictionary = matching_unit["motion_ref"]
				pitch = float(ref.get("file_pitch", -1.0))
				rank = float(ref.get("rank_pitch", -1.0))
			var unknown_mode := (
					sim_formation != "" and not _FORMATION_LABEL_SUFFIX.has(sim_formation))
			var rebuilt: String = hud_formation_name(sim_formation, pitch, rank)
			var dumped_label: String = str(matching_unit.get("formation_label", "")).strip_edges()
			var expected: String = dumped_label if dumped_label != "" else rebuilt
			var dump_rebuild_mismatch := (
					dumped_label != "" and rebuilt != "" and dumped_label != rebuilt)
			var blank_hud := expected != "" and hud_formation == ""
			if unknown_mode or blank_hud or (
					expected != "" and (hud_formation != expected or dump_rebuild_mismatch)):
				formation_run += 1
				worst_formation_run = maxi(worst_formation_run, formation_run)
				if worst_formation == "":
					if unknown_mode:
						worst_formation = (
								"tick %d: unknown formation '%s'" % [tick, sim_formation])
					elif dump_rebuild_mismatch:
						worst_formation = (
								"tick %d: formation_label '%s' vs pitch rebuild '%s'"
								% [tick, dumped_label, rebuilt])
					elif blank_hud:
						worst_formation = (
								"tick %d: blank hud vs expected '%s'" % [tick, expected])
					else:
						worst_formation = "tick %d: sim %s vs hud '%s'" % [
								tick, sim_formation, hud_formation]
			else:
				formation_run = 0
		else:
			formation_run = 0

	if has_hud_data:
		var sustain_req := MIN_SUSTAIN if snapshots.size() >= MIN_SUSTAIN else 1
		out.append({
			"uid": -1,
			"metric": "hud_formation_consistency",
			"pass": worst_formation_run < sustain_req,
			"worst": worst_formation if worst_formation_run >= sustain_req else 0,
			"threshold": 0,
		})
		out.append({
			"uid": -1,
			"metric": "hud_selection_consistency",
			"pass": worst_selection_run < sustain_req,
			"worst": worst_selection if worst_selection_run >= sustain_req else 0,
			"threshold": 0,
		})
	return out
