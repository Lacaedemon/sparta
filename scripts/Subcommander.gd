class_name Subcommander

## Phase 2 of the chain-of-command battle AI (docs/battle-ai-design.md): the
## subcommander. Keeps one unit group fighting as a group, per the design doc's
## "Subcommander (one per unit group)" section:
##   - line integrity -- under PLAN_ADVANCE_LINE, no unit races ahead into unsupported melee.
##   - defend hold -- under PLAN_DEFEND, unengaged units hold their ground in formation.
##   - mutual support -- an engaged unit's unengaged neighbor is sent to guard it.
##   - flank coverage -- an exposed group flank gets a repositioned unit sent to cover it.
##
## Stateless, like UnitLeader (phase 1): one entry point, decide_group(), a pure function
## of already-serialized sim state (group + every living unit + current plan), called once
## per AI tick from Battle._run_enemy_ai(). No RNG, no wall-clock, no node-iteration-order
## dependence beyond what the caller already controls -- same seed -> same perception -> same
## directives, so replay re-derives them exactly like every other AI decision.
##
## Group assignment (phase 2 scope, per the design doc's own "start static" open-question
## answer): one group per team's AI-controlled units. Multi-group splitting by doctrine is
## phase 3's territory (the general) -- not built here.
##
## OUTPUT, not actuation: decide_group() returns {uid: directive} -- plain data describing
## intent, never an order-command Dictionary and never a unit-state write. Only the unit
## leader (UnitLeader.decide, taking a directive as its new optional parameter) turns a
## directive into a real Order through Battle._apply_order_cmd, the single apply site every
## other command level in this game already goes through. A subcommander never touches a
## Unit field directly.
##
## Directive shapes (all plain Dictionaries; UnitLeader is the only reader):
##   {"type": DIRECTIVE_SUPPORT, "ward_uid": int}       -- guard this fighting ally.
##   {"type": DIRECTIVE_HOLD_LINE, "x": float, "y": float}    -- hold near this point on the line.
##   {"type": DIRECTIVE_COVER_FLANK, "x": float, "y": float, "flank_uid": int}
##                                                       -- stand here, next in line to this end unit.
## SkirmisherScreen adds two more of the same shape (see that class): DIRECTIVE_SCREEN,
## "contest the ground ahead of the line", and DIRECTIVE_WITHDRAW, "fall back through it".
##
## Priority when more than one behaviour could claim the same unit this tick: mutual
## support first, flank coverage second, the skirmisher screen (where the doctrine asks for
## one) third, line integrity / defend-hold last. Support and flank
## coverage are reactions to an immediate threat (an ally already fighting, an enemy already
## closing on an open flank); line integrity and defensive line holding are standing discipline
## with no urgency behind them. A unit already claimed by a higher-priority directive this tick
## is never reassigned by a lower one (see the `directives.has(uid)` guards throughout). This
## mirrors UnitLeader's own documented priority order (flank threat > square > relief > fallback):
## react to the sharpest need first.
##
## The screen sits at that third rank asymmetrically, and the two behaviours above it are
## handed the screen's own uids for DIFFERENT reasons -- so the asymmetry is not the same in
## both. A screening unit always loses its own screen directive to either of them. What each
## may still do with a screener differs:
##   - Mutual support never treats a screener as the WARD: its firefight out in front is the
##     fight the heavy line is supposed to leave it to, and a block breaking line to rescue
##     its own skirmishers would undo the maneuver. But a screener remains an ordinary
##     candidate for the RESCUING ally -- it is still the nearest available body when a heavy
##     block behind it is genuinely in trouble, and mutual support will draft it.
##   - Flank coverage is the mirror: a screener is never the COVERER sent out to extend the
##     line, since that pulls it off station. It may still be the exposed flank unit that
##     coverage reacts to -- a screening unit standing at the group's own lateral extreme
##     gets its flank covered by some other ally, rather than the coverage being skipped
##     because the screen claimed it first.

