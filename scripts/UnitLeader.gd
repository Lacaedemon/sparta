class_name UnitLeader
## Battle.gd has no class_name (see its own file for why), so its constants are reached
## through a preload alias -- the same pattern HUD.gd / SelectionManager.gd / KeybindingsDialog.gd
## / ShortcutsOverlay.gd already use.
const BattleRef = preload("res://scripts/Battle.gd")

## Phase 1 of the chain-of-command battle AI (docs/battle-ai-design.md): the unit leader.
## Decides what one AI-controlled unit does this AI tick and returns that decision as an
## order-command Dictionary shaped exactly like Battle.enqueue_order/_apply_order_cmd's
## "cmd" -- so Battle applies it through the single apply site, the same path a player
## order takes. No direct unit-state writes happen here; a leader's decision is data, not
## an action -- Battle._run_enemy_ai is the only thing that acts on it.
##
## Pure function of sim state only, and ONLY of `all_units` for enemy/ally knowledge --
## the caller's perception source (Battle._ai_perceptible_units): omniscient when fog of
## war is off, fogged (phase 5) when it is on. No RNG, no wall-clock, no node-iteration-
## order dependence beyond what the caller already controls. Same seed -> same perception
## -> same decisions, so replay re-derives AI orders exactly as the old _run_enemy_ai did.
## The advance/attack fallback (4, below) used to bypass `all_units` and re-query the live
## "units"/"routers" groups directly through UnitTargeting.nearest_enemy_to -- an
## omniscient backdoor phase 5 closes by searching `all_units` itself instead
## (_nearest_enemy_in), so no path in this function can see an enemy the caller didn't
## already perception-filter into the array.
##
## Tactical repertoire (first slice, matching docs/battle-ai-design.md's phase-1
## acceptance criteria):
##   1. Face a flank threat -- an enemy already in contact from the unit's flank/rear
##      gets retargeted so the unit turns to meet it (Unit._face_for_action re-faces
##      toward target_enemy; see UnitCombat.flank_multiplier for the same geometry).
##   2. Form anti-cavalry square -- an anti_cavalry unit not already square, with enemy
##      cavalry riding at it, forms FORMATION_SQUARE in time (SquareInTime), and goes back to
##      the formation it stood in once no horse could catch it opening out.
##   3. Call for relief when wavering -- a unit below RELIEF_MORALE_THRESHOLD, already in
##      contact, with a fresh (non-fighting, high-morale) ally within RELIEF_CALL_RANGE,
##      requests that ally relieve it.
##   4. Advance/attack -- the fallback: idle (or already-attacking) units close on the
##      nearest living enemy, subsuming the old direct target_enemy write.
## Checked in this order per unit per decision tick: an already-fighting unit facing a
## flank threat reacts to it before any square/relief call, and a unit forming square
## doesn't also request relief the same tick (a fresh order replaces the current one, so
## only the highest-priority decision should apply this tick).
##
## Phase 2 (docs/battle-ai-design.md) adds an optional `directive` parameter -- a plain
## Dictionary from Subcommander.decide_group, or {} for "no directive this tick". A
## directive only ever reshapes the fallback branch (4, above): it is strictly
## lower-priority than every one of a unit's own immediate reactions (1-3), because a
## subcommander's group-level intent should never override a unit's own self-preservation.
## Only the bottom level actuates -- decide() still returns the same order-command shape
## either way, so a directive-driven decision goes through the exact same apply path.
##
## Phase 3 (docs/battle-ai-design.md) adds an optional `pursue_routers` parameter -- the
## general's doctrine-driven rout-exploitation flag (General.decide_army's own
## "pursue_routers" output). It governs ONLY whether the advance/attack fallback's own
## nearest-enemy search (4, above) may pick a routing enemy as a fresh target; it changes
## nothing else about the priority order, and defaults to true so every existing caller that
## never passes it (including every phase-1/phase-2 test) sees the unchanged prior behaviour
## (include_routing was hardcoded true before this parameter existed).


