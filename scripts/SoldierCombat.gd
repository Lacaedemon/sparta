class_name SoldierCombat
## The probabilistic per-soldier combat MATH from docs/combat-model.md, as pure,
## deterministic, unit-testable functions. Extracted from Unit.gd so the model lives
## in one focused place: the per-type profile, the charge term, the facing gate, the
## opposed land contest, and the wound. Every function maps to an equation in the
## design note, so the two can be checked against each other. No state, no RNG, no
## node — callers (Unit's melee path) draw the random number and apply the result.
##
## Condition factors q(h), g(sigma) (health x stamina) enter through the cond_a /
## cond_d parameters; callers pass 1 where a factor isn't modelled yet.

const WorldScaleRef = preload("res://scripts/WorldScale.gd")

# Land contest (opposed roll): p_land = clip(L(beta*(A - D)), p_min, p_max), where
#   A = s_A * cond_A + mu * c                  (attacker offence + charge-to-hit)
#   D = phi_D * (s_D + lambda * b_D * s_D) * cond_D  (defender active defence, facing-gated)
# and L is the logistic. See docs/combat-model.md "The land contest".
const HIT_SHARPNESS: float = 3.0          # beta: how sharply the skill gap swings the odds
const CHARGE_HIT_WEIGHT: float = 0.5      # mu: closing speed's weight in the attack
const SHIELD_DEFENSE_WEIGHT: float = 0.6  # lambda: shield's weight in active defence
const LAND_MIN: float = 0.05              # p_min: a blow is never impossible
const LAND_MAX: float = 0.95              # p_max: a blow is never automatic

# Wound: delta_h = D0 * lethality_A * (1 + c) * (1 - armour_D) * cond_A. D0 is the
# base damage scale — the wound a baseline weapon (lethality = 1) deals to an
# unarmoured, standing target. See docs/combat-model.md "Wound".
const DAMAGE_SCALE: float = 34.0

# Reference gallop speed (world units/sec) the charge term normalises against, so
# c ~ 1 at a full charge. Mirrors Unit.CHARGE_REFERENCE_SPEED (the regiment-level
# charge), kept here too so the per-soldier model is self-contained.
const CHARGE_REFERENCE_SPEED: float = 8.5 * WorldScaleRef.WU_PER_M

# Floor of the health condition factor q(h): a near-dead soldier still fights, at this
# fraction of full effectiveness. q scales both offence and active defence.
const COND_HEALTH_FLOOR: float = 0.5

# Piercing vs non-piercing hits (docs/combat-model.md "Piercing vs. non-piercing melee hits"):
# Piercing weapons (spears, lances, daggers, pilums) concentrate impact force on a narrow point,
# penetrating armour (PIERCING_ARMOR_PENETRATION) while transmitting minimal whole-body shove
# (PIERCING_IMPULSE_MULT). Non-piercing weapons (swords, spathas, axes, maces) deliver a full
# mix of knockback and standard-armour damage.
const PIERCING_IMPULSE_MULT: float = 0.35
const PIERCING_ARMOR_PENETRATION: float = 0.25

# Knockback impulse (docs/combat-model.md "Knockback impulse"):
#   J = KNOCKBACK_IMPULSE_SCALE * lethality_A * (1 + c) * eta / m_D
# the velocity (world units/sec) added to the struck body along the strike axis. Scaled by
# the blow's force (lethality, and the charge term 1+c) and INVERSELY by the defender's mass
# -- a heavy horse is shoved less than a light archer. eta is the fraction of momentum
# transmitted: 1 for a clean landing, ETA_DEFENDED for a turned-aside blow (a blocked blow
# draws no blood but still shoves -- a spear wall pushes a stalled enemy back). J0 / eta_def
# are tuned to the prior flat knockback feel at baseline (lethality 1, c 0, mass 1: landed
# ~40, defended ~14), so the lines still settle at body contact; mass + charge now scale it.
const KNOCKBACK_IMPULSE_SCALE: float = 40.0   # J0
const ETA_DEFENDED: float = 0.35              # eta for a defended (not landed) blow

# Ceiling on the speed knockback can drive a body to (world units/sec). Impulses within a
# melee cadence SUM -- in an intermixed press several attackers commonly shove the same
# body -- and the summed result is clamped, so a pile-on shoves a man hard but can never
# launch him across the field. 1.5x the baseline landed impulse J0: one clean blow plus
# some pile-on. Under the bounded arrival recovery (SoldierBodies.BODY_ACCEL_FLOOR,
# 30 wu/s^2) a body at this ceiling coasts at most v^2 / (2 a) = 60 wu (3 m) before the
# recovery halts it -- a shove of body-lengths, never a flight. The UNCAPPED impulse still
# drives the prone roll, so a monster hit's felling power is unchanged; only the velocity
# the body carries away is bounded.
const KNOCKBACK_SPEED_MAX: float = 3.0 * WorldScaleRef.WU_PER_M