const WorldScaleRef = preload("res://scripts/WorldScale.gd")

const DIRECTIVE_SUPPORT := "support"
const DIRECTIVE_HOLD_LINE := "hold_line"
const DIRECTIVE_COVER_FLANK := "cover_flank"

## How far away an idle ally can be and still be sent to support a fighting neighbor --
## mirrors UnitLeader.RELIEF_CALL_RANGE's reasoning (a call for help only reaches a
## genuinely nearby ally, not the whole army).
const SUPPORT_CALL_RANGE := 220.0

## How far a unit may project ahead of the group's own median advance (along the group's
## advance axis, toward the enemy) before its subcommander holds it back near the line
## instead of letting it close alone. Comfortably larger than a routine few-step lead
## between neighbors, so only a genuine break from the group triggers a hold.
const LINE_AHEAD_THRESHOLD := 90.0

## How far beyond a flank unit a living enemy may sit and still count as bearing down on
## that open flank -- generous enough to react before the enemy actually closes, the same
## "react before contact, not after" spirit as UnitLeader.SQUARE_TRIGGER_RANGE, just at the
## group's larger scale.
const FLANK_ENEMY_RANGE := 260.0

## How close a directed point must already be considered "reached" by the callers that
## build move-style directives -- kept here (not on UnitLeader) since both hold-line and
## flank-coverage points are computed from this same tolerance's geometry.
const POINT_EPSILON := 12.0

## How far the spot next in line to an end unit may shift before a unit on its way there is sent to the
## new one (_beside).
const COVER_DRIFT := 3.0 * WorldScaleRef.WU_PER_M


## Decide this AI tick's directives for one team's group. `group` is the team's own living,
## non-routing units (Battle._team_units(team) -- the caller's group-assignment choice, see
## the class doc); `all_units` is the caller's perception source (Battle.
## _ai_perceptible_units -- omniscient with fog of war off, fogged when it is on), the
## same one UnitLeader.decide reads; `plan` is the current army plan
## (defaults to General.PLAN_ADVANCE_LINE). `screen` is the general's own doctrine-driven
## skirmisher-screen flag (General.decide_army's "skirmisher_screen" output), off by default
## so a doctrine that does not ask for a screen keeps the exact prior behaviour. Returns
## {uid: directive} covering only units that should receive a directive this tick -- a uid
## absent from the result gets none (UnitLeader falls back to its own ordinary
## chase-nearest-enemy behaviour).
static func decide_group(group: Array, all_units: Array, plan: String = General.PLAN_ADVANCE_LINE,
		screen: bool = false) -> Dictionary:
	var living: Array = _living(group)
	if living.size() < 2:
		return {}
	var directives: Dictionary = {}
	var axis: Vector2 = _advance_axis(living, all_units)
	# Computed before mutual support so the screen's own members are known to both of the
	# behaviours that outrank it, but merged in AFTER them, so an ally already in a real
	# fight and an enemy already rounding an open flank both still outrank a screening
	# unit's standing orders. What the screen is protected from is narrower, and differs per
	# behaviour (see the class doc): mutual support skips screeners when picking a WARD, and
	# flank coverage skips them when picking a COVERER. A heavy block breaking line to rescue
	# its skirmishers, or a skirmisher pulled off station to extend the line, would each undo
	# the whole maneuver -- whose point is that the light troops fight alone out in front and
	# then fall back through the line. Neither exclusion stops mutual support from drafting a
	# screener as the ally that rescues a genuinely fighting block.
	var screened: Dictionary = {}
	if screen:
		SkirmisherScreen.directives(living, all_units, axis, screened)
	_mutual_support_directives(living, directives, screened)
	_flank_coverage_directives(living, all_units, axis, directives, screened)
	for uid in screened:
		if not directives.has(uid):
			directives[uid] = screened[uid]
	if plan == General.PLAN_DEFEND:
		_defend_hold_directives(living, directives)
	elif axis != Vector2.ZERO:
		_line_integrity_directives(living, axis, directives)
	return directives


