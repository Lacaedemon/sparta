class_name UnitTargeting
## Target-acquisition queries for a Unit, extracted from Unit.gd. Pure-ish reads over the
## live units group and the unit's own order state: pick the current melee target, find
## the nearest threat (for auto-acquisition and the support stance), validate a support
## ward, compute a flank/rear approach point, and clamp a point to the field. No RNG and
## no wall-clock, so every result is a deterministic function of sim state — replay-safe.
## The order-EXECUTION that consumes these (the AI brain, the support tick) stays on Unit.


## The unit's committed melee target if it is still live; otherwise clear the stale
## reference and auto-acquire the nearest threat. A routing enemy (broken or shattered)
## stays a live target here --- a unit doesn't lose interest in prey just because it broke
## and ran; it keeps pressing the pursuit. Pursuit can be relentless (nothing caps how far
## a unit will chase); what keeps a chased router from rallying is morale, not a targeting
## radius --- continuing to take casualties while run down erodes morale (see
## UnitCombat.register_casualties) faster than _process_rout's baseline recovery, so it
## never crosses RALLY_MORALE_THRESHOLD. A router that actually breaks free (outruns its
## pursuer, or the pursuer disengages) stops taking hits and recovers normally.
##
## `predicate`, forwarded unchanged to nearest_enemy's own fresh-pick fallback (see its own
## doc comment) -- an ALREADY-live committed target above is returned as-is, unfiltered,
## regardless of `predicate`: it was perception-gated at the time it was first committed
## (see Unit._enemy_is_perceived's own doc comment, the authoritative caller list), so
## re-filtering it here would re-litigate a decision this function has no new information
## to revisit.
## A foot unit under the SHORT pursuit reading (SoldierFootPursuit) breaks off a routed target it
## has fought once it is out of contact, and does not take that rout up again.
static func current_target(u: Unit, predicate: Callable = Callable()) -> Unit:
	var t: Unit = u.target_enemy
	if t != null and is_instance_valid(t) and t.state != Unit.State.DEAD:
		SoldierFootPursuit.note_contact(u, t)
		if not SoldierFootPursuit.breaks_off(u, t):
			return t
	u.target_enemy = null
	if u.foot_pursuit == SoldierFootPursuit.Mode.SHORT and not u.is_cavalry:
		var given: Callable = predicate
		predicate = func(e: Unit) -> bool:
			return SoldierFootPursuit.may_take_up(u, e) and (not given.is_valid() or given.call(e))
	return nearest_enemy(u, predicate)


## Nearest threat for normal auto-acquisition: centred on the unit, within its own
## detection_range (a caller-configurable field, default Unit.DETECTION_RANGE).
## Includes routing enemies --- see nearest_enemy_to's include_routing.
##
## `predicate`, forwarded to nearest_enemy_to: when valid, RANKS only candidates it
## accepts, rather than picking the nearest-of-any and leaving a caller to reject it
## afterward -- see nearest_enemy_to's own doc comment for why ranking must filter rather
## than a post-hoc gate re-checking whatever ranking already committed to.
static func nearest_enemy(u: Unit, predicate: Callable = Callable()) -> Unit:
	var inclusive: bool = \
		u != null and u.carries_non_default_missile_profile()
	return nearest_enemy_to(u, u.position, u.detection_range, true, inclusive, predicate, true)


