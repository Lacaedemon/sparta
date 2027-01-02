class_name SoldierBodies
## Persistent per-soldier body dynamics (phase 4), extracted from Unit.gd. Every body
## ARRIVES at its formation slot under real, bounded force — it accelerates toward the
## slot at the unit's own acceleration and decelerates to land there with ~zero velocity,
## no overshoot and no oscillation (classic "arrive" steering, not a spring). No body ever
## teleports: position only ever changes by velocity * delta. An engaged front-rank body
## knocked back by melee HOLDS the displacement, then decelerates and returns under bounded
## force — a real knockback-and-recover, not a spring rebound — and feeds its
## friendly-avoidance steering velocity forward so it drifts off a crowding friend; the
## unengaged bulk feeds the unit's march velocity forward so it tracks its moving slots
## with no lag, easing onto a reformed slot instead of snapping. A body's fully-integrated
## speed is still hard-capped near its unit's own top pace (Unit.superphysical_speed_frac *
## move_speed) no matter how far its slot has receded (a routed unit's men run on their own,
## SoldierFlightStep) -- see the final clamp at the end of the per-soldier loop in step(). That
## clamp floors at whatever speed the body already carried in, so it never suppresses a deliberately
## faster external push (a knockback) -- only the march/arrival stacking it exists to bound.
## Operates on a Unit's `_sim_soldier_pos` / `_sim_body_vel` / `_sim_steer` (the state stays on the
## unit, where the render, steering, and melee read it).
## Deterministic and order-free across soldiers, no RNG -- replay-safe like the rest of the
## soldier layer.

const WorldScaleRef = preload("res://scripts/WorldScale.gd")

# Floor on the arrival acceleration (world units/s^2). A body accelerates toward its slot
# at max(unit.accel, this) and decelerates to arrive at rest, so a body shoved off formation
# returns under a real force ramp rather than snapping. The floor keeps reform brisk even
# for a very-low-accel unit type: a ~15 u shove recovers over ~1-2 s at 30 u/s^2, not 5+.
const BODY_ACCEL_FLOOR: float = 30.0
# Below this distance (world units) a body counts as on its slot — the arrival target
# collapses to the feed-forward velocity so a settled body doesn't jitter around the slot.
# A twentieth of a pixel is far below anything the eye resolves, so a body inside this band
# is visually on its mark; it just stops steering so discrete-step rounding can't drive a
# sub-pixel oscillation around the exact point.
const ARRIVE_EPS: float = 0.05
# Guard for the `to_slot / dist` direction normalisation: below this distance the body is
# on the slot for all purposes and dividing would be numerically meaningless. Shared by the
# inside-band arrival aim and the post-step inbound clamp so they gate on the same threshold.
const MIN_DIST: float = 1e-6
# Below this body speed (px/s) the render treats a body as at rest and the unit's marks
# can skip their per-frame MultiMesh rewrite — far under what the eye resolves at 60 fps.
const REST_SPEED: float = 0.5
# How long an engaged body's assigned canonical target slot is held fixed before the
# engaged-body <-> slot PAIRING (not the underlying canonical-slot fix itself) is
# recomputed, in physics ticks (60/s). A real soldier in a formation doesn't instantly
# re-decide which gap to fill the moment a neighbor's live position jostles across the
# engaged-selection boundary; this bounds how often that re-decision happens so a body's
# steering target stays stable for a real reaction cadence instead of potentially
# relocating every tick. ~0.5s: long enough to damp per-tick jostle, short
# enough that a genuine casualty or reform still resolves within a fraction of a second
# (and a casualty forces an immediate recompute regardless -- see Unit._engaged_target_*).
const ENGAGED_TARGET_REASSIGN_TICKS: int = 30

# Multiplier on file pitch defining proximity threshold for straight-line arrival: a body
# within this radius of its own slot skips corridor routing entirely and just walks direct.
const CORRIDOR_PROXIMITY_MULT: float = 1.5
# The same proximity multiplier, but for a body whose unit is actively marching (own_slot
# is a moving point, not a fixed reform target) -- wider than CORRIDOR_PROXIMITY_MULT so a
# body catching up to a translating formation, hovering right at the plain radius from
# ordinary march wobble, doesn't repeatedly cross it and get flung into the full
# flank-and-rear detour (a formation's-width away) each time, right as it was about to
# land. See _corridor_to_slot's own doc comment for the failure this was measured against.
# A stationary reform (drill/frontage-fold, _approach_velocity zero) keeps the plain,
# narrower radius, so a genuine casualty-thinned or frontage-fold reform still corridors
# around its own formation's interior exactly as before. A march that turns keeps this
# wider band too, whatever the block's depth -- see advance_march_target_frac's doc comment,
# which also covers how a block setting off blends the two (arrival_target) and why one that
# stops switches straight back to the narrow band.
const MARCHING_CORRIDOR_PROXIMITY_MULT: float = 4.5
# Default for Unit.march_target_stop_grace_ticks: how many counted body steps a march may
# stand still before the ramp of its bodies' arrival target (advance_march_target_frac)
# starts again from nothing. Unit._march_stopped_ticks does the counting: a marching step
# resets it to 0, a standing step out of enemy contact and unengaged adds 1, and a standing
# step in contact or engaged leaves it as it is, so it is not a count of steps in a row. The
# ramp drops to 0 once that count passes this. Counted in steps, not seconds, because what
# it forgives is a step artifact -- a march velocity that reads zero for one or two
# integration steps and goes on -- so it means the same thing at any physics rate.
const MARCH_TARGET_STOP_GRACE_TICKS: int = 2
# Default for Unit.march_share_max_accel_mult: the most extra acceleration
# march_accel_budget grants a body, as a multiple of the body's own body_accel.
const MARCH_SHARE_MAX_ACCEL_MULT: float = 1.0
# Default for Unit.march_target_walk_frac: the march speed, as a fraction of walk_speed,
# whose time to reach from rest at the unit's accel sets how long a body's arrival target
# takes to move from the standing one to the marching one (advance_march_target_frac).
const MARCH_TARGET_WALK_FRAC: float = 1.0
# How much lower the square of a march's speed may read from one step to the next and still count as
# the same speed, as a share of it. A heading turned in single precision reads up to a few parts in
# ten million longer or shorter; a real slowing at the gentlest pace change is far above this.
const SAME_SPEED_SLACK: float = 1e-5

# Defaults for Unit.march_share_from_pitches and Unit.march_share_full_pitches: how far off
# his own slot, in file pitches, a body takes none of march_accel_budget and all of it
# (march_share_frac).
const MARCH_SHARE_FROM_PITCHES: float = 0.5
const MARCH_SHARE_FULL_PITCHES: float = 1.0
# Lateral clearance beyond outer formed file for perimeter corridor routing.
const CORRIDOR_CLEARANCE_MULT: float = 1.0
# Stagger fraction between alternate soldier lanes in perimeter corridor.
const CORRIDOR_LANE_STAGGER_FRAC: float = 0.25
# Distance and lateral clearances for intra-file lane follower speed damping:
const LANE_FOLLOWER_DIST_MULT: float = 0.9
const LANE_FOLLOWER_LATERAL_MULT: float = 1.5

# In-transit same-unit standoff ratio against tightest pitch or two-body diameter:
const STANDOFF_MIN_SEP_FRAC: float = 0.9
# In-transit same-unit standoff maximum separation velocity along pair axis:
const STANDOFF_MAX_SPEED: float = 2.0 * WorldScaleRef.WU_PER_M
# Fraction of the standoff distance inside which a same-unit pair still closing on each other
# has its closing stopped as well (_standoff_pairs): each man takes half of it on top of the
# overlap push. Without it the push grows with the overlap but never with the speed at which
# the two still walk into each other, so a man the arrival or a crowd at his back drives on
# at more than that push could walk on through a neighbour (a crowded re-slot brought pairs
# within 1.7 wu, against 9 wu for two bodies, with the pass running; a foot block coming out of
# a press after a rout, 1.60 wu against 2.25). The rule is the pair's own, in a REFORM hold as
# anywhere: a closing pair takes it when one of the two is walking back to his place, more than
# Unit.standoff_off_slot_pitches file pitches off it and not in the press (SoldierPress: no foe
# body touching his, and no foe man who fought last tick within his reach; a running man fights
# no one), and its stopping reaches the speed the block's men may move at,
# so a man coming back from far off at a jog or a gallop cannot walk through another. A pair
# near its places, or in the press of a fight, takes the overlap push alone, so the pushes a
# march or a fight carries are left as they were: the march moves both men alike, a man held
# off his place by the press is not walking back (with the band on such pairs a fight broke at
# another tick: last-unit-rally seed 0 at 1192 against 976), and an engaged man taking
# knockback is outside the pass. A routed man running holds no one in the press, so men
# walking back near a rout keep the band, and nor does a foe man of another block's fight away
# from this one: a reserve marching up past a melee keeps it (with every man of a fighting
# block counting, general-doctrine-reserves had two of its men come within 1.34 wu). (Dropping
# the band a hold once gave every closing pair changed no verdict on 16 re-slot and reform
# clips over seeds 0 to 4.)
const STANDOFF_CONTACT_SEP_FRAC: float = 0.5
# Floor below which same-unit standoff separation is disabled (tuned in wu):
const STANDOFF_MIN_SEP_FLOOR: float = 0.01
# Default for Unit.standoff_off_slot_pitches: how far off his own slot, in file pitches,
# one unengaged body of a block must stand for _separate_same_unit to police the block
# outside its usual windows (fighting, a re-slot's settle window, or a REFORM hold). While
# every man stands within this of his slot the block counts as in good order and the scan
# is skipped.
const STANDOFF_OFF_SLOT_PITCHES: float = 1.0
# How far inside a rect a line must pass to count as crossing it, not running along its edge
# (router_terrain_avoid's way round). A solver epsilon, tuned in wu:
const INTERIOR_EPS: float = 0.01
# Deterministic spread of directions for exactly coincident bodies:
const STANDOFF_TIE_BREAK_DIRS: int = 99


## Seed a unit's bodies onto its current formation slots, at rest (zero velocity) and
## at full per-type health.
static func seed(unit: Unit) -> void:
	unit._sim_soldier_pos = unit.soldier_world_slots(unit.soldiers)
	# Fresh bodies have felt nobody yet (PushBackFelt), had no force on them, and read no way to a
	# place: the last bodies' readings go with them, though as many men stand in their stead.
	unit._sim_felt = []
	unit._sim_compression = PackedFloat32Array()
	unit._sim_held_fast = PackedByteArray()
	unit._sim_to_place = PackedVector2Array()
	# Nor have they a step behind them, or a rout or a chase to come back from.
	unit._pos_at_step = PackedVector2Array()
	unit._vel_at_step = PackedVector2Array()
	unit._pos_before_wheel = PackedVector2Array()
	unit._sim_pulling_up = PackedByteArray()
	unit._sim_riding_back = PackedByteArray()
	unit._sim_rounds = PackedVector2Array()
	unit._sim_body_vel = PackedVector2Array()
	unit._sim_body_vel.resize(unit._sim_soldier_pos.size())
	unit._sim_steer = PackedVector2Array()
	unit._sim_steer.resize(unit._sim_soldier_pos.size())
	unit._sim_soldier_hp = PackedFloat32Array()
	unit._sim_soldier_hp.resize(unit._sim_soldier_pos.size())
	unit._sim_soldier_hp.fill(unit.combat_profile()["max_health"])   # everyone starts at full health
	unit._sim_prone = PackedFloat32Array()
	unit._sim_prone.resize(unit._sim_soldier_pos.size())             # 0 = standing
	unit._sim_attack_cd = PackedFloat32Array()   # every man's arm is free (SoldierBlowReady)
	unit._sim_soldier_stamina = PackedFloat32Array()
	unit._sim_soldier_stamina.resize(unit._sim_soldier_pos.size())
	unit._sim_soldier_stamina.fill(unit.combat_profile()["max_stamina"])
	unit._sim_soldier_cold.clear()
	unit._sim_soldier_broken = PackedByteArray()
	unit._sim_soldier_broken.resize(unit._sim_soldier_pos.size())   # 0 = holding formation
	# Loadout type ids: every soldier carries its unit's interned weapon/shield
	# type (see LoadoutRegistry) — an id into the shared registry, not an object.
	unit._sim_soldier_weapon_id = PackedInt32Array()
	unit._sim_soldier_weapon_id.resize(unit._sim_soldier_pos.size())
	unit._sim_soldier_weapon_id.fill(unit.weapon_type_id)
	unit._sim_soldier_shield_id = PackedInt32Array()
	unit._sim_soldier_shield_id.resize(unit._sim_soldier_pos.size())
	unit._sim_soldier_shield_id.fill(unit.shield_type_id)
	# Hold-angle state (phase 2): every soldier starts at its shield type's rest
	# pose (unit.shield_rest_angle, the shared lookup with the tail resize below
	# and Unit's formation-change reset).
	unit._sim_soldier_shield_hold_angle = PackedFloat32Array()
	unit._sim_soldier_shield_hold_angle.resize(unit._sim_soldier_pos.size())
	unit._sim_soldier_shield_hold_angle.fill(unit.shield_rest_angle())
	# Per-soldier facing starts from the formation's own layout (SQUARE's perimeter
	# ring faces outward; every other formation is uniform at the unit heading, the prior
	# behaviour), with no maneuver active.
	unit._sim_soldier_facing = unit.soldier_world_facings(unit._sim_soldier_pos.size())
	unit._sim_body_facing = unit._sim_soldier_facing.duplicate()
	unit._per_soldier_facing = false
	# Bodies seeded at rest have taken no march yet: measure the next step's march change
	# from rest, as from any other standstill, and start their arrival target from the
	# standing one.
	unit._body_march_ff_prev = Vector2.ZERO
	unit._march_target_frac = 0.0
	unit._march_stopped_ticks = 0
	unit._render_dirty = true   # fresh bodies need an initial draw