## Morale floor below which a unit in contact calls for relief.
const RELIEF_MORALE_THRESHOLD := 35.0
## How far away a fresh ally can be and still answer a relief call.
const RELIEF_CALL_RANGE := 220.0
## facing.dot(to_attacker) at/below which a live threat counts as flank or rear
## (mirrors UnitCombat.flank_multiplier's own 0.35 frontal cutoff -- see there).
const FLANK_DOT_THRESHOLD := 0.35


## Decide this unit's action for the current AI tick. `all_units` is the caller's
## perception source (see the class doc: Battle._ai_perceptible_units -- omniscient with
## fog of war off, fogged when it is on; this signature never changed for the swap).
## `directive` is this unit's
## subcommander directive for the tick (Subcommander.decide_group's output for this uid),
## or {} when the unit has none -- existing callers that never pass one see the unchanged
## phase-1 behaviour. `pursue_routers` (phase 3) governs the advance/attack fallback's own
## targeting only -- see the class doc's phase-3 note; defaults to true (the old hardcoded
## behaviour). Returns an enqueue_order/_apply_order_cmd-shaped Dictionary, or {} for
## "no change this tick" (Battle skips applying anything, leaving whatever order is already
## running).
static func decide(u: Unit, all_units: Array, directive: Dictionary = {},
		pursue_routers: bool = true) -> Dictionary:
	if u.state == Unit.State.DEAD or u.state == Unit.State.ROUTING:
		return {}

	# A unit executing a REINFORCE order is marching to rendezvous with its host
	# and filing into its ranks. Leaving it alone protects its friendly_target link and
	# held heading from being clobbered by flank, square, directive, or attack commands.
	if u.current_order != null and u.current_order.type == Order.Type.REINFORCE:
		return {}

	# Nor does he turn back to a fight a friend is taking over from him, while his men fall back
	# through the friend's.
	if all_units.any(func(o: Unit) -> bool: return UnitRelief.relieves(o, u)):
		return {}

	directive = FollowsInReserve.as_seen(u, directive, all_units)

	# A recalled screen turns its back on the foes it breaks off from, so those are no threat to turn
	# on: only one on the ground it falls back over is.
	var back := Vector2.ZERO
	if String(directive.get("type", "")) == SkirmisherScreen.DIRECTIVE_WITHDRAW:
		back = Vector2(float(directive["x"]), float(directive["y"])) - u.position
	var flanker: Unit = _flank_threat(u, all_units, back)
	if flanker != null:
		return _attack_cmd(u, flanker)

	if _should_form_square(u, all_units):
		var cmd: Dictionary = _formation_cmd(u, Unit.FORMATION_SQUARE)
		cmd["squared_up_from"] = u.formation_mode
		return cmd
	if SquareInTime.may_open(u, all_units):
		return _formation_cmd(u, u.squared_up_from)

	# A unit mid-RELIEF is left alone by every branch below, and by the screen recall just
	# after it -- see the fallback's own comment for why a fresh order would clobber the
	# RELIEF order and its friendly_target link. Hoisted above the recall so both read it.
	var already_relieving: bool = u.current_order != null \
		and u.current_order.type == Order.Type.RELIEF

	# A recalled screen (SkirmisherScreen.DIRECTIVE_WITHDRAW) is the ONE directive that
	# outranks the not-FIGHTING gate on the fallback below. Every other directive is
	# group-level intent that must never pull a unit out of its own fight; this one exists
	# precisely to end a firefight -- light troops break off and pass back through the line
	# before the heavy blocks arrive, which is the whole maneuver. It still sits below the
	# unit's own flank-threat and square reactions above: a screen with a foe across its way
	# back turns to meet him.
	if not already_relieving \
			and String(directive.get("type", "")) == SkirmisherScreen.DIRECTIVE_WITHDRAW:
		return _move_directive_cmd(u, directive, _station_of(directive))

	if u.state == Unit.State.FIGHTING and u.morale < RELIEF_MORALE_THRESHOLD:
		var reliever: Unit = _relief_candidate(u, all_units)
		if reliever != null:
			return _relief_cmd(reliever, u)

	# Fallback: advance/attack the nearest living enemy, subsuming the old
	# direct-target-write behaviour -- OR, when this unit's subcommander issued a
	# directive this tick, follow that instead (see the class doc's phase-2 note).
	# Skip units already committed to a fight -- their own _think loop
	# chases/engages target_enemy without a fresh order -- and skip a unit
	# already executing a RELIEF order: it's mid-swap with a tired ally
	# (UnitRelief.begin sets target_enemy but not state, so it isn't FIGHTING
	# yet), and a fresh order here would silently clobber the RELIEF order and
	# its friendly_target link. Mirrors the same exclusion in _relief_candidate,
	# which stops OTHER units from calling this one away.
	if u.state != Unit.State.FIGHTING and not already_relieving:
		# Sent round the flank, he leaves off a chase begun before the word came.
		if directive.get("type", "") == RoundTheFlank.DIRECTIVE:
			if not LineOfFoes.standing(all_units).all(func(e: Unit) -> bool: return e.team == u.team):
				return RoundTheFlank.order_for(u, all_units, directive)
			directive = {}   # no line left to go round: only men who run
		# A directive is strictly lower-priority than a unit's own live pursuit of a real
		# threat, same as flank-threat/square/relief above: a unit already chasing a
		# target that's still alive and able to fight back must be left to close and
		# fight, not pulled off mid-chase into a group-level directive. This is the one
		# case priorities 1-3 above don't already cover -- a unit not yet in contact, so
		# _flank_threat's contact-only check doesn't see the closing enemy either.
		# Sent to strike a foe, it goes for that one and no other.
		if String(directive.get("type", "")) == StandingInstructions.DIRECTIVE_STRIKE:
			return _strike_directive_cmd(u, directive, all_units)
		# An officer whose foe has left his sight (StandingInstructions) breaks the chase off.
		if not directive.is_empty() and (directive.has("break_off") or not is_chasing_live_target(u)):
			return _directive_cmd(u, directive)
		# include_routing=pursue_routers: press the advantage and chase down a fleeing
		# enemy too, unless the doctrine says to hold the line instead (phase 3).
		# Searches `all_units` (_nearest_enemy_in), NOT UnitTargeting.nearest_enemy_to's
		# own live "units"/"routers" group query -- see the class doc's phase-5 note for
		# why an unfiltered group lookup here would be an omniscient backdoor.
		var nearest: Unit = _nearest_enemy_in(u, all_units, pursue_routers)
		if nearest != null and u.target_enemy != nearest:
			return _attack_cmd(u, nearest)

	return {}


