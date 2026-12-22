class_name UnitFormation
## Formation-block geometry for a Unit, extracted from Unit.gd: the file count
## (frontage) and the centred, wider-than-deep grid of local-space slot offsets a
## regiment's soldiers arrange into. Pure and deterministic -- a function of the unit's
## soldier counts and the FORMATION_* constants only -- so it's directly unit-testable and
## replay-safe. The render's per-mark jitter and the world-space transform live elsewhere
## (Unit / the flock render); this is just the bare block layout.


## Number of files (columns) for `n` soldiers: a wider-than-deep grid
## (FORMATION_ASPECT files per rank). Pure of n.
static func _files(n: int) -> int:
	return maxi(1, int(ceil(sqrt(float(n) * Unit.FORMATION_ASPECT))))


# "Close the ranks": a heavily-mauled unit narrows its AUTO frontage one notch so
# the survivors reform into a deeper, denser block instead of holding the full-strength
# line's width with a thin, brittle depth -- the historical practice the file-closer
# (ouragos) enforced (see UnitFormation.block_slots' docstring).
# Trigger on a single hysteresis-gapped fraction-of-strength crossing, evaluated ONCE PER
# TICK and cached (Unit._ranks_closed), not recomputed continuously -- the same
# every-soldier-jumps-at-once churn the stable full-strength frontage above already
# avoids. CONTRACT_FRAC (50%) is a worked example: a unit down to half
# strength has lost enough depth that a still-full-width line is reading as thin cover,
# not a solid block. RECOVER_FRAC sits a further 15 points up (mirrors FormationTier's
# PROMOTE/DEMOTE gap) so a unit hovering right at half strength -- reinforced by absorb(),
# or just trading casualties back and forth near the line -- doesn't flap the whole grid
# back and forth tick to tick; it only re-widens once meaningfully recovered.
const CLOSE_RANKS_CONTRACT_FRAC: float = 0.5
const CLOSE_RANKS_RECOVER_FRAC: float = 0.65
# How far outside the widest rank's outermost man, in file pitches, the lane a hold-ground walker
# heads out for lies when his own cell is on his rank's centre line (each pitch he stands off
# that centre adds one more; see apply_traverse_flank_arcs). He heads down the side toward the
# foot of that lane, and turns in short of it. A gameplay tunable, the default of
# Unit.traverse_arc_clearance. 2.0 keeps a full rank's outermost walker on the path the arcs gave
# him when the distance was read from his own rank: twice its half-width plus 2.0 pitches from the
# centre line. It also keeps every lane more than a foot soldier's width out in testudo, whose
# pitch is 0.6 of that width, so there too a walker turns at touching distance, short of his lane.
const TRAVERSE_ARC_CLEARANCE: float = 2.0


## Whether the auto frontage should currently be contracted a notch, with hysteresis:
## contract at or below CLOSE_RANKS_CONTRACT_FRAC of max strength, recover at or above
## CLOSE_RANKS_RECOVER_FRAC, and HOLD the current state in the gap between (so a unit
## sitting near the line doesn't flicker the grid tick to tick). Mirrors
## SoldierFlock.lod_should_detail's currently-active-plus-new-reading shape. Pure --
## unit-testable without a live Unit.
static func should_close_ranks(currently_closed: bool, soldiers: int, max_soldiers: int) -> bool:
	if max_soldiers <= 0:
		return currently_closed
	var frac: float = float(soldiers) / float(max_soldiers)
	if frac <= CLOSE_RANKS_CONTRACT_FRAC:
		return true
	if frac >= CLOSE_RANKS_RECOVER_FRAC:
		return false
	return currently_closed


## Number of files (columns) for `count` soldiers at `size` men per subunit:
## fields ceil(count / size) subunits as columns, floored at 1.
static func auto_files_for_subunit_size(count: int, size: int) -> int:
	if count <= 0 or size <= 0:
		return 1
	return maxi(1, int(ceil(float(count) / float(size))))


## Number of columns (frontage) for `n` cavalry soldiers in a squadron block.
## Unlike heavy infantry, cavalry does not derive its frontage from the line-infantry FORMATION_ASPECT.
## An interim aspect-~1.0 approximation of the square/oblong squadron shapes described by
## ancient tacticians (e.g. Asclepiodotus 7.2-7.5), delegating to square_files(n). Pure of n.
static func cavalry_files(n: int) -> int:
	return square_files(n)


## The frontage `u` goes back to once the files that have fallen back to pass a gap come up again
## (FilesFallBack), and its frontage where none have: what an order to widen or narrow it is read against.
static func own_frontage(u: Unit) -> int:
	return frontage(u) if u._fronts_before.is_empty() else u._fronts_before[0]


## The regiment's stable file count (frontage).
##
## Under declared subunit size (`FILE_GROUP` with `subunit_size > 0`), a unit fields
## `auto_files_for_subunit_size(max_soldiers, subunit_size)` files (subunits) at full strength.
## To prevent per-casualty target-slot churn during melee, loss of soldiers narrows the unit
## at the discrete hysteresis-gapped `_ranks_closed` threshold (<= 50% max strength), where
## auto frontage steps down to `auto_files_for_subunit_size(ceil(max_soldiers * 0.5), subunit_size)`
## (the fixed 50%-of-max-strength count) so the mauled survivors reform into fewer subunit columns
## -- resolving the `_ranks_closed` overlap explicitly without multi-step narrowing during melee.
## For cavalry (Phase 3 interim: structureless squadron block), frontage derives from `cavalry_files(max_soldiers)`
## (Asclepiodotus 7.4 square/oblong squadron) at full strength and `narrowed_files()` when `_ranks_closed`.
## For other foot types without a declared subunit size (NONE, LATERAL_HALVES), frontage uses `_files(max_soldiers)`
## at full strength and `narrowed_files()` when `_ranks_closed` is true.
##
## A player-set `frontage_override` (> 0) wins over the auto width in all cases, clamped to
## [1, max_soldiers]. Player frontage overrides and drag handle resizes specify direct file counts.
static func frontage(u: Unit) -> int:
	if u.frontage_override > 0:
		return clampi(u.frontage_override, 1, maxi(1, u.max_soldiers))
	if u.subunit_structure == Unit.SubunitStructure.FILE_GROUP and u.subunit_size > 0:
		var full: int = auto_files_for_subunit_size(u.max_soldiers, u.subunit_size)
		if u._ranks_closed:
			var half_count: int = int(ceil(float(u.max_soldiers) * CLOSE_RANKS_CONTRACT_FRAC))
			var closed: int = auto_files_for_subunit_size(half_count, u.subunit_size)
			return mini(full, closed)
		return full
	if u.is_cavalry:
		var full_cav: int = cavalry_files(u.max_soldiers)
		if u._ranks_closed:
			return narrowed_files(full_cav)
		return full_cav
	var full_files: int = _files(u.max_soldiers)
	if u._ranks_closed:
		return narrowed_files(full_files)
	return full_files


## Half-width (local +/-X extent, world units) of a FRESH, full-strength unit's
## formation block -- `_half_width` at FULL frontage, before any ranks-closed narrowing or
## player frontage_override apply. `spacing` is the formation's world-unit FILE pitch.
## Optional `subunit_structure` and `subunit_size` allow pre-spawn calculation for types with
## declared subunit sizes (Spearmen). `is_cavalry` allows pre-spawn calculation for cavalry
## squadron frontage (Asclepiodotus 7.4 square/oblong).
static func half_width_for_soldiers(count: int, spacing: float, subunit_structure: int = 0, subunit_size: int = 0, is_cavalry: bool = false) -> float:
	var files: int
	if subunit_structure == Unit.SubunitStructure.FILE_GROUP and subunit_size > 0:
		files = auto_files_for_subunit_size(count, subunit_size)
	elif is_cavalry:
		files = cavalry_files(count)
	else:
		files = _files(count)
	return (files - 1) * 0.5 * spacing


## File count for a drag-resize handle pulled to `half_width` world units from the
## regiment's centre along its file axis. A grid of f files spans (f-1) gaps of
## `spacing`, so its half-width is (f-1)/2 * spacing; invert that and round to the
## nearest file. `spacing` defaults to the plain FORMATION_SPACING constant, but a
## live unit's actual grid may be density-scaled (LOOSE order) or per-type
## (cavalry's wider files) -- callers with a unit on hand should pass
## `u.file_pitch_wu()` so the inverse mapping matches what slots() actually laid out. Clamped to [1, max_soldiers]. Pure
## -- unit-testable, and the drag preview and the committed value read the same mapping.
static func files_for_halfwidth(half_width: float, max_soldiers: int,
		spacing: float = Unit.FORMATION_SPACING) -> int:
	var f: int = int(round(2.0 * half_width / spacing)) + 1
	return clampi(f, 1, maxi(1, max_soldiers))


## "%d file(s)" with correct singular/plural, for the HUD readout and resize preview.
static func files_label(n: int) -> String:
	return "%d file" % n if n == 1 else "%d files" % n


## "%d file(s)" or "%d file(s) (%d/file)" for the HUD readout and resize preview when a Unit is available.
## Appends (%d/file) only when at default full-strength declared subunit frontage without player override.
static func files_label_for_unit(u: Unit, n: int) -> String:
	var base: String = files_label(n)
	if u != null and u.subunit_structure == Unit.SubunitStructure.FILE_GROUP and u.subunit_size > 0:
		if u.frontage_override == 0 and not u._ranks_closed and n == auto_files_for_subunit_size(u.max_soldiers, u.subunit_size):
			return "%s (%d/file)" % [base, u.subunit_size]
	return base



## Local-space slot offsets for `n` soldier marks: a centred, wider-than-deep grid (front
## rank toward -Y, the rotated "forward"). Pure and deterministic -- a function of `n`,
## the unit's frontage, its density (TIGHT/NORMAL/LOOSE scales spacing without changing
## the file/rank count), and its anchor shift (an asymmetric explicatio/duplicatio holds
## one flank fixed instead of centring the block; 0.0 is the plain centred behaviour) --
## so it's unit-testable; the render adds stable jitter on top.
static func slots(u: Unit, n: int) -> PackedVector2Array:
	var out := block_slots(n, frontage(u), u.file_pitch_wu(), u.rank_pitch_wu())
	return apply_frontage_anchor_offset(out, u.frontage_anchor_offset)


## Shift every slot in `out` by `offset` world units along local X -- the
## frontage_anchor_offset shift `slots()` above applies for an asymmetric explicatio/
## duplicatio, factored out so Unit.formation_slots' file-major branch
## (file_major_block_slots) can apply the identical shift without duplicating the loop. A
## zero offset (the plain centred case) is a no-op. Pure -- mutates and returns the same
## array reference for convenience; callers already own a fresh array from block_slots/
## file_major_block_slots, so there is nothing else referencing it to alias.
static func apply_frontage_anchor_offset(out: PackedVector2Array, offset: float) -> PackedVector2Array:
	if offset != 0.0:
		var shift := Vector2(offset, 0.0)
		for i in range(out.size()):
			out[i] = out[i] + shift
	return out


# --- Grid operations (#367) --------------------------------------------------
# Primitives that reshape the formation grid -- transpose ranks<->columns, change the
# file count (split/merge), and change density (spacing) -- all in the unit's LOCAL frame,
# independent of its world position or facing. Pure functions of (n, files, spacing), so
# they're unit-testable and replay-safe. A maneuver layers a body relabel on top (which
# soldier takes which new slot); these just lay out the target shape.


## Rank count (rows) for `n` soldiers at the given `files` frontage.
static func ranks_for(n: int, files: int) -> int:
	if n <= 0 or files <= 0:
		return 0
	return int(ceil(float(n) / float(files)))


## Lateral slot offset that opens a centre corridor for a line-relief pass-through.
## Back ranks (rank > 0) push outward along `corridor_perp_local` in proportion to
## their lateral coordinate -- flank men step aside, the centre stays put, so the
## partner's front line can march between. `spread_strength` is the caller's
## 0..`Unit.RELIEF_CORRIDOR_SPREAD_MAX` scale (that maximum at full overlap, matching
## `Unit._relief_corridor_spread_strength()`'s own range). The live Unit caller
## multiplies that scale by `relief_corridor_rank_gate` first so only ranks the
## partner occupies (plus lookahead) receive it; this function itself treats the
## value as a plain multiplier and does not clamp it. Depth ramps from 0 on the
## front rank to 1 on the rearmost. Pure, deterministic, replay-safe.
static func relief_corridor_slot_offset(slot_local: Vector2, rank: int, ranks: int,
		corridor_perp_local: Vector2, spread_strength: float) -> Vector2:
	if spread_strength <= 0.0 or ranks <= 1 or rank <= 0:
		return Vector2.ZERO
	var back_frac: float = float(rank) / float(ranks - 1)
	var lateral: float = slot_local.dot(corridor_perp_local)
	return corridor_perp_local * lateral * spread_strength * back_frac


