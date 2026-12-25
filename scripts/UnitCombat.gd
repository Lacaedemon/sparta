class_name UnitCombat
## Regiment-level combat resolution for a Unit, extracted from Unit.gd: the cavalry
## charge multiplier, the melee strike and ranged volley, friendly-fire interception, and
## the casualty/morale/rout bookkeeping. The per-SOLDIER resolution (the opposed contest,
## the wound) lives in SoldierCombat / SoldierMelee; this is the regiment-aggregate path
## (and the fallback when a pair has no engaged soldier layer). Static helpers on the unit,
## so they're directly unit-testable. The only RNG is the seeded Replay.rng stream, drawn
## in a fixed order, so battles stay replay-deterministic.


const WorldScaleRef = preload("res://scripts/WorldScale.gd")

## Clearance height in metres (docs/longer-range-missile-design.md, phase 4):
## a projectile whose height arc clears this threshold passes safely over friendly soldiers
## instead of being intercepted.
const INTERCEPTION_CLEARANCE_HEIGHT_M: float = 2.0
const INTERCEPTION_CLEARANCE_HEIGHT: float = INTERCEPTION_CLEARANCE_HEIGHT_M * WorldScaleRef.WU_PER_M

## Extra morale debuff for a flank/rear attack, ON TOP OF the extra casualties it already
## deals. A rear hit already kills more men (the flank multiplier scales the casualty count,
## and rear blows bypass shield/active defence), and morale erosion tracks the casualty
## count -- so the extra damage already costs extra morale. This knob adds a FURTHER morale
## penalty scaled by how far past frontal the attack is; 0 keeps morale driven by casualties
## alone (the default). Raise it later if flanking should shake morale beyond its body count.
const REAR_MORALE_EXTRA: float = 0.0


## All-out attack modifiers: boost to hit chance (+20% = 1.2x effective attack)
## and penalty to defense (-20% = 0.8x effective defense) when order_mode == ALL_OUT_ATTACK.
const ALL_OUT_ATTACK_HIT_BONUS: float = 1.2
const ALL_OUT_ATTACK_DEFENSE_PENALTY: float = 0.8

## Wedge charge's own defense penalty (-25% = 0.75x effective defense) when
## order_mode == WEDGE_CHARGE -- the stance spends speed and fatigue (Unit.gd,
## UnitMorale.tick_fatigue) AND defense to punch through the enemy line, so it costs
## slightly more defense than all-out-attack's combat-only tradeoff.
const WEDGE_CHARGE_DEFENSE_PENALTY: float = 0.75

## Knockback focus's own damage tradeoff (-40% = 0.6x effective attack) when
## order_mode == KNOCKBACK_FOCUS -- the stance trades striking power for a much stronger,
## more probable shove (SoldierCombat.KNOCKBACK_FOCUS_IMPULSE_MULT, applied in
## SoldierMelee.resolve()'s per-soldier impulse), so a unit fighting this way hits softer in
## exchange for reliably knocking the enemy back instead. Unlike ALL_OUT_ATTACK/WEDGE_CHARGE
## (which trade defense), this stance costs OFFENSE only -- it isn't meant to make the
## striker any easier to hit.
const KNOCKBACK_FOCUS_DAMAGE_MULT: float = 0.6