## Whether `u` already has a live ATTACK order chasing a target that is still alive and
## able to fight back (not DEAD, not ROUTING). Shared by decide()'s own directive guard
## above and by Subcommander (which also skips such a unit as a directive candidate in the
## first place) -- see decide()'s comment for why this case needs guarding at all.
static func is_chasing_live_target(u: Unit) -> bool:
	return u.current_order != null and u.current_order.type == Order.Type.ATTACK \
		and u.target_enemy != null and u.target_enemy.state != Unit.State.DEAD \
		and u.target_enemy.state != Unit.State.ROUTING


## A living enemy already in contact (attack range) that is closing from this unit's
## flank or rear rather than its front. Contact-only (not DETECTION_RANGE) so a leader
## doesn't spin to face a distant threat it hasn't met yet -- the advance/attack fallback
## closes the distance first, and by the time the lines meet the frontal approach usually
## already has the unit facing the right way; this reacts to the case where it doesn't
## (a flanking maneuver, or an enemy that closed on an unengaged side). For a unit falling back over
## `back`, only an enemy on that side of it counts.
static func _flank_threat(u: Unit, all_units: Array, back := Vector2.ZERO) -> Unit:
	var best: Unit = null
	var best_dot := FLANK_DOT_THRESHOLD
	for node in all_units:
		var e := node as Unit
		if e == null or e.team == u.team or e.state == Unit.State.DEAD \
				or e.state == Unit.State.ROUTING:
			continue
		var contact: float = u.attack_range + Unit.RADIUS + e.RADIUS
		# In contact off either side's men for a pair with men to read, wherever the centres stand
		# (Unit.in_physical_contact).
		if not u.in_physical_contact(e, contact, u.position.distance_squared_to(e.position)):
			continue
		# The bearing of the gap the contact test measured (MeleeFrontLine.toward).
		var to_e: Vector2 = MeleeFrontLine.toward(u, e).normalized()
		var d: float = u.facing.dot(to_e)
		if d < best_dot and (back == Vector2.ZERO or to_e.dot(back) > 0.0):
			best_dot = d
			best = e
	return best