## `group`, filtered to units that can actually receive or answer a directive this tick
## (Battle._team_units already excludes dead/routing units, but Subcommander doesn't rely
## on that -- it's a defensive filter, matching UnitLeader's own defensive state checks).
static func _living(group: Array) -> Array:
	var out: Array = []
	for node in group:
		var u := node as Unit
		if u != null and u.state != Unit.State.DEAD and u.state != Unit.State.ROUTING:
			out.append(u)
	return out


static func _centroid(units: Array) -> Vector2:
	var sum := Vector2.ZERO
	for node in units:
		var u := node as Unit
		if u != null:
			sum += u.position
	return sum / max(units.size(), 1)


## The group's advance axis: a unit vector from the group's own centroid toward the living
## enemy team's centroid. Vector2.ZERO ("no axis") when there are no living enemies to
## advance on, or when the two centroids coincide (degenerate, avoids a zero-length
## normalize) -- callers treat a zero axis as "skip axis-dependent behaviour this tick".
static func _advance_axis(group: Array, all_units: Array) -> Vector2:
	if group.is_empty():
		return Vector2.ZERO
	var team: int = (group[0] as Unit).team
	var enemy_sum := Vector2.ZERO
	var enemy_count := 0
	for node in all_units:
		var e := node as Unit
		if e == null or e.team == team or e.state == Unit.State.DEAD \
				or e.state == Unit.State.ROUTING:
			continue
		enemy_sum += e.position
		enemy_count += 1
	if enemy_count == 0:
		return Vector2.ZERO
	var delta: Vector2 = (enemy_sum / enemy_count) - _centroid(group)
	if delta.length_squared() < 1.0:
		return Vector2.ZERO
	return delta.normalized()


## An engaged (FIGHTING) unit's nearest idle ally gets a SUPPORT directive naming it as the
## ward -- the subcommander's own version of the design doc's "mutual support" behaviour.
## Runs first (highest priority): an ally already in a fight is the sharpest need a group
## has this tick. `exclude_wards` is a uid set of units that must NOT be rescued this tick
## (SkirmisherScreen's own screening units, whose firefight out in front of the line is
## exactly the fight the line is supposed to leave them to). It gates the WARD only: an
## excluded unit is still offered as the rescuing ally, since a screener is a body the group
## can spare far more readily than the block it would be going to save.
static func _mutual_support_directives(group: Array, directives: Dictionary,
		exclude_wards: Dictionary = {}) -> void:
	for node in group:
		var u := node as Unit
		if u == null or u.state != Unit.State.FIGHTING or exclude_wards.has(u.uid):
			continue
		var ally: Unit = _nearest_available(u.position, u, group, directives, SUPPORT_CALL_RANGE)
		if ally != null:
			directives[ally.uid] = {"type": DIRECTIVE_SUPPORT, "ward_uid": u.uid}


## Whether `u` is free to receive a NEW directive this tick: alive, not already fighting or
## routing, not already guarding a ward or mid-relief-swap from a previous tick's order, not
## already chasing a live target of its own, and not already claimed by a directive earlier
## this same decide_group() call. Shared fitness check for both mutual-support and
## flank-coverage candidate search -- the same criteria a player would look for before
## pulling a unit out of the group to send it somewhere else.
static func _is_available(u: Unit, self_unit: Unit, directives: Dictionary) -> bool:
	if u == null or u == self_unit or directives.has(u.uid):
		return false
	if u.state == Unit.State.FIGHTING or u.state == Unit.State.ROUTING \
			or u.state == Unit.State.DEAD:
		return false
	if u.support_target != null:
		return false
	if u.current_order != null and (u.current_order.type == Order.Type.RELIEF \
			or u.current_order.type == Order.Type.SUPPORT \
			or u.current_order.type == Order.Type.REINFORCE):
		return false
	# A unit mid-chase against a live target is UnitLeader.decide's own concern to leave
	# alone (see UnitLeader.is_chasing_live_target) -- don't even offer it as a directive
	# candidate here, so a directive is never built (and then discarded) for it.
	if UnitLeader.is_chasing_live_target(u):
		return false
	return true