# Knockback focus (UnitCombat.KNOCKBACK_FOCUS_DAMAGE_MULT's counterpart): the stance trades
# damage for a much bigger, more probable shove. Scales the raw impulse BEFORE the speed cap
# (knockback_impulse's impulse_mult) -- feeding a bigger number into the same prone_chance
# check below raises knockdown probability too, so one multiplier drives both "higher
# intensity" and "higher probability" without a second knob. 2.5x: enough to reliably clear
# the KNOCKBACK_FOCUS_INDEFINITE_SPEED_CAP threshold below on a solid landed hit, not so much
# that a single glancing (defended) blow already maxes out every cap.
const KNOCKBACK_FOCUS_IMPULSE_MULT: float = 2.5

# Knockback focus's "indefinite" push-distance variant (Unit.knockback_push_indefinite):
# not physically endless under this engine's bounded-recovery body controller (nothing is,
# see KNOCKBACK_SPEED_MAX's own comment above), but far enough past the normal ceiling that
# SoldierBodies.BODY_ACCEL_FLOOR's arrival recovery takes several times longer to arrest it,
# so the shove clearly outruns the "just clear the line" variant's clear_line_speed_cap.
# 3.3x KNOCKBACK_SPEED_MAX (so ~11x the coast distance, since distance scales with v^2).
const KNOCKBACK_FOCUS_INDEFINITE_SPEED_CAP: float = 10.0 * WorldScaleRef.WU_PER_M

# Going prone (docs/combat-model.md "Going prone and getting up" and "Coupling the slide and the fall"):
# a knockback impulse J delivers torque about the defender's friction-anchored footing (J_rot).
# Toppling requires less force than sliding the feet across ground (pivot advantage Lambda ~ 0.25).
# Effective tipping torque threshold J_fall = PIVOT_ADVANTAGE * PRONE_FALL_THRESHOLD * m_eff.
# Prone chance scales with surplus impulse over the mass- and bracing-raised threshold:
#   p_prone = clip((J - J_fall) / (J_scale * m_eff), 0, p_prone_max)
# A felled soldier loses active defence, can't strike, and rises after PRONE_RISE_TIME.
const PRONE_FALL_THRESHOLD: float = 55.0   # J_fall base scale
const PRONE_SCALE: float = 180.0           # J_scale: how fast the fall chance climbs with surplus impulse
const PRONE_CHANCE_MAX: float = 0.6        # p_prone_max: no single blow is a sure knockdown
const PRONE_RISE_TIME: float = 1.2         # T_up (seconds) a felled soldier needs to stand; measured, see the doc

# Pivot advantage (docs/combat-model.md "Coupling the slide and the fall"): ratio of tipping
# force to sliding force (Lambda = d_b / (mu_s * z_b)). For an upright fighting stance,
# toppling requires roughly a fourth of the force needed to slide the feet (Lambda ~ 0.25).
const PIVOT_ADVANTAGE: float = 0.25

# Kinetic-to-static anchoring capacity ratio (kappa): a moving soldier's footing is less secure
# than a stationary stance, so J_anchor reduces to kappa * J_anchor_static.
const KINETIC_ANCHOR_RATIO: float = 0.8


## The baseline body mass (kilograms) the sim's relative contact-mass scalar of 1.0
## represents: the heavy-foot soldier's own body_mass_kg (infantry and spearmen both
## weigh in at this figure). Chosen as the baseline specifically so the two heavy-foot
## types keep their relative mass at exactly 1.0 by construction -- traceable to a real,
## already-defined body_mass_kg below, not an invented magic number.
const CONTACT_MASS_BASELINE_KG: float = 80.0


## The sim's relative contact-mass scalar for a real mass in kilograms: a simple ratio
## against CONTACT_MASS_BASELINE_KG. Pure and static; the single source every relative
## "mass" figure in a combat profile derives from, replacing what used to be a set of
## separately-tuned relative constants living alongside (and able to drift from) the
## real kg data. Because it is linear, relative_mass_from_kg(a) + relative_mass_from_kg(b)
## == relative_mass_from_kg(a + b) -- summing two components' relative masses (a rider's
## body plus its mount) is equivalent to deriving the relative mass of their combined
## real weight.
static func relative_mass_from_kg(mass_kg: float) -> float:
	return mass_kg / CONTACT_MASS_BASELINE_KG


