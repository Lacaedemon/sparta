class_name SoldierMelee
## Per-soldier melee resolution (phase 4b), extracted from Unit.gd. Each engaged
## front-rank soldier of the attacker strikes the nearest enemy soldier within its
## weapon reach -- searching across EVERY adjacent enemy unit passed in, not
## just one, and not only that unit's facing-front engaged ranks, so a soldier fights
## whoever is actually next to it regardless of which regiment its own unit's
## `target_enemy` happens to point to -- rolling the model's
## opposed land contest (SoldierCombat); a hit wounds the enemy soldier's health pool,
## and a soldier whose health reaches 0 dies and is removed, re-packing the formation.
## Flanking (facing), the spear-vs-sword reach standoff, the charge, and compounding
## wounds all emerge here, not from modifiers.
## Impassable rock in the line between two men stops a blow (GrownRock.bare_rock), so a man passes
## over a foe behind it for the nearest he can reach.
## An enemy soldier that has got inside the attacker's block behind those front ranks is out
## of their reach, so after them every other man of the block within reach of such an enemy
## strikes him (the interior pass, SoldierInteriorStrike); with no enemy inside it does nothing.
## The strike's loadout stats resolve through the per-soldier id arrays: the attacker's
## weapon id sets the blow's lethality, and the struck soldier's shield id adds its
## block value to the type's stance residual (see LoadoutRegistry / soldier-loadout
## design doc), so a per-soldier loadout change alters combat immediately.
## Replay-deterministic: attackers in soldier-id order, defenders in uid order, a fixed
## TWO Replay.rng draws per in-reach strike (the land roll, then the fall roll), and no
## RNG in the death-reaping.

## Resolve one tick's blows of `attacker`'s engaged front rank: each man whose own arm is free
## (SoldierBlowReady) strikes whichever of `defenders` he finds nearest within reach.
## `defenders` is the
## strike target plus every other adjacent engaged enemy this tick (see
## Unit.resolve_soldier_melee) -- the primary target is included even if it has not
## latched engaged yet, so the opening blow of a fresh contact still searches its
## living soldiers. A size-1 array degenerates to exactly the old single-enemy
## resolution.
static func resolve(attacker: Unit, defenders: Array[Unit],
		struck_out: PackedInt32Array = PackedInt32Array()) -> void:
	resolve_men(attacker, attacker.engaged_soldier_indices(attacker._sim_soldier_pos.size()),
			defenders, PackedVector2Array(), PI, PackedInt32Array(), struck_out)