## Nearest unit in `group` (besides `self_unit`) that passes _is_available, within
## `max_range` of `target_pos`. Null when nothing qualifies. `exclude` is a uid set that is
## never offered however available it looks -- SkirmisherScreen's own screening units, which
## are out in front doing the job the screen exists for. Only flank coverage passes one;
## mutual support deliberately leaves it empty, so a screener can still answer a rescue call.
static func _nearest_available(target_pos: Vector2, self_unit: Unit, group: Array,
		directives: Dictionary, max_range: float, exclude: Dictionary = {}) -> Unit:
	var best: Unit = null
	# OPTIMIZATION: Use distance_squared_to instead of distance_to to avoid expensive sqrt
	var best_d_sq: float = max_range * max_range
	for node in group:
		var u := node as Unit
		# _is_available null-checks first, so the exclude lookup only ever sees a real unit.
		if not _is_available(u, self_unit, directives) or exclude.has(u.uid):
			continue
		var d_sq: float = target_pos.distance_squared_to(u.position)
		if d_sq < best_d_sq:
			best_d_sq = d_sq
			best = u
	return best


## A unit projected further along `axis` (toward the enemy) than the group's own median
## projection, by more than LINE_AHEAD_THRESHOLD, gets a HOLD_LINE directive back to the
## line's own depth at its current lateral position -- the "no unit races ahead unsupported"
## behaviour. Runs last (lowest priority): skips a unit already claimed by mutual support or
## flank coverage this tick, and skips a unit already in contact (its own UnitLeader flank
## reaction, or ordinary melee, already owns it).
static func _line_integrity_directives(group: Array, axis: Vector2, directives: Dictionary) -> void:
	var projections: Array[float] = []
	for node in group:
		var u := node as Unit
		if u != null:
			projections.append(u.position.dot(axis))
	projections.sort()
	var median: float = _median(projections)
	var perp := Vector2(-axis.y, axis.x)
	for node in group:
		var u := node as Unit
		if u == null or directives.has(u.uid) or u.state == Unit.State.FIGHTING:
			continue
		# Same exemption as _is_available: a unit already chasing a live target of its own
		# is left to close and fight, not held back to the line mid-pursuit.
		if UnitLeader.is_chasing_live_target(u):
			continue
		if u.current_order != null and (u.current_order.type == Order.Type.REINFORCE \
				or u.current_order.type == Order.Type.RELIEF):
			continue
		var proj: float = u.position.dot(axis)
		if proj - median <= LINE_AHEAD_THRESHOLD:
			continue
		# Reconstruct the hold point from the (axis, perp) orthonormal basis: bring the
		# unit back to the group's own median depth while holding its lateral position --
		# it rejoins the line instead of teleporting to some other unit's spot.
		var lateral: float = u.position.dot(perp)
		var hold_point: Vector2 = axis * median + perp * lateral
		directives[u.uid] = {"type": DIRECTIVE_HOLD_LINE, "x": hold_point.x, "y": hold_point.y}


static func _median(sorted_values: Array[float]) -> float:
	var n: int = sorted_values.size()
	if n == 0:
		return 0.0
	if n % 2 == 1:
		return sorted_values[n / 2]
	return (sorted_values[n / 2 - 1] + sorted_values[n / 2]) * 0.5