## Advance a unit's persistent bodies one fixed step. Every body arrives at its slot under
## bounded force and integrates its velocity; the unengaged bulk additionally feeds the
## unit's march velocity forward, which cancels the lag a slot-only target would give a
## moving formation (engaged regiments are ~stationary in melee, so their feed-forward is
## zero). Resizes to the live soldier count first -- a regiment-path casualty trims the rear
## bodies (SoldierMelee.reap compacts at the dead man's own index instead); the first call
## (empty arrays) seeds every body on its slot at rest. Order-free across soldiers; driven
## by the fixed physics delta, so it reproduces on replay.
static func step(unit: Unit, delta: float) -> void:
	DealUnderWay.step(unit)
	RidersFallIn.step(unit)
	NeighboursTrade.step(unit, delta)
	var slots: PackedVector2Array = unit.soldier_world_slots(unit.soldiers)
	# Hand this tick's slots to couple() (see Unit._step_slots_for_couple's own doc) so it
	# doesn't redo the identical computation moments later in the same tick.
	unit._step_slots_for_couple = slots
	unit._step_slots_for_couple_valid = true
	var n: int = slots.size()
	var old_n: int = unit._sim_soldier_pos.size()
	if old_n != n:
		# resize trims/extends at the tail (rear bodies); seed any newly-added body on
		# its slot at rest, so it never accelerates in from the array default (0, 0).
		unit._sim_soldier_pos.resize(n)
		unit._sim_body_vel.resize(n)
		for j in range(old_n, n):
			unit._sim_soldier_pos[j] = slots[j]
			unit._sim_body_vel[j] = Vector2.ZERO
	if unit._sim_steer.size() != n:
		# Index-aligned with the bodies; a fresh tail entry carries no steering yet. The
		# steering pass overwrites the engaged entries each tick before this runs.
		unit._sim_steer.resize(n)
	if unit._sim_soldier_hp.size() != n:
		# Keep the health pool index-aligned; any newly-added body arrives at full health.
		var hp_old: int = unit._sim_soldier_hp.size()
		var maxhp: float = unit.combat_profile()["max_health"]
		unit._sim_soldier_hp.resize(n)
		for j in range(hp_old, n):
			unit._sim_soldier_hp[j] = maxhp
	if unit._sim_prone.size() != n:
		unit._sim_prone.resize(n)   # index-aligned; a fresh tail body stands (0)
	if unit._sim_soldier_broken.size() != n:
		unit._sim_soldier_broken.resize(n)   # index-aligned; a fresh tail body starts holding formation (0)
	var maxs: float = unit.combat_profile()["max_stamina"]
	if unit._sim_soldier_stamina.size() != n:
		# Keep the stamina pool index-aligned; any newly-added body arrives at full stamina.
		var stam_old: int = unit._sim_soldier_stamina.size()
		unit._sim_soldier_stamina.resize(n)
		for j in range(stam_old, n):
			unit._sim_soldier_stamina[j] = maxs
	if unit._sim_soldier_weapon_id.size() != n:
		# Keep the loadout type ids index-aligned; a fresh tail body carries the
		# unit's own types (phase 1: the loadout is uniform per unit).
		var weapon_old: int = unit._sim_soldier_weapon_id.size()
		unit._sim_soldier_weapon_id.resize(n)
		for j in range(weapon_old, n):
			unit._sim_soldier_weapon_id[j] = unit.weapon_type_id
	if unit._sim_soldier_shield_id.size() != n:
		var shield_old: int = unit._sim_soldier_shield_id.size()
		unit._sim_soldier_shield_id.resize(n)
		for j in range(shield_old, n):
			unit._sim_soldier_shield_id[j] = unit.shield_type_id
	if unit._sim_soldier_shield_hold_angle.size() != n:
		# Keep the hold-angle array index-aligned; a fresh tail body starts at its
		# shield type's rest pose, the same lookup the initial seed uses.
		var hold_old: int = unit._sim_soldier_shield_hold_angle.size()
		var tail_rest: float = unit.shield_rest_angle()
		unit._sim_soldier_shield_hold_angle.resize(n)
		for j in range(hold_old, n):
			unit._sim_soldier_shield_hold_angle[j] = tail_rest
	if unit._sim_soldier_facing.size() != n:
		var face_old: int = unit._sim_soldier_facing.size()
		unit._sim_soldier_facing.resize(n)
		# During an owned maneuver, seed a fresh tail body at the unit heading (the
		# default sync below is skipped, so it wouldn't otherwise be set). When not
		# owned, the fill() below covers every body, so seeding here would be redundant.
		if unit._per_soldier_facing:
			for j in range(face_old, n):
				unit._sim_soldier_facing[j] = unit.facing
	# Default: bodies track the formation's own facing layout (SQUARE's perimeter
	# ring outward, everything else the uniform unit heading). A maneuver that owns the
	# facings (_per_soldier_facing) keeps its own values until it releases them. A routed man
	# faces the way he runs (SoldierFlightStep), so a router's facings are his own.
	var routing: bool = unit.state == Unit.State.ROUTING
	var faced: PackedVector2Array = GuideFlank.fronts(unit, delta)
	# A rallied man still pulling up (pull_up) and a rider riding a router down
	# (SoldierPursuitStep) each face the way he moves, set as he is stepped below.
	SoldierTakeUp.look_round(unit, n)
	# No man chases unless the unit is pursuing (the look round above clears a non-rider's chase),
	# and none pulls up while no man of it does, so the per-man asks below wait on these.
	var pursuing: bool = SoldierPursuitStep.is_pursuing(unit)
	var pulling: bool = not unit._sim_pulling_up.is_empty()
	# A rider on his way home from a chase has his own pace and faces his way (SoldierRideHome).
	var riders_back: bool = not unit._sim_riding_back.is_empty()
	if not unit._per_soldier_facing and not routing:
		var own: PackedVector2Array = unit._sim_soldier_facing
		unit._sim_soldier_facing = GuideFlank.faces(unit, n, delta)
		# Each keeps his own facing until his step turns it, so a man stopped dead keeps it.
		if pursuing or pulling or riders_back:
			for i in range(mini(n, own.size())):
				if SoldierPursuitStep.chasing(unit, i) or unit.pulling_up(i) \
						or SoldierRideHome.riding_home(unit, i):
					unit._sim_soldier_facing[i] = own[i]
	else:
		unit._turned_aside = 0.0   # each man's facing is his own, off no front
	# A felled body rises on its own: decay its prone timer toward 0 each tick. Stamina
	# follows the regiment's pace during the same pass (Unit.stamina_flow_per_s: regen at
	# rest, neutral at a walk, a drain at a jog or sprint -- one reading per regiment per
	# tick, since every body shares its unit's pace); rising from prone costs KAPPA_P on
	# the tick it happens. Until then he lies where he slid to (FallenMan).
	# A man off the unit's pace -- a routed man, a rider riding a runner down or home from it, a
	# rallied man still pulling up -- is billed at the pace he moved last tick (Unit.man_stamina_flow_per_s).
	# So is a man on slow ground in a unit out of the fight, at the pace the same effort gives on
	# firm ground. In a fight the whole unit is billed alike on any ground: its effort is charged
	# by the blow, and no man behind the front is billed for shifting about there on firm ground.
	var ground: PackedFloat32Array = OwnGround.shares(unit, n)
	# A river's men wade each at his own pace, and pay for the water as for slow ground (WaterUnderfoot).
	var wader: Dictionary = WaterUnderfoot.wader(unit)
	var stamina_flow: float = unit.stamina_flow_per_s() * delta
	ColdWater.step(unit, n, delta)
	# Where every man of the unit is billed alike, the C++ library may do it, by a copy of this loop
	# (native/README.md): change both together.
	var alike: bool = ground.is_empty() and wader.is_empty() \
			and not (routing or pulling or pursuing or riders_back)
	var native: RefCounted = NativeSim.keeping() if alike else null
	if native != null:
		var after: Dictionary = native.recover(unit._sim_prone, unit._sim_soldier_stamina, delta,
				stamina_flow, SoldierCombat.KAPPA_P, maxs)
		unit._sim_prone = after["prone"]
		unit._sim_soldier_stamina = after["stamina"]
	for p in range(0 if native != null else n):
		var was_prone: bool = unit._sim_prone[p] > 0.0
		unit._sim_prone[p] = maxf(0.0, unit._sim_prone[p] - delta)
		var just_rose: bool = was_prone and unit._sim_prone[p] == 0.0
		var own_pace: bool = routing or (pulling and unit.pulling_up(p)) \
				or (pursuing and SoldierPursuitStep.chasing(unit, p)) \
				or (riders_back and SoldierRideHome.riding_home(unit, p))
		var share: float = 1.0 if ground.is_empty() else ground[p]
		if not wader.is_empty():
			share *= WaterUnderfoot.effort_share(wader, unit._sim_soldier_pos[p], unit._sim_body_vel[p])
		own_pace = own_pace or (share < 1.0 and not unit._in_enemy_contact)
		var flow: float = unit.man_stamina_flow_per_s(p, share) * delta if own_pace else stamina_flow
		unit._sim_soldier_stamina[p] = clampf(
			unit._sim_soldier_stamina[p] + flow
				- (SoldierCombat.KAPPA_P if just_rose else 0.0),
			0.0, maxs)
	# A routed unit is no formation: each man flees on his own (SoldierFlightStep), with no
	# slot to arrive on, and the terrain backstop has the last word as for any body.
	if routing:
		SoldierKeepingGuide.forget(unit)   # a rout keeps nothing
		unit._sim_dresses_on = PackedInt32Array()
		# and no man has a place to go to, nor so a place in a file (PushBackUnits.gather).
		unit._sim_to_place = PackedVector2Array()
		var flight_t0: int = Time.get_ticks_usec()
		var flight_guard: Dictionary = _terrain_entry_guard(unit, n)
		var trees: StandingBodies = GroundField.active.standing if GroundField.active != null else null
		var began: PackedVector2Array = unit._sim_soldier_pos.duplicate() if trees != null else PackedVector2Array()
		SoldierFlightStep.step(unit, n, flight_guard, delta)
		if trees != null:
			StepRound.hold(trees, unit, began)
		_keep_out_of_terrain(unit, n, flight_guard, delta)
		SoldierFlight.work_usec += Time.get_ticks_usec() - flight_t0
		return
	# Each man of a rallied unit still faster than a jog pulls up along his own run on his own
	# braking (pull_up), and each rider riding a router down chases the runner nearest him
	# (SoldierPursuitStep); the rest walk to their places below. Each is stepped from where every
	# man of the unit stood when the step began, and his new place is written after the slotted
	# step (SoldierFreeSteps), so no man reads another's step of the same tick, and the terrain
	# backstop at the end covers every man.
	var free: Array[PackedVector2Array] = []
	if pulling or pursuing:
		var free_t0: int = Time.get_ticks_usec()
		free = SoldierFreeSteps.step(unit, n, pulling, pursuing, delta)
		SoldierFlight.work_usec += Time.get_ticks_usec() - free_t0
	# A rider whose chase has ended rides back to a place in the ranks (RidersFallIn), on the steps below.
	# The BODY-DYNAMICS tier, not the melee-resolution one: identical geometry and gate, but
	# capped so it never covers the whole block. Everything below this line -- the dropped
	# march feed-forward, the canonical-slot re-pairing -- is written relative to an unengaged
	# bulk that still tracks the formation's own slots (see this file's class doc), so a tier
	# that swallowed every rank would leave those behaviours with no reference to work
	# against. See Unit.body_tier_soldier_indices / body_tier_ranks.
	var engaged_indices: PackedInt32Array = unit.body_tier_soldier_indices(n)
	# Membership test for the per-soldier loop below, as a packed bool array instead of a
	# Dictionary -- every tick, every unit builds one of these (engaged or not), so a
	# Dictionary's per-entry hashing/boxing overhead here is pure per-tick waste versus a
	# flat byte lookup.
	var is_engaged := PackedByteArray()
	is_engaged.resize(n)
	for idx in engaged_indices:
		is_engaged[idx] = 1
	# A square's engaged men keep their own places: it fronts every way, so the men a foe meets may all
	# stand on one side of it, and dealt places round its whole ring they would draw it along with them
	# (couple reads them against their own places too, anchor_drift). What follows is for a line.
	# Engaged bodies are chosen by CURRENT POSITION (engaged_soldier_indices' live_front
	# selection), so after a casualty compacts the per-soldier arrays they can
	# land on any array index -- slots[i] for those same i's is then just whatever canonical
	# grid cell array position i happens to hold post-compaction, not "the front of
	# the formation". Map each live-engaged body to a CANONICAL target slot instead, one of the
	# front slots SoldierBodies.couple() reads a line's front against (anchor_drift)
	# -- see Unit.canonical_target_slot_indices. The two arrays are paired by RANK, so
	# each rank has to mean the same thing on both sides: raw surviving array index tracks
	# casualty-reindexed spawn order, not current position, so pairing by it can hand a body
	# at one end of the live front rank a target slot at the opposite end. Sort both sides by
	# actual lateral position first (Unit.pairing_sort_indices) so the k-th live-selected body
	# arrives at the k-th canonical slot NEAREST ITS OWN POSITION, not just its k-th array rank.
	# Dictionary keyed by array index + a `.has()`/fallback branch per soldier.
	#
	# The PAIRING itself (which engaged body gets which canonical slot) is rate-limited
	# (ENGAGED_TARGET_REASSIGN_TICKS): recomputing it fresh every tick lets a body's target
	# relocate by tens of world units the instant engaged_soldier_indices()'s live-position
	# selection jostles by a soldier-width, which the body then chases smoothly but still
	# reads as a snap since the GOAL moved. Only the ASSIGNMENT (which body index maps to
	# which canonical slot INDEX) is cached and reused within the interval -- `target_slots`
	# itself is rebuilt fresh from `slots` every tick, so an unengaged body (and an engaged
	# body's actual target POSITION, via `slots[sorted_canonical[k]]`) always tracks this
	# tick's live formation slots. Caching resolved positions instead of indices would freeze
	# every unengaged body's target too, since `slots` shifts continuously as the unit
	# marches/turns/gets pushed by SoldierBodies.couple() -- the exact snap this is meant to
	# fix, just for the unengaged majority.
	var target_slots: PackedVector2Array = slots.duplicate()
	if not engaged_indices.is_empty() and not unit.in_square():
		var frame: int = Engine.get_physics_frames()
		var due_for_reassign: bool = unit._engaged_target_soldier_count != n \
				or unit._engaged_target_pairing_engaged.is_empty() \
				or unit._engaged_target_reassign_frame < 0 \
				or frame - unit._engaged_target_reassign_frame >= ENGAGED_TARGET_REASSIGN_TICKS
		var sorted_engaged: PackedInt32Array
		var sorted_canonical: PackedInt32Array
		if due_for_reassign:
			var canonical: PackedInt32Array = unit.canonical_target_slot_indices(slots, engaged_indices.size())
			sorted_engaged = unit.pairing_sort_indices(engaged_indices, unit._sim_soldier_pos)
			sorted_canonical = unit.pairing_sort_indices(canonical, slots)
			unit._engaged_target_pairing_engaged = sorted_engaged
			unit._engaged_target_pairing_canonical = sorted_canonical
			unit._engaged_target_reassign_frame = frame
			unit._engaged_target_soldier_count = n
		else:
			sorted_engaged = unit._engaged_target_pairing_engaged
			sorted_canonical = unit._engaged_target_pairing_canonical
		for k in range(mini(sorted_engaged.size(), sorted_canonical.size())):
			var engaged_idx: int = sorted_engaged[k]
			var canonical_idx: int = sorted_canonical[k]
			if engaged_idx < target_slots.size() and canonical_idx < slots.size():
				target_slots[engaged_idx] = slots[canonical_idx]
	else:
		# A full disengage must invalidate the cached pairing, not just leave it stale --
		# otherwise a re-engagement within the reassignment interval (with no casualty to
		# change `n` in between) would reuse a pairing built for an entirely different set
		# of engaged bodies (e.g. left-flank soldiers from a prior clash), mismatching which
		# bodies get a canonical-slot target for up to ENGAGED_TARGET_REASSIGN_TICKS.
		unit._engaged_target_pairing_engaged = PackedInt32Array()
		unit._engaged_target_pairing_canonical = PackedInt32Array()
		unit._engaged_target_reassign_frame = -1
		unit._engaged_target_soldier_count = -1
	# A block keeping formation on its men (Unit.keeps_relationally, SoldierKeeping): each man's
	# target is his place on the men he keeps on, and the guide's is his mark on his path, all read
	# from where the men stood when the tick began. No slot and no unit.position enters it. A man
	# in the fight keeps to the fight's own targets.
	if unit.keeps_relationally(n):
		FormsAgain.on_the_standard(unit)
		SoldierKeepingGuide.give_to_the_right(unit, delta)
	var keeping: Dictionary = SoldierKeeping.targets(unit, n, faced, delta) if unit.keeps_relationally(n) else {}
	FormsAgain.back_to_their_files(unit, keeping)
	var keeps: bool = n > 0 and not keeping.is_empty() \
			and keeping.get("places", PackedVector2Array()).size() == n
	var keep_guide: int = keeping.get("guide", SoldierKeepingPlan.NONE) if keeps \
			else SoldierKeepingPlan.NONE
	# The guide drops the points of his route he has passed, unless he is in the fight, and keeps
	# what he walks for the next order's delay (SoldierKeepingGuide.hold).
	var passed: int = int(keeping["passed"]) if keeps and keep_guide >= 0 \
			and is_engaged[keep_guide] == 0 else 0
	SoldierKeepingGuide.hold(unit, keep_guide, passed)
	var guide_carry: float = float(keeping["carry"]) if keeps else 0.0
	var guide_short: float = float(keeping["short"]) if keeps else 0.0
	if keeps:
		var keep_places: PackedVector2Array = keeping["places"]
		for i in range(n):
			if is_engaged[i] == 0:
				target_slots[i] = keep_places[i]
	# In a fight, a file with no foe before it goes in on one near at hand (GoesIn).
	unit._going_in = GoesIn.step(unit, target_slots, unit.formation_files(n))
	# Men whose places are still being dealt stand fast, each where he is.
	if DealUnderWay.waited_for(unit):
		target_slots = unit._sim_soldier_pos.duplicate()
	var keep_leaders: PackedInt32Array = keeping.get("leaders", PackedInt32Array())
	var keep_followers: PackedInt32Array = keeping.get("followers", PackedInt32Array())
	var keep_dressers: PackedInt32Array = keeping.get("dressers", PackedInt32Array())
	# Whom each man dresses on, for the push-back (PushBackDress): a man in the fight on nobody.
	unit._sim_dresses_on = keep_dressers.duplicate() if keeps else PackedInt32Array()
	for idx in engaged_indices:
		if idx < unit._sim_dresses_on.size():
			unit._sim_dresses_on[idx] = SoldierKeepingPlan.NONE
	var keep_dressed_start: PackedInt32Array = keeping.get("dressed_start", PackedInt32Array())
	var keep_dressed_by: PackedInt32Array = keeping.get("dressed_by", PackedInt32Array())
	var keep_bodies: PackedVector2Array = keeping.get("bodies", PackedVector2Array())
	var keep_carried: PackedVector2Array = keeping.get("carried", PackedVector2Array())
	var keep_vels: PackedVector2Array = keeping.get("vels", PackedVector2Array())
	# The most of each man's offset from his place he takes up in one tick (keep_close_rate x
	# delta). Of the velocity his place moves at he carries the rest of what he actually takes up
	# (below): with a share s taken and 1 - s carried, his step is a blend of repeating the kept
	# man's last step and stepping onto his place, so his lag behind the kept man's track shrinks
	# by 1 - s every tick whatever s is, and a clamp that cuts s cannot make a step grow down a
	# file or along a rank. (Carrying all of it as well would: each man would pass the man ahead's
	# last step on larger than he took it.)
	var keep_take: float = clampf(unit.keep_close_rate * delta, 0.0, 1.0)
	var keep_contact: float = standoff_min_sep(unit) if keeps else 0.0
	# No body ever teleports: every body steers toward a desired velocity under bounded
	# acceleration and integrates its own velocity (fixed delta), so position only ever
	# changes by velocity * delta.
	var body_accel: float = maxf(unit.accel, BODY_ACCEL_FLOOR)
	var brake_accel: float = body_brake_accel_for(unit)
	# Cap the arrival approach at the unit's jog pace (not walk, not the move_speed sprint):
	# reforming and recovering from a knockback is a brisk jog, never a flat-out run, and the
	# same ceiling applies to engaged and unengaged bodies alike. The idle/reform jog cap
	# below enforces the same ceiling on the integrated velocity for a stationary unit; using
	# jog here keeps the arrival target consistent with it. A body that needs to move faster
	# than jog does so only via the march feed-forward, which is added on top of this cap --
	# the two combined are still bounded, by the superphysical clamp applied to the fully
	# integrated velocity below, not by this jog-pace arrival cap.
	var max_arrive: float = unit.jog_speed
	# Hoisted out of the per-soldier loop below: mass is uniform across a unit's own
	# soldiers (SoldierCombat.profile_for keys it only on unit-level type/training), so
	# looking it up once per unit-step -- like body_accel and max_arrive above -- avoids
	# allocating a fresh combat_profile() Dictionary on every soldier, every tick.
	var mass: float = unit.combat_profile()["mass"]
	var files: int = unit.formation_files(n)
	var body_radius: float = unit.soldier_body_radius()
	var two_bodies: float = body_radius * 2.0
	var turning: bool = unit.is_maneuver_turning()
	# The men a re-form deals onto other files walk straight to their places: the deal sends no two
	# of them to places the other way about from where the two stand (UncrossedDeal), so none has to
	# go round the block (arrival_target).
	var dealt: bool = OnHisWay.straight_in(unit)
	# Nor has one whose file falls back or comes up: he goes by his own lane (FallBackLanes). Nor a man
	# of a reserve filing in (UnitReinforce.commit holds the anchor while they do): the interval he goes
	# to stands open before him.
	var straight_in: bool = dealt or FallBackLanes.under_way(unit) or unit.position_anchor_held()
	# Where each man heads for: his place, or a body off it while he lets a comrade leave it.
	var heads_for: PackedVector2Array = target_slots
	if dealt and target_slots.size() == n:
		heads_for = StandsClear.step(unit, target_slots, PushBackUnits.same_unit_touch(unit),
				body_radius, delta)
	elif not unit._sim_shut_out.is_empty():
		unit._sim_shut_out = PackedFloat32Array()   # the next deal finds nobody shut out yet
	# The blend advances every step, turning or not, so it stays a measure of how long the
	# block has been marching; the per-body loop below skips arrival_target entirely during a
	# maneuver turn.
	var march_frac: float = advance_march_target_frac(unit, delta)
	if turning:
		march_frac = 0.0
	var straight_march: bool = not turning and not unit.is_turning()
	# Precompute true file-column front and rear neighbors in O(n) for lane follower speed damping
	# (exempting maneuver turns, stationary/reform-holding units, and square/schiltron formations):
	var file_front_neighbor: PackedInt32Array = PackedInt32Array()
	var file_rear_neighbor: PackedInt32Array = PackedInt32Array()
	if not turning and unit.state == Unit.State.MOVING and not unit._reform_holding() and not unit.in_square() and files > 0:
		var neighbours: Array[PackedInt32Array] = SoldierFileNeighbours.compute(unit, n, files)
		file_front_neighbor = neighbours[0]
		file_rear_neighbor = neighbours[1]
	var march_vel: Vector2 = unit._approach_velocity
	# The velocity change the march itself took since the last step, which each unengaged body
	# may take on top of its own body_accel (see march_accel_budget). Only an orderly march
	# grants it (Unit._body_march_orderly). A pursuit, a charge or a hasty move takes none:
	# their men close at the ordinary rate.
	var march_budget: float = march_accel_budget(unit, march_vel, body_accel, delta) \
			if unit._body_march_orderly else 0.0
	var share_pitch: float = unit.file_pitch_wu()
	unit._body_march_ff_prev = march_vel
	# A block whose slot grid is turning after a small heading correction turns its grid about
	# the anchor at this rate (rad/s; Unit._advance_grid_lag): each unengaged slot also moves at
	# turn_rate x its offset from the anchor, and that is fed forward with the march.
	var turn_rate: float = unit._grid_lag_rate
	var top_pace: float = unit.move_speed
	# A block coming out of a fight steps back together, the men in reach of the foe too.
	var giving_ground: bool = GivingGround.under_way(unit)
	# In-transit same-unit standoff velocities for crowding same-unit bodies:
	var sep_vels: PackedVector2Array = _separate_same_unit(unit, n, target_slots, is_engaged, delta)
	var terrain_guard: Dictionary = _terrain_entry_guard(unit, n)
	var standing: StandingBodies = GroundField.active.standing if GroundField.active != null else null
	var down: PackedInt32Array = FallenMan.lying(unit, n)
	var stood: PackedVector2Array = unit._sim_soldier_pos.duplicate() \
			if standing != null or not down.is_empty() else PackedVector2Array()
	var went: PackedVector2Array = unit._sim_body_vel.duplicate() if not down.is_empty() else PackedVector2Array()
	# A man in the follow mode (Unit.follow_leader, SoldierFollow) steers on another man: his
	# slot this tick is his place beside or behind that man, and he heads for it the way a man in
	# a file does (SoldierFollowSteer.steer_point), not along the slot grid's corridors.
	var follow_width: float = unit.follow_line_width()
	unit._sim_to_place.resize(n)
	# Where the C++ library is built, it steps the men of a unit with none of the rare cases below,
	# by a copy of this loop (native/README.md): change both together.
	var plain: bool = NativeSim.enabled and not (pursuing or pulling or riders_back) \
			and wader.is_empty() and brake_accel <= body_accel
	var stepped: bool = plain and NativeBodies.step(unit, n, {
		"heads": heads_for, "slots": target_slots, "engaged": is_engaged, "sep": sep_vels,
		"keeps": keeps, "keeping": keeping, "keep_guide": keep_guide, "keep_take": keep_take,
		"keep_contact": keep_contact, "guide_carry": guide_carry, "guide_short": guide_short,
		"turning": turning, "straight_in": straight_in, "giving_ground": giving_ground,
		"march_vel": march_vel, "march_budget": march_budget, "turn_rate": turn_rate,
		"body_accel": body_accel, "mass": mass, "delta": delta,
		"file_front": file_front_neighbor, "file_rear": file_rear_neighbor,
		"ground": ground, "standing": standing,
	}, march_frac, straight_march)
	for i in range(0 if stepped else n):
		unit._sim_to_place[i] = heads_for[i] - unit._sim_soldier_pos[i] \
				if i < heads_for.size() else Vector2.ZERO
		if pursuing and SoldierPursuitStep.chasing(unit, i):
			continue   # a rider riding a runner down was stepped above
		if pulling and unit.pulling_up(i):
			continue   # so was a rallied man still pulling up
		# The desired velocity is a feed-forward plus an arrival term toward the slot. The
		# feed-forward is what the slot itself is doing: for the marching bulk that is the
		# unit's march velocity (the rate its formation slots translate), so a body keeps up
		# with zero lag and arrives on a reformed or rotated slot over a few frames instead of
		# snapping to it. For an engaged front-rank body it is the friendly-avoidance steering
		# velocity (zero when no friendly crowds it, leaving the pure hold-and-recover arrival
		# that lets a body keep a knockback push and return under bounded force).
		# (`_approach_velocity` is itself zero while a unit stands idle, so an idle bulk
		# arrives onto its slots, not drifts.)
		# The unengaged bulk feeds the unit's march velocity forward, PLUS any friendly-contact
		# steering (phase 5): a marching regiment overlapping a friendly steers its contact
		# bodies off formation while still keeping up with the march, so the body->regiment
		# coupling slides the two apart. _sim_steer is zero for any body not gathered by the
		# steering pass this tick (it clears all steer first), so this reduces to the plain
		# march for the uncrowded bulk.
		var feed_forward: Vector2 = unit._sim_steer[i] if is_engaged[i] == 1 and not giving_ground \
				else march_vel + unit._sim_steer[i]
		# A following man steers on his place beside or behind the man he follows, which the
		# arrival term closes on; he carries no march feed-forward of the block's.
		var leader: int = unit.follow_leader(i)
		if leader != SoldierFollow.NOT_FOLLOWING:
			feed_forward = unit._sim_steer[i]
		# A man keeping on his men (out of the fight) carries the velocity his place moves at, not
		# the block's march, less the share of his offset he takes up this tick: keep_take, or
		# less where he could not stop from the speed it asks (sqrt(2 a d)) or it passes his jog;
		# the guide carries none and walks his path at his own gait.
		var keeps_i: bool = keeps and is_engaged[i] == 0
		var keeper: bool = keeps_i and i != keep_guide
		var goes_in: bool = i < unit._going_in.size() and unit._going_in[i] != 0
		# Taking a share s blends (1 - s) of carried with s of the step onto his place, his offset over
		# delta. The share is cut, never the blend scaled: no more than his speed can reach (as above),
		# and no more than keeps the blend within the faster of carried and his jog, the larger root
		# of |carried + s (onto - carried)| = that cap (s = 0 always lies within it).
		var keep_part: Vector2 = Vector2.ZERO
		if keeps_i:
			feed_forward = unit._sim_steer[i]
		if keeper:
			var off: Vector2 = target_slots[i] - unit._sim_soldier_pos[i]
			if riders_back:
				off = WayHome.leg(unit, i, target_slots[i], off)
			var off_len: float = off.length()
			keep_part = keep_carried[i]
			if off_len > MIN_DIST and delta > 0.0:
				var s: float = minf(keep_take, minf(max_arrive, sqrt(2.0 * body_accel * off_len)) * delta / off_len)
				# Where the man he keeps on is going the way he has to close, he may halt too, and he can
				# brake no harder than that man: he goes no faster than lets him stop on his place then.
				var along: float = keep_carried[i].dot(off) / off_len
				if along > 0.0 and off_len / delta > along:
					s = minf(s, (sqrt(along * along + 2.0 * body_accel * off_len) - along) / (off_len / delta - along))
				var onto: Vector2 = off / delta - keep_carried[i]
				var a: float = onto.length_squared()
				var b: float = keep_carried[i].dot(onto)
				var cap: float = maxf(keep_carried[i].length(), max_arrive)
				var c: float = keep_carried[i].length_squared() - cap * cap
				if a > 0.0:
					s = clampf((-b + sqrt(maxf(0.0, b * b - a * c))) / a, 0.0, s)   # rounding can put c above 0
				keep_part += onto * s
		var arrive_cap: float = unit.guide_speed() if keeps_i and not keeper else max_arrive
		if riders_back:
			arrive_cap = maxf(arrive_cap, SoldierRideHome.pace(unit, i))
		# During an in-place turn the slot targets rotate with unit.facing, which would drag
		# bodies to intermediate positions and back. Drop the arrival term so bodies aim only at
		# the feed-forward (~zero for a turn in place); they decelerate to rest where they stand
		# instead of chasing the swinging slots. This covers the order-driven maneuvers (the
		# drill turns and the wheel, read off current_order) AND the engage re-face (a fighting
		# unit turning its front onto a new enemy) -- see Unit.is_maneuver_turning.
		var own_slot: Vector2 = target_slots[i]
		if turn_rate != 0.0 and is_engaged[i] == 0 and not keeps_i:
			var arm: Vector2 = own_slot - unit.position
			feed_forward += Vector2(-arm.y, arm.x) * turn_rate
		var to_slot: Vector2 = Vector2.ZERO
		# A following man's right, across the front he steers by, while his place lies ahead of
		# him: he sheds his speed across it first (SoldierFollowSteer.step_onto_line). Zero for
		# any other man.
		var follow_right: Vector2 = Vector2.ZERO
		if not turning:
			if keeps_i or goes_in or ((straight_in or riders_back and SoldierRideHome.riding_home(unit, i))
					and leader == SoldierFollow.NOT_FOLLOWING):
				# Straight for his place; so rides a man home from the open field, too.
				to_slot = heads_for[i] - unit._sim_soldier_pos[i]
			elif leader != SoldierFollow.NOT_FOLLOWING:
				var man_facing: Vector2 = unit.follow_front(i)
				to_slot = SoldierFollowSteer.steer_point(unit._sim_soldier_pos[i], man_facing, own_slot,
						follow_width, unit.follow_room(i)) - unit._sim_soldier_pos[i]
				# Only a man coming up onto his line steps onto it; one falling back into his place
				# heads straight for it, as steer_point sends him.
				if (own_slot - unit._sim_soldier_pos[i]).dot(man_facing) > 0.0:
					follow_right = SoldierFollow.right_of(man_facing.normalized())
			else:
				to_slot = arrival_target(unit, i, own_slot, n, march_frac, straight_march)
			if riders_back and not keeps_i:
				to_slot = WayHome.leg(unit, i, heads_for[i], to_slot)
		# Arrival: approach the slot at a speed that decelerates to 0 by the time the body
		# reaches it (v = sqrt(2 a d)), capped at the unit's jog pace, then move the body's
		# velocity toward that desired velocity at the bounded acceleration. No spring, so no
		# overshoot and no oscillation -- a body only ever slows as it nears the slot.
		var desired_vel: Vector2 = feed_forward
		var dist: float = to_slot.length()
		if keeper:
			desired_vel += keep_part   # carried, less the share of his offset he takes up (above)
			# and he yields to the press he felt last tick from the man he dresses on
			# (one who joined since then felt none).
			if i < unit._sim_pressed.size():
				desired_vel = PushBackDress._yield_to(desired_vel, unit._sim_pressed[i])
		elif dist > ARRIVE_EPS:
			# v = sqrt(2 a d) decelerates to 0 exactly at the slot in continuous time. The extra
			# dist/delta cap keeps the DESIRED velocity from asking for more than the remaining
			# distance in one tick; at the fixed 1/60 delta and any body_accel <= 90 wu/s^2 the
			# sqrt term is already the tighter of the two, so this inner cap is a cheap safety net
			# that rarely binds -- the real overshoot guard is the post-step inbound clamp below,
			# which bounds the INTEGRATED velocity (the desired cap can't stop a body carrying
			# residual inbound speed from an earlier, faster tick).
			# The guide brakes to the speed he may carry on through his mark, where he turns for the
			# next point (SoldierKeepingGuide.step's "carry" and "short"), not to a stand at each point
			# of his route he walks on from: the sim's own modelling (SoldierKeepingGuide.step). The
			# dist / delta caps here and below bind only within a tick's step of the mark, and he heads
			# on from a point he walks through while still his reach short of it.
			var on_guide: bool = keeps_i and i == keep_guide
			var carry: float = guide_carry if on_guide else 0.0
			var left: float = maxf(0.0, dist - guide_short) if on_guide else dist
			var arrive_speed: float = minf(arrive_cap, sqrt(carry * carry + 2.0 * body_accel * left))
			if delta > 0.0:
				arrive_speed = minf(arrive_speed, dist / delta)
			desired_vel += (to_slot / dist) * arrive_speed
		elif dist > MIN_DIST and delta > 0.0:
			# Inside the on-slot band, aim to land exactly this tick (dist/delta is tiny here),
			# so a body coasting in with residual speed is brought to the slot instead of
			# drifting through it and having to turn around -- the last guard against a
			# sub-pixel oscillation around the exact point.
			desired_vel += (to_slot / dist) * (dist / delta)
		# On slow ground he makes no more of it than that ground lets him (OwnGround).
		if is_engaged[i] == 0 and (not wader.is_empty() or (not ground.is_empty() and ground[i] < 1.0)):
			var hard: float = OwnGround.pace(unit, 1.0, SoldierRideHome.pace(unit, i) if riders_back else 0.0)
			var makes: float = WaterUnderfoot.pace_at(wader, unit._sim_soldier_pos[i], desired_vel.normalized(), hard)
			if not ground.is_empty():
				makes *= ground[i]
			if makes < 1.0:
				desired_vel = desired_vel.limit_length(hard * makes)
		# The speed this body carried INTO this tick, before anything below touches it --
		# the floor the superphysical clamp uses further down, so a body already coasting
		# faster than that clamp (a knockback -- see the clamp's own comment) never gets
		# slammed back down to it; only NEW speed this tick's own steering adds gets bounded.
		var pre_tick_speed: float = unit._sim_body_vel[i].length()
		# He bears round the trunk or boulder in his way (StepRound).
		if standing != null and is_engaged[i] == 0:
			var carried: Vector2 = keep_carried[i] if keeper else feed_forward
			desired_vel = StepRound.way(standing, unit._sim_soldier_pos[i], desired_vel, body_radius,
					unit.obstacle_look, unit._sim_to_place[i], carried.length() <= REST_SPEED, unit.walk_speed)
		# Apply kinetic friction damping (Newton's laws collision phase 1) to the velocity
		# CARRIED OVER from last tick, before this tick's arrival/steering command: velocity
		# held from a knockback or collision decays over time on its own (stationary/slow bodies
		# experience higher friction -- "stickier" -- fast bodies coast longer), but the arrival
		# system's own commanded speed for THIS tick is not itself decaying momentum, so it must
		# not be damped after move_toward computes it -- that would permanently shave the
		# steady-state arrival speed below its jog/back-speed target every tick, since there is no
		# next tick for move_toward to correct a deficit move_toward itself just created.
		# See SoldierCollision.apply_kinetic_friction and SoldierCombat friction constants.
		var damped_vel: Vector2 = SoldierCollision.apply_kinetic_friction(
				unit._sim_body_vel[i], mass, 0.0, delta)
		# An unengaged body's slot moves with the march, so the march's own acceleration this
		# tick is velocity change the body needs just to keep pace with its slot. A man walking
		# back to a slot he stands well off gets that much on top of body_accel, which stays
		# free for closing on the slot (march_share_frac); an engaged body takes no march
		# feed-forward and so gets no share of it.
		var accel_i: float = body_accel
		if is_engaged[i] == 0 and march_budget > 0.0 and not keeps_i:
			accel_i += march_budget * march_share_frac(
					own_slot.distance_to(unit._sim_soldier_pos[i]), share_pitch,
					unit.march_share_from_pitches, unit.march_share_full_pitches)
		# The guide turns before he speeds up (SoldierKeepingGuide.turn_first), as his corner speed
		# assumes; his brake and his acceleration are the same rate (keeps_i takes no march share).
		var new_vel: Vector2
		if keeps_i and not keeper:
			new_vel = SoldierKeepingGuide.turn_first(damped_vel, desired_vel, accel_i, delta)
		elif follow_right != Vector2.ZERO:
			new_vel = SoldierFollowSteer.step_onto_line(damped_vel, desired_vel, follow_right, accel_i,
					delta)
		elif brake_accel <= accel_i:
			new_vel = damped_vel.move_toward(desired_vel, accel_i * delta)
		else:
			new_vel = brake_biased_step(damped_vel, desired_vel, accel_i, brake_accel, delta)
		# The sqrt(2 a d) arrival profile decelerates to 0 at the slot in continuous time, but
		# its slope steepens near the slot faster than a bounded decel can follow, so a body
		# arriving with residual inbound speed (built up from the previous tick's move_toward)
		# would coast a hair past and start a tiny oscillation. Clamp the arrival component
		# (velocity relative to the slot's own motion: the feed-forward less the steering bias,
		# which moves no slot) so it advances at most the remaining distance this tick, for any
		# positive distance -- the body lands exactly on the slot instead of coasting through it.
		# No overshoot, no oscillation. The steer (a crowding friendly's push, or a fighting man's
		# standoff, press or give-ground bias) is no arrival speed either way. Its part away from
		# the slot is left out: a man reaches it at his own acceleration, and measured against it
		# the speed he has not yet reached would read as a run onto his slot, and the clamp would
		# set him at the steer at once. Its part toward the slot is a push through it, fed forward
		# as before, so the clamp does not stop him on his slot.
		var step_vel: Vector2 = new_vel
		if not turning and delta > 0.0 and dist > MIN_DIST and not keeper:
			var dir: Vector2 = to_slot / dist
			var steer: Vector2 = unit._sim_steer[i]
			var arrival_vel: Vector2 = new_vel - (feed_forward - steer) \
					- dir * maxf(0.0, steer.dot(dir))
			var inbound: float = arrival_vel.dot(dir)
			var max_inbound: float = dist / delta
			# A slot that comes up on a man from behind as the block marches gives him none of its
			# speed past what his own legs can add this tick: a man held up by the man before him is
			# walked past by his slot, and sets off after it, and a man knocked back against the
			# march turns to it at his own acceleration.
			if inbound >= max_inbound and carried_on(unit._sim_body_vel[i],
					new_vel - dir * inbound, accel_i * delta):
				step_vel -= dir * (inbound - max_inbound)
				# The body arrives on slot this tick: use step_vel (clamped to dist/delta) to advance
				# the body onto the slot this tick, and zero the arrival component along dir for the
				# post-step stored velocity so leftover arrival speed does not coast past the slot on
				# subsequent ticks.
				new_vel = step_vel - dir * max_inbound
		# A man keeping on his men cannot walk into the men beside him in his file and rank, as they
		# stood when the tick began: the man ahead of and behind him in his file, the man he dresses
		# on, and the men who dress on him (SoldierKeeping.dressed_on). He may go round such a man or
		# with him (closing_on), so a man drawing away as fast as he comes on does not stop him. A push
		# from outside the block, a friendly block's men pressing on its flank (SoldierSteering),
		# cannot drive him into either neighbour in his rank: his body stands against them. They touch
		# at the standoff's own contact distance, which close orders pack under two bodies' width.
		if keeps_i:
			# Sides 0-2 are his leader, follower and dressing man; the rest the men dressing on him.
			# keeps holds only for a keeping built on these n men, whose dressed_start has n + 1.
			var first: int = keep_dressed_start[i]
			var last: int = keep_dressed_start[i + 1]
			for side in range(3 + last - first):
				var other: int = keep_leaders[i] if side == 0 else (keep_followers[i] if side == 1 \
						else (keep_dressers[i] if side == 2 else keep_dressed_by[first + side - 3]))
				if other >= 0 and other < n:
					var closing: Vector2 = closing_on(keep_bodies[i], step_vel, keep_bodies[other],
							keep_vels[other], keep_contact)
					step_vel -= closing
					# The guide's clamp above may have left the two apart: what he keeps is trimmed by
					# its own way toward that man, so he is never sent back from him.
					new_vel -= closing if keeper else closing_on(keep_bodies[i], new_vel,
							keep_bodies[other], keep_vels[other], keep_contact)
		# Lane follower forward speed cap: prevent sprinting through a friendly body directly ahead in the file lane:
		elif file_front_neighbor.size() == n:
			var speed_sq: float = step_vel.length_squared()
			if speed_sq > 0.01:
				var my_speed: float = sqrt(speed_sq)
				var v_dir: Vector2 = step_vel / my_speed
				var my_pos: Vector2 = unit._sim_soldier_pos[i]
				var min_follow_dist: float = two_bodies * LANE_FOLLOWER_DIST_MULT
				var max_lat_dist: float = body_radius * LANE_FOLLOWER_LATERAL_MULT
				# Bounded O(1) check against resolved file-column neighbors:
				var prev_file_idx: int = file_front_neighbor[i]
				var next_file_idx: int = file_rear_neighbor[i]
				if prev_file_idx >= 0 and prev_file_idx < n:
					var other_pos: Vector2 = unit._sim_soldier_pos[prev_file_idx]
					var d_fwd: float = (other_pos - my_pos).dot(v_dir)
					if d_fwd > 0.0 and d_fwd < min_follow_dist:
						var d_lat: float = absf((other_pos - my_pos).cross(v_dir))
						if d_lat < max_lat_dist:
							var other_fwd_speed: float = maxf(0.0, unit._sim_body_vel[prev_file_idx].dot(v_dir))
							if my_speed > other_fwd_speed:
								var excess: float = my_speed - other_fwd_speed
								step_vel -= v_dir * excess
								new_vel -= v_dir * excess
								my_speed = other_fwd_speed
				if next_file_idx >= 0 and next_file_idx < n:
					var other_pos: Vector2 = unit._sim_soldier_pos[next_file_idx]
					var d_fwd: float = (other_pos - my_pos).dot(v_dir)
					if d_fwd > 0.0 and d_fwd < min_follow_dist:
						var d_lat: float = absf((other_pos - my_pos).cross(v_dir))
						if d_lat < max_lat_dist:
							var other_fwd_speed: float = maxf(0.0, unit._sim_body_vel[next_file_idx].dot(v_dir))
							if my_speed > other_fwd_speed:
								var excess: float = my_speed - other_fwd_speed
								step_vel -= v_dir * excess
								new_vel -= v_dir * excess
								my_speed = other_fwd_speed
		# In-transit same-unit standoff velocity applied along pair axis: applied to step_vel
		# (this tick's actual displacement) only, deliberately NOT folded into new_vel (the
		# velocity persisted into next tick's friction/move_toward baseline). Sep_vels is
		# recomputed fresh every tick from current positions, so a pair that is still too
		# close keeps getting pushed apart every tick regardless; folding it into new_vel as
		# well would instead carry the push forward as stored momentum for move_toward to
		# decay back out of at body_accel's bounded rate even after the pair has separated,
		# which overshoots each body past its own slot and turns the settle into a multi-tick
		# oscillation -- measured: doing so breaks
		# test_infantry_respreads_after_melee_exit.gd's 90-tick settle-streak requirement
		# outright, even though it changes nothing test_soldier_bodies.gd's own standoff
		# tests check for.
		var sep: Vector2 = sep_vels[i] if not sep_vels.is_empty() else Vector2.ZERO
		if sep != Vector2.ZERO:
			step_vel += sep

		# Cap individual soldier speed to this unit's own jog pace while the unit is
		# stationary: during the reform hold phase AND whenever a formation reshape
		# (frontage change, centre pivot) plays out on an idle unit. A marching unit is
		# exempt — its bodies need to keep up with moving slots — so the cap only
		# applies when state == IDLE. A block keeping on its men marches while it reads IDLE (its
		# guide walks his path at guide_gait), so its men are exempt as a marching block's are.
		if (unit._reform_holding() or unit.state == Unit.State.IDLE) and not keeps_i:
			var facing: Vector2 = unit._sim_soldier_facing[i] if i < unit._sim_soldier_facing.size() \
					else unit.facing
			var pace: float = SoldierRideHome.pace(unit, i) if riders_back else unit.jog_speed
			# backward he goes no faster than any man of the block, whatever his pace
			var back_frac: float = unit.back_speed_fraction * unit.jog_speed / maxf(pace, MIN_DIST)
			step_vel = _cap_body_speed_vec(step_vel, facing, pace, back_frac)
			new_vel = _cap_body_speed_vec(new_vel, facing, pace, back_frac)
		unit._sim_body_vel[i] = new_vel
		# Final physical ceiling, applied after every adjustment above and to every body
		# alike (marching, engaged, idle/reforming): a man cannot exceed his own top pace (his
		# sprint, `top_pace` above; a routed man is stepped by SoldierFlightStep) by more than a
		# hard margin no matter how fast his slot is receding out from under him.
		# The arrival term above is already capped at jog pace, but the march feed-forward
		# stacks on top of it with no cap of its own, so only this clamp on the FULLY
		# INTEGRATED velocity bounds their sum -- see Unit.superphysical_speed_frac. Floored at
		# pre_tick_speed (above) rather than a flat top_pace * frac, so this clamp only ever
		# bounds speed THIS tick's own steering adds -- it never re-clamps a body already
		# coasting faster than the floor from an external impulse. A knockback -- especially
		# ORDER_KNOCKBACK_FOCUS's knockback_push_indefinite variant, which deliberately drives a
		# body up to SoldierCombat.KNOCKBACK_FOCUS_INDEFINITE_SPEED_CAP (200 wu/s), well past any
		# unit's own move_speed * frac -- sets _sim_body_vel directly via
		# SoldierCombat.capped_knockback_velocity() outside this loop; without the floor, the very
		# next tick's superphysical clamp would slam that legitimate push straight back down,
		# defeating the whole "coast much further than a normal push" point of the stance.
		var superphysical_cap: float = maxf(
			top_pace * unit.superphysical_speed_frac, pre_tick_speed)
		unit._sim_body_vel[i] = unit._sim_body_vel[i].limit_length(superphysical_cap)
		if riders_back and not unit._per_soldier_facing and SoldierRideHome.riding_home(unit, i):
			unit._sim_soldier_facing[i] = SoldierRideHome.heading(unit._sim_soldier_facing[i],
					unit._sim_body_vel[i], (own_slot - unit._sim_soldier_pos[i]).length(),
					unit.facing, unit.rank_pitch_wu(), delta)
		# The same-unit contact wins over his own drive under the ceiling, as for a free-running
		# man (with_contact): shortening the sum would shorten the push and the stop with it, and
		# a man at his top pace would ride on into a friend (a rider at the gallop reached 1.27 wu
		# from another that way).
		unit._sim_soldier_pos[i] += with_contact(step_vel - sep, sep, superphysical_cap) * delta
		# Tell the render a body actually moved this tick, so _process can skip the
		# MultiMesh rewrite while a block sits at rest (REST_SPEED is well below visible).
		if unit._sim_body_vel[i].length_squared() > REST_SPEED * REST_SPEED:
			unit._render_dirty = true

	# One arrival integration per body, each with exactly one `to_slot.length()`.
	SimOps.add(SimOps.BODY_STEP, n)
	SimOps.add(SimOps.SQRT_EVAL, n)
	if not free.is_empty():
		for i in range(n):
			if (pursuing and SoldierPursuitStep.chasing(unit, i)) or (pulling and unit.pulling_up(i)):
				unit._sim_soldier_pos[i] = free[0][i]
				unit._sim_body_vel[i] = free[1][i]
	FallenMan.lie(unit, down, stood, went, delta)   # a man who is down goes to no place
	if standing != null:
		StepRound.hold(standing, unit, stood)
	_keep_out_of_terrain(unit, n, terrain_guard, delta)