## 0..1 weight for whether a rank at local `rank_y` should open a corridor, given a
## partner whose block occupies `[partner_local_y - partner_half_depth,
## partner_local_y + partner_half_depth]`. Full weight inside that interval; linear
## falloff across `lookahead` past either edge so the lane is open before the
## partner arrives. A non-positive lookahead makes the gate a hard box. Pure,
## deterministic, replay-safe -- the caller supplies the partner's projected
## half-depth along this block's rank axis.
static func relief_corridor_rank_gate(rank_y: float, partner_local_y: float,
		partner_half_depth: float, lookahead: float) -> float:
	var dist_outside: float = maxf(0.0,
			absf(rank_y - partner_local_y) - maxf(0.0, partner_half_depth))
	if lookahead <= 0.0:
		return 1.0 if dist_outside <= 0.0 else 0.0
	return clampf(1.0 - dist_outside / lookahead, 0.0, 1.0)


## Projected half-size of a partner AABB onto this block's rank axis. `partner_half`
## is (half-width, half-depth) in the partner's own local frame; `rel_ang` is
## partner_world_angle - this_world_angle. Same-facing (rel_ang = 0) returns the
## partner's half-depth; a right-angle partner returns its half-width. Pure,
## deterministic, replay-safe.
static func relief_corridor_partner_half_along_rank(partner_half: Vector2, rel_ang: float) -> float:
	return absf(partner_half.x * sin(rel_ang)) + absf(partner_half.y * cos(rel_ang))


## The general grid layout: `n` slots in a centred, wider-than-deep block with `files`
## columns at `spacing` px, front rank toward -Y. Full ranks span the whole frontage; a
## partial rear rank closes up onto the CENTRE files of that same frontage, so its survivors
## stay centred within the frontage -- the men step up toward the middle rather than fanning
## out to the wings. This mirrors how a phalanx or
## legion closed after casualties: the file (column), led at the front and closed at the
## rear by the ouragos/file-closer, was the unit of cohesion; the outer files shortened as
## the wings closed toward the standard while the centre files stayed deepest.
##
## The partial rank stays laterally centred to the half-file: when its count and the frontage
## have opposite parity it straddles the centre line on HALF-columns (offset by half a
## spacing), so it is both symmetric about the unit centre (centroid on the axis) and still a
## regular grid -- each survivor sits half a file off the men ahead, closed toward the centre.
## `slots()` is the wrapper that feeds it the unit's frontage and the default spacing; grid-ops
## feed it reshaped (files, spacing) for the transposed / widened / opened block.
##
## `rank_pitch` makes the grid ANISOTROPIC: `spacing` is the lateral file pitch, and a
## non-negative `rank_pitch` sets the depth between ranks independently. A mounted
## soldier occupies far more ground nose-to-tail than knee-to-knee, so a cavalry grid
## needs ranks several times deeper than its files -- the default (-1.0, meaning "same
## as spacing") keeps every existing foot-formation caller exactly as it was.
static func block_slots(n: int, files: int, spacing: float,
		rank_pitch: float = -1.0) -> PackedVector2Array:
	var out := PackedVector2Array()
	if n <= 0 or files <= 0:
		return out
	var depth: float = rank_pitch if rank_pitch >= 0.0 else spacing
	var ranks: int = ranks_for(n, files)
	var y0: float = -(ranks - 1) * 0.5 * depth
	for i in range(n):
		var file: int = i % files
		var rank: int = i / files
		var rank_count: int = mini(files, n - rank * files)
		# Close the rank onto the centre files of the full frontage: the survivors span a
		# contiguous, laterally-centred run of columns (rx0 = -(rank_count-1)/2), so a short
		# rear rank clusters on the middle files while the wings shorten -- and it stays exactly
		# symmetric about the unit centre, keeping the block's centroid on the axis.
		var rx0: float = -(rank_count - 1) * 0.5 * spacing
		out.push_back(Vector2(rx0 + file * spacing, y0 + rank * depth))
	return out


# --- File-major casualty reflow ----------------------------------------------
# block_slots above lays soldier i out at (file = i % files, rank = i / files) -- purely a
# function of the LIVE array index, so any casualty anywhere in the block reflows every
# later soldier's file AND rank (SoldierMelee.reap() compacts the array, shifting every
# later index down). file_major_block_slots instead takes each soldier's own PERSISTENT
# file assignment (Unit._sim_soldier_file, kept in sync with a casualty the same way every
# other per-soldier array is -- trimmed at the dead soldier's index, never recomputed) and
# lays each file out as its own independent column: a soldier's rank is how many EARLIER
# array entries share its same file id, so a casualty only shortens ITS OWN file's rear --
# every other file's soldiers keep the exact rank (and therefore slot) they already had.


## Local-space slot offsets for soldiers laid out FILE-MAJOR: `file_ids[i]` gives soldier
## i's persistent file assignment (0..files-1), index-aligned with the live soldier array
## (see Unit._sim_soldier_file / _ensure_file_assignment). Within each file, survivors
## occupy consecutive ranks from the front -- a soldier's rank is how many EARLIER array
## entries share its same file id -- so a casualty only shortens its OWN file's rear; other
## files are untouched. Unlike block_slots (which derives every soldier's cell fresh from a
## row-major index/files divide, reassigning cells on every casualty), a soldier's file
## never changes just because a soldier in ANOTHER file died. Files are centred on the FULL
## frontage (not the live count), so a file's lateral (x) position never moves either --
## deliberately NOT block_slots' "close toward centre" narrowing for a partial rank, since
## that narrowing depends on how many OTHER files are currently occupied at the same depth,
## which is exactly the cross-file coupling file-major mode exists to avoid. The block's
## depth (y0) centres on whichever file currently has the most survivors, mirroring
## block_slots' own centred-on-max-depth convention. Out-of-range file ids clamp into
## [0, files-1] defensively (never crash on a stale/misaligned array).
##
## `rank_ids`, when supplied at full length, gives each soldier's depth WITHIN his file
## explicitly instead of deriving it from array order (see
## Unit._sim_soldier_rank / deal_ranks_by_depth). Array order is a fine answer for a block
## that has only ever lost men -- the survivors keep the order they were laid out in -- but
## it is an arbitrary one for a block that has just RESHAPED, where the men arriving in a
## file are in whatever order their array indices happen to run rather than the order they
## are standing in. Absent or wrong-sized, ranks fall back to the array-order count, which
## is what every caller did before an explicit order was available. Pure -- deterministic
## in (file_ids, files, spacing, rank_pitch, rank_ids).
static func file_major_block_slots(file_ids: PackedInt32Array, files: int, spacing: float,
		rank_pitch: float = -1.0,
		rank_ids: PackedInt32Array = PackedInt32Array()) -> PackedVector2Array:
	var n: int = file_ids.size()
	var out := PackedVector2Array()
	out.resize(n)
	if n <= 0 or files <= 0:
		return PackedVector2Array()
	var depth: float = rank_pitch if rank_pitch >= 0.0 else spacing
	var rx0: float = -(files - 1) * 0.5 * spacing
	var ranks: PackedInt32Array = rank_ids   # read only
	if rank_ids.size() != n:
		ranks = PackedInt32Array()
		ranks.resize(n)
		var rank_counts := PackedInt32Array()
		rank_counts.resize(files)
		for i in range(n):
			var file: int = clampi(file_ids[i], 0, files - 1)
			ranks[i] = rank_counts[file]
			rank_counts[file] += 1
	var rearmost: int = maxi(0, Array(ranks).max())
	var y0: float = -rearmost * 0.5 * depth
	for i in range(n):
		out[i] = Vector2(rx0 + clampi(file_ids[i], 0, files - 1) * spacing,
				y0 + maxi(0, ranks[i]) * depth)
	return out


# --- Deliberate-reshape slot pairing -----------------------------------------
# block_slots hands soldier index i grid cell i, which is only a sensible answer while the
# grid keeps its shape. A reshape that CHANGES the file count -- a 15-file line squaring
# onto 11 files -- moves cell i a long way from wherever soldier i is standing, so the men
# walk past each other to reach cells they were never near: measured over a 120-man
# line-to-square reform, roughly a quarter of the block crossed its own centreline and the
# total travel ran about three times what the same reshape needs. The pairing below decides
# WHICH man takes WHICH of those cells, once, from where the men actually stand. It changes
# only the labelling of the grid, never the grid itself, so every footprint, extent and
# perimeter calculation downstream reads exactly as it did.


## The men's own indices in left-to-right lateral order: ascending local x, ties broken by
## depth and then by array index. `positions` must be in the block's own local frame (the
## frame `Unit.soldier_block_world_angle` rotates out of), so "left" means the block's own
## left, not the world's.
##
## Every deal below hands the men out in this one order, so "left to right" means exactly the
## same thing whether a reshape is choosing cells or file ids. The comparison is a strict
## total order with no RNG and no wall-clock, so two runs of the same replay order the men
## identically.
static func lateral_order(positions: PackedVector2Array) -> PackedInt32Array:
	var order: Array = range(positions.size())
	order.sort_custom(func(a: int, b: int) -> bool:
		var pa: Vector2 = positions[a]
		var pb: Vector2 = positions[b]
		if pa.x != pb.x:
			return pa.x < pb.x
		if pa.y != pb.y:
			return pa.y < pb.y
		return a < b)
	return PackedInt32Array(order)