## The group's two flanks -- the units with the least and greatest lateral (perpendicular
## to `axis`) projection from the group's own centroid -- each get checked for an
## outflanking enemy and, if found, an available ally is sent to cover the gap. Runs second
## (after mutual support, before the skirmisher screen and line integrity): an open flank
## with an enemy already bearing down on it is more urgent than ordinary line discipline,
## but less urgent than an ally already mid-fight. `exclude` is a uid set that may not be
## drafted as the coverer -- the screen's own units, which the merge in decide_group has not
## written into `directives` yet precisely so a screening flank still gets covered.
## A unit still on its way to extend the line does not stand in it yet, so it is not taken for its end.
static func _flank_coverage_directives(group: Array, all_units: Array, axis: Vector2,
		directives: Dictionary, exclude: Dictionary = {}) -> void:
	if axis == Vector2.ZERO or group.size() < 2:
		return
	var perp := Vector2(-axis.y, axis.x)
	var team: int = (group[0] as Unit).team
	var left_flank: Unit = null
	var right_flank: Unit = null
	var left_lat: float = INF
	var right_lat: float = -INF
	for node in group:
		var u := node as Unit
		if u == null or _errand(u) != null:
			continue
		var lat: float = u.position.dot(perp)
		if lat < left_lat:
			left_lat = lat
			left_flank = u
		if lat > right_lat:
			right_lat = lat
			right_flank = u
	# An end that is itself threatened keeps its unit, and whoever is on its way to it.
	var left_open: bool = left_flank != null and _flank_is_outflanked(left_flank, -perp, all_units, team)
	var right_open: bool = right_flank != null and _flank_is_outflanked(right_flank, perp, all_units, team)
	_cover_one_flank(left_flank, -perp, group, all_units, team, directives, exclude,
			right_flank if right_open else null)
	_cover_one_flank(right_flank, perp, group, all_units, team, directives, exclude,
			left_flank if left_open else null)


## The order `u` is on its way under to stand next in line to an end unit (Order.cover_uid); null with none.
static func _errand(u: Unit) -> Order:
	var order: Order = u.current_order
	return order if order != null and order.cover_uid >= 0 and u.state != Unit.State.FIGHTING else null


## The uids of the units that may not be taken from where they are to cover `flank`: those of `exclude`,
## the line's `other_end` where that is threatened too, whoever is on its way to cover that one, and the
## units `flank` itself came to stand next in line to, and they in turn. Drawn from there, they would
## leave a gap in the line.
static func _bound(flank: Unit, other_end: Unit, group: Array, exclude: Dictionary) -> Dictionary:
	var bound: Dictionary = exclude.duplicate()
	if other_end != null and other_end != flank:
		bound[other_end.uid] = true
	var beside: Dictionary = {}
	for node in group:
		var u := node as Unit
		if u == null:
			continue
		beside[u.uid] = u.stands_beside_uid
		if other_end != null and other_end != flank and _errand(u) != null \
				and _errand(u).cover_uid == other_end.uid:
			bound[u.uid] = true
	var next: int = flank.stands_beside_uid
	while beside.has(next) and not bound.has(next):
		bound[next] = true
		next = beside[next]
	return bound


## The unit already on its way to stand next in line to `flank` on its `outward` side, whether sent to
## `flank` or to another whose place in line comes to the same spot; null with none.
static func _sent_to(flank: Unit, outward: Vector2, group: Array, all_units: Array, directives: Dictionary,
		exclude: Dictionary) -> Unit:
	for node in group:
		var u := node as Unit
		if not _is_available(u, flank, directives) or exclude.has(u.uid):
			continue
		var order: Order = _errand(u)
		if order == null:
			continue
		if order.cover_uid == flank.uid and (order.target_pos - flank.position).dot(outward) > 0.0 \
				or _beside(flank, u, outward, all_units).distance_to(order.target_pos) < POINT_EPSILON:
			return u
	return null