## Nearest routing enemy for SWEEP_ROUTERS stance: the closest routing (broken/shattered)
## enemy within u's own detection_range (default Unit.DETECTION_RANGE), or null if none is
## routing. Returns null rather than falling back to the nearest non-routing enemy --- the
## caller (Unit._think) only overwrites target_enemy when this returns non-null, so a null
## result leaves current_target()/nearest_enemy() to own the ordinary no-router targeting,
## preserving the "relentless pursuit" persistence invariant when the stance has nothing to
## prioritize.
##
## `predicate` (default an invalid Callable, meaning "no filter" -- every existing caller is
## unaffected): when valid, a candidate the predicate rejects is skipped during ranking
## itself rather than being allowed to win the nearest-of-any pick and only get discarded
## afterward -- see nearest_enemy_to's own doc comment for why that distinction matters (a
## closer rejected candidate must not be able to shadow a farther accepted one out of
## consideration).
##
## A router past detection_range that u's men already stand in contact with is returned when no
## router within it qualifies, as nearest_enemy_to's `contact_fallback` does. Whether they do is read
## off the men (Unit.in_physical_contact): a runner in reach of one of u's men is at hand however far
## apart the two regiments' centres lie, and one whose men have all got clear is not. A runner whom
## only riders away on a chase have reached is theirs to ride down: the troop stays in its place
## (SoldierPursuitStep.ranks_reach).
static func nearest_routing_enemy(u: Unit, predicate: Callable = Callable()) -> Unit:
	var best_router: Unit = null
	var best_router_d_sq: float = u.detection_range * u.detection_range
	var range_sq: float = best_router_d_sq
	var held: Unit = null
	var held_d_sq: float = INF
	var inclusive: bool = \
		u != null and u.carries_non_default_missile_profile()

	for o in u.get_tree().get_nodes_in_group("routers"):
		var other: Unit = o as Unit
		if other == null or other.team == u.team:
			continue
		if other.state != Unit.State.ROUTING:
			continue
		if predicate.is_valid() and not predicate.call(other):
			continue

		# OPTIMIZATION: Use distance_squared_to instead of distance_to to avoid expensive sqrt
		var d_sq: float = u.position.distance_squared_to(other.position)
		if d_sq < best_router_d_sq or (inclusive and best_router == null and d_sq <= best_router_d_sq):
			best_router_d_sq = d_sq
			best_router = other
		# A router: its base range omits u's radius, so the extension counts all of u's reach.
		elif best_router == null and d_sq < held_d_sq and d_sq >= range_sq \
				and u.in_physical_contact(other,
					melee_contact_distance(u.attack_range, Unit.RADIUS, other), d_sq, 0.0) \
				and SoldierPursuitStep.ranks_reach(u, other):
			held_d_sq = d_sq
			held = other

	return best_router if best_router != null else held


## ROLL_THE_LINE re-target: like current_target, but a target that has routed or died no
## longer holds the unit's interest -- it moves on to the next-closest FRESH (non-routing)
## enemy instead of continuing the pursuit current_target's ordinary chase-to-destroy
## behaviour would. This is what "rolls" a unit down an enemy line: it keeps engaging
## whoever is closest among the enemies still actually fighting, rather than idling once a
## beaten foe finally goes down or grinding out a chase against one that's already broken.
##
## `predicate`, forwarded to nearest_enemy_to for the same reason as nearest_routing_enemy's
## own `predicate` above: an ALREADY-live, non-routing committed target is returned as-is
## above without consulting it (same already-gated-at-commit-time reasoning as
## current_target's own doc comment).
static func roll_the_line_target(u: Unit, predicate: Callable = Callable()) -> Unit:
	var t: Unit = u.target_enemy
	if t != null and is_instance_valid(t) and t.state != Unit.State.DEAD \
			and t.state != Unit.State.ROUTING:
		return t
	u.target_enemy = null
	var inclusive: bool = \
		u != null and u.carries_non_default_missile_profile()
	return nearest_enemy_to(u, u.position, u.detection_range, false, inclusive, predicate, true)