## Per-type combat profile (docs/combat-model.md "Soldier attributes"): skill is the
## unit's training; the health/stamina pools are per type. Weapon lethality and the
## shield's own block value live on the interned types (LoadoutRegistry) and are
## read at strike time through the per-soldier id arrays.
## shield_residual is the non-shield remainder of the defensive shield weight b —
## stance and training deflection a soldier keeps with no shield in hand (the
## spearman's braced anti-cavalry footing, the archer's unshielded dodge) — and the
## land contest composes b = shield_residual + Shield.block_value, bit-for-bit the
## pre-split per-type weight. Pure and static so it is testable without a live node.
##
## armour and mass now come from the typed loadout when ids are given: a registered
## Armor's protection replaces the row's legacy armour scalar, and mass is always the
## relative_mass_from_kg of the soldier's own body_mass_kg, plus (when a registered
## Mount resolves) the relative_mass_from_kg of the mount's own real mass_kg -- so a
## mounted cavalryman's contact mass is a real ~525 kg rider+horse relative to the
## 80 kg foot-soldier baseline, not a separately-tuned scalar. An unknown armor id
## keeps the legacy armour row value; an unknown/absent mount id (MOUNT_NONE resolves
## to a real, zero-mass, zero-contribution type, so this only bites a raw call with no
## id at all) leaves mass at the bare body-only figure. Registry lookups are interned
## dictionary reads (no allocation, no RNG), so this stays replay-safe.
static func profile_for(p_is_cavalry: bool, p_anti_cavalry: bool, p_is_ranged: bool, p_training: float,
		p_armor_id: int = 0, p_mount_id: int = 0) -> Dictionary:
	var skill: float = clampf(p_training, 0.0, 1.0)
	var prof: Dictionary
	var body_mass_kg: float
	# body_mass_kg is the soldier's own real body mass in kilograms — the absolute
	# figure the HUD reports, per the units convention, AND the single source of
	# truth the relative "mass" contact scalar below is derived from.
	if p_is_cavalry:
		prof = {"skill": skill, "armour": 0.40, "shield_residual": 0.0, "max_health": 140.0, "max_stamina": 120.0}
		body_mass_kg = 75.0
	elif p_anti_cavalry:
		prof = {"skill": skill, "armour": 0.35, "shield_residual": 0.05, "max_health": 100.0, "max_stamina": 100.0}
		body_mass_kg = 80.0
	elif p_is_ranged:
		prof = {"skill": skill, "armour": 0.10, "shield_residual": 0.05, "max_health": 80.0, "max_stamina": 90.0}
		body_mass_kg = 70.0
	else:
		prof = {"skill": skill, "armour": 0.45, "shield_residual": 0.0, "max_health": 110.0, "max_stamina": 100.0}
		body_mass_kg = 80.0
	prof["body_mass_kg"] = body_mass_kg
	prof["mass"] = relative_mass_from_kg(body_mass_kg)
	var armor: Armor = LoadoutRegistry.armor(p_armor_id)
	if armor != null:
		prof["armour"] = armor.protection
	var mount: Mount = LoadoutRegistry.mount(p_mount_id)
	if mount != null:
		prof["mass"] = relative_mass_from_kg(body_mass_kg) + relative_mass_from_kg(mount.mass_kg)
	return prof


## How fast two men close on each other along `to_target` (unit vector, striker to struck),
## world units/sec: the striker's own speed towards the other plus the other's towards him.
## Negative when they part. The same whichever of the two strikes.
static func closing_speed(striker_vel: Vector2, struck_vel: Vector2, to_target: Vector2) -> float:
	return (striker_vel - struck_vel).dot(to_target)


## The charge factor c from a speed `closing` (world units/sec) along the strike axis:
## the relative velocity aimed at the target, clamped non-negative and normalised by
## the reference gallop. Symmetric in the pair by construction (both combatants see
## the same closing speed). See docs/combat-model.md "Closing velocity".
static func charge_factor(closing: float) -> float:
	return maxf(0.0, closing) / CHARGE_REFERENCE_SPEED


## The facing gate phi_D in [0,1]: how well the defender can bring active defence
## (parry, shield, deflect) to bear. `defender_facing` is the direction the defender
## faces; `attack_from_dir` points from the defender toward the attacker. Front blow
## -> ~1, flank -> small, back -> 0 (armour only). A degenerate (zero-length) facing
## or direction returns 1 — an undefined facing is fully met, never a free back-strike.
static func facing_gate(defender_facing: Vector2, attack_from_dir: Vector2) -> float:
	if defender_facing.length_squared() < 1e-6 or attack_from_dir.length_squared() < 1e-6:
		return 1.0
	return maxf(0.0, defender_facing.normalized().dot(attack_from_dir.normalized()))