## resolve() for the striking men `attackers` (body indices of `attacker`) named by the caller:
## a fighting unit's engaged front, or a routed unit's cornered men (SoldierBreakOut.fight).
## `ways`, when given, is index-aligned with `attackers`: a man with a way other than ZERO strikes
## only a foe within `half_angle` of it (the foe in his way). The men in `already` struck earlier
## in the same pass and do not strike again in the interior pass. Every man who strikes is added to
## `struck_out` (a packed array, filled in place). Returns whether any man struck at a foe.
static func resolve_men(attacker: Unit, attackers: PackedInt32Array, defenders: Array[Unit],
		ways: PackedVector2Array = PackedVector2Array(), half_angle: float = PI,
		already: PackedInt32Array = PackedInt32Array(),
		struck_out: PackedInt32Array = PackedInt32Array()) -> bool:
	if attackers.is_empty() or defenders.is_empty():
		return false
	# The men who may strike this tick, as places in `attackers`: with none here and none behind
	# them, no foe is searched.
	var near: PackedByteArray = SoldierBlowReady.marks(attacker, defenders)
	var free := PackedInt32Array()
	for k in range(attackers.size()):
		if SoldierBlowReady.may_strike(attacker, attackers[k], near):
			free.push_back(k)
	var behind := PackedInt32Array()
	for i in SoldierInteriorStrike.interior_strikers(attacker, attackers):
		if SoldierBlowReady.may_strike(attacker, i, near) and not already.has(i):
			behind.push_back(i)
	if free.is_empty() and behind.is_empty():
		return false

	# Sorted by uid (not array/instance order, which the caller's contact-query iteration
	# doesn't guarantee stable) so an exact-distance tie in the nearest-target search below
	# resolves the same way every run -- the same determinism convention the retired
	# _next_multiple_engage_target round-robin used.
	var live_defenders: Array[Unit] = defenders.duplicate()
	live_defenders.sort_custom(func(x: Variant, y: Variant) -> bool: return (x as Unit).uid < (y as Unit).uid)

	# Per-defender-unit constants, computed once per DISTINCT defender (not once per call,
	# now that a strike can land on any of several simultaneous adjacent enemies) --
	# negligible extra work at the typical 1-3 adjacent enemies this ever sees.
	var def_indices: Array[PackedInt32Array] = []
	var def_prof: Array[Dictionary] = []
	var def_mods: Array[Vector2] = []
	var any_candidates := false
	for d in live_defenders:
		# Every living soldier is a valid HIT candidate, not only the defender's
		# facing-front engaged ranks. Attackers still strike from their own engaged
		# front (the selection above); targets are whoever those men can actually
		# reach. A facing-front-only candidate set misses the men under a rear or
		# flank blow -- a deep cavalry block's "front" sits a mounted rank-pitch
		# on the far side of the horse -- so the opening blow of a contact made
		# from behind found nobody in reach and dealt no wounds, while the
		# regiment formula (the path that used to take that blow) simply deleted
		# an absolute head-count. Reach is the real gate: rear ranks of a deep
		# block are out of a frontal sword's range, and in range of a rear attack.
		var di: PackedInt32Array = _living_soldier_indices(d)
		def_indices.append(di)
		def_prof.append(d.combat_profile())
		# Formation melee scaling, applied to the wound this cadence lands: a hunkered SQUARE
		# or a head-down TESTUDO attacker hits softer (their offence penalties), and a braced
		# SHIELD_WALL defender's locked shields blunt a frontal assault. order_mode_modifiers
		# folds in All-out attack the same way: mods.x boosts the wound when the ATTACKER is
		# fighting all-out, and dividing by mods.y (< 1.0 when the DEFENDER is) inflates the
		# wound the defender takes -- the same asymmetric attacker/defender lookup the
		# regiment-formula path (UnitCombat.strike/shoot) already applies, so the per-soldier
		# melee path (the dominant case whenever both sides are engaged) isn't left as a silent
		# no-op for this stance. Scales only the wound magnitude, never the seeded land/fall
		# rolls -- the RNG stream (draw count and order) is untouched, so replays stay
		# bit-identical.
		def_mods.append(UnitCombat.order_mode_modifiers(attacker, d))
		if not di.is_empty():
			any_candidates = true
	if not any_candidates:
		return false

	var my_prof: Dictionary = attacker.combat_profile()
	var reaches: PackedFloat32Array = strike_reaches_sq(attacker, live_defenders)
	var rock: Array[Rect2] = GrownRock.bare_rock()
	# formation_attack_factor has no per-soldier override (it's SQUARE/SCHILTRON's own
	# offence penalty, and neither formation ever marks a soldier broken -- see
	# breaks_under_encirclement), so it's hoisted out here, attacker-side only;
	# formation_melee_attack_factor and melee_defense_factor DO vary per soldier (an
	# individually broken soldier drops the multiplier back to 1.0 -- see below), so those
	# two are computed per strike instead.
	var atk_formation_scale: float = attacker.formation_attack_factor()

	# The nearest-target scan below is O(attackers x candidates) and dominates a melee tick, so
	# it is counted by ARITHMETIC rather than by tallying inside it: the candidate set is fixed
	# for the whole cadence (def_indices is built once, above) and each searching attacker walks
	# all of it -- the inner `continue` skips a dead body only after entering its iteration, and
	# nothing breaks out early. So the exact evaluation count is candidates x searchers, and the
	# only per-attacker cost is one integer increment.
	var candidates_per_attacker: int = 0
	for di_list in def_indices:
		candidates_per_attacker += di_list.size()
	var searchers: int = 0
	var struck := false
	var cos_half: float = cos(half_angle)
	for k in free:
		var ai: int = attackers[k]
		searchers += 1
		var apos: Vector2 = attacker._sim_soldier_pos[ai]
		var way: Vector2 = ways[k] if k < ways.size() else Vector2.ZERO
		# An individually broken attacker (Unit.is_soldier_broken, driven by SoldierEncirclement)
		# fights as an unmodified individual: it no longer earns (or suffers) its unit's own
		# stance melee-output modifier -- TESTUDO's "head-down, can barely swing" penalty is
		# exactly the assumption a surrounded soldier's broken formation can't back up any more.
		var attacker_broken: bool = attacker.is_soldier_broken(ai)
		var atk_melee_scale: float = 1.0 if attacker_broken else attacker.formation_melee_attack_factor()
		# Nearest LIVING enemy soldier within reach, across EVERY defender in this cadence --
		# a longer reach lets us hit foes who can't hit back (the spear screen), and a soldier
		# fights whoever's actually next to it, not only whichever regiment target_enemy points
		# to. Enumerated in the uid-sorted defenders order established above so an exact-
		# distance tie resolves the same way every run (the `<=` below keeps the pre-existing
		# last-checked-wins tie rule).
		var target: int = -1
		var target_def: int = -1
		var best_d_sq: float = INF
		for dj in range(live_defenders.size()):
			var candidates: PackedInt32Array = def_indices[dj]
			if candidates.is_empty():
				continue
			var d: Unit = live_defenders[dj]
			var reach_sq: float = reaches[dj]
			for di in candidates:
				if d._sim_soldier_hp[di] <= 0.0:
					continue
				# OPTIMIZATION: Use distance_squared_to instead of distance_to to avoid expensive sqrt
				var d_sq: float = apos.distance_squared_to(d._sim_soldier_pos[di])
				if d_sq <= best_d_sq and d_sq <= reach_sq and (way == Vector2.ZERO \
						or (d._sim_soldier_pos[di] - apos).dot(way) >= cos_half * sqrt(d_sq)) \
						and not GrownRock.rock_between(apos, d._sim_soldier_pos[di], rock):
					best_d_sq = d_sq
					target = di
					target_def = dj
		if target < 0:
			continue   # nothing in reach this strike — no RNG drawn, so order stays stable

		_strike(attacker, ai, my_prof, live_defenders[target_def], target, def_prof[target_def],
				def_mods[target_def], atk_formation_scale, atk_melee_scale)
		struck = true
		struck_out.push_back(ai)

	SimOps.add(SimOps.MELEE_CHECK, searchers * candidates_per_attacker)

	# The interior pass: an enemy that has got inside the block behind the striking ranks is
	# out of their reach, so every other man of the block within reach of him strikes him
	# (SoldierInteriorStrike). It runs after the striking ranks, so their draws keep their
	# order, and draws nothing when no enemy is inside.
	if not behind.is_empty() and _strike_interior(attacker, attackers, behind, live_defenders,
			def_indices, def_prof, def_mods, my_prof, reaches, rock, atk_formation_scale,
			struck_out):
		struck = true

	# reap() no-ops immediately when a given unit had zero deaths this cadence, so it's safe
	# (and simplest) to call it once per distinct defender in the candidate set, unconditionally
	# -- exactly generalizing the old single-defender "reap(defender, attacker)" call, which was
	# always made once regardless of whether that one defender actually lost anyone this tick.
	for d in live_defenders:
		reap(d, attacker)
	return struck