## Nearest living enemy within `radius` of `center`. Backs both normal auto-acquisition
## (centred on this unit, u.detection_range, routing enemies included) and the support
## stance, which scans around the WARD's position so a supporter meets threats closing on
## its charge rather than only ones near itself.
##
## `include_routing` (default false) governs whether a routing enemy (broken or
## shattered --- still on the field, in the "routers" group, until it escapes or is
## annihilated) counts as a candidate, at the same `radius` as everyone else --- no
## separate leash. Combat auto-acquisition wants routing enemies included (a fleeing
## regiment can still be run down, relentlessly if the pursuer can keep pace); the support
## stance's ward scan leaves them out.
##
## `inclusive` (default false) allows candidates sitting at exact boundary radius to
## be acquired, scoped to non-default missile profile auto-acquisition.
##
## `predicate` (default an invalid Callable, meaning "no filter" --- every caller that omits
## it ranks exactly as before): when valid, a candidate it rejects (`predicate.call(other)`) is
## excluded from ranking itself, not merely from the return value. It must only answer, never
## count or record: under fog it is called for every candidate, otherwise only for one who can
## change the pick. This is deliberately NOT the same as ranking
## unconditionally and having the caller reject the winner afterward: a closer candidate the
## predicate rejects must not be able to shadow a farther candidate it would have accepted
## out of consideration entirely -- that shadowing (a hidden-under-fog enemy sitting closer
## than a perceived one, so the perceived one is never even reached) is the fog-of-war bug
## this parameter exists to close. See Unit._enemy_is_perceived's own doc comment (the
## authoritative caller list) for which callers pass Unit._enemy_is_perceived itself
## (perception with no melee-contact exemption) versus Unit.fresh_pick_allowed (perception
## OR already-in-melee-contact) as this predicate, matching whichever exemption that
## specific call site's own post-selection gate already granted.
static func nearest_enemy_to(u: Unit, center: Vector2, radius: float,
		include_routing: bool = false,
		inclusive: bool = false,
		predicate: Callable = Callable(),
		contact_fallback: bool = false,
		contact_unit: Unit = null) -> Unit:
	var best: Unit = null
	var best_d_sq: float = radius * radius
	# `contact_fallback` (auto-acquisition: nearest_enemy, roll_the_line_target and
	# OrderGuards.enemy_in_range at its default detection radius; and Unit._support_tick's
	# guard around the ward, measured from the ward): an enemy past `radius`
	# that is already in frontal or side melee contact with u (two deep blocks held at their
	# front ranks, or a block held at a wide line's end file, can stand further apart than the
	# detection radius) is returned when nothing within `radius` qualifies. And a formed enemy whose
	# men stand in reach of `contact_unit`'s comes before any who is merely detected, wherever the
	# regiments' centres lie: the men fight whoever stands in front of them. Only a pair read off
	# the men (Unit.meets_formed_men) ranks so; with several met, the nearest centre is taken.
	# A caller-chosen radius stays an upper bound unless it passes the flag.
	# Contact here is the pair's, from the longer of the two reaches: a block a longer weapon is
	# already fighting. It is read as the fight decision reads it (Unit.in_melee_contact): off the
	# men while both sides are formed and have men to read, else the regiments' range. The contact
	# flag (Unit._refresh_enemy_contact) reads the men for a pair with a routing side too.
	# Contact is measured from `contact_unit` (default u), the unit standing at `center`: the
	# support stance passes its ward, so a threat pressing the ward's front counts.
	var from: Unit = contact_unit if contact_unit != null else u
	var from_u: bool = contact_fallback and center == from.position
	var held: Unit = null
	var held_d_sq: float = INF
	var met: Unit = null
	var met_d_sq: float = INF
	# Under fog the first foe asked about fills what the side sees this tick, so there every foe is
	# asked about, as his turn comes. Else only one who can change the pick is.
	var ask_all: bool = predicate.is_valid() and u.fog_bounds_sight()
	var radius_sq: float = radius * radius
	# What no foe can change is asked once, not of every foe in turn: whether from's men can be read at all
	# (Unit.meets_formed_men), and whether its block takes part in an extended contact (MeleeFrontLine).
	var has_men: bool = from_u and from.tier != FormationTier.FAR and not from._sim_soldier_pos.is_empty() \
			and from.reads_men_this_frame()
	var shoots: bool = from_u and from.is_ranged and from.has_missile_ammo()
	var extends_contact: bool = from_u and MeleeFrontProfile.takes_part(from)
	var groups: Array = ["units", "routers"] if include_routing else ["units"]
	for group in groups:
		for o in u.get_tree().get_nodes_in_group(group):
			var other: Unit = o as Unit
			if other == null or other.team == u.team:
				continue
			if other.state == Unit.State.DEAD:
				continue
			if ask_all and not predicate.call(other):
				continue
			# OPTIMIZATION: Use distance_squared_to instead of distance_to to avoid expensive sqrt
			var d_sq: float = center.distance_squared_to(other.position)
			var meets: bool = has_men and d_sq < met_d_sq and from.meets_formed_men(other)
			var nearer: bool = d_sq < best_d_sq or (inclusive and best == null and d_sq <= best_d_sq)
			# Once anything inside the radius has qualified, `held` can no longer be returned, so
			# the contact test is skipped from then on.
			# A foe one of an archer block's men can already shoot at (MissileReach) counts as well.
			var holds: bool = false
			if not nearer and from_u and best == null and d_sq < held_d_sq and d_sq >= radius_sq:
				var reach: float = melee_contact_distance(maxf(from.attack_range, other.attack_range), Unit.RADIUS, other)
				# A foe whose men are met past this reach ranks by `meets` alone.
				holds = (extends_contact or d_sq <= reach * reach) and from.in_melee_contact(other, reach, d_sq,
						melee_contact_attacker_radius(Unit.RADIUS, other)) \
						or shoots and MissileReach.within(from, other, from.missile_range)
			if not (meets or nearer or holds) \
					or (not ask_all and predicate.is_valid() and not predicate.call(other)):
				continue
			if meets:
				met_d_sq = d_sq
				met = other
			if nearer:
				best_d_sq = d_sq
				best = other
			elif holds:
				held_d_sq = d_sq
				held = other
	if met != null:
		return met
	return best if best != null else held