## Whether `u` should form the anti-cavalry square this tick: an anti_cavalry unit,
## not cavalry itself, not already square, with living enemy cavalry riding at it
## (SquareInTime). Mirrors the design doc's phase-1 scope ("cavalry closing on a
## spear unit triggers Order.new_formation(FORMATION_SQUARE) while there is still time
## to form it") -- triggers before contact, unlike the flank-threat reaction above.
static func _should_form_square(u: Unit, all_units: Array) -> bool:
	if not u.anti_cavalry or u.is_cavalry or u.in_square():
		return false
	for node in all_units:
		var e := node as Unit
		if e == null or e.team == u.team or not e.is_cavalry \
				or e.state == Unit.State.DEAD or e.state == Unit.State.ROUTING:
			continue
		if SquareInTime.calls_for_it(u, e):
			return true
	return false


## Nearest fresh (non-fighting, non-routing, healthy-morale, not already committed to
## someone else's relief or support) ally within RELIEF_CALL_RANGE that can answer
## `tired`'s relief call -- the same fitness a player would look for before ordering a
## relief swap (UnitRelief.begin does the actual swap once the order applies). Null when
## no ally qualifies, so a wavering unit with no one to call on just keeps fighting.
static func _relief_candidate(tired: Unit, all_units: Array) -> Unit:
	var best: Unit = null
	var best_d_sq: float = RELIEF_CALL_RANGE * RELIEF_CALL_RANGE
	for node in all_units:
		var a := node as Unit
		if a == null or a == tired or a.team != tired.team \
				or a.state == Unit.State.DEAD or a.state == Unit.State.ROUTING \
				or a.state == Unit.State.FIGHTING or a.morale < RELIEF_MORALE_THRESHOLD \
				or a.support_target != null or is_sent_to_a_friend(a):
			continue
		# OPTIMIZATION: Use distance_squared_to instead of distance_to to avoid expensive sqrt
		var d_sq: float = tired.position.distance_squared_to(a.position)
		if d_sq < best_d_sq:
			best_d_sq = d_sq
			best = a
	return best


## Whether a fresh friend among `all_units` stands near enough to relieve `u` of his own accord.
static func has_relief_at_hand(u: Unit, all_units: Array) -> bool:
	return _relief_candidate(u, all_units) != null


## Whether one of `friends` is under orders to relieve, reinforce or support `u`.
static func has_help_on_the_way(u: Unit, friends: Array) -> bool:
	return friends.any(func(o: Unit) -> bool:
		return o.support_target == u or (is_sent_to_a_friend(o) and o.current_order.friendly_target == u))


## Whether `u` is on its way to relieve or reinforce a friend.
static func is_sent_to_a_friend(u: Unit) -> bool:
	return u.current_order != null \
			and u.current_order.type in [Order.Type.RELIEF, Order.Type.REINFORCE]


## Nearest living enemy to `u` among `candidates` -- the advance/attack fallback's own
## targeting search, scoped to the caller's perception array (see the class doc's
## phase-5 note) instead of UnitTargeting.nearest_enemy_to's live "units"/"routers"
## group query. Mirrors that function's selection rule exactly (nearest by squared
## distance, no radius cap, first-encountered wins a tie) so a fog-off battle -- where
## `candidates` is built from the very same groups in the very same order (Battle.
## _ai_perceptible_units) -- picks the identical target. `include_routing` is
## pursue_routers threaded straight through: a ROUTING candidate is skipped unless the
## doctrine wants routers pursued (`candidates` never holds a DEAD one -- a unit is
## scrubbed from every group the instant it dies, see Unit._remove_from_play).
static func _nearest_enemy_in(u: Unit, candidates: Array, include_routing: bool) -> Unit:
	var best: Unit = null
	var best_d_sq: float = INF
	for node in candidates:
		var e := node as Unit
		if e == null or e.team == u.team or e.state == Unit.State.DEAD:
			continue
		if e.state == Unit.State.ROUTING and not include_routing:
			continue
		# OPTIMIZATION: Use distance_squared_to instead of distance_to to avoid expensive sqrt
		var d_sq: float = u.position.distance_squared_to(e.position)
		if d_sq < best_d_sq:
			best_d_sq = d_sq
			best = e
	return best