## Checks one flank unit for an outflanking enemy (living, within FLANK_ENEMY_RANGE, not yet
## in melee contact, sitting further out in `outward` than the flank unit itself) and, if
## found, sends the ally already on its way there, or else the nearest available
## one that may be taken from where it is (_bound), to stand beside it (_beside) -- extending the line
## past the exposed edge. With no room left there, or nobody free to go, nobody is sent.
static func _cover_one_flank(flank: Unit, outward: Vector2, group: Array, all_units: Array,
		team: int, directives: Dictionary, exclude: Dictionary = {}, other_end: Unit = null) -> void:
	if flank == null or flank.state == Unit.State.FIGHTING or directives.has(flank.uid):
		return
	if not _flank_is_outflanked(flank, outward, all_units, team):
		return
	var bound: Dictionary = _bound(flank, other_end, group, exclude)
	var covering: Unit = _sent_to(flank, outward, group, all_units, directives, bound)
	if covering == null:
		covering = _nearest_available(flank.position, flank, group, directives, INF, bound)
	if covering == null:
		return
	var cover_point: Vector2 = _beside(flank, covering, outward, all_units)
	if not cover_point.is_finite():
		return
	directives[covering.uid] = {"type": DIRECTIVE_COVER_FLANK, "x": cover_point.x, "y": cover_point.y,
			"flank_uid": flank.uid}


## Where `covering` stands next in line to `flank` on its `outward` side: as far out as `flank`'s men
## reach, then as far as its own will reach the way it will stand when it gets there
## (Unit.ranks_on_arrival), with a man's width for each of the two end men, so that a man's width of open
## ground lies between them. Where its men would stand among another friend's there, the line is longer
## already, and it goes next to that one instead. Vector2.INF where the field ends, or rock lies, before
## it has room: its order would be pulled back from there (Unit.clamp_order_destination). This is the
## sim's own reading: no source read so far says how near a covering body stood.
## A unit on its way there keeps the spot it was given while that lies within `drift` of the one it would
## be given now: the enemy's moves swing the line's front a little all the time, and an order given
## again halts the march and turns the block anew.
static func _beside(flank: Unit, covering: Unit, outward: Vector2, all_units: Array,
		drift: float = COVER_DRIFT) -> Vector2:
	var order: Order = covering.current_order
	if order != null and order.type == Order.Type.MOVE:
		# On its way to a spot already, it ends that march as it began it.
		var held: Vector2 = _next_in_line(flank, covering, outward, all_units, true)
		var off: float = held.distance_to(order.target_pos)
		if off < drift and order.cover_uid == flank.uid:
			return order.target_pos
		if off < POINT_EPSILON:
			return held
	return _next_in_line(flank, covering, outward, all_units, false)


## _beside's spot, for a `covering` unit going on with its march there (`under_way`) or ordered there now.
static func _next_in_line(flank: Unit, covering: Unit, outward: Vector2, all_units: Array,
		under_way: bool) -> Vector2:
	var half: Vector2 = covering._formation_local_half_extents()
	var body: float = covering.soldier_body_radius()
	var passed: Array[Unit] = [covering]   # each friend is passed once, so this ends
	var past: Unit = flank
	var spot: Vector2 = flank.position
	var ranks := Vector2.ZERO
	while past != null:
		passed.append(past)
		var ground: Transform2D = _ground(past)
		var at: Vector2 = flank.position if past == flank else ground.origin
		var room: float = (at - flank.position).dot(outward) + 2.0 * (past.soldier_body_radius() + body) \
				+ _reach(past._formation_local_half_extents(), ground.x, outward)
		# The way it will stand turns with the spot and the spot with the way it stands. Its corners
		# reach no farther than `beyond`, so there is room there whichever way that is; from there the
		# nearest spot with room is closed in on.
		var short: float = room
		var beyond: float = room + half.length()
		while beyond - short > covering.order_clear_tolerance:
			var mid: float = (short + beyond) * 0.5
			ranks = Vector2.from_angle(covering.ranks_on_arrival(flank.position + outward * mid, under_way))
			if room + _reach(half, ranks, outward) <= mid:
				beyond = mid
			else:
				short = mid
		ranks = Vector2.from_angle(covering.ranks_on_arrival(flank.position + outward * beyond, under_way))
		spot = flank.position + outward * (room + _reach(half, ranks, outward))
		past = _standing_at(spot, half + Vector2.ONE * body, ranks, passed, all_units)
	return Vector2.INF if OrderFootprint.binding_constraint(PathField.active, spot, ranks,
			half + Vector2.ONE * body, covering.field_bounds) != OrderFootprint.Constraint.NONE else spot