## The land-contest probability that an attacker's strike lands: the opposed roll of
## offence (skill + charge) against facing-gated active defence (skill + skill * shield),
## squashed through the logistic and clipped to [p_min, p_max]. `cond_a`/`cond_d` are
## the attacker's/defender's condition factors q*g. See docs/combat-model.md.
static func land_chance(skill_a: float, skill_d: float, shield_d: float, phi_d: float, c: float, cond_a: float = 1.0, cond_d: float = 1.0) -> float:
	var offence: float = skill_a * cond_a + CHARGE_HIT_WEIGHT * maxf(0.0, c)
	var defence: float = phi_d * (skill_d + SHIELD_DEFENSE_WEIGHT * shield_d * skill_d) * cond_d
	var x: float = HIT_SHARPNESS * (offence - defence)
	var p: float = 1.0 / (1.0 + exp(-x))
	return clampf(p, LAND_MIN, LAND_MAX)


## The wound (health removed) from a landed blow: lethality, amplified by closing
## momentum (1 + c), blunted by the defender's armour (piercing hits partially bypass armour
## via PIERCING_ARMOR_PENETRATION), scaled by the attacker's condition. Always >= 0.
## See docs/combat-model.md "Wound".
static func wound(lethality_a: float, c: float, armour_d: float, cond_a: float = 1.0, is_piercing: bool = false) -> float:
	var effective_armour: float = armour_d * (1.0 - PIERCING_ARMOR_PENETRATION) if is_piercing else armour_d
	var armour: float = clampf(effective_armour, 0.0, 1.0)
	var cond: float = clampf(cond_a, 0.0, 1.0)
	return DAMAGE_SCALE * maxf(0.0, lethality_a) * (1.0 + maxf(0.0, c)) * (1.0 - armour) * cond


## Knockback impulse magnitude J (world units/sec along the strike axis): the blow's force
## (lethality * (1 + charge)) divided by the defender's mass, times eta (1 landed, < 1
## defended), times an optional `impulse_mult` (KNOCKBACK_FOCUS_IMPULSE_MULT for a
## knockback-focus attacker, 1.0 -- the default, unchanged behaviour -- for every other
## stance), and scaled by PIERCING_IMPULSE_MULT for piercing attacks. See docs/combat-model.md
## "Knockback impulse". Pure; never negative.
static func knockback_impulse(lethality_a: float, c: float, defender_mass: float, eta: float,
		impulse_mult: float = 1.0, is_piercing: bool = false) -> float:
	# Numerator (force * charge * eta * impulse_mult * piercing_factor) over the defender's mass.
	var piercing_factor: float = PIERCING_IMPULSE_MULT if is_piercing else 1.0
	var force: float = KNOCKBACK_IMPULSE_SCALE * maxf(0.0, lethality_a) * (1.0 + maxf(0.0, c)) \
			* maxf(0.0, eta) * maxf(0.0, impulse_mult) * piercing_factor
	return force / maxf(0.01, defender_mass)


## Apply a knockback impulse to a body's velocity, bounded (add-then-clamp): the impulse
## adds to the velocity, then the result's SPEED is clamped to `speed_cap` (KNOCKBACK_SPEED_MAX
## by default) -- or to the speed the body already carried, whichever is higher, so a blow
## never accelerates an already-faster body (a galloping horse) and repeated blows can never
## ratchet a body past the ceiling. The melee resolver calls this once per strike, so
## simultaneous strikes from several attackers accumulate and clamp cumulatively. A caller
## overrides `speed_cap` for knockback focus's per-order push-distance parameter (see
## clear_line_speed_cap / KNOCKBACK_FOCUS_INDEFINITE_SPEED_CAP); every other caller keeps the
## unchanged default. Pure; no RNG -- replay-safe.
## native/src/ copies this in C++ (native/README.md): change both together.
static func capped_knockback_velocity(vel: Vector2, impulse: Vector2,
		speed_cap: float = KNOCKBACK_SPEED_MAX) -> Vector2:
	var cap: float = maxf(vel.length(), speed_cap)
	return (vel + impulse).limit_length(cap)