## The identity slot assignment for `n` soldiers -- soldier i takes cell i, exactly the
## layout `block_slots` lays out on its own. The right answer whenever there is nothing to
## pair against: a fresh spawn and a tier promotion both build the soldier bodies FROM these
## slots, so there is no prior position for anyone to stay near.
static func identity_assignment(n: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(maxi(0, n))
	for i in range(out.size()):
		out[i] = i
	return out


## Pair each soldier to one of `slots` by proximity: returns `perm`, where `perm[i]` is the
## slot index soldier `i` should occupy. `positions` and `slots` must be the same length and
## share the block's own local frame (the frame `Unit.soldier_block_world_angle` rotates out
## of); anything else falls back to `identity_assignment`, i.e. the historical index-order
## layout.
##
## The rule is "keep your file, then keep your depth order within it": sort the men by
## lateral position, hand each target FILE its own share of that order left to right, then
## sort each file's share by depth and fill the file front to back. Preserving the lateral
## order is what makes a centreline crossing structurally impossible, save where two
## adjacent target files straddle the centre themselves -- the one case a narrowing block
## genuinely forces. Measured across line-to-square reforms from 24 to 200 soldiers this
## leaves 0-2 crossings where the index-order layout leaves 7-92, at 1.04x to 1.23x the
## travel of a near-optimal (greedy plus 2-opt) assignment, for O(n log n) work instead of
## the assignment problem's own cost.
##
## Files are bucketed by slot index modulo `files`, not by the slots' x coordinate:
## `block_slots` offsets a partial rear rank by half a file when its count and the frontage
## have opposite parity, so equal-x bucketing would split one file in two and could hand a
## flank man a slot on the far side of the block.
##
## Pure and deterministic -- no RNG, no wall-clock, every comparison a strict total order
## broken by ascending index -- so two runs of the same replay pair identically.
static func pair_slots_by_lateral_file(positions: PackedVector2Array,
		slots: PackedVector2Array, files: int) -> PackedInt32Array:
	var n: int = positions.size()
	if n <= 0 or files <= 0 or slots.size() != n:
		return identity_assignment(slots.size())
	var order: PackedInt32Array = lateral_order(positions)
	var perm := PackedInt32Array()
	perm.resize(n)
	var taken: int = 0
	for f in range(files):
		# block_slots is rank-major, so file f owns cells f, f + files, f + 2*files, ...
		# already in front-to-back depth order -- nothing to sort on this side. A partial
		# rear rank simply stops early, giving the outer files one cell fewer.
		var column := PackedInt32Array()
		var s: int = f
		while s < n:
			column.push_back(s)
			s += files
		if column.is_empty():
			continue
		var group: Array = []
		for _k in range(column.size()):
			if taken >= n:
				break
			group.push_back(order[taken])
			taken += 1
		group.sort_custom(func(a: int, b: int) -> bool:
			var pa: Vector2 = positions[a]
			var pb: Vector2 = positions[b]
			if pa.y != pb.y:
				return pa.y < pb.y
			return a < b)
		for k in range(group.size()):
			perm[group[k]] = column[k]
	return perm


## Deal men onto a row-major grid from where they stand, with its short rear rank dealt on its
## own: the deepest men take the rear rank's cells in lateral order, and the rest are dealt onto
## the full ranks by _deal_full_ranks.
##
## The plain deal buckets a short rear rank's cells by index modulo `files`, so they join the
## LEFT-hand files' columns, while `block_slots` lays those cells out centred. A man dealt into
## a left file's column can then be sent to a rear cell well to the right of him, and the men
## of a short rear rank trade sides on their way back into one: measured on a 60-man block
## resized from 8 files to 7, both rear ranks hold four men at the same four lateral
## positions, yet two of them walked 36 wu across the block to trade places.
##
## The rear rank's men are the `k` deepest (largest slot-frame y), nearest the rear cells'
## centre on a tie, then lowest index. On a block standing formed, that is the rank already at
## the rear, so a reshape that keeps a short rear rank of the same length leaves each of its
## men on his own lateral position. The full ranks hold `files` cells each, so their own deal
## has no short rank to misplace. Pure and deterministic.
##
## Depth is compared in steps of `depth_quantum` (rounded), so men of one rank whose depths
## differ only by float residue tie and fall to the centre rule: measured on an about-faced
## block, its rank stood at 63.0 and 63.00001, and an exact comparison picked the two flank men
## of an 8-man rank for a 4-cell rear rank centred 36 wu away from them. Half a rank pitch puts
## every rank of a block_slots grid on a whole step. 0 compares exactly. `lateral_quantum` does
## the same for the full ranks' columns (see _deal_full_ranks).
static func pair_slots_rear_rank_first(positions: PackedVector2Array,
		slots: PackedVector2Array, files: int, depth_quantum: float = 0.0,
		lateral_quantum: float = 0.0) -> PackedInt32Array:
	var n: int = positions.size()
	if n <= 0 or files <= 0 or slots.size() != n:
		return identity_assignment(slots.size())
	var full: int = (n / files) * files
	var k: int = n - full
	if full == 0:
		return pair_slots_by_lateral_file(positions, slots, files)
	if k == 0:
		return _deal_full_ranks(positions, slots, files, depth_quantum, lateral_quantum)
	var rear_centre: float = 0.0
	for c in range(full, n):
		rear_centre += slots[c].x
	rear_centre /= float(k)
	var depth: PackedFloat32Array = _quantised_depths(positions, depth_quantum)
	var by_depth: Array = range(n)
	by_depth.sort_custom(func(a: int, b: int) -> bool:
		var pa: Vector2 = positions[a]
		var pb: Vector2 = positions[b]
		if depth[a] != depth[b]:
			return depth[a] > depth[b]
		var da: float = absf(pa.x - rear_centre)
		var db: float = absf(pb.x - rear_centre)
		if da != db:
			return da < db
		return a < b)
	var is_rear := {}
	var rear_pos := PackedVector2Array()
	var rear_ids := PackedInt32Array()
	for j in range(k):
		is_rear[by_depth[j]] = true
	var front_pos := PackedVector2Array()
	var front_ids := PackedInt32Array()
	for i in range(n):
		if is_rear.has(i):
			rear_pos.push_back(positions[i])
			rear_ids.push_back(i)
		else:
			front_pos.push_back(positions[i])
			front_ids.push_back(i)
	var perm := PackedInt32Array()
	perm.resize(n)
	var front_perm: PackedInt32Array = _deal_full_ranks(
			front_pos, slots.slice(0, full), files, depth_quantum, lateral_quantum)
	for j in range(front_ids.size()):
		perm[front_ids[j]] = front_perm[j]
	# block_slots lays a rank out left to right, so the rear cells are already in lateral order.
	var rear_order: PackedInt32Array = lateral_order(rear_pos)
	for j in range(k):
		perm[rear_ids[rear_order[j]]] = full + j
	return perm


## Each man's y in steps of `quantum` (rounded), or his raw y with no quantum.
static func _quantised_depths(positions: PackedVector2Array, quantum: float) -> PackedFloat32Array:
	var depth := PackedFloat32Array()
	depth.resize(positions.size())
	for i in range(positions.size()):
		depth[i] = roundf(positions[i].y / quantum) if quantum > 0.0 else positions[i].y
	return depth


## Deal `positions` onto `slots`, a block_slots grid of whole ranks of `files` cells, by
## lateral file: men are taken in lateral order, `slots.size() / files` to a file from the left,
## and each file is filled front to back by depth.
##
## The plain lateral deal (pair_slots_by_lateral_file) sorts by exact lateral position. One old
## column's men stand only a hair apart laterally (float residue), so that sort orders each
## column by the hair, not by depth, and where a new file's share ends partway down a column it
## takes an arbitrary handful of the column's men; sorting the share by depth then sends some of
## them ranks from where they stood. Measured on a 46-mount squadron widened from 7 files to 8,
## a front-rank mount was sent 180 wu (a rank and a half) rearward. Here the men are bucketed
## into old columns by lateral position (in `lateral_quantum` steps), and each column's men are
## ordered so that every leading run of them spreads evenly over the column's depth (its ranks
## in bit-reversed order). A share that ends partway down a column then takes men from its
## whole depth, and so does the next file.
##
## The bit-reversed order earns its place where a share is a large part of a column. Ordering
## each column plainly front to back, measured: a 60-man block doubled from 5 files to 10 sent a
## man 54 wu (three ranks) off his depth, against 18 wu (one rank) here; and on the demo's
## squadron closing ranks from 7 files to 3 under fire (demos/inputs/
## row-major-reshape-deal-1768.json) the body-to-slot RMS read 96.1 wu at the close and 42.4 wu
## 172 ticks later, against 84.2 and 24.4 here. On a one-file widening the two orders deal alike.
##
## Depth and lateral position are compared in steps of `depth_quantum` and `lateral_quantum`
## (rounded; half a pitch puts every rank and file of a block_slots grid on a whole step). With
## no lateral quantum only men at exactly the same lateral position share a column. Pure and
## deterministic.
static func _deal_full_ranks(positions: PackedVector2Array, slots: PackedVector2Array,
		files: int, depth_quantum: float, lateral_quantum: float = 0.0) -> PackedInt32Array:
	var n: int = positions.size()
	var depth: PackedFloat32Array = _quantised_depths(positions, depth_quantum)
	var column := PackedFloat32Array()
	column.resize(n)
	for i in range(n):
		column[i] = roundf(positions[i].x / lateral_quantum) if lateral_quantum > 0.0 \
				else positions[i].x
	# Rank each man within his column by depth, then give him that rank's bit-reversed spread key.
	var by_column: Array = range(n)
	by_column.sort_custom(func(a: int, b: int) -> bool:
		if column[a] != column[b]:
			return column[a] < column[b]
		if depth[a] != depth[b]:
			return depth[a] < depth[b]
		if positions[a].y != positions[b].y:
			return positions[a].y < positions[b].y
		return a < b)
	var spread := PackedInt32Array()
	spread.resize(n)
	var run_start: int = 0
	while run_start < n:
		var run_end: int = run_start
		while run_end < n and column[by_column[run_end]] == column[by_column[run_start]]:
			run_end += 1
		var bits: int = 0
		while (1 << bits) < run_end - run_start:
			bits += 1
		for r in range(run_end - run_start):
			spread[by_column[run_start + r]] = _bit_reversed(r, bits)
		run_start = run_end
	var order: Array = range(n)
	order.sort_custom(func(a: int, b: int) -> bool:
		if column[a] != column[b]:
			return column[a] < column[b]
		if spread[a] != spread[b]:
			return spread[a] < spread[b]
		return a < b)
	var ranks: int = n / files
	var perm := PackedInt32Array()
	perm.resize(n)
	for f in range(files):
		var share: Array = order.slice(f * ranks, (f + 1) * ranks)
		share.sort_custom(func(a: int, b: int) -> bool:
			if depth[a] != depth[b]:
				return depth[a] < depth[b]
			if positions[a].y != positions[b].y:
				return positions[a].y < positions[b].y
			return a < b)
		for r in range(share.size()):
			perm[share[r]] = r * files + f
	return perm


## `value`'s low `bits` bits in reverse order: 0, 4, 2, 6, 1, 5, 3, 7 for 0..7 over 3 bits, so
## every leading run of 0..2^bits-1 sorted by it is spread evenly over the range.
static func _bit_reversed(value: int, bits: int) -> int:
	var out: int = 0
	for b in range(bits):
		if value & (1 << b):
			out |= 1 << (bits - 1 - b)
	return out


## The cell pairing that cancels a hold-ground reform's DEPTH REFLECTION on a row-major
## grid: entry `c` is the cell whose post-reflection world position equals cell `c`'s
## pre-reflection one, so a soldier holding `c` and reassigned to `out[c]` stands on the
## ground he already held instead of walking the block's depth to reach it.
##
## This is the row-major counterpart of `reversed_ranks_within_files`, which cancels the
## same reflection for the file-major layout by reversing each file's own rank order. Row
## major has no per-soldier depth array to reverse, so the pairing is computed instead --
## and it needs no proximity search and no live-body read at all, because `block_slots`'
## geometry is exact integer arithmetic over the grid. That keeps it deterministic and
## replay-safe, and it works before the bodies seed.
##
## The derivation, from `block_slots` above. Cell `c` sits at rank `r = c / files`, file
## `f = c % files`, in a rank holding `rc = min(files, n - r*files)` men laid out from
## `rx0 = -(rc-1)/2 * spacing` -- so its lateral position is `(f - (rc-1)/2) * spacing`.
## The reflection maps it to rank `r2 = ranks-1-r`, holding `rc2` men, and leaves lateral
## position alone. Equating the two lateral positions gives `g = f + (rc2 - rc)/2`, i.e.
## `g = f - d/2` for `d = rc - rc2`. That lands on a real cell only when `d` is even and
## `g` falls inside `[0, rc2)`; otherwise the man's own lateral position simply does not
## exist in the rank opposite him.
##
## An unmatched soldier keeps his own cell, which under the reflection means he holds his
## file and swaps ends. That is not a leftover case to apologise for -- it is exactly
## right, because the unmatched-soldier set and the unclaimed-cell set are the SAME set:
## the pairing is symmetric under the involution `r <-> ranks-1-r`, so nothing else ever
## claims the cell he keeps, and the result is a permutation for every (n, files).
##
## Worked example, the 60/8 grid the tests use: 7 full ranks of 8 plus a 4-man partial.
## Ranks 1..6 pair straight across (d = 0). The front rank's middle four pair into the
## partial rear rank, and the partial rank's four pair back -- 56 of 60 men hold their
## ground. Only the front rank's four OUTER men move, because their lateral positions
## fall in the gap beside the centred 4-man rank and exist nowhere in it.
static func depth_reflection_pairing(n: int, files: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	if n <= 0 or files <= 0:
		return out
	var ranks: int = ranks_for(n, files)
	out.resize(n)
	for c in range(n):
		# Default: keep the cell. Under the reflection that is the swap-ends case, and it
		# is what every unmatched soldier correctly gets (see the involution note above).
		out[c] = c
		var r: int = c / files
		var f: int = c % files
		var rc: int = mini(files, n - r * files)
		var r2: int = ranks - 1 - r
		var rc2: int = mini(files, n - r2 * files)
		var d: int = rc - rc2
		# An odd difference means the two ranks are centred half a spacing apart, so no
		# man in one stands on a lateral position the other offers.
		if d % 2 != 0:
			continue
		# GDScript truncates toward zero, so a negative even `d` halves exactly here too.
		var g: int = f - d / 2
		if g < 0 or g >= rc2:
			continue
		out[c] = r2 * files + g
	return out


## The cell pairing that reflects a `block_slots(n, files, ...)` grid laterally: cell `c`
## pairs with the cell standing at the same depth on the other side of the centreline, so
## `slots[out[c]].x == -slots[c].x` and the depths agree. Every rank of block_slots is
## centred on its own run of columns, a short rear rank included, so each rank is exactly
## symmetric and every cell has a partner in its own rank (a rank's middle cell, when it
## has one, pairs with itself). The pairing is an involution and a permutation for every
## (n, files). Empty for a non-positive count or file count, like depth_reflection_pairing.
static func lateral_reflection_pairing(n: int, files: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	if n <= 0 or files <= 0:
		return out
	out.resize(n)
	for c in range(n):
		var r: int = c / files
		var rank_count: int = mini(files, n - r * files)
		out[c] = r * files + (rank_count - 1 - c % files)
	return out


## `slots` relabelled by `perm` (perm[i] = the cell soldier i occupies), so the returned
## array is index-aligned with the live soldier arrays like every other slot array in the
## sim. A `perm` of the wrong size returns `slots` untouched -- the historical index-order
## layout -- and an out-of-range entry clamps, the same defensive degrade
## `file_major_block_slots` already applies to a stale file id.
static func permute_slots(slots: PackedVector2Array, perm: PackedInt32Array) -> PackedVector2Array:
	var n: int = slots.size()
	if n <= 0 or perm.size() != n:
		return slots
	var out := PackedVector2Array()
	out.resize(n)
	for i in range(n):
		out[i] = slots[clampi(perm[i], 0, n - 1)]
	return out


## Which men a hold-ground reform's depth reflection leaves to walk the block's depth, when it is
## composed onto `held` (held[i] = the cell soldier i holds on a `block_slots(held.size(), files)`
## grid): entry i is 1 when the reflection leaves soldier i on his own cell (depth_reflection_pairing
## maps that cell to itself) outside the block's middle rank, so he keeps his file and swaps ends.
## Every other man takes the cell that inherits the ground he stands on, and holds it. Read at the
## moment of composing, against the pairing the reflection is composed onto, and then carried with
## the men: a casualty, a close-up or an extension renumbers the cells under them, after which the
## reflection's fixed cells at the new size are no longer the men who are walking. Empty for an
## empty pairing or a non-positive file count.
static func depth_reflection_walkers(held: PackedInt32Array, files: int) -> PackedByteArray:
	var out := PackedByteArray()
	var n: int = held.size()
	var pairing: PackedInt32Array = depth_reflection_pairing(n, files)
	if pairing.size() != n:
		return out
	var ranks: int = ranks_for(n, files)
	out.resize(n)
	for i in range(n):
		var cell: int = clampi(held[i], 0, n - 1)
		var r: int = cell / files
		out[i] = 1 if pairing[cell] == cell and r != ranks - 1 - r else 0
	return out


## Applies outward lateral flank arcs to the men a depth-reflection reform sends walking the
## block's depth, so they do not walk through the stationary neighbours they cross.
##
## `walkers` names those men, index-aligned with `slots` (see depth_reflection_walkers): the set is
## recorded when the reflection is composed and carried through casualties, because neither a
## man's index nor his cell says whether he is walking once the pairing has been composed onto a
## non-identity base or closed up under a casualty. A `walkers` array of another length arcs
## nobody.
##
## A man swings out round his own flank, the side read from where the cell he now holds (perm[i])
## stands in its own rank, measured in files from that rank's centre: a short rank is centred on
## the block, so its file index alone would send the men right of its centre round the left
## flank. Every walker's lane is moved out from his place by the widest rank's half-width,
## (files - 1) / 2 pitches, plus `clearance` pitches. In a block whose ranks are centred on one
## line, shifted or not, that puts it (|lateral| + clearance) pitches outside the widest rank's
## outermost man on his flank, where lateral is his own files from his rank's centre, so he passes
## outside every rank he crosses (see TRAVERSE_ARC_CLEARANCE).
##
## Where he is sent next comes from where he stands (the sim's own reading). Ranks and files stand
## shoulder to shoulder, so a man inside the flank has no room to cut the corner: he walks level
## along his rank toward his lane. Once his centre is `contact` or more outside the outermost
## file's, he heads for the foot of his lane, the point in it level with his place, without
## stopping where he turns. `contact` is a body's width, two radii: centre to centre, the two
## bodies just touch, with no gap. It is chosen over the reading SoldierPushBack takes of two men
## of one block touching (PushBackUnits.same_unit_touch, the body's width or the pitch if
## narrower), which in a close order would put the turn inside a body's width of the outermost
## man. The outermost file is read off `slots`, its slot line, not off the bodies standing in it.
## He also heads for the foot once he stands no more than ARRIVE_EPS short of his lane, the reading
## SoldierBodies stops a body at its mark by, or beyond it. So, with g how far his lane lies
## outside the outermost file, he walks level while he stands less than both `contact` and
## g - ARRIVE_EPS outside it, and turns at the first place that is not. Where g is at least
## `contact` + ARRIVE_EPS he turns at touching distance or beyond. Where g is less he can turn
## inside touching distance, by up to (`contact` - g) + ARRIVE_EPS: at most ARRIVE_EPS for a lane
## at least `contact` out, more for a lane inside touching distance. From where he turns, short of
## his lane, he only edges
## outward as he heads for the foot; a man who stands beyond his lane, pushed out by others, is
## drawn back to it, never inside it. Once within half a pitch of his own rank
## (WalkersGoIn.is_round) he walks in along it to his place, short of the foot.
##
## The clearance sets the lane he heads down toward. A clearance under `contact` per pitch puts a
## centre man's lane within touching of the outermost file's men; the tunable allows it. The
## close-order cost: where his lane lies `contact` + ARRIVE_EPS or more outside the outermost
## file, as every lane does at the default clearance in testudo and shield wall as in any order,
## a walker turns at touching distance from the outermost man's slot or beyond, centre to centre
## with no gap between the two bodies at the least, and edges outward from there. Unit passes
## `contact` as twice its soldier_body_radius; the default is two foot soldiers' radii. `slots`
## are laid out before the block's left-right mirror is put on them; pass `mirrored` while one is
## armed, so his side is read in the same frame.
static func apply_traverse_flank_arcs(slots: PackedVector2Array, world_positions: PackedVector2Array,
		unit_pos: Vector2, unit_ang: float, perm: PackedInt32Array, files: int, spacing: float,
		walkers: PackedByteArray, clearance: float = TRAVERSE_ARC_CLEARANCE,
		mirrored: bool = false, contact: float = 2.0 * Unit.MARK_RADIUS) -> PackedVector2Array:
	var n: int = slots.size()
	if n <= 0 or files <= 0 or perm.size() != n or world_positions.size() != n \
			or walkers.size() != n:
		return slots
	if ranks_for(n, files) <= 1:
		return slots
	var out: PackedVector2Array = slots.duplicate()
	# How far out the outermost file's slots stand on each flank, read off the grid itself, so a
	# block that holds one flank fixed (frontage_anchor_offset) is measured where it stands.
	var outer_left: float = -INF
	var outer_right: float = -INF
	for s in slots:
		outer_left = maxf(outer_left, -s.x)
		outer_right = maxf(outer_right, s.x)
	for i in range(n):
		if walkers[i] != 0:
			var cell: int = clampi(perm[i], 0, n - 1)
			var rank_count: int = mini(files, n - (cell / files) * files)
			# Files from the rank's centre: negative on the left flank. The centre man of an
			# odd rank (0) goes round the left, as he did when the side was read by file index.
			var lateral: float = float(cell % files) - float(rank_count - 1) * 0.5
			var side: float = -1.0 if lateral <= 0.0 else 1.0
			var here: Vector2 = (world_positions[i] - unit_pos).rotated(-unit_ang)
			if mirrored:
				here.x = -here.x
			if WalkersGoIn.is_round(here, slots[i], spacing):
				continue   # level with his place: in along his rank
			var lane: float = slots[i].x + side * (float(files - 1) * 0.5 + clearance) * spacing
			# Distances out from the block's centre line on his own flank.
			var out_x: float = here.x * side
			var edge: float = outer_left if side < 0.0 else outer_right
			# Not yet clear of the outermost file by touching distance, and more than the reading
			# SoldierBodies walks a body on to its mark by (dist > ARRIVE_EPS) short of his lane:
			# on along his rank toward his lane.
			if out_x < edge + contact and (lane - here.x) * side > SoldierBodies.ARRIVE_EPS:
				out[i] = Vector2(lane, here.y)
			else:
				out[i] = Vector2(lane, slots[i].y)   # to the foot of his lane
	return out


## `perm` with the entry for the soldier at `index` removed and every remaining cell id
## above the vacated one stepped down by one, so the result is still a permutation -- of
## 0..size-2 this time.
##
## That renumbering is exactly what the grid itself does when it loses a man:
## `block_slots(n - 1, ...)` is `block_slots(n, ...)` minus its last cell, with the partial
## rear rank re-closing onto the centre files. So each survivor holds the cell it already
## had, or steps one cell forward if it stood behind the vacancy -- the same close-up the
## index-order layout has always produced, only now applied in the paired order.
##
## That is the right trim for a pairing whose grid is not the one in hand (a dormant pairing,
## or one the next query deals again anyway). On a row-major block_slots grid itself, the
## square's included, it sends each rank's first man to the far end of the rank ahead, so a
## held pairing closes up instead (close_up_slot_assignment). Out-of-range `index` returns
## `perm` unchanged.
static func drop_slot_assignment(perm: PackedInt32Array, index: int) -> PackedInt32Array:
	if index < 0 or index >= perm.size():
		return perm
	var vacated: int = perm[index]
	var out := PackedInt32Array(perm)
	out.remove_at(index)
	for i in range(out.size()):
		if out[i] > vacated:
			out[i] -= 1
	return out


## `perm`, a pairing onto a row-major `block_slots(n, files, ...)` grid, with the man at
## `index` removed and the block closed up over his cell the way drilled men close up: the
## result pairs the survivors onto `block_slots(n - 1, files, ...)`.
##
## drop_slot_assignment's renumbering is wrong for this grid. Cell c sits in column c % files,
## so stepping every cell behind the vacancy down by one moves each of those men one column
## sideways, and a rank's first man to the far end of the rank ahead: across the whole block,
## through its centreline. Instead:
## - A man lost from the short rear rank leaves its survivors in their lateral order, and the
##   rank re-centres around them, half a file pitch each.
## - A man lost from a full rank is replaced by the men behind him in his own file, each
##   stepping up one rank. That moves the gap to the back of his file, in the last full rank.
##   With no short rear rank behind it, that last rank becomes the short rear rank, its men
##   keeping their lateral order. With one, the rear-rank man nearest the gap steps up into
##   the last full rank. When the gap lies beyond the rear rank's flank, the last full rank's
##   men between the gap and that rear-rank man each side-step one file toward the gap first,
##   so the man who steps up moves at most half a pitch sideways. The rear rank then
##   re-centres around the men it has left.
## So a man moves at most one rank forward, one file sideways (outward, toward the gap), or
## half a file sideways while stepping one rank forward, plus the half-rank re-centring the
## whole grid makes when it loses its last rear-rank man. Every sideways move either keeps a
## man's side or starts or ends on the centreline itself, so no man ends on the other side of
## it from where he started. Several losses at once compound, so they go through
## close_up_slot_assignment_over instead. An out-of-range `index` returns `perm` unchanged, and a
## `perm` entry outside the grid falls back to drop_slot_assignment. Pure and deterministic:
## integer arithmetic over the grid, with no body read.
static func close_up_slot_assignment(perm: PackedInt32Array, index: int,
		files: int) -> PackedInt32Array:
	var n: int = perm.size()
	if index < 0 or index >= n:
		return perm
	var vacated: int = perm[index]
	if files <= 0 or vacated < 0 or vacated >= n:
		return drop_slot_assignment(perm, index)
	var full: int = n / files
	var rear: int = full * files
	# moved[c] is the cell, in the n - 1 grid, of the man who held cell c.
	var moved := PackedInt32Array()
	moved.resize(n)
	for c in range(n):
		moved[c] = c
	if vacated >= rear:
		for c in range(vacated + 1, n):
			moved[c] = c - 1
	else:
		_close_file_up(moved, vacated, files, full, n - rear)
	var out := PackedInt32Array()
	out.resize(n - 1)
	var j: int = 0
	for i in range(n):
		if i == index:
			continue
		out[j] = moved[clampi(perm[i], 0, n - 1)]
		j += 1
	return out


## close_up_slot_assignment's full-rank case: fill `moved` for a gap at full-rank cell
## `vacated`, on a grid of `full` full ranks of `files` and a short rear rank of `k` (0 for
## none). Lateral positions are compared doubled, in file pitches, so every comparison is an
## integer one: file f sits at 2f - (files - 1) and rear-rank man s at 2s - (k - 1).
static func _close_file_up(moved: PackedInt32Array, vacated: int, files: int, full: int,
		k: int) -> void:
	var gap_file: int = vacated % files
	for r in range(vacated / files + 1, full):
		moved[r * files + gap_file] = (r - 1) * files + gap_file
	var last: int = (full - 1) * files
	if k == 0:
		for f in range(files):
			if f != gap_file:
				moved[last + f] = last + (f if f < gap_file else f - 1)
		return
	# The rear-rank man nearest the gap steps up; between two equally near, the one nearer the
	# centre, then the lower index.
	var gap_x: int = 2 * gap_file - (files - 1)
	var step_up: int = 0
	for s in range(1, k):
		var d_new: int = absi(2 * s - (k - 1) - gap_x)
		var d_old: int = absi(2 * step_up - (k - 1) - gap_x)
		if d_new < d_old or (d_new == d_old
				and absi(2 * s - (k - 1)) < absi(2 * step_up - (k - 1))):
			step_up = s
	var step_x: int = 2 * step_up - (k - 1)
	var target_file: int = gap_file
	if absi(step_x - gap_x) > 1:
		# The file nearest him, on the gap's side when he stands between two.
		var twice: int = step_x + files - 1
		target_file = twice / 2
		if twice % 2 != 0 and gap_file > target_file:
			target_file += 1
	var dir: int = 1 if target_file > gap_file else -1
	var f2: int = gap_file
	while f2 != target_file:
		moved[last + f2 + dir] = last + f2
		f2 += dir
	var rear: int = full * files
	moved[rear + step_up] = last + target_file
	for s in range(k):
		if s != step_up:
			moved[rear + s] = rear + (s if s < step_up else s - 1)


## close_up_slot_assignment over every man in `dead` (indices into `perm`) lost at once.
##
## The losses are closed up one at a time, highest index first, as reap removes them. Two things
## compound over several at once, and each is corrected afterwards:
## - Many losses in one file (a flank file shot away from the side) send the man who steps into
##   the back of that file up it again on every later loss, ranks along the flank. The same
##   survivors dealt by lateral file from the cells they held (pair_slots_rear_rank_first, the
##   deal a file-count change uses) shift whole ranks one file over instead. The deal is kept
##   when it leaves the longest walk shorter by more than `deal_margin` file pitches. That
##   margin is tuned, not derived: a deal re-labels whole ranks, so on a near tie the close-up,
##   which moves fewer men, is the better drill. The default of a quarter pitch keeps the
##   close-up on a 40-mount squadron's three-mount volley, where the deal led by 6.5 wu of a
##   40 wu pitch. Measured on a 40-mount squadron shot from the flank, three of the six volleys that
##   took more than one mount took the deal: the longest walk read 247, 206 and 361 wu closed up,
##   against 127, 72 and 127 wu dealt.
## - Each loss re-centres the short rear rank by half a file pitch, so a rear-rank man beside the
##   centre can drift across it when the losses fall lopsidedly, and two can trade sides: on a
##   40-mount squadron on 7 files losing three mounts a volley, the eighth volley swapped two
##   mounts 20 wu either side of the centre. So a man who ended across the centreline trades
##   cells with one who can take his without crossing: one who started on that far side or on the
##   centreline, and ended on the near side or on it. Of those, the trade picks the one whose
##   longer walk is shortest, and makes no trade that lengthens the longer of the two men's walks
##   (beyond 0.001 wu of float residue). Each trade takes one man back and puts none across; a
##   crossing with no such trade stays.
## Neither correction lengthens the longest walk, so it stays within the sum of the single
## close-ups' bounds.
##
## The cells are compared as block_slots lays them out at `spacing` and `rank_pitch`, and a cell
## within a quarter pitch of the centreline is on it (cells sit on whole half pitches). Pure and
## deterministic.
static func close_up_slot_assignment_over(perm: PackedInt32Array, dead: PackedInt32Array,
		files: int, spacing: float, rank_pitch: float,
		deal_margin: float = 0.25) -> PackedInt32Array:
	var n: int = perm.size()
	var order: Array = []
	for i in dead:
		if i >= 0 and i < n and not order.has(i):
			order.push_back(i)
	order.sort()
	order.reverse()
	var out: PackedInt32Array = perm
	for i in order:
		out = close_up_slot_assignment(out, i, files)
	if order.size() < 2 or files <= 0:
		return out
	var before: PackedVector2Array = block_slots(n, files, spacing, rank_pitch)
	var start := PackedVector2Array()
	for i in range(n):
		if not order.has(i):
			start.push_back(before[clampi(perm[i], 0, n - 1)])
	var grid: PackedVector2Array = block_slots(out.size(), files, spacing, rank_pitch)
	var dealt: PackedInt32Array = pair_slots_rear_rank_first(start, grid, files,
			rank_pitch * 0.5, spacing * 0.5)
	if _longest_walk(dealt, start, grid) < _longest_walk(out, start, grid) - spacing * deal_margin:
		out = dealt
	_keep_sides(out, start, grid, spacing * 0.25)
	return out


## The longest distance from `start[j]` to `grid[perm[j]]`.
static func _longest_walk(perm: PackedInt32Array, start: PackedVector2Array,
		grid: PackedVector2Array) -> float:
	var longest: float = 0.0
	for j in range(perm.size()):
		longest = maxf(longest, start[j].distance_to(grid[clampi(perm[j], 0, grid.size() - 1)]))
	return longest


## Trade cells in `out` (the cell in `grid` of each man, who started at `start`) until no man
## who ended across the centreline has a partner to trade with (see
## close_up_slot_assignment_over). Each trade cuts the crossings by at least one, so it ends.
static func _keep_sides(out: PackedInt32Array, start: PackedVector2Array,
		grid: PackedVector2Array, on_line: float) -> void:
	var traded: bool = true
	while traded:
		traded = false
		for a in range(out.size()):
			var sa: int = _lateral_side(start[a].x, on_line)
			var ea: int = _lateral_side(grid[out[a]].x, on_line)
			if sa * ea >= 0:
				continue
			var best: int = -1
			var best_walk: float = INF
			var walk_a: float = start[a].distance_to(grid[out[a]])
			for c in range(out.size()):
				var sc: int = _lateral_side(start[c].x, on_line)
				var ec: int = _lateral_side(grid[out[c]].x, on_line)
				if c == a or (sc != 0 and sc != ea) or (ec != 0 and ec != sa):
					continue
				var walk: float = maxf(start[a].distance_to(grid[out[c]]),
						start[c].distance_to(grid[out[a]]))
				# A trade that lengthens the longer of the two walks is not taken.
				if walk > maxf(walk_a, start[c].distance_to(grid[out[c]])) + 0.001:
					continue
				if walk < best_walk:
					best_walk = walk
					best = c
			if best >= 0:
				var cell: int = out[a]
				out[a] = out[best]
				out[best] = cell
				traded = true


## -1 left of the centreline, 0 within `on_line` of it, 1 right of it.
static func _lateral_side(x: float, on_line: float) -> int:
	if absf(x) <= on_line:
		return 0
	return -1 if x < 0.0 else 1


# --- Deliberate-reshape file dealing -----------------------------------------
# The pairing above relabels a grid whose cells are fixed. The FILE-MAJOR layout
# (file_major_block_slots) has no such fixed grid to relabel: a soldier's cell is derived
# from his own persistent file id (Unit._sim_soldier_file), so the same "walk past each
# other on a reshape" defect lives one level up, in how those file ids are handed out. The
# deal below hands them out by the same lateral order, from where the men actually stand,
# so a frontage change puts each man in the file nearest him instead of the file his array
# index happens to name.


## How many men each of `files` files holds when `count` soldiers fill that frontage: every
## file carries the same number of FULL ranks, and a partial rear rank's remainder goes to a
## CENTRED span of files -- the same `(files - remainder) / 2` centring `block_slots` applies
## to its own partial rear rank, so a full-strength block reads symmetric instead of leaving
## one flank permanently a rank deeper.
##
## This is the SHAPE of a file-major block, held separate from the question of which man
## stands where: both deals below fill exactly these capacities, so choosing a man's file by
## proximity rather than by array index cannot change the block's footprint by a single cell.
static func file_capacities(count: int, files: int) -> PackedInt32Array:
	var f: int = maxi(1, files)
	var out := PackedInt32Array()
	out.resize(f)
	if count <= 0:
		return out
	var full_ranks: int = count / f
	var remainder: int = count % f
	var extra_start: int = (f - remainder) / 2
	for file in range(f):
		var extra: bool = file >= extra_start and file < extra_start + remainder
		out[file] = full_ranks + (1 if extra else 0)
	return out


## File ids for the historical INDEX-ORDER fill of `capacities`: walk the block rank by rank
## and, within a rank, hand the next array entries to each file still occupied at that depth.
## Index-aligned with the live soldier array.
##
## This is the right answer whenever there is nothing to deal against -- a fresh spawn and a
## tier promotion both build the soldier bodies FROM these slots, so nobody has a prior
## position to stay near -- and it is what a lateral deal degrades to when its inputs do not
## line up.
static func file_ids_in_index_order(capacities: PackedInt32Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	var max_rank: int = 0
	for c in capacities:
		max_rank = maxi(max_rank, c)
	for rank in range(max_rank):
		for file in range(capacities.size()):
			if capacities[file] > rank:
				out.push_back(file)
	return out


## Deal each soldier a file id by lateral proximity: order the men left to right
## (`lateral_order`) and give file 0 the leftmost `capacities[0]` of them, file 1 the next
## `capacities[1]`, and so on. Returns file ids index-aligned with `positions`, which must be
## in the block's own local frame.
##
## Because the deal walks both the men and the files in the same left-to-right order, a man
## can only ever land in a file on his own side of the block: the lateral ORDER of the block
## survives the reshape intact, which is what stops the men walking past each other to reach
## a file they were never near. The capacities are untouched, so the resulting block has the
## identical shape the index-order fill would have produced -- only who stands in which file
## differs.
##
## Falls back to `file_ids_in_index_order` when the capacities do not account for exactly
## `positions.size()` men, the same defensive degrade `pair_slots_by_lateral_file` applies to
## a mismatched slot array. Pure and deterministic, so a replay deals identically.
static func deal_file_ids_by_lateral_order(positions: PackedVector2Array,
		capacities: PackedInt32Array) -> PackedInt32Array:
	var n: int = positions.size()
	var total: int = 0
	for c in capacities:
		total += c
	if n <= 0 or total != n:
		return file_ids_in_index_order(capacities)
	var order: PackedInt32Array = lateral_order(positions)
	var out := PackedInt32Array()
	out.resize(n)
	var taken: int = 0
	for file in range(capacities.size()):
		for _k in range(capacities[file]):
			out[order[taken]] = file
			taken += 1
	return out


## Each soldier's rank (depth) within his own file, taken from where the men actually stand:
## the men sharing a file are ordered front to back by local y and given ranks 0, 1, 2, ...
## in that order. Index-aligned with `positions` and `file_ids`.
##
## The lateral deal above settles WHICH file a man joins; this settles WHERE IN IT he stands.
## Without it a file's depth order is the array-index order of whoever the deal happened to
## send there, so two men a step apart routinely swap depths on a reshape -- cheap in
## distance, but they walk straight through each other to do it, which is exactly what the
## route metrics count. Ranks stay contiguous from 0 within every file, so the block's
## footprint is identical either way.
##
## Ties in depth break by array index, so the order is strict and a replay deals identically.
static func deal_ranks_by_depth(positions: PackedVector2Array,
		file_ids: PackedInt32Array) -> PackedInt32Array:
	var n: int = file_ids.size()
	var out := PackedInt32Array()
	if n <= 0 or positions.size() != n:
		return out   # EMPTY, not zeroed: a full-length array of zeros would read as explicit
	out.resize(n)    # ranks and stack a whole file on rank 0 instead of degrading cleanly
	var by_file: Dictionary = {}
	for i in range(n):
		var f: int = file_ids[i]
		if not by_file.has(f):
			by_file[f] = []
		(by_file[f] as Array).push_back(i)
	for f in by_file:
		var column: Array = by_file[f]
		column.sort_custom(func(a: int, b: int) -> bool:
			if positions[a].y != positions[b].y:
				return positions[a].y < positions[b].y
			return a < b)
		for r in range(column.size()):
			out[column[r]] = r
	return out


# --- The explicatio drills ---------------------------------------------------
# Doubling the front with the men the block already has (explicatio): the files double and the
# depth halves. Who moves into the new files, and whom each man follows there, is the drill; the
# sources, quoted, are in docs/historical-reshaping-maneuvers.md ("The explicatio drills").
#
# - HALF_FILE, the default. Each file's rear half marches up the interval beside it, led by the
#   half-file leader, the hemilochites (Asclepiodotus 2.2). Bingham's note on Aelian 29.3 (1616)
#   gives this drill: "these middle men with the hinder halfe file march vp to the front".
# - ALTERNATE_RANK. Every second man of each file, counting the file leader as the first, steps
#   into the interval beside the man ahead of him: every epistates, as Asclepiodotus 2.3 names
#   them, the front-rank and rear-rank men alternating down the file. Polyaenus,
#   Stratagems 2.10.4: Cleandridas ordered the epistatai to pass over into the place of a
#   parastates, a side-man (the sim's rendering of the Greek), and so made his line much longer;
#   Bingham's note on Aelian 29.3 reads it as inserting "the euen ranks man by man into the odde".
#
# Both double the number of men in front. By default (ExplicatioGround.LENGTHEN) the sim keeps
# the file pitch, so the length doubles too: the insertion with Asclepiodotus's opening out,
# doubling of place (10.18), done at once, as Polyaenus's line grew "much longer". Aelian's
# doubling in number keeps the length instead (29.3, as Asclepiodotus 10.17): SAME_GROUND.
#
# Which files stand is the sim's reading of Aelian 33, on opening a closed phalanx again: held on
# the right flank, "the rightwing-corner-file to stand ... and the rest proceeding on to the
# Target", the intervals opening on each file's left; held on the left, the mirror; and widened
# about the middle, "the right Diphalange turning to the Pike, and the left Diphalange to the
# Target", each wing opening outward (ExplicatioSide.OUTWARD, the default). So the intervals of
# the left wing open on the left of its files and those of the right wing on the right, and the
# files next to the middle stand: the two middle files of an even count, the middle file and the
# one on its left of an odd count. The leader of the standing file is the guide the front rank
# dresses on. Bingham's note on the chapter turns each wing inward (INWARD); Polyaenus and
# Xenophon do not say on which side the men step (SPEAR_SIDE, SHIELD_SIDE).
#
# Nobody walks to a slot. Each man follows a man he can see (explicatio_follow_plan,
# SoldierFollow): every man behind the head of his file keeps a rank's distance behind the man
# ahead of him; the man whose role is to lead a new file up an interval (SoldierRole) comes up
# beside the leader of the file it opened from as the interval opens; and each file leader who
# stays keeps his distance from the next file leader toward the file that stands, dressing his
# depth on the guide, who holds his ground.
enum ExplicatioDrill { NONE = 0, HALF_FILE = 1, ALTERNATE_RANK = 2 }
## Which side of each file its interval opens on, where the sources differ or are silent
## (docs/historical-reshaping-maneuvers.md, "The explicatio drills"):
## - OUTWARD, the default: each wing's intervals open away from the middle, the files next to the
##   middle standing. Aelian 33 (Bingham's 1616 text), reopening a phalanx closed to the middle:
##   "the right Diphalange turning to the Pike, and the left Diphalange to the Target".
## - INWARD: each wing's intervals open toward the middle. Bingham's own note on chapter 33: "The
##   files next the middle section stand fast, and the right wing turne faces to the Target, the
##   left to the Pike". The intervals of the two middle files then both open between them, so
##   only one of the two can stand fast. Which one is the sim's choice, not the note's: the
##   right-hand one stands, as the guide does outward (explicatio_stand_old_file), and the
##   left-hand one steps out two file pitches.
##   A widen held on one flank has no inward reading: for a phalanx closed to a wing the note's
##   words of command move "the rest" from the corner file "to the Target", as the text does, so
##   INWARD held on a flank is OUTWARD (explicatio_inward).
## - SPEAR_SIDE: every interval opens on the right of its file, the spear (Pike) side.
## - SHIELD_SIDE: every interval opens on the left of its file, the shield (Target) side.
##   Polyaenus, Stratagems 2.10.4, has the epistatai pass into the place of a side-man without
##   saying on which side, and Xenophon, Cyropaedia 2.3.21, has the rear parts come "into line"
##   without saying either; these two read each silence one way and the other. The file that
##   stands is the held flank's corner file, or the middle's, as for OUTWARD.
enum ExplicatioSide { OUTWARD = 0, INWARD = 1, SPEAR_SIDE = 2, SHIELD_SIDE = 3 }
## Whether the doubled front keeps its file pitch or its ground:
## - LENGTHEN, the default: the files keep their pitch, so the line grows twice as long.
##   Asclepiodotus 10.18 (the compact order opened into a loose one by length), Polyaenus 2.10.4
##   (Cleandridas's line grew "much longer") and Xenophon, Cyropaedia 2.3.21.
## - SAME_GROUND: the line keeps its length and grows twice as dense. Asclepiodotus 10.17: files
##   inserted between the original files, "maintaining all the while the length of the phalanx,
##   so that a compact order arises"; Aelian 29.3, "keeping the same ground". The file pitch
##   halves, so the block closes by one order of spacing, open order into compact and compact into
##   locked shields (Asclepiodotus 4.1: four cubits, two, and one, "on all sides"), on both axes.
##   Every original file keeps its place and each new file comes up in the gap beside the file it
##   opened from, so every interval opens on the same side: SPEAR_SIDE or SHIELD_SIDE, the sources
##   being silent on which. OUTWARD would leave the two middle files with no gap between them and
##   INWARD would leave two gaps there; asked for either about the middle, the sim takes the
##   spear side (explicatio_ground_side), its own choice. A widen held on a flank already opens
##   every interval on the side away from the held flank, OUTWARD or INWARD, so it keeps that
##   side and the held flank keeps its ground. The one new file beyond the last original file
##   lengthens the line by half an old pitch on the open flank (the right on the spear side, the
##   left on the shield side), also the sim's inference. Bingham's note on 29.3 says it "must be done in open order"; a block already
##   at locked shields has no closer order to take, and its widen is refused
##   (Unit.denser_formation_mode).
enum ExplicatioGround { LENGTHEN = 0, SAME_GROUND = 1 }
## Roles a man takes in an explicatio's new file: the man who leads a column up an interval.
## HEMILOCHITES leads a half-file (HALF_FILE); EPISTATES, the first epistates, the man behind the
## file leader, leads the column of every epistates of the file (ALTERNATE_RANK). NONE for everyone else. The follow plan
## reads it: only a man with a role leads a column (explicatio_follow_plan).
enum SoldierRole { NONE = 0, HEMILOCHITES = 1, EPISTATES = 2 }


## Where an explicatio's intervals open, for a widen of `old_files` files held on `held_flank`
## (-1 the left, +1 the right, 0 about the middle): the first old file whose interval opens on
## its right; old files below it open theirs on the left (Aelian 33, above). Held on the left
## every interval opens on the right (0), held on the right every one on the left (`old_files`),
## and about the middle each wing opens outward (old_files / 2: with an odd count the middle
## file's interval opens on its right, so the right wing gains one file more than the left).
## `side` (ExplicatioSide) reads the split for its own lanes: SPEAR_SIDE opens every interval on
## the right (0) and SHIELD_SIDE every one on the left (`old_files`), wherever the flank is held;
## OUTWARD and INWARD split as above, INWARD reversing each wing's side (explicatio_opens_right).
static func explicatio_lane_split(old_files: int, held_flank: int,
		side: int = ExplicatioSide.OUTWARD) -> int:
	if side == ExplicatioSide.SPEAR_SIDE:
		return 0
	if side == ExplicatioSide.SHIELD_SIDE:
		return old_files
	if held_flank < 0:
		return 0
	if held_flank > 0:
		return old_files
	return old_files / 2


## The side an explicatio of `side` on `ground` (ExplicatioGround) held on `held_flank` (-1 left,
## +1 right, 0 about the middle) opens its intervals on: `side`, except that on the same ground
## only a one-sided split puts each new file in the gap beside the file it opened from, so a widen
## about the middle reads OUTWARD and INWARD as SPEAR_SIDE, the sim's default. Held on a flank,
## OUTWARD and INWARD already open every interval away from it (explicatio_lane_split), and keep
## that side.
static func explicatio_ground_side(side: int, ground: int, held_flank: int = 0) -> int:
	if ground == ExplicatioGround.SAME_GROUND and held_flank == 0 \
			and (side == ExplicatioSide.OUTWARD or side == ExplicatioSide.INWARD):
		return ExplicatioSide.SPEAR_SIDE
	return side


## Whether an explicatio of `side` (ExplicatioSide) held on `held_flank` (-1 left, +1 right, 0
## about the middle) opens each wing's intervals toward the middle: INWARD about the middle only.
static func explicatio_inward(held_flank: int, side: int) -> bool:
	return side == ExplicatioSide.INWARD and held_flank == 0


## Whether old file `k`'s interval opens on its right, with the intervals split at `lane_split`
## (explicatio_lane_split): the files at and right of the split open theirs on the right and the
## rest on the left, or, `inward` (explicatio_inward), the other way about.
static func explicatio_opens_right(k: int, lane_split: int, inward: bool = false) -> bool:
	return (k >= lane_split) != inward


## The old file whose leader stands in an explicatio of `old_files` files held on `held_flank`
## (as explicatio_lane_split): the left corner file, the right corner file, or about the middle
## old file old_files / 2, the right-hand of the two middle files of an even count or the middle
## file of an odd one, which with the file on its left keeps its ground as the wings open outward
## (Aelian 33, above).
static func explicatio_stand_old_file(old_files: int, held_flank: int) -> int:
	if held_flank < 0:
		return 0
	if held_flank > 0:
		return old_files - 1
	return old_files / 2


## Whether new file `f` of an explicatio whose intervals split at `lane_split`
## (explicatio_lane_split) is a file that stays (the front of an old file) rather than an
## interval. Old file k becomes new files 2k and 2k + 1: the one that stays is 2k when k's
## interval opens on its right, 2k + 1 when it opens on its left (explicatio_opens_right, with
## `inward`).
static func explicatio_file_stays(f: int, lane_split: int, inward: bool = false) -> bool:
	return posmod(f, 2) == (0 if explicatio_opens_right(f / 2, lane_split, inward) else 1)


## The file whose leader becomes the guide when the leader of `stand_file` has fallen and nobody
## has closed up into his place: of the files that stay (explicatio_file_stays) and have a leader
## (`led`, a set of file ids keyed in a Dictionary), the one nearest `stand_file`, the lower of a
## tie. `stand_file` itself while it has a leader; -1 when no file that stays has one.
static func explicatio_guide_file(led: Dictionary, stand_file: int, lane_split: int,
		inward: bool = false) -> int:
	if led.has(stand_file):
		return stand_file
	var best: int = -1
	for f in led:
		if not explicatio_file_stays(f, lane_split, inward):
			continue
		var d: int = absi(f - stand_file)
		if best < 0 or d < absi(best - stand_file) or (d == absi(best - stand_file) and f < best):
			best = f
	return best


## The explicatio deal of a file-major block on `old_files` files into twice as many, by
## `drill` (ExplicatioDrill), with the intervals split at `lane_split`
## (explicatio_lane_split). `file_ids` and `ranks` are the block's held assignment,
## index-aligned; an empty or wrong-sized `ranks` means each man's rank is his order among the
## earlier entries of his file, as file_major_block_slots reads it. Old file k becomes new files
## 2k and 2k + 1, its interval the one on the side its lane opens (explicatio_file_stays).
##
## HALF_FILE: old file k of length L keeps its front half, h = ceil(L / 2) men at ranks 0 to
## h - 1, at the same ranks; the man at rank h + r takes rank r of the interval, so the
## hemilochites at rank h leads it. ALTERNATE_RANK: the man at rank 2m stays in the file's line
## at rank m, and the man at rank 2m + 1 takes rank m of the interval, beside the man who stood
## ahead of him, so the first epistates, at rank 1, leads it. Each file is split by its own length, so
## a file a casualty has shortened still splits.
##
## Returns {"files", "ranks", "roles"}: the new file ids and ranks and each man's SoldierRole.
## Empty arrays when the inputs do not line up (a file id outside 0..old_files - 1, no men, or
## no drill), for the caller to deal some other way. `inward` (explicatio_inward) turns each
## wing's intervals toward the middle (explicatio_opens_right).
static func explicatio_assignment(file_ids: PackedInt32Array, ranks: PackedInt32Array,
		old_files: int, lane_split: int = 0,
		drill: int = ExplicatioDrill.HALF_FILE, inward: bool = false) -> Dictionary:
	var empty := {"files": PackedInt32Array(), "ranks": PackedInt32Array(),
			"roles": PackedByteArray()}
	var n: int = file_ids.size()
	if n <= 0 or old_files <= 0 \
			or (drill != ExplicatioDrill.HALF_FILE and drill != ExplicatioDrill.ALTERNATE_RANK):
		return empty
	var explicit: bool = ranks.size() == n
	var lengths := PackedInt32Array()
	lengths.resize(old_files)
	var held := PackedInt32Array()
	held.resize(n)
	for i in range(n):
		var k: int = file_ids[i]
		if k < 0 or k >= old_files:
			return empty
		held[i] = ranks[i] if explicit else lengths[k]
		lengths[k] += 1
	var out_files := PackedInt32Array()
	var out_ranks := PackedInt32Array()
	var roles := PackedByteArray()
	out_files.resize(n)
	out_ranks.resize(n)
	roles.resize(n)
	for i in range(n):
		var k: int = file_ids[i]
		var r: int = held[i]
		var moves: bool
		var new_rank: int
		var role: int = SoldierRole.NONE
		if drill == ExplicatioDrill.HALF_FILE:
			var h: int = (lengths[k] + 1) / 2
			moves = r >= h
			new_rank = r - h if moves else r
			if r == h:
				role = SoldierRole.HEMILOCHITES
		else:
			moves = r % 2 == 1
			new_rank = r / 2
			if r == 1:
				role = SoldierRole.EPISTATES
		var lane: int = 1 if explicatio_opens_right(k, lane_split, inward) else 0
		out_files[i] = 2 * k + (lane if moves else 1 - lane)
		out_ranks[i] = new_rank
		roles[i] = role
	return {"files": out_files, "ranks": out_ranks, "roles": roles}


## Whom each man follows while an explicatio is under way, and where he stands relative to him
## (SoldierFollow): {"leaders": PackedInt32Array, "offsets": PackedVector2Array,
## "guides": PackedInt32Array}, index-aligned with `file_ids`, `ranks` and
## `roles` (the dealt assignment, explicit ranks, and each man's SoldierRole). The intervals
## split at `lane_split` (explicatio_lane_split, explicatio_file_stays). An offset is (to the
## follower's right, behind him), in world units. `guides` names the guide each file leader dresses his depth
## on (SoldierFollow): the leader of `stand_file`, so the front rank's line is his (STAND, his
## ground, for himself; a stand_file with no leader also reads STAND, so the caller re-picks the
## guide before it gets here, as Unit._take_up_explicatio_guide does); NOT_FOLLOWING for
## every man behind the head of his file.
##
## - The man with a role (SoldierRole) in an interval leads its column: he comes up beside the
##   leader of the file he opened from, the file that stays next to his, (file id difference)
##   file pitches to his right, level with him; with every man of that file fallen, he dresses on
##   the leader of the next file that stays along that file's chain, his own column's place beside
##   it, (file id difference) file pitches off, along the chain toward the guide. The caller
##   picks the guide again before it gets here when the guide's file has fallen
##   (Unit._take_up_explicatio_guide), so the file he opened from is never the one that stands
##   with no leader; for a caller that has not, he reads SoldierFollow.STAND, a defensive return
##   that ends the walk (STAND puts him on the standing point, the fallen guide's ground).
## - Every other man of an interval, and every man behind a file leader in a file that stays,
##   follows the man ahead of him in his file, a rank pitch behind. A man at the head of an
##   interval without the role has nobody to follow and nobody gave him the lead: he stays where
##   he is (SoldierFollow.HOLD).
## - The leader of a file that stays follows the leader of the next file that stays toward
##   `stand_file`, (file id difference) file pitches to his right, level with him.
## - The leader of `stand_file` holds his ground: SoldierFollow.STAND.
## A man whose man to follow has fallen follows the next one along the same chain, at the
## matching distance; one with nobody left to follow holds where he is (SoldierFollow.HOLD).
## A file id grows to the right (file_major_block_slots lays file 0 out on the left). Empty
## arrays when the ranks or roles do not line up with the files. `inward` (explicatio_inward)
## turns each wing's intervals toward the middle, as the deal did.
static func explicatio_follow_plan(file_ids: PackedInt32Array, ranks: PackedInt32Array,
		roles: PackedByteArray, lane_split: int, stand_file: int, file_pitch: float,
		rank_pitch: float, inward: bool = false) -> Dictionary:
	var n: int = file_ids.size()
	var leaders := PackedInt32Array()
	var offsets := PackedVector2Array()
	var guides := PackedInt32Array()
	if ranks.size() != n or roles.size() != n or n == 0:
		return {"leaders": leaders, "offsets": offsets, "guides": guides}
	leaders.resize(n)
	offsets.resize(n)
	guides.resize(n)
	guides.fill(SoldierFollow.NOT_FOLLOWING)
	var at: Dictionary = {}
	for i in range(n):
		at[Vector2i(file_ids[i], ranks[i])] = i
	var guide: int = int(at.get(Vector2i(stand_file, 0), SoldierFollow.STAND))
	for i in range(n):
		var f: int = file_ids[i]
		var r: int = ranks[i]
		leaders[i] = SoldierFollow.HOLD
		var stays: bool = explicatio_file_stays(f, lane_split, inward)
		var leads_column: bool = not stays and roles[i] != SoldierRole.NONE
		if r > 0 and not leads_column:
			# The nearest man ahead of him in his file; ranks close up after a casualty, so that
			# is the man directly ahead unless the arrays are mid-update.
			for back in range(1, r + 1):
				var j: int = int(at.get(Vector2i(f, r - back), -1))
				if j >= 0:
					leaders[i] = j
					offsets[i] = Vector2(0.0, back * rank_pitch)
					break
			continue
		if not stays and not leads_column:
			continue   # the head of an interval nobody gave the lead: he holds
		guides[i] = guide if guide != i else SoldierFollow.STAND
		if f == stand_file:
			leaders[i] = SoldierFollow.STAND
			continue
		# The leader of a column comes up beside the file he opened from, the file that stays next
		# to his interval; the leader of a file that stays dresses on the next file that stays
		# toward the file that stands, and on along that chain past a fallen link.
		var g: int
		var step: int
		if leads_column:
			g = f - 1 if explicatio_opens_right(f / 2, lane_split, inward) else f + 1
			var j: int = int(at.get(Vector2i(g, 0), -1))
			if j >= 0:
				leaders[i] = j
				offsets[i] = Vector2((f - g) * file_pitch, 0.0)
				continue
			# Every man of the file he opened from has fallen: he dresses on the next file that stays
			# along its chain toward the guide, his own column's place beside it, (file id
			# difference) pitches off. The caller picks the guide again first when the guide's file
			# has fallen (Unit._take_up_explicatio_guide), so that file is never the one that stands
			# here; STAND is a defensive return for a caller that has not, and ends the walk.
			if g == stand_file:
				leaders[i] = SoldierFollow.STAND
				continue
			step = 1 if stand_file > g else -1
			g += step
		else:
			step = 1 if stand_file > f else -1
			g = f + step
		for _hop in range(absi(stand_file - g) + 1):   # every file up to the one that stands
			if explicatio_file_stays(g, lane_split, inward):
				var j: int = int(at.get(Vector2i(g, 0), -1))
				if j >= 0:
					leaders[i] = j
					offsets[i] = Vector2((f - g) * file_pitch, 0.0)
					break
			if g == stand_file:
				break
			g += step
	return {"leaders": leaders, "offsets": offsets, "guides": guides}


## The man who takes a fallen man's place in his file: the one at the dead man's `rank` in
## file `file` once the file has closed up over him (UnitFormation.drop_rank_assignment), or
## -1 when nobody stands behind him. `file_ids` and `ranks` are the assignment after the dead
## man's entry was removed; an empty or wrong-sized `ranks` means each man's rank is his order
## among the earlier entries of his file, so the successor is the first man of that file at or
## after `removed_index`, where the man behind the dead one now stands.
static func successor_in_file(file_ids: PackedInt32Array, ranks: PackedInt32Array,
		file: int, rank: int, removed_index: int) -> int:
	var n: int = file_ids.size()
	if ranks.size() == n:
		for j in range(n):
			if file_ids[j] == file and ranks[j] == rank:
				return j
		return -1
	for j in range(maxi(0, removed_index), n):
		if file_ids[j] == file:
			return j
	return -1


## `ranks` with the entry for the soldier at `index` removed and every SAME-FILE survivor
## standing behind him stepped one rank forward, so each file's ranks stay contiguous from 0.
##
## That is precisely file-major casualty reflow: a file closes up over its own gap and no
## other file moves at all -- the same close-up the array-order count produces implicitly,
## made explicit now that the ranks are stored rather than derived. `file_ids` must still
## hold the dead man's entry (callers trim both arrays together, this one first).
## Out-of-range `index`, or a `file_ids` that does not line up, returns `ranks` unchanged.
static func drop_rank_assignment(ranks: PackedInt32Array, file_ids: PackedInt32Array,
		index: int) -> PackedInt32Array:
	if index < 0 or index >= ranks.size() or file_ids.size() != ranks.size():
		return ranks
	var file: int = file_ids[index]
	var vacated: int = ranks[index]
	var out := PackedInt32Array(ranks)
	out.remove_at(index)
	var i: int = 0
	for j in range(file_ids.size()):
		if j == index:
			continue
		if file_ids[j] == file and out[i] > vacated:
			out[i] -= 1
		i += 1
	return out


## Every file's rank order REVERSED: the man standing at his file's front takes its rear
## rank and vice versa, ranks still contiguous from 0 within each file. Index-aligned with
## `file_ids`, so it drops straight back into Unit._sim_soldier_rank.
##
## This is the file-major half of a countermarch reform (Unit.reform_ranks arming
## _formation_mirror_x). That reform re-squares the grid by reflecting it in DEPTH: a man
## keeps his own lateral position and his slot's depth negates, so the block's front and
## rear swap ends. Reversing his file's rank order cancels exactly that negation for every
## man in a FULL-DEPTH file -- he ends the reform standing where he already stood. Without
## it the reflection relabels the whole block and each man walks its entire depth to reach a
## slot another man is vacating in the same tick, the whole regiment crossing through itself
## for a shape change only its shortest files actually need.
##
## The men in a SHORT file (one the partial rear rank never reached) do move, forward by one
## rank pitch per missing rank -- that is the reform's actual point, since bringing a full
## rank to the front is precisely moving the partial rank from the front of the block to its
## rear. For 80 men on 12 files that is 24 men stepping one pitch, against all 80 crossing
## the block under the index-order relabel.
##
## `ranks` absent or wrong-sized falls back to the array-order depth every file-major layout
## derives when no explicit rank array is stored (a soldier's rank is how many EARLIER array
## entries share his file id), so the reversal is well defined either way. A rank at or past
## its own file's depth (a stale array) clamps to 0 rather than going negative. Pure and
## deterministic in (file_ids, ranks), so a replay reverses identically.
static func reversed_ranks_within_files(file_ids: PackedInt32Array,
		ranks: PackedInt32Array) -> PackedInt32Array:
	var n: int = file_ids.size()
	var out := PackedInt32Array()
	if n <= 0:
		return out
	var depth: Dictionary = {}
	for f in file_ids:
		depth[f] = int(depth.get(f, 0)) + 1
	var explicit: bool = ranks.size() == n
	var seen: Dictionary = {}
	out.resize(n)
	for i in range(n):
		var file: int = file_ids[i]
		var derived: int = int(seen.get(file, 0))
		seen[file] = derived + 1
		var rank: int = ranks[i] if explicit else derived
		out[i] = maxi(0, int(depth[file]) - 1 - rank)
	return out


# --- Square / orbis grid (real hollow/solid square footprint) ---------------
# The anti-cavalry square is a genuine square block, not the standard wide-line
# frontage: it uses its own file count (files ~= ranks, so the bbox aspect is ~1)
# and marks which slots sit on the outer ring, so the perimeter can face outward
# (Unit.soldier_world_facings) while the interior keeps the unit's heading.


## File count for a roughly-square grid of `n` soldiers: files ~= ranks ~= sqrt(n),
## unlike `_files` (which deliberately widens past sqrt for the line frontage). Pure.
static func square_files(n: int) -> int:
	return maxi(1, int(ceil(sqrt(float(n)))))


## Local-space slot offsets for `n` soldiers laid out as a square block (reuses
## block_slots' centred rank-major grid, just with a square file count instead of
## the wide-line frontage). Pure and deterministic like `slots()`.
static func square_slots(n: int, spacing: float) -> PackedVector2Array:
	return block_slots(n, square_files(n), spacing)


## True when slot index `i` (of `n` total soldiers laid out at `files` columns via
## block_slots) sits on the block's outer ring: the first or last rank, or the
## first/last column of its own (possibly partial) rank. Mirrors block_slots' exact
## rank/file indexing so it always agrees with what square_slots laid out. Pure.
static func square_is_perimeter(i: int, n: int, files: int) -> bool:
	if files <= 0 or i < 0 or i >= n:
		return false
	var ranks: int = ranks_for(n, files)
	var rank: int = i / files
	var rank_count: int = mini(files, n - rank * files)
	var file: int = i % files
	return rank == 0 or rank == ranks - 1 or file == 0 or file == rank_count - 1


## Live-position perimeter selection for a hollow-square/schiltron formation. Unlike
## `square_is_perimeter` (a function of SLOT INDEX in the original, uncompacted grid),
## this reads each soldier's ACTUAL current position: `SoldierMelee.reap()` removes dead
## soldiers by splicing the per-soldier arrays, which shifts every later index down and
## breaks the assumption `square_is_perimeter` relies on (that index `i`'s position still
## matches the grid cell `block_slots` laid it out on). Empirically, on a live battle with
## real casualties, the slot-index perimeter's mismatch rate against attackers' actual
## nearest-defender index jumps from 0% (freshly seeded, no casualties yet) to 60-80% once
## the array has compacted even a little -- see the `anti-cav-square.json` state-dump
## reproduction described in `.claude/memories/sparta.md`.
##
## Returns the `target_count` LIVING soldiers (by position-array index) currently farthest
## from the block's own live centroid -- the outermost survivors of whatever shape the
## block actually occupies right now, not whatever the original grid predicted. `target_count`
## is normally sized to match `square_is_perimeter`'s own ring size (see
## `Unit.engaged_soldier_indices`), so this changes WHICH soldiers are selected, not how many.
## Selection is O(n log target_count) (a bounded min-heap of the target_count farthest
## candidates seen so far, see `_worse`/`_heap_sift_up`/`_heap_sift_down`) rather than a full
## O(n log n) sort of every soldier, since only the top `target_count` are ever read. Pure and
## deterministic: ties broken by index (lower index wins), no RNG, no wall-clock.
static func live_perimeter_indices(positions: PackedVector2Array, target_count: int) -> PackedInt32Array:
	var pool := PackedInt32Array()
	for i in range(positions.size()):
		pool.push_back(i)
	return most_exposed_among(positions, pool, target_count)


## The `target_count` most exposed soldiers AMONG `candidates` -- exposure being distance
## from the BLOCK's own centroid, so the answer is "which of these men are furthest out",
## not "which are furthest from each other". The centroid is always taken over the whole
## `positions` array, never over the candidate subset: the subset is a filter on who may be
## picked, not a redefinition of where the block's middle is.
##
## `live_perimeter_indices` above is the whole-block case (every index a candidate). The
## restricted form exists so a caller that has already computed a MEANINGFUL candidate set --
## e.g. Unit._select_near_front_indices' square branch, which knows exactly which soldiers
## have an enemy in reach -- can narrow that set without discarding it. Ranking over the
## whole block instead would happily return corner soldiers with nothing near them while
## dropping men actually in contact, which is the opposite of what such a caller is asking.
##
## Candidate indices outside `positions` are skipped rather than treated as an error, so a
## stale candidate list from before a casualty compaction degrades to a smaller selection
## instead of an out-of-bounds read.
static func most_exposed_among(positions: PackedVector2Array, candidates: PackedInt32Array,
		target_count: int) -> PackedInt32Array:
	var n: int = positions.size()
	if n <= 0 or target_count <= 0 or candidates.is_empty():
		return PackedInt32Array()
	var centroid := Vector2.ZERO
	for p in positions:
		centroid += p
	centroid /= float(n)
	# Min-heap (by "goodness" -- farther is better, lower index breaks ties) of the
	# target_count best candidates seen so far; the root (index 0) is always the WORST of
	# the currently-kept set, so a new candidate only needs one comparison against it to
	# decide whether it displaces anything.
	var heap_i := PackedInt32Array()
	var heap_d := PackedFloat32Array()
	for i in candidates:
		if i < 0 or i >= n:
			continue
		var d: float = positions[i].distance_squared_to(centroid)
		if heap_i.size() < target_count:
			heap_i.push_back(i)
			heap_d.push_back(d)
			_heap_sift_up(heap_i, heap_d, heap_i.size() - 1)
		elif _worse(heap_d[0], heap_i[0], d, i):
			heap_i[0] = i
			heap_d[0] = d
			_heap_sift_down(heap_i, heap_d, 0)
	var out := PackedInt32Array(heap_i)
	out.sort()
	return out


## Live-position front-rank selection for a non-square (line/column) formation. Unlike a
## naive "first `target_count` indices" front-rank selection, this reads each soldier's
## ACTUAL current position: `SoldierMelee.reap()` removes dead soldiers by splicing the
## per-soldier arrays, which shifts every later index down and breaks the assumption that
## index `i` still sits at the grid cell `block_slots` originally laid it out on -- the same
## staleness `live_perimeter_indices` above fixes for the hollow-square/schiltron case,
## here for the ordinary line-formation case. `origin` and `forward` are a world-frame
## reference point and unit vector (the unit's own anchor and its facing-derived forward
## direction); `positions` shares `origin`'s frame (both parent-local, per
## `Unit._sim_soldier_pos`'s convention).
##
## Returns the `target_count` LIVING soldiers (by position-array index) currently projecting
## FARTHEST along `forward` from `origin` -- the soldiers physically closest to the enemy
## right now, not whichever indices happen to occupy the low end of the (possibly
## casualty-compacted) array. Same O(n log target_count) bounded-min-heap selection as
## `live_perimeter_indices` (reusing its `_worse`/`_heap_sift_up`/`_heap_sift_down` helpers,
## which only compare scores -- they don't care whether the score is a squared distance or a
## forward projection). Pure and deterministic: ties broken by index (lower index wins), no
## RNG, no wall-clock.
static func live_front_indices(positions: PackedVector2Array, target_count: int, origin: Vector2, forward: Vector2) -> PackedInt32Array:
	var n: int = positions.size()
	if n <= 0 or target_count <= 0:
		return PackedInt32Array()
	if target_count >= n:
		var all := PackedInt32Array()
		for i in range(n):
			all.push_back(i)
		return all
	var heap_i := PackedInt32Array()
	var heap_d := PackedFloat32Array()
	for i in range(n):
		var score: float = (positions[i] - origin).dot(forward)
		if heap_i.size() < target_count:
			heap_i.push_back(i)
			heap_d.push_back(score)
			_heap_sift_up(heap_i, heap_d, heap_i.size() - 1)
		elif _worse(heap_d[0], heap_i[0], score, i):
			heap_i[0] = i
			heap_d[0] = score
			_heap_sift_down(heap_i, heap_d, 0)
	var out := PackedInt32Array(heap_i)
	out.sort()
	return out


## True if (d_a, idx_a) is a WORSE candidate to keep than (d_b, idx_b): a farther point (larger
## squared distance) is more worth keeping; among ties, the LOWER soldier index is more worth
## keeping. Matches the strict-weak-order the equivalent full sort would use (sort by distance
## descending, ties broken by index ascending) -- `live_perimeter_indices`'s heap is built
## entirely from this one comparison, so keeping it correct keeps the whole selection correct.
static func _worse(d_a: float, idx_a: int, d_b: float, idx_b: int) -> bool:
	if d_a != d_b:
		return d_a < d_b
	return idx_a > idx_b


## Bubble the entry at `pos` up until its parent is no worse than it (min-heap invariant:
## the root is always the single worst entry). Private helper for `live_perimeter_indices`.
static func _heap_sift_up(heap_i: PackedInt32Array, heap_d: PackedFloat32Array, pos: int) -> void:
	while pos > 0:
		var parent: int = (pos - 1) / 2
		if _worse(heap_d[pos], heap_i[pos], heap_d[parent], heap_i[parent]):
			var ti: int = heap_i[pos]; heap_i[pos] = heap_i[parent]; heap_i[parent] = ti
			var td: float = heap_d[pos]; heap_d[pos] = heap_d[parent]; heap_d[parent] = td
			pos = parent
		else:
			break


## Push the entry at `pos` down until both children are no worse than it. Private helper for
## `live_perimeter_indices`, called after replacing the root with a better candidate.
static func _heap_sift_down(heap_i: PackedInt32Array, heap_d: PackedFloat32Array, pos: int) -> void:
	var n: int = heap_i.size()
	while true:
		var left: int = 2 * pos + 1
		var right: int = 2 * pos + 2
		var worst: int = pos
		if left < n and _worse(heap_d[left], heap_i[left], heap_d[worst], heap_i[worst]):
			worst = left
		if right < n and _worse(heap_d[right], heap_i[right], heap_d[worst], heap_i[worst]):
			worst = right
		if worst == pos:
			break
		var ti: int = heap_i[pos]; heap_i[pos] = heap_i[worst]; heap_i[worst] = ti
		var td: float = heap_d[pos]; heap_d[pos] = heap_d[worst]; heap_d[worst] = td
		pos = worst


## Ascending insertion sort of `indices` by a parallel `scores` array (scores[k] is the score
## for indices[k], NOT an array indexed by the index value itself). Shared core for
## `sort_indices_by_projection` and `sort_indices_by_rank_then_lateral` below -- both only differ in
## how the score is computed. Small-k (bounded by an engaged group's size, a handful of bodies),
## so a plain insertion sort beats a general-purpose comparator's overhead. Ties broken by
## ascending index, matching the tie convention `_worse` already uses in this file.
static func _sort_indices_by_score(indices: PackedInt32Array, scores: PackedFloat32Array) -> PackedInt32Array:
	var out := PackedInt32Array(indices)
	var s := PackedFloat32Array(scores)
	for i in range(1, out.size()):
		var idx: int = out[i]
		var score: float = s[i]
		var j: int = i - 1
		while j >= 0 and (s[j] > score or (s[j] == score and out[j] > idx)):
			out[j + 1] = out[j]
			s[j + 1] = s[j]
			j -= 1
		out[j + 1] = idx
		s[j + 1] = score
	return out


## Sort `indices` (each an index into `positions`) ascending by projection onto `axis` from
## `origin` -- the lateral position along a formation's file axis. `axis` is normally a
## unit's file axis (perpendicular to its forward -- the same axis
## `Unit._compute_engaged_soldier_indices`/`Unit._wheel_pivot_point` already use), and
## `block_slots` lays a single RANK out in ascending file order along that exact axis. Only
## meaningful within one rank/depth tier at a time -- see `sort_indices_by_rank_then_lateral`
## below for the multi-rank engaged/canonical pairing this feeds. Pure and deterministic.
static func sort_indices_by_projection(indices: PackedInt32Array, positions: PackedVector2Array, origin: Vector2, axis: Vector2) -> PackedInt32Array:
	var scores := PackedFloat32Array()
	for idx in indices:
		scores.push_back((positions[idx] - origin).dot(axis))
	return _sort_indices_by_score(indices, scores)


## Sort `indices` into rank-major order -- DEPTH tier first (most-forward first, along
## `forward`), then LATERAL position within each tier (along `lateral_axis`) -- chunked into
## groups of `files` (a short final chunk for a partial rank), matching exactly how
## `block_slots`/`canonical_target_slot_indices` lay the canonical grid out: rank 0's `files`
## slots in ascending file order, then rank 1's, and so on. Used to pair a live-engaged group
## with its canonical target slots by ACTUAL POSITION (see Unit.pairing_sort_indices /
## SoldierBodies.step's engaged/canonical pairing) instead of raw surviving array rank.
##
## A single LATERAL-only sort (`sort_indices_by_projection` alone) is not enough here: the
## engaged budget normally spans several ranks (Unit.engaged_ranks()), and every rank shares the
## exact same span of file positions, so sorting purely by lateral position interleaves ranks
## instead of keeping each one together -- a body in rank 0 could end up paired with a rank 1
## slot just because some other rank's soldier at the same file sorts between them. Bucketing
## by depth FIRST (approximating which rank tier a live body currently occupies, the same
## depth axis `engaged_soldier_indices`' own live-position selection uses) keeps that grouping
## intact, so only genuine LATERAL crossing within a tier gets corrected. Pure and
## deterministic: for a canonical (already on-grid) array this reproduces the identity order,
## since each rank's slots are already both depth-tied and lateral-ascending; for a live,
## casualty-reindexed array it recovers the same rank-major shape from actual positions.
static func sort_indices_by_rank_then_lateral(indices: PackedInt32Array, positions: PackedVector2Array,
		origin: Vector2, forward: Vector2, lateral_axis: Vector2, files: int) -> PackedInt32Array:
	if files <= 0:
		return sort_indices_by_projection(indices, positions, origin, lateral_axis)
	var depth_scores := PackedFloat32Array()
	for idx in indices:
		depth_scores.push_back(-(positions[idx] - origin).dot(forward))   # ascending = most-forward first
	var by_depth: PackedInt32Array = _sort_indices_by_score(indices, depth_scores)
	var out := PackedInt32Array()
	var i := 0
	while i < by_depth.size():
		var end: int = mini(i + files, by_depth.size())
		var chunk := PackedInt32Array()
		for j in range(i, end):
			chunk.push_back(by_depth[j])
		for idx in sort_indices_by_projection(chunk, positions, origin, lateral_axis):
			out.push_back(idx)
		i = end
	return out


## File count after a 90° in-place turn (quarter-turn, #371): frontage and depth swap,
## so the new file count is the old rank count. Transposing twice returns to the original
## frontage for a full grid (a partial last rank can shift it by one -- the caller reforms).
static func transposed_files(n: int, files: int) -> int:
	return maxi(1, ranks_for(n, files))


## Explicatio: widen the frontage -- double the files, halving the depth -- capped
## at `n` (a single rank). The rear half of each file steps out laterally to form new files.
static func widened_files(n: int, files: int) -> int:
	return mini(maxi(1, n), files * 2)


## Duplicatio: narrow the frontage -- halve the files, doubling the depth. Alternate
## files tuck in behind their neighbours. Floored at one file (a single column).
static func narrowed_files(files: int) -> int:
	return maxi(1, files / 2)


# --- Anchored (asymmetric) explicatio ----------------------------------------
# The centred explicatio above widens the line symmetrically about the unit's own
# centre (the block's centroid never moves laterally). An ANCHORED widen instead
# holds one flank's edge fixed and lets the whole block grow off the opposite
# flank -- the line's own position on the field shifts, which matters when a flank
# must stay pinned to terrain or a neighbouring unit. Anchor.CENTRE reproduces the
# plain symmetric widen (zero shift); LEFT/RIGHT hold that respective edge in place.

## Anchor flank for an asymmetric explicatio/duplicatio: which edge of the block
## (viewed from the front, facing the same way the unit is) stays fixed while the
## opposite flank grows or shrinks. CENTRE holds the block's own centre fixed --
## the plain, symmetric behaviour `widened_files`/`narrowed_files` already give.
enum Anchor { LEFT = -1, CENTRE = 0, RIGHT = 1 }


## Half-width (local +/-X extent) of a full-rank block at `files` columns, `spacing`
## px apart: `files` columns span `(files-1)` gaps, so the half-width is half that
## span. Pure; shared by block_slots (which centres on this) and the anchor-shift
## math below (which needs the SAME half-width block_slots actually laid out).
static func _half_width(files: int, spacing: float) -> float:
	return maxi(files - 1, 0) * 0.5 * spacing


## Lateral (local X) shift that keeps the ANCHOR flank's edge fixed when the file
## count changes from `old_files` to `new_files` at `spacing` px apart, for a SINGLE
## widen/narrow starting from a CENTRED block (offset 0). block_slots always centres
## the block on local X=0, so widening/narrowing moves BOTH edges outward/inward by
## half the width change; shifting the whole (already-centred) block by this offset
## cancels that motion on the anchored side only, so that edge stays put and the whole
## width change shows up on the opposite flank. Anchor.CENTRE is a no-op (0.0), matching
## the existing symmetric maneuver. Pure -- a function of (old_files, new_files,
## spacing, anchor).
##
## Callers applying this to a unit that may ALREADY carry a non-zero anchor offset
## (a prior anchored widen) must ADD this shift to that existing offset, not replace
## it -- this function only ever computes the delta for one step from centre, so
## reusing it as an absolute value across repeated anchored widens on the same unit
## would silently let the "held" flank drift. See Battle.enqueue_file_double.
static func anchor_shift(old_files: int, new_files: int, spacing: float, anchor: int) -> float:
	if anchor == Anchor.CENTRE:
		return 0.0
	var delta: float = _half_width(new_files, spacing) - _half_width(old_files, spacing)
	# RIGHT anchor: hold the +X edge fixed, so the centred block must slide -X
	# (toward -X) by the width gained on that side. LEFT anchor is the mirror.
	return -delta if anchor == Anchor.RIGHT else delta


## Anchored explicatio/duplicatio slot layout: the same centred grid `block_slots`
## lays out, translated in local X by `anchor_shift` so the requested flank's edge
## stays fixed as the file count changes from `old_files` to `new_files`. Anchor.CENTRE
## reproduces `block_slots(n, new_files, spacing)` exactly (zero shift). Pure and
## deterministic -- unit-testable and replay-safe like every other grid-op here.
static func anchored_block_slots(n: int, old_files: int, new_files: int, spacing: float,
		anchor: int, rank_pitch: float = -1.0) -> PackedVector2Array:
	var shift: float = anchor_shift(old_files, new_files, spacing, anchor)
	var out := block_slots(n, new_files, spacing, rank_pitch)
	if shift != 0.0:
		for i in range(out.size()):
			out[i] = out[i] + Vector2(shift, 0.0)
	return out