## The part of velocity `vel`, of a man at `my_pos`, that carries him into a man at `other_pos`
## moving at `other_vel` while the two touch (stand nearer than `contact`): his own speed toward
## that man beyond the speed that man draws away from him at. It only ever trims his own motion,
## never adds to it, so a man walked into is not pushed; what is left takes him round the man or
## along with him, never through him.
## native/src/ copies this in C++ (native/README.md): change both together.
static func closing_on(my_pos: Vector2, vel: Vector2, other_pos: Vector2, other_vel: Vector2,
		contact: float) -> Vector2:
	var gap: Vector2 = other_pos - my_pos
	var d: float = gap.length()
	if d >= contact or d <= 0.0:
		return Vector2.ZERO
	var toward: Vector2 = gap / d
	return toward * maxf(0.0, vel.dot(toward) - maxf(0.0, other_vel.dot(toward)))


## The distance under which two men of `unit` stand in contact: STANDOFF_MIN_SEP_FRAC of the
## nearer of two bodies' width and the tightest pitch the order packs them to, since close orders
## (a shield wall, a testudo) pack men nearer than two bodies.
static func standoff_min_sep(unit: Unit) -> float:
	var file_pitch: float = unit.file_pitch_wu()
	var rank_pitch: float = unit.rank_pitch_wu()
	var min_pitch: float = minf(file_pitch, rank_pitch) if rank_pitch > 0.0 else file_pitch
	return STANDOFF_MIN_SEP_FRAC * minf(unit.soldier_body_radius() * 2.0, min_pitch)