## Speed cap for knockback focus's default "just clear the line" push (Unit.
## knockback_push_indefinite == false): the speed at which a body, under the bounded
## arrival recovery (`body_accel`, SoldierBodies.BODY_ACCEL_FLOOR in practice), coasts
## exactly `clear_distance` world units before the recovery arrests it -- solving the same
## v^2 = 2*a*d relationship the flat KNOCKBACK_SPEED_MAX comment above already documents for
## a caller-supplied distance instead of the fixed ~3 m every other knockback settles at.
## Pure; never negative. Kept decoupled from SoldierBodies (no direct reference) so this
## stays a plain, directly unit-testable function of its inputs, like the rest of this file.
static func clear_line_speed_cap(clear_distance: float, body_accel: float) -> float:
	return sqrt(2.0 * maxf(0.0, body_accel) * maxf(0.0, clear_distance))


## Knockback focus's default ("just clear the line") push-distance cap, floored at
## KNOCKBACK_SPEED_MAX: clear_line_speed_cap alone can fall BELOW the ordinary attack's
## cap for realistic front-depth pairings (~53.67 for the widest two-unit reach, per
## Unit._front_depth's own cap), which would otherwise let a strong/charging landed hit
## get shoved LESS far under this stance's default variant than a plain attack already
## pushes it -- the opposite of "trade damage for a much bigger push-back." The floor
## guarantees the default variant never undercuts a normal attack; clear_line_speed_cap
## still extends the coast beyond KNOCKBACK_SPEED_MAX whenever the geometry calls for
## more (a wide pairing). Pure; never negative.
static func knockback_focus_clear_line_cap(clear_distance: float, body_accel: float) -> float:
	return maxf(KNOCKBACK_SPEED_MAX, clear_line_speed_cap(clear_distance, body_accel))


## Anchoring capacity of a soldier's footing: the maximum impulse the feet can hold before
## breaking loose into translation. Scales with effective mass (mass * (1 + FRICTION_BRACING_MULTIPLIER * brace)).
## In motion, anchoring capacity is scaled by KINETIC_ANCHOR_RATIO. The feet hold only as
## well as the ground holds them: `foot_friction` is the ground's friction relative to firm
## ground (GroundField.foot_friction_at), so bog or mud lowers the anchor in proportion.
## Pure; never negative.
static func anchor_capacity(defender_mass: float, brace_d: float = 0.0, is_moving: bool = false,
		foot_friction: float = 1.0) -> float:
	var m_eff: float = effective_mass(defender_mass, brace_d)
	var base: float = STATIC_FRICTION_THRESHOLD * m_eff * maxf(0.0, foot_friction)
	return base * KINETIC_ANCHOR_RATIO if is_moving else base


## Translational surplus impulse that breaks footing loose into translation. Pure; never negative.
static func translational_impulse(impulse_j: float, defender_mass: float, brace_d: float = 0.0,
		is_moving: bool = false, foot_friction: float = 1.0) -> float:
	var anchor: float = anchor_capacity(defender_mass, brace_d, is_moving, foot_friction)
	return maxf(0.0, impulse_j - anchor)


## Partition a knockback impulse into rotational (torque about feet) and translational
## (center-of-mass slide) components (docs/combat-model.md "Coupling the slide and the fall: a friction-anchored pivot").
## The anchored share J_rot is held by the footing, generating torque that drives the prone
## roll (amplified by 1 / PIVOT_ADVANTAGE). The surplus J_trans breaks the feet loose into
## translational knockback.
## Returns [J_rot, J_trans]. Pure; replay-safe.
static func partition_impulse(impulse_j: float, defender_mass: float, brace_d: float = 0.0,
		is_moving: bool = false, foot_friction: float = 1.0) -> Array[float]:
	var anchor: float = anchor_capacity(defender_mass, brace_d, is_moving, foot_friction)
	var j_rot: float = minf(maxf(0.0, impulse_j), anchor)
	var j_trans: float = maxf(0.0, impulse_j - anchor)
	return [j_rot, j_trans]


## Probability that a knockback impulse `impulse_j` fells the defender (docs/combat-model.md
## "Going prone and getting up" and "Coupling the slide and the fall: a friction-anchored pivot"):
## A standing body's footing anchors the impulse, creating torque about the feet.
## Tipping threshold J_fall = PIVOT_ADVANTAGE * PRONE_FALL_THRESHOLD * m_eff * (KINETIC_ANCHOR_RATIO if is_moving else 1.0).
## Surplus impulse over the mass- and bracing-raised threshold scales with PRONE_SCALE * m_eff.
## Slippery ground lowers the threshold with the anchor: `foot_friction` (relative to firm
## ground) scales it the same way it scales anchor_capacity, so a man in bog goes down sooner.
## Pure; clamped to [0, PRONE_CHANCE_MAX].
static func prone_chance(impulse_j: float, defender_mass: float, brace_d: float = 0.0,
		is_moving: bool = false, foot_friction: float = 1.0) -> float:
	var m_eff: float = effective_mass(defender_mass, brace_d)
	if m_eff <= 0.0:
		return 0.0
	var motion_mult: float = KINETIC_ANCHOR_RATIO if is_moving else 1.0
	var threshold: float = PIVOT_ADVANTAGE * PRONE_FALL_THRESHOLD * m_eff * motion_mult \
			* maxf(0.0, foot_friction)
	var surplus: float = maxf(0.0, impulse_j - threshold)
	return clampf(surplus / (PRONE_SCALE * m_eff), 0.0, PRONE_CHANCE_MAX)