## Physics-based cavalry charge multiplier: the bonus is the rider's IMPACT MOMENTUM, not
## a one-shot token. It scales with the component of the unit's approach velocity aimed
## straight at the target -- so a fast, head-on gallop lands the full bonus, a
## shallow/glancing approach lands less, and a near-stationary unit lands none. Cavalry
## only, and not against other cavalry. Anti-cavalry spearmen brace and turn it into a
## speed-scaled penalty (charging onto set spears backfires). Deterministic -- derived
## from positions and move_speed, which live play and replay reach identically.
##
## Note on combat layers: this function models the REGIMENT-LEVEL macro damage modifier
## (approach momentum and formation shape like square/schiltron omnidirectional spear sets).
## In contrast, individual soldier-level physics bracing (impulse absorption, knockback
## mass-split, column buttressing) is computed per soldier in Unit.soldier_brace() and
## SoldierMelee/SoldierCollision.
static func charge_multiplier(u: Unit, enemy: Unit) -> float:
	if not u.is_cavalry or enemy.is_cavalry:
		return 1.0
	var to_target: Vector2 = enemy.position - u.position
	if to_target.length_squared() < 0.000001:
		return 1.0
	# Speed directed at the target (combines closing speed and angle, relative to it).
	var speed_toward: float = maxf(0.0, u._approach_velocity.dot(to_target.normalized()))
	var charge: float = Unit.CHARGE_BONUS_AT_REF_SPEED * (speed_toward / Unit.CHARGE_REFERENCE_SPEED)
	# Anti-cavalry square (either variant): a spear-ring set on every side, so a charge
	# from ANY direction meets braced spears and backfires -- the same speed-scaled
	# reversal as set anti-cav spears, floored so a full charge never drops below the
	# variant's floor. This is what "braces the charge from any direction" means: there's
	# no open side. Schiltron's hedge is denser and braces harder than the orbis (a lower
	# floor, a stronger backfire) -- the cavalry specialist's whole point.
	if enemy.in_schiltron():
		return maxf(Unit.SCHILTRON_CHARGE_FLOOR, 1.0 - charge * Unit.SCHILTRON_CHARGE_BACKFIRE)
	if enemy.in_square():
		return maxf(Unit.SQUARE_CHARGE_FLOOR, 1.0 - charge * Unit.SQUARE_CHARGE_BACKFIRE)
	if enemy.anti_cavalry:
		# A braced spear line reverses the charge into a penalty that grows with the
		# closing speed, floored so it never drops below the old flat x0.6.
		return maxf(Unit.ANTI_CAV_CHARGE_FLOOR, 1.0 - charge * Unit.ANTI_CAV_CHARGE_BACKFIRE)
	# Close-order shielded stances brace for impact, absorbing a fraction of the charge
	# bonus (but not reversing it -- that's the spearmen's specialty). SHIELD_WALL and
	# TESTUDO are built on TIGHT's locked-shield density, so they brace the same way.
	if enemy.formation_mode == Unit.FORMATION_TIGHT \
			or enemy.formation_mode == Unit.FORMATION_SHIELD_WALL \
			or enemy.formation_mode == Unit.FORMATION_TESTUDO:
		return 1.0 + charge * (1.0 - Unit.TIGHT_CHARGE_ABSORPTION)
	return 1.0 + charge


## Apply order-mode-based combat modifiers. All-out-attack boosts hit chance at the cost
## of defense; wedge charge costs defense only (its speed/fatigue tradeoff is applied
## elsewhere -- Unit.gd's pace_speed, UnitMorale.tick_fatigue). Knockback focus costs
## effective attack only, in exchange for a much stronger push (applied separately, in
## SoldierCombat/SoldierMelee's knockback-impulse chain). Other modes don't apply
## modifiers here. Returns a tuple (attack_mult, defense_mult).
static func order_mode_modifiers(u: Unit, target: Unit) -> Vector2:
	var attack_mult: float = 1.0
	var defense_mult: float = 1.0
	if u.order_mode == Unit.ORDER_ALL_OUT_ATTACK:
		attack_mult = ALL_OUT_ATTACK_HIT_BONUS
	if u.order_mode == Unit.ORDER_KNOCKBACK_FOCUS:
		attack_mult = KNOCKBACK_FOCUS_DAMAGE_MULT
	if target.order_mode == Unit.ORDER_ALL_OUT_ATTACK:
		defense_mult = ALL_OUT_ATTACK_DEFENSE_PENALTY
	if target.order_mode == Unit.ORDER_WEDGE_CHARGE:
		defense_mult = WEDGE_CHARGE_DEFENSE_PENALTY
	return Vector2(attack_mult, defense_mult)


