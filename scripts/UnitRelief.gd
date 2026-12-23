class_name UnitRelief
## Line-relief swaps for a Unit, extracted from Unit.gd: a fresh regiment takes over an
## engaged friendly's fight while the tired one peels back to the rear. The swap's
## execution state lives on the reliever's RELIEF order (Order.friendly_target, a generic
## pass-through link any order type can arm): the pair is mutually exempt from separation
## while the link is live (Unit._separation_exempt checks it from either side), so they
## pass through each other during the swap, and the exemption clears once the reliever's
## men are all through the tired block's (PassThrough) -- or dies with the order on an
## interrupt, since the order owns it. While the link is live both blocks also widen slot spacing in the ranks the partner is actually
## passing through (Unit._apply_relief_corridor_to_slots) so the incoming front
## can march between without intra-unit overlap. Ranks the partner has not
## reached stay on the base grid, and only a block whose derived file clearance
## is already positive widens at all -- locked-shields / knee-to-knee intervals
## (clearance ~0) keep files packed, so blocked relief through a tight formation
## is intended. The tired unit
## gets a plain MOVE order for its retreat -- marched with its facing held, so it backs out
## of the line still fronting the enemy -- so both sides of the swap read straight off the
## queue. Static helpers on the unit -- deterministic (positions / state only, no RNG), so
## live play and replay swap identically. RELIEF is just one consumer of the generic
## friendly_target link and its Order.resolve_friendly_target helper (see Order.gd); this
## file only adds the RELIEF-specific swap behavior (targeting takeover + retreat order).


const WorldScaleRef = preload("res://scripts/WorldScale.gd")

## The least a relieved unit falls back.
const RETREAT_WU: float = 8.0 * WorldScaleRef.WU_PER_M


## Begin relieving an engaged friendly: `u` (fresh) takes over `tired`'s fight and
## advances, `tired` peels back to the rear. `order` is u's RELIEF order, already made
## current by the caller (Battle's apply site, so live play and replay share one path);
## the swap link is armed on it here. A self-relief is refused -- the link never arms, so
## the no-op order retires on the next bookkeeping pass.
static func begin(u: Unit, tired: Unit, order: Order) -> void:
	if tired == u:
		return   # a unit can't relieve itself
	order.friendly_target = tired
	# Take over the tired unit's fight so the front isn't left open. A unit can be
	# FIGHTING an auto-acquired foe with target_enemy still null (e.g. HOLD/BRACE standoff
	# fire with no committed target), so fall back to its nearest enemy rather than just
	# walking onto an empty slot. tired.target_enemy itself needs no re-gating here: when
	# non-null it was set one of three ways -- an explicit order, one of this file's own
	# now-gated fresh-pick commits (both perception-gated at the time), or Unit._think()'s
	# melee-contact branch (target_enemy = enemy, set when in contact outside HOLD/
	# MARCH_TO_CONTACT/BRACE), which is deliberately NOT a caller of _enemy_is_perceived:
	# contact-exempt rather than perception-gated, benign because melee contact means the
	# enemy's front rank is within weapon reach of this unit's, however far apart two deep
	# blocks' centres stand. Same already-committed exemption _think()'s own
	# chase branch relies on.
	var foe: Unit = tired.target_enemy
	if foe == null:
		# A FRESH acquisition, gated by Unit.fresh_pick_allowed -- the same helper
		# _start_promoted_attack uses for its own fresh candidate pick, so this file and
		# Unit.gd don't each carry their own copy of the melee-contact/perception test.
		# UnitTargeting.nearest_enemy is a bare, unfogged detection_range scan, so an
		# ungated assignment here would let the reliever inherit a hidden foe straight into
		# target_enemy below -- landing it in _think()'s exempt target_enemy != null chase
		# path with no perception check ever having run. See Unit._enemy_is_perceived's own
		# doc comment for the authoritative caller list this belongs to.
		# fresh_pick_allowed is passed to nearest_enemy as a RANKING predicate too (not just
		# checked afterward, below): without it, an enemy closer to `tired` that this gate
		# would reject (out of contact with the RELIEVER `u`, not perceived) wins the
		# nearest-of-any ranking around tired's own position and blocks a farther enemy the
		# reliever CAN engage from ever being considered -- the same fog-of-war shadowing gap
		# UnitTargeting.nearest_enemy_to's own `predicate` parameter closes (see its doc
		# comment). Bound to `u` (the reliever), not `tired` (the search center/team) --
		# fresh_pick_allowed is checked against whichever unit will actually inherit the
		# pick, matching the un-gated check this replaces. No separate post-selection
		# fresh_pick_allowed check remains: any non-null `candidate` already passed that
		# exact call as the predicate, on the same u/candidate pair, with nothing mutating
		# either in between -- a second call would just repeat it.
		var candidate: Unit = UnitTargeting.nearest_enemy(tired, Callable(u, "fresh_pick_allowed"))
		if candidate != null:
			foe = candidate
	u.target_enemy = foe
	if foe != null:
		u.has_move_target = false
	else:
		u.move_target = tired.position   # truly no foe: advance onto its slot
		u.has_move_target = true
	_fall_back(tired, u)