## The interior pass of resolve(): each man of `behind`, those of `attacker` outside the striking
## set `front` who may strike (SoldierBlowReady.may_strike), strikes the nearest living enemy
## soldier within reach that is inside the block behind that set
## (SoldierInteriorStrike.inside_candidates), in soldier-id order, with the same
## per-strike resolution as the striking ranks. Nothing is searched or drawn when no enemy
## is inside. Each man who strikes is added to `struck_out`. Returns whether any man struck.
static func _strike_interior(attacker: Unit, front: PackedInt32Array, behind: PackedInt32Array,
		live_defenders: Array[Unit], def_indices: Array[PackedInt32Array],
		def_prof: Array[Dictionary], def_mods: Array[Vector2],
		my_prof: Dictionary, reaches: PackedFloat32Array, rock: Array[Rect2],
		atk_formation_scale: float, struck_out: PackedInt32Array) -> bool:
	var inside: Array[PackedInt32Array] = SoldierInteriorStrike.inside_candidates(
			attacker, front, live_defenders, def_indices)
	if inside.is_empty():
		return false
	var struck := false
	var inside_count: int = 0
	for di_list in inside:
		inside_count += di_list.size()
	var searchers: int = 0
	for ai in behind:
		searchers += 1
		var apos: Vector2 = attacker._sim_soldier_pos[ai]
		var target: int = -1
		var target_def: int = -1
		var best_d_sq: float = INF
		for dj in range(live_defenders.size()):
			var d: Unit = live_defenders[dj]
			var reach_sq: float = reaches[dj]
			for di in inside[dj]:
				if d._sim_soldier_hp[di] <= 0.0:
					continue
				var d_sq: float = apos.distance_squared_to(d._sim_soldier_pos[di])
				if d_sq <= best_d_sq and d_sq <= reach_sq \
						and not GrownRock.rock_between(apos, d._sim_soldier_pos[di], rock):
					best_d_sq = d_sq
					target = di
					target_def = dj
		if target < 0:
			continue
		var atk_melee_scale: float = 1.0 if attacker.is_soldier_broken(ai) \
				else attacker.formation_melee_attack_factor()
		_strike(attacker, ai, my_prof, live_defenders[target_def], target, def_prof[target_def],
				def_mods[target_def], atk_formation_scale, atk_melee_scale)
		struck = true
		struck_out.push_back(ai)
	SimOps.add(SimOps.MELEE_CHECK, searchers * inside_count)
	return struck


## How far off, squared, a man of `attacker` can strike a man of each of `defenders`: his weapon's
## reach, or as near as the two bodies stand when they touch, whichever is longer. A horse keeps a
## man with a short blade further off than the blade is long, and he strikes the horse or its rider
## all the same once he is pressed against it (the same rule ManContact marks contact by).
static func strike_reaches_sq(attacker: Unit, defenders: Array[Unit]) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for d in defenders:
		var r: float = maxf(attacker.soldier_reach(),
				attacker.soldier_body_radius() + d.soldier_body_radius())
		out.append(r * r)
	return out