## Whether a man who went at `vel` can go on at `landed` a tick later: no faster than he went by more
## than the speed `gain` his legs can add in the tick, and if it takes him back the way he came, no
## faster than they add from a stand.
## native/src/ copies this in C++ (native/README.md): change both together.
static func carried_on(vel: Vector2, landed: Vector2, gain: float) -> bool:
	return landed.length() <= (vel.length() if vel.dot(landed) >= 0.0 else 0.0) + gain


## The extra acceleration (world units/s^2) each unengaged body may take this tick: the rate
## the march velocity it is fed forward changed since the last step (Unit._body_march_ff_prev),
## capped at Unit.march_share_max_accel_mult times `body_accel`. A body's own velocity
## changes at body_accel (unit.accel, raised to BODY_ACCEL_FLOOR), while the march ramps its
## slots at unit.accel, so without this share a man behind his slot spends all or most of
## body_accel keeping pace with the accelerating slot and gains on it little or not at all.
## With it he keeps pace on the share and closes on the slot at his full body_accel. The
## rate is of the whole velocity vector, so a heading swing counts toward it, but only on a
## step whose march speed has not dropped by more than rounding (SAME_SPEED_SLACK), so a
## swing at a steady speed grants it on every step. While the march runs at a steady velocity the
## share is zero, and step() grants it only to a man well off his slot (march_share_frac), so a block marching
## in good order moves exactly as before. That gate matters: without it the share also took
## up the small lag kinetic friction leaves a body behind an accelerating march, so every
## charge and pursuit closed faster than before. step() grants the share only on an orderly
## march (Unit._body_march_orderly): never on a pursuit, a charge, a
## combat approach or a hasty move. A march that slows grants none either: pulling up is not
## what leaves a man behind, and a man braking harder than the neighbour behind him in his
## file was run into (sprint_reshape's 180-degree reversal: two men of one file 0.14 wu
## apart as the block pulled up, 2.65 without the share). The cap keeps a march that turns
## sharply in one tick (the first step after a far-tier return) from granting more than a
## set multiple of a body's ordinary acceleration (at the default of 1, no more than double
## it in all).
static func march_accel_budget(unit: Unit, march_vel: Vector2, body_accel: float,
		delta: float) -> float:
	if delta <= 0.0:
		return 0.0
	if march_vel.length_squared() < unit._body_march_ff_prev.length_squared() * (1.0 - SAME_SPEED_SLACK):
		return 0.0
	return minf((march_vel - unit._body_march_ff_prev).length() / delta,
			body_accel * maxf(unit.march_share_max_accel_mult, 0.0))