## `tired` breaks off and falls back, out of the way of `fresh`.
static func _fall_back(tired: Unit, fresh: Unit) -> void:
	# Tired unit disengages and falls back toward its own back edge -- a real MOVE order,
	# so the retreat is queue-visible like any other march, and it replaces (interrupts)
	# whatever the tired unit was doing, including a stale relief of its own.
	tired.target_enemy = null
	tired.guide_path = PackedVector2Array()   # the retreat is a new order: the old route is gone
	var retreat := Order.new_move(_rear_point(tired, fresh))
	tired.set_current_order(retreat)
	# Back out of the line facing the enemy rather than turning tail: a relieved regiment
	# withdraws as a fighting body, the same drill Unit.disengage uses for a step back. The
	# mechanism is the held facing itself -- a non-zero ordered_facing puts the retreat in
	# _move_to's "maneuvering" branch, which holds the heading instead of pivoting toward
	# travel and walks the whole leg. Without it the block pivots 180 deg toward its
	# destination, and the turn-before-march clamp (facing.dot(steer_dir) * 2) zeroes the
	# advance while it does, so the slot grid sweeps through a half-turn the bodies cannot
	# track -- the men scramble across the block and the formation reads as a blob for the
	# rest of the retreat. Arrival clears the hold (Unit._think's move bookkeeping, where
	# every other maneuver hold is dropped too), so it lives exactly as long as this leg.
	tired.ordered_facing = tired.facing
	# Destination after facing: the move_target write validates the retreat's footprint
	# in the facing the tired unit will hold there.
	tired.move_target = retreat.target_pos
	tired.has_move_target = true


## Pair the relievers of a distributed relief with tired units, returning a reliever uid ->
## tired Unit map. `tired` is the candidate pool already sorted by proximity to the clicked
## unit; its first min(relievers, pool) members are the ones relieved. Within that set the
## pairing follows LATERAL order along the line, not proximity order: both sides are sorted
## by their projection on the axis along the tired line (_line_axis; then by uid), and the
## n-th reliever from one flank takes the n-th tired unit from the same flank. So each
## reliever relieves the unit in front of it and no two pairings cross. Proximity order
## alone could not give that: two tired units flanking the clicked one stand at equal
## distance, so once the units have drifted their order there is decided by float noise in
## their positions, and a uid tie-break no longer fires because the two drifted distances
## are not exactly equal (it only does for untouched symmetric spawn positions). The
## lateral gap between neighbours is a whole unit's width, so float noise cannot reorder
## it. When relievers outnumber the pool, the mapping stays monotone along the line rather
## than wrapping: the extra relievers double up on their neighbouring tired units, so no
## pairing crosses another and no reliever is sent back across the line.
static func pair_by_lateral_order(relievers: Array, tired: Array) -> Dictionary:
	var pairing: Dictionary = {}
	var count: int = mini(relievers.size(), tired.size())
	if count == 0:
		return pairing
	var chosen: Array = tired.slice(0, count)
	var lateral: Vector2 = _line_axis(chosen, relievers)
	var by_lateral := func(a: Unit, b: Unit) -> bool:
		var la: float = a.position.dot(lateral)
		var lb: float = b.position.dot(lateral)
		return la < lb if la != lb else a.uid < b.uid
	var ordered_relievers: Array = relievers.duplicate()
	ordered_relievers.sort_custom(by_lateral)
	chosen.sort_custom(by_lateral)
	var n: int = ordered_relievers.size()
	for i in n:
		# Integer division: index rises with i and stays below count, so lateral order holds.
		pairing[ordered_relievers[i].uid] = chosen[i * count / n]
	return pairing