## `u` fights `enemy` hand to hand this tick. Where both have men, each man strikes on his own timer
## (SoldierBlowReady), so the pass runs every tick of the fight. `unit_due` says whether the
## regiment's own cadence (Unit._attack_cd) has come round, which a blow by the regiment formula
## waits for.
static func strike(u: Unit, enemy: Unit, unit_due: bool = true) -> void:
	# Far tier: this regiment's attrition is resolved once per tick as a continuous
	# expectation (FarTierCombat.tick_all, driven from Battle's own tick) rather than as a
	# per-cooldown damage roll here, so landing the strike as well would bill one fight
	# twice. Returning BEFORE the RNG draw below keeps the seeded stream a deterministic
	# function of tier state -- the far tier is RNG-free by design. Unit._think still runs
	# its ordinary fighting branch for a far-tier unit (state, facing, the press into
	# contact); only the casualties move.
	#
	# The charge is still SPENT on this contact, exactly as both paths below do. The far
	# tier's own model carries no charge term, so an unspent _approach_velocity would sit on
	# the unit until it promoted and then land an undeserved momentum bonus on its first
	# close-tier strike.
	if u.tier == FormationTier.FAR:
		u._approach_velocity = Vector2.ZERO
		return
	# Phase 4b: when both regiments have a soldier layer, resolve melee per soldier
	# (the model's opposed roll + wound against per-soldier health) instead of the
	# regiment damage formula. This is where flanking, reach (spear vs. sword), and
	# charge fall out of geometry. The attacker must be engaged (is_engaged reads live
	# FIGHTING, so the opening blow of a fresh contact takes this path too). The
	# defender does not also have to be latched: it often has not run its own _think
	# yet on the contact tick, and requiring enemy.is_engaged() sent every opening
	# blow through the formula below -- which subtracts an absolute soldier count
	# calibrated for a full regiment and can wipe a small unit in one tick. That
	# wipe was not "bodies never closed": FIGHTING is gated on regiment circles, so
	# the formula fired while soldier bodies were already overlapping inside weapon
	# reach and the per-soldier path was still locked out. Ranged volleys and units
	# with no soldier layer still fall through to the formula.
	if Unit.INDIVIDUAL_COLLISION and not u.is_ranged and u.is_engaged() \
			and not u._sim_soldier_pos.is_empty() and not enemy._sim_soldier_pos.is_empty():
		# TODO(#1996): a man is a runner by what he does, not by his regiment's state.
		if enemy.state == Unit.State.ROUTING:
			# A routed unit's men run where they will: the men with a runner in reach strike.
			var t0: int = Time.get_ticks_usec()
			var routed: Array[Unit] = [enemy]
			# The men who struck, the interior pass's too: a man in reach whose runner fell to
			# another first, or who lies felled, threw no blow and is free to fight another foe.
			var struck_routed := PackedInt32Array()
			SoldierMelee.resolve_men(u, SoldierRoutReach.men_in_reach(u, enemy), routed,
					PackedVector2Array(), PI, PackedInt32Array(), struck_routed)
			u._struck_men = struck_routed
			SoldierFlight.work_usec += Time.get_ticks_usec() - t0
			# The rest of its engaged front fights the formed foes beside it, as it would have
			# had its target not broken (Unit.resolve_soldier_melee).
			SoldierFormedBeside.strike(u, enemy)
		else:
			var struck := PackedInt32Array()
			u.resolve_soldier_melee(enemy, struck)
			# The men resolve_soldier_melee struck with (of its engaged pick, and of the interior
			# pass), read by the pursuit's pass this tick (SoldierPursuitStrike): a rider of the
			# pick with no foe in reach threw no blow, and may strike a runner.
			u._struck_men = struck
		u._struck_frame = Engine.get_physics_frames()
		# The charge is spent by the first blows it carries, or once the regiment's own cadence comes
		# round with nobody in reach, not on a tick between when no man struck: riders bearing down
		# on a runner keep their pace until one of them reaches him.
		if unit_due or not u._struck_men.is_empty():
			u._approach_velocity = Vector2.ZERO
		if not u._struck_men.is_empty():
			Sfx.play(&"hit")
		return
	if not unit_due:
		return

	# Tired troops hit softer; a freshly-merged unit hits softer still until it gels; a
	# squared unit hunkers to defend all around and so hits softer (formation_attack_factor);
	# a TESTUDO fights head-down under cover and hits softest (formation_melee_attack_factor).
	# All scale effective attack before defence.
	var mods := order_mode_modifiers(u, enemy)
	var eff_attack: float = float(u.attack) * UnitMorale.fatigue_attack_factor(u) * u.cohesion \
			* u.formation_attack_factor() * u.formation_melee_attack_factor() * mods.x
	# A PIN_DOWN defender caught mid-exposure fights with its own defense scaled down
	# (pin_down_defense_factor) -- the stall/pin tradeoff's cost side, on top of
	# whatever formation cover it otherwise gets. An ALL_OUT_ATTACK defender's own
	# defense penalty (mods.y) stacks with that.
	var eff_defense: float = float(enemy.defense) * enemy.pin_down_defense_factor() * mods.y
	var base: float = maxf(1.0, eff_attack - eff_defense)
	# Draw from the seeded replay RNG (one stream, stable order) so battles are
	# reproducible. This is the simulation's only source of randomness.
	var dmg: float = base * Replay.rng.randf_range(0.6, 1.4)

	# A braced SHIELD_WALL blunts a frontal melee assault (flank/rear blows land full).
	dmg *= enemy.melee_defense_factor(u)

	# Cavalry charge: a momentum-scaled bonus (or a backfire onto braced spears), computed
	# from the rider's impact velocity at this contact. Spend it so the charge lands only
	# on this first, contact-making strike -- not the grinding strikes that follow.
	dmg *= charge_multiplier(u, enemy)
	u._approach_velocity = Vector2.ZERO

	Sfx.play(&"hit")   # presentation only; throttled in Sfx so a line doesn't roar
	take_casualties(enemy, int(round(dmg)), u)