## How much of march_accel_budget a body `dist` from its own slot takes, 0 to 1: none
## within `from_pitches` file pitches of the slot, all of it from `full_pitches` out, and a
## straight ramp between. A man on or near his slot already keeps pace with it, so he moves
## exactly as he did before the share existed and a block marching in good order is
## untouched; only a man well off his slot, walking back to it, gets the extra.
## native/src/ copies this in C++ (native/README.md): change both together.
static func march_share_frac(dist: float, pitch: float, from_pitches: float,
		full_pitches: float) -> float:
	var lo: float = pitch * from_pitches
	var hi: float = pitch * full_pitches
	if dist <= lo:
		return 0.0
	if hi <= lo or dist >= hi:
		return 1.0
	return (dist - lo) / (hi - lo)


## One tick of a rallied unit's men pulling up from their flight (Unit._sim_pulling_up), each on
## his own: a man at no more than a jog who can stop at his place by the slotted step's own braking
## (stops_short) stops pulling up and walks there on that step; any other slows along his own run at `rate` (world units/s^2, his braking
## rate), faces it, and runs on at what he kept, and the same body contact as a pursuing rider's
## (standoff_free) keeps two men who meet from running through each other. A rider riding a runner
## down (SoldierPursuitStep.chasing) is passed over: the chase steps him, and once its ride holds
## him at its pace rather than slowing him toward it he stops pulling up (SoldierPursuitStep.step).
## The array empties once no man pulls up.
static func pull_up(unit: Unit, n: int, rate: float, delta: float) -> void:
	if unit._sim_pulling_up.size() != n:
		unit._sim_pulling_up.resize(n)   # a man added since the rally walks to his place
	var jog_sq: float = unit.jog_speed * unit.jog_speed
	var last_step: float = rate * delta
	var cap: float = unit.move_speed * unit.superphysical_speed_frac
	var contact := PackedVector2Array()
	var left: int = 0
	for i in range(n):
		if unit._sim_pulling_up[i] == 0:
			continue
		var speed_sq: float = unit._sim_body_vel[i].length_squared()
		if speed_sq <= jog_sq and (speed_sq <= last_step * last_step or stops_short(unit, i)):
			unit._sim_pulling_up[i] = 0
			continue
		left += 1
		if SoldierPursuitStep.chasing(unit, i):
			continue   # stepped by the chase, once; it ends his pulling up at its pace
		if contact.is_empty():
			contact = standoff_free(unit, n, cap)
		var v: Vector2 = unit._sim_body_vel[i].move_toward(Vector2.ZERO, rate * delta)
		unit._sim_body_vel[i] = v
		var shove: Vector2 = contact[i] if not contact.is_empty() else Vector2.ZERO
		unit._sim_soldier_pos[i] += with_contact(v, shove, maxf(cap, v.length())) * delta
		if v.length_squared() > REST_SPEED * REST_SPEED:
			unit._sim_soldier_facing[i] = v.normalized()   # stopped dead, he keeps his facing
	if left == 0:
		unit._sim_pulling_up = PackedByteArray()
	unit._render_dirty = true


## Whether man `i` of a rallied unit, slowing at the slotted step's braking rate, comes to rest no
## farther along his run than his place (Unit._sim_to_place, as his last step left it). That step
## halts a man on his place at whatever speed he still has, so one who comes on too fast for it
## brakes from his run first, past his place if need be, and walks back. A marching block's
## place moves on ahead of him, and before his first step he has none: either counts as room.
static func stops_short(unit: Unit, i: int) -> bool:
	if i >= unit._sim_to_place.size() or unit._approach_velocity != Vector2.ZERO:
		return true
	var v: Vector2 = unit._sim_body_vel[i]
	var room: float = maxf(0.0, unit._sim_to_place[i].dot(v.normalized()))
	return v.length_squared() <= 2.0 * body_brake_accel_for(unit) * room


## The rate this unit's bodies may shed speed at: their ordinary max(unit.accel,
## BODY_ACCEL_FLOOR).
static func body_brake_accel_for(unit: Unit) -> float:
	return maxf(unit.accel, BODY_ACCEL_FLOOR)


## One tick of a body's velocity toward `desired`, with the part of the change that opposes
## the body's current motion (braking) bounded by `brake_accel` and the rest (speeding up,
## or turning) by the ordinary `accel`.
static func brake_biased_step(vel: Vector2, desired: Vector2, accel: float, brake_accel: float,
		delta: float) -> Vector2:
	var change: Vector2 = desired - vel
	if vel.length_squared() < 0.0001:
		return vel.move_toward(desired, accel * delta)
	var brake_dir: Vector2 = -vel.normalized()
	var along: float = change.dot(brake_dir)
	if along <= 0.0:
		return vel.move_toward(desired, accel * delta)
	var brake: Vector2 = brake_dir * along
	var rest: Vector2 = change - brake
	return vel + brake.limit_length(brake_accel * delta) + rest.limit_length(accel * delta)


## Which bodies already stand inside impassable terrain itself (the rects as drawn, not
## grown) before this tick's integration: {"grown": the rects grown by the body radius,
## "inside": one flag per body}. Empty on a map with no block terrain, which turns the
## backstop off.
static func _terrain_entry_guard(unit: Unit, n: int) -> Dictionary:
	var field: PathField = PathField.for_unit(unit)
	if field == null or not field.has_block_terrain():
		return {}
	var drawn: Array[Rect2] = field.block_rects()
	var inside := PackedByteArray()
	inside.resize(n)
	var native: RefCounted = NativeSim.bodies()
	if native != null:
		inside = native.inside(unit._sim_soldier_pos, drawn)
	else:
		for i in range(n):
			inside[i] = 1 if PathField.inside_any_rect(unit._sim_soldier_pos[i], drawn) else 0
	SimOps.add(SimOps.TERRAIN_PROJECT, n * drawn.size())
	return {"grown": field.grown_block_rects(unit.soldier_body_radius()), "inside": inside,
			"bounds": field.field_bounds()}


## Hard backstop against impassable terrain, applied after the integration above so it has
## the last word on every body this tick: a body that ends the tick within its own body
## radius of `block` terrain is placed back on the edge of that margin, and the part of its
## velocity still heading in is dropped so it does not press straight back. Order validation
## keeps a destination's footprint clear, but contact forces, casualty reflow and a wheel's
## sweep move bodies without an order, and this catches all of them. A body that began the
## tick inside the terrain itself (a block spawned overlapping a hill) is left alone: ejecting
## a whole overlapping block at once would stack every body that differs only along the
## ejection axis onto one point, and holding it in place would pin the block to the rock.
## Body positions are parent-local while the terrain rects are in the Battle's frame; the
## two coincide while the Battle sits at the origin, as every other terrain query assumes.
## A block held with slots inside the margin is pressed back onto the edge every tick by a
## small creep; only a push longer than one tick's travel at REST_SPEED (the speed below
## which the integration above treats a body as at rest) raises the render flag, so that
## held block lets the render idle.
## `guard` is _terrain_entry_guard's result; empty (no block terrain) makes this a no-op.
static func _keep_out_of_terrain(unit: Unit, n: int, guard: Dictionary, delta: float) -> void:
	if guard.is_empty():
		return
	var grown: Array[Rect2] = guard["grown"]
	var inside: PackedByteArray = guard["inside"]
	var bounds: Rect2 = guard["bounds"]
	var visible_push: float = REST_SPEED * delta
	var moved_visibly := false
	var pushed: int = 0
	var checked: int = inside.count(0)
	# A man clear of every rect stays where he is, so where C++ finds the others, only they are read.
	var native: RefCounted = NativeSim.bodies()
	var near: Variant = range(n) if native == null \
			else native.on_or_inside(unit._sim_soldier_pos, grown, inside)
	for i: int in near:
		if inside[i] != 0:
			continue
		var p: Vector2 = unit._sim_soldier_pos[i]
		var q: Vector2 = PathField.push_out_of_rects(p, grown, 4, bounds)
		if q == p:
			continue
		unit._sim_soldier_pos[i] = q
		BodyStep.held_off(unit, i, q - p)
		var push: float = p.distance_to(q)
		var outward: Vector2 = (q - p) / push
		if push > visible_push:
			moved_visibly = true
		var v: Vector2 = unit._sim_body_vel[i]
		var into: float = v.dot(outward)
		if into < 0.0:
			unit._sim_body_vel[i] = v - outward * into
		pushed += 1
	if moved_visibly:
		unit._render_dirty = true
	# One rect test per checked body per rect (first sweep); one normalization per body moved.
	SimOps.add(SimOps.TERRAIN_PROJECT, checked * grown.size())
	SimOps.add(SimOps.SQRT_EVAL, pushed)


## A routing man's desired velocity near impassable terrain. He looks ahead two ways: along
## the run he is carrying (his velocity `vel`), as far as he covers while shedding that speed
## at `accel`, plus one tick; and along where he wants to go (`desired`), as far as one tick
## takes him. If either look meets one of `grown` (the rects grown by the body radius), the
## part of `desired` heading into the face it meets is turned along that face: toward the
## side `goal` lies on when the goal is on his own side of the face, and otherwise toward the
## end that makes the shorter way round to `goal` -- counting, for an end whose straight line
## on to `goal` would cross the rect, the way on round its far corner. A routed man's goal is
## a point far along his own line of flight (SoldierFlightStep). He veers off the rock
## while he can still turn, instead of running onto it and standing there: the hard backstop
## (_keep_out_of_terrain) stops a body dead in the direction of the rock, and a man stopped
## dead takes as long to pick up the flight again as it took him to reach it. The second look
## keeps a man already standing at the face from pressing into it. `desired` unchanged when
## both looks clear every rect, or when he already wants to run away from the face met.
## Deterministic and replay-safe; counts its own rect clips and square roots in SimOps.
static func router_terrain_avoid(pos: Vector2, vel: Vector2, goal: Vector2, desired: Vector2,
		grown: Array[Rect2], accel: float, delta: float) -> Vector2:
	var speed: float = vel.length()
	var want: float = desired.length()
	var sqrts: int = 2
	var clips: int = 0
	var best: float = INF
	var hit := Rect2()
	var entry := Vector2.ZERO
	if speed > 0.0 and accel > 0.0:
		var reach: float = speed * speed / (2.0 * accel) + speed * delta
		var ahead: Vector2 = pos + vel * (reach / speed)
		for g in grown:
			clips += 1
			var t: float = PathField.segment_rect_entry(pos, ahead, g)
			if t * reach < best:
				best = t * reach
				hit = g
				entry = pos.lerp(ahead, t)
	if want > 0.0 and delta > 0.0:
		var step_end: Vector2 = pos + desired * delta
		for g in grown:
			clips += 1
			var t: float = PathField.segment_rect_entry(pos, step_end, g)
			if t * want * delta < best:
				best = t * want * delta
				hit = g
				entry = pos.lerp(step_end, t)
	SimOps.add(SimOps.TERRAIN_PROJECT, clips)
	if not is_finite(best):
		SimOps.add(SimOps.SQRT_EVAL, sqrts)
		return desired
	# The face met: the one the entry point lies on (the nearest, for a point on a corner),
	# its outward normal, and its two ends.
	var gap_left: float = absf(entry.x - hit.position.x)
	var gap_right: float = absf(hit.end.x - entry.x)
	var gap_up: float = absf(entry.y - hit.position.y)
	var gap_down: float = absf(hit.end.y - entry.y)
	var outward := Vector2.LEFT
	var end_a: Vector2 = hit.position
	var end_b := Vector2(hit.position.x, hit.end.y)
	var nearest: float = gap_left
	if gap_right < nearest:
		nearest = gap_right
		outward = Vector2.RIGHT
		end_a = Vector2(hit.end.x, hit.position.y)
		end_b = hit.end
	if gap_up < nearest:
		nearest = gap_up
		outward = Vector2.UP
		end_a = hit.position
		end_b = Vector2(hit.end.x, hit.position.y)
	if gap_down < nearest:
		outward = Vector2.DOWN
		end_a = Vector2(hit.position.x, hit.end.y)
		end_b = hit.end
	var inward_part: float = -desired.dot(outward)
	if inward_part <= 0.0:
		SimOps.add(SimOps.SQRT_EVAL, sqrts)
		return desired
	var toward_a: bool
	var side: float = (goal - pos).dot(end_a - end_b)
	if goal.dot(outward) >= end_a.dot(outward) and side != 0.0:
		# His goal is on his own side of the face: he only has to stop running into it, so
		# he turns toward the side his goal lies on.
		toward_a = side > 0.0
	else:
		# His goal lies beyond the face: the shorter way round, by either end. Each end's far
		# corner is the same corner of the rect on its opposite face.
		var depth: float = absf(hit.size.dot(outward))
		var via_a: float = pos.distance_to(end_a) \
				+ _way_round(end_a, end_a - outward * depth, goal, hit)
		var via_b: float = pos.distance_to(end_b) \
				+ _way_round(end_b, end_b - outward * depth, goal, hit)
		sqrts += 8
		SimOps.add(SimOps.TERRAIN_PROJECT, 2)
		toward_a = via_a <= via_b
	var along: Vector2 = (end_a - end_b) if toward_a else (end_b - end_a)
	var along_len: float = along.length()
	sqrts += 1
	SimOps.add(SimOps.SQRT_EVAL, sqrts)
	if along_len <= 0.0:
		return desired
	return desired + outward * inward_part + along * (inward_part / along_len)


## How far it is from `corner` (one end of a face of `rect`) on to `goal`: straight there,
## unless that line would cross the rect's interior, in which case on round `far` (the same
## end's corner on the rect's opposite face) first. Always three square roots and one rect
## clip, so the caller can count them.
static func _way_round(corner: Vector2, far: Vector2, goal: Vector2, rect: Rect2) -> float:
	var direct: float = corner.distance_to(goal)
	var round_far: float = corner.distance_to(far) + far.distance_to(goal)
	if PathField.segment_intersects_rect(corner, goal, rect.grow(-INTERIOR_EPS)):
		return round_far
	return direct