# Bracing (docs/combat-model.md "Bracing and the knockback chain"): a set, deep, front-facing
# file resists a shove with the whole column's footing, not one man's. The struck man's
# capacity is its own brace plus an attenuated sum of the braced ranks behind him:
#   C_i = BRACE_CAPACITY * (br_i + sum_{k>=1} ZETA^k * br_{i+k})
# A knockback below C_i is absorbed (the charge breaks on the braced depth); only the surplus
# moves the front man. The depth-brace sum also raises his prone threshold.
const ZETA: float = 0.5             # per-rank support-transmission efficiency (0 < ZETA <= 1)
const BRACE_CAPACITY: float = 50.0  # J_cap: shield/body-friction baseline (Infantry)

# Bracing capacity varies by TYPE, not just posture: a spear/pike square braces via a
# grounded, angled shaft -- an independent leveraged strut into the earth, largely
# decoupled from body friction -- so it resists far more than a shield-only soldier's
# friction/mass-stacking alone (FRICTION_BRACING_MULTIPLIER's effective-mass channel is
# shared by every type; only this ceiling differs). Mirrors profile_for's own
# is_cavalry/anti_cavalry/is_ranged branching so the two per-type tables can't drift
# apart in shape. Values are tunable, playtest-adjustable starting points.
const BRACE_CAPACITY_ANTI_CAV: float = 65.0   # J_cap: grounded, angled spear/pike shaft
const BRACE_CAPACITY_RANGED: float = 30.0     # J_cap: light, unshielded
const BRACE_CAPACITY_CAVALRY: float = 35.0    # J_cap: mounted -- a lesser case, low priority to tune


## The bracing capacity J_cap for a soldier type, mirroring profile_for's own
## is_cavalry/anti_cavalry/is_ranged branching (docs/combat-model.md "Soldier attributes").
## Pure and static, like the rest of this file's per-type dispatch.
static func brace_capacity_for_type(p_is_cavalry: bool, p_anti_cavalry: bool, p_is_ranged: bool) -> float:
	if p_is_cavalry:
		return BRACE_CAPACITY_CAVALRY
	elif p_anti_cavalry:
		return BRACE_CAPACITY_ANTI_CAV
	elif p_is_ranged:
		return BRACE_CAPACITY_RANGED
	return BRACE_CAPACITY


## Depth-buttressed brace sum down a file: file_braces[0] is the struck man's brace, [1..] the
## braced ranks directly behind him IN ORDER, truncated by the caller at the first dead/missing
## rank (the T -> 0 break for loose or unfacing men is a follow-up — per-soldier truncation is
## not yet in the melee resolver). Returns sum_k ZETA^k * br_k (the bracketed term).
static func brace_depth(file_braces: PackedFloat32Array) -> float:
	var total: float = 0.0
	var z: float = 1.0
	for br in file_braces:
		total += z * maxf(0.0, br)
		z *= ZETA
	return total


## Impulse the struck man's set file can absorb: J_cap times the depth-brace sum. `j_cap`
## defaults to the Infantry/shield baseline; callers with a known soldier type pass
## brace_capacity_for_type()'s result instead to get the weapon-differentiated ceiling.
static func brace_capacity(file_braces: PackedFloat32Array, j_cap: float = BRACE_CAPACITY) -> float:
	return j_cap * brace_depth(file_braces)


# Collision friction (Newton's laws, bidirectional impulses): When soldiers collide or
# trade strikes, both experience forces inversely proportional to mass. Bracing increases
# effective mass (inertia), making knockback harder to achieve. Ground friction (static
# vs. kinetic) resists motion: stationary units are "sticky" (high friction threshold) and
# moving units decelerate over time. See SoldierCollision.gd for the bidirectional physics.
#
# Effective mass includes bracing: m_eff = m_type * (1 + FRICTION_BRACING_MULTIPLIER * br)
# This makes a braced defender recoil less and impart more recoil to the attacker.
const FRICTION_BRACING_MULTIPLIER: float = 0.5  # bracing raises effective mass by up to 50%