## How far along `way` a block of half-extents `half`, its ranks along `ranks`, reaches from its centre.
static func _reach(half: Vector2, ranks: Vector2, way: Vector2) -> float:
	return half.x * absf(ranks.dot(way)) + half.y * absf(ranks.cross(way))


## Where `u` stands, or is on its way to stand, and how its grid lies there: x along its ranks.
static func _ground(u: Unit) -> Transform2D:
	if u.has_move_target:
		return Transform2D(u.ranks_on_arrival(u.move_target, true), u.move_target)
	return Transform2D(u.soldier_block_world_angle(), u.position)


## A friend of those `passed`, and not one of them, whose men's places, where it stands or is going to,
## would overlap those of a block at `spot`, its ranks along `ranks` and its half-extents `half`;
## null with none.
static func _standing_at(spot: Vector2, half: Vector2, ranks: Vector2, passed: Array[Unit],
		all_units: Array) -> Unit:
	for node in all_units:
		var f := node as Unit
		if f == null or f in passed or f.team != passed[0].team \
				or f.state == Unit.State.DEAD or f.state == Unit.State.ROUTING:
			continue
		var its: Vector2 = f._formation_local_half_extents() + Vector2.ONE * f.soldier_body_radius()
		var ground: Transform2D = _ground(f)
		var held := PathField.new(Rect2())
		held.block_rect(Rect2(-its, 2.0 * its))
		if held.footprint_blocked(spot * ground, ranks.rotated(-ground.get_rotation()), half):
			return f
	return null


static func _flank_is_outflanked(flank: Unit, outward: Vector2, all_units: Array, team: int) -> bool:
	# Precalculated squared range and skip threshold for the initial reject.
	var flank_enemy_range_sq: float = FLANK_ENEMY_RANGE * FLANK_ENEMY_RANGE
	var flank_enemy_range_skip_sq: float = flank_enemy_range_sq * SoldierEnemyContact.SQRT_SKIP_BAND
	for node in all_units:
		var e := node as Unit
		if e == null or e.team == team or e.state == Unit.State.DEAD \
				or e.state == Unit.State.ROUTING:
			continue
		var to_e: Vector2 = e.position - flank.position
		# Squared reject skips the square root for distant enemies;
		# in-band survivors take the exact tests so rounding never flips a verdict.
		var dist_sq: float = to_e.length_squared()
		if dist_sq > flank_enemy_range_skip_sq:
			continue
		var d: float = to_e.length()
		if d > FLANK_ENEMY_RANGE:
			continue
		# Already at melee-contact distance: the flank unit's own UnitLeader flank-threat
		# reaction already owns this case (see UnitLeader._flank_threat) -- the
		# subcommander only reacts to a flank an enemy hasn't closed on yet.
		# In contact off either side's men for a pair with men to read (Unit.in_physical_contact).
		var contact: float = flank.attack_range + Unit.RADIUS + e.RADIUS
		if flank.in_physical_contact(e, contact, d * d):
			continue
		if to_e.dot(outward) > 0.0:
			return true
	return false


## In a defensive plan (PLAN_DEFEND), units not already assigned to mutual support or flank
## coverage hold their current position on the defensive line rather than advancing out to chase.
static func _defend_hold_directives(group: Array, directives: Dictionary) -> void:
	for node in group:
		var u := node as Unit
		if u == null or directives.has(u.uid) or u.state == Unit.State.FIGHTING:
			continue
		if UnitLeader.is_chasing_live_target(u):
			continue
		if u.current_order != null and (u.current_order.type == Order.Type.REINFORCE \
				or u.current_order.type == Order.Type.RELIEF):
			continue
		directives[u.uid] = {"type": DIRECTIVE_HOLD_LINE, "x": u.position.x, "y": u.position.y}