## Cap a stationary/reforming body's velocity to its unit's jog pace, but to the slower
## backward pace (jog_speed * back_speed_fraction) when the body is moving BACKWARD
## relative to its own facing. "Backward" is a negative velocity component along the
## soldier's facing; a body stepping forward or purely sideways keeps the full jog cap.
## The backward component along the facing axis is capped to the slower pace while the
## sideways component stays free, so a rear rank backing into a new slot is slower than a
## front rank stepping forward -- exactly the maneuver asymmetry the stat models. A final
## jog_speed limit on the recombined vector keeps total speed within the jog ceiling, so a
## body moving diagonally backward-and-sideways never exceeds jog overall (the backward
## axis just eats a bigger share of that budget). Pure function of the body's velocity and
## facing; no RNG, order-free -- replay-safe.
## native/src/ copies this in C++ (native/README.md): change both together.
static func _cap_body_speed_vec(vel: Vector2, facing: Vector2, jog_speed: float, back_speed_fraction: float) -> Vector2:
	# facing is always a unit vector -- every assignment site in Unit.gd normalises it
	# (dir.normalized(), Vector2.from_angle, rotation ops, the axis constants) -- so the
	# facing * forward_component projection below is exact. Guard the degenerate zero case.
	if facing.length_squared() < 0.0001:
		return vel.limit_length(jog_speed)
	# A body moving forward or sideways (non-negative facing component) uses the full jog
	# cap. Only a body whose motion leans backward -- against its facing -- is capped slower.
	var forward_component: float = vel.dot(facing)
	if forward_component >= 0.0:
		return vel.limit_length(jog_speed)
	# Split the velocity into its along-facing (backward) part and its sideways part, cap the
	# backward part to the slower pace, then re-limit the sum to jog so total speed stays
	# within the jog ceiling even for a diagonal backward-and-sideways body.
	var back_cap: float = jog_speed * back_speed_fraction
	var along: Vector2 = facing * forward_component            # points backward (component < 0)
	var side: Vector2 = vel - along
	if along.length_squared() > back_cap * back_cap:
		along = along.normalized() * back_cap
	return (along + side).limit_length(jog_speed)


## Applies in-transit same-unit standoff separation for crowding bodies within a regiment.
## Repels living, non-broken, unengaged pairs closer than min_sep with symmetric velocity
## along the pair axis. A FIGHTING regiment always runs this pass: the per-body is_engaged
## skip below (scoped to the front body_tier_soldier_indices() ranks) already excludes the
## bodies actually in contact, so the unengaged rear bulk of a fighting regiment still gets
## policed for crowding -- e.g. post-impact stacking behind a routing enemy the front rank
## cannot reach. Every other state runs it through a REFORM hold, inside
## unit._standoff_settle_until_tick's window, armed by the re-slot events (set_formation,
## set_frontage, reform_ranks) whose file-crossing this pass exists to police, and while any
## unengaged man stands more than Unit.standoff_off_slot_pitches file pitches off his slot
## (_any_body_off_slot), when men walking back to their slots can walk through each other --
## see the gate right below the deliberate-pass-through check for why a march in good order
## never needs the full scan.
## native/src/ copies this in C++ (native/README.md): change both together.
static func _separate_same_unit(unit: Unit, n: int, target_slots: PackedVector2Array, is_engaged: PackedByteArray, delta: float) -> PackedVector2Array:
	if unit.state == Unit.State.ROUTING or n < 2 or delta <= 0.0:
		return PackedVector2Array()

	# Same-unit standoff is gated off whenever soldiers deliberately pass through each other
	# along file lanes: an in-place maneuver turn/wheel (rigid rotation, no crossing to
	# resolve), or a still-in-flight mirror reform (an about-face fold whose bodies have not
	# yet reached their re-squared slots -- the reflection genuinely crosses files through the
	# block).
	#
	# A REFORM leaf hold is not a pass-through, in or out of good order, and the pass runs for
	# the whole of it. Its men walk each straight at his own slot, from wherever a fight, a
	# march or the re-slot left them, and nothing about the hold routes them along file lanes.
	# With the pass gated off they walked through each other: an archer block re-forming after
	# a fight that had scrambled it (the showcase clip's uid 7) brought two men within 0.87 wu,
	# against 9 wu for two bodies. Nor does a block whose men all stand within a file pitch of
	# their slots hold apart on its own: one man standing on his neighbour's slot, the
	# neighbour half a pitch beside him, is exactly a pitch off, and when the two trade places
	# they cross head on (a checkerboard reform hold brought such a pair within 0.51 wu). What
	# a hold does need, bodies that file past one another on purpose, is the mirror clause's
	# case, and a block still crossing in a mirror reform keeps its gate there.
	#
	# The bare _formation_mirror_x flag is NOT the right test: it stays armed until the next
	# fresh order, long after any traversal finished -- including a hold_ground reform, which
	# re-squares with every man already on his post-reflection slot. Qualifying it with
	# "bodies have not yet settled onto their slots" (_reform_bodies_settled()) scopes the
	# gate to the genuine in-flight crossing and drops out once arrival catches up.
	#
	# Deliberately does NOT gate a frontage reshape (DUPLICATIO/EXPLICATIO file-doubling):
	# a reshape's lateral file crossing is exactly the crowding this pass exists to police.
	# Gating it off let bodies pass fully through each other with zero clearance instead
	# (measured: worst-case nnd collapsed from ~2.2 wu to ~0.13 wu on demos/inputs/
	# file-doubling.json), worse than the near-miss standoff was meant to fix.
	if unit.is_maneuver_turning() \
			or (unit._formation_mirror_x and not unit._reform_bodies_settled()):
		return PackedVector2Array()

	# An ordinary march never brings the settled gate below into play: target_slots moves
	# with the unit every tick, so a marching body is never within ARRIVE_EPS of it and
	# any_unsettled stays true forever -- paying the spatial-hash bucketing and neighbor scan
	# below on every tick for every marching unit buys nothing, since bodies marching in
	# formation already sit at min_pitch spacing, safely outside min_sep. Confine the pass to
	# the windows that actually matter: while a re-slot could still be crossing files
	# (unit._standoff_settle_until_tick, armed by set_formation/set_frontage/reform_ranks the
	# moment they re-slot the block -- see that field's own doc comment), or while FIGHTING,
	# whose unengaged rear ranks can go on stacking behind a front rank pinned against a
	# routing enemy for as long as the fight lasts and so are never covered by a settle
	# window at all. A REFORM hold is a third window, for the reason given above.
	#
	# A block out of good order outside all three windows is the exception: one whose men a march
	# has left strung out (a heading turn on the march, a block marching off scrambled from a
	# fight) has them walking back, each straight at his own slot, and with nothing keeping two
	# men of the block apart, a man walking back from far off walks through one nearer his slot
	# who stands on that line (the support clip's cavalry squadron: two riders 17 and 57 wu off
	# their slots came within 0.56 wu of each other as the farther one passed). So the pass also
	# runs while any unengaged man stands more than unit.standoff_off_slot_pitches file pitches off
	# his slot.
	var holding: bool = unit._reform_holding()
	if not holding and unit.state != Unit.State.FIGHTING \
			and Engine.get_physics_frames() > unit._standoff_settle_until_tick \
			and not _any_body_off_slot(unit, n, target_slots, is_engaged,
					unit.standoff_off_slot_pitches * unit.file_pitch_wu()):
		return PackedVector2Array()

	var min_sep: float = standoff_min_sep(unit)
	if min_sep <= STANDOFF_MIN_SEP_FLOOR:
		return PackedVector2Array()

	# Engaged bodies are skipped so in-transit standoff never fights SoldierEnemyContact knockback during a press.
	var is_settled: PackedByteArray = PackedByteArray()
	is_settled.resize(n)
	var arrive_eps_sq: float = ARRIVE_EPS * ARRIVE_EPS
	var any_unsettled: bool = false

	var native: RefCounted = NativeSim.bodies()
	if native != null:
		is_settled = native.settled(unit._sim_soldier_pos, target_slots, unit._sim_soldier_hp,
				unit._sim_soldier_broken, is_engaged, n, arrive_eps_sq)
		any_unsettled = not is_settled.is_empty()
	for i in range(n if native == null else 0):
		if i < unit._sim_soldier_hp.size() and unit._sim_soldier_hp[i] <= 0.0:
			continue
		if unit._sim_soldier_broken.size() > i and unit._sim_soldier_broken[i] != 0:
			continue
		if not is_engaged.is_empty() and is_engaged[i] == 1:
			continue
		if i < target_slots.size() and (unit._sim_soldier_pos[i] - target_slots[i]).length_squared() <= arrive_eps_sq:
			is_settled[i] = 1
		else:
			any_unsettled = true

	# When all active bodies sit on their slots, no in-transit pairs exist to separate:
	if not any_unsettled:
		return PackedVector2Array()

	# Each man's part is bounded by his own paces, whatever his unit is doing: he steps aside no
	# faster than his jog (nor than STANDOFF_MAX_SPEED, the lower for every type but the
	# Spearmen), and his closing on another man is stopped up to his own top pace.
	# Two men of a standing block who walk back to their places meet as two of a marching one do.
	var max_sep_speed: float = minf(STANDOFF_MAX_SPEED, unit.jog_speed)
	var stop_cap: float = unit.move_speed * unit.superphysical_speed_frac
	# A pair still closing inside the contact band has its closing stopped as well (see
	# STANDOFF_CONTACT_SEP_FRAC) when one of the two is walking back to his place: farther off it
	# than the distance that marks a block out of good order above, and not in the press of a
	# fight (SoldierPress): a man held there by the fight is not walking back.
	# Its stopping reaches a man's own top pace.
	# TODO(#1954): a man is off his place by where his slot on the grid lies, as the hold's own
	# trigger above reads it; a unit that falls in on its own men retires the slot reading.
	# Each man is read only when a pair of his inside the band asks (SoldierOffPlace). With no
	# fighting men filed this frame, they are filed here, as SoldierPress.mask would file them, when
	# any man stands far off his place.
	var off_sq: float = pow(unit.standoff_off_slot_pitches * unit.file_pitch_wu(), 2.0)
	var off_place := SoldierOffPlace.reading(unit, n, target_slots, off_sq)
	if not SoldierPress.filed_now() and off_place.any_far_off():
		SoldierPress.file_for(unit)
	return _standoff_pairs(unit, n, is_engaged, is_settled, off_place, min_sep, max_sep_speed,
			stop_cap)


## Body contact for men who run free of any slot: a pursuing rider (SoldierPursuitStep) and a
## rallied man pulling up (pull_up). The same pair pass as _separate_same_unit, with
## no slot to be settled on, so every living, unbroken pair closer than min_sep is pushed
## apart, and with the contact band on, so a pair still closing inside it has its closing
## cancelled. `man_cap` is both the push at full overlap and the most the stopping of his closing
## may change one man's speed by, each held to it apart, so the two together may reach twice it:
## his own top pace, since two riders closing at a gallop must be parted
## at a gallop; the standoff's walking push (STANDOFF_MAX_SPEED) let a rider turning onto the
## runner his friend rode at close inside a quarter of a body. Returns the per-man
## velocities, applied to that tick's displacement only, as step() applies its own.
static func standoff_free(unit: Unit, n: int, man_cap: float) -> PackedVector2Array:
	if n < 2:
		return PackedVector2Array()
	var min_sep: float = standoff_min_sep(unit)
	if min_sep <= STANDOFF_MIN_SEP_FLOOR:
		return PackedVector2Array()
	var none_settled := PackedByteArray()
	none_settled.resize(n)
	# A man with no place is never on it.
	return _standoff_pairs(unit, n, PackedByteArray(), none_settled, SoldierOffPlace.every_man(),
			min_sep, man_cap, man_cap)


## A free-running man's velocity for this tick's displacement: his own `vel` plus the body
## contact `shove` (standoff_free), held under `cap`. The contact wins: when the sum would
## exceed the cap, his own drive is cut back (scaled toward zero) until it fits, rather than
## the sum being shortened, which would also shorten the shove and let a galloping man ride
## on into a friend. A shove that alone exceeds the cap is held to it.
## native/src/ copies this in C++ (native/README.md): change both together.
static func with_contact(vel: Vector2, shove: Vector2, cap: float) -> Vector2:
	if (vel + shove).length_squared() <= cap * cap:
		return vel + shove
	if shove.length_squared() >= cap * cap:
		return shove.limit_length(cap)
	# The largest s in [0, 1] with |s * vel + shove| = cap: the root of
	# |vel|^2 s^2 + 2 (vel . shove) s + |shove|^2 - cap^2 = 0 that is positive.
	var a: float = vel.length_squared()
	var b: float = vel.dot(shove)
	var c: float = shove.length_squared() - cap * cap
	var s: float = (-b + sqrt(b * b - a * c)) / a
	return vel * clampf(s, 0.0, 1.0) + shove


## The pair pass shared by _separate_same_unit and standoff_free: each living, unbroken,
## unengaged pair of `unit`'s first `n` men closer than `min_sep`, and not both settled on their
## slots, is pushed apart along its axis by depth of overlap, each man's push bounded at
## `push_speed`. A pair inside the contact band (STANDOFF_CONTACT_SEP_FRAC of `min_sep`) that is
## still closing, at least one of whom is off his place (`off_place`), has its closing stopped
## as well, half by each man, each man's stopping bounded at `stop_cap`. The rule is the pair's
## own, decided by where the two stand and how they move.
## native/src/ copies this in C++ (native/README.md): change both together.
static func _standoff_pairs(unit: Unit, n: int, is_engaged: PackedByteArray,
		is_settled: PackedByteArray, off_place: SoldierOffPlace, min_sep: float,
		push_speed: float, stop_cap: float) -> PackedVector2Array:
	var max_sep_speed: float = push_speed
	var contact_sep: float = min_sep * STANDOFF_CONTACT_SEP_FRAC
	var native: RefCounted = NativeSim.bodies()
	if native != null:
		return native.standoff(unit._sim_soldier_pos, unit._sim_body_vel, unit._sim_soldier_hp,
				unit._sim_soldier_broken, is_engaged, is_settled, off_place, {
			"min_sep": min_sep, "push_speed": push_speed, "stop_cap": stop_cap,
			"contact_sep": contact_sep, "min_dist": MIN_DIST, "directions": STANDOFF_TIE_BREAK_DIRS})
	var cell_size: float = min_sep
	var inv_cell_size: float = 1.0 / cell_size
	var cells: Dictionary[Vector2i, PackedInt32Array] = {}

	for i in range(n):
		if i < unit._sim_soldier_hp.size() and unit._sim_soldier_hp[i] <= 0.0:
			continue
		if unit._sim_soldier_broken.size() > i and unit._sim_soldier_broken[i] != 0:
			continue
		if not is_engaged.is_empty() and is_engaged[i] == 1:
			continue

		var p: Vector2 = unit._sim_soldier_pos[i]
		var ck := Vector2i(int(floor(p.x * inv_cell_size)), int(floor(p.y * inv_cell_size)))
		if not cells.has(ck):
			cells[ck] = PackedInt32Array()
		cells[ck].append(i)

	var sep_vel := PackedVector2Array()
	sep_vel.resize(n)
	sep_vel.fill(Vector2.ZERO)
	var stop_vel := PackedVector2Array()
	stop_vel.resize(n)
	stop_vel.fill(Vector2.ZERO)
	var min_sep_sq: float = min_sep * min_sep
	var inv_min_sep: float = 1.0 / min_sep
	var has_vel: bool = unit._sim_body_vel.size() == n
	var nobody := PackedInt32Array()   # an empty cell's men

	for i in range(n):
		if i < unit._sim_soldier_hp.size() and unit._sim_soldier_hp[i] <= 0.0:
			continue
		if unit._sim_soldier_broken.size() > i and unit._sim_soldier_broken[i] != 0:
			continue
		if not is_engaged.is_empty() and is_engaged[i] == 1:
			continue

		var p_i: Vector2 = unit._sim_soldier_pos[i]
		var ck := Vector2i(int(floor(p_i.x * inv_cell_size)), int(floor(p_i.y * inv_cell_size)))
		var settled_i: bool = is_settled[i] == 1

		for dx in range(-1, 2):
			for dy in range(-1, 2):
				for j: int in cells.get(Vector2i(ck.x + dx, ck.y + dy), nobody):
					if j <= i:
						continue
					if settled_i and is_settled[j] == 1:
						continue
					var offset: Vector2 = p_i - unit._sim_soldier_pos[j]
					var d_sq: float = offset.length_squared()
					if d_sq >= min_sep_sq:
						continue
					var d: float = sqrt(d_sq)
					var overlap: float = (min_sep - d) * inv_min_sep
					var axis: Vector2
					if d > MIN_DIST:
						axis = offset / d
					else:
						var lo: int = mini(i, j)
						var angle: float = float(posmod(lo, STANDOFF_TIE_BREAK_DIRS)) / float(STANDOFF_TIE_BREAK_DIRS) * TAU
						# j > i always here (the pair loop above skips j <= i), so the
						# direction is fixed; push/reaction below stays equal-and-opposite.
						axis = -Vector2.RIGHT.rotated(angle)
					var push: Vector2 = axis * (max_sep_speed * overlap)
					# Inside the contact band a pair one of whom is off his place (`off_place`)
					# and that is still closing has its closing stopped too: each takes half of
					# the speed at which the two are still walking into each other. Motion
					# across the axis is left alone, so the two still slide round each other.
					# TODO(#1999): the closing is read off each man's stored drive
					# (_sim_body_vel), not his motion, and a man held by a body or terrain on
					# that side cannot take his half, so a column jammed against a face still
					# closes through itself. The same lost half leaves a pair overlapping at a
					# face: in test_explicatio_opening's rock drill (seed 1948) the front men 0
					# and 1 stand 0.744 wu apart against the rock for the rest of the drill (1.47
					# on main, where only a hold took the stop), and the deal gives the leaders
					# behind them places as close (ExplicatioSettled.pressed_in_way frees them).
					var stop := Vector2.ZERO
					if d < contact_sep and has_vel:
						var closing: float = (unit._sim_body_vel[j] - unit._sim_body_vel[i]).dot(axis)
						if closing > 0.0 and (off_place.is_off(i) or off_place.is_off(j)):
							stop = axis * (closing * 0.5)
					stop_vel[i] += stop
					stop_vel[j] -= stop
					sep_vel[i] += push
					sep_vel[j] -= push

	# Bound each man's push and his stopping, each to its own cap:
	var max_sep_sq: float = max_sep_speed * max_sep_speed
	var stop_cap_sq: float = stop_cap * stop_cap
	for i in range(n):
		if sep_vel[i].length_squared() > max_sep_sq:
			sep_vel[i] = sep_vel[i].limit_length(max_sep_speed)
		if stop_vel[i].length_squared() > stop_cap_sq:
			stop_vel[i] = stop_vel[i].limit_length(stop_cap)
		sep_vel[i] += stop_vel[i]

	return sep_vel