## The bracing-scaled effective mass m_eff = m * (1 + FRICTION_BRACING_MULTIPLIER * br) used
## throughout SoldierCollision.gd's momentum-split math (bidirectional_impulse,
## overcomes_static_friction, enemy_contact_impulse) -- extracted here so the three call
## sites share one definition instead of repeating the formula inline. Pure; never negative.
## native/src/ copies this in C++ (native/README.md): change both together.
static func effective_mass(mass: float, brace: float) -> float:
	return maxf(0.0, mass) * (1.0 + FRICTION_BRACING_MULTIPLIER * maxf(0.0, brace))


# Collision damage: SoldierCollision.enemy_contact_impulse resolves closing velocity FULLY
# INELASTICALLY (no bounce-back), which genuinely dissipates kinetic energy every tick two
# enemy bodies are in contact -- but only a genuinely hard, fast impact converts that
# dissipation into damage; ordinary sustained pushing (the synthetic overlap-correction term,
# not real closing speed) never does. Scoped to real closing speed alone -- see
# enemy_contact_impulse's own doc comment for the overlap-vs-closing distinction.
#
# Below this speed the dissipated KE is small (two lines merely meeting, not a charge) and
# causes no damage. 0.5x CHARGE_REFERENCE_SPEED -- half of what the existing charge-bonus math
# already calls "a full charge" -- so a collision only counts as damaging once it's carrying
# real momentum, not an arbitrary unrelated number.
const COLLISION_DAMAGE_MIN_SPEED: float = 0.5 * CHARGE_REFERENCE_SPEED

# TUNED (needs playtesting): calibrated so two equal-mass, unbraced infantry soldiers meeting
# at exactly COLLISION_DAMAGE_MIN_SPEED (85 wu/s) -- one tick's worth of the velocity pipeline's
# own per-tick KNOCKBACK_SPEED_MAX cap (60 wu/s effective closing speed, since 85 exceeds the
# per-tick cap) -- take a velocity change of ~30 wu/s each, dealing ~27 damage
# (COLLISION_DAMAGE_SCALE * 30^2), comparable to one landed strike's baseline (`wound()`'s
# DAMAGE_SCALE). A harder or more prolonged impact (several ticks to fully arrest a fast
# charge, or an asymmetric mass pairing) scales up from there via collision_damage's own
# quadratic-in-velocity-change formula.
const COLLISION_DAMAGE_SCALE: float = 0.03


## Whether a pair's real closing speed clears the threshold for collision damage to apply at
## all -- gates on REAL closing speed only, never the synthetic overlap-correction term (see
## SoldierEnemyContact.accumulate's own doc comment for why). `min_speed` defaults to
## COLLISION_DAMAGE_MIN_SPEED; a caller (a test, a future balance pass) can override it --
## matching capped_knockback_velocity's own speed_cap parameter shape, per CLAUDE.md's
## caller-configurable-parameters convention. Pure.
static func is_hard_collision(closing_speed: float, min_speed: float = COLLISION_DAMAGE_MIN_SPEED) -> bool:
	return closing_speed >= min_speed


## Health lost from a soldier's ACTUAL velocity change this tick -- the fully-resolved,
## multi-pair-trimmed, per-tick-capped delta SoldierEnemyContact.accumulate's existing velocity
## pipeline already computes (`owner._sim_body_vel[slot]` before vs. after this tick's contact
## resolution), not an independently re-derived "if fully stopped from the current closing
## speed" calculation. Deliberately reuses the pipeline's own output rather than re-deriving a
## parallel formula from mass/closing-speed: the velocity pipeline already correctly caps a
## soldier's summed delta across multiple simultaneous contacts (`body_trim_scale` + the final
## safety-net clamp) and per-tick (`KNOCKBACK_SPEED_MAX`) -- collision damage inherits both
## bounds automatically this way, with no separate bookkeeping (and no separate bugs) of its
## own. Scales with the SQUARE of the velocity change (how hard the body was actually jerked --
## a deceleration-based severity measure, the same shape real crash-injury metrics use, rather
## than a literal kinetic-energy split): since a heavier/braced body already receives a SMALLER
## velocity change from the same contact (enemy_contact_impulse's own effective-mass split),
## it automatically takes less damage too -- no separate asymmetry formula needed, and no risk
## of the split direction inverting the way an independent mass-weighted split could.
## `scale` defaults to COLLISION_DAMAGE_SCALE. Pure; never negative.
static func collision_damage(delta_v: Vector2, scale: float = COLLISION_DAMAGE_SCALE) -> float:
	return maxf(0.0, scale) * delta_v.length_squared()