## An ATTACK order-command for `u` against `target` -- same shape enqueue_order builds,
## so Battle._apply_order_cmd's merge/attack branch (target_uid >= 0, not in `units`)
## drives it exactly like a player attack click.
static func _attack_cmd(u: Unit, target: Unit) -> Dictionary:
	return {
		"units": [u.uid],
		"x": target.position.x,
		"y": target.position.y,
		"target": target.uid,
	}


## A RELIEF order-command: `reliever` (outside `units`) is the merge-style target that
## Battle._apply_order_cmd's relief branch (team match, not FOCUSED attack) resolves into
## Order.new_relief + UnitRelief.begin.
static func _relief_cmd(reliever: Unit, tired: Unit) -> Dictionary:
	return {
		"units": [reliever.uid],
		"x": 0.0,
		"y": 0.0,
		"target": tired.uid,
	}


## Phase 2 entry point: translate this unit's subcommander directive
## (Subcommander.decide_group's output for this uid) into an order-command, or {} when the
## unit is already doing what the directive asks -- the same idempotency the ordinary
## nearest-enemy fallback already has (see decide()'s "already targeting the nearest enemy"
## check), so a subcommander re-issuing the same intent every AI tick doesn't restart the
## unit's march each time. An unrecognised directive type is treated as "no directive",
## defensively -- Subcommander never actually emits one.
static func _directive_cmd(u: Unit, directive: Dictionary) -> Dictionary:
	match String(directive.get("type", "")):
		Subcommander.DIRECTIVE_SUPPORT:
			return _support_directive_cmd(u, directive)
		Subcommander.DIRECTIVE_HOLD_LINE, Subcommander.DIRECTIVE_COVER_FLANK:
			return _move_directive_cmd(u, directive, Subcommander.POINT_EPSILON, int(directive.get("mode", -1)))
		# DIRECTIVE_WITHDRAW and DIRECTIVE_STRIKE have no arm here on purpose: decide()'s own
		# branches catch them before the fallback can ever reach this dispatch.
		SkirmisherScreen.DIRECTIVE_SCREEN:
			return _screen_directive_cmd(u, directive)
		_:
			return {}


## A STRIKE directive: attack the foe it names, where he is still in view and on his feet.
static func _strike_directive_cmd(u: Unit, directive: Dictionary, all_units: Array) -> Dictionary:
	for e: Unit in all_units:
		if e.uid == int(directive["foe_uid"]) and e != u.target_enemy \
				and e.state != Unit.State.DEAD and e.state != Unit.State.ROUTING:
			return _attack_cmd(u, e)
	return {}


## A SCREEN directive: march out to the contest line in the SKIRMISH stance, so the light
## troops kite and loose volleys once they arrive instead of closing to melee. Returns {}
## for a unit already on station (within the directive's own `station` radius of the point),
## which is what leaves an arrived screener free to fight its own firefight -- Subcommander
## still holds the uid, so line integrity does not haul it back to the line meanwhile.
static func _screen_directive_cmd(u: Unit, directive: Dictionary) -> Dictionary:
	var point := Vector2(float(directive.get("x", u.position.x)),
			float(directive.get("y", u.position.y)))
	var station: float = maxf(_station_of(directive), u.skirmish_kite_distance)
	# OPTIMIZATION: Use distance_squared_to instead of distance_to to avoid expensive sqrt
	if u.position.distance_squared_to(point) <= station * station:
		return {}
	return _move_directive_cmd(u, directive, station, BattleRef.OrderMode.SKIRMISH)