## One strike of `attacker`'s soldier `ai` on `defender`'s soldier `target`, who then waits out his
## own interval (SoldierBlowReady.threw): the seeded land and fall rolls (always both, in that
## order), the wound, the knockback impulse pair, the prone timer and the stamina drain.
## `my_prof` and `en_prof` are the two sides' combat
## profiles, `mods` is UnitCombat.order_mode_modifiers(attacker, defender), and
## `atk_formation_scale` and `atk_melee_scale` are the attacker-side wound scales resolve()
## computes.
static func _strike(attacker: Unit, ai: int, my_prof: Dictionary, defender: Unit, target: int,
		en_prof: Dictionary, mods: Vector2, atk_formation_scale: float,
		atk_melee_scale: float) -> void:
	SoldierBlowReady.threw(attacker, ai)
	var my_maxhp: float = my_prof["max_health"]
	var my_maxstam: float = my_prof["max_stamina"]
	var apos: Vector2 = attacker._sim_soldier_pos[ai]
	var en_maxhp: float = en_prof["max_health"]
	var en_maxstam: float = en_prof["max_stamina"]
	# The non-shield part of the defender's shield weight b: stance/training
	# deflection, per type, constant across the cadence. The shield's own block
	# value is read per strike through the struck soldier's shield id, so
	# b = residual + block_value -- bit-for-bit the pre-split per-type weight.
	var en_shield_residual: float = en_prof["shield_residual"]

	# Same per-soldier override on the defending side: a broken SHIELD_WALL soldier's
	# frontal melee bonus assumed its shield was still locked with its neighbours, which
	# is exactly what being surrounded breaks.
	var defender_broken: bool = defender.is_soldier_broken(target)
	var def_defense_scale: float = 1.0 if defender_broken else defender.melee_defense_factor(attacker)
	var wound_scale: float = atk_formation_scale * atk_melee_scale * def_defense_scale * mods.x / mods.y

	var dpos: Vector2 = defender._sim_soldier_pos[target]
	var axis: Vector2 = dpos - apos
	var push_dir: Vector2 = axis.normalized() if axis.length_squared() > 0.000001 else Vector2.ZERO
	# The two men's own closing speed along the strike axis -> the charge term c. A rider still
	# coming on strikes with his weight, one who has been stopped strikes a standing blow,
	# whatever the rest of his regiment is doing.
	var c: float = SoldierCombat.charge_factor(SoldierCombat.closing_speed(
			attacker._sim_body_vel[ai], defender._sim_body_vel[target], push_dir))
	# A prone defender has no active defence (phi -> 0): only its armour saves it.
	var prone_d: bool = target < defender._sim_prone.size() and defender._sim_prone[target] > 0.0
	var phi: float = 0.0 if prone_d else SoldierCombat.facing_gate(defender.facing, apos - dpos)
	var stam_a: float = attacker._sim_soldier_stamina[ai] \
			if ai < attacker._sim_soldier_stamina.size() else my_maxstam
	var stam_d: float = defender._sim_soldier_stamina[target] \
			if target < defender._sim_soldier_stamina.size() else en_maxstam
	var cond_a: float = SoldierCombat.condition(attacker._sim_soldier_hp[ai], my_maxhp) \
			* SoldierCombat.stamina_factor(stam_a, my_maxstam) * ColdWater.strength_of(attacker, ai)
	var cond_d: float = SoldierCombat.condition(defender._sim_soldier_hp[target], en_maxhp) \
			* SoldierCombat.stamina_factor(stam_d, en_maxstam) * ColdWater.strength_of(defender, target)
	# Strike-time loadout reads, through the per-soldier id arrays: the
	# attacker's weapon sets the blow's lethality and piercing nature, the struck
	# soldier's shield adds its block value to the defender's stance residual.
	var lethality_a: float = attacker.soldier_lethality(ai)
	var is_piercing: bool = attacker.soldier_is_piercing(ai)
	var shield_d: float = en_shield_residual + defender.soldier_shield_block(target)
	var p_land: float = SoldierCombat.land_chance(my_prof["skill"], en_prof["skill"], shield_d, phi, c, cond_a, cond_d)
	# One seeded draw per striking attacker, in id order, after the target is fixed.
	var landed: bool = Replay.rng.randf() < p_land
	# Knockback is the enemy collision response (no separation pass): every in-reach strike
	# imparts a momentum impulse away from the attacker -- a clean landing transmits full
	# momentum (eta 1), a turned-aside blow a fraction (ETA_DEFENDED), and a heavier body
	# (high mass) is shoved less. So a charging horse throws foot back hard while shrugging
	# off shoves, and a blocked spear wall still pushes a stalled enemy back. The body holds
	# the push, then decelerates and returns to its slot under bounded arrival force.
	# Velocity only -- never a position snap.
	var eta: float = 1.0 if landed else SoldierCombat.ETA_DEFENDED
	# Knockback focus (UnitCombat.KNOCKBACK_FOCUS_DAMAGE_MULT's counterpart): a much
	# bigger impulse in exchange for the attack_mult penalty already folded into
	# wound_scale above. Boosting the raw impulse (rather than only the capped speed
	# below) also raises the prone_chance draw further down, so "higher intensity" and
	# "higher probability" both fall out of this one multiplier.
	var kb_focus: bool = attacker.order_mode == Unit.ORDER_KNOCKBACK_FOCUS
	var impulse_mult: float = SoldierCombat.KNOCKBACK_FOCUS_IMPULSE_MULT if kb_focus else 1.0
	# Footing (docs/combat-model.md "friction-anchored pivot"): each man's push and hold are
	# bounded by how well his own ground grips his feet, so a man in bog shoves weakly and
	# is shoved off his feet easily. 1.0 on firm ground leaves every product unchanged.
	var friction_a: float = GroundField.foot_friction_at(attacker._sim_soldier_pos[ai]) \
			* WaterUnderfoot.grip_of(attacker, attacker._sim_soldier_pos[ai])
	var friction_d: float = GroundField.foot_friction_at(defender._sim_soldier_pos[target]) \
			* WaterUnderfoot.grip_of(defender, defender._sim_soldier_pos[target])
	var impulse_mag: float = SoldierCombat.knockback_impulse(
			lethality_a, c, en_prof["mass"], eta, impulse_mult, is_piercing) * friction_a
	# Bracing: a front-facing, set, deep file resists a shove with the whole column's
	# footing (docs/combat-model.md "Bracing"). Walk the target's file rearward (phi > 0 only:
	# a flank/rear blow gets no buttress), stopping at the first dead/missing rank. A
	# sub-capacity shove dies on the depth; only the surplus moves the front man. The depth
	# sum also raises the prone threshold so a set phalanx is harder to fell.
	var file_braces: PackedFloat32Array
	if phi > 0.0:
		# The defender's CURRENT grid file count (formation_files), not the wide-line
		# frontage() -- a SQUARE defender's file-stride must match the square grid its
		# soldiers are actually laid out on, or this walks the wrong rank_idx sequence.
		var frontage: int = defender.formation_files(defender._sim_soldier_pos.size())
		var n_def: int = defender._sim_soldier_pos.size()
		var br: float = defender.soldier_brace()
		var rank_idx: int = target
		while rank_idx < n_def:
			if defender._sim_soldier_hp[rank_idx] <= 0.0:
				break
			file_braces.append(br)
			rank_idx += frontage
	var brace_d: float = SoldierCombat.brace_depth(file_braces)
	# Weapon-differentiated ceiling (docs/combat-model.md "Bracing"): a grounded spear/pike
	# resists via an independent leveraged strut, so it absorbs more than a shield-only
	# soldier's friction/mass-stacking alone -- see SoldierCombat.brace_capacity_for_type.
	var j_cap: float = SoldierCombat.brace_capacity_for_type(
			defender.is_cavalry, defender.anti_cavalry, defender.is_ranged)
	var cap: float = j_cap * brace_d * friction_d   # avoids a second walk of file_braces via brace_capacity()
	var received: float = maxf(0.0, impulse_mag - cap)
	# Knockback focus's own per-order push-distance parameter (Unit.
	# knockback_push_indefinite): "just clear the line" (the default) caps the shoved
	# body's speed so it coasts roughly past both blocks' combined front depth before
	# SoldierBodies.BODY_ACCEL_FLOOR's arrival recovery reins it back in -- floored at
	# KNOCKBACK_SPEED_MAX (SoldierCombat.knockback_focus_clear_line_cap) so a strong/
	# charging hit is never shoved LESS far by this default variant than a plain
	# attack already would be; "indefinite" uses a much higher fixed cap instead, so
	# the shove clearly outruns that. Only the struck DEFENDER's cap changes -- the
	# attacker's own recoil below keeps the ordinary KNOCKBACK_SPEED_MAX default,
	# since the push-distance parameter is about how far the struck body travels,
	# not the striker's own stagger.
	var defender_speed_cap: float = SoldierCombat.KNOCKBACK_SPEED_MAX
	if kb_focus:
		if attacker.knockback_push_indefinite:
			defender_speed_cap = SoldierCombat.KNOCKBACK_FOCUS_INDEFINITE_SPEED_CAP
		else:
			# A shove's length, not a centre-to-centre range, so it keeps the capped
			# _front_depth() sum and no MeleeFrontLine.floor_from: the struck man
			# stands in the front rank, and clearing the line is a few ranks' travel for
			# him however far apart the two block centres are held.
			var clear_dist: float = attacker._front_depth() + defender._front_depth()
			defender_speed_cap = SoldierCombat.knockback_focus_clear_line_cap(
					clear_dist, SoldierBodies.BODY_ACCEL_FLOOR)
	# Pre-strike defender motion status (read before this blow's velocity mutations).
	var defender_speed_sq: float = defender._sim_body_vel[target].length_squared()
	var is_moving: bool = defender_speed_sq > SoldierCombat.STATIC_FRICTION_VELOCITY_GATE * SoldierCombat.STATIC_FRICTION_VELOCITY_GATE
	# Newton's laws collision (bidirectional impulses): both attacker and defender
	# exchange momentum. The impulse is split inversely by effective mass (which
	# includes bracing). Bracing gates the DEFENDER's forward motion (via `cap`
	# above), but does NOT reduce the attacker's recoil -- a braced defender still
	# pushes back with full force. Lighter units recoil harder; heavier units shrug
	# off shoves. See SoldierCollision.bidirectional_impulse.
	if impulse_mag > 0.0:
		var attacker_brace: float = attacker.soldier_brace()
		var impulses: Array = SoldierCollision.bidirectional_impulse(
			impulse_mag,
			push_dir,
			my_prof["mass"],
			attacker_brace,
			en_prof["mass"],
			brace_d
		)
		var impulse_attacker: Vector2 = impulses[0]
		var impulse_defender: Vector2 = impulses[1]
		# Apply recoil to attacker (always, even if bracing absorbs the defender's motion).
		if impulse_attacker.length_squared() > 0.0001:
			attacker._sim_body_vel[ai] = SoldierCombat.capped_knockback_velocity(
				attacker._sim_body_vel[ai], impulse_attacker)
		# Torque vs. translation partition (docs/combat-model.md "Coupling the slide and the fall:
		# a friction-anchored pivot"):
		# A defender's footing anchors the impulse up to J_anchor (mass & bracing scaled).
		# The anchored share J_rot turns into tipping torque; only the surplus J_trans breaks
		# the footing loose to translate/shove the body.
		var j_trans: float = SoldierCombat.translational_impulse(
				received, en_prof["mass"], brace_d, is_moving, friction_d)
		if j_trans > 0.0:
			var braced_impulse_defender: Vector2 = SoldierCollision.braced_defender_impulse(
					impulse_defender, j_trans, impulse_mag)
			defender._sim_body_vel[target] = SoldierCombat.capped_knockback_velocity(
					defender._sim_body_vel[target], braced_impulse_defender, defender_speed_cap)
	# Accumulate under a clamp: impulses from every attacker shoving this body this
	# cadence accumulate in its velocity, and each application clamps the summed result
	# (SoldierCombat.capped_knockback_velocity) -- a pile-on in an intermixed press
	# knocks a man back body-lengths, never launches him across the field.
	if landed:
		defender._sim_soldier_hp[target] -= \
				SoldierCombat.wound(lethality_a, c, en_prof["armour"], cond_a, is_piercing) * wound_scale
	# Going prone: a big enough impulse delivers tipping torque that fells the defender
	# (docs/combat-model.md "Going prone and getting up" and "Coupling the slide and the fall").
	# The fall roll is a second seeded draw per striking attacker, ALWAYS drawn (after the
	# land roll, in id order) so the draw count per in-reach strike is fixed -- the size guard
	# gates only the assignment, never the draw, so an out-of-sync array can't silently shift
	# the RNG stream. A felled body loses active defence and can't strike until it rises; a
	# fresh blow on a downed man refreshes the timer, keeping him down under assault.
	var fall_roll: float = Replay.rng.randf()
	if target < defender._sim_prone.size() \
			and fall_roll < SoldierCombat.prone_chance(
				impulse_mag, en_prof["mass"], brace_d, is_moving, friction_d):
		defender._sim_prone[target] = SoldierCombat.PRONE_RISE_TIME
	# Stamina drain: attacker pays KAPPA_A per strike thrown; defender pays KAPPA_D
	# scaled by how much of the blow it had to meet (phi*(1+c) -- zero for prone/flanked).
	if ai < attacker._sim_soldier_stamina.size():
		attacker._sim_soldier_stamina[ai] = maxf(0.0,
			attacker._sim_soldier_stamina[ai] - SoldierCombat.KAPPA_A)
	if target < defender._sim_soldier_stamina.size():
		defender._sim_soldier_stamina[target] = maxf(0.0,
			defender._sim_soldier_stamina[target]
				- SoldierCombat.KAPPA_D * phi * (1.0 + maxf(0.0, c)))