## The axis along the tired line: square to the relieved units' mean facing. It comes from the
## line itself, not from the offset between the two sets' centres, because the relieved set can
## sit off to one side of the relievers (fewer relievers than the pool, a click near the end of
## the line). That offset then tilts toward the depth axis, and a few tens of wu of depth drift
## between neighbouring tired units would reorder them. Only when the facings cancel out does it
## fall back to square across the offset between the centres, and to a fixed axis when that is
## zero too, so the pairing stays deterministic.
static func _line_axis(chosen: Array, relievers: Array) -> Vector2:
	var facing_sum := Vector2.ZERO
	for u in chosen:
		facing_sum += u.facing
	if facing_sum.length_squared() > 1e-6:
		return facing_sum.normalized().orthogonal()
	var depth: Vector2 = _mean_position(chosen) - _mean_position(relievers)
	if depth.length_squared() > 1e-6:
		return depth.normalized().orthogonal()
	return Vector2.RIGHT


static func _mean_position(units: Array) -> Vector2:
	var total := Vector2.ZERO
	for u in units:
		total += u.position
	return total / float(units.size())


## Whether `fresh` is on its way through `tired`'s ranks to relieve it.
static func relieves(fresh: Unit, tired: Unit) -> bool:
	var o: Order = fresh.current_order
	return o != null and o.type == Order.Type.RELIEF and o.friendly_target == tired


## A point toward `tired`'s own back edge -- where a relieved unit retreats to: at least
## `least_wu` off, and far enough that its front rank stands a rank's space behind the last man
## of `fresh` come up onto the ground it leaves, turned the way he marched there or squared to
## the line.
static func _rear_point(tired: Unit, fresh: Unit, least_wu: float = RETREAT_WU) -> Vector2:
	var back: Vector2 = Vector2.UP if tired.team == 0 else Vector2.DOWN
	var angle: float = tired.soldier_block_world_angle()
	var coming: float = fresh.position.angle_to_point(tired.position) + PI * 0.5
	var through: float = PassThrough.half_depth(tired, angle, back) + fresh.rank_pitch_wu() \
			+ maxf(PassThrough.half_depth(fresh, angle, back), PassThrough.half_depth(fresh, coming, back))
	return tired.position + back * maxf(least_wu, through)


## Resolve the pass-through link once the partner has left the line (gone, dead, or
## routing) or the reliever's men are through his. Runs on the reliever's tick only -- the
## tired side holds no state. Delegates the actual clearing (read off the men, PassThrough)
## to Order.resolve_friendly_target, the generic helper any order type carrying a
## friendly_target link can reuse; clearing it disarms the separation exemption for both
## sides and lets the RELIEF order retire
## (see Unit._update_current_order).
## An enemy who follows the relieved unit may bring it to a stand short of the rear. When the
## reliever's men come in among its own there, and it has no other order, it falls back again.
static func update(u: Unit) -> void:
	var order: Order = u.current_order
	if order == null or order.type != Order.Type.RELIEF:
		return
	Order.resolve_friendly_target(u)
	var tired: Unit = order.friendly_target
	if tired != null and tired.current_order == null and not PassThrough.clear(u, tired):
		_fall_back(tired, u)