## The station radius a screen directive carries, or the default when it carries none --
## the re-issue tolerance both the advance and the recall are measured against. See
## _move_directive_cmd's own note on why a drifting point needs a wide one.
static func _station_of(directive: Dictionary) -> float:
	return float(directive.get("station", SkirmisherScreen.SCREEN_STATION_RADIUS))


## A SUPPORT directive: guard the named ward, same shape the friendly-target SUPPORT branch
## of _apply_order_cmd resolves (mode == SUPPORT, target a friendly outside `units`).
## Idempotent: a unit already guarding that exact ward gets no fresh order.
static func _support_directive_cmd(u: Unit, directive: Dictionary) -> Dictionary:
	var ward_uid: int = int(directive.get("ward_uid", -1))
	if ward_uid < 0 or (u.support_target != null and u.support_target.uid == ward_uid):
		return {}
	return {
		"units": [u.uid],
		"x": 0.0,
		"y": 0.0,
		"target": ward_uid,
		"mode": BattleRef.OrderMode.SUPPORT,
	}


## A HOLD_LINE, COVER_FLANK or screen-recall directive: all of them just move the unit to a
## directed point and stop chasing, so they share one apply path. Idempotent within
## `tolerance` of the directed point (whether already arrived, or already marching there with
## no live target_enemy) so a directive re-issued every AI tick doesn't restart the march. Nor is
## an order given again because the unit stands short of the point: rock, the field's edge or other men
## may have kept it there, and would again. It is given again once something has changed since: the
## point itself, where the unit stands (Unit.march_ended_at), or the friends whose ground its guide
## looked at on the way, as when one of them marches off (Unit.march_seen).
##
## `tolerance` defaults to Subcommander.POINT_EPSILON, the tight radius a hold-line point
## wants because it is computed from a line standing still. A screen's own points are
## measured from a line that is ADVANCING, so they drift several world units every AI tick:
## at the tight radius every tick would issue a fresh order, and a unit that restarts its
## order-response delay once a second never reaches marching pace at all. Those callers pass
## the directive's own station radius instead. `mode` is stamped on the order when >= 0 (a
## Battle.OrderMode), leaving the default NORMAL stance when it is not. A directive with a "mode" of its own is
## given again to a unit that stands in another one. One with a "face" (an angle) has the unit front that way.
static func _move_directive_cmd(u: Unit, directive: Dictionary,
		tolerance: float = Subcommander.POINT_EPSILON, mode: int = -1) -> Dictionary:
	var point := Vector2(float(directive.get("x", u.position.x)), float(directive.get("y", u.position.y)))
	# OPTIMIZATION: Use distance_squared_to instead of distance_to to avoid expensive sqrt
	var eps_sq: float = tolerance * tolerance
	var sent_there: bool = u.has_requested_move_target \
			and u.requested_move_target.distance_squared_to(point) < eps_sq
	var already_going_there: bool = u.target_enemy == null and (
		(u.has_move_target and (sent_there or u.move_target.distance_squared_to(point) < eps_sq))
		or (not u.has_move_target and (u.position.distance_squared_to(point) < eps_sq
				or (sent_there and u.position.distance_squared_to(u.march_ended_at) < eps_sq
				and FriendsGround.still_stand(u)))))
	if already_going_there and u.order_mode == int(directive.get("mode", u.order_mode)):
		return {}
	var cmd: Dictionary = {
		"units": [u.uid],
		"x": point.x,
		"y": point.y,
		"target": -1,
	}
	if directive.has("from_x"):
		cmd["goes_on"] = true   # after the unit he follows (FollowsInReserve)
	if mode >= 0:
		cmd["mode"] = mode
	if directive.has("flank_uid"):
		cmd["cover"] = int(directive["flank_uid"])
	if directive.has("face"):
		cmd["face"] = float(directive["face"])
	return cmd


## A FORMATION-only order-command -- same shape enqueue_formation builds.
static func _formation_cmd(u: Unit, formation: int) -> Dictionary:
	return {
		"units": [u.uid],
		"x": 0.0,
		"y": 0.0,
		"target": BattleRef.ORDER_FORMATION_ONLY,
		"mode": BattleRef.OrderMode.NORMAL,
		"formation": formation,
	}