## Remove `unit`'s soldiers whose health has reached 0: compact them out of the
## per-soldier arrays (so the formation re-packs around the survivors), drop the
## regiment count to match, and route the deaths through the unit's shared casualty
## handler for morale, rout/death, and the cosmetic fallen markers. `killer` is the
## attacking regiment (morale/fallen direction). `morale_flank` scales the morale hit:
## the melee path leaves it 1.0 (facing is already in the strike rolls), while a ranged
## volley passes its regiment-level flank so a shot into the rear routs harder — matching
## the regiment-formula path. Deterministic — no RNG; walks high-to-low so a removal
## never shifts an index still to be checked. Captures each dying soldier's own live
## `_sim_soldier_pos` before it's spliced out, so the cosmetic Fallen heap drops one mark
## at each man's REAL position — not an averaged point, and not the unit's idealized
## formation-slot geometry, which can have already scattered away from the live bodies
## mid-melee.
static func reap(unit: Unit, killer: Unit, morale_flank: float = 1.0) -> void:
	SoldierKeepingGuide.pass_on(unit)   # a fallen guide's role, before the arrays close up
	var dead: int = 0
	var dead_positions := PackedVector2Array()
	var dead_indices := PackedInt32Array()
	var count_before: int = unit._sim_soldier_pos.size()
	# Where each man's place lay, for a block at grips that has lost a man (SteppingUp).
	var places := PackedVector2Array()
	# And the middle of the front rank of a block shot at from out of reach: the men behind step up to
	# it, and with a rank fewer the block's own middle lies nearer the front.
	var front := Vector2.INF
	if SteppingUp.has_fallen(unit):
		if unit.stands_on_its_men_at_grips():
			places = SteppingUp.places(unit, count_before)
		elif SteppingUp.goes_by_its_block(unit):
			places = SteppingUp.places(unit, count_before)
			front = SteppingUp.front_line(unit, count_before)
	# An array shorter than the men holds nothing yet for those a reinforcement has just added at the
	# end, so each is closed up over a dead man wherever it does hold something for him.
	for i in range(unit._sim_soldier_hp.size() - 1, -1, -1):
		if unit._sim_soldier_hp[i] <= 0.0:
			dead_indices.push_back(i)
			dead_positions.push_back(unit._sim_soldier_pos[i])
			unit._sim_soldier_pos.remove_at(i)
			unit._sim_body_vel.remove_at(i)
			if i < unit._sim_flight_dir.size():
				unit._sim_flight_dir.remove_at(i)   # each survivor keeps his own chosen way
			if i < unit._sim_rally_post.size():
				unit._sim_rally_post.remove_at(i)   # and the post he held as the unit broke
			if i < unit._sim_is_cornered.size():
				unit._sim_is_cornered.remove_at(i)   # and whether he was cornered when he chose it
			if i < unit._sim_flight_own.size():
				unit._sim_flight_own.remove_at(i)   # and what he made up his mind to as he broke
			if i < unit._sim_touching_foe.size():
				unit._sim_touching_foe.remove_at(i)   # and whether he touched a foe this tick
				if unit._touch_look != null:
					unit._touch_look.remove_at(i)   # and where he stood when that was filed
			if i < unit._sim_chase_dir.size():
				unit._sim_chase_dir.remove_at(i)   # and each rider's way
			if i < unit._sim_chase_seen.size():
				unit._sim_chase_seen.remove_at(i)   # and where he last saw his man
			if i < unit._sim_riding_back.size():
				unit._sim_riding_back.remove_at(i)   # and whether he rides back from a chase
			if i < unit._sim_rounds.size():
				unit._sim_rounds.remove_at(i)   # and the corner he goes round on his way
			if i < unit._sim_pulling_up.size():
				unit._sim_pulling_up.remove_at(i)   # and whether he still pulls up
			# This tick's push-back and step wrote the next four, which the next tick's men read
			# (NeighboursTrade whom each felt). MarchHeld reads them too, but only once where each
			# man stood when he stepped (Unit._pos_at_step), which the reap leaves as it was, is
			# one to a man again: not before the men step again.
			if i < unit._sim_compression.size():
				unit._sim_compression.remove_at(i)   # and the force on him this tick
			if i < unit._sim_held_fast.size():
				unit._sim_held_fast.remove_at(i)   # and whether he was held fast
			if i < unit._sim_felt.size():
				PushBackFelt.forget(unit, i)   # and who he felt, his comrades renumbered
			if i < unit._sim_to_place.size():
				unit._sim_to_place.remove_at(i)   # and his way to his place
			SoldierFightingMen.forget_man(unit, i)   # and who fought last tick, or this frame
			GeneralInRanks.reaped(unit, i)   # and which of them is the general
			unit._sim_soldier_hp.remove_at(i)
			if i < unit._sim_steer.size():
				unit._sim_steer.remove_at(i)   # keep the steering array index-aligned
			if i < unit._sim_prone.size():
				unit._sim_prone.remove_at(i)   # and the prone timer
			if i < unit._sim_attack_cd.size():
				unit._sim_attack_cd.remove_at(i)   # and his wait after his last blow
			if i < unit._sim_shut_out.size():
				unit._sim_shut_out.remove_at(i)   # and how long he has found his place taken
			if i < unit._sim_soldier_stamina.size():
				unit._sim_soldier_stamina.remove_at(i)   # and the stamina pool
			if i < unit._sim_soldier_cold.size():
				unit._sim_soldier_cold.remove_at(i)   # and how cold he is
			if i < unit._sim_soldier_weapon_id.size():
				unit._sim_soldier_weapon_id.remove_at(i)   # and the loadout type ids
			if i < unit._sim_soldier_shield_id.size():
				unit._sim_soldier_shield_id.remove_at(i)
			if i < unit._sim_soldier_shield_hold_angle.size():
				unit._sim_soldier_shield_hold_angle.remove_at(i)   # and the hold-angle state
			# A man who led a column (Unit._sim_soldier_role) hands the lead to the man who closes up into
			# his place in his file, read once the file has closed up below.
			var fallen_role: int = UnitFormation.SoldierRole.NONE
			if i < unit._sim_soldier_role.size():
				fallen_role = unit._sim_soldier_role[i]
				unit._sim_soldier_role.remove_at(i)
			if i < unit._sim_soldier_fell_back.size():
				unit._sim_soldier_fell_back.remove_at(i)   # and whether his file had fallen back
			if i < unit._explicatio_following.size():
				unit._explicatio_following.remove_at(i)   # and whether he had taken his place
			if i < unit._explicatio_released.size():
				unit._explicatio_released.remove_at(i)   # whether he had stepped out of his file
			if i < unit._explicatio_waited.size():
				unit._explicatio_waited.remove_at(i)   # and whether he waited in it
			if i < unit._explicatio_start.size():
				unit._explicatio_start.remove_at(i)   # and where he stood when the drill began
			if i < unit._explicatio_seen_at.size():
				unit._explicatio_seen_at.remove_at(i)   # and where he was seen last tick
			if i < unit._explicatio_touched.size():
				unit._explicatio_touched.remove_at(i)   # and whether another regiment touched him
			if i < unit._explicatio_word_passed.size():
				unit._explicatio_word_passed.remove_at(i)   # and whether he had passed the word back
			if i < unit._duplicatio_returning.size():
				unit._duplicatio_returning.remove_at(i)   # and whether he went up an interval
			if unit._exelismos.has("at") and i < unit._exelismos["at"].size():
				unit._exelismos["at"].remove_at(i)   # and what he was at in a countermarch
			if i < unit._sim_soldier_facing.size():
				unit._sim_soldier_facing.remove_at(i)   # and the way he faces
			if i < unit._sim_body_facing.size():
				unit._sim_body_facing.remove_at(i)   # and how far his body has come round to it
			if i < unit._sim_pressed.size():
				unit._sim_pressed.remove_at(i)   # and the press he felt from the man he dresses on
			if i < unit._sim_soldier_file.size():
				var fallen_file: int = unit._sim_soldier_file[i]
				var fallen_rank: int = unit._sim_soldier_rank[i] \
						if i < unit._sim_soldier_rank.size() else -1
				# Keep file_major_reform's persistent file assignment index-aligned: trimming
				# at the dead soldier's own index (not recomputing) is what makes a casualty
				# preserve every OTHER survivor's file identity -- see Unit._ensure_file_assignment.
				# The rank half closes up over the gap the dead man leaves, so his own file's
				# survivors step forward and no other file moves -- and it goes FIRST, while
				# _sim_soldier_file still holds his entry to say which file that was.
				unit._sim_soldier_rank = UnitFormation.drop_rank_assignment(
						unit._sim_soldier_rank, unit._sim_soldier_file, i)
				unit._sim_soldier_file.remove_at(i)
				unit.note_file_assignment_changed(DealUnderWay.Then.SAME)
				if unit._deal_under_way != null:
					unit._deal_under_way.men.remove_at(i)   # the deal under way goes on without him
				if fallen_role != UnitFormation.SoldierRole.NONE \
						and unit._sim_soldier_role.size() == unit._sim_soldier_file.size():
					var heir: int = UnitFormation.successor_in_file(unit._sim_soldier_file,
							unit._sim_soldier_rank, fallen_file, fallen_rank, i)
					if heir >= 0:
						unit._sim_soldier_role[heir] = fallen_role
			if i < unit._sim_soldier_broken.size():
				unit._sim_soldier_broken.remove_at(i)   # and the encirclement-broken flag
			if i < unit._couple_transit.size():
				# And a hold-ground re-square's walker flags, so a casualty mid re-square keeps
				# every other walker out of the anchor coupling instead of dropping them all.
				unit._couple_transit.remove_at(i)
			if i < unit._off_his_place.size():
				unit._off_his_place.remove_at(i)   # likewise the men off their places in the fight
			if i < unit._turn_start_slots.size():
				# And the slot a turn in progress captured for him (Unit.turn_start_slots), so
				# the survivors are still measured against the grid they stand on.
				unit._turn_start_slots.remove_at(i)
			dead += 1
	if dead == 0:
		return
	# The row-major pairing closes up over all of this cadence's dead at once, after the trims
	# above: the men behind each in his file step up, rather than every later cell stepping one
	# on, which in a row-major grid sends a rank's first man to the far end of the rank ahead.
	# It holds the identity layout first when no pairing is held (see Unit.close_up_row_slots).
	# The square pairing closes up the same way, its grid being row-major too, so the survivors
	# keep their cells instead of the whole square re-pairing mid-fight
	# (see Unit.close_up_square_slots).
	unit.close_up_row_slots(dead_indices, count_before)
	unit.close_up_square_slots(dead_indices, count_before)
	unit.soldiers = maxi(0, unit.soldiers - dead)
	if not places.is_empty() and unit.soldiers > 0:
		if front != Vector2.INF:
			unit.position += front - SteppingUp.front_line(unit, unit.soldiers)
		SteppingUp.note(unit, places, dead_indices, unit._reform_timeout())
	UnitCombat.register_casualties(unit, dead, killer, morale_flank, dead_positions)