## Whether any living, unbroken, unengaged body of `unit` stands more than `dist` from its
## own slot in `target_slots` (_separate_same_unit's gate for a block out of good order).
## native/src/ copies this in C++ (native/README.md): change both together.
static func _any_body_off_slot(unit: Unit, n: int, target_slots: PackedVector2Array,
		is_engaged: PackedByteArray, dist: float) -> bool:
	var dist_sq: float = dist * dist
	var native: RefCounted = NativeSim.bodies()
	if native != null:
		return native.any_off_slot(unit._sim_soldier_pos, target_slots, unit._sim_soldier_hp,
				unit._sim_soldier_broken, is_engaged, n, dist_sq)
	for i in range(mini(n, target_slots.size())):
		if i < unit._sim_soldier_hp.size() and unit._sim_soldier_hp[i] <= 0.0:
			continue
		if unit._sim_soldier_broken.size() > i and unit._sim_soldier_broken[i] != 0:
			continue
		if not is_engaged.is_empty() and is_engaged[i] == 1:
			continue
		if (unit._sim_soldier_pos[i] - target_slots[i]).length_squared() > dist_sq:
			return true
	return false


## Slide the regiment center toward its soldiers' centroid, at a bounded velocity (phase 5).
## The drift body_centroid - slot_centroid is how far the bodies have been pushed off
## formation as a whole. It compares the bodies with their slots, not with `position`, which
## matters because the slots are not always centred on `position`: a block with a short rear
## rank has its slot centroid a fraction of a rank toward its front. That offset is harmless
## while the slots move rigidly with `position`, but not while they move and the men
## deliberately do not follow (an in-place turn swings them about `position` under men who
## stand fast) or the men deliberately walk onto new ones (a hold-ground re-square's short
## files); both cases are handled below. Stepping
## the center a fraction of that each tick drives the slot centroid onto the body centroid
## (geometric decay, stable). When bodies are pushed off slot by friendly avoidance or
## knockback, the whole regiment follows -- so friendly regiments separate from the soldier
## level up. During a clean march the bodies sit on their moving slots (drift ~0) so this is
## silent and never double-counts the march. Capped at MAX_FOLLOW_SPEED*delta so the center
## can never teleport. Per-unit and RNG-free -- replay-safe.
##
## An anchored (asymmetric) explicatio/duplicatio moves the slot centroid off `position`
## ON PURPOSE, and for good, not for one maneuver: unit.frontage_anchor_offset shifts every slot by a fixed local-X amount so one
## flank's edge holds fixed as the block widens/narrows (UnitFormation.slots), which moves the
## slot centroid away from `position` by that same amount for as long as the offset is nonzero
## -- not a transient lag that resolves as bodies arrive, but a standing, intentional gap. Left
## alone, coupling reads that permanent gap as bodies pushed off formation and keeps dragging
## `position` to close it every tick right up until the moment the bodies (which are separately
## easing onto the anchored slots via SoldierBodies.step) finish arriving -- at which point
## `position` has been pulled to whatever it happened to be dragged to, not the anchor's own
## fixed flank (this is a marginal/neutral feedback loop between this step and the arrival step:
## any position at all is a fixed point once the bodies catch up to wherever the slots ended up,
## so the actual endpoint is a transient-dependent accident, not the intended fixed flank).
## Skip coupling entirely while an anchor offset is in effect -- mirroring the wheel skip right
## below -- so `position` holds still and the bodies alone (correctly) ease onto the anchored
## slots; coupling resumes the moment a fresh order clears the offset back to 0.0.
##
## A block in a fight, or in touch with a foe, stands where its men stand (GivingGround.read_off_men),
## read each tick off the men behind those at blows, so its position cannot run on while they are held
## up. Its front men lead it only while a reserve's men are still walking in from behind, or while it
## turns or some of its riders are away on a chase; then it follows them at a bounded speed (_follow).
##
## couple() is the LAST soldier-layer sub-step this tick -- every unit's step() has already
## integrated this tick's body positions by the time it runs, unlike engaged_soldier_indices()'s
## other callers (SoldierMelee.resolve, SoldierSteering.accumulate, SoldierEnemyContact.accumulate,
## step()'s own internal call), which all run against the frozen pre-step snapshot and share its
## per-tick cache. Passing use_cache=false keeps couple() reading whatever _sim_soldier_pos holds
## at ITS OWN call time -- on a no-casualty tick that cache would otherwise return a stale,
## pre-integration selection instead.
static func couple(unit: Unit, delta: float) -> void:
	var n: int = unit._sim_soldier_pos.size()
	if n == 0:
		return
	# While an explicatio is under way the men follow each other, not the grid, and the block
	# stands where they stand: `position` is read off them (Unit.explicatio_grid_position).
	if unit.explicatio_drill_active():
		unit._step_slots_for_couple_valid = false
		if delta > 0.0:
			unit._body_follow_vel = (unit.explicatio_grid_position() - unit.position) / delta
		unit.position = unit.explicatio_grid_position()
		return
	# A routed unit has no grid: its `position` is where its men are (their centroid) and its
	# heading the way they face, which is the way each runs (SoldierFlightStep), both read off the
	# men each tick and never fed back to them.
	# TODO(#1954): a rallied unit's men still pulling up drag its grid along with them below; a
	# unit that falls in on its own men, its `position` a readout, would not.
	if unit.state == Unit.State.ROUTING:
		_read_router_off_men(unit, n, delta)
		return
	# A block keeping on its men (SoldierKeeping) stands where they stand: `position` is the slot
	# grid laid on them (Unit.explicatio_grid_position), read each tick and never fed back to them,
	# so the grid lies on the men if the slots take over (a turn, a fight).
	if unit.is_engaged() and unit._sim_riding_back.has(SoldierPursuitStep.LEADS):
		unit._sim_riding_back = PackedByteArray()   # the enemy is on them: each man fights where he is
	if unit.keeps_relationally(n):
		_read_keeper_off_men(unit, n, delta)
		return
	# During a wheel the maneuver authoritatively slides `position` along the hinge arc while the
	# bodies arrive onto the swinging slots a few frames behind. Their centroid therefore lags the
	# slot centroid, so coupling would read that lag as off-formation drift and drag the centre
	# BACKWARD against the arc — pulling the standing flank off its hinge. Skip it; the arrival
	# alone brings the bodies onto the arc, and coupling resumes once the wheel completes.
	var turning: bool = unit.is_order_turning()
	if not turning:
		unit.clear_turn_start_slots()
	if unit.is_wheeling() or unit.frontage_anchor_offset != 0.0:
		unit._body_follow_vel = Vector2.ZERO
		unit._step_slots_for_couple_valid = false   # this tick's handoff goes unused
		return
	var slots: PackedVector2Array
	if unit._step_slots_for_couple_valid and unit._step_slots_for_couple.size() == n:
		# step() computed this exact tick's slots already -- reuse instead of recomputing.
		slots = unit._step_slots_for_couple
	else:
		slots = unit.soldier_world_slots(unit.soldiers)
	unit._step_slots_for_couple_valid = false
	if slots.size() != n:
		return   # arrays mid-resize this tick; couple next tick when they realign
	if GivingGround.under_way(unit):
		GivingGround.read_off_men(unit, slots, delta)
		return
	# An in-place turn (an about-face or quarter-turn, standalone or a rear move's TURN phase,
	# from the order's response delay on) holds the men where they stand while the slots swing
	# about `position`. A block with a short rear rank has its slot centroid off `position`,
	# so that swing moves the slot centroid away from bodies nobody pushed. Measure the drift
	# against the slots as they stood when the turn began, carried along with `position`, so
	# the swing reads as nothing while a real push (a friendly shove) still moves the block.
	# A troop whose riders are away on a chase reads its drift against these turn-start slots too:
	# the turn hold holds whichever riders the drift is read off below. While riders are away, a
	# formed rider shoved farther than his own body radius off his place stands out of the formed
	# riders until he is back in it, so such a shove moves the block only through the riders it
	# leaves in their places.
	if turning:
		slots = unit.turn_start_slots(slots)
	# A troop some of whose riders are away on a chase: riding a runner down, or riding back to
	# their places from one (SoldierPursuitStep.come_back), or a rallied unit whose men are on their
	# way to the leader they rally on (Unit._reform_on). The riders who stand in their places
	# (formed_riders) are the troop, as troopers scattered in a pursuit rally on the troop's leader
	# when it ends (US Cavalry Drill Regulations 1916, par. 565 and "Rally" in the definitions). The
	# drill rallies on the leader's command or signal; here each rider rides back once he sees no
	# runner left, in order of arrival (RidersFallIn): the drift
	# below is read off them alone, with the turn hold above and the front anchor below, so a rider
	# away neither carries their grid off with him nor draws it to wherever he stopped. A rider
	# riding back joins them once he stands in his place. While no rider stands in his place the
	# troop follows all its riders (_follow_riders), so its own chase (_move_to, _press_into) does
	# not carry it off ahead of them. Either way `position` moves by the couple's own follow
	# (_follow), so a rider leaving or joining the formed riders never jumps the grid.
	var formed := PackedByteArray()
	if SoldierPursuitStep.any_away(unit) and SoldierPursuitStep.come_back(unit, n, slots):
		formed = formed_riders(unit, n, slots)
		var leader: int = unit._sim_riding_back.find(SoldierPursuitStep.LEADS)
		if leader >= 0 and unit.pulling_up(leader):
			unit._body_follow_vel = Vector2.ZERO   # the grid is laid where he will stop
			return
		if formed.is_empty():
			_follow_riders(unit, n, slots, delta)
			return
	# A block at grips with a foe goes no farther than its men do: it stands where the men behind those at
	# blows stand, and a step of its own that they could not take is taken back here.
	if formed.is_empty() and unit.stands_on_its_men_at_grips() \
			and (not turning or unit._pos_at_step.size() == n):
		# Marching past him, its men have taken this tick's step and it has not (below).
		GivingGround.read_off_men(unit, slots, delta,
				Vector2.ZERO if unit.is_engaged() else unit._body_march_ff_prev * delta,
				GivingGround.men_at_blows(unit))
		return
	# position_anchor_indices narrows the contact-tier selection down to the live
	# near-front ranks (Unit.ANCHOR_RANKS) once the unit has settled (see
	# Unit.position_anchor_indices / _position_anchor_unstable) -- Square/Schiltron and any
	# in-progress turn or reform keep the wider contact_soldier_indices selection this
	# always used to be. Also anchors a merely-in-contact (not fighting) regiment on its real
	# front-rank bodies, not the whole-block centroid -- see Unit._in_enemy_contact.
	var indices: PackedInt32Array = unit.position_anchor_indices(n)
	if not formed.is_empty():
		indices = _only_formed(indices, formed)
	# With no engaged front to anchor on, the drift is averaged over every body -- and while
	# a reinforcement's newcomers are still walking in from behind, that average reads their
	# approach as the whole regiment standing off its slots. Hold `position` for the arrival
	# window instead (Unit._anchor_hold_until_tick); an engaged host anchors on its front
	# ranks alone and never enters this branch.
	if indices.is_empty() and unit.position_anchor_held():
		unit._body_follow_vel = Vector2.ZERO
		return
	var drift: Vector2
	if not indices.is_empty() and not formed.is_empty():
		# Each formed rider stands on his own place (formed_riders), so the front is read against those.
		drift = _own_place_drift(unit, indices, slots)
	elif not indices.is_empty():
		drift = anchor_drift(unit, indices, slots)
	else:
		var body_centroid := Vector2.ZERO
		var slot_centroid := Vector2.ZERO
		var count: int = 0
		# A hold-ground re-square walks the short files onto slots a rank pitch away while the
		# full files already stand on theirs (Unit.arm_couple_transit). Those walkers are in
		# deliberate transit, not pushed off formation, so they stay out of the average until
		# each one arrives; the men already on their slots still carry any real push (a
		# friendly shove) into `position` as usual.
		var transit: bool = unit.couple_transit_active(n)
		var eps_sq: float = Unit.REFORM_SETTLE_EPS * Unit.REFORM_SETTLE_EPS
		var walking: int = 0
		var waits: bool = formed.is_empty() and unit.has_move_target and OnHisWay.stands_about(unit)
		var stray_sq: float = unit.stray_distance * unit.stray_distance
		var strays: int = 0
		var stray_offset := Vector2.ZERO
		for i in range(n):
			if not formed.is_empty() and formed[i] == 0:
				continue
			if transit and unit._couple_transit[i] != 0:
				if unit._sim_soldier_pos[i].distance_squared_to(slots[i]) > eps_sq:
					walking += 1
					continue
				unit._couple_transit[i] = 0
			body_centroid += unit._sim_soldier_pos[i]
			slot_centroid += slots[i]
			count += 1
			if waits and unit._sim_soldier_pos[i].distance_squared_to(slots[i]) > stray_sq:
				strays += 1
				stray_offset += unit._sim_soldier_pos[i] - slots[i]
		if transit and walking == 0:
			unit.clear_couple_transit()
		# A man left outside a block that waits its turn at a ford walks back to his place in it; it does not go
		# to him. Unless half of them or more are as far off: then it was the block that was borne away.
		if strays > 0 and 2 * strays < count:
			body_centroid -= stray_offset
			count -= strays
		if count == 0:
			unit._body_follow_vel = Vector2.ZERO
			return
		var inv: float = 1.0 / float(count)
		drift = (body_centroid - slot_centroid) * inv
	# The men have taken this tick's step of the march and the unit has yet to take its own, so
	# they stand that step ahead of their places: the march, not a push. Read as a push it would
	# carry the block on faster than the pace it was ordered. The front men of an engaged unit
	# take no step of the march (step), so nothing is left out of theirs.
	if indices.is_empty() or not unit.is_engaged():
		drift -= unit._body_march_ff_prev * delta
	_follow(unit, drift, delta)


## Slide `unit`'s `position` a FOLLOW_RATE * `delta` share of `drift` (its bodies' offset off their
## slots) toward them, no faster than Unit.MAX_FOLLOW_SPEED, and note the velocity it moved at.
static func _follow(unit: Unit, drift: Vector2, delta: float) -> void:
	var follow_step: Vector2 = (drift * Unit.FOLLOW_RATE * delta).limit_length(Unit.MAX_FOLLOW_SPEED * delta)
	unit._body_follow_vel = follow_step / delta if delta > 0.0 else Vector2.ZERO
	unit.position += follow_step


## A keeping block's readout of its men: `position` the slot grid laid on them, and its march
## velocity (_approach_velocity, _current_speed, _body_follow_vel) the men's own mean velocity, which
## is how that grid moves while they stand fast. It is not the step from the last `position`, which
## on the first tick after the slot grid ran would count that grid's lag on the men as speed.
static func _read_keeper_off_men(unit: Unit, n: int, delta: float) -> void:
	unit._step_slots_for_couple_valid = false
	var vel := Vector2.ZERO
	for i in range(n):
		vel += unit._sim_body_vel[i]
	vel /= float(n)
	unit._body_follow_vel = vel
	unit._approach_velocity = vel
	unit._current_speed = vel.length()
	unit.position = unit.position.move_toward(KeepersFallBack.stand(unit, n), Unit.MAX_FOLLOW_SPEED * delta)