## A ranged volley: like a melee strike without the cavalry charge, scaled by the shooter's
## own missile_damage_factor and its range-accuracy falloff (Unit.missile_accuracy) --
## archers trade per-hit punch for striking from beyond melee reach, and a profile that
## loses accuracy with distance lands lighter at the edge of its reach. Draws from the same
## seeded RNG stream. Damage flows through take_casualties, so
## volleys inherit the same flank/rear multiplier as melee (relative to the TARGET's
## facing): fire into a flank or rear deals the full bonus.
static func shoot(u: Unit, enemy: Unit) -> void:
	# Far tier: same split as strike() above -- the volley's expected casualties are booked
	# continuously by FarTierCombat, so this path returns before the RNG draw rather than
	# loosing a second, rolled volley for the same tick.
	if u.tier == FormationTier.FAR:
		return
	# Finite ammunition check (docs/longer-range-missile-design.md, phase 3): empty units
	# cannot loose. Decrements after passing the check before the RNG draw.
	if not u.has_missile_ammo():
		return
	if u.missile_ammo > 0:
		u.missile_ammo -= 1
	# RNG consumed first so the seeded stream stays deterministic regardless of which unit
	# is ultimately hit.
	var rng_roll: float = Replay.rng.randf_range(0.6, 1.4)
	var angle: float = _volley_angle(u, enemy)
	var interceptor: Unit = friendly_interceptor(u, enemy, angle)
	var target: Unit = enemy if interceptor == null else interceptor
	var mods := order_mode_modifiers(u, target)
	var eff_attack: float = float(u.attack) * UnitMorale.fatigue_attack_factor(u) * u.cohesion \
			* u.formation_attack_factor() * mods.x
	# See strike()'s matching comment: a PIN_DOWN target caught mid-exposure defends
	# with its own defense stat scaled down, whether the incoming hit is melee or ranged;
	# an ALL_OUT_ATTACK target's defense penalty (mods.y) stacks with that too.
	var eff_defense: float = float(target.defense) * target.pin_down_defense_factor() * mods.y
	var base: float = maxf(1.0, eff_attack - eff_defense)
	# Pass the shooter so SHIELD_WALL's shields only stop a frontal volley; a flank/rear
	# shot bypasses the wall. TIGHT/TESTUDO ignore direction (all-around cover).
	#
	# missile_defense_factor scales the pre-flank damage; the flank/rear casualty
	# multiplier (flank_multiplier, applied in take_casualties/apply_ranged_casualties)
	# still stacks on top. So even a TESTUDO -- whose overhead shields cut missile damage
	# equally from every side -- takes MORE casualties from a flank/rear volley than a
	# frontal one: the shields blunt the arrows, but a volley into a disordered flank
	# still finds more gaps and shakes morale harder. That layering is intentional; the
	# all-direction cover reduces the base damage, it doesn't erase the flanking geometry.
	#
	# The shooter's own damage factor and range-accuracy falloff come from its missile profile
	# (Unit.missile_damage_factor / missile_accuracy). For an unprofiled unit both reproduce
	# the pre-profile formula exactly: the factor IS the old constant and the falloff is a
	# multiplication by 1.0, so an existing replay stays bit-identical. The distance is to
	# whoever is actually hit -- an interceptor that caught the volley is closer than the aim.
	var accuracy: float = 1.0
	if u.missile_accuracy_at_max != 1.0:
		accuracy = u.missile_accuracy(u.position.distance_to(target.position))
	var dmg: float = base * u.missile_damage_factor * accuracy * rng_roll \
			* target.missile_defense_factor(u)
	Sfx.play(&"shoot")
	# Cosmetic volley trail: arrows streak toward whoever was actually hit, so the player
	# can see why a friendly is taking damage. Spawned on the (deterministic) sim tick but
	# animated/faded on render time -- no effect on replays.
	if u.is_inside_tree():
		VolleyTrail.spawn(u.get_parent(), u.global_position, target.global_position, u.team_color)
	# Per-soldier casualties when the target has a soldier layer: the volley kills specific
	# near-side men in the health pool (so which men fall is geometric and the bodies compact),
	# instead of the regiment blindly dropping arbitrary rear soldiers. The count COMPUTED here
	# is identical to the formula path -- both round dmg to `raw` first, then apply the same
	# flank (take_casualties does `round(raw * flank)`; the per-soldier path matches it exactly).
	# What that count now means differs by branch: with a projectile field it is the number of
	# arrows LAUNCHED rather than the number of men who fall, because each arrow is then tested
	# against the shield its man is holding. No new RNG is drawn here (the one volley roll above
	# stays first); the per-arrow shield rolls are drawn in the field, when the volley lands.
	var raw: int = int(round(dmg))
	if Unit.INDIVIDUAL_COLLISION and not target._sim_soldier_hp.is_empty() \
			and target.state != Unit.State.DEAD and target.state != Unit.State.ROUTING:
		var flank: float = flank_multiplier(target, u)
		# Named for the volley rather than for either outcome, because the same number means
		# two different things below: with a field it is how many ARROWS fly, without one it
		# is how many men fall. A profile whose accuracy falls to zero suppresses the volley
		# entirely, while a small-but-nonzero accuracy rounds up to at least one arrow.
		var volley_size: int = (0 if accuracy <= 0.0
				else max(1, int(round(float(raw) * flank))))
		if volley_size > 0:
			if ProjectileField.active != null:
				# Fly the volley: the arrows deliver when they LAND, after their real flight time,
				# at the target position captured at launch -- so ranged fire now has travel time and lands where it was
				# aimed. `volley_size` is the arrow count here, not the death toll: the field gates
				# each arrow on the shield arc of the man it reaches, so a front turned toward the
				# archers loses far fewer men than an exposed flank does.
				ProjectileField.active.launch(u.position, target.position, u.uid, target.uid,
						volley_size, flank, angle, u.missile_gravity)
			else:
				# No projectile field (headless unit tests): resolve immediately at the shooter.
				# This path has no flight and no per-arrow shield test -- it is the whole volley
				# landing at once, as before projectiles existed. A live battle always has a
				# field, so the shield gate is never skipped in play; only a fieldless unit test
				# sees the older, blunter resolution.
				SoldierMelee.apply_ranged_casualties(target, u.position, u, volley_size, flank)
	elif accuracy > 0.0:
		take_casualties(target, raw, u)