## Living soldier indices of `unit`, in array order. Used as the melee HIT candidate
## set so a blow can land on whoever is actually in reach, not only the facing-front
## engaged selection (see resolve()'s defender loop). Deterministic -- walks the
## current `_sim_soldier_hp` snapshot, no RNG.
static func _living_soldier_indices(unit: Unit) -> PackedInt32Array:
	var out := PackedInt32Array()
	var n: int = mini(unit._sim_soldier_pos.size(), unit._sim_soldier_hp.size())
	for i in range(n):
		if unit._sim_soldier_hp[i] > 0.0:
			out.append(i)
	return out


## Apply a ranged volley's `casualties` to `target` at the individual level: the men
## nearest `origin` (the launch point the arrows came from — the exposed rank they reach
## first) fall, tie-broken by soldier index for a stable order, then `reap` compacts them and
## drives morale/rout. `killer` is the shooting regiment (morale/fallen direction); it may be
## null if the shooter died while the volley was in flight. `origin` is parent-local — the
## same frame `_sim_soldier_pos` and `flank_multiplier` use, NOT global_position — so a caller
## passes the shooter's `.position` (or a projectile's launch position). `casualties` is the
## same count the regiment formula would remove (flank already folded in by the caller), so
## the volley's lethality and morale hit are unchanged — only *which* soldiers die (geometric,
## near-side) and the body compaction differ. Deterministic: reads positions + index, no RNG.
static func apply_ranged_casualties(target: Unit, origin: Vector2, killer: Unit, casualties: int, morale_flank: float) -> void:
	if casualties <= 0 or target._sim_soldier_hp.is_empty():
		return
	for idx in ranged_victims(target, origin, casualties):
		target._sim_soldier_hp[idx] = 0.0
	reap(target, killer, morale_flank)