## Whether this unit's SUPPORT order still has a valid ward to guard: a living,
## non-routing friendly that isn't this unit itself.
static func support_valid(u: Unit) -> bool:
	var w: Unit = u.support_target
	return w != null and is_instance_valid(w) \
		and w != u \
		and w.state != Unit.State.DEAD \
		and w.state != Unit.State.ROUTING


## Centroid distance at which two units are in melee contact: the attacker's reach
## plus both formation radii. Against a fleeing target (ROUTING), contact contracts
## to attack_range + enemy.RADIUS (omitting the pursuer's radius) so the pursuer
## closes to actual weapon reach before considering itself in contact or setting
## its flank/rear approach point.
static func melee_contact_distance(attacker_range: float, attacker_radius: float, enemy: Unit) -> float:
	return attacker_range + melee_contact_attacker_radius(attacker_radius, enemy) + enemy.RADIUS


## The attacker's radius melee_contact_distance counts against `enemy`: 0 against a router,
## which it omits. MeleeFrontLine.within_contact takes it, so the extension (frontal or side)
## adds the attacker's whole reach when the base range already left its radius out.
static func melee_contact_attacker_radius(attacker_radius: float, enemy: Unit) -> float:
	return 0.0 if enemy.state == Unit.State.ROUTING else attacker_radius


## Approach point for a flank/rear attack: a spot at melee-contact distance on the
## enemy's flank or rear, relative to its facing, so closing on it brings this unit
## alongside/behind the target and its strike lands with the flank/rear bonus.
## Recomputed each tick from sim state, so it tracks a turning or moving target and stays
## deterministic. Flank picks whichever side this unit is already nearer, so it doesn't
## wrap around unnecessarily.
static func attack_approach_point(u: Unit, enemy: Unit) -> Vector2:
	var contact: float = melee_contact_distance(u.attack_range, Unit.RADIUS, enemy)
	if u.order_mode == Unit.ORDER_ATTACK_REAR:
		return enemy.position - enemy.facing * contact
	var perp := Vector2(-enemy.facing.y, enemy.facing.x)
	# Tie-break: an attacker exactly on the enemy's fore/aft axis (dot == 0) goes to the
	# enemy's perp side (its left), deterministically rather than NaN/oscillating.
	var side: float = 1.0 if (u.position - enemy.position).dot(perp) >= 0.0 else -1.0
	return enemy.position + perp * (side * contact)


## Keep a point inside the playable field (used when a skirmisher kites), so a retreating
## unit doesn't back off the map edge.
static func clamp_to_field(u: Unit, p: Vector2) -> Vector2:
	return Vector2(
		clampf(p.x, u.field_bounds.position.x, u.field_bounds.end.x),
		clampf(p.y, u.field_bounds.position.y, u.field_bounds.end.y))


## The ground a man of `u` may be pushed about on: the playable field, or for a man in flight the
## field and the margin a router may flee into (retreat_bounds) before he escapes.
## SoldierPushBack holds a man inside it, so body contact never moves him off the field.
static func ground_of(u: Unit) -> Rect2:
	return u.retreat_bounds if u.state == Unit.State.ROUTING else u.field_bounds