## The launch angle a volley from `shooter` flies at (radians above horizontal):
## if the shooter's missile_launch_angle is set to a specific non-arced angle (e.g. ANGLE_FLAT
## or an explicit scenario/unit override), that angle is honored directly.
## For the default arced profile (ANGLE_ARCED), dynamic trajectory selection applies:
## flat (ANGLE_FLAT) inside TRAJECTORY_FLAT_FRACTION of maximum range, and beyond that the
## lower solving angle theta = 0.5 * arcsin(dist / max_range), bounded below by ANGLE_FLAT
## and above by PI / 4.
static func _volley_angle(shooter: Unit, target: Unit) -> float:
	if shooter.missile_launch_angle != ProjectilePhysics.ANGLE_ARCED:
		return shooter.missile_launch_angle
	if target == null:
		return shooter.missile_launch_angle
	var dist: float = shooter.position.distance_to(target.position)
	var max_range: float = shooter.missile_range
	if dist <= 0.0 or max_range <= 0.0:
		return shooter.missile_launch_angle
	if dist <= ProjectilePhysics.TRAJECTORY_FLAT_FRACTION * max_range:
		return ProjectilePhysics.ANGLE_FLAT
	var solving_angle: float = ProjectilePhysics.lower_solving_angle(dist, max_range)
	return maxf(ProjectilePhysics.ANGLE_FLAT, solving_angle)