## The men a volley from `origin` reaches first: up to `count` living soldier indices of
## `target`, nearest the launch point, tie-broken by index so the order is total and
## deterministic. Shared by the whole-volley path above and the per-arrow projectile path
## (ProjectileField), which tests each of these men's own shield before deciding whether he
## actually falls -- so both paths pick the same exposed rank and only the shield gate
## differs. Reads positions and index only; no RNG.
static func ranged_victims(target: Unit, origin: Vector2, count: int) -> Array[int]:
	var living: Array[int] = []
	if count <= 0:
		return living
	for i in range(target._sim_soldier_hp.size()):
		if target._sim_soldier_hp[i] > 0.0:
			living.append(i)
	living.sort_custom(SoldierMelee._nearest_to.bind(origin, target))
	living.resize(mini(count, living.size()))
	return living


## Strict-weak ordering for apply_ranged_casualties: nearer the origin first, ties broken
## by soldier index so the sort is total (Godot's sort_custom isn't stable) and deterministic.
static func _nearest_to(a: int, b: int, origin: Vector2, unit: Unit) -> bool:
	var da: float = origin.distance_squared_to(unit._sim_soldier_pos[a])
	var db: float = origin.distance_squared_to(unit._sim_soldier_pos[b])
	if da == db:
		return a < b
	return da < db