# Static friction: a body at rest (v < STATIC_FRICTION_VELOCITY_GATE below -- a much lower
# bar than KINETIC_FRICTION_VELOCITY_REFERENCE, which instead governs how fast the
# *continuous* kinetic-friction damping decays for an already-moving body, a separate
# concern) resists motion. An impulse below this threshold does not overcome static
# friction and leaves the body at rest; above it, the body moves. Scaled by effective mass.
const STATIC_FRICTION_THRESHOLD: float = 20.0  # impulse units; scaled per effective mass

# Below this speed a body counts as "at rest" for the static-friction gate
# (SoldierCollision.overcomes_static_friction): once past it, kinetic friction applies with
# no impulse threshold. Deliberately much lower than KINETIC_FRICTION_VELOCITY_REFERENCE
# below (jog speed) -- static/kinetic friction transitions near-zero velocity in reality,
# not at a walking pace.
const STATIC_FRICTION_VELOCITY_GATE: float = 1.0  # world units/sec

# Kinetic friction damping: a moving body decelerates due to ground friction at this
# exponential decay rate per second. Applied as v_new = v_old * (1 - k * delta).
# At v ~ jog_speed (50 u/s), ~0.13% per tick (60 Hz), i.e. ~8% per second; a flung
# soldier takes roughly 10+ sec to meaningfully decelerate (time constant 1/k ~ 12.5s).
const KINETIC_FRICTION_DAMPING: float = 0.08  # decay rate per second

# Velocity reference for kinetic friction modulation: bodies moving slower than this are
# treated as nearly-stationary and receive extra friction (damping), while bodies at or
# above this speed experience the base kinetic friction. Simulates the transition from
# static to kinetic friction regimes.
const KINETIC_FRICTION_VELOCITY_REFERENCE: float = 2.5 * WorldScaleRef.WU_PER_M  # ~jog speed

# Stationary boost: extra friction damping added to slow-moving bodies (v < v_ref).
# A body slowing from a knockback will decelerate faster than a body at sustained speed.
const KINETIC_FRICTION_STATIONARY_BOOST: float = 0.03  # added to KINETIC_FRICTION_DAMPING


## The health condition factor q(h) in [COND_HEALTH_FLOOR, 1] for a soldier at `hp`
## out of `maxhp`: a wounded soldier fights worse — q scales both its offence and its
## active defence in the land contest — so wounds compound. See docs/combat-model.md.
static func condition(hp: float, maxhp: float) -> float:
	if maxhp <= 0.0:
		return 1.0
	return COND_HEALTH_FLOOR + (1.0 - COND_HEALTH_FLOOR) * clampf(hp / maxhp, 0.0, 1.0)


# Stamina pool (docs/combat-model.md "Stamina"): every action drains stamina; rest
# restores it. Low stamina degrades both offence and active defence through g(sigma).
const COND_STAMINA_FLOOR: float = 0.4   # g(0): a spent soldier fights at 40% effectiveness
const KAPPA_A: float = 2.0              # stamina drained per strike thrown
const KAPPA_D: float = 1.5             # base stamina drained per blow met (scaled by phi*(1+c))
const KAPPA_P: float = 10.0            # stamina cost of rising from prone
# The posture table's stamina column (docs/combat-model.md "Posture"), per second of
# simulated time, keyed off the regiment's live pace by StaminaFlow: rest regenerates,
# a walk is neutral, a jog drains slowly, a sprint fast. These are the DEFAULTS behind
# Unit.stamina_rest_regen_per_s and siblings; the sim reads the unit's own fields.
const RHO_STAMINA: float = 6.0         # stamina restored per second at rest
const RHO_STAMINA_WALK: float = 0.0    # a walk neither restores nor drains
const KAPPA_JOG: float = 1.0           # stamina drained per second at a jog (a slow drain)
const KAPPA_SPRINT: float = 5.0        # stamina drained per second at a sprint (a fast drain)


## The fatigue factor g(sigma) in [COND_STAMINA_FLOOR, 1]: a spent soldier fights worse
## in both offence and active defence, so stamina drain compounds like wounds.
## See docs/combat-model.md. Pure; callers pass 1 where stamina isn't modelled.
static func stamina_factor(stamina: float, max_stamina: float) -> float:
	if max_stamina <= 0.0:
		return 1.0
	return COND_STAMINA_FLOOR + (1.0 - COND_STAMINA_FLOOR) * clampf(stamina / max_stamina, 0.0, 1.0)