## Return the nearest living friendly unit that lies in the straight-line flight path from
## `u` toward `target`, or null if the path is clear. A friendly blocks a shot when their
## centre is within their own separation_radius of the flight line, the closest point on
## that line is strictly between shooter and target (projection in [0.05, 0.95]), AND the
## projectile arc at that point is at or below clearance_height.
static func friendly_interceptor(u: Unit, target: Unit, angle: float = NAN, clearance_height: float = INTERCEPTION_CLEARANCE_HEIGHT) -> Unit:
	var seg: Vector2 = target.position - u.position
	var seg_len_sq: float = seg.length_squared()
	if seg_len_sq < 0.001:
		return null
	var launch_angle: float = _volley_angle(u, target) if is_nan(angle) else angle
	var gravity: float = u.missile_gravity if ("missile_gravity" in u) else ProjectileField.GRAVITY
	var dist: float = sqrt(seg_len_sq)
	var closest: Unit = null
	var closest_proj: float = INF
	for u_node in u.get_tree().get_nodes_in_group("units"):
		var other: Unit = u_node as Unit
		if other == null or other == u or other.team != u.team or other.state == Unit.State.DEAD:
			continue
		var proj: float = (other.position - u.position).dot(seg) / seg_len_sq
		if proj < 0.05 or proj > 0.95:
			continue
		var foot: Vector2 = u.position + seg * proj
		if (other.position - foot).length_squared() < other.separation_radius * other.separation_radius:
			var h: float = ProjectilePhysics.height_at_fraction(dist, gravity, launch_angle, proj)
			if h <= clearance_height and proj < closest_proj:
				closest = other
				closest_proj = proj
	return closest