## A routed unit's readout of its `n` men: `position` their centroid, `facing` the sum of their
## ways they are to face, however far their bodies have come round (kept when they cancel out), and _body_follow_vel the centroid's motion this tick.
static func _read_router_off_men(unit: Unit, n: int, delta: float) -> void:
	unit._step_slots_for_couple_valid = false
	var centre := Vector2.ZERO
	var heading := Vector2.ZERO
	for i in range(n):
		centre += unit._sim_soldier_pos[i]
		heading += unit._sim_soldier_facing[i] if i < unit._sim_soldier_facing.size() else unit.facing
	centre /= float(n)
	unit._body_follow_vel = (centre - unit.position) / delta if delta > 0.0 else Vector2.ZERO
	unit.position = centre
	if heading.length_squared() > 0.000001:
		unit.facing = heading.normalized()
	unit._render_dirty = true


## A troop none of whose `n` riders stands in his place (formed_riders) follows all of them: the
## couple's own follow (_follow) of their mean drift off `slots`, so the grid closes on where its
## riders are at a bounded speed rather than jumping there.
static func _follow_riders(unit: Unit, n: int, slots: PackedVector2Array, delta: float) -> void:
	var drift := Vector2.ZERO
	for i in range(n):
		drift += unit._sim_soldier_pos[i] - slots[i]
	_follow(unit, drift / float(n), delta)


## The formed riders of a troop some of whose `n` riders are away on a chase: 1 for each rider of
## `unit` neither riding a runner down (SoldierPursuitStep.chasing) nor riding back from one
## (SoldierPursuitStep.riding_back) who stands in his place in `slots`
## (SoldierPursuitStep.on_his_place). Empty when there is none.
static func formed_riders(unit: Unit, n: int, slots: PackedVector2Array) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(n)
	var any: bool = false
	for i in range(n):
		# couple clears a rider's riding_back once he stands in his place (come_back) before it
		# calls this, so there the off-place test below already leaves him out; the test stays so
		# this function keeps its own contract when called without come_back, as the tests do.
		if SoldierPursuitStep.chasing(unit, i) or SoldierPursuitStep.riding_back(unit, i):
			continue
		# The man the others rally on is formed wherever he stands: they form where he is.
		if not SoldierPursuitStep.leads(unit, i) \
				and not SoldierPursuitStep.on_his_place(unit, i, slots):
			continue
		out[i] = 1
		any = true
	return out if any else PackedByteArray()


## How far the bodies `indices` (non-empty) stand off their own places in `slots`, on average.
static func _own_place_drift(unit: Unit, indices: PackedInt32Array,
		slots: PackedVector2Array) -> Vector2:
	var sum := Vector2.ZERO
	for i in indices:
		sum += unit._sim_soldier_pos[i] - slots[i]
	return sum / float(indices.size())


## Those of `indices` whose rider is of the formed body `formed` (formed_riders).
static func _only_formed(indices: PackedInt32Array, formed: PackedByteArray) -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in indices:
		if formed[i] != 0:
			out.push_back(i)
	return out


## How far the bodies `indices` (a non-empty anchor selection, Unit.position_anchor_indices)
## stand off the slots of `slots` (the unit's slot grid at its `position`) that a selection that
## size belongs on: their centroid less those slots' centroid.
## couple() moves `position` along it, so `position` plus it is where anchoring on those
## bodies settles the block. Moving
## `position` moves the slots with it and leaves the bodies, so the sum does not depend on
## where `position` stands.
##
## A square fronts every way, so the men it has in contact may all stand on one side of it. Each of
## them is read against his own place: against places round the whole ring, men standing fast on one
## side would draw the square's centre out toward them.
static func anchor_drift(unit: Unit, indices: PackedInt32Array, slots: PackedVector2Array) -> Vector2:
	if unit.in_square():
		return _own_place_drift(unit, indices, slots)
	var body_centroid := Vector2.ZERO
	var slot_centroid := Vector2.ZERO
	var count: int = indices.size()
	for i in indices:
		body_centroid += unit._sim_soldier_pos[i]
	# canonical_target_slot_indices' result is always the contiguous
	# 0..target_count-1 (see its own docstring: `slots` is a fresh rank-major grid, so
	# the front `count` slots are always exactly those indices) -- sum straight over that
	# range instead of materializing the index array just to walk it right back off
	# (every engaged unit pays this once per tick in couple(), on top of step()'s own call to
	# canonical_target_slot_indices()). `count` (an anchor selection, a subset of this unit's own
	# bodies) can never exceed `slots.size()` (one slot per body, which both callers check).
	for j in range(count):
		slot_centroid += slots[j]
	var inv: float = 1.0 / float(count)
	return (body_centroid - slot_centroid) * inv


## Advances and returns how far a body's arrival target has gone from the standing one
## toward the marching one (see arrival_target), 0 to 1, kept on the unit
## (Unit._march_target_frac). While the block marches it moves toward 1 by at most `delta` /
## march_target_ramp_s(unit) a step, so it covers the whole way in the time the march takes
## to reach Unit.march_target_full_speed() from rest at the unit's own acceleration. The
## step the march stops it returns 0, so the target switches straight back to the standing
## one. Only a stop of more than Unit.march_target_stop_grace_ticks counted steps drops the
## stored ramp (Unit._march_target_frac) to 0 as well: a march that dips to a standstill for
## a tick or two and goes on picks its ramp up where it left it, instead of starting it
## again from nothing each time (Unit._march_stopped_ticks counts the stop). A step stood in
## enemy contact, or while the block is engaged, is not counted and does not reset the
## count either, so a block that
## halts to fight marches off afterwards with the ramp it came in with: a fight is not a
## new start from rest, and it leaves the men scrambled, which is when they most need the
## marching target's direct walk back. Restarting the ramp there sent a scrambled block's
## men round the perimeter corridor again each time it marched off between bouts: the
## shallow cavalry troop of rout_rally, marching on its ATTACK between bouts, read a worst
## fitted residual of 41.29 wu against a limit of 30 on every seed with the restart, and
## passes without it, as it did with the hard switch. Depends only
## on unit-level state, so step() advances it once per unit-step and hands it to every
## body's arrival_target call (the same hoisting mass, body_radius and turning get above
## the per-soldier loop).
##
## The ramp keeps the target moving smoothly as a march begins: a hard switch at the first
## tick of the march swung the target of every man between the two bands round by tens of
## degrees at once (on the seed-0 catalog, 543 of 895 such switches swung a man's target
## more than 30 degrees), and he spent his acceleration turning instead of closing on his
## slot. Ramping by time, not reading the blend off the march speed, keeps a block that
## marches steadily below its full speed from holding a target part way between the two
## for the whole march: a speed-read blend left a 30-man block marching at 26 wu/s
## (general_doctrine_reserves, after its first melee) with men half sent round the
## perimeter corridor, and the block stayed scrambled out of contact (fitted residual 23.5
## to 33.9 wu). A stop is not ramped: the target switches back to the standing one at once,
## as it always has. A march stops outright when it runs into contact, and easing the target
## back there kept an attacker's men walking direct onto slots in the press: in the rear
## attack of test_melee_side_contact_battle, 10 attackers stood more than a rank inside the
## defender against none with the switch.
##
## The marching target uses the wider MARCHING_CORRIDOR_PROXIMITY_MULT band (own_slot is
## a moving point, not a fixed reform target -- see that const's own doc comment), straight
## or turning, whatever the block's depth: a lagging body keeps walking direct instead of
## being diverted into a perimeter corridor detour it would never catch up from. A turning
## march once kept the narrow band unless the block was deep (its formed turn derated),
## on the premise that a shallow block never lags far behind its own slots' arc. A combat
## re-face breaks that premise: it turns a marching block's whole slot grid about the anchor
## in one tick, and the men at its ends then stand ranks across and files along from their
## slots. Each such man was sent round the perimeter corridor, laid out in the grid's frame,
## while the block kept marching and turning, so the block did not re-form: in the support
## clip a 13-file archer block shooting on the march turned its grid 18.6 degrees, its end
## men stood up to 146 wu off, and 100 ticks later 25 of its 90 men were still walking the
## corridor (worst shape residual 29.9 to 32.3 on seeds 0 to 4 against a limit of 27; 17.6
## to 17.7 with the wide band). On the seed-0 catalog the wide band also re-formed the
## shallow cavalry troop in rout_rally, one of the clips the depth gate was kept for (its
## residual of 41.8 passed with the wide band, and passes on seeds 0 to 4 with the ramp,
## since a stop to fight does not restart it).
static func advance_march_target_frac(unit: Unit, delta: float) -> float:
	if not is_marching(unit):
		if not unit._in_enemy_contact and not unit.is_engaged():
			unit._march_stopped_ticks += 1
		if unit._march_stopped_ticks > unit.march_target_stop_grace_ticks:
			unit._march_target_frac = 0.0
		return 0.0
	unit._march_stopped_ticks = 0
	var ramp_s: float = march_target_ramp_s(unit)
	if ramp_s <= 0.0:
		unit._march_target_frac = 1.0
	else:
		unit._march_target_frac = move_toward(unit._march_target_frac, 1.0, delta / ramp_s)
	return unit._march_target_frac


## Seconds advance_march_target_frac takes to go all the way: the time a march takes to reach
## Unit.march_target_full_speed() from rest at the unit's own acceleration. 0 (switch at
## once) for a unit with no acceleration or no full speed.
static func march_target_ramp_s(unit: Unit) -> float:
	var full: float = unit.march_target_full_speed()
	if full <= 0.0 or unit.accel <= 0.0:
		return 0.0
	return full / unit.accel


## Whether the unit is actively marching this tick (its approach velocity is non-zero), a
## unit-level reading step() takes once rather than per body.
static func is_marching(unit: Unit) -> bool:
	return unit._approach_velocity.length_squared() > 0.0001


## Soldier `i`'s arrival target vector, `march_frac` (advance_march_target_frac) of the way from the
## standing target to the marching one. The standing target routes round the perimeter
## corridors outside the narrow CORRIDOR_PROXIMITY_MULT band; the marching one walks direct
## inside the wide MARCHING_CORRIDOR_PROXIMITY_MULT band and, on a straight march
## (`straight_march`: the block is not turning), takes _corridor_to_slot's radial-scaling
## branch. At 0 and 1 the target is exactly the one end; only a block setting off, while its
## ramp is under way, pays for both (blend_targets). A block that slows keeps the marching
## target, and one that stops switches straight back to the standing one.
## NativeBodies._add_the_far picks the band as this does: change both together.
static func arrival_target(unit: Unit, i: int, own_slot: Vector2, n: int, march_frac: float,
		straight_march: bool) -> Vector2:
	if march_frac <= 0.0:
		return _corridor_to_slot(unit, i, own_slot, n, CORRIDOR_PROXIMITY_MULT, false)
	var marching: Vector2 = _corridor_to_slot(unit, i, own_slot, n,
			MARCHING_CORRIDOR_PROXIMITY_MULT, straight_march)
	if march_frac >= 1.0:
		return marching
	var standing: Vector2 = _corridor_to_slot(unit, i, own_slot, n, CORRIDOR_PROXIMITY_MULT, false)
	return blend_targets(standing, marching, march_frac)


## The target `frac` of the way from `a` to `b`: its direction turns from a's to b's at a
## constant rate, frac times the angle between them, and its length runs linearly from a's
## to b's (Vector2.slerp). step() reads the man's desired speed off the target's length, and
## a plain lerp of two targets that point apart is shorter than either (two at right angles,
## halfway, are 0.71 of their length), so he would ask for less speed just because the two
## targets disagree. Normalizing that lerp keeps the length but not the rate: its direction
## barely moves near either end and swings round in the middle, 14.3 degrees in one tick of
## a 90-tick ramp for two targets 170 degrees apart, against 1.9 at the constant rate. Two
## targets pointing exactly apart turn through the half-turn at the same constant rate, on
## the side Vector2.angle_to's sign picks: it reads +PI or -PI as the sign of the zero cross
## product falls. From (10, 0) to (-20, 0) it reads +PI, so the target turns from +x toward
## +y, which is clockwise on screen in Godot's y-down frame, and halfway is (0, 15). A
## zero-length end has no direction, so there the blend is the plain lerp.
static func blend_targets(a: Vector2, b: Vector2, frac: float) -> Vector2:
	return a.slerp(b, frac)


## Computes the immediate arrival target vector for soldier `i` towards `own_slot`, routing
## along the formation's perimeter corridors (flank corridor and rear corridor) when crossing
## between different files and ranks to avoid cutting directly through standing formation ranks.
## native/src/ copies this in C++ (native/README.md): change both together.
static func _corridor_to_slot(unit: Unit, i: int, own_slot: Vector2, n: int, proximity_mult: float, straight_march: bool) -> Vector2:
	var pos: Vector2 = unit._sim_soldier_pos[i]
	var diff: Vector2 = own_slot - pos
	if unit.state == Unit.State.ROUTING or (unit._sim_soldier_broken.size() > i and unit._sim_soldier_broken[i] != 0):
		return diff
	var spacing: float = unit.file_pitch_wu()
	if diff.length_squared() <= (spacing * proximity_mult) * (spacing * proximity_mult):
		return diff
	var ang: float = unit.soldier_block_world_angle()
	var p_local: Vector2 = (pos - unit.position).rotated(-ang)
	var t_local: Vector2 = (own_slot - unit.position).rotated(-ang)
	if unit._formation_mirror_x:
		p_local.x = -p_local.x
		t_local.x = -t_local.x

	var rank_pitch: float = unit.rank_pitch_wu()
	var depth: float = rank_pitch if rank_pitch >= 0.0 else spacing
	# Radial grid scaling (uniform density contraction or expansion during straight march):
	if straight_march and unit.state == Unit.State.MOVING and not unit._reform_holding():
		var same_quadrant: bool = (p_local.x * t_local.x >= -0.01) and (p_local.y * t_local.y >= -0.01)
		if same_quadrant and absf(t_local.x) > spacing * 0.2 and absf(t_local.y) > depth * 0.2:
			var k_x: float = p_local.x / t_local.x
			var k_y: float = p_local.y / t_local.y
			var max_k: float = maxf(k_x, k_y)
			if max_k > 0.0 and k_x > 0.0 and k_y > 0.0 and absf(k_x - k_y) <= 0.35 * max_k:
				if unit._formation_mirror_x:
					t_local.x = -t_local.x
				var target_world_direct: Vector2 = unit.position + t_local.rotated(ang)
				return target_world_direct - pos


	# Only route through perimeter corridors when moving across both ranks and files:
	if absf(p_local.y - t_local.y) > depth * 0.5 and absf(p_local.x - t_local.x) > spacing * 0.5:
		var files: int = unit.formation_files(n)
		var ranks: int = UnitFormation.ranks_for(n, files)
		var rx_half: float = (files - 1) * 0.5 * spacing
		var y_rear: float = (ranks - 1) * 0.5 * depth
		var rear_corridor_y: float = y_rear + depth * (CORRIDOR_CLEARANCE_MULT + CORRIDOR_LANE_STAGGER_FRAC * float((i / 2) % 2))

		# Case 1: moving to a rearward slot (destination is deeper than origin)
		if t_local.y >= p_local.y + depth * 0.5:
			var start_flank_sign: float = 1.0 if p_local.x >= 0.0 else -1.0
			var flank_x: float = start_flank_sign * (rx_half + spacing * (CORRIDOR_CLEARANCE_MULT + CORRIDOR_LANE_STAGGER_FRAC * float(i % 2)))
			if p_local.y < rear_corridor_y - depth * 0.5:
				t_local = Vector2(flank_x, rear_corridor_y)
			elif absf(p_local.x - t_local.x) > spacing * 0.5:
				t_local = Vector2(t_local.x, rear_corridor_y)
		# Case 2: moving from a rearward position to a forward slot
		elif p_local.y > t_local.y + depth * 0.5:
			var target_flank_sign: float = 1.0 if t_local.x >= 0.0 else -1.0
			var target_flank_x: float = target_flank_sign * (rx_half + spacing * (CORRIDOR_CLEARANCE_MULT + CORRIDOR_LANE_STAGGER_FRAC * float(i % 2)))
			if absf(p_local.x - target_flank_x) > spacing * 0.5 and p_local.y >= rear_corridor_y - depth * 0.5:
				t_local = Vector2(target_flank_x, rear_corridor_y)
			elif p_local.y >= t_local.y + depth * 0.5:
				t_local = Vector2(target_flank_x, t_local.y)

	if unit._formation_mirror_x:
		t_local.x = -t_local.x
	var target_world: Vector2 = unit.position + t_local.rotated(ang)
	return target_world - pos