## Called by an attacker. Applies flanking from the DEFENDER's (`u`'s) facing. A routing
## (broken or shattered) unit CAN take casualties here --- fleeing doesn't grant immunity,
## it can still be run down and annihilated (soldiers reaching zero) before it escapes.
static func take_casualties(u: Unit, amount: int, attacker: Unit) -> void:
	if u.state == Unit.State.DEAD:
		return

	var flank: float = flank_multiplier(u, attacker)
	var total: int = max(1, int(round(amount * flank)))
	u.soldiers -= total
	# `flank` wires through so REAR_MORALE_EXTRA can add an optional extra rear/flank morale
	# debuff later; at the default (0.0) morale tracks the casualty count alone (which already
	# rose with the flank). The per-soldier melee path passes 1.0 -- facing is in the strike rolls.
	register_casualties(u, total, attacker, flank)


## Apply the consequences of `total` casualties ALREADY subtracted from `u.soldiers`:
## morale erosion, the thin-regiment crumble, death/rout thresholds, and the cosmetic fallen
## markers. Shared by the regiment-formula path (take_casualties) and the per-soldier melee
## path (which compacts the dead bodies and decrements `soldiers` itself). Morale erosion is
## driven by the casualty COUNT; `morale_flank` adds only the OPTIONAL extra rear/flank debuff
## gated by REAR_MORALE_EXTRA (0 by default), so a rear attack shakes morale through its higher
## body count, not a double-counted multiplier. Callers pass their flank (1.0 = frontal/melee).
## The orbis (FORMATION_SQUARE) last-stand ring further scales down the base erosion via
## formation_morale_erosion_factor -- it holds its nerve better under losses than any other
## stance, schiltron included. `dead_local_positions` holds each dying soldier's own REAL
## live `_sim_soldier_pos` (parent-local, same frame as `position` -- see that field's doc
## comment), when the caller has a per-soldier layer to read it from (SoldierMelee.reap());
## it defaults to empty when no such data exists. That covers more than "no soldier layer at
## all": the regiment-formula path (take_casualties) is the fallback for a unit with no
## soldier layer (unseeded tests, INDIVIDUAL_COLLISION off). A close-tier melee with a
## soldier layer now resolves per-soldier from the first blow (is_engaged reads live
## FIGHTING, so the opening tick no longer drops through to the formula). The cosmetic
## Fallen-heap placement below still has a live-body fallback for the remaining
## formula-path case, where there is no per-death data.
static func register_casualties(u: Unit, total: int, attacker: Unit, morale_flank: float,
		dead_local_positions: PackedVector2Array = PackedVector2Array()) -> void:
	var morale_scale: float = 1.0 + REAR_MORALE_EXTRA * (morale_flank - 1.0)
	# Fraction-of-force scaled, not a flat per-head amount -- see Unit.MORALE_LOSS_PER_FULL_LOSS.
	var casualty_frac: float = float(total) / float(u.max_soldiers) if u.max_soldiers > 0 else 0.0
	var base_erosion: float = casualty_frac * Unit.MORALE_LOSS_PER_FULL_LOSS * morale_scale \
			* u.formation_morale_erosion_factor()
	u.morale -= base_erosion
	var ratio: float = float(u.soldiers) / float(u.max_soldiers)
	if ratio < Unit.MORALE_CRUMBLE_RATIO_THRESHOLD:
		# Crumble as a regiment thins out: each casualty's own base erosion is boosted, ramping
		# from x1 at the threshold to x(1 + MORALE_CRUMBLE_BOOST) as strength bottoms out.
		var crumble_depth: float = (Unit.MORALE_CRUMBLE_RATIO_THRESHOLD - ratio) / Unit.MORALE_CRUMBLE_RATIO_THRESHOLD
		u.morale -= base_erosion * Unit.MORALE_CRUMBLE_BOOST * crumble_depth

	if u.soldiers <= 0:   # ANNIHILATED: every soldier lost, on the field, win or lose
		u.soldiers = 0
		u._die()
		Sfx.play(&"death")
	elif u.morale <= 0.0 and u.state != Unit.State.ROUTING:
		# Only the FIRST break plays the cue and calls _rout() -- a routing unit is now a
		# valid target (see UnitTargeting.nearest_enemy's include_routing), so it can keep
		# taking casualties tick after tick while run down; without this guard, every one of
		# those hits would re-satisfy `morale <= 0.0` and replay the "rout" sting throughout
		# the whole chase (u._rout() itself is a safe no-op on an already-routing unit, but
		# the sound cue isn't).
		u._rout()
		Sfx.play(&"rout")

	# Cosmetic "men fall" markers (Stage C): drop a small fading heap of bodies, one mark
	# per REAL fallen-soldier position -- never a synthetic scatter or averaged point.
	# Spawned on the deterministic sim tick but render-only -- no sim group, no
	# Replay.rng -- so it has no simulation/replay/determinism impact. Guarded by
	# is_inside_tree() like the volley trail and rout shockwave.
	if u.is_inside_tree():
		var local_positions: PackedVector2Array = dead_local_positions
		if local_positions.is_empty():
			# No exact per-death data (see this function's own doc comment for when --
			# a formula-path hit on a unit with no soldier layer, or an empty per-death
			# list). Use the REAL live positions of the soldiers nearest the
			# attacker instead of a synthetic average: a still-forming battle line (rear
			# ranks not yet engaged) or a knockback-spread block can have live bodies far
			# from where this specific strike actually landed. With no attacker to bias
			# toward (e.g. disengage_with_sacrifice), fall back to nearest the unit's own
			# anchor point.
			var query_point: Vector2 = attacker.position if is_instance_valid(attacker) else u.position
			local_positions = u.live_soldiers_near(query_point, total)
		var body_r: float = Unit.CAV_MARK_RADIUS if u.is_cavalry else Unit.MARK_RADIUS
		if local_positions.is_empty():
			# No soldier layer at all: fall back to the idealized formation geometry, measured
			# from the block's footprint centre (block_centre_offset) and leaning toward where
			# the blow came from -- the only case with no real position data whatsoever.
			var edge: Vector2 = u.global_position + u.block_centre_offset()
			if is_instance_valid(attacker):
				# World-space throughout: edge is global-space, so the direction to the
				# attacker must be a global delta too. Mixing in local `position` would skew
				# the offset if the units' parent ever had a non-identity transform.
				var toward: Vector2 = attacker.global_position - edge
				if toward.length_squared() > 0.000001:
					edge += toward.normalized() * u._block_extent
			Fallen.spawn(u.get_parent(), PackedVector2Array([edge]), u.team_color, body_r)
		else:
			# Convert each parent-local position to world space the same "world-aligned"
			# way block_centre_offset()'s delta is used elsewhere in this file -- added
			# directly on top of global_position rather than re-derived through
			# to_global(), matching every other soldier-layer-to-chrome conversion here.
			var world_positions := PackedVector2Array()
			for p in local_positions:
				world_positions.push_back(u.global_position + (p - u.position))
			Fallen.spawn(u.get_parent(), world_positions, u.team_color, body_r)

	u.queue_redraw()


## 1.0 = frontal, 1.5 = flank, 2.0 = rear (relative to `u`'s facing).
## The anti-cavalry square defends on every side: it has no weak flank/rear facing,
## so an attack from ANY direction lands as a frontal hit (multiplier 1.0). This is
## the stance's defining trait — cavalry can't find an unprotected side to exploit.
static func flank_multiplier(u: Unit, attacker: Unit) -> float:
	if u.in_square():
		return 1.0
	# The bearing of the gap a pair in frontal or side contact is measured on
	# (MeleeFrontLine.toward).
	var to_attacker: Vector2 = MeleeFrontLine.toward(u, attacker).normalized()
	var d: float = u.facing.dot(to_attacker)
	if d >= 0.35:
		return 1.0
	elif d >= -0.5:
		return 1.5
	else:
		return 2.0
