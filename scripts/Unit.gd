extends Node2D
class_name Unit
## A regiment: one selectable token with a soldier count and morale.
## Renders itself via _draw() with per-type sprite shapes: infantry kite
## shield, spearmen hoplon + spear, cavalry horse + rider.
## Its soldier marks are flat geometric shapes when zoomed out and swap to
## detailed figure silhouettes (a standing soldier, a mounted rider) when the
## camera zooms in past LOD_ZOOM_IN — see _update_lod / UnitMeshes.figure_mesh.

const WorldScaleRef = preload("res://scripts/WorldScale.gd")
const GaitLimitsRef = preload("res://scripts/GaitLimits.gd")

## Emitted from _escape() when this routing unit's flight carries it past the
## retreat_bounds margin and it leaves play alive. Group membership cannot carry
## this distinction -- annihilation and escape tear down the same groups in the
## same way -- so an observer that must tell "run down and destroyed" from "got
## away" (a demo-determinism test, a casualty ledger) listens here instead of
## inferring the cause from where the unit last stood.
signal escaped

## Emitted as this unit takes in the men of `other` for good (pool_strength), just before it
## does: each still has its own men.
signal pooling(other: Unit)

## Emitted once when a move order is amended or refused: clamp_order_destination() pulled
## its destination back short of block terrain or the field edge, or turned it into a hold.
## Carries an OrderOutcomeReport. Fires at most once per (order, requested point), however
## many times a leg's write is repeated, and never for an order carried out as given.
signal order_outcome_reported(report)

## Emitted when the unit does not start a drill it is ordered. Carries the words that say why, to
## follow its name: it is busy with something else (DrillRefusal), or it stands in close order and the
## order's close-order reading refuses that (CloseOrderDrill.Reading.REFUSE, CloseOrderDrill.refusal).
## Fires where the unit itself decides: at each drill's own start, and in set_frontage for any
## explicatio or duplicatio that reaches it (the combo step after a turn does). A B (file-doubling)
## order is refused before it reaches the unit, in Battle.enqueue_file_double, which says so there.
signal drill_refused(text: String)

enum State { IDLE, MOVING, FIGHTING, ROUTING, DEAD }

## Readable label for current_maneuver(): distinguishes the in-progress drill/turn a plain
## `state`/`formation`/`order_mode` read can't -- e.g. an about-face and a centre-pivot both
## read as `state: MOVING` otherwise. See current_maneuver()'s own docstring for how each
## value is derived and its precedence over the others.
enum Maneuver {
	IDLE,
	MARCHING,
	FIGHTING,
	CONVERSIO,
	QUARTER_TURN,
	WHEELING,
	FILE_DOUBLE_DEEPEN,
	FILE_DOUBLE_WIDEN,
	NUDGE_SIDESTEP,
	NUDGE_BACKSTEP,
	NUDGE_FORWARD_STEP,
	CYCLE_CHARGE,
	COUNTERMARCH,
	REINFORCING,    # A reserve's approach to the host it will file into (UnitReinforce).
	                # Appended last so recorded/dumped transcripts keep every other value stable.
}

## The three historical exelismos (countermarch) variants Unit.countermarch() can run --
## Asclepiodotus Ch.10 / Aelian Ch.27-28. All three reverse which end of the block faces the
## enemy by marching files through each other (see countermarch()'s own doc); they differ only
## in the ground the whole regiment ends up on:
##   MACEDONIAN -- advances onto new ground (toward the direction it now faces).
##   LACONIAN   -- withdraws onto new ground (away from the direction it now faces).
##   CHORAL     -- reverses on the very ground it already stands on (aka Persian/Cretan).
enum CountermarchVariant { MACEDONIAN, LACONIAN, CHORAL }

## Readable name for a CountermarchVariant, for the HUD order summary and the demo/replay
## transcript. Kept as an explicit table (not a reflected enum) for the same reason
## DemoState's *_NAMES tables are: stable across an enum reorder, greppable if a value goes
## unmapped.
const COUNTERMARCH_VARIANT_NAMES := {
	CountermarchVariant.MACEDONIAN: "Macedonian",
	CountermarchVariant.LACONIAN: "Laconian",
	CountermarchVariant.CHORAL: "Choral",
}

# Stable per-battle id (assigned by Battle.gd at spawn). Replays reference units
# by this so recorded orders survive scene reloads.
var uid: int = -1

# --- Tunable stats (set by Battle.gd when spawning) ---
@export var unit_name: String = "Spearmen"
@export var team: int = 0
@export var is_general: bool = false
@export var max_soldiers: int = 120
@export var attack: int = 12
@export var defense: int = 6
@export var move_speed: float = 90.0    # sprint pace (also the loadout's declared top speed)
# Walk/jog paces, in world units/s -- independent per-type values (Battle sets them
# from the loadout's walk_mps/jog_mps), not a fixed fraction of move_speed. Real gaits
# don't scale by a uniform ratio across unit types (a horse's walk/trot/gallop ratios
# look nothing like a human's walk/jog/sprint ratios), and load-carriage research shows
# a heavier panoply costs proportionally more at a run than at a walk. Defaults here
# match the old 0.5/0.75 fractions of the default move_speed, for bare test units that
# never get a loadout.
@export var walk_speed: float = 45.0
@export var jog_speed: float = 67.5
## A mounted type's canter, in world units/s: the horse's gait between its trot (jog_speed) and
## its charge (move_speed). A cycle-charging regiment pulls back at it, and a
## pursuit-stance regiment rides a routing target down at it beyond
## the sprint window (_move_to's pace ladder), since a trot never closes on men running at their
## flee pace. Battle sets it from the loadout's canter_mps (Cavalry: 6.0 m/s, the middle of the
## cited 4.4-7.5 m/s canter range; docs/SPEED_VERIFICATION.md). 0 for a type with no canter (foot,
## and a bare test unit), which keeps the jog.
@export var canter_speed: float = 0.0
## The enemy _think is closing on this tick: the committed target_enemy, or the quarry a
## stance auto-acquired with target_enemy still null (UnitTargeting.current_target). Cleared
## at the top of every _think, so a tick that closes on no one leaves it null. The pace
## ladder reads it (_target_routing) to canter only after a routed quarry.
var _quarry: Unit = null
# Per-gait stamina flow (StaminaFlow; docs/combat-model.md "Posture"): what every soldier's
# stamina does per second while the regiment rests, walks, jogs, or sprints -- the
# posture table's stamina column, read off the live pace (stamina_band). Points per
# SECOND of simulated time, so no metres-to-world-units conversion applies. Rest keeps
# the flat regen the pool always had (SoldierCombat.RHO_STAMINA); a walk is neutral; a
# jog drains slowly and a sprint fast, which is what finally prices a run: the AUTO
# ladder's terminal charge, or a multi-click Sprint order, arrives with a tired line.
# Independent per unit (Battle sets them from the loadout's optional
# stamina_*_per_s keys) so a hardier type, or a test, can retune any one of them.
@export var stamina_rest_regen_per_s: float = SoldierCombat.RHO_STAMINA
@export var stamina_walk_regen_per_s: float = SoldierCombat.RHO_STAMINA_WALK
@export var stamina_jog_drain_per_s: float = SoldierCombat.KAPPA_JOG
@export var stamina_sprint_drain_per_s: float = SoldierCombat.KAPPA_SPRINT
## Max stamina per soldier from this regiment's combat profile. Cached as a
## scalar so hot far-tier movement and combat paths allocate nothing per tick.
var max_stamina: float = 100.0
var _cached_combat_profile: Dictionary = {}
# Backward-walk speed factor: a soldier repositioning BACKWARD relative to his own
# facing (a common motion during a maneuver -- conversio, quarter-turn, frontage
# reshape -- where the rear ranks back up into new slots) is capped slower than one
# moving forward. Real troops shuffle backward at roughly half their forward pace,
# so a maneuver where men must back up takes longer than one where they step forward.
# Battle.gd sets this per-type from the loadout's "back_fraction" (see
# Battle._default_loadout). This 0.5 default is the fallback for a bare test unit
# that never gets a loadout.
@export var back_speed_fraction: float = 0.5
# Hard ceiling on a soldier's own fully-integrated body speed (SoldierBodies.step's march
# feed-forward plus arrival correction combined), as a multiple of move_speed: a man
# cannot outrun his own sprint just because his formation slot is receding out from under
# him. GaitLimitsRef.SUPERPHYSICAL_SPEED_FRAC is the single source of truth this default
# matches, shared with DemoDefects' superphysical_speed metric so the engine's cap and the
# metric's threshold agree by construction.
@export var superphysical_speed_frac: float = GaitLimitsRef.SUPERPHYSICAL_SPEED_FRAC
# Acceleration/deceleration, in world units/s^2 -- how fast this unit's actual speed
# ramps toward whichever pace it's targeting (see _current_speed below), instead of
# snapping there instantly. Independent per-type values (Battle sets them from the
# loadout's accel_mps2/decel_mps2), following the same panoply-weight reasoning as
# walk_speed/jog_speed: heavier kit accelerates slower, and decel > accel for foot
# troops (stopping needs no propulsive effort; starting does). Cavalry is symmetric --
# a galloping horse can't be reined in any faster than it can build up speed.
# Defaults are a middling (infantry-like) value for bare test units without a loadout.
@export var accel: float = 30.0
@export var decel: float = 60.0
# The march speed, as a fraction of walk_speed, that sets how long a soldier body's arrival
# target takes to go all the way from the standing one to the marching one: the time the
# march takes to reach that speed from rest at `accel` (see
# SoldierBodies.advance_march_target_frac). The target moves smoothly over that time as the
# block sets off, instead of switching on the first tick.
@export var march_target_walk_frac: float = SoldierBodies.MARCH_TARGET_WALK_FRAC
# How far off his own slot, in file pitches, a soldier body must stand to take a share of
# the march's acceleration on top of his own (SoldierBodies.march_share_frac): none within
# march_share_from_pitches, all of it from march_share_full_pitches out. A man nearer his
# slot already keeps pace with it, so a block marching in good order is untouched.
@export var march_share_from_pitches: float = SoldierBodies.MARCH_SHARE_FROM_PITCHES
@export var march_share_full_pitches: float = SoldierBodies.MARCH_SHARE_FULL_PITCHES
# The most extra acceleration that share grants a body, as a multiple of its own
# acceleration (SoldierBodies.march_accel_budget), so a march that changes sharply in one
# tick cannot hand its men an unbounded kick.
@export var march_share_max_accel_mult: float = SoldierBodies.MARCH_SHARE_MAX_ACCEL_MULT
# Which refuge this unit's routed men run for (SoldierFlight.Refuge: EDGE, their own rear edge,
# or LINES, the nearest formed friendly unit; EACH, the default, leaves it to every man,
# SoldierFlightOwn).
@export var rout_refuge: int = SoldierFlight.Refuge.EACH
# How a routed man takes his line from the comrades he sees running ahead of him
# (SoldierFlight.Follow: HERD, COLUMN or ALONE; EACH, the default, leaves it to every man,
# SoldierFlightOwn).
@export var rout_follow: int = SoldierFlight.Follow.EACH
# Under EACH, how many men in proportion draw each reading, in the order of
# SoldierFlightOwn.FOLLOWS (herd, column, alone) and SoldierFlightOwn.REFUGES (edge, lines).
@export var rout_follow_shares: PackedFloat64Array = PackedFloat64Array([1.0, 1.0, 1.0])
@export var rout_refuge_shares: PackedFloat64Array = PackedFloat64Array([1.0, 1.0])
# Helbing's herding weight p (SoldierComrades.line), 0 to 1: how much of his direction a
# routed man takes from the comrades he sees ahead of him. 0.4 lies inside the range of p over
# which Helbing, Farkas and Vicsek (Nature 407, 2000) found mixed individual and herd behaviour.
@export var rout_herding: float = ROUT_HERDING
# Helbing's herding radius R_i (SoldierComrades.ahead), world units: a routed man takes his line
# only from the comrades within it (those he sees ahead of him: the sim's inference, where
# Helbing averages all round). See ROUT_HERD_RADIUS.
@export var rout_herd_radius: float = ROUT_HERD_RADIUS
# How strongly a routed man's refuge pulls against the foes he perceives
# (SoldierFlightWay.choose), on the scale of one perceived foe at his elbow.
@export var rout_refuge_weight: float = ROUT_REFUGE_WEIGHT
# How long a routed man takes to look round and choose his way again, in seconds
# (SoldierFlightStep; rout_reaction_ticks).
@export var rout_reaction_time: float = ROUT_REACTION_TIME
# How far off a man bears round a trunk or boulder in his way, wu (StepRound): two or three paces,
# the sim's own choice.
@export var obstacle_look: float = StepRound.LOOK
## The friction of a fallen man of this unit as he slides along the ground (FallenMan).
@export var slide_friction: float = FallenMan.SLIDE_FRICTION
# Whether a rallied unit's men are dealt places from where they stand (RallyDeal.STAND) or
# walk back to their own places in their files (RallyDeal.OWN); see _rally. Riders back from a chase
# read it too (RidersFallIn).
@export var rally_deal: int = RallyDeal.STAND
# Whom this unit's routed men rally on (RallyLeaders.On): LEADERS, any leader of their own;
# COMMANDER or STANDARD, that man alone; or ANYWHERE.
@export var rally_on: int = RallyLeaders.On.LEADERS
## What this unit, if horse, does on its way to a foe behind friends already fighting (BehindTheFight.Way).
@export var behind_the_fight: int = BehindTheFight.Way.WAIT
# How near him a man must be to rally on him, world units: as far as a man sees by default.
@export var rally_radius: float = DEFAULT_SIGHT_SCALE
# How far this unit, if foot, follows a rout it has broken (SoldierFootPursuit.Mode: FOLLOW, the
# sim's choice, or SHORT, breaking off once the runners are out of reach, Thucydides 5.73.4).
@export var foot_pursuit: int = SoldierFootPursuit.Mode.FOLLOW
# The fastest (wu/s) this unit, if foot, follows a rout in its ranks; negative: its jog (RunnerAhead.pace).
@export var foot_chase_pace: float = -1.0
# Whether a troop of horse sent at a unit that then breaks rides on after it at the canter, behind its
# leader and to where he saw his man last (RunnerAhead.rides_on); off, only the pursuit stances canter.
# In those the troop makes for the rout itself.
@export var leader_rides_on: bool = true
# The uids of the enemy units this unit has stood in contact with while they were its target
# (SoldierFootPursuit.note_contact): under SHORT a foot unit breaks off only a rout it has fought.
var _fought_uids: PackedInt32Array = PackedInt32Array()
# The routed unit this unit follows, and where its leader last saw the runner he goes after (RunnerAhead).
var _runner_uid: int = -1
var _runner_at: Vector2 = RunnerAhead.NOBODY
# Whether this unit, if horse, rides a rout down only under an order to (SoldierTakeUp.Mode:
# ORDERED, the default) or whenever its riders see routed men off HOLD (ON_SIGHT); both the
# sim's inference, the sources reached being silent.
@export var horse_pursuit: int = SoldierTakeUp.Mode.ORDERED
## How many of this unit's riders ride at one running man before the next looks for another
## (RunnerOfHisOwn). Zero or less: each rides at the nearest, however many comrades are on him.
@export var riders_a_runner: int = 1
# What a routed man cornered by enemy bodies does: stand and fight (STAND, the default) or force
# his way out where the foes stand thinnest (CUT), both the sim's inference; see SoldierBreakOut.
@export var cornered: int = SoldierBreakOut.Mode.STAND
# How many body steps a march may stand still before its bodies' arrival target ramp starts
# again from nothing (SoldierBodies.advance_march_target_frac), so a march that dips to a
# standstill for a step or two keeps its ramp. Steps stood in enemy contact or engaged are
# not counted, nor do they reset the count: it counts the steps stood still out of contact
# and unengaged since the march last moved (Unit._march_stopped_ticks).
@export var march_target_stop_grace_ticks: int = SoldierBodies.MARCH_TARGET_STOP_GRACE_TICKS
# How far off his own slot, in file pitches, one unengaged soldier body must stand for the
# same-unit standoff (SoldierBodies._separate_same_unit) to keep this block's men apart
# outside a fight, a re-slot's settle window or a REFORM hold, so men walking back to
# their slots from far off do not walk through each other.
@export var standoff_off_slot_pitches: float = SoldierBodies.STANDOFF_OFF_SLOT_PITCHES
# How hard each man of this block pushes back on a man pressing into his body, as a multiple of
# the acceleration his own legs drive him with (max(accel, SoldierBodies.BODY_ACCEL_FLOOR)): at
# the default of 1 he pushes back with the strength he walks with (SoldierPushBack).
@export var push_back_accel_mult: float = SoldierPushBack.PUSH_BACK_ACCEL_MULT
# How hard (wu/s^2) each man of this block brakes to pull up short of a body in his way; inside
# the distance he needs to pull up he runs into it (SoldierPushBack.PULL_UP_ACCEL).
@export var pull_up_accel: float = SoldierPushBack.PULL_UP_ACCEL
# Effective melee reach, in world units (Battle sets it per weapon from reach_m;
# the 26 default is the infantry/sword baseline). A unit counts as in melee
# contact when the gap to its target closes within attack_range + both RADII, so a
# longer-reach weapon (a spear) reaches contact — and strikes — sooner than a
# shorter one (a sword) as the lines close.
@export var attack_range: float = 26.0
# Interned loadout type ids (see LoadoutRegistry): which weapon and shield TYPE
# this regiment's soldiers carry. Battle._spawn_unit sets them per type from the
# loadout table, and the per-soldier arrays (_sim_soldier_weapon_id /
# _sim_soldier_shield_id below) are seeded from them. Defaults are the infantry
# baseline (gladius + scutum), matching the attack_range default above, so a
# bare test unit spawned without a loadout still resolves to real types.
## The weapon type currently HELD. Mutable from phase 4 on: equip_weapon() rewrites it
## (and the per-soldier ids, and the derived attack_range) when a switch order lands, so
## nothing may treat it as spawn-constant -- spawn_weapon_type_id below is what stays put.
var weapon_type_id: int = LoadoutRegistry.WEAPON_GLADIUS
## The weapon this regiment DEPLOYED holding, fixed for the unit's whole life even after a
## switch. Two readers need a weapon id that cannot move: SpawnFingerprint.record_of, whose
## digest is documented to hash spawn-time-stable fields only (a mid-battle switch would
## otherwise re-stamp a demo artifact's own fingerprint and fail its load check), and the
## weapon-switch toggle itself, which needs somewhere to switch BACK to once the sidearm is
## in hand.
var spawn_weapon_type_id: int = LoadoutRegistry.WEAPON_GLADIUS
## The OTHER weapon these soldiers carry -- the one a switch order swaps into and out of
## (docs/soldier-loadout-design.md phase 4): the legionary's pilum alongside his gladius.
## 0 is the registry's reserved-invalid id and means this regiment carries no second
## weapon at all, which is every roster type but Infantry today; equip_weapon() refuses
## an unresolvable id, so those units simply have no switch to make rather than needing a
## carries-a-sidearm branch of their own.
var sidearm_type_id: int = 0
var shield_type_id: int = LoadoutRegistry.SHIELD_SCUTUM
# Interned armor and mount type ids (see LoadoutRegistry): unit-level, not
# per-soldier — nothing varies per soldier for these yet. Battle._spawn_unit sets
# them per type from the loadout table; combat_profile() reads armour protection
# and contact mass through them. Defaults are the same infantry baseline as the
# weapon/shield ids above (mail on foot), so a bare test unit's profile stays
# bit-identical to the pre-registry infantry row.
var armor_type_id: int = LoadoutRegistry.ARMOR_HAMATA:
	set(v):
		armor_type_id = v
		update_combat_profile()
var mount_type_id: int = LoadoutRegistry.MOUNT_NONE:
	set(v):
		mount_type_id = v
		update_combat_profile()
@export var is_cavalry: bool = false:
	set(v):
		is_cavalry = v
		update_combat_profile()
# Spearmen: blunt cavalry charges.
@export var anti_cavalry: bool = false:
	set(v):
		anti_cavalry = v
		update_combat_profile()
# Archers: loose volleys from a distance.
@export var is_ranged: bool = false:
	set(v):
		is_ranged = v
		update_combat_profile()
# Seconds before the unit starts executing a new order. Models the real-world
# lag between a signal and the regiment actually stepping off. Default 0.5 s;
# faster units (cavalry) can be given a lower value at spawn time.
@export var order_response_delay: float = 0.5
# Seconds before the unit starts executing an atomic drill order (wheel, about-face,
# quarter-turn, countermarch) -- the beat between the drill command and the men actually
# beginning the evolution. Shorter than order_response_delay: a drill is a rehearsed,
# single-evolution response to a direct command, not a fresh movement plan. A per-unit
# characteristic like the move delay above, so an elite regiment can be given a lower
# value (snappier drill) and a raw levy a higher one; spawn reads an optional
# `atomic_response_s` loadout/scenario key (see Battle's spawn path).
@export var atomic_response_delay: float = 0.2
# Discipline and experience level (0.0 raw recruits → 1.0 veteran legionaries).
# Well-trained melee units cycle their ranks in combat: fresh files rotate to the
# front, which reduces fatigue buildup and sustains morale through prolonged fights.
@export var training: float = 0.0:
	set(v):
		training = clampf(v, 0.0, 1.0)
		update_combat_profile()
# Whether the unit executes march orders as a formed body -- centre-pivoting gradually
# onto its new heading before advancing (see _move_to's pivot_as_formation) -- or
# individually, turning to face the destination immediately and walking there directly
# (a mob/levy). Deliberately its own flag rather than a threshold on `training` above:
# `training` defaults to 0.0 on a bare Unit and stays there in most existing tests and
# any loadout that doesn't set it, so gating march discipline on it would silently flip
# those fixtures' behavior. `disciplined` defaults to true, matching the formation-
# preserving march every unit has always executed.
@export var disciplined: bool = true

# --- Runtime state ---
var soldiers: int
var morale: float = 100.0
var fatigue: float = 0.0   # 0 fresh .. 100 exhausted; rotated out by relief
# The far tier's aggregate stamina: the one scalar the per-soldier pool collapses to on
# demotion (TierTransition.demote takes the mean) and that promotion re-seeds every body
# from, so a far-tier jog approach costs the same per-gait flow (_tick_far_stamina) a
# close-tier one does instead of arriving rested. Negative means "never demoted", and a
# promotion then reads full stamina, matching a unit that spawned close-tier.
var far_stamina: float = -1.0
var cohesion: float = 1.0   # 1.0 gelled; drops on a merge, then ramps back
var state: int = State.IDLE
var facing: Vector2 = Vector2.DOWN
## The current march leg's destination. Every write -- a click, a keyboard nudge, an AI
## order, a queued leg promoted, a disengage step -- passes through
## clamp_order_destination(), so a point whose formation footprint would overlap
## impassable terrain or reach off the field is pulled back along the move before the
## unit ever marches on it.
## Restoring a saved snapshot writes the backing _move_target directly instead: the saved
## value was validated when it was first written, and re-validating it against a
## half-restored unit could move it.
var move_target: Vector2:
	get:
		return _move_target
	set(value):
		requested_move_target = value
		has_requested_move_target = true
		march_ended_at = Vector2.INF
		_march_nearest = INF
		_move_target = clamp_order_destination(value)
		if _move_target != value:
			_report_order_outcome(value, _move_target)
var _move_target: Vector2 = Vector2.ZERO
## The latest report order_outcome_reported fired for, and the order and requested point it
## answered: a repeat write of the same request under the same order (a leg promoted after a
## reform, re-validation from a new position) is not reported again.
var last_order_report: OrderOutcomeReport = null
var _reported_order: Order = null
var _reported_request: Vector2 = Vector2.ZERO
## The point the latest write to move_target asked for, before clamp_order_destination()
## pulled it back: beside move_target it tells a clamped write from one kept as given. Any
## writer counts -- a player or AI order, a promoted queued leg, a disengage, relief or
## reinforcement step -- since every one of them goes through that clamp. It keeps the
## last request after the unit arrives or its order is cancelled (when has_move_target
## clears), and has_requested_move_target is false only until the first write.
var requested_move_target: Vector2 = Vector2.ZERO
var has_requested_move_target: bool = false
## The uid of the unit whose end of the line the last order sent this one to stand next to
## (Order.cover_uid), kept once it stands there; -1 when it was sent elsewhere since, or never.
var stands_beside_uid: int = -1
## Where the unit stood when its march to requested_move_target ended, on it or short of it;
## Vector2.INF while that march is still to end, or where it was broken off.
var march_ended_at: Vector2 = Vector2.INF
## And the friends whose ground its guide looked at on the way there, as stood then (KeptWay.seen),
## by uid.
var march_seen: PackedInt32Array = PackedInt32Array()
var has_move_target: bool = false
## The pull-back search clamp_order_destination() runs: its coarse probe stride and the
## precision it narrows the clear point to (see OrderFootprint).
var order_clear_step: float = OrderFootprint.SEARCH_STEP
var order_clear_tolerance: float = OrderFootprint.SEARCH_TOLERANCE
## Peak OrderGuards.current_engaged_fraction() reading since a currently-pending
## Order.Guard.ENGAGED_FRACTION_ABOVE move was issued -- Battle._apply_order_cmd resets this to
## 0.0 for a fresh move (always immediately current) and for an appended waypoint leg ONLY when
## the unit is genuinely idle (the leg becomes current right away, nothing to inherit from). A
## leg appended behind a still-busy order does NOT get reset, at append time or later when it's
## finally promoted: _update_current_order() raises this every tick regardless of what
## current_order actually is, so a fight that happens while the guarded move is only QUEUED
## behind an active ATTACK/HOLD order deliberately still counts once the leg is promoted --
## Unit._start_promoted_move() must never reset this, or that carried-over fight is lost for
## good (see that function's own doc for the concrete ATTACK-chases-a-router failure mode).
## See _resolve_disengage_move_order()'s own doc for why the peak (not a point-in-time read) is
## what the disengage-time decision needs.
var _move_order_peak_engaged_fraction: float = 0.0
# True while this unit is mid fighting-withdrawal peel (see _fighting_withdrawal_step):
# marching backward out of melee holding the facing it fought in, ahead of handing the
# march to the drilled turn decomposition. Phase state rather than a re-derived
# condition, because the peel's own exit test (engagement cleared) flips exactly when
# the handoff should run -- without one bit of memory there is no tick on which both
# "was peeling" and "should hand off now" are simultaneously observable. Cleared by
# _interrupt_current_order(), which every path that replaces or cancels the order the
# peel marches under funnels through.
var _withdrawal_peeling := false
var target_enemy: Unit = null
var selected: bool = false:
	set(value):
		if value == selected:
			return
		selected = value
		_show_highlight()
# Set while a replay shows this unit as one its player had selected. Presentation only:
# playback selects nothing, so `selected` stays false there.
var selected_in_replay: bool = false:
	set(value):
		if value == selected_in_replay:
			return
		selected_in_replay = value
		_show_highlight()
# The unified orders queue (docs/orders-queue-design.md). `current_order` (orders[0],
# or null when idle) is the single, transcript-visible source of truth for "what is this
# unit doing right now" -- including its active phase, for a phased order like the
# move-to-rear about-face. As of phase 2 the queue is AUTHORITATIVE for the movement
# maneuvers: an in-place turn (a rear move's about-face phase, the standalone
# about-face/quarter-turn drills) and the wheel keep their execution state on the Order
# itself (turn_target / turn_start_facing / pivot), _think advances it off current_order,
# and replacing or clearing the queue interrupts the maneuver in flight
# (_interrupt_current_order). As of phase 3 the queue is also authoritative for the ROUTE:
# a queued waypoint leg IS a queued MOVE order (there is no parallel waypoint list), with
# move_target/has_move_target kept as the in-flight leg's execution state, and a line
# relief's swap state lives on the RELIEF order (Order.friendly_target, a generic
# pass-through link any order type can arm). The in-flight
# targeting references (target_enemy / support_target) stay unit fields: the reactive
# layer (enemy AI, auto-engage) writes target_enemy directly with no order behind it, so
# they are execution state the queue reads -- _update_current_order retires
# ATTACK/RELIEF/SUPPORT orders by reading them.
var orders: Array[Order] = []
var current_order: Order = null
## How many Order objects, on any unit and of any order type, currently name this unit as
## their friendly_target (the reverse side of the pass-through link). Kept by
## Order.friendly_target's own setter and by Order's PREDELETE decrement, so it never
## under-counts: zero proves no order anywhere links to this unit, and
## _relief_swap_partner() then skips its whole-group reverse scan.
## It can over-count -- a dropped order still referenced elsewhere (a queued order, or a
## child still held by its composite's `children`) keeps counting until that last
## reference goes -- but only ever for its own target unit, which just pays the scan it
## would have paid anyway. (A child's `parent` back-reference is weak, so a composite
## tree forms no reference cycle and frees once nothing holds its top.)
var incoming_friendly_links: int = 0
# Order stance, set by Battle._apply_order_cmd from the order's mode.
# Int rather than Battle.OrderMode to keep Unit decoupled; 0 == OrderMode.NORMAL.
# The smart-order behaviours read this; NORMAL is current behaviour.
var order_mode: int = 0
## Persistent line-membership index in an army formation, tracking which line a unit
## belongs to across form-up commands and tray reassignment (0 = front line, 1+ = reserve
## line -- see is_front_line()/is_reserve_line() below, which treat any index > 0 as reserve).
## A form-up drag that doesn't assign lines (a plain, non-checkerboard, non-tray-grid deploy)
## leaves this field untouched rather than resetting it to 0 -- see Battle.LINE_INDEX_UNCHANGED.
var line_index: int = 0
# Whether this unit auto-advances onto a merely-detected, out-of-weapon-range enemy while
# it has no order -- the reactive close-the-distance fallback at the bottom of _think's
# enemy branch. True by default, so a bare unit (most tests) keeps the historical
# auto-advance. Battle clears it for the units the player commands directly (team 0, or
# every team under all-teams control): such a unit under the default NORMAL stance holds
# formation and waits for an explicit order instead of wandering toward a distant foe, so
# only enemies already within weapon range are ever engaged unprompted. The AI-driven
# enemy army keeps it set, so battles still start; a player-delegated group is AI-driven
# too but closes via its leader's explicit attack order, never this fallback. ORDER_HOLD
# and ORDER_BRACE already suppress the same advance regardless of this flag.
var auto_advance_on_detect: bool = true
# The owning Battle node, cached once in _ready() as Battle -> $Units -> Unit (Battle.
# _spawn_unit adds every unit through the $Units container, never directly), or null for a
# bare unit built outside a battle scene (most GUT tests do this, e.g. test_unit_leader.gd's
# _unit() helper). Deliberately untyped rather than `as BattleRef` -- Battle.gd already
# preloads Unit.gd (its own `const UnitRef`), so Unit.gd preloading Battle.gd back would be a
# genuine circular preload, unlike HUD.gd/SelectionManager.gd/UnitLeader.gd's own `BattleRef`
# aliases (safe one-directional preloads, since Battle.gd never preloads any of those back).
# Every call site duck-types via has_method() and treats a null or method-less owner as "no
# battle to ask" rather than failing -- see _enemy_is_perceived's own doc comment, the one
# consumer today.
var _owning_battle: Node = null
# KNOCKBACK_FOCUS's own per-order parameter: how far a struck enemy body should be shoved.
# false (default) -- just clear the battle line -- is the common case; true pushes it much
# further. A genuine per-ORDER setting, not a global Settings toggle: Battle._apply_order_cmd
# refreshes it from the order's own "knockback_indefinite" field each time the stance is
# (re)armed or (re)issued (Ctrl+<key> writes it immediately; the plain hotkey arms it for the
# next move/attack order), so the player picks a variant every time they give the order. Read
# by SoldierMelee.resolve() only when order_mode == ORDER_KNOCKBACK_FOCUS; meaningless otherwise.
var knockback_push_indefinite: bool = false
var formation_mode: int = FORMATION_NORMAL
# The formation the unit's own leader called his men out of when he formed square against horse, so
# that he can open them out into it again (SquareInTime.may_open). NOT_HIS_SQUARE for a square he was
# ordered into, and outside a square.
const NOT_HIS_SQUARE: int = -1
var squared_up_from: int = NOT_HIS_SQUARE
# Intra-unit rank-relief: whether rear ranks rotate forward to relieve their own unit's
# fighting line. A durable mode (the design doc's verbs-vs-modes split), written by a
# STANCE order, NOT a queue entry -- the rotation is standing behavior inside one unit,
# unlike the inter-unit RELIEF order where a fresh unit swaps with a tired ally. On by
# default (the historical behavior); UnitMorale gates the training-driven rank-cycle
# fatigue reduction and in-fight morale recovery on it, so turning it off makes a
# disciplined unit tire and waver like an untrained one.
var rank_relief: bool = true
# Battle AI phase 4 (docs/battle-ai-design.md): player delegation. UNDELEGATED (the default)
# means the player controls this unit directly, exactly as every unit always has -- untouched
# by any AI decision. A value >= 0 names which AI subcommander group (an id the player chose
# when delegating, via Battle.enqueue_delegation) this unit currently answers to; Battle.
# _run_player_delegated_ai groups every team-0 unit with the same player_group_id and runs it
# through the same Subcommander/UnitLeader pipeline team 1's AI already uses. Written ONLY by
# Battle._apply_order_cmd's ORDER_DELEGATION_ONLY branch, so it rides the replay stream like
# every other durable per-unit toggle (rank_relief above, walk_advance below) -- never set
# directly by any other code, the same "one apply site" discipline the whole orders queue
# follows. Any other explicit player order to this unit clears it back to UNDELEGATED (the
# design doc's "a manual player order always wins over the subcommander's directive").
const UNDELEGATED := -1
var player_group_id: int = UNDELEGATED
# The delegated group's subcommander rank title, from the player's own doctrine profile
# (PlayerDelegation.subcommander_rank_title) -- resolved once, when delegation is granted, and
# cleared to "" on revocation. Pure display text (HUD.show_unit reads it directly); never
# itself recorded, since it's a deterministic function of already-recorded state (the battle's
# fixed player_doctrine plus the recorded delegation toggle), matching every other derived-not-
# recorded display value in this file.
var subcommander_rank_title: String = ""
# Which frontage the unit settles into after an engage/attack re-face turn-in-place
# (_settle_engage_turn) completes. KEEP_NEW_FRONTING is the shipped MVP: the men stay put
# and the unit fights with whatever edge the turn left facing the enemy. The other two
# layer a reshape on top of that same turn, reusing the frontage-resize grid-op
# (UnitFormation.files_for_halfwidth / set_frontage) so the reshape eases in via the
# soldier-body arrival dynamics exactly like a manual [ / ] resize -- no teleport, no new
# mechanism. RECREATE_WIDTH restores the file count the unit had before the turn (a wide
# line stays a wide line facing the new way); MATCH_TARGET instead adopts the enemy's own
# current file count (to the extent this unit's max_soldiers allows).
enum EngageReshapeMode { KEEP_NEW_FRONTING, RECREATE_WIDTH, MATCH_TARGET }
var engage_reshape_mode: int = EngageReshapeMode.KEEP_NEW_FRONTING
# Simulation tier (FormationTier.CLOSE / FAR) — the multi-resolution design's per-formation
# fidelity marker (docs/large-scale-simulation-design.md). CLOSE runs the full per-soldier
# path; FAR carries no per-soldier state at all — the soldier-layer steps skip it (see
# step_all_sim_soldiers / couple_all_sim_soldiers) and the flock render draws its marks on
# the formation grid instead. Battle evaluates the distance triggers each tick and performs
# the transitions (Battle._tick_tier_transitions -> TierTransition).
var tier: int = FormationTier.CLOSE
# Fractional casualties accumulated by the far tier's continuous attrition rate
# (FarTierAttrition.apply), carried between ticks until a whole soldier falls.
# Sub-soldier BOOKKEEPING, not per-soldier state: one scalar per regiment, no array, so it
# survives a demotion the way every other aggregate field does. Lives on the DEFENDER, so
# several far-tier attackers pressing one formation accumulate into the same carry instead
# of each rounding its own fraction away. The close tier has no counterpart -- its strikes
# land as whole rounded casualties on their own cadence.
var _far_tier_casualty_carry: float = 0.0
# Player-set frontage (number of files / columns); 0 means "auto", deriving the
# stable wider-than-deep grid from max_soldiers (UnitFormation.frontage). The
# player can widen or narrow the line via SelectionManager (keyboard + drag); the
# change rides the replay command stream so playback reproduces it. Honoured and
# clamped to [1, max_soldiers] in UnitFormation.frontage.
var frontage_override: int = 0
## Default of least_gap_files: two files side by side, as a column of march goes on foot.
const LEAST_GAP_FILES: int = 2
## Default of gap_turn_within: a third of a quarter-turn. No source gives a figure; it is the sim's own.
const GAP_TURN_WITHIN := PI / 6.0
## Default of gap_drill_price: the ground the block grows deeper by, front and rear, once as the files
## fall back and once as they come up.
const GAP_DRILL_PRICE := 4.0
## Whether the men keep formation on each other (SoldierKeeping) rather than on slots laid out
## from `position`: each man covers the man ahead of him in his file and dresses on the man to
## his right in his rank, and the right-hand file leader, the guide, walks guide_path (the guide is
## the sim's own modelling, SoldierKeepingPlan). On by default; read by keeps_relationally().
var relational_keeping: bool = true
## How far off his place a man of a block that waits its turn at a ford (OnHisWay.waits_its_turn) has to be
## before he no longer draws it after him (SoldierBodies.couple).
var stray_distance: float = STRAY_DISTANCE
const STRAY_DISTANCE := 2.0 * WorldScaleRef.WU_PER_M
## How far before or behind the line a man of such a block stands before others dress past him
## (DressOnTheLine); below 0 they always dress on the man beside them.
var dress_past: float = DressOnTheLine.PAST
## The points the guide walks in turn while the men keep relationally (SoldierKeepingGuide.step).
## He halts on the last; with none he stands. SoldierBodies.step drops each point he has passed,
## and a new order drops the rest (start_order_response).
var guide_path: PackedVector2Array = PackedVector2Array()
## The guide's gait (wu/s) along guide_path; negative walks him at walk_speed.
var guide_gait: float = -1.0
## The file whose leader is the guide while the men keep relationally; -1 for the right-hand
## file. When the guide falls the role passes to the leader of the next file to his left
## (SoldierKeepingGuide.pass_on), and the files to the guide's right dress on their left.
var keep_guide_file: int = -1
## Whether a reserve's file is coming up to the guide's right, to whose head he gives the role once
## the man stands level with him (SoldierKeepingGuide.give_to_the_right).
var guide_awaits_right: bool = false
## Whether a block marching on its guide first wheels onto the way it is to go (GuideWheel). False
## marches it obliquely, its front kept.
var guide_wheels: bool = true
## The least turn (radians) the guide wheels the block through; under it he keeps the front and lets
## the march run that little off it.
var guide_wheel_least: float = GuideWheel.LEAST
## How long a leg must be for the guide to wheel the block onto it, in lengths of the block from corner
## to corner; one shorter he marches aslant, its front kept.
var guide_wheel_worth: float = GuideWheel.WORTH
## The share of his jog, and of his body's acceleration, that a wheel asks of its outermost man; the
## rest is his to close up with.
var guide_wheel_pace: float = GuideWheel.PACE
## The share of the pace he is told to go at that the guide of a block told to run
## (_is_move_order_in_haste) keeps up while his block wheels: it has no time to wheel standing.
var guide_haste_pace: float = GuideWheel.HASTE_PACE
## The front of the leg the guide walks, given once as he takes it up, and the mark it was given for
## (GuideWheel.step): INF before any is.
var guide_front: Vector2 = Vector2.ZERO
var guide_front_mark: Vector2 = Vector2.INF
## The points the block's centre goes to in turn on his way to the mark he is sent to, and that mark
## (GuideWay). The last is the mark, or where he halts short of friends who stand on it.
var guide_way: PackedVector2Array = PackedVector2Array()
var guide_way_to: Vector2 = Vector2.INF
## How many times as long a way the guide goes to leave friends and rock room for the block whichever way
## it faces, rather than for its front alone (GuideWay).
var guide_ample_way: float = GuideLooks.AMPLE_WAY
## The share of a walk his men must have slowed to before the guide goes on from a turn (GuideWay).
var guide_goes_on_at: float = GuideWay.GOES_ON_AT
## How far the men are to turn off their front (radians, clockwise on screen, in quarters) to march by
## the flank or to the rear, the mark that was settled for, and how far they have turned (GuideFlank).
var guide_aside: float = 0.0
var guide_aside_mark: Vector2 = Vector2.INF
var _turned_aside: float = 0.0
## How far (wu) the men sidestep, rather than turn to their flank for it (GuideFlank).
var guide_sidesteps: float = UnitManeuver.SIDESTEP_MAX_DISTANCE
## How fast the guide is turning onto the front of his leg (rad/s, signed).
var _guide_turn_rate: float = 0.0
## What the guide was walking (his route and gait, guide_route and guide_speed) when a march order
## came; he keeps at it until the order has reached the men (SoldierKeepingGuide.hold).
var _guide_held_route: PackedVector2Array = PackedVector2Array()
var _guide_held_pace: float = 0.0
## Whether the men kept on each other (SoldierKeeping) on the last body step. A march order that
## comes while they do not (a back-step, a form-up, any march on the slot grid) moves the block on
## the slot grid until it has reached the men, so the guide never stands on a route he never held.
var _kept_on_men: bool = false
## A keeping block that took a new front on arriving (deploy_facing) and whose men have not yet
## formed on it (_men_formed_on_grid): it stands on the slot grid until they have, or until a new
## march. A man who can never come to his place (rock, a friend's body) keeps it there until then.
var _forming_on_new_front: bool = false
## keep_close_rate's default (1/s).
const KEEP_CLOSE_RATE := 2.0
## The rate (1/s) at which a man keeping on his men closes his offset from his place: he walks
## toward it at this rate times the offset, under his arrival ceiling. At 2/s he takes up most of
## a pace's offset in about a second. A man who did not close at all would never recover a
## shove, so a rate at or below zero, infinite or not a number is refused (with a warning) and the last
## rate kept.
var keep_close_rate: float = KEEP_CLOSE_RATE:
	set(value):
		if not (value > 0.0) or not is_finite(value):
			push_warning("keep_close_rate must be positive; keeping %.3f" % keep_close_rate)
			return
		keep_close_rate = value
# Lateral (local X) shift applied on top of the centred formation grid, so an
# anchored (asymmetric) explicatio/duplicatio can hold one flank's edge fixed
# while the opposite flank grows or shrinks (UnitFormation.anchor_shift). 0.0 is
# the plain centred behaviour every other resize/reshape already has. Set once,
# absolutely, by Battle._apply_order_cmd (ORDER_FRONTAGE_ONLY carries it), so
# re-applying the pending order on the tick is idempotent like frontage_override.
var frontage_anchor_offset: float = 0.0
# Physics-frame stamp of the last set_frontage() call that actually changed the
# effective file count, and which direction it moved -- current_maneuver()'s only
# way to report FILE_DOUBLE_DEEPEN/WIDEN, since the order itself retires the same
# tick it's applied (Order.Type.FRONTAGE has no other in-progress state to read).
# -1 means "never" (Engine.get_physics_frames() starts at 0, so 0 alone isn't a safe sentinel).
var _last_reshape_tick: int = -1
var _last_reshape_widened: bool = false
# Physics-frame stamp of the last near-quarter re-deal an order's re-square made
# (_square_fold_for_order taking a quarter line off a fold not already at one), or of the last
# re-forming where the men stand when a rout rallies (_reform_where_men_stand), -1 for never.
# The re-deal swaps the grid's axes, so the men walk to a reshaped footprint as after a frontage
# change; the demo state dump carries it so the defect scan judges that walk as a reshape's
# transit. A fold already at a quarter (an exact quarter, or a drilled one) is re-dealt as before
# and not stamped, so the scan judges those re-deals as it always has. Nothing in the sim reads
# it: a re-deal is not a frontage change, so it must not start the frontage cooldowns or report
# a file-doubling maneuver as _last_reshape_tick does.
var _last_redeal_tick: int = -1
# Whether the block was marching when the last order came (start_order_response): it had a march
# target, or was MOVING on an attack or a chase. The order's re-square, a re-run of it that
# waited (_run_waiting_resquare), and a march correction of its lag (_reface) all read this, not
# the state when they run: the order's own march target is written after the response, so a
# block fighting when it is ordered to march has a march target by the time its waiting
# re-square runs.
var _order_square_marching: bool = false
# Physics-frame deadline through which SoldierBodies._separate_same_unit keeps running its
# full same-unit standoff scan for this unit while NOT fighting (a FIGHTING unit always runs
# it, regardless of this deadline -- see that function's own doc comment). A body's target
# slot moves with the unit during an ordinary march, so it is never within ARRIVE_EPS of it
# and the pass's own is_settled gate could never fire; without this window the pass would
# pay a fresh spatial-hash scan every tick for every marching unit even though marching
# bodies already sit safely apart at min_pitch spacing. set_formation, set_frontage (which
# _apply_file_double_step also funnels through), and reform_ranks each arm this deadline via
# _arm_standoff_settle_window() the moment they actually re-slot the block -- the one event
# that can cross files close enough to trigger the standoff. -1 means "never armed": before
# any re-slot has happened, Engine.get_physics_frames() (>= 0) already exceeds it, so the
# pass is skipped by default rather than by a special-cased sentinel check.
var _standoff_settle_until_tick: int = -1
# Tick until which SoldierBodies.couple leaves `position` alone on its whole-regiment path
# (a unit with no engaged front to anchor on). Armed by a reinforcement insertion: the
# newcomers walk in from a rendezvous behind the host, so for the length of that arrival
# half the block stands well off its slots by design, and the drift average would read
# the approach as the regiment being out of place and back the whole line up to meet it.
# An engaged host is unaffected -- its anchor already reads off its front ranks alone.
# -1 means "never armed", on the same convention as _standoff_settle_until_tick above.
var _anchor_hold_until_tick: int = -1
# Per-body flags (aligned to _sim_soldier_pos) for the men a hold-ground re-square, or a change
# of width (send_to_new_places), sent walking onto a new slot: SoldierBodies.couple leaves each
# one out of its whole-regiment drift average until he arrives, so the walk is not read as the
# block standing off its slots. A man who changes places meanwhile is flagged again
# (NeighboursTrade). Empty when nothing is in transit. See arm_couple_transit.
var _couple_transit: PackedByteArray = PackedByteArray()
# Whether this unit's men can fight each for himself: in a fight, files with no foe before them go in
# on one near at hand (GoesIn). False for men who fight only as one line, such as a phalanx.
@export var fights_singly: bool = false
# How near his place a foe must stand for a file leader to go in on him.
const GO_IN_WITHIN: float = 5.0 * WorldScaleRef.WU_PER_M
@export var go_in_within: float = GO_IN_WITHIN
# How near he goes, as a share of his own reach.
@export var go_in_stand_frac: float = 0.5
# Which men go in on a foe this tick (GoesIn.step), one byte a man; read again every tick.
var _going_in: PackedByteArray = PackedByteArray()
# For how many ticks yet each man whom the fight has sent off his place is not heard in full on where the
# block stands (GivingGround.read_off_men), one byte a man, 1 at the least till he is back in it. Once the
# fight is over FormsAgain counts in it.
var _off_his_place: PackedByteArray = PackedByteArray()
# Whether the men form again on the leader of their middle file after a fight (FormsAgain). False:
# on whoever is guide, as a rule the right-hand man.
@export var forms_on_standard: bool = true
# Where the block stood from the middle of its men when last read off them (GivingGround.read_off_men),
# and on which tick.
var _stood_off: Vector2 = Vector2.ZERO
var _stood_tick: int = -1
# The foes' men who stand near this unit's as this tick's step begins (GoesIn.look): where each
# stands, and in z the longer of the two units' weapon reaches.
var _foes_beside: PackedVector3Array = PackedVector3Array()
# Tick past which _couple_transit lapses even if some man never arrived (a body jammed
# against a friend or terrain), so no man stays out of the average for good. -1 means
# "never armed", on the same convention as the two ticks above.
var _couple_transit_until_tick: int = -1
# The slots as they stood when the current in-place turn began, with the `position` and the
# turn's goal facing they were captured at (see turn_start_slots). Empty outside a turn.
var _turn_start_slots: PackedVector2Array = PackedVector2Array()
var _turn_start_position: Vector2 = Vector2.ZERO
var _turn_start_target: Vector2 = Vector2.ZERO
# The state this unit was in on its previous physics tick, read only to notice a unit
# LEAVING a fight or a rout: both leave the bodies wherever the press or the flight put
# them, and the walk back to pitch spacing is the same file-crossing traversal a re-slot
# is, so each arms the standoff watch like one. Tracked as a previous-tick reading rather
# than at every assignment site because state changes on many paths (an enemy dying or
# routing, a rally timer, an order retiring), and a one-tick lag costs nothing here.
var _standoff_prev_state: int = State.IDLE
# "Close the ranks": whether the auto (non-override) frontage is currently
# stepped down a notch to reform the casualty-thinned survivors into a deeper, denser
# block instead of holding the full-strength line's width. A single cached bool, not a
# recomputed-every-call fraction check, so the step is a discrete ONE-TIME reflow at the
# threshold crossing rather than a continuous per-tick recompute (the same churn the
# stable-frontage design already avoids -- see UnitFormation.frontage's docstring).
# Updated once per tick in _physics_process via UnitFormation.should_close_ranks, which
# hysteresis-gaps the contract/recover thresholds so a unit hovering near the line
# doesn't flap back and forth. Ignored while frontage_override is set -- a player's
# explicit frontage always wins, same as the auto width it stands in for.
var _ranks_closed: bool = false
# Extra rotation (radians) applied to the formation slot grid, on top of the unit heading.
# A quarter-turn turns every soldier in place WITHOUT reorganising the grid: each man
# faces a new way but stands where he stood. unit.facing rotates 90°, and this offset cancels
# that rotation in soldier_world_slots so the slots stay put -- the men don't drift. 0 = the
# grid is square to the heading (the default). A fresh move order squares it
# (_square_fold_for_order): in contact, not until the block is clear; otherwise by reflecting
# its nearer half-turn in place and turning the residue out at a bounded rate. A quarter fold and
# a far-tier block are still squared in one tick (the men of a quarter fold take the nearest
# cells of the squared grid; a far block has no bodies on its slots), and an order to a block
# that is not marching deals a grid within QUARTER_REDEAL_BAND of a quarter again at the quarter
# in one tick, with only the rest turned out at the bounded rate, when the block's shape suits it
# (_quarter_redeal_suits_shape). A rout
# keeps it, and the rally squares it to the heading. The part a combat re-face at grips in a
# foot block folded in (_absorbed_fold) is also squared on its own, with no order, once the
# block is out of contact (_bleed_absorbed_fold).
var _formation_angle: float = 0.0
# How far (rad) the slot grid still trails a small heading correction (_reface): the grid
# stands at facing + _formation_angle + _grid_lag (grid_fold). A correction under
# FACING_SNAP_ABSORB_THRESHOLD turns `facing` at once but leaves the grid where the men stand,
# and _advance_grid_lag then turns the grid after the heading at a bounded rate. Kept apart from
# _formation_angle, which records the turns the men made in place (drills, snap-absorbs, engage
# re-faces) and is read as such by reform_ranks and the rally; a lag is only a grid on its way
# to square. _reface folds a lag that grows past the threshold into _formation_angle, contact
# with the enemy folds one the block carries into it (_advance_grid_lag), and a rout folds
# whatever is left, so the grid stays where it stands in each case. The first two are turned out
# later (_give_back_grid_lag); the rally squares the last.
var _grid_lag: float = 0.0
# True while _grid_lag holds a fresh order's re-square of the fold (_square_fold_for_order)
# rather than a march's heading correction. Such a lag may stand at up to a quarter-turn and is
# not folded by _reface for standing or growing past the threshold. Grown past a quarter-turn by
# a march's correction, or carried into enemy contact, it is folded as any lag is and the
# re-square waits to run again (_resquare_pending). Cleared when the lag closes or is folded.
var _grid_lag_resquare: bool = false
# True while a fresh order's re-square of the fold waits for the block to leave enemy contact
# (_square_fold_for_order): it runs, holding ground, once the block has been out of contact for
# RESQUARE_CONTACT_CLEAR_TIME (_contact_clear_time) and is not turning in place
# (_advance_grid_lag). Also set when a combo's file double folds a lag where the grid stands
# over a quarter fold (_apply_file_double_step), so the grid it leaves between square and a
# quarter is squared from there. A later order decides afresh; a rout drops it, since the rally
# squares the fold.
var _resquare_pending: bool = false
# The part of _formation_angle (rad, signed like it) that combat re-faces at grips in a
# foot block folded in (_face_dir's absorb), the march lags a fight or a fast-swinging
# heading left folded (_give_back_grid_lag), and the way left to square when foot march on a foe
# with their ranks askew from a turn too wide for a lag (_count_fold_to_square), counted apart from
# the rest of the fold (an engage re-face, a drill, a snap-absorb) so it can be squared on its
# own and without an order. On a tick the block is out of enemy contact and not turning in
# place, _advance_grid_lag takes a bounded step of it out of the fold (_bleed_absorbed_fold),
# turning the slot grid onto the heading no faster than the man on the farthest slot can jog;
# back in contact the steps stop and the rest waits. A step is taken only while it brings the
# grid nearer its nearest square line (0 or a half-turn), and the rest is dropped once it
# cannot: an absorb that ran against an earlier engage fold undid part of it, and giving that
# back would turn the grid off square. Squaring the whole fold instead, as an order does,
# reflects a fold near a quarter-turn by a half-turn and leaves a residue near a quarter for the
# grid to turn out. Zeroed by whatever squares the whole fold: an order's re-square
# (reform_ranks), a quarter-fold file double, the rally's heading turn, and a rout (the rally
# squares the fold). Every other write to the fold but a drill settling (an engage re-face, a
# snap-absorb, a lag folded by _fold_grid_lag) drops it too, so it never takes back more than
# the turns it counted and never carries the grid past a turn made on top of them. Foot that
# march on a foe with no count standing, or turn past the threshold there, count again from
# there: all that is left of the fold to its nearest square line, whatever left it
# (_count_fold_to_square).
var _absorbed_fold: float = 0.0
# The net drill turn (rad) that absorbs counted in _absorbed_fold cleared from the drill record
# (_drill_turn_fold): an absorb clears the record, as reform_ranks needs, but a quarter drilled
# before the absorbs is still a line the squaring should bring the grid back to. Read by
# _bleed_absorbed_fold and _give_back_grid_lag, and only while the count is set. Handed back to the record
# (_restore_absorbed_drill_turn) when the count ends with the fold back where the drills left
# it: the squaring gives the whole count back, or stops on the drilled line, or later absorbs
# cancel the count exactly; the fold then comes from drills alone again, so a later bout of
# absorbs squares to the same drilled line. Dropped instead when the squaring stops short of the
# line, where the fold no longer comes from drills alone, as after a snap-absorb. Any other end
# of the count leaves it stale, so the first absorb of a fresh count starts it again from that
# absorb's record, and foot that count afresh on the way to a foe start it from nothing.
var _absorbed_drill_turn: float = 0.0
# How long (s) a block must have been out of enemy contact before a fresh order's re-square of
# its fold runs (_contact_clear_time). The fight's own measure of having let go of a block,
# ENGAGED_LINGER (30 ticks). Between bouts a fight lets go of a block for a few ticks at a time:
# on 67cbaa99, where a re-square ran on the first tick clear, the seed-0 catalog had waiting
# re-squares meet breaks of 1, 1, 2, 2, 21, 22 and 41 ticks, and each of its 4 re-squares that ran
# (all battle_ai_leaders uid 4) was back in contact 1 to 11 ticks later, cut short where it stood.
# At 30 ticks the seed-0 catalog at b236be47 runs one (cannae_scale uid 14 at tick 270, back in
# contact 12 ticks later).
const RESQUARE_CONTACT_CLEAR_TIME: float = ENGAGED_LINGER
# Float slack (s) on reaching RESQUARE_CONTACT_CLEAR_TIME: thirty 1/60 s ticks sum to
# 0.49999999999999994, short of 0.5, so without it the gate first passes on tick 31.
const RESQUARE_CONTACT_CLEAR_EPS: float = 1.0e-6   # solver epsilon
# How close (rad) to a quarter-turn the grid of a block an order squares must stand for the
# re-square to deal the quarter again from where the men stand in one step and turn out only the
# rest (order_square_line), rather than turning out the whole fold off square or a half-turn.
# Measured on lone 18 wu-pitch foot blocks of 30 to 200 men at their own frontage (8 to 19 files),
# a 4-file column and a 9-file troop of 80 horse, in both reform layouts, each folded 5 to 20
# degrees either side of a quarter and squared holding ground, counting each man's walk until the
# block settles: within 10 degrees the re-deal walks the men 2 to 91 percent less than the wheel,
# save one block 8 degrees off (48 men in row-major order, 6 percent more), and it crosses 0 to 7
# men over the centreline against the wheel's 7 to 78. At 12 degrees blocks of 48, 72, 84 and 200
# men walk 2 to 14 percent more re-dealt. A wider block walks more re-dealt at every distance, as
# it does at an exact quarter, since the lateral order it is dealt by runs along its short side
# once the grid's axes swap: such a block keeps the turn-out (QUARTER_REDEAL_MAX_ASPECT).
const QUARTER_REDEAL_BAND: float = deg_to_rad(10.0)
# How far (rad) past a quarter-turn an order's re-square of a block marching when it came
# (_order_square_marching), whose half-turn re-deals its men in depth (_march_keeps_line), still
# turns its whole fold out onto square rather than taking the half-turn (order_square_line).
# The band is measured from square, and a reflection by reform_ranks leaves such a grid's fold
# at square under a toggled mirror, so a fold drifting a few degrees across a quarter does not
# turn a quarter-turn wheel into its mirror, and a reflection is not undone by the next. The
# nearer split alone flips between the two either side of a quarter. Past the quarter the
# reflection costs a re-deal on the march, and a marching block re-dealt, in depth or at a
# quarter-turn, re-forms worse than one wheeled. A full grid's half-turn moves no man
# (reform_ranks keeps its +-PI fold), so such a block takes the nearer split. Measured on
# sweep_routers uid 4 (30 men on 8 files chasing at up
# to a sprint, its first order re-square 92 to 99 degrees off on seeds 0, 1 and 3, later ones 103
# and 112 degrees off on seeds 1 and 3), dense 2-tick dumps of the clip's 260 ticks judged with no
# exemption, seeds 0 to 4: worst shape residual 21.8, 19.1, 20.9, 21.8 and 11.1 against the
# nearer split's 23.9, 22.4, 20.9, 23.7 and 11.1, and closest pair at least 4.46 wu on every
# seed against 0.8, 0.4 and 1.3 on seeds 0, 1 and 3. Re-dealt at the quarter instead, it reads 30
# to 32 from the re-deal on, never settling. At 15 degrees seed 3's second re-square, 112 degrees
# off, takes the half-turn and reads 25.0.
const MARCH_SQUARE_BAND: float = deg_to_rad(25.0)
# The widest slot grid, as a multiple of its depth (outermost slot centres, at their pitches),
# whose near-quarter fold an order re-deals at the quarter (_quarter_redeal_suits_shape); a wider
# one turns its whole fold out. Measured with the walk above, holding ground, at folds of 80 to
# 100 degrees on 15 blocks of 40 to 120 men (both layouts where the grid is partial). Each block's
# width over its depth, and the re-deal's walk over the wheel's at its worst fold:
# - at or below the cut: 40 horse on 10 files 1.00 (0.57), 60 horse on 15 files 1.56 (0.74),
#   66 men on 12 files 2.20 (file major 0.84; row major 1.05, its mean over the band 0.98),
#   72 on 12 2.20 (0.93), 55 on 11 2.50 (0.96), 84 on 14 2.60 (0.98), 60 on 12 2.75 (1.00);
# - above it: 110 and 120 men on 18 files 2.83 (1.26 to 1.34), 65 on 13 and 96 on 16 3.00 (1.21,
#   1.25), 60 horse on 20 files 3.17 (1.22), 48 on 12 3.67 (1.18), 120 on 20 3.80 (1.56) and
#   60 on 15 4.67 (1.37).
# The cut sits between 2.75 and 2.83; a grid exactly at 2.8 (15 files on 6 ranks) re-deals.
const QUARTER_REDEAL_MAX_ASPECT: float = 2.8
# Relative slack on that comparison, so a grid exactly at the cut is decided the same whatever its
# pitches round to: 14 file pitches against 2.8 times 5 rank pitches, equal in exact arithmetic,
# can land a rounding step either side of each other in floating point.
const QUARTER_REDEAL_ASPECT_EPS: float = 1.0e-6   # solver epsilon
# How long (s) the block has been out of enemy contact, counted by _advance_grid_lag on every
# non-routing tick and held at RESQUARE_CONTACT_CLEAR_TIME once it gets there. A fight lets go
# of a block for a tick or a few between bouts (_in_enemy_contact has no hysteresis of its own),
# so the re-square of a fold counts the block as still in the fight until this reaches the
# threshold (_square_fold_for_order, _advance_grid_lag). A rout zeroes it.
var _contact_clear_time: float = RESQUARE_CONTACT_CLEAR_TIME
# The rate (rad/s, signed like an angle) _advance_grid_lag turned the slot grid about the anchor
# this tick, and carries to the next. SoldierBodies.step feeds it forward to the unit's
# bodies. Zero while no lag is left.
var _grid_lag_rate: float = 0.0
# The net turn of the in-place drill leaves -- QUARTER_TURN (a Q/E drill, or a lateral pivot's
# legs) and ABOUT_FACE (a V drill, or a rear move's turn) -- that have settled into
# _formation_angle since anything else last moved it: _settle_order_turn adds each such leaf's
# turn (every turn that settles there is one of these two leaf types), and every other write to
# the fold -- a snap-absorb, a combat re-face absorbed at grips in a foot block
# (_face_dir's absorb), an engage re-face, a reform, a quarter-fold file double, the rally's
# squaring of the fold -- clears it, and so does a rout, which keeps the fold itself (a
# snapshot restore restores it with the fold). A new write to _formation_angle must do one or
# the other, with two exceptions. Squaring an absorbed fold (_bleed_absorbed_fold) takes back
# only a turn made under any drills since (a drill settling keeps the absorbed count, and an
# absorb after the drill clears the record), so it leaves the record standing. And the drill
# turns an absorb cleared are held in _absorbed_drill_turn and put back into this record by
# _restore_absorbed_drill_turn when the fold returns onto them: when the squaring reaches its
# target, or when absorbs cancel to a count of zero in _absorb_into_fold. So it only ever
# describes drill turns made on top of whatever fold was already there. reform_ranks reads it
# for what the angle alone cannot tell: a fold whose drills net a quarter is re-paired, and one whose
# drills net a half-turn is reflected like an about-face, even when a leftover snap-absorb fold
# underneath puts the angle off a quarter or a half-turn. A snap-absorb or engage fold made after
# the drill drops the record first. Foot marching on a foe drop it with the fold as it stands
# (_reface), and so does a march lag folded over ranks that lie nearer their heading's own square
# line than the drilled one (_give_back_grid_lag): both square to the heading.
var _drill_turn_fold: float = 0.0
# True for exactly one thing: a re-square performed by reform_ranks() of an about-face fold --
# _formation_angle at +-PI, or a fold whose drills net a half-turn (_drill_turn_fold) while it is
# nearer a half-turn than square -- whether a countermarch or a hold-ground re-square. A single
# rigid rotation of the whole grid by ang (the normal soldier_world_slots formula) is a POINT
# reflection -- it negates both the file (lateral) and rank (depth) axes of every local slot,
# which is correct for holding a body's world position steady DURING the turn (that's the
# identity-holding invariant _settle_order_turn relies on),
# but wrong for the reform that follows: re-squaring the grid should only reverse rank order
# within each file (a countermarch), never swap a soldier to the opposite flank. While this flag
# is set, soldier_world_slots negates each local slot's file (x) coordinate before rotating by the
# CURRENT ang -- a depth-only reflection -- so a body that stood in the front rank on one flank
# lands in the rear rank on that SAME flank, matching real countermarch drill. reform_ranks
# toggles it (a second about-face reflection inside one order takes it off again).
# set_current_order() bakes it into the soldier-to-slot assignment (_bake_formation_mirror), so a
# fresh order starts unmirrored with every man's slot exactly where the mirror had put it;
# simply dropping the flag would swap every off-centre man to the opposite flank. set_frontage()
# bakes it too, before writing its anchor shift, which callers compute in the unmirrored frame
# (see unmirrored_anchor_offset). _rout() bakes it too, so a mirrored block that breaks keeps
# every man's slot on his own flank.
#
# Deliberately NOT cleared by _settle_engage_turn() or _face_dir()'s snap-absorb branch: those
# both fold a rotation into _formation_angle specifically to hold `ang` (soldier_world_slots'
# rotation) INVARIANT across the facing change, so bodies don't surge. This flag has no bearing
# on whether `ang` is invariant -- a mirrored slot rotated by the same `ang` is exactly as
# stable a mapping as an unmirrored one -- so leaving it alone there preserves that no-surge
# guarantee. Forcing it to a new value in the SAME tick `ang` is held constant flips every
# off-centre soldier's sign for that tick even though nothing about the rotation changed: the
# exact point-reflection bug this flag exists to fix, just triggered by an engage re-face or a
# large facing snap instead of a reform, for a unit still marching after a countermarched
# reform.
var _formation_mirror_x: bool = false
# Whether the index-order layout a slot grid falls back to (row major's identity grid, file
# major's index-order fill, the square's identity fill) is laterally reflected. Toggled when
# set_current_order bakes _formation_mirror_x into the assignment arrays: those arrays carry
# the reflection, but a fallback rebuilds from index order, which would otherwise drop it and
# send every off-centre man to the other flank. See _bake_formation_mirror and
# _fallback_assignment.
var _fallback_mirror_x: bool = false
# Facing to pivot to once a move order's destination is reached, set by a
# drag-to-form-up order so the unit deploys facing the dragged line rather than its
# march direction. Vector2.ZERO means "keep the march facing" (no deploy turn).
var deploy_facing: Vector2 = Vector2.ZERO
# A commanded heading held throughout a move order so the unit translates toward
# its target WITHOUT turning to face travel -- the side-step maneuver (a small
# lateral shift shuffles sideways instead of pivoting). The unit also moves at a
# measured walk while this is set, to keep its ranks orderly. Vector2.ZERO means
# "face the travel direction" (the default turn-and-march), set per order in
# Battle._apply_order_cmd via UnitManeuver.
var ordered_facing: Vector2 = Vector2.ZERO
# The front a plain march holds all the way, at the pace it was ordered, when its mark lies on the
# ground the block stands on: the commander's word, given once with the order (_settle_front_for).
# Vector2.ZERO means the block turns to its march.
var march_front: Vector2 = Vector2.ZERO
# Stance values from Battle.OrderMode that Unit's own behaviour reacts to, mirrored
# as plain ints to avoid a Unit<->Battle preload cycle (kept in sync with the enum;
# Battle._ready asserts they match). NORMAL is 0 (Unit's default order_mode).
#
# These ARE the reactive ROE (rules-of-engagement) modes the unified orders-queue design
# calls for (docs/orders-queue-design.md, "Standing conditional behavior = the mode
# layer"): durable Unit state a StanceOrder writes, that modifies how the CURRENT order
# executes rather than branching inside it. HOLD is "don't chase past what's already
# engaged" (the _think fallthrough at the bottom of the enemy branch skips the
# auto-advance-on-a-near-enemy path when order_mode == ORDER_HOLD); it does NOT suppress
# fighting or firing at whatever is already in range/contact, so "hold UNTIL in range THEN
# fire" needs no HOLD-specific carve-out -- a ranged unit fires at anything within its live
# missile_range (default RANGED_RANGE) unconditionally
# (see the is_ranged branch below _think's ORDER_SUPPORT early return),
# i.e. fire-at-will is the default rather than a mode of its own.
# CYCLE_CHARGE is the caracole/repeated-charge ROE; SKIRMISH is the ranged kite-at-range
# ROE; ATTACK_FLANK/ATTACK_REAR bias the approach angle. Phase 4 is the promotion
# referenced above: these were a "crude version" per the design doc before the guard
# vocabulary (Order.Guard / OrderGuards.gd) gave the queue a first-class way to gate an
# order's own early completion on one of them.
# CHASE is relentless pursuit: it overrides the normal disengage-on-plain-move-order
# path (the _think fallthrough that lets a unit break contact/pursuit when it has no
# explicit target_enemy — see the in_contact/elif target_enemy branches below) so a
# chasing unit keeps closing on and re-engaging the SAME fleeing/repositioning enemy
# instead of peeling off to obey a later move order or drift onto a closer distraction.
# It does not change target ACQUISITION (UnitTargeting.current_target/nearest_enemy
# already let a pursuer keep and re-close on a routing enemy indefinitely); it changes
# what makes the unit let go of a target once it has one.
# GIVE_GROUND is an explicit player-facing withdrawal: an engaged unit under this stance
# actively backs away from its nearest enemy at a constant rate (SoldierMeleeStandoff's
# give_ground_bias), regardless of reach comparison, while still fighting and taking/
# dealing damage normally. This is the deliberate opt-in counterpart to the passive
# reach-asymmetric standoff (SoldierMeleeStandoff.standoff_bias) — that pass deliberately
# never backs a longer-reach soldier away on its own (see that class's doc comment), so a
# player who genuinely wants an engaged unit to retreat and hold distance has to command
# it explicitly with this order instead. It overrides the passive outreached-press bias
# for the same soldier (see SoldierMeleeStandoff.accumulate) — a give-ground unit that is
# ALSO outreached backs away rather than pressing in, since the player's explicit order
# wins that conflict. order_mode is otherwise orthogonal to this stance: no morale/rout
# exemption is needed (morale erosion and rout thresholds don't key off order_mode or
# position, so a retreating-while-fighting unit is treated exactly like any other engaged
# unit for morale purposes).
# MULTIPLE_ENGAGE is the melee-maneuver counterpart to a unit that finds itself fighting
# more than one enemy regiment at once (surrounded, or pressed from two directions by an
# enemy that split around it). Three effects, all gated on genuinely having 2+ distinct
# enemy Unit instances within melee contact range at once (see _adjacent_engaged_enemy_units
# and its call sites, _face_for_action, _multiple_engage_reflow, and the strike-target
# cycling in _think()): the unit holds its current facing instead of turning to bring the
# front to bear on whichever single foe target_enemy happens to resolve to (a facing turn
# would just whipsaw toward whoever `dir` points at this tick as target_enemy flips between
# the several attackers); it widens its own frontage to roughly the combined width of every
# adjacent enemy so its line can actually reach all of them instead of presenting a narrower
# front than the fight has grown to; and it rotates target_enemy among the adjacent set
# after each landed strike, so damage spreads across all of them instead of every strike
# landing on whichever one target_enemy first resolved to. Below 2 adjacent enemies
# (approaching, or only one opponent in contact so far), all three effects no-op and the
# unit behaves exactly as it would under NORMAL.
const ORDER_HOLD := 1
const ORDER_ATTACK_FLANK := 2
const ORDER_ATTACK_REAR := 3
const ORDER_SKIRMISH := 4
const ORDER_SUPPORT := 5
const ORDER_CYCLE_CHARGE := 6
const ORDER_SWEEP_ROUTERS := 7
const ORDER_ROLL_THE_LINE := 8
const ORDER_PIN_DOWN := 9
const ORDER_ALL_OUT_ATTACK := 10
const ORDER_CHASE := 11
const ORDER_WEDGE_CHARGE := 12
const ORDER_KNOCKBACK_FOCUS := 13
const ORDER_GIVE_GROUND := 14
const ORDER_PUSH := 15
const ORDER_MULTIPLE_ENGAGE := 16
# MARCH_TO_CONTACT: an advance-to-contact stance for a plain move order. NORMAL's
# existing "plain move order with no explicit target = disengage/push through" rule
# (see the ranged and melee gates in _think()) lets a marching unit auto-acquire and
# then walk straight past a hostile it crosses -- correct as the deliberate default,
# but sometimes the player wants the unit to stop and fight anything it meets along an
# already-queued route, then continue once the fight is over. MARCH_TO_CONTACT does
# exactly that: it widens the same two gates' disjunction so an auto-acquired foe
# (target_enemy == null, not chasing) still triggers
# fire/melee under a plain move order, instead of only under an explicit attack order or
# no move order at all. It deliberately does NOT clear has_move_target anywhere, so the
# queued destination survives the fight untouched -- once the enemy dies, routs out of
# range, or otherwise leaves contact, the very next tick falls through to the ordinary
# "obey the move order" branch and the march resumes on its own, exactly the way
# ORDER_CHASE's held move_target already resumes a march once its quarry is gone. Unlike
# CHASE, which actively seeks out and relentlessly pursues one target indefinitely,
# MARCH_TO_CONTACT never chases -- it only stops for whatever is already in range/contact
# during a move, and lets a foe that breaks contact go rather than following it.
const ORDER_MARCH_TO_CONTACT := 17
# BRACE: a deliberate "plant and hold" stance for receiving a charge. Behaves like
# ORDER_HOLD everywhere movement/intermixing is concerned (see the ORDER_HOLD exclusions
# in _think(), _tick_intermixing(), and _is_melee_intermixing_with() below -- BRACE joins
# every one of them) so a bracing unit never presses forward, auto-advances, or
# intermixes with the enemy line. Its distinguishing effect is soldier_brace(): once
# held still under this order for BRACE_SETTLE_TIME, it grants the full braced-posture
# bonus instead of the lesser merely-engaged baseline.
const ORDER_BRACE := 18
const ORDER_FLANKING_MANEUVER := 19

# Movement gait for a MOVE order (Battle.Gait), duplicated as plain ints for the same
# decoupling reason as the ORDER_* constants above: WALK (single click), JOG (double),
# RUN (triple), SPRINT (quadruple+). See Battle.gd's Gait enum.
const GAIT_WALK := 0
const GAIT_JOG := 1
const GAIT_RUN := 2
const GAIT_SPRINT := 3

# Nudge direction (Battle.NudgeDir), mirrored as plain ints for the same decoupling
# reason as the ORDER_*/GAIT_* constants above -- current_maneuver() reads
# current_order.dir against these to tell a side-step from a back-/forward-step.
const NUDGE_LEFT := 1
const NUDGE_RIGHT := 2
const NUDGE_BACK := 3
const NUDGE_FORWARD := 4

# Formation modes: how tightly the regiment is packed, plus the two shielded
# close-order stances built on TIGHT's locked-shield density, and the two hollow-square
# (anti-cavalry ring) variants.
# TIGHT: soldiers close ranks — better missile defense (shields raised) and
#        better charge resistance, at the cost of a smaller footprint.
# NORMAL: default spacing.
# LOOSE: soldiers spread out — wider area coverage.
# SQUARE (orbis): the all-around defensive ring, tuned as a last-stand stance. Soldiers
#         face spears/shields outward on every side, so the unit presents no weak flank
#         or rear to cavalry: the flank/rear damage multiplier no longer applies against
#         it, and it braces a charge coming from ANY direction. The price is mobility (it
#         crawls) and reduced offensive output. Its distinguishing trait vs SCHILTRON is
#         morale: a ring making its last stand holds together better under losses
#         (ORBIS_MORALE_EROSION_RESIST).
# SCHILTRON: the same hollow-square geometry as SQUARE/orbis, but tuned as the cavalry
#         specialist — a denser hedge of levelled spears braces a charge harder than the
#         orbis does (a lower charge floor / stronger backfire), at the cost of hitting
#         even softer in return (SCHILTRON_ATTACK_FACTOR below SQUARE_ATTACK_FACTOR). No
#         morale bonus — unlike orbis, it isn't a last-stand stance, just the hard
#         anti-cavalry counter.
# SHIELD_WALL: shields locked edge-to-edge in a static line. Strong FRONTAL missile
#        and melee defense, but slow and immobile — a holding stance.
# TESTUDO: shields locked front, sides, and overhead. Very strong missile defense
#        from ALL directions, but very slow and weak in melee — a turtle vs arrows.
const FORMATION_NORMAL := 0
const FORMATION_TIGHT := 1
const FORMATION_LOOSE := 2
const FORMATION_SQUARE := 3
const FORMATION_SHIELD_WALL := 4
const FORMATION_TESTUDO := 5
const FORMATION_SCHILTRON := 6
# In tight formation, shields reduce incoming missile damage by this fraction.
const TIGHT_MISSILE_DEFENSE: float = 0.25
# In tight formation, this fraction of a cavalry charge bonus is absorbed
# (braced soldiers brace against the impact — not a full reversal like anti-cav).
const TIGHT_CHARGE_ABSORPTION: float = 0.55
# Shield wall: shields locked edge-to-edge cut incoming FRONTAL missile damage by this
# fraction (a flank/rear shot bypasses the wall and lands full). A braced wall also
# blunts frontal melee, cutting frontal melee damage taken by SHIELD_WALL_MELEE_DEFENSE.
const SHIELD_WALL_MISSILE_DEFENSE: float = 0.55
const SHIELD_WALL_MELEE_DEFENSE: float = 0.35
# Testudo: shields lock overhead too, so missile fire is blunted from EVERY direction
# by this fraction. But the men are packed head-down under cover and can barely fight,
# so their melee output is cut by TESTUDO_MELEE_PENALTY.
const TESTUDO_MISSILE_DEFENSE: float = 0.7
const TESTUDO_MELEE_PENALTY: float = 0.5
# The two shielded stances plant and barely move; their top pace is capped to this
# fraction of normal (shield wall creeps, testudo shuffles). NORMAL/TIGHT/LOOSE = 1.0.
const SHIELD_WALL_SPEED_SCALE: float = 0.4
const TESTUDO_SPEED_SCALE: float = 0.3
# Separation-radius scale factors per formation mode.
const TIGHT_SEPARATION_SCALE: float = 0.75
const LOOSE_SEPARATION_SCALE: float = 1.35
# Anti-cavalry square (orbis / schiltron). Both variants share the defining trait of
# all-around defence: no weak flank/rear facing vs cavalry. UnitCombat reads these
# (gated on in_square(), true for SQUARE and SCHILTRON alike):
#   * a squared unit takes NO flank/rear damage multiplier -- an attack from any
#     direction is treated as frontal (flank_multiplier returns 1.0). The ring
#     presents spears/shields on every side.
#   * a charge into the square backfires like set anti-cav spears from any direction --
#     the same speed-scaled reversal, floored at the variant's charge floor, so cavalry
#     can't find an open side to hit at full impact.
# The shared cost: mobility (SQUARE_MOVE_FACTOR of pace for both variants). Offence and
# charge-bracing strength diverge below -- that's what makes them distinct stances
# rather than one generic square.
const SQUARE_CHARGE_BACKFIRE: float = 0.5
const SQUARE_CHARGE_FLOOR: float = 0.6
const SQUARE_MOVE_FACTOR: float = 0.4
const SQUARE_ATTACK_FACTOR: float = 0.7
# Orbis: the last-stand ring. Its offence/charge-bracing sit at the original square's
# baseline numbers above; its distinguishing trait is morale (ORBIS_MORALE_EROSION_RESIST
# below) -- a regiment making its final stand holds its nerve better under losses.
# Erosion resistance: a fraction ORBIS_MORALE_EROSION_RESIST of the normal morale hit from
# a casualty is what actually lands (0.7 = 30% less morale erosion per casualty) --
# register_casualties scales base_erosion by this for a unit in orbis.
const ORBIS_MORALE_EROSION_RESIST: float = 0.7
# Schiltron: the cavalry specialist. A denser hedge of levelled spears braces a charge
# harder than the orbis does -- a lower floor and a stronger backfire, so cavalry that
# rides into a schiltron comes off worse than riding into an orbis -- at the cost of
# hitting even softer in return than the orbis's already-reduced offence. No morale bonus:
# unlike orbis this isn't a last-stand stance, just the hard anti-cavalry counter.
const SCHILTRON_CHARGE_BACKFIRE: float = 0.75
const SCHILTRON_CHARGE_FLOOR: float = 0.45
const SCHILTRON_ATTACK_FACTOR: float = 0.55
# Both the square (orbis) and the schiltron pack to the same synaspismos floor as TIGHT
# (shields locked outward), so they reuse TIGHT_SEPARATION_SCALE and keep spacing_scale
# at 1.0.
# Density scales on the type's authored slot-center pitch (FORMATION_SPACING on foot;
# cavalry's loadout file_pitch_m / rank_pitch_m). TIGHT is that floor (synaspismos
# ~0.45 m on foot, knee-to-knee 1 x 3 m on horse). NORMAL is pyknosis at 2x (the
# default fighting order). LOOSE is true open order at 4x (marching / file-relief).
# Square and schiltron stay on the Tight floor; Shield Wall / Testudo squeeze below it.
const TIGHT_SPACING_SCALE: float = 1.0
const NORMAL_SPACING_SCALE: float = 2.0
const LOOSE_SPACING_SCALE: float = 4.0
# Line-relief file corridor: ONLY a block whose derived file clearance is already
# positive (file_clearance_wu() > 0 -- slot-center pitch minus the two body
# half-widths) may spread ranks so a partner can march between files. At
# synaspismos / cavalry knee-to-knee the derived gap is ~0 and files stay packed;
# that cost is intended. Within an open block, only the ranks the partner is
# actually passing through spread -- ranks it has not reached stay on the base
# grid, since widening the whole block the moment the swap arms spends the
# misslotted budget on men who are not yet in the way. Peaks when two
# already-open blocks overlap (same distance gate as
# Order.resolve_friendly_target). Restages Stage E's render-only relief spread
# as formation-slot physics.
const RELIEF_CORRIDOR_SPREAD_MAX: float = 0.45
# How many ranks ahead of the partner's current footprint the lane begins to
# open, so the men have two ranks of travel to step aside before the partner arrives.
const RELIEF_CORRIDOR_LOOKAHEAD_RANKS: float = 2.0
# SHIELD_WALL and TESTUDO lock their shields edge-to-edge, so unlike TIGHT/SQUARE
# (which pack to the synaspismos floor and stop there) they squeeze the
# grid spacing BELOW that floor -- a real, measurable tightening of the block on top
# of their combat-multiplier bonuses above, not just a flag. TESTUDO packs tighter
# than SHIELD_WALL (an overhead-locked roof needs the men closer than a single-rank
# wall does).
const SHIELD_WALL_SPACING_SCALE: float = 0.75
const TESTUDO_SPACING_SCALE: float = 0.6
# Enemy-contact CONTAINMENT margin: how much extra world-unit "personal space" a
# shield-wall-class defending soldier's own formation adds to SoldierEnemyContact's
# per-pair contact radius before an attacker counts as touching it (see
# formation_containment_margin below and docs/individual-collision-design.md's
# melee-intermixing-depth note). Scaled off soldier_body_radius() rather than a flat
# metre value so it stays proportionate to the body it protects. Kept small enough
# that even the widest same-type pairing (two infantry, both at this scale) stays
# well inside SoldierSpatialHash.CELL_SIZE's own margin over the raw body-radius floor
# it's pinned against (see that class's own invariant test) -- cavalry never
# contributes a margin (see the function), so this never has to budget for the wider
# CAV_MARK_RADIUS case.
const FORMATION_CONTAINMENT_SCALE_TIGHT: float = 1.0
# NORMAL's own containment margin: well under TIGHT's full value -- "a couple of ranks
# deep" by design intent, not the effectively-zero-intermixing TIGHT gets. A
# FLAT, unconditional value (not gated on prone state the way an earlier, reverted
# attempt was -- see formation_containment_margin's doc comment), so every NORMAL
# soldier gets the identical margin every tick: the contact-pair SET this feature
# resolves against never varies with transient per-soldier state, the same structural
# shape as TIGHT's own margin (which doesn't cause the melee-lock-swirl regression).
const FORMATION_CONTAINMENT_SCALE_NORMAL: float = 0.4
# Melee intermixing: a legacy softening of enemy separation for fighting non-hold
# units. Largely superseded by the engaged-enemy front-rank close-up in _separate
# (which lets lines meet at contact and the per-soldier collision set the spacing);
# kept as a fallback for the non-engaged path. Rise is fraction per second; decay is
# 4x faster so a unit that breaks contact re-solidifies promptly.
const MELEE_INTERMIX_RATE: float = 0.07
const MELEE_INTERMIX_DECAY_RATE: float = 0.28
const MELEE_INTERMIX_MAX: float = 0.85
# How hard a committed melee unit presses onto the enemy while fighting, as a fraction
# of move speed. The separation / engaged-enemy front-rank floor counters it, so the
# value only sets how fast the lines close to contact, not the final spacing.
# AUTO mode walks by default (walk_speed), jogs when a ranged enemy has this unit
# inside its missile_range (jog_speed, under fire), and sprints (move_speed) once its men are
# within charge_distance of the foe's (ChargeGround). WALK mode holds walk pace throughout --
# mandatory for formed stances (shield wall, pike phalanx) that break on a jog.
const SPRINT_START_DISTANCE: float = 200.0   # tuned in wu: gameplay pacing distance from target to start the full-speed charge
const SPRINT_START_DISTANCE_SQ: float = SPRINT_START_DISTANCE * SPRINT_START_DISTANCE
# The open ground at which this unit's men run in on a foe (ChargeGround).
var charge_distance: float = SPRINT_START_DISTANCE
# The share of its men that may stand out of their files as the unit breaks into its charge.
var charge_stragglers: float = 0.1
# Below this current speed a unit counts as stopped for arrival purposes -- small enough
# not to read as motion (every pace/gait is well above it), but nonzero so a unit that has
# braked all the way down its arrival envelope finalizes its order instead of forever
# creeping the last fraction of a wu/s.
const ARRIVE_SPEED_EPSILON: float = 1.0
const ARRIVE_WAIT_S: float = 1.0   # the default of arrive_wait_s
const WHEEL_HELD_LAG := 0.25 * WorldScaleRef.WU_PER_M   # the default of wheel_held_lag
# Below this remaining distance, _move_to stops steering by the raw bearing to the
# target -- see the comment at its use site for why. Comfortably above the routine
# sub-world-unit noise soldier-body coupling introduces each tick, comfortably below a
# march distance that matters.
const BEARING_STEER_FREEZE_RADIUS: float = 8.0
# The arrival envelope is derated below the brake authority by this factor. Tracking
# sqrt(2 * a * d) while only able to shed speed at exactly `a` is neutrally stable: any
# excess speed shrinks d faster, which drops the envelope faster than the unit can shed,
# and the gap grows all the way to the destination. Demanding a decay the shed rate beats
# by a margin makes the ramp lock onto the envelope from above and hold it exactly.
const ARRIVAL_ENVELOPE_MARGIN: float = 0.8
# A re-order's response/reform hold preserves cruising momentum only when the held march
# CONTINUES within ~60 degrees of the current travel (dot >= 0.5). Carrying speed into a
# same-way leg is what the hold's momentum exemption is for; a sharper turn must brake
# during the hold instead -- preserved full-pace `_approach_velocity` otherwise keeps the
# soldier bodies' feed-forward driving them along the OLD heading for seconds while the
# hold's centre-pivot swings their slot grid underneath them, compressing the block into
# genuine body overlap and carrying the whole regiment tens of units past where it was
# told to turn (the reversal-order wedge: a marching unit ordered back the way it came
# spent hundreds of ticks scrambled before the new march actually began).
const REORDER_MOMENTUM_DOT_MIN: float = 0.5   # tuned (cosine of the widest continuing bearing)
# Orderly move orders pivot the block about its centre toward their travel direction at
# this angular rate (rad/s) rather than snapping, so the ranks turn in good order. A
# half-circle (180°) centre pivot takes ~PI / TURN_RATE seconds. Approach marches (an
# attack chase closing on a distant target, the auto-advance on a spotted enemy, a
# support unit's shadow/intercept) pivot the same way via _move_to's formed_turn flag --
# a disciplined regiment turns onto its bearing in good order even when the march isn't
# a player move order, so a pathfield detour can't snap the slot grid out from under the
# soldier bodies (the pre-contact blobbing this replaced). Close-quarters combat cycles
# (skirmish kiting, the caracole peel-back) still snap: they are tight, already-in-contact
# loops where the block barely travels and responsiveness wins. TURN_RATE is the rate at a stand -- an orderly
# march pivot tapers this down as the unit's current speed rises (real turning capacity is
# bounded by the lateral force a moving body/formation can exert without losing footing or
# cohesion), never dropping below TURN_RATE_TAPER_FLOOR of the stationary rate. A first-cut
# linear taper; the deeper pivot-radius/cohesion mechanics of an actual wheel maneuver are
# a dedicated maneuver (the circumductio flank wheel, see wheel()), not this general movement taper.
const TURN_RATE: float = PI
const TURN_RATE_TAPER_FLOOR: float = 0.4
# Share of a body's own acceleration budget a formed march/chase's centre pivot may
# spend redirecting the REGIMENT's cruising velocity (UnitManeuver.max_turn_rate_for_speed,
# via _move_to's pivot_as_formation branch -- only once _current_speed exceeds jog_speed;
# see that branch's own comment for why it's gated there rather than applied always).
# Redirecting a body's own velocity of magnitude V at angular rate omega costs a
# centripetal acceleration of V * omega -- spending the WHOLE body_accel budget on that
# (a factor of 1.0) leaves nothing over for a soldier's own arrival term to close its
# individual residual gap to a still-swinging slot, so the two compete for the same
# budget every tick a pivot and a lagging body coincide. An even split reserves half the
# budget for each side of that competition -- not a further-derived value, just the
# natural default absent a reason to weight one side over the other. Lower reduces the
# growing shear a sustained high-speed pivot leaves behind (verified empirically against
# a long cavalry pursuit); much lower makes the pivot itself look sluggish relative to
# the drill/wheel ceilings above.
const TURN_ACCEL_BUDGET_FRACTION: float = 0.5
# Ratio bounding the corner slot's tangential rotational speed during a formed march turn
# as a fraction of jog_speed (via UnitManeuver.wheel_gait_rate). A deep block's corner slot
# moves slower than the body arrival cap (jog_speed) so a body has positive velocity
# headroom to overcome inertia, close its lag, and maintain formation dressing; a shallow
# block, whose bodies the pivot alone never leaves far behind, keeps the full cap
# (_formed_turn_gait_frac returns 1.0 there by design, so the headroom is reserved only where
# the depth ratio needs it). The derate sets the pivot's pace only: it does not decide which
# corridor band a turning march's bodies use (every march uses the wide one, see
# SoldierBodies.advance_march_target_frac).
const FORMED_TURN_TRACKING_FRAC: float = 0.6
# Live formed turn tracking fraction -- caller-configurable parameter defaulting to
# FORMED_TURN_TRACKING_FRAC above. This is the value a formation reaches once its DEPTH
# RATIO hits FORMED_TURN_DEPTH_RATIO_REF (see _formed_turn_gait_frac) -- a shallower
# formation is derated by less, not by this same flat amount.
var formed_turn_tracking_frac: float = FORMED_TURN_TRACKING_FRAC
# Safe range for formed_turn_tracking_frac is (0, 1]: UnitManeuver.wheel_gait_rate
# multiplies it straight into a gait_speed passed as its own rate_cap floor, so a
# non-positive value would demand a non-positive (or zero) pivot rate and stall a
# formed turn outright, and a value above 1 would let the corner slot outrun the body
# arrival cap (jog_speed) the derate exists to stay under. Clamped (both directly and via
# _formed_turn_gait_frac's own output) with FORMED_TURN_TRACKING_FRAC_FLOOR as a small
# positive floor rather than 0.0, so a caller-supplied 0 (or negative) still produces a
# slow, real pivot instead of a stalled one.
const FORMED_TURN_TRACKING_FRAC_FLOOR: float = 0.05
# Depth ratio (a formation's pivot radius, in units of its own marching corridor band --
# see _formed_turn_gait_frac) at which the corner-slot derate reaches EXACTLY
# formed_turn_tracking_frac. Calibrated against this fix's own reference case, an 80-mount
# Cavalry block: pivot radius 505.9644 wu (pinned by
# test_deep_cavalry_formed_pivot_rate_bounded_for_tracking) over a marching band of
# file_pitch_wu() 40 wu x SoldierBodies.MARCHING_CORRIDOR_PROXIMITY_MULT 4.5 = 180 wu,
# giving 505.9644 / 180 = 2.810913.
const FORMED_TURN_DEPTH_RATIO_REF: float = 2.810913
# Depth ratio BELOW which no derate applies at all (_formed_turn_gait_frac returns 1.0):
# formed_turn_tracking_frac x FORMED_TURN_DEPTH_RATIO_REF above -- the depth ratio at which
# the continuous ramp below would still read frac 1.0 -- so at the default tracking
# fraction, 0.6 x 2.810913 = 1.686548. Below this ratio a formation's own footprint spans
# too few marching-bands for the pivot alone to leave a body so far behind its moving slot
# that it blobs before catching up, so no derate is needed there.
# Between here and FORMED_TURN_DEPTH_RATIO_REF the ramp is continuous and monotone
# (inversely in the depth ratio), reaching formed_turn_tracking_frac exactly at the
# reference ratio and staying there for any deeper block still -- a plain Infantry line
# (depth ratio ~0.85-1.74 across a 30-120 soldier count) stays at frac 1.0 through most of
# that range, dipping only to ~0.97 at its own top end (120 soldiers, ratio ~1.74, just
# past this free zone); a LOOSE Archers block (~1.49) stays at frac 1.0 throughout. Only a
# genuinely deep/wide block like the issue's cavalry, or a tightly-packed 140-strong
# Spearmen block (~1.89), pays a real pacing cost -- that Spearmen cost is a mild ~11%
# (frac ~0.89), not the flat 66.7% a single global constant applied to every formed pivot
# regardless of size, and not the discontinuous snap a two-branch (<=REF full pace, >REF
# derated) form would produce right at the reference ratio itself.
const FORMED_TURN_FREE_DEPTH_RATIO: float = FORMED_TURN_TRACKING_FRAC * FORMED_TURN_DEPTH_RATIO_REF
# Conversio (drill about-face): every soldier turns in place to reverse, so unit.facing
# rotates toward the opposite heading at this rate (rad/s), taking ~0.5 s for a full 180°.
# This is NOT a pivot of the block — neither a centre pivot (move orders) nor a flank wheel
# (circumductio); each man simply turns where they stand. The arrival term in
# SoldierBodies.step is dropped while the turn runs, so soldiers stay at their grid positions
# despite the facing change — they rotate without drifting.
const CONVERSIO_TURN_RATE: float = PI * 2.0
# Wheel (circumductio) swing-rate CEILING: at most a stately quarter-circle over ~1 s.
# Deliberately slower than the in-place CONVERSIO_TURN_RATE — the far flank actually MARCHES
# the arc (the whole regiment rotates rigidly about the hinge). This is only the drill
# ceiling, not the rate every wheel runs at: the outer file's linear pace on the arc is
# rate x radius, so _advance_wheel derives the effective rate each tick from what the
# outermost man can actually run (UnitManeuver.wheel_gait_rate, bounded by jog_speed) and a
# wide or deep block swings proportionally slower — a wheeling line is paced by its outer
# file. The ceiling still governs a narrow block, whose outer file could otherwise jog the
# tiny arc into a whip-around.
const WHEEL_TURN_RATE: float = PI * 0.5
# MOVING wheel (begin_moving_wheel) swing-rate ceiling: double the standing drill's, since a
# cavalry unit galloping through a continuous wheel is a meaningfully brisker maneuver than a
# foot regiment's stately parade-ground pace -- and, like WHEEL_TURN_RATE, only a CEILING:
# UnitManeuver.wheel_gait_rate still bounds the outer file's actual linear pace at move_speed
# (not jog_speed -- the moving wheel is a full-tilt cavalry maneuver, so the outer file is
# expected to run at up to a full sprint, never beyond it), so raising this ceiling only
# speeds up a NARROW block's swing (few ranks/files, small outer radius) rather than ever
# letting a wide block's outer file outrun its own sprint.
const MOVING_WHEEL_TURN_RATE: float = PI

const MELEE_PRESS_FRACTION: float = 0.6
# Press fraction when pursuing a routing target: a pursuer that has reached
# physical contact with a fleeing enemy must press at full speed to keep pace
# rather than falling out of weapon reach.
const ROUTING_MELEE_PRESS_FRACTION: float = 1.0
# Live melee press fractions -- caller-configurable parameters defaulting to
# MELEE_PRESS_FRACTION and ROUTING_MELEE_PRESS_FRACTION above.
var melee_press_fraction: float = MELEE_PRESS_FRACTION
var routing_melee_press_fraction: float = ROUTING_MELEE_PRESS_FRACTION
# Skirmish: a kiting ranged unit backs off when a threat closes inside this
# distance, instead of standing to fire. Above melee contact (~62) and below
# RANGED_RANGE (160) so there's room to fire before being caught.
const SKIRMISH_KITE_DISTANCE: float = 100.0   # tuned in wu, between melee contact and RANGED_RANGE
# Live kite distance -- a caller-configurable parameter defaulting to SKIRMISH_KITE_DISTANCE
# above; equip_missile rescales it to SKIRMISH_KITE_FRACTION of the profile's range.
var skirmish_kite_distance: float = SKIRMISH_KITE_DISTANCE
# How a ranged unit closes on a foe before it halts to loose (MissileReach.opens_fire): until this
# share of its men reach him, or its nearest man stands within this fraction of the missile range.
var missile_bearing_share: float = 0.5
var missile_closing_fraction: float = 0.75
# Whether the unit stands and looses this tick (_think sets it afresh each tick). Its men turn
# where they stand onto a foe who moves across them (_face_for_action), and the ranks are squared
# to the new front only once the loosing is over (_advance_grid_lag).
var _loosing: bool = false
# Disengage and step back: how far a melee-engaged unit marches on the
# combat-legal back-step maneuver (see disengage() below). Past melee contact (~62, same
# baseline SKIRMISH_KITE_DISTANCE is pinned against) so the common case clears the fight
# outright, but well short of a real kite/retreat distance -- a "controlled withdrawal a
# short distance to reset spacing," not a flight to ranged safety.
const DISENGAGE_STEP_DISTANCE: float = 70.0   # tuned in wu, just past melee contact
# Live disengage-step distance -- a caller-configurable parameter (CLAUDE.md's code
# conventions) defaulting to DISENGAGE_STEP_DISTANCE above. Settable BEFORE the node
# enters the tree, the same set-before-_ready contract rout_time/detection_range/etc.
# already follow, so a demo/test/campaign unit can withdraw a different distance
# without touching the default every other unit relies on.
var disengage_step_distance: float = DISENGAGE_STEP_DISTANCE
# Disengage with sacrifice (rearguard detachment): default fraction of remaining
# soldiers split off into a genuine rearguard Unit that stays at the point of contact and
# keeps fighting for real, while the rest of the regiment retreats -- see
# disengage_with_sacrifice()'s own doc. A pursuer is slowed because it is physically
# blocked and in combat with the rearguard, not by a synthetic speed multiplier -- see
# this repo's own "no top-down gimmicks" design philosophy.
const REARGUARD_SACRIFICE_FRAC: float = 0.10
# Default duration (seconds) the rearguard detachment fights before being considered lost
# if it hasn't already been destroyed in real combat -- see is_rearguard_detachment.
const REARGUARD_DELAY_SEC: float = 2.0

var rearguard_sacrifice_frac: float = REARGUARD_SACRIFICE_FRAC
var rearguard_delay_sec: float = REARGUARD_DELAY_SEC
# Cycle charge (caracole): a melee unit charges its target, lands the impact strike,
# then peels back to CYCLE_CHARGE_STANDOFF away to re-form before charging again — so
# it keeps trading momentum-scaled charge hits instead of grinding in a static melee
# where the charge bonus is spent. The unit switches from "recharging" (pulling back)
# to "charging" once it has opened at least this far, and back to recharging on the tick
# it makes contact and strikes. Set beyond SPRINT_START_DISTANCE (200) by enough runway
# that the next run reaches full sprint before contact: the charge bonus scales with the
# closing speed carried into the strike, and _move_to only sprints inside
# SPRINT_START_DISTANCE, so a standoff at (or just past) that line would land each cycle
# at a walk. 280 leaves ~80px of sprint build-up ahead of the ~62px contact.
const CYCLE_CHARGE_STANDOFF: float = 280.0
# The pull-back for a pair whose contact is read off the men (Unit.in_melee_contact): the open
# ground, in wu, the riders put between the nearest of them and the nearest foe man before the
# next run, wherever the two regiments' centres then stand. Below 0 (the default) it is derived
# per unit (cycle_charge_runway_wu): the ground a rider needs to reach his full sprint from a
# halt at his own acceleration, move_speed^2 / (2 accel), since the pull-back brakes to a halt on
# its goal. For the default cavalry (8.5 m/s at 2.0 m/s^2, Battle._default_loadout) that is
# 18.1 m, 361 wu. Set it to 0 or more to fix the runway.
var cycle_charge_runway: float = -1.0
# The pull-back counts as opened once within this remainder of the standoff -- matching
# _move_to's own ~1 wu standing-on-the-point threshold, so a braking pull-back completes
# cleanly against a stationary target instead of creeping along the asymptote of its own
# arrival envelope waiting for the strict `dist >= standoff` crossing.
const CYCLE_CHARGE_STANDOFF_EPS: float = 1.0   # tuned in wu, solver epsilon
# Support: a unit ordered to guard a friendly "ward" engages any enemy that
# closes within SUPPORT_GUARD_RADIUS of the ward, otherwise shadows the ward,
# holding station SUPPORT_FOLLOW_DISTANCE off so it doesn't pile onto it. The guard
# radius is near DETECTION_RANGE (190) so it meets threats about as far as it would
# normally spot them; the follow distance sits just past two footprints (~36).
const SUPPORT_GUARD_RADIUS: float = 180.0   # tuned in wu, near DETECTION_RANGE
const SUPPORT_FOLLOW_DISTANCE: float = 80.0   # tuned in wu, just past two footprints
# The friendly unit a SUPPORT order tells this one to guard (set by Battle from the
# order's target). Cleared when it dies/routs, reverting this unit to NORMAL.
# Pace mode: when true the unit always walks (walk_speed), overriding the AUTO escalation
# to jog/sprint. Persistent per-unit state: defaulted per unit type at spawn
# (Battle._default_loadout's "walk_advance_default"), changed only by an explicit player
# toggle (the info panel checkbox) or a replayed toggle event -- never overwritten by
# order-application code.
var walk_advance: bool = false
# Reform before move: when true, a fresh move order makes the unit hold its position for
# REFORM_DURATION before marching, so its ranks settle before it steps off. Same persistent-
# per-unit treatment as walk_advance above: defaulted per unit type at spawn
# (Battle._default_loadout's "reform_before_move_default", true unless a type overrides it),
# changed only by an explicit player toggle or a replayed toggle event.
var reform_before_move: bool = true
# File-major casualty reflow: FILE_MAJOR keeps each soldier's persistent file (column)
# assignment (_sim_soldier_file); when a file-mate dies, only the survivors deeper in that
# SAME file step forward to close the gap, and every other file is untouched. ROW_MAJOR (the
# historical behavior) recomputes the grid fresh from the live headcount every tick
# (UnitFormation.slots/block_slots' row-major index/files divide), which cascades survivors
# across the WHOLE block on any casualty. AUTO defers to this unit's own `disciplined` flag
# (see _effective_file_major_reform() below): a disciplined, professional regiment reflows
# file-major (it holds its ranks under loss); an undisciplined mob reflows row-major (it just
# closes up whatever gap the loss opens) -- the same professional-vs-mob distinction
# `disciplined` already governs elsewhere. Deliberately tied to `disciplined`, not `training`:
# see disciplined's own doc comment above for why a `training` threshold would silently flip
# fixtures/loadouts that never set it.
#
# Same persistent-per-unit treatment as the two settings above: defaulted per unit type at
# spawn (Battle._default_loadout's "file_major_reform_default", FILE_MAJOR for every type
# today), changed only by an explicit player toggle (a click-to-cycle button, not a checkbox --
# there are three choices now, not two -- see the info panel) or a replayed toggle event.
# Never applies to a squared formation (in_square()) -- see formation_slots().
enum ReformMode { FILE_MAJOR, ROW_MAJOR, AUTO }
var file_major_reform_mode: int = ReformMode.FILE_MAJOR

# The subunit this regiment's doctrine organises it into, and how many men that subunit holds.
# Read for layout by UnitFormation.frontage() when subunit_structure == FILE_GROUP and subunit_size > 0:
# see docs/subunit-structure-design.md Phase 2.
#
# The primitive is a SIZE plus a KIND, not a depth. That is the design note's central historical
# finding: Asclepiodotus 2.1 records file depth as a matter of practice ("some have formed the
# file of eight men, others of ten, others of twelve, and yet others of sixteen"), and Thucydides
# 5.68.3 has the Spartan enomotia standing four wide and about eight deep -- a body of roughly
# fixed headcount whose battlefield array was a choice. So the headcount is what a type declares
# and the frontage/depth it takes are formation-time outputs.
#
# NONE means this type declares no subunit, which is a positive statement rather than a gap: the
# record for light troops does not support a number (see the note's "pattern of silences"), so
# they fall back to the derived width and the fallback is the honest answer.
# FILE_GROUP is a contiguous group laid out as a file or a small block of files -- the phalanx
# lochos and the Spartan enomotia are both this kind at different sizes.
# LATERAL_HALVES divides along a different AXIS instead of declaring a headcount: Polybius 6.24
# splits the maniple into a right and a left century under two centurions, so subunit_size stays
# 0 and the count of parts (two) is what the kind itself carries.
# GROUP is a small body that is not file-shaped -- the ten-man cavalry group of Xenophon
# Hipparchicus 4.9-10 and Polybius 6.25, which sits inside a separately-chosen squadron shape.
#
# Defaulted per unit type at spawn (Battle._default_loadout's "subunit_structure"/"subunit_size"
# keys), overridable per scenario unit and per roster name -- see Faction.ROSTER_SUBUNIT_OVERRIDES
# for why a roster override is needed at all. Same persistent-per-unit treatment as the three
# settings above, so it rides Unit.to_snapshot_dict/apply_snapshot_dict rather than being
# re-derived on a restore.
enum SubunitStructure { NONE, FILE_GROUP, LATERAL_HALVES, GROUP }
var subunit_structure: int = SubunitStructure.NONE
# Target headcount for one subunit, or 0 when the declared kind carries no headcount (NONE, and
# LATERAL_HALVES whose part count is fixed at two). Read for FILE_GROUP layout by UnitFormation.frontage().
var subunit_size: int = 0

# Backward-compatible bool view of file_major_reform_mode, for every call site that predates
# the AUTO option and only ever reads/writes a plain on/off (Battle._default_loadout's bool
# scenario-spec path, most existing tests). Reading is true only for FILE_MAJOR -- AUTO reads
# false, same as ROW_MAJOR, since a plain bool can't represent "it depends"; code that needs
# AUTO's actual resolved behavior must call _effective_file_major_reform() instead. Writing
# maps straight onto FILE_MAJOR/ROW_MAJOR; it can never set AUTO (there is no true/false for it).
var file_major_reform: bool:
	get:
		return file_major_reform_mode == ReformMode.FILE_MAJOR
	set(value):
		file_major_reform_mode = ReformMode.FILE_MAJOR if value else ReformMode.ROW_MAJOR
# Set to true in _think when an enemy ranged unit with ammunition has this unit in reach;
# drives the AUTO-pace jog escalation. Cleared each frame before the check.
var _under_fire: bool = false
# Suppression parameters (docs/longer-range-missile-design.md, phase 3): incoming fire
# erodes morale when the unit cannot reply, halting at the floor so suppression shakes
# a formation without breaking it unaided.
var under_fire_morale_erosion: float = UnitMorale.UNDER_FIRE_MORALE_EROSION_PER_SEC
var under_fire_morale_floor: float = UnitMorale.UNDER_FIRE_MORALE_FLOOR
# True when under fire and able to reply (has ranged capability, ammo, and range to reach all threats).
var _under_fire_can_reply: bool = false
# Recomputed every tick by _refresh_enemy_contact() -- from _think for a unit that thinks,
# and from the rout branch of _physics_process for a router, which never runs _think -- and
# true while one of its men stands in reach of a foe man (ManContact) --
# PURE PROXIMITY, independent of order_mode/state
# (unlike is_engaged(), which only goes true once this unit itself decides to fight).
# Feeds the soldier-level contact-collision gate (Unit.contact_soldier_indices /
# SoldierEnemyContact) and _separate()'s enemy-collision branch, so a unit's bodies still
# physically resist an enemy's bodies even while "disengaging" (a plain move order with no
# attack target: see the disengage comment below) or otherwise not actively fighting --
# contact is a physical fact, not a gameplay choice; see docs/individual-collision-design.md.
var _in_enemy_contact: bool = false

var support_target: Unit = null
# Field rectangle the unit keeps inside when kiting (set by Battle on spawn). The
# default is effectively unbounded so direct Unit tests don't need to set it.
var field_bounds: Rect2 = Rect2(-100000, -100000, 200000, 200000)
# Wider rectangle a ROUTING unit may flee into before it escapes for good (set by
# Battle on spawn, grown from field_bounds by a retreat margin). Non-routing behavior
# (including skirmisher kiting) still uses field_bounds, unaffected by this. The
# default matches field_bounds's effectively-unbounded default so direct Unit tests
# don't need to set it.
var retreat_bounds: Rect2 = Rect2(-100000, -100000, 200000, 200000)

const RADIUS: float = 0.9 * WorldScaleRef.WU_PER_M
const DETECTION_RANGE: float = 9.5 * WorldScaleRef.WU_PER_M
# Live auto-acquisition/detection radius -- a caller-configurable parameter (CLAUDE.md's
# code conventions) defaulting to DETECTION_RANGE above. Settable BEFORE the node enters
# the tree, the same set-before-_ready contract Battle.gd's ai_period/camera_smoothing and
# Unit's own rout_time/shatter_strength_frac/rally_morale_threshold already follow, so a
# demo/test/campaign unit can see farther or shorter without touching the default every
# other unit relies on.
var detection_range: float = DETECTION_RANGE
# Fog-of-war sight (Perception.gd). A unit sees a full disc of radius `sight_range` around
# its own `position`; the per-battle scale is Battle.sight_scale and the type multipliers
# below are gameplay tuning for legibility on an 80 m field, not eyesight claims. Mounted
# troops see farthest (eye level, the scouting role), skirmishers and archers next, foot
# at the baseline. A routing unit is not observing, so its own range is cut by
# SIGHT_ROUTING_PENALTY while it flees. Separate from detection_range, which is the sim's
# auto-acquisition radius.
# Sight feeds visibility, never AI targeting or retreat bounds.
const SIGHT_FOOT: float = 1.0
const SIGHT_MOUNTED: float = 1.4
const SIGHT_RANGED: float = 1.2
const SIGHT_ROUTING_PENALTY: float = 0.6
## Sight range multiplier per screening terrain patch crossed.
const SIGHT_SCREEN_FACTOR: float = 0.5
# The sight scale a unit falls back to when no Battle sets one (a bare Unit in a test or a
# tool), and Battle.sight_scale's own default: 15 m, fixed whatever the field's size.
const DEFAULT_SIGHT_SCALE: float = 15.0 * WorldScaleRef.WU_PER_M
# Caller-configurable per unit, world units. Set BEFORE the node enters the tree to
# override; a non-positive value at _ready resolves to the type default
# (DEFAULT_SIGHT_SCALE x sight_multiplier()). Battle._spawn_unit sets it from the
# battle's own sight_scale, the same set-before-_ready contract detection_range follows.
var sight_range: float = 0.0
# How often a melee unit applies a damage tick. This is the regiment's *aggregate*
# cadence — one tick stands for the whole front rank trading blows over that span,
# not a single soldier's swing — so it's tuned for battle pace, not literal sword
# strikes per second. (Per-soldier strike timing would come with the individual-
# soldier layer; see docs/individual-collision-design.md.)
const ATTACK_INTERVAL: float = 0.6
# Pin down / stall: a defensive attack stance that trades attack tempo for a brief,
# self-inflicted exposure window. A pinning unit swings roughly half as often as the
# baseline melee/ranged cadence (PIN_DOWN_ATTACK_INTERVAL vs. ATTACK_INTERVAL/
# RANGED_INTERVAL) -- committing to a stall rather than a normal press -- but for
# PIN_DOWN_EXPOSURE_DURATION after each swing, the follow-through leaves it open:
# its own defense is scaled by PIN_DOWN_DEFENSE_FACTOR (see pin_down_defense_factor())
# for any hit landed while _pin_down_exposure_cd is still counting down. So the
# stance is a genuine tradeoff -- fewer, slower attacks for the unit itself, not a
# pure defensive buff -- rather than a strict upgrade over the normal stance.
const PIN_DOWN_ATTACK_INTERVAL: float = 1.2
const PIN_DOWN_EXPOSURE_DURATION: float = 0.3
const PIN_DOWN_DEFENSE_FACTOR: float = 0.7
const ROUT_TIME: float = 6.0
## Speed multiplier on move_speed while routing: fleeing soldiers run slightly faster
## than their normal sprint pace. The value lives in GaitLimits.gd so DemoDefects can read it.
const FLEE_SPEED_MULTIPLIER: float = GaitLimitsRef.FLEE_SPEED_MULTIPLIER
# Live rout-timer duration -- a caller-configurable parameter (CLAUDE.md's code
# conventions) defaulting to ROUT_TIME above. Settable BEFORE the node enters the
# tree, the same set-before-_ready contract Battle.gd's ai_period/camera_smoothing
# already follow, so a demo/test/campaign unit can rout for a different duration
# without touching the default every other unit relies on.
var rout_time: float = ROUT_TIME
# Default for rout_reaction_time: a simple reaction to a visual stimulus takes about 0.2 s
# (R. J. Kosinski, "A Literature Review on Reaction Time", Clemson University, 2013, puts the
# mean for young adults at about 180 to 200 ms). A man choosing where to flee reacts at least
# that slowly, so this is a floor, not a fit.
const ROUT_REACTION_TIME: float = 0.2
# Defaults for rout_herding and rout_refuge_weight (see those).
const ROUT_HERDING: float = 0.4
const ROUT_REFUGE_WEIGHT: float = 1.0
# Default for rout_herd_radius: the herding radius of Helbing, Farkas and Vicsek, "a pedestrian's
# walking direction is influenced by the average direction of the neighbours within a radius of,
# for example, R_i = R = 5 m" (Fig. 3 caption, arXiv cond-mat/0009448, the preprint of Nature 407
# (2000) 487-490), at the repo's scale (WorldScale.WU_PER_M): 100 wu.
const ROUT_HERD_RADIUS: float = 5.0 * WorldScaleRef.WU_PER_M
# How a rally deals its men their places (rally_deal). STAND: from where they stand, as a
# Spartan line re-formed with whoever was beside a man (Xenophon, Constitution of the
# Lacedaemonians 11.7). OWN: each to his own place in his own file, as Vegetius has the
# centuries' standards marked so that no man strays from his own in the confusion of battle
# (Epitoma rei militaris 2.13).
enum RallyDeal { STAND, OWN }
# The slot grid's turn off the heading (rad, grid_fold) past which its front ranks stand behind
# the men's heading rather than ahead of it: a quarter-turn, plus 0.01 rad so a grid turned
# exactly a quarter-turn, whose front ranks are a flank, does not count. near_front_reversed
# ranks toward the grid's rear past it.
const QUARTER_TURN_PAST: float = PI * 0.5 + 0.01
# How far outside the block's footprint, on its flanks and rear, an enemy soldier, and the
# centre of his unit, may stand and still count as inside it for the interior strike
# (SoldierInteriorStrike): only the near-front ranks strike, so an enemy that has got in
# behind them would otherwise never be struck, and any man of the block within reach of such
# an enemy strikes it. 0 keeps the footprint to the grid's own rectangle about the block's
# live men; a positive value takes in men standing just off it, and a negative value
# shrinks it. The unit-centre test, not the margin, is what keeps an enemy line fighting the
# block from outside out of the pass: that line's centre stands outside the footprint or
# among the striking ranks, though its leading men may be pushed in, until a margin as wide
# as its distance off the edge takes the centre in. A caller-configurable parameter
# defaulting to INTERIOR_STRIKE_MARGIN, with rout_time's set-before-_ready contract.
const INTERIOR_STRIKE_MARGIN: float = 0.0   # tuned in wu
var interior_strike_margin: float = INTERIOR_STRIKE_MARGIN
# How far a melee pair's contact range and engaged floor reach out to the blocks' real outer
# ranks (MeleeFrontLine): 1.0 adds each block's whole missing depth, so two blocks front to
# front meet at their front ranks and a block attacking another's flank or rear stops at its
# outer file or rank; 0 keeps the centre-based ranges, under which deep blocks interpenetrate
# by most of their depth. A pair uses the smaller of its two values. A caller-configurable
# parameter defaulting to MELEE_FRONT_LINE_SCALE, with rout_time's set-before-_ready contract.
const MELEE_FRONT_LINE_SCALE: float = 1.0
var melee_front_line_scale: float = MELEE_FRONT_LINE_SCALE
# The cosine at or below which a pair no longer counts as front to front for MeleeFrontLine:
# its frontal weight ramps from 0 here to 1 at a cosine of 1, on the angle between the two
# blocks' fronts (where their men face, MeleeFrontGeometry.grid_front). The bearing between the
# centres does not enter it; how far the fronts overlap does. 0.5 (60 degrees) lets an
# oblique frontal clash keep part of the frontal extension; past it the side contact
# (melee_side_contact_max_cos) carries the pair. A pair uses the larger of its two values. A
# caller-configurable parameter defaulting to MELEE_FRONT_LINE_MIN_COS, with rout_time's
# set-before-_ready contract.
const MELEE_FRONT_LINE_MIN_COS: float = 0.5
var melee_front_line_min_cos: float = MELEE_FRONT_LINE_MIN_COS
# The cosine between the two fronts at or above which MeleeFrontLine weighs a pair on its
# frontal part alone. Below it the side contact (a block whose front faces the other's flank or
# rear stops at that block's outer file or rank) ramps in, reaching its whole weight at
# melee_front_line_min_cos, where the frontal part has none (MeleeFrontLine.side_gate). 0.75
# (about 41 degrees) leaves a clash within that of square exactly as the frontal part weighs
# it. -1 turns the side contact off. A pair uses the smaller of its two values. A
# caller-configurable parameter defaulting to MELEE_SIDE_CONTACT_MAX_COS, with rout_time's
# set-before-_ready contract.
const MELEE_SIDE_CONTACT_MAX_COS: float = 0.75
var melee_side_contact_max_cos: float = MELEE_SIDE_CONTACT_MAX_COS
# How long a non-fighting unit holds position to reform its ranks after a fresh move
# order is issued with reform_before_move on. Runs concurrently with order_response_delay
# (both count from zero); the effective delay before the march is max(order_response_delay,
# REFORM_DURATION). Deterministic (a plain counter, no RNG), so replays stay exact.
const REFORM_DURATION: float = 0.8
# A body within this distance of its slot counts as formed up, for the post-about-face
# reform's "ranks have re-formed" check. Loose enough that couple()'s tiny centre drift
# can't stall the check, far tighter than a rank gap (FORMATION_SPACING is 9).
const REFORM_SETTLE_EPS: float = 1.0
# How far the slot centroid may sit from `position` and still count as centred, for
# arm_couple_transit. A solver epsilon (float residue of summing a symmetric grid), not a
# gameplay length: a short rank puts the centroid whole wu off. Tuned in wu.
const COUPLE_TRANSIT_CENTRED_EPS: float = 0.01
# The same check's tolerance for a full frontage RESHAPE (a form-up's changed file count,
# not just an angle fold) -- see Order.reform_settle_eps's own doc comment for why a wholesale
# reshape needs a looser bound than REFORM_SETTLE_EPS to ever actually trigger. Empirically
# verified (dump-state.sh on demos/inputs/checkerboard-form-up.json): the last body or two
# settles to within ~1.2 world units and hovers there rather than crossing under 1.0, so 1.0
# alone left the hold running out its full multi-second safety timeout every time instead of
# ending on genuine settlement -- still far tighter than a rank gap (FORMATION_SPACING is 9).
const REFORM_SETTLE_EPS_RESHAPE: float = 4.0
# Radius over which a rout shakes friendly morale. Shared by the morale-spread
# loop and the cosmetic shockwave so the visual matches the actual area of effect.
const ROUT_SHOCK_RADIUS: float = 7.0 * WorldScaleRef.WU_PER_M
# Rout recovery: when a unit's rout timer runs out it RALLIES — recovers to your
# control -- if it has broken contact (no man of a living enemy that is not routing stands in
# reach of one of its men, ManContact.HELD; see _can_rally) and
# still fields enough men (>= shatter_strength_frac of its max, default SHATTER_STRENGTH_FRAC).
# Otherwise it SHATTERS:
# run down or gutted past reforming, it leaves play for good. A rallied unit comes back
# at RALLY_MORALE, kept low so it stays fragile and can break again.
const RALLY_MORALE: float = 30.0
const SHATTER_STRENGTH_FRAC: float = 0.15
# Live shatter-strength-fraction -- a caller-configurable parameter defaulting to
# SHATTER_STRENGTH_FRAC above, same set-before-_ready contract as rout_time.
var shatter_strength_frac: float = SHATTER_STRENGTH_FRAC
# While routing, a shaken regiment's nerve slowly steadies: morale ticks UP toward
# ROUT_RALLY_BASELINE at a rate proportional to the remaining gap, so recovery is fast
# at first and levels off (an asymptotic approach, never quite reaching the baseline).
# A unit that breaks contact and steadies past rally_morale_threshold (default
# RALLY_MORALE_THRESHOLD) rallies on the spot — it need not run the full rout_time (default
# ROUT_TIME) nor reach the map edge to return to play. The baseline
# sits above the threshold so a clear unit reliably crosses it before the timer runs out.
# Rates are deterministic (gap-proportional, delta-driven, no RNG), so replays stay exact.
const ROUT_RALLY_BASELINE: float = 45.0
const ROUT_MORALE_RECOVER_RATE: float = 0.25   # fraction of the gap closed per second
const RALLY_MORALE_THRESHOLD: float = 35.0
# Live rally-morale threshold -- a caller-configurable parameter defaulting to
# RALLY_MORALE_THRESHOLD above, same set-before-_ready contract as rout_time.
var rally_morale_threshold: float = RALLY_MORALE_THRESHOLD

# Ranged combat. A ranged unit looses volleys at any enemy within its missile_range
# that isn't already in melee contact -- far outreaching melee's ~62px contact, so
# archers skirmish from safety. The DEFAULT range stays below DETECTION_RANGE so an
# auto-acquired target is always in detection too (a unit whose own detection_range is
# shrunk below its missile range no longer gets this for free; equip_missile raises
# detection_range to cover a longer profile). Volleys fire on their own (slower)
# cadence and hit a touch softer per shot than melee.
#
# These consts are the DEFAULTS -- the pre-profile numbers, which LoadoutRegistry's
# MISSILE_BOW profile reproduces exactly. What a unit actually shoots with are the
# missile_* instance fields below (docs/longer-range-missile-design.md), set from a
# MissileProfile by equip_missile or directly by a scenario/test, the same
# Battle.field / Battle.FIELD split the caller-configurable convention names.
const RANGED_RANGE: float = 8.0 * WorldScaleRef.WU_PER_M
const RANGED_INTERVAL: float = 1.0
const RANGED_DAMAGE_FACTOR: float = 0.7
# Fraction of nominal volley damage delivered at maximum range (MissileProfile.accuracy_at's
# linear falloff): 1.0 is no falloff at all, so an unprofiled unit's formula is unchanged.
const RANGED_ACCURACY_AT_MAX: float = 1.0
# The number of archers whose volley lands what missile_damage_factor gives: a standard block.
# Each archer has an equal share of it (ArcherShots).
const RANGED_VOLLEY_MEN: int = 90
# Where either side of a pair has no men to read (a far-tier block; see _can_rally), a router
# in archer reach of the other has not broken contact. Its own constant at the pre-profile
# archer reach (8 m) rather than an alias of RANGED_RANGE: what it measures is how close an
# enemy has to be for a rallying regiment to still count as engaged, which does not grow
# with a longer-ranged profile -- a router need not outrun a javelin's full reach to be
# gone, and a per-unit missile range would otherwise make the rally radius depend on which
# enemy happened to be nearest.
const RALLY_CONTACT_RADIUS: float = 8.0 * WorldScaleRef.WU_PER_M
# Skirmish kite distance as a fraction of the kiting unit's own missile_range, so a
# longer-ranged skirmisher backs off proportionally further. At the default range this is
# exactly the long-standing 100 wu (160 * 0.625), so an unprofiled skirmisher is unchanged.
const SKIRMISH_KITE_FRACTION: float = 0.625
# Live missile parameters -- caller-configurable, defaulting to the consts above; set
# BEFORE the node enters the tree (the same contract detection_range follows) or through
# equip_missile. missile_range / skirmish_kite_distance are world units; missile_interval
# is seconds; missile_launch_angle is radians above horizontal and, with the projectile
# field's gravity, fixes the volley's flight time (ProjectilePhysics.solve_launch).
var missile_type_id: int = LoadoutRegistry.MISSILE_BOW
var missile_range: float = RANGED_RANGE
var missile_interval: float = RANGED_INTERVAL
var missile_damage_factor: float = RANGED_DAMAGE_FACTOR
var missile_volley_men: int = RANGED_VOLLEY_MEN
var missile_accuracy_at_max: float = RANGED_ACCURACY_AT_MAX
var missile_launch_angle: float = ProjectilePhysics.ANGLE_ARCED
var missile_ammo: int = MissileProfile.AMMO_UNLIMITED
var missile_gravity: float = ProjectileField.GRAVITY

# Fatigue builds while FIGHTING and recovers while resting; it bites into attack
# so rotating tired regiments out via line relief is a real tactical lever.
# Rates are tuned to real time (move speeds are real m/s, SPEED_SCALE = 1.0):
# sustained melee wears a unit down over minutes, not seconds. At FATIGUE_PER_SEC
# an untrained unit reaches full exhaustion after ~2.4 min of unbroken fighting
# (a meaningful ~20% attack penalty after ~1.2 min), and recovers fully after
# ~3.3 min of rest -- so relief is worth committing to but not constant churn.
const FATIGUE_PER_SEC: float = 0.7
const FATIGUE_RECOVER_PER_SEC: float = 0.5
const FATIGUE_MAX_ATTACK_PENALTY: float = 0.4
# Rank cycling: well-trained melee units rotate fresh files to the front, reducing
# effective fatigue buildup. At training=1.0, buildup is halved. Ranged units don't
# cycle ranks (they fire from static lines), so the reduction only applies to melee.
const RANK_CYCLE_FATIGUE_REDUCTION: float = 0.5
# Wedge charge (an attack-order subtype): trades defense (UnitCombat's
# WEDGE_CHARGE_DEFENSE_PENALTY) and faster fatigue buildup for a quicker approach, aiming
# to punch a hole in the enemy line before it can brace. 1.3x pace and 1.5x fatigue
# buildup are deliberately less extreme than all-out-attack's combat-only tradeoff, since
# this stance's cost lands continuously (every tick of movement AND fighting) rather than
# only while fighting.
const WEDGE_CHARGE_SPEED_BONUS: float = 1.3
const WEDGE_CHARGE_FATIGUE_MULT: float = 1.5
# A well-trained unit also sustains its morale while fighting — the visible discipline
# of rotation keeps the formation steady. Threshold is the minimum training for any
# morale recovery to kick in; at threshold it's minimal, scaling up to full at 1.0. This
# is a RATE lever, not immunity: UnitMorale.tick_morale additionally scales the recovery
# by the regiment's remaining strength ratio, so it shrinks toward 0 as the unit bleeds —
# a disciplined unit holds out longer under sustained casualties, but every unit still has
# a reachable rout threshold; higher training just costs the attacker more losses/time.
const RANK_CYCLE_MORALE_THRESHOLD: float = 0.5
const RANK_CYCLE_MORALE_PER_SEC: float = 1.2
# Once a regiment has thinned past this remaining-strength ratio it is CRUMBLING
# (UnitCombat.register_casualties adds an extra morale penalty below it): too few files
# left to rotate fresh men to the front, so rank-cycling can no longer sustain morale
# either -- tick_morale gates its in-fight recovery off at the same ratio. Shared so the
# two effects switch on/off together instead of drifting out of sync.
const MORALE_CRUMBLE_RATIO_THRESHOLD: float = 0.4

## Returns the human-readable 7-rung morale ladder name for this unit.
func morale_ladder_name() -> String:
	return UnitMorale.ladder_name(morale, state == State.ROUTING)


## Returns the human-readable combat status name for this unit.
func combat_status_name() -> String:
	return UnitMorale.combat_status_name(self)
# Base per-casualty morale erosion (UnitCombat.register_casualties) is FRACTION-of-force
# scaled, not a flat per-head amount: losing `total` soldiers costs
# `(total / max_soldiers) * MORALE_LOSS_PER_FULL_LOSS` morale, so a percentage loss costs
# the same morale regardless of the regiment's roster size. A flat per-head cost (the old
# design) let a big-roster elite unit rack up hundreds of casualties for a trivial total
# morale hit -- mathematically incapable of reaching 0 morale before the regiment was wiped
# out. Set below 100 so erosion alone, even at total wipeout, doesn't quite force a
# rout on its own -- the thin-regiment crumble (below) and the in-fight recovery cutoff at
# the same ratio finish the job before the last man falls.
const MORALE_LOSS_PER_FULL_LOSS: float = 90.0
# The crumble penalty is ALSO fraction-of-force + casualty-count scaled (not a flat
# per-event amount): once ratio < MORALE_CRUMBLE_RATIO_THRESHOLD, each casualty's base
# erosion (above) is multiplied by up to (1 + MORALE_CRUMBLE_BOOST) as the regiment
# bottoms out, ramping linearly from x1 at the threshold to the full boost at ratio 0. A
# flat per-event crumble bonus (the old design) rewarded FREQUENT SMALL casualty batches
# with more total crumble erosion than a few large ones for the same total losses --
# fraction-scaling it ties the crumble effect to how much of the regiment is actually gone,
# independent of how casualties happen to be batched per tick.
const MORALE_CRUMBLE_BOOST: float = 4.0

# Morale recovers slowly when a unit is not engaged in combat, rewarding
# players who pull battered regiments back from the line to rest.
const MORALE_RECOVER_PER_SEC: float = 2.0

# Merging two regiments starts the result with a "strangers" cohesion debuff
# (scales attack) that ramps back to full as the merged unit gels.
const MERGE_COHESION_FLOOR: float = 0.6
const COHESION_RECOVER_PER_SEC: float = 0.1
# A reinforcement insertion pays the same strangers debuff as a merge (Asclepiodotus
# condemns doubling with the enemy near); a milder same-loadout floor waits on balance data.
const REINFORCE_COHESION_FLOOR: float = MERGE_COHESION_FLOOR
## The cohesion a host drops to when a reserve files into it (per unit; the const above is
## the default, so a scenario or test can vary the cost).
var reinforce_cohesion_floor: float = REINFORCE_COHESION_FLOOR

# Scrambling ranks or changing formation density/stance while moving faster than
# walk speed breaks cadence and dress. Drops speed to walk_speed, resets charge
# momentum, and inflicts a transient cohesion drop and fatigue cost.
const SPRINT_RESHAPE_COHESION_PENALTY: float = 0.25
const SPRINT_RESHAPE_COHESION_FLOOR: float = 0.5
const SPRINT_RESHAPE_FATIGUE_PENALTY: float = 15.0

# Per-type collision footprint: the center-to-center separation floor used in
# _separate(). RADIUS stays the visual/contact size; this is purely the body
# width for crowding, assigned per type in _ready(). Each stays below that type's
# melee contact (its attack_range + both RADII) so units still press into contact
# instead of bouncing apart. Cavalry are bulkier; spearmen a touch wider than
# infantry. (Spears reach far past their footprint; the foot-sword baseline,
# floor 36 < contact 62, is the tightest melee case.)
const SEPARATION_RADIUS_INFANTRY: float = 0.9 * WorldScaleRef.WU_PER_M
const SEPARATION_RADIUS_SPEARMEN: float = 1.0 * WorldScaleRef.WU_PER_M
const SEPARATION_RADIUS_CAVALRY: float = 1.2 * WorldScaleRef.WU_PER_M
# Hard ceiling on a footprint (merging widens it). Two maxed units floor at
# 2*28 = 56, still under the melee reaches of the foot/horse types (sword
# contact 62, spear far more), so even merged mega-units keep pressing into
# contact. (Archers carry a short sidearm by design and fight at range, so the
# pathological case of two maxed archer blobs is not a melee concern.)
const SEPARATION_RADIUS_MAX: float = 1.4 * WorldScaleRef.WU_PER_M

# Speed ceiling on _separate()'s own per-pair correction: the overlap resolution is
# expressed as a velocity impulse capped at this speed, then integrated into position
# the same way every other collision response in this codebase already is
# (SoldierCombat.capped_knockback_velocity's additive-then-clamp pattern), instead of
# writing position directly. min_dist (either branch: separation_radius pair sum,
# capped at 2*SEPARATION_RADIUS_MAX=56, or the engaged _front_depth() pair sum, each
# half capped at attack_range*0.5) bounds the largest possible single-pair push to
# roughly that same ~50-60 wu even in the fully-overlapping/co-located worst case, so
# this cap -- comfortably above 60wu/(1/60s)=3600 wu/s -- never binds for any push those
# floors can produce. A pair in frontal or side contact also carries
# MeleeFrontLine.floor_from: front to front, up to the two blocks' front-rank depths (126 wu
# for two 8-rank blocks, more for deeper ones); on a flank, the attacker's front-rank depth
# plus the defender's front half-width (189 wu for two 15-file, 8-rank blocks at an 18 wu
# pitch); in the rear, the two depths again. The cap is 100 wu a tick at 60 ticks/s and each
# block takes its share of the deficit. Two 8-rank blocks spawned front to front with their
# centres a RADIUS apart (the least separation at which the floor carries its whole
# extension; MeleeFrontLine.pair's "ahead" term) have a deficit of 108 wu and part in one
# tick, 54 wu each; the 15-file flank pair has 171 wu, 85.5 each, also one tick. A deficit
# past 200 wu (two blocks of more than 12 ranks each at an 18 wu rank pitch, or an 8-rank
# block on the flank of a 32-file line, whose half-width is 279 wu, spawned or swung deep
# into each other) reaches the cap, which spreads the rest of the push over the next ticks.
# Measured
# real gameplay (a full-sprint cavalry-vs-spear-line hard block) sits far below this, at
# ~100-200 wu/s.
const SEPARATION_SPEED_CAP: float = 6000.0   # tuned in wu
# Cavalry charge: a physics-based bonus, not a one-shot token. The damage
# multiplier scales with the rider's IMPACT VELOCITY at the moment of contact — the
# component of its approach velocity aimed straight at the target — so both closing
# speed and angle matter. Calibrated so a full-speed head-on gallop (~a cavalry's
# move_speed) lands roughly the old flat +0.8 (x1.8 damage); a shallow angle or a
# near-stationary unit (e.g. a shadowing supporter) earns proportionally less,
# down to nothing. Deterministic (positions + move_speed only) so replays stay exact.
const CHARGE_BONUS_AT_REF_SPEED: float = 0.8
# Reference closing speed at which a head-on charge yields the full bonus above. An
# independent balance knob, NOT a hard link to the loadout table: it sits at a typical
# cavalry gallop (8.5 m/s), deliberately not multiplied by Battle.SPEED_SCALE and not
# derived from the loadout's actual cavalry speed, so a full charge ~matches the
# intended x1.8 while changing cavalry speed just rescales the charge (faster hits
# harder, by design); nothing breaks. The bonus always scales with the unit's own gallop
# (speed_toward <= move_speed): a cavalry at the reference speed peaks at the reference
# x1.8, and a faster one exceeds it on purpose — intended scaling, not a cap (no assert).
const CHARGE_REFERENCE_SPEED: float = 8.5 * WorldScaleRef.WU_PER_M
# Anti-cavalry spearmen brace and turn the charge against the rider: the momentum
# becomes a speed-scaled PENALTY (impaling yourself at a gallop hurts) instead of a
# bonus, floored so even a full charge into spears never drops below the old x0.6.
const ANTI_CAV_CHARGE_BACKFIRE: float = 0.5
const ANTI_CAV_CHARGE_FLOOR: float = 0.6

# The regiment's own cadence, for what it does as one: loosing a volley, a blow by the regiment
# formula, a cycle charge's turn back and the pin-down exposure window. Its men strike hand to hand
# each on his own timer (_sim_attack_cd).
var _attack_cd: float = 0.0
# Counts down from PIN_DOWN_EXPOSURE_DURATION after a PIN_DOWN strike/shot lands;
# while positive, pin_down_defense_factor() reports the unit's own lowered defense.
# Unrelated to (and ticks independently of) _attack_cd -- the two windows overlap
# but PIN_DOWN_ATTACK_INTERVAL is tuned longer than PIN_DOWN_EXPOSURE_DURATION, so
# the exposure always closes well before the next swing is even possible.
var _pin_down_exposure_cd: float = 0.0
var _rout_timer: float = 0.0
# True for a rearguard detachment spawned by disengage_with_sacrifice() -- gates
# the lifetime countdown below (an ordinary unit pays nothing for the check) and lets a
# state dump/demo distinguish the sub-unit from the regiment it split off from.
var is_rearguard_detachment: bool = false
# Counts down while is_rearguard_detachment; reaching zero without the unit already having
# been destroyed in real combat means it's considered overwhelmed -- see _physics_process.
var _rearguard_lifetime_timer: float = 0.0
# A ROUTING unit starts "broken" (this false): its morale still recovers and it can
# rally back to control. If it runs out of time still in contact, or too gutted to
# reform, it's SHATTERED (this true): it keeps fleeing but can never again recover
# morale or rally --- the only way out from there is to escape (see _shatter()/_escape()).
# Reset false at the top of every fresh _rout(), so a unit that rallies can break again.
var _shattered: bool = false
# Counts down after a new order is received; the unit holds its current action
# until this reaches zero. A fighting unit ticks it down but is not gated by it
# (it keeps executing _think() — retargets, disengages, and support orders all
# take effect immediately regardless of the timer).
var _order_response_timer: float = 0.0
var _moved_last_frame: bool = false
var _is_facing_turning: bool = false
# How far (rad, signed) _rotate_facing_toward turned the heading this tick; cleared with
# _is_facing_turning at the top of each tick, so a snapshot never needs it.
var _facing_turn_step: float = 0.0
# This unit's actual travel velocity (direction + magnitude, world units/s) — not a
# combat-only quantity, just historically under-documented as one: the cavalry charge
# bonus of the regiment formula (UnitCombat.charge_multiplier) reads it at contact, but so does
# the soldier-body march feed-forward (SoldierBodies.step). A man's own blow reads his own
# velocity instead (SoldierMelee._strike).
# UnitCombat.strike spends it on the contact-making strike (so only that first strike charges, not
# the grinding strikes after); otherwise, while idle, it decays in lockstep with
# _current_speed below rather than snapping to zero — one friction rule, not a separate
# instant "combat balance" reset (see the decay guard in _physics_process). Kept
# untouched while FIGHTING so a strike delayed by attack cooldown still lands it.
var _approach_velocity: Vector2 = Vector2.ZERO
# This unit's actual current speed (world units/s, unsigned), ramping toward whichever
# pace _move_to selects via accel/decel rather than snapping there. Bleeds off gradually
# (friction, not a snap) in lockstep with _approach_velocity above whenever the unit isn't
# actively locomoting this tick — see the decay guard in _physics_process.
var _current_speed: float = 0.0
# Read-only public view of the ramping speed above, for consumers outside this script
# (the order overlay's speed label). Keeps _current_speed private while giving readers a
# clean public name, matching the other cross-script unit reads (global_position, team, …).
var current_speed: float:
	get: return _current_speed
# The march velocity SoldierBodies.step fed forward to this unit's unengaged bodies on its last step
# (_approach_velocity). From this velocity the step reads the rate the march velocity changed at
# since then, in speed or in heading (capped at march_share_max_accel_mult times the body's own
# acceleration; SoldierBodies.march_accel_budget). Only on an orderly march (_body_march_orderly)
# that is not a rout (a routed unit's men run on their own), and only when the march speed did not
# fall, does the step grant that much extra acceleration to each unengaged body, on top of its own
# body_accel, scaled by how far the body stands off its slot (SoldierBodies.march_share_frac: none
# within march_share_from_pitches, half a file pitch by default, all of it from
# march_share_full_pitches out). Engaged bodies take none. So a man well behind his slot still gains
# on it while the march speeds up or swings round without losing speed (see march_accel_budget for
# how exactly that is judged).
var _body_march_ff_prev: Vector2 = Vector2.ZERO
# Whether this tick's march is an orderly one (_move_to's `orderly`: a MOVE order marching
# to its destination, whether the player or the AI issued it, or a fighting withdrawal's
# peel) marched in good time (not a hasty MOVE). Only such a march grants its unengaged
# bodies a share of its velocity change (SoldierBodies.march_accel_budget): a pursuit, a
# charge, a combat approach, a hasty move and a rout take no share, so their men close at
# the ordinary rate. A withdrawal still in contact keeps
# it, since its engaged men take none anyway (SoldierBodies.step). Cleared at the top of
# every _physics_process and set only by _move_to, so it is true only after a tick in which
# _move_to steered the march with `orderly` set. The other writers of _approach_velocity
# leave it as they find it: the idle coast and the rally coast run on ticks _move_to does
# not, so there it stays false, and _apply_moving_reshape_penalty only shortens the velocity
# already there. The snapshot carries it beside that velocity.
var _body_march_orderly: bool = false
# Whether any man has moved off since this block was given the march order it is on (MarchHeld).
var _stepped_off: bool = false
# How far this unit's soldier bodies' arrival target has gone from the standing one toward
# the marching one, 0 to 1 (SoldierBodies.advance_march_target_frac, which ramps it up by
# time while the block marches and drops it to 0 once the march has stood still for longer
# than its grace, _march_stopped_ticks).
var _march_target_frac: float = 0.0
# How many body steps this unit's march has stood still out of enemy contact and unengaged
# since it last marched (SoldierBodies.advance_march_target_frac): a marching step resets it
# to 0, a standing step out of contact and unengaged adds 1, and a standing step in contact
# or engaged leaves it as it is, so it is not a count of steps in a row. Its bodies' arrival
# target switches back to the standing one the tick the march stops, but _march_target_frac
# only drops to 0 once this count passes march_target_stop_grace_ticks, so a march that dips
# for a step or two keeps its ramp, and steps stood to fight do not count toward the grace.
var _march_stopped_ticks: int = 0
# Velocity the regiment center followed its soldiers' centroid at this tick (phase 5):
# the soldier->regiment coupling slides the center toward where its bodies actually are,
# so friendly collision (and later all collision) emerges from the soldier layer. Stored
# for diagnostics/tests; the move itself happens in SoldierBodies.couple. A formed unit's move
# is capped (Unit.MAX_FOLLOW_SPEED) so it never teleports, and so is a troop some of whose riders
# are away on a chase, which follows its riders in their places, or all its riders while none
# stands in his; a routed unit is read off its men each tick and moves by their whole drift.
var _body_follow_vel: Vector2 = Vector2.ZERO
# Velocity _separate() applied this tick to resolve regiment-vs-regiment overlap.
# Recomputed fresh each tick from the current overlap (there's no persistent
# momentum to carry -- the correction self-extinguishes as the overlap closes),
# capped at SEPARATION_SPEED_CAP. Stored for diagnostics/tests, mirroring
# _body_follow_vel above.
var _separation_velocity: Vector2 = Vector2.ZERO
# Cycle-charge phase: true while the unit is peeling back to its standoff after a
# charge, false while it's driving in for the next charge. Flipped by
# _cycle_charge_tick — set on the contact strike, cleared once the unit has opened
# to CYCLE_CHARGE_STANDOFF. Lives, with _cycle_back and _cycle_foe_uid, while the cycle charge
# runs and through a tick that holds the unit before it runs (an order's response beat, a reform
# hold, an order's turn or wheel, a support tick); _think forgets all three on a tick that runs
# with the loop not applying, and on any tick, held or not, that finds the foe it pulls back from
# dead or gone. The orders that forget them at once, the five standalone drills among them, are
# listed at _forget_cycle_charge; every formation and width write leaves them to the gate.
var _cycle_recharging: bool = false
# The way the riders came in: the reverse of their own run, noted each tick they close on the foe's
# men out of contact (_cycle_charge_tick), the line of the pull-back the strike starts, for a pair
# whose contact is read off the men. With no run noted, set as the men first meet (_met_back).
# Cleared (_forget_cycle_charge) when the pull-back ends, and with the rest of the loop's state
# wherever that is forgotten; and on a tick out of contact whose run is not toward the foe's men, so
# each run notes its own. Against another foe it is turned clear of both foes' men when it leads
# toward that foe's (_cycle_back_clear_of).
var _cycle_back: Vector2 = Vector2.ZERO
# The uid of the foe last fought under the cycle charge, -1 for none held: none taken yet, or the
# loop forgotten (_forget_cycle_charge), and the next foe fought is then adopted as he stands. When
# _cycle_charge_tick runs against any other foe it turns the way back (_cycle_back) clear of both
# foes' men if it leads toward that foe's (_cycle_back_clear_of), so a way back off one foe never
# leads the riders into the next. A pull-back goes on against the other foe while the last one
# lives; with him dead or gone, the top of _think has ended it. The uid, not the node, so a
# snapshot carries it.
var _cycle_foe_uid: int = -1
# A far-tier router's flight pace (world units/s): a far-tier unit has no men to flee on their
# own, so its aggregate record runs from its centre at this pace, which builds to flee_speed()
# at `accel` (_process_rout). Close-tier routers do not read it.
var _far_flee_pace: float = 0.0
# Each routed man's chosen way, index-aligned with the bodies (SoldierFlightStep): the direction
# he runs in until he next looks round, or ZERO while he stands cornered and fights
# (SoldierCornered). Empty outside a rout; SoldierMelee.reap trims a dead man's entry.
var _sim_flight_dir: PackedVector2Array = PackedVector2Array()
# Whether each routed man found himself cornered when he last looked round (SoldierLookRound):
# under CUT only a cornered man forcing his way out fights (SoldierBreakOut.fights). Kept and
# emptied with _sim_flight_dir.
var _sim_is_cornered: PackedByteArray = PackedByteArray()
# What each routed man made up his mind to as he broke, index-aligned with the bodies
# (SoldierFlightOwn): empty unless rout_follow or rout_refuge leaves it to him. Emptied with
# _sim_flight_dir.
var _sim_flight_own: PackedByteArray = PackedByteArray()
# The post each man held as the unit broke (RallyLeaders.Post), index-aligned with the bodies.
# Empty outside a rout; SoldierMelee.reap trims a dead man's entry, and nobody takes up his post.
var _sim_rally_post: PackedByteArray = PackedByteArray()
# Each pursuing rider's chosen way, index-aligned with the bodies (SoldierPursuitStep): the
# direction he rides in until he next looks round. Empty outside a chase; SoldierMelee.reap
# trims a dead man's entry.
var _sim_chase_dir: PackedVector2Array = PackedVector2Array()
# Where each pursuing rider last saw the runner he rode at (SoldierTakeUp), index-aligned with
# the bodies: having lost sight of him he rides on until he has come level with it. Kept and
# emptied with _sim_chase_dir; SoldierMelee.reap trims a dead man's entry.
var _sim_chase_seen: PackedVector2Array = PackedVector2Array()
# SoldierPursuitStep.BACK for each rider riding back to his place from a chase (SoldierTakeUp sets it
# when he sees no runner left) and for each man of a rallied unit on his way to the leader it re-forms
# on, who is marked LEADS (_reform_on), until he stands in his place (come_back); index-aligned
# with the bodies. Empty while none rides back; SoldierMelee.reap trims a dead man's entry.
var _sim_riding_back: PackedByteArray = PackedByteArray()
# The corner of rock or deep water each man on his way back goes round next (WayHome), or
# WayHome.STRAIGHT for a man with nothing in his way; index-aligned with the bodies. Empty until one
# of them looks; SoldierMelee.reap trims a dead man's entry.
var _sim_rounds: PackedVector2Array = PackedVector2Array()
# Where the men stood when the last bodies step began (BodyStep.begin); read through seen_bodies
# while the step runs, and by the block itself on the next tick, as where each man stood a tick
# before (MarchHeld).
var _pos_at_step: PackedVector2Array = PackedVector2Array()
# Where the men stood before a wheel carried them on its arc this tick (_wheel_from); empty with no
# wheel. BodyStep.begin takes these for _pos_at_step, so the arc is part of each man's own step.
var _pos_before_wheel: PackedVector2Array = PackedVector2Array()
# The men's velocities when the last bodies step began (BodyStep.begin): how each was going when
# his comrades last saw him, which they brake and stop short against (PushBackCrowd.seen).
var _vel_at_step: PackedVector2Array = PackedVector2Array()
# Where the unit stood when this tick's bodies step began (BodyStep.begin); read through
# seen_position only while the step runs.
var _position_at_step: Vector2 = Vector2.ZERO
# Whether its guide led it round standing friends the last tick it marched (MarchRoundFriends).
var _going_round_friends: bool = false
# And the way he keeps to past them on the march under way (KeptWay); empty before he has looked.
var _kept_way: Dictionary = {}
# The files that have fallen back behind the middle ones to pass a gap (FilesFallBack): the fronts the
# block had before each fall-back, the widest first; the frontage_override it had before the first; for
# each man, at which fall-backs his file fell back, one bit for each (1 the first), 0 for a man whose
# file never did (index-aligned with the bodies, empty with none fallen back); and while they come up again, the front they come up from,
# else 0.
var _fronts_before: PackedInt32Array = PackedInt32Array()
var _override_before: int = 0
var _sim_soldier_fell_back: PackedByteArray = PackedByteArray()
var _coming_up_from: int = 0
## The fewest files the block's outer files leave marching in front when they fall back (NarrowWay.fronts).
var least_gap_files: int = LEAST_GAP_FILES
## How far off the next leg of its way through a gap the block may face and still go on.
var gap_turn_within: float = GAP_TURN_WITHIN
## The ground that drill must save for each wu the block's half-depth grows by (NarrowWay.best).
var gap_drill_price: float = GAP_DRILL_PRICE
# The angle its slot grid stood at (soldier_block_world_angle) when the last tick's bodies had come to
# rest (FriendsGround.take): with _ground_box, what another block's guide sees of it.
var _grid_angle_at_step: float = 0.0
# The box its men then stood in, in that grid's frame; no area while its guide went on at more than a
# man at rest does (_approach_velocity), or with no bodies out.
var _ground_box: Rect2 = Rect2()
# The same ground of a block on the march, for the guide of one coming up behind it (KeepBehind): no
# area while it stands, or with no friend near enough to come up on it.
var _march_box: Rect2 = Rect2()
# The uid of the friend its guide held back behind the last tick it marched (KeepBehind), or -1.
var _held_up_by: int = -1
# The uid of the friend it stands and lets go by first, where each held the other up (GivesWay), or -1.
var _gives_way_to: int = -1
# How near its mark the march has come (INF before its first look, _think), and for how many seconds it
# has come no nearer (_comes_no_nearer).
var _march_nearest: float = INF
var _march_stuck_s: float = 0.0
## How long a block at its mark comes no nearer before its march is over.
var arrive_wait_s: float = ARRIVE_WAIT_S
## How much of a wheel its men may lose, on the whole, to others who stop them before their leader ends
## it (ClearToWheel.held). A block of the parade line that brushes past its neighbours loses up to 3 wu
## and then no more; one that wheels into a friend loses more at every step.
var wheel_held_lag: float = WHEEL_HELD_LAG
# Per man, whether an enemy body lies within the two bodies' radii of his this tick, index-aligned
# with the bodies: cleared by SoldierTouch.mark before the bodies step, each read off _touch_look
# when SoldierPress first asks for it (SoldierTouch.touching keeps it here: UNREAD, TOUCHING or
# CLEAR), and trimmed with the bodies by SoldierMelee.reap; empty for a unit with no enemy body near
# its own.
var _sim_touching_foe: PackedByteArray = PackedByteArray()
# This unit's men as SoldierTouch.mark last filed the field, which its touch marks are read off; null
# for a unit with no enemy body near its own. Trimmed with the bodies by SoldierMelee.reap.
var _touch_look: TouchLook = null
# Per man, which foe men stood in reach of him as the units began to act this tick (the bits
# ManContact.ROUTED_IN_REACH, a man of a routing regiment, and ManContact.HELD, a man of one that
# is not routing), index-aligned with the bodies as they stood then: cleared and filled by
# ManContact.mark before any unit acts. Empty for a unit with no men, or with no foe man on the field.
var _sim_in_reach: PackedByteArray = PackedByteArray()
# The physics frame ManContact.mark last filled _sim_in_reach, _contact_routed, _met and
# _touched on; they are read on that frame only (reads_men_this_frame).
var _in_reach_frame: int = -1
# Whether this unit was routing as the units began to act this tick (set by ManContact.mark), so
# every unit's contact this tick reads the same pairs off the men, whichever unit acts first.
var _contact_routed: bool = false
# The foe units (by instance id) whose men stood in reach of a man of this unit as the units began
# to act this tick, whichever of the two men read it (set by ManContact.mark, read on _in_reach_frame
# only), so a pair is read off its own men alone (_men_meet).
var _met: Dictionary = {}
# The foe units (by instance id) one of whose men's bodies touched a man of this unit's as the units
# began to act this tick (set by ManContact.mark, read on _in_reach_frame only): the press into a
# melee stops there (_men_touch).
var _touched: Dictionary = {}
# The men the unit's melee pass struck with (UnitCombat.strike) on the physics frame
# _struck_frame, so the pursuit's pass that tick (SoldierPursuitStrike) gives none a second blow.
var _struck_men: PackedInt32Array = PackedInt32Array()
var _struck_frame: int = -1
# The men this unit's melee picked to strike with, saved at the end of its _physics_process per
# battle tick (SoldierFightingMen): the pick of battle tick _fighting_tick, and the one of the tick
# before it. A foe man next to one of them sees him fighting (SoldierPress).
var _fighting_men: PackedInt32Array = PackedInt32Array()
var _fighting_men_prev: PackedInt32Array = PackedInt32Array()
var _fighting_tick: int = -1
# The engaged front read at the start of battle tick _front_tick's soldier tick
# (SoldierFightingMen.note_fronts), over _front_count men: the front its melee strikes with that
# tick (engaged_soldier_indices returns it) and the pick SoldierFightingMen.remember saves, with
# the men reaped since dropped from it and from its count (forget_man). Snapshot state, so a run
# restored between the soldier tick and the units' ticks strikes and saves the same men.
var _front_at_act: PackedInt32Array = PackedInt32Array()
var _front_count: int = -1
var _front_tick: int = -1
# Per man, 1 while he still pulls up from his flight after a rally, index-aligned with the bodies
# (SoldierBodies.pull_up): he slows along his own run at his braking rate until his own speed is
# under a jog and he can stop at his place, and from then walks to it. Filled by _rally for a close-tier
# unit, emptied by _rout; SoldierMelee.reap trims a dead man's entry.
var _sim_pulling_up: PackedByteArray = PackedByteArray()
var team_color: Color = Color.WHITE
# Collision footprint for _separate(); assigned per type in _ready().
var separation_radius: float = SEPARATION_RADIUS_INFANTRY
# The merge-aware "base" footprint at Normal formation — updated on spawn and
# whenever absorb() widens separation_radius. set_formation(NORMAL) restores to
# this rather than to the raw type constant, so a merged unit doesn't silently
# lose its widened body on a formation cycle.
var _base_separation_radius: float = SEPARATION_RADIUS_INFANTRY
# Density scale for the formation grid itself: set_formation() sets this alongside
# separation_radius, so NORMAL/LOOSE actually spread soldiers out -- not just widen
# an abstract collision footprint. Default matches FORMATION_NORMAL (pyknosis, 2x
# the Tight floor). UnitFormation.slots() and _front_depth() read it; the
# files/ranks count itself never changes, only the spacing between them.
var spacing_scale: float = NORMAL_SPACING_SCALE
# Per-type formation grid pitch, in world units: SLOT-CENTER to slot-center (the
# interval includes the man or horse; Asclepiodotus Tactics 4 measures
# right-shoulder to right-shoulder / breast to breast). Not an empty
# edge-to-edge gap -- that derived clearance is file_clearance_wu(). Foot troops
# author the synaspismos floor on both axes (FORMATION_SPACING, 0.45 m centers);
# cavalry author a wider file pitch (one horse-width between centers, derived
# side gap ~0) and a much deeper rank pitch (Battle loadout file_pitch_m /
# rank_pitch_m; Aelian's horse length is ~3x shoulder width). Those authored
# values are the TIGHT / knee-to-knee preset. spacing_scale multiplies both
# axes alike -- NORMAL 2x, LOOSE 4x -- see file_pitch_wu()/rank_pitch_wu().
var file_pitch: float = FORMATION_SPACING
var rank_pitch: float = FORMATION_SPACING
# Rises while this unit is locked in mutual melee (both FIGHTING, neither HOLD).
# Scales down the separation push vs. matched enemies so units gradually intermix.
var _combat_intermixing: float = 0.0

var _flock_color: Color = Color(0, 0, 0, 0)     # last body modulate applied to the marks
var _block_extent: float = RADIUS       # block half-size; sizes the ring/bars/shadow
var _block_size: BlockSize = null       # its reach as last worked out (BlockSize.of)
# Test-only instrumentation: counts formation_slots() calls, so a test can measure how
# many O(soldiers) slot-layout builds one _move_to() call performs (it should be exactly
# one -- see _move_to()'s own doc comment). Never read by production code; incrementing
# an int is cheap enough to leave live rather than gate behind a build flag.
var _formation_slots_call_count: int = 0
# Test-only instrumentation, same contract as _formation_slots_call_count above: counts
# _relief_swap_partner()'s whole-group reverse scans, so a test can check that the
# scan is skipped when no link-arming order is live.
var _relief_reverse_scan_count: int = 0
# Render fast-path bookkeeping. _render_dirty is raised by SoldierBodies.step whenever a
# body actually moves (and by seed / about-face relabel); _process consumes it so the
# MultiMeshes are only rewritten when something visible changed, not every idle frame.
# The extent inputs (soldier count, frontage) are cached so the shadow/chrome recompute —
# and its PackedVector2Array alloc — only runs when the formation footprint changes.
var _render_dirty: bool = true
var _render_last_facing: Vector2 = Vector2.DOWN
# Routing/normal translucency the regimental FLAG fades toward -- the flag is the one
# element that reads a unit's morale state (a wavering standard), not the soldiers
# themselves: the per-soldier marks/figures and the rest of the chrome (bars, state ring,
# shield overlay) always stay fully opaque regardless of routing, so the men themselves
# never look see-through. Never read directly for the flag's draw color -- _render_alpha
# (below) is what actually eases toward this target each tick, so a routing transition
# never jumps straight to 0.45 (or back to 1.0) in a single frame.
const ROUTING_ALPHA: float = 0.45
# Each man of a selected unit is edged in this colour, in place of his dark outline.
# These are the defaults; the fields below are what the unit draws with.
const SELECTED_EDGE_COLOR := Color(1.0, 0.95, 0.3)
# How far that edge stands out from him: as a multiple of the outline's size for the flat
# marks, and as a width for the detailed figures.
const SELECTED_MARK_EDGE_SCALE := 1.25
const SELECTED_FIGURE_EDGE := 1.1   # tuned in wu
var selected_edge_color: Color = SELECTED_EDGE_COLOR
var selected_mark_edge_scale: float = SELECTED_MARK_EDGE_SCALE
var selected_figure_edge: float = SELECTED_FIGURE_EDGE
var _flock_highlighted: bool = false
var _mark_edge_mesh: ArrayMesh = null
var _figure_edge_mesh: ArrayMesh = null
var _figure_edge_mesh_flip: ArrayMesh = null
# State ring visual constants: subtle translucent arcs around the block during combat.
const STATE_RING_FIGHTING_COLOR := Color(0.90, 0.15, 0.15)
const STATE_RING_ROUTING_COLOR := Color(0.95, 0.50, 0.05)
const STATE_RING_ALPHA := 0.40
const STATE_RING_LOD_ALPHA_SCALE := 0.50
const STATE_RING_WIDTH := 1.5
const STATE_RING_WIDTH_ROUTING := 1.75
const STATE_RING_WIDTH_LOD := 1.0
# Per-second rate _render_alpha eases toward its target (an active fade, not a snap) --
# fast enough to read as an immediate response to the state change, slow enough to
# actually be visible as a fade rather than an instant cut.
const ALPHA_FADE_RATE: float = 2.0
var _render_alpha: float = 1.0
# Tracks the last _render_alpha _draw() was invoked with, so _process can request a
# redraw only while the flag is actually mid-fade (not every idle tick).
var _render_last_alpha: float = 1.0
var _render_extent_n: int = -1
var _render_extent_frontage: int = -1
var _render_extent_mode: int = -1
# Last effective slot-grid centre (local X, _slot_anchor_centre) the chrome was
# placed for -- a change (an offset set, grown, or cleared, or a square entry/exit
# dropping/re-arming a standing one) re-places the shadow and requests a redraw
# even when the extent itself is unchanged (the centred extent is
# offset-independent by construction).
var _render_last_anchor_offset: float = 0.0
var _mm_body: MultiMesh = null
var _mm_outline: MultiMesh = null
var _mmi_body: MultiMeshInstance2D = null
var _mmi_outline: MultiMeshInstance2D = null
# Per-soldier facing pip (figure LOD only): the figure silhouette only mirrors
# left/right (a full body rotation would look broken on a side-view figure), so a
# facing change that isn't left/right is otherwise invisible zoomed in. This
# small directional mark rotates freely to the soldier's actual facing, on top of
# (not instead of) the figure. Hidden at mark LOD -- the mark itself already rotates.
var _mm_facing_pip: MultiMesh = null
var _mmi_facing_pip: MultiMeshInstance2D = null
var _facing_pip_mesh: ArrayMesh = null
var _shadow: Polygon2D = null
# Both level-of-detail variants of the body/outline meshes, built once in
# _setup_flock_renderer and swapped on the MultiMeshes as the camera zooms.
var _mark_body_mesh: ArrayMesh = null       # flat geometric mark (zoomed out)
var _mark_outline_mesh: ArrayMesh = null
var _figure_body_mesh: ArrayMesh = null     # detailed figure silhouette, facing right (zoomed in)
var _figure_outline_mesh: ArrayMesh = null
var _figure_body_mesh_flip: ArrayMesh = null     # same figure mirrored to face left
var _figure_outline_mesh_flip: ArrayMesh = null
var _detailed_lod: bool = false             # true while the figure meshes are active
var _figure_faces_left: bool = false        # which mirror is on the MultiMeshes (figure LOD)
# The cosmetic mark/figure mesh geometry lives in UnitMeshes (built once, shared and
# cached across all units); this node just holds the per-unit mesh handles below.


func _init() -> void:
	update_combat_profile()


func _ready() -> void:
	if _cached_combat_profile.is_empty():
		update_combat_profile()
	soldiers = max_soldiers
	team_color = Color("4a7fd6") if team == 0 else Color("d65a4a")
	if sight_range <= 0.0:
		sight_range = DEFAULT_SIGHT_SCALE * sight_multiplier()
	separation_radius = _type_separation_radius()
	_base_separation_radius = separation_radius
	add_to_group("units")
	# Whoever looked round for foes this frame did so before this unit's men were on the field.
	SoldierEnemyProximity.reset()
	var units_container := get_parent()
	_owning_battle = units_container.get_parent() if units_container != null else null
	# Layer budget: field=0, then this unit's cosmetic stack sits 1..3 — shadow (eff 1),
	# marks (eff 2), chrome (this _draw, eff 3) — all below the z=4 rout shockwave / z=5
	# volley trails / z=100 selection box. The marks/shadow are child nodes (MultiMeshes /
	# Polygon2D) layered just under this node via their relative z_index (Stage B).
	z_index = 3
	_setup_flock_renderer()
	queue_redraw()


func _physics_process(delta: float) -> void:
	if state == State.DEAD:
		return
	_body_march_orderly = false
	if not has_move_target:
		_stepped_off = false

	# Before the rout branch below returns, so a routing tick records ROUTING as the
	# previous-tick reading and the rally that _process_rout performs is seen on the next
	# ordinary tick.
	_arm_standoff_on_leaving_fight_or_rout()
	if state == State.ROUTING:
		# _think() never runs for a router, so refresh its physical contact here: left as it
		# was at the break, it would keep the router's bodies colliding as if still pressed
		# against the enemy it has fled.
		_refresh_enemy_contact()
		_attack_cd = maxf(0.0, _attack_cd - delta)
		SoldierBlowReady.tick(self, delta)
		var fight_t0: int = Time.get_ticks_usec()
		# Its men who fight this tick, for next tick's press: read before they strike, so a man who
		# cuts down the foe in his way is saved as fighting on the tick he did it.
		SoldierFightingMen.remember_routed(self)
		SoldierBreakOut.fight(self)
		SoldierFlight.work_usec += Time.get_ticks_usec() - fight_t0
		# A far-tier router is billed at the pace it carried into this tick, as a close-tier
		# router's men are (SoldierBodies.step), so a rally on this tick does not drop the bill.
		_tick_far_stamina(delta)
		_process_rout(delta)
		if state != State.DEAD:   # escaped (DEAD -> freed); else still routing, or rallied (IDLE)
			# The engaged latch decays here too: a router is not FIGHTING, so its front leaves
			# the engaged tier ENGAGED_LINGER after the break, as the latch's contract says.
			# Skipping it froze the latch for the whole rout, holding the router's front on
			# the melee line it had fled.
			tick_engaged(delta)
		return

	_attack_cd = max(0.0, _attack_cd - delta)
	SoldierBlowReady.tick(self, delta)
	_pin_down_exposure_cd = max(0.0, _pin_down_exposure_cd - delta)
	if is_rearguard_detachment:
		_rearguard_lifetime_timer = max(0.0, _rearguard_lifetime_timer - delta)
		if _rearguard_lifetime_timer <= 0.0 and soldiers > 0:
			# The delay window closed without being wiped out in real combat --
			# eventually overwhelmed, per the maneuver's own premise (see
			# disengage_with_sacrifice). Routes through the normal annihilation path
			# (Fallen markers, the death cue) rather than a bespoke removal --
			# register_casualties() applies the CONSEQUENCES of casualties already
			# subtracted from `soldiers` (see its own doc comment); it doesn't
			# subtract them itself, so that's done here first.
			var lost: int = soldiers
			soldiers = 0
			UnitCombat.register_casualties(self, lost, null, 1.0)
	_moved_last_frame = false
	_is_facing_turning = false
	_facing_turn_step = 0.0
	if _forming_on_new_front and (has_move_target or _men_formed_on_grid(delta)):
		_forming_on_new_front = false

	_think(delta)
	# The riders riding a router down strike the runners they reach (SoldierPursuitStrike.strike).
	var strike_t0: int = Time.get_ticks_usec()
	if SoldierPursuitStrike.strike(self) and _attack_cd <= 0.0:
		_start_attack_cd(melee_attack_interval())
	# The men of a unit standing or fighting strike a runner beside them, each on his own timer,
	# whoever their unit's own foe is (SoldierRoutedBeside.strike).
	if SoldierRoutedBeside.strike(self) and _attack_cd <= 0.0:
		_start_attack_cd(melee_attack_interval())
	SoldierFlight.work_usec += Time.get_ticks_usec() - strike_t0
	SoldierFightingMen.remember(self)   # the men its melee picked this tick, for next tick's press
	_advance_grid_lag(delta)
	_tick_intermixing(delta)

	# Units are solid: resolve any overlap so an advancing regiment can't
	# walk straight through (or over) the one in front of it.
	_separate(delta)

	UnitMorale.tick_fatigue(self, delta)
	UnitMorale.tick_cohesion(self, delta)
	UnitMorale.tick_morale(self, delta)
	tick_engaged(delta)
	tick_brace_settle(delta)
	UnitRelief.update(self)
	UnitReinforce.update(self)
	if state == State.DEAD:
		return   # this tick's insertion committed: the reserve has just been merged away
	var was_ranks_closed: bool = _ranks_closed
	var pre_flip_files: int = UnitFormation.frontage(self)
	_ranks_closed = UnitFormation.should_close_ranks(_ranks_closed, soldiers, max_soldiers)
	# should_close_ranks() flips the AUTO frontage UnitFormation.frontage() returns (when no
	# player frontage_override is set) without ever routing through set_frontage() -- so this
	# is its own re-slot site, arming the standoff watch the same way a manual frontage change
	# does the instant the flag actually flips (a steady _ranks_closed reading every other
	# tick must not re-arm and keep the window open forever). Read the file count BEFORE the
	# flip via the same UnitFormation.frontage() every other caller trusts, rather than
	# re-deriving it branch by branch (subunit/cavalry/plain each compute it differently).
	# A squared block's live grid comes from UnitFormation.square_files() instead, so the
	# flip re-slots nothing there and arms nothing.
	if _ranks_closed != was_ranks_closed and frontage_override == 0 and not in_square():
		_arm_standoff_settle_window(_reshape_timeout(pre_flip_files))

	# A stationary, non-fighting unit's momentum bleeds off under the same friction as an
	# orderly arrival (arrival_brake_rate(), the rate _move_to's own braking branch uses) —
	# whenever the unit isn't actively locomoting this tick (no _move_to call). _current_speed
	# ramps down instead of snapping to zero, and _approach_velocity — the unit's actual
	# travel velocity (SoldierBodies' march feed-forward and UnitCombat's charge bonus both
	# already read it as such; it was never combat-only, just under-documented as one) —
	# decays in lockstep: same direction, magnitude rescaled to the new _current_speed. No
	# separate instant "combat balance" reset — one velocity, one friction rule, kinematic
	# and cosmetic together. While FIGHTING this whole block is skipped, so a strike held
	# back by attack cooldown on the contact frame still charges on the next (_strike itself
	# spends the velocity on that first contact — see UnitCombat.strike — so grinding
	# strikes after don't re-charge).
	#
	# Kinematic, not cosmetic: residual speed actually coasts the unit forward as it decays,
	# mirroring _move_to's own effective_speed/advance/field-bounds-clamp, so a stopping unit
	# visibly slides to rest instead of a decaying number sitting frozen in place.
	#
	# Direction of travel is its own quantity, distinct from `facing` (visual/formation
	# orientation) -- the two can differ (an orderly march pivots facing gradually onto
	# its heading, so mid-turn the body still points somewhere other than where it's
	# actually moving). Read _approach_velocity's direction before rescaling its magnitude
	# below, rather than substituting `facing` (which would coast the unit toward whatever
	# it happens to be oriented at, not where it was actually headed). Rescaling instead of
	# zeroing also keeps that direction valid on every subsequent idle tick, so a multi-tick
	# coast to a full stop follows one consistent heading rather than losing it after the
	# first tick.
	#
	# The response/reform freezes are only PARTIALLY exempt: a unit that was actively
	# cruising and gets re-ordered is frozen by start_order_response() for
	# order_response_delay seconds, and (for a normal move order with the unit's own
	# reform_before_move on) then held again by the reform-before-move hold (see
	# _think below) — _move_to() doesn't run during either freeze, so _moved_last_frame
	# reads false even though the unit had momentum a moment ago. When the held march
	# CONTINUES the current travel (bearing within REORDER_MOMENTUM_DOT_MIN), skip the
	# decay so a rapid same-way re-order (an arrow-key nudge sequence) carries its
	# momentum through instead of restarting the accel ramp from a standstill. When it
	# does NOT — a reversal, a sharp side order, or a hold with no march behind it — let
	# the decay run: the hold IS the brake leg of the turn, and preserving full-pace
	# `_approach_velocity` through it keeps the soldier bodies' feed-forward flying the
	# OLD way while the hold pivots their slot grid, scrambling the block into body
	# overlap (see REORDER_MOMENTUM_DOT_MIN). A genuinely idle unit already has
	# _current_speed == 0, so the decay is a no-op for it either way.
	_tick_idle_coast(delta)

	_tick_far_stamina(delta)
	# Whatever this tick did to the block (a casualty reshape, the ranks closing, a rally
	# re-square), units that tick after it this frame widen their front-line lookups to find it.
	note_front_depth()

	# The parallel soldier-body layer (seeding + the global engaged-soldier
	# separation) is orchestrated once per tick by Battle, AFTER every unit has
	# settled this frame -- see Battle._on_soldier_tick. It's non-authoritative
	# (nothing in combat/movement/morale reads _sim_soldier_pos), so it changes no
	# gameplay; the debug overlay in _draw shows it. See docs/individual-collision-design.md.
	queue_redraw()


## The idle coast-to-stop _physics_process runs every non-routing tick (see the comment at
## its call site for why it runs when it does).
func _tick_idle_coast(delta: float) -> void:
	# A block keeping on its men has no momentum of its own to coast on: its `position` and speed
	# are read off the men (SoldierBodies.couple).
	if keeps_relationally(mini(soldiers, _sim_soldier_pos.size())):
		return
	# Archers who halted to loose come to a stand too. Only a hand-to-hand fight keeps the speed it
	# was met at, for the blow to spend.
	if not _moved_last_frame and (state != State.FIGHTING or (is_ranged and not _in_enemy_contact)) \
			and not _held_march_continues_travel():
		var travel_dir: Vector2 = _approach_velocity.normalized() \
				if _approach_velocity.length_squared() > 0.0001 else Vector2.ZERO
		# UnitCombat's "spend the charge" strike-resolution reset can zero
		# _approach_velocity on the exact tick a unit's last opponent dies and it drops
		# out of FIGHTING with _current_speed still nonzero -- direction is lost with no
		# _move_to call left to rebuild it. Fall back to `facing`: at this instant the
		# unit was just fighting head-on, so its facing is a faithful stand-in for the
		# travel heading that was spent, and this only ever applies in that anomalous
		# zero-velocity/nonzero-speed state, never to a unit still under normal control.
		if travel_dir == Vector2.ZERO and _current_speed > 0.0:
			travel_dir = facing
		_current_speed = move_toward(_current_speed, 0.0, idle_brake_rate() * delta)
		# Terrain-scaled, matching _move_to's own effective_speed -- a unit coasting to a
		# stop in a forest carries proportionally less real velocity, just like one still
		# under active order control, so downstream consumers (the march feed-forward, the
		# charge-bonus dot product) see a consistent value regardless of which code path
		# last touched _approach_velocity.
		var terrain_speed: float = PathField.active.speed_at(position) \
				if PathField.active != null else 1.0
		terrain_speed *= WaterUnderfoot.lead_pace(self, position, travel_dir, _current_speed)
		_approach_velocity = travel_dir * (_current_speed * terrain_speed)
		if _current_speed > 0.0 and travel_dir != Vector2.ZERO:
			position += travel_dir * (_current_speed * terrain_speed * delta)
			position.x = clampf(position.x, field_bounds.position.x, field_bounds.end.x)
			position.y = clampf(position.y, field_bounds.position.y, field_bounds.end.y)


## Replace the orders queue with a single fresh order (a plain, non-append order): interrupts
## whatever maneuver the outgoing order had in flight, clears any queued continuation, and
## makes `order` current immediately. Mirrors the legacy "a fresh order discards the queued
## route" rule (see Battle._apply_order_cmd).
func set_current_order(order: Order) -> void:
	_interrupt_current_order()
	var q: Array[Order] = []
	if order != null:
		q.append(order)
	orders = q
	current_order = order
	FacesFront.forget(self)
	stands_beside_uid = order.cover_uid if order != null else -1
	_stepped_off = false   # nobody has moved off on this one yet (MarchHeld)
	march_front = Vector2.ZERO   # and nothing is said yet of its front (_settle_front_for)
	_going_round_friends = false
	_kept_way = {}
	# A fresh order starts from an unmirrored grid, so everything that reads the slot frame's
	# local X (frontage anchors, resize grips, the relief corridor) means the same flank it
	# does for any other block. The mirror is baked into the assignment rather than dropped:
	# dropping it would carry every off-centre man to the other flank.
	_bake_formation_mirror()


## Append `order` to the queue tail (a shift-click waypoint leg). If the unit is currently idle
## (no current order), the appended order becomes current right away -- mirrors the legacy
## "start marching now if idle" waypoint-append behaviour.
func append_order(order: Order) -> void:
	orders.append(order)
	if current_order == null:
		current_order = orders[0]
		_apply_promoted_stance()


## Drop the queue head (it finished, or was interrupted) and promote the next queued order, if
## any, to current. A promoted MOVE leg that hasn't started (a queued waypoint, or a route
## continuation behind a finished attack/relief) commits its march here, so the queue alone
## carries the route -- there is no parallel waypoint list to pop.
func retire_current_order() -> void:
	if not orders.is_empty():
		orders.pop_front()
	march_front = Vector2.ZERO   # the word on its front went with the order (_settle_front_for)
	current_order = orders[0] if not orders.is_empty() else null
	_apply_promoted_stance()
	_start_promoted_move()
	_start_promoted_attack()


## A fresh (non-queued) order's stance is written directly by Battle._apply_order_cmd before
## set_current_order, so this only matters for a QUEUED leg becoming current: a waypoint
## appended under a different armed mode than whatever was active when it was queued carries
## its own order_mode (Order.new_move's own "mode" argument, captured at append time) forward,
## so the stance change takes effect exactly when the queue reaches that leg -- not
## retroactively on whatever was already running when it was queued. A no-op for every
## non-MOVE current_order (append_order's only caller only ever queues MOVE legs).
func _apply_promoted_stance() -> void:
	if current_order != null and current_order.type == Order.Type.MOVE:
		order_mode = current_order.order_mode


## Commit the march of a MOVE order just promoted to current, when no march is already in
## flight. A leg to the rear opens with the turn a fresh order there would (NextLeg); any other
## keeps phase NONE and is a plain march, exactly like a Battle-committed plain move.
## No-op for every other order kind, an already-marching unit, or a phased order.
##
## Deliberately does NOT reset _move_order_peak_engaged_fraction here: a guarded leg promoted
## from behind a busy ATTACK/HOLD order is meant to inherit whatever peak accumulated while it
## was only queued (see the field's own doc comment) -- an ATTACK order chasing a routed enemy
## can run well past ENGAGED_LINGER's decay before the target finally dies and this leg is
## promoted, so resetting here would silently erase a real, already-recorded fight the
## disengage decision still needs. Battle._apply_order_cmd's two attachment sites are the only
## legitimate reset points: a fresh order (always immediately current) and an appended leg that
## promotes itself right away because the unit was genuinely idle (nothing to inherit from).
func _start_promoted_move() -> void:
	if current_order == null or current_order.type != Order.Type.MOVE:
		return
	if has_move_target or current_order.phase != Order.Phase.NONE:
		return
	_stepped_off = false   # nor on this leg, promoted the tick the last one ended
	if NextLeg.turns_about(self, current_order):
		_forget_cycle_charge()   # riders who were pulling back turn for this leg, as for a fresh order
		return   # the march is committed once the men have turned
	_settle_front_for(current_order.target_pos)
	move_target = current_order.target_pos
	has_move_target = true


## Resolve a just-promoted, UNRESOLVED ATTACK order (target_uid < 0) to whatever live enemy
## is already in melee contact -- the promotion path a guard-driven "advance UNTIL contact
## THEN attack" macro relies on (phase 4): the guard retires the MOVE order the instant
## contact is made, and the queue promotes the appended ATTACK order that names no specific
## enemy, so it must acquire target_enemy itself on the very tick it becomes current or
## _update_current_order's target_enemy == null check would retire it unfought. A resolved
## ATTACK order (target_uid >= 0, the ordinary player-issued case) is untouched here --
## Battle._apply_order_cmd already set target_enemy at issue time. No-op for every other
## order kind or an ATTACK that's already carrying a live target.
## Gated by fresh_pick_allowed (melee-contact exempt, _enemy_is_perceived otherwise), same
## as every other fresh acquisition in this file: the candidate comes from
## UnitTargeting.current_target, whose own fresh-pick fallback (nearest_enemy) is a bare,
## unfogged detection_range scan -- reachable from _think() via retire_current_order(), so
## an ungated commit here could silently launder an unsighted enemy into target_enemy,
## which every downstream branch then trusts as "already committed." The melee-contact
## exemption keeps the intended "advance until contact" case unaffected -- the guard that
## promotes this order only fires the instant contact is made, so the intended candidate is
## normally already in contact when this runs.
## fresh_pick_allowed is passed to current_target as a RANKING predicate, not just applied
## after the pick: without it, a closer enemy this gate would reject (out of contact, not
## perceived) wins the nearest-of-any ranking and blocks a farther enemy that IS already in
## contact (or perceived) from ever being considered at all -- the still-open fog-of-war gap
## UnitTargeting.nearest_enemy_to's own `predicate` parameter closes (see its doc comment).
## No separate post-selection fresh_pick_allowed check remains below: target_enemy is
## confirmed null just above (the early return right before this call), so current_target
## always takes its fresh-pick fallback here, never its already-committed-live-target
## return -- meaning any non-null `candidate` already passed the SAME fresh_pick_allowed
## call as the predicate, on the same self/candidate pair, with nothing mutating either
## between the two -- a second call would just repeat it.
func _start_promoted_attack() -> void:
	if current_order == null or current_order.type != Order.Type.ATTACK:
		return
	if current_order.target_uid >= 0:
		return
	if target_enemy != null and is_instance_valid(target_enemy):
		return
	var candidate: Unit = UnitTargeting.current_target(self, Callable(self, "fresh_pick_allowed"))
	if candidate == null:
		return
	target_enemy = candidate


## Destinations of the queued (not-yet-current) MOVE legs, in queue order -- the route the
## unit will march after the current order. What the overlay draws as waypoint dots and the
## order summary counts; replaces reads of the old parallel waypoint list.
func queued_move_points() -> Array[Vector2]:
	var points: Array[Vector2] = []
	for i in range(1, orders.size()):
		if orders[i].type == Order.Type.MOVE:
			points.append(orders[i].target_pos)
	return points


## True when a queued MOVE leg is waiting behind the current order -- the marching unit is
## on an intermediate leg of its route, not the last one. Appended legs queue in order, so
## checking the immediate next entry covers the route case.
func _has_queued_move_leg() -> bool:
	return orders.size() > 1 and orders[1].type == Order.Type.MOVE


## Clear the queue and current order outright (death, a merge, or a rout dropping every
## in-progress maneuver -- see _rout()). Interrupts any maneuver in flight first, so a
## partial in-place turn is folded rather than leaving the bodies to surge.
func clear_orders() -> void:
	_interrupt_current_order()
	orders.clear()
	current_order = null
	march_front = Vector2.ZERO   # nor is anything said of its front


## Cancel an order from the queue by index. If cancelling index 0 (current_order),
## interrupts the in-flight maneuver and promotes the next queued order (if any) or goes idle.
## If cancelling a queued order (index > 0), removes it from the queue without touching current_order.
func cancel_order_at(index: int) -> void:
	if index < 0 or index >= orders.size():
		return
	if index == 0:
		_interrupt_current_order()
		# Drop the in-flight execution state. This lives here rather than in
		# _interrupt_current_order() because that function is also reached from
		# set_current_order(), where a replacing order has just had its own target_enemy /
		# support_target written by Battle._apply_order_cmd -- clearing them there silently
		# drops attack, support and relief orders issued to any non-idle unit. Cancellation is
		# the one case with no incoming order to supply fresh state.
		#
		# _move_order_peak_engaged_fraction is deliberately NOT cleared: retire_current_order()
		# below promotes the next queued leg via _start_promoted_move(), and that field's doc
		# requires a fight counted while the leg was still QUEUED to survive promotion, or the
		# promoted leg's ENGAGED_FRACTION_ABOVE disengage guard is defeated.
		has_move_target = false
		_move_target = Vector2.ZERO   # a clear needs no footprint check
		target_enemy = null
		support_target = null
		# The maneuver-hold state a cancelled order parked, matching what every other
		# order-terminating path already clears (Battle._apply_order_cmd's fresh-order block,
		# and both disengage paths below). Side-step and back-step park ordered_facing, form-up
		# parks deploy_facing, and a reform parks _reform_on_arrival -- exactly the maneuvers a
		# player cancels. Left set, they lock facing and force walk pace in _move_to's
		# "maneuvering" branch for the promoted leg or any later auto-chase, and a stale
		# deploy_facing snaps facing on arrival. The promoted leg re-sets whichever it needs.
		ordered_facing = Vector2.ZERO
		deploy_facing = Vector2.ZERO
		_reform_on_arrival = false
		retire_current_order()
	else:
		orders.remove_at(index)


## Interrupt whatever maneuver the outgoing current order has in flight, before the queue is
## replaced or cleared. A partial in-place turn is settled -- the rotation folds into
## _formation_angle so every man keeps his own slot and the bodies don't surge -- and a wheel
## is dropped where it stands (a partial swing is already a valid formation state: position
## and facing are consistent, so no settle step is needed). A parked rear-move march and its
## reform choice live on the dropped order, so they die with it -- an interrupting attack
## can no longer leave a stale rear destination behind to resurrect after the fight.
func _interrupt_current_order() -> void:
	# A fighting-withdrawal peel is execution state of the outgoing order, like the
	# turn/wheel state settled below: whatever replaces or cancels the order the peel
	# marches under must not inherit a peel phase armed for a march that no longer
	# exists. (No-op when no order was in flight -- a peel can't exist without one.)
	_withdrawal_peeling = false
	# Likewise the slots an interrupted turn captured (see turn_start_slots): couple() only
	# drops them on a coupled tick, which a far-tier unit never has.
	clear_turn_start_slots()
	if current_order == null:
		return
	# A cycle charge's pull-back is the outgoing order's work: what replaces or cancels it drives
	# in afresh. An idle unit's instantaneous writes (a weapon, formation or frontage) pass through
	# here with no order in flight and leave the loop running.
	_forget_cycle_charge()
	if is_order_turning():
		_settle_order_turn()
	elif is_wheeling():
		active_leaf().turn_target = Vector2.ZERO
	# Execution state (has_move_target / move_target / target_enemy / support_target) is
	# deliberately NOT cleared here. This function is shared with set_current_order(), where the
	# incoming order REPLACES the old one -- and Battle._apply_order_cmd writes target_enemy /
	# support_target immediately BEFORE that call for the ATTACK, SUPPORT and relief-fallback
	# paths. Clearing them here would null the brand-new order's own target, and
	# _update_current_order() would retire it on the next tick, so ordering an already-busy unit
	# to attack or support would silently drop the order. Cancellation is the only caller that
	# genuinely has no successor state to inherit, so it does its own clearing --
	# see cancel_order_at().


## The genuinely atomic order actually driving this tick's movement/turn logic --
## current_order.active_leaf(), or null with no current order at all. A rear-move or
## lateral-pivot composite's turn/march children are only ever reached through this
## accessor; every other order (no children) reads back as current_order itself.
func active_leaf() -> Order:
	return current_order.active_leaf() if current_order != null else null


## True while the active leaf is an as-yet-uncommitted REFORM hold: a plain move's
## reform-before-move pause, a form-up's reshape hold, or a rear-move/lateral-pivot's
## interstitial re-square between its turn and its march. Ported from the bare
## `_reform_timer > 0.0` check the same hold used before it became a REFORM leaf order's own
## field (docs/atomic-order-decomposition-design.md, Slice 1).
func _reform_holding() -> bool:
	var leaf := active_leaf()
	return leaf != null and leaf.reform_timer > 0.0


## True while a response/reform hold is freezing this unit AND the march it is holding
## for continues the unit's current travel closely enough (REORDER_MOMENTUM_DOT_MIN) to
## carry cruising momentum through the hold. Everything else -- no hold, no recorded
## travel, no pending march destination, or a pending march that turns sharply off the
## current heading -- returns false, letting the idle-momentum decay in _physics_process
## brake the unit during the hold (the brake leg of the turn it was just ordered into).
func _held_march_continues_travel() -> bool:
	if _order_response_timer <= 0.0 and not _reform_holding():
		return false
	if _approach_velocity.length_squared() <= 0.0001:
		return false
	var dest: Vector2
	if _reform_holding():
		dest = active_leaf().target_pos
	elif has_move_target:
		dest = move_target
	else:
		var leaf := active_leaf()
		if leaf == null or leaf.type != Order.Type.MOVE:
			return false
		dest = leaf.target_pos
	var to: Vector2 = dest - position
	if to.length_squared() < 1.0:
		return false
	return _approach_velocity.normalized().dot(to.normalized()) >= REORDER_MOMENTUM_DOT_MIN


## True while current_order is running an in-place turn: a rear MOVE's about-face (TURN)
## phase, or a standalone ABOUT_FACE / QUARTER_TURN drill.
func is_order_turning() -> bool:
	var leaf := active_leaf()
	if leaf == null or leaf.type == Order.Type.WHEEL:
		return false
	return leaf.turn_target != Vector2.ZERO


## True while the active leaf is a WHEEL mid-swing -- a standalone wheel drill (V/Q/E-style,
## current_order itself is the WHEEL order), or the flank-pivot phase of an about-face +
## wheel + march composite (see Unit.begin_about_face_with_wheel), where the WHEEL leaf is a
## child and current_order is the enclosing MOVE order. Mirrors is_order_turning()'s own
## active_leaf()-based check rather than reading current_order.type directly, so a wheel
## nested inside a composite is detected the same way a nested about-face already is.
func is_wheeling() -> bool:
	var leaf := active_leaf()
	if leaf == null or leaf.type != Order.Type.WHEEL:
		return false
	return leaf.turn_target != Vector2.ZERO


## True while ANY maneuver owns the soldier bodies' arrival: an order-driven in-place turn
## or wheel, or the combat engage re-face (which is reactive execution state, not a queue
## entry). SoldierBodies.step freezes the slot-approach term while this holds, so the men
## hold their ground (turns) or ride the rigid rotation (wheel) instead of chasing
## intermediate slot targets.
func is_maneuver_turning() -> bool:
	return is_order_turning() or is_wheeling() or _engage_turn_target != Vector2.ZERO


## True while the unit is turning or wheeling its formation: during in-place turns,
## wheels, combat engage re-facing, or active pivot steering during a march.
func is_turning() -> bool:
	return is_maneuver_turning() or _is_facing_turning


## Goal facing of the in-place 180° reversal the active leaf is running (a rear move's
## about-face child, or the standalone ABOUT_FACE drill), or ZERO when none. The figure
## render squashes the marks through a reversal; a quarter-turn (standalone, or a
## lateral-pivot's own turn child) keeps the ordinary facing render. begin_pivot builds the
## turn child as an ABOUT_FACE order only for a full (angle == PI) reversal and a
## QUARTER_TURN otherwise, so checking the leaf's own type is exact -- no need to re-derive
## "was this a reversal" from the turned vectors.
func about_face_goal() -> Vector2:
	var leaf := active_leaf()
	if leaf == null:
		return Vector2.ZERO
	return leaf.turn_target if leaf.type == Order.Type.ABOUT_FACE else Vector2.ZERO


## A single readable label for whichever drill/maneuver this unit is currently executing,
## distinguishing cases state/formation/order_mode can't -- e.g. a conversio and a
## centre-pivot both read as `state: MOVING` otherwise, and a Square/Schiltron file-double
## and an ordinary casualty-driven reflow both read as `formation: SQUARE` unchanged. A pure
## read of already-authoritative fields (is_order_turning/is_wheeling/about_face_goal are
## themselves derived from current_order, which each maneuver's own code already sets and
## clears at its start/completion sites) -- not a parallel state machine to keep in sync.
##
## Precedence, highest first (the turn family is mutually exclusive by construction --
## _can_drill() refuses to arm a new drill while another is active, so at most one of
## {order-turn, wheel} is ever true on a given tick):
## 1. A frontage change this EXACT tick (FILE_DOUBLE_DEEPEN/WIDEN) -- Order.Type.FRONTAGE
##    retires the same tick it's applied, so this is the only place that in-progress state
##    could be read; report it first since it's rare and easy to miss otherwise.
## 2. A countermarch composite (COUNTERMARCH) -- reported for the composite's WHOLE
##    turn/reform/march duration (current_order.countermarch_variant stays set throughout),
##    and while a close block opens out for one first (countermarch_variant()),
##    ahead of the plain about-face check below: a countermarch's opening phase IS an
##    Order.Type.ABOUT_FACE leaf, so about_face_goal() alone can't tell it apart from a bare
##    conversio or a rear-move's turn phase.
## 3. A reinforcement approach (REINFORCING) -- reported while the REINFORCE order's
##    pass-through link is live, from the issue tick until the commit frees this unit;
##    ahead of the turn family because the approach is a held-heading march that never
##    arms a drill, so none of the checks below would otherwise name it.
## 4. An in-place turn (about_face_goal() != ZERO -> CONVERSIO, else QUARTER_TURN).
## 5. A wheel mid-swing (WHEELING).
## 6. A nudge order still translating (NUDGE_SIDESTEP/BACKSTEP/FORWARD_STEP, keyed by
##    current_order.dir).
## 7. The durable CYCLE_CHARGE stance (order_mode), independent of the above -- can layer
##    under MOVING or FIGHTING, but nothing above it applies while it's issued.
## 8. Otherwise the baseline: FIGHTING / MARCHING / IDLE, from `state`.
func current_maneuver() -> int:
	if _last_reshape_tick == Engine.get_physics_frames():
		return Maneuver.FILE_DOUBLE_WIDEN if _last_reshape_widened else Maneuver.FILE_DOUBLE_DEEPEN
	# A block opening out for a countermarch reads as the countermarch it opens for
	# (countermarch_variant).
	if countermarch_variant() >= 0:
		return Maneuver.COUNTERMARCH
	if current_order != null and current_order.type == Order.Type.REINFORCE \
			and current_order.friendly_target != null:
		return Maneuver.REINFORCING
	if is_order_turning():
		return Maneuver.CONVERSIO if about_face_goal() != Vector2.ZERO else Maneuver.QUARTER_TURN
	if is_wheeling():
		return Maneuver.WHEELING
	if current_order != null and current_order.type == Order.Type.NUDGE and has_move_target:
		match current_order.dir:
			NUDGE_LEFT, NUDGE_RIGHT:
				return Maneuver.NUDGE_SIDESTEP
			NUDGE_BACK:
				return Maneuver.NUDGE_BACKSTEP
			NUDGE_FORWARD:
				return Maneuver.NUDGE_FORWARD_STEP
	if order_mode == ORDER_CYCLE_CHARGE:
		return Maneuver.CYCLE_CHARGE
	if state == State.FIGHTING:
		return Maneuver.FIGHTING
	if state == State.MOVING:
		return Maneuver.MARCHING
	return Maneuver.IDLE


## Advance current_order's bookkeeping for this tick: retire orders whose work is done. The
## maneuver phases themselves (TURN -> REFORM -> MARCH, the drill/wheel completions) are
## advanced at their execution sites in _think, which know exactly when a handoff happens;
## this pass covers the retirements that still key off legacy state -- arrival
## (has_move_target / waypoints), a dead attack target, a resolved relief or support -- AND,
## as of phase 4, an order's own guard condition (Order.Guard), checked before the per-type
## match so a satisfied guard retires ANY order kind early, regardless of how it would
## otherwise complete. This is the terminal-condition mechanism: "advance UNTIL contact THEN
## attack" is a MOVE order guarded by CONTACT_MADE with an appended ATTACK order behind it --
## the guard firing retires the MOVE and promotes the ATTACK on the very same tick.
##
## Also raises _move_order_peak_engaged_fraction every tick, unconditionally on what
## current_order actually is -- a fight can be happening under an ATTACK/HOLD order while a
## guarded MOVE leg sits queued behind it, and that leg's own eventual disengage-time
## decision (_resolve_disengage_move_order) needs to know the fight happened even though it
## wasn't current_order at the time.
func _update_current_order() -> void:
	_move_order_peak_engaged_fraction = maxf(_move_order_peak_engaged_fraction,
			OrderGuards.current_engaged_fraction(self))
	if current_order == null:
		return
	if current_order.guard != Order.Guard.NONE:
		current_order._guard_ticks += 1
		if OrderGuards.satisfied(self, current_order):
			# A guard can fire mid-march (that's the whole point of CONTACT_MADE on a MOVE
			# order): settle any in-place turn the outgoing order had running, and drop the
			# march state, so nothing resurrects a stale move_target once the promoted order
			# takes over -- the same cleanup a fresh player order performs at the apply site.
			_interrupt_current_order()
			has_move_target = false
			retire_current_order()
			return
	match current_order.type:
		Order.Type.MOVE, Order.Type.NUDGE:
			# Retire on arrival (has_move_target cleared, no queued route leg), unless the
			# order still has work in flight that keeps has_move_target false without meaning
			# "arrived": an in-place about-face still turning (turn_target set), or a
			# reform-before-move hold (_reform_holding() -- see _think()'s reform block and
			# Battle._apply_order_cmd's reform branch), both of which park the march.
			if not has_move_target and not _has_queued_move_leg() \
					and active_leaf().turn_target == Vector2.ZERO \
					and not _reform_holding():
				retire_current_order()
		Order.Type.ABOUT_FACE, Order.Type.QUARTER_TURN, Order.Type.WHEEL:
			# The drills and the wheel retire at their execution sites the moment they
			# complete or are interrupted; this is a defensive sweep in case one is ever
			# observed with its turn already settled.
			if current_order.turn_target == Vector2.ZERO:
				retire_current_order()
		Order.Type.ATTACK:
			if target_enemy == null:
				retire_current_order()
		Order.Type.RELIEF:
			# UnitRelief.begin can resolve the primary reliever's foe to null (the tired unit had
			# no target_enemy, and UnitTargeting.nearest_enemy found none either -- e.g. the last
			# enemy died at that instant); when that happens it instead advances the reliever
			# onto the tired unit's slot (has_move_target = true), so target_enemy == null alone
			# doesn't mean the relief is done -- it can also mean "no foe to fight, still walking
			# into position." A live pass-through link (friendly_target still set) keeps the
			# order too: the swap itself is the order's work, and the exemption dies with the
			# order, so retiring mid-pass would shove the interpenetrating pair apart. Only
			# retire once no target remains to fight, no move is in flight, AND the swap has
			# resolved (UnitRelief.update clears the link once the pair is apart or the
			# partner is gone).
			if target_enemy == null and not has_move_target \
					and current_order.friendly_target == null:
				retire_current_order()
		Order.Type.SUPPORT:
			if support_target == null:
				retire_current_order()
		Order.Type.REINFORCE:
			# The approach is the order's work: a live link keeps it (UnitReinforce.update
			# re-aims every tick and commits at the rendezvous, which frees this unit). It
			# retires once the link is gone and no march is in flight -- a host that left
			# the line or stopped qualifying mid-approach, or the defensive halt for a pair
			# that slipped past Battle's admission guard (an ordinarily refused command
			# installs no order at all) -- so the reserve halts where it stands.
			if current_order.friendly_target == null and not has_move_target:
				retire_current_order()
		Order.Type.FORMATION, Order.Type.FRONTAGE, Order.Type.STANCE, Order.Type.SWITCH_WEAPON:
			# Instantaneous: applied and complete in the same tick Battle issues them, so they
			# never accumulate here -- retire defensively in case one is ever observed live.
			retire_current_order()


## The disengage-time decision for a plain MOVE order carrying Order.Guard.
## ENGAGED_FRACTION_ABOVE (Battle.ENGAGED_FRACTION_CANCELS_MOVE's own doc comment has the
## full policy, including two corrections to what this might look like it does). This order is
## issued with target_enemy == null, which Unit._think()'s melee-contact gate treats as a
## disengage command: the unit marches off toward move_target immediately and never re-enters
## State.FIGHTING under this order. So "once the current fight genuinely ends" here does NOT
## mean "the unit stops fighting" -- it means _engaged_linger (set from whatever fight was
## happening up to and including the tick this order was issued, and refreshed only by
## State.FIGHTING) finishes decaying to 0 (is_engaged() false) while the unit is already
## marching away. This function is the one-time check that fires the instant that decay
## completes.
##
## - The unit was never engaged at all this order (peak fraction never left 0.0): resume.
## - It was engaged at some point, but the destination is still clear: resume anyway -- a real
##   fight happened, but the original plan is still valid, so don't force a fresh order over
##   nothing.
## - It was engaged AND the destination now sits inside a living enemy's own footprint
##   (OrderGuards.move_target_occupied_by_enemy): cancel -- the actual motivating case for
##   gating a plain move on engagement at all: don't blindly march into ground the enemy now
##   holds.
##
## Called once, from _think's "obey a move order" branch, right before it would otherwise
## call _move_to() -- returning true means the caller should stop (the order just retired)
## rather than fall through to the ordinary march/arrival logic below. The peak tracker is
## consumed (reset to 0.0) on every call that reaches the threshold check, whichever way it
## decides, so this fires its real decision only once per order: every later tick this same
## path runs again, the peak reads back 0.0 and the check is a no-op forever after, matching
## "at the disengage transition, not every tick" -- the state machine can't route a plain
## move (target_enemy null, has_move_target true) back into FIGHTING under the same order,
## so there's no second transition to catch.
func _resolve_disengage_move_order() -> bool:
	if current_order == null or current_order.guard != Order.Guard.ENGAGED_FRACTION_ABOVE:
		return false
	if is_engaged():
		return false
	var was_heavy: bool = _move_order_peak_engaged_fraction >= current_order.guard_param
	_move_order_peak_engaged_fraction = 0.0
	if was_heavy and OrderGuards.move_target_occupied_by_enemy(self, move_target):
		_interrupt_current_order()
		has_move_target = false
		retire_current_order()
		return true
	return false


## Fighting withdrawal, entry test: should this unit peel back out of melee facing-held
## instead of pivot-turning inside the press? A disciplined block ordered to march out of
## a fight toward its REAR sector backs straight up holding the heading it fought in --
## the same "hold facing" grammar a side-step/back-step uses -- until soldier-level
## contact breaks; only then does it hand the march to the drilled turn decomposition
## (see _fighting_withdrawal_step). Every gate mirrors what makes that the right read:
##
## - MOVE with no committed foe and an armed march: the peel lives entirely inside the
##   plain-move path (_resolve_disengage_move_order's guard-cancel above it already owns
##   the guarded case, and any committed target means a fight branch owns the unit).
## - disciplined: an undisciplined mob breaks off exactly as before -- wheeling about
##   mid-press is the failure being fixed here, but imposing drill on a unit that has
##   none would change more than this fix means to.
## - not haste: a run-gait order already reads as "break off NOW" -- pace over poise.
## - no facing hold already parked: a non-zero ordered_facing means another maneuver owns
##   the heading for this leg -- UnitRelief.begin's relief retreat backs out of the line
##   facing the enemy for its WHOLE march by exactly this mechanism, and handing that
##   order to the peel would end its hold at handoff and about-face the relieved block
##   away from the foe mid-retreat. A fresh player order arrives with the hold cleared,
##   so only deliberate held-facing maneuvers are excluded here.
## - actually in contact or freshly so (ENGAGED_LINGER hysteresis): a clean march that
##   merely passes near a fight must never reverse into one.
## - destination in the REAR sector: the whole point is marching away from the foe. A
##   forward/oblique move while engaged keeps today's behaviour (punch through).
## - not a back-step-length shuffle: a short rear nudge is its own maneuver at Battle
##   level (a held-facing back-step); peeling past a destination that close would
##   overshoot it and then march FORWARD again through the fight we just left.
func _fighting_withdrawal_eligible() -> bool:
	if current_order == null or current_order.type != Order.Type.MOVE:
		return false
	if target_enemy != null or not has_move_target:
		return false
	if not disciplined:
		return false
	if _is_move_order_in_haste():
		return false
	if ordered_facing != Vector2.ZERO:
		return false
	if not (_in_enemy_contact or is_engaged()):
		return false
	var move_vec: Vector2 = move_target - position
	if UnitManeuver.is_backstep(facing, move_vec):
		return false
	return UnitManeuver.is_rear_move(facing, move_vec)


## Advance one tick of the fighting withdrawal. Returns true when it consumed the tick
## (the caller stops -- the peel owns movement now), false when it doesn't apply and the
## ordinary move-order logic below should run.
##
## Two phases off one flag:
##
## - PEEL (engaged): every man steps back at his own walk, facing the foe, and the block
##   stands where its men stand (GivingGround). The heading is held via ordered_facing, and
##   deploy_facing kept zeroed so no re-square turns the ranks as they step back. The phase
##   ends once the fight is behind them (contact broken AND ENGAGED_LINGER decayed), or once
##   the block has come back as far as its mark.
## - HANDOFF (clear of the fight): arm the drilled opening turn exactly as
##   Battle._apply_order_cmd would for a fresh move from this state -- moving wheel for
##   cavalry, about-face+wheel for an oblique rear destination, plain conversio otherwise,
##   plain march if the peel overshot the destination (a near-behind click can end up
##   ahead after backing past it) -- park the order's march (has_move_target false) and
##   let _finish_order_turn commit the march leaf when the turn lands.
##
## Checked in _think AFTER _resolve_disengage_move_order() (a guard-cancel wins outright)
## and BEFORE the arrival checks (the block is not marching to its mark yet).
func _fighting_withdrawal_step(delta: float) -> bool:
	if not _withdrawal_peeling:
		if not _fighting_withdrawal_eligible():
			return false
		_withdrawal_peeling = true
	elif target_enemy != null:
		# A foe got committed mid-peel without the order being replaced (the normal
		# replacement path clears the flag inside _interrupt_current_order): stand down
		# immediately -- the fight branches own the unit from here, and the stale flag
		# must not survive them.
		_withdrawal_peeling = false
		return false
	var come_back_enough: bool = (current_order.target_pos - position).dot(facing) >= 0.0
	if come_back_enough or not (_in_enemy_contact or is_engaged()):
		_withdrawal_peeling = false
		_arm_withdrawal_turn()
		return true
	ordered_facing = facing
	deploy_facing = Vector2.ZERO
	_approach_velocity = GivingGround.pace_back(self, delta)
	_body_march_orderly = true
	if _sim_soldier_pos.is_empty():
		position += _approach_velocity * delta   # no men to read it off
	state = State.MOVING
	_moved_last_frame = true
	return true


## Hand the post-peel march to the drilled turn machinery, mirroring the Battle-side
## ladder's precedence and fallbacks for a fresh move (minus its fighting-unit
## exclusions -- by construction the peel only ends once the fight has): park the
## destination on the order (has_move_target false, so the arming isn't read as an
## interrupting march), classify the CURRENT bearing to the destination, arm the matching
## composite, and give it the same response beat every fresh order gets. If nothing arms
## (bodies unseeded, or the destination needs no turn at all), fall back to committing
## the plain march directly -- identical to the fallback every refused Battle-side
## composite takes.
##
## The ladder mirrors Battle's fresh-move precedence: moving wheel for cavalry, then the
## rear-sector arms (about-face, wheel-composited when the residual misalignment after
## the reversal warrants it), then the lateral pivot -- quarter-turn toward the
## destination's side, march sideways keeping the pre-turn footprint, and a closing
## quarter-turn back recorded on pivot_return_angle for the arrival handler. The lateral
## arm is reachable even though eligibility only admits REAR-sector destinations at peel
## start: the peel backs along a fixed heading for as long as the fight lasts, so the
## bearing recomputed at handoff can drift across the rear/lateral boundary when the
## destination sits near it. A fight long enough to carry the unit past the destination
## classifies the bearing forward at handoff, where Battle's own fresh-order ladder also
## takes the plain march -- the fallback is the matching arm there, not a gap. That march is told
## how to go to its mark as any plain march is (_settle_front_for).
#### A move issued while fighting carries a stale decomposition here: Battle split it into
## a reform leaf plus march leg at issue time (its not-turn_armed-and-reform branch), and
## the fighting bypass committed that reform immediately, leaving [spent reform, pending
## march] children behind. Arming onto those as-is would route the conversio through
## begin_pivot's append mode -- the turn lands as the LAST child, _finish_order_turn sees
## a non-opening active cursor and cascades the whole tree away with no march ever
## committed, stranding the regiment facing travel but standing still. Dropping the spent
## leaves first puts every variant back on its fresh-order path -- the exact shape Battle
## would have built issuing this move from this state. The peel's held-facing beat
## (ordered_facing) dies here too -- a reform-before-move hold pivots toward the pending
## destination only when it is zero, and a stale beat would pin the block to its old
## fighting heading through the hold and the march beyond it.
func _arm_withdrawal_turn() -> void:
	var move_vec: Vector2 = current_order.target_pos - position
	has_move_target = false
	ordered_facing = Vector2.ZERO
	march_front = Vector2.ZERO   # the drilled turn settles it now
	current_order.breaking_off = true
	current_order.children.clear()
	current_order._active_child = 0
	var armed := false
	if UnitManeuver.is_moving_wheel_turn(is_cavalry, facing, move_vec) \
			and moving_wheel_suits(current_order.target_pos):
		var angle: float = UnitManeuver.moving_wheel_turn_angle(facing, move_vec)
		var dir: int = 1 if angle >= 0.0 else -1
		armed = begin_moving_wheel(current_order, dir, angle)
	elif UnitManeuver.is_rear_move(facing, move_vec):
		if UnitManeuver.is_wheel_turn(facing, move_vec):
			armed = begin_about_face_with_wheel(current_order, UnitManeuver.wheel_turn_dir(facing, move_vec))
		else:
			armed = begin_about_face(current_order)
	elif UnitManeuver.is_lateral_pivot(facing, move_vec):
		current_order.reform = false
		var turn_angle: float = PI * 0.5 * UnitManeuver.lateral_pivot_dir(facing, move_vec)
		armed = begin_pivot(current_order, turn_angle)
		if armed:
			current_order.pivot_return_angle = -turn_angle
	if armed:
		start_order_response()
	else:
		_settle_front_for(current_order.target_pos, true)   # before the write, which reads the front
		move_target = current_order.target_pos
		has_move_target = true


## This unit's own melee attack cadence: the equipped weapon's attack_interval_s,
## falling back to the flat ATTACK_INTERVAL baseline when the weapon id doesn't
## resolve (defensive; weapon_type_id is always a valid registry key in practice --
## mirrors soldier_lethality's own fallback). The regiment's own clock (_attack_cd) runs on it; a
## man's own wait is read off the weapon he holds (SoldierBlowReady.interval).
func melee_attack_interval() -> float:
	var w: Weapon = LoadoutRegistry.weapon(weapon_type_id)
	return w.attack_interval_s if w != null else ATTACK_INTERVAL


## Equip `type_id` as this regiment's weapon, mid-battle (docs/soldier-loadout-design.md
## phase 4). Rewrites every place the equipped weapon is read from, so the whole sim
## follows the switch in the same tick instead of some consumers answering with the old
## type:
##   - _sim_soldier_weapon_id, the per-soldier array strike-time lethality resolves
##     through (soldier_lethality) -- the array phase 1 built for exactly this write;
##   - weapon_type_id, which melee_attack_interval()/weapon_rest_angle()/_foot_kind()
##     read, and -- the reason this one is not optional -- which SoldierBodies.seed, its
##     tail resize, and TierTransition refill NEW per-soldier entries from. Leaving it
##     stale would quietly re-arm the old weapon on the next casualty resize or tier
##     transition, so the per-soldier array alone is not enough;
##   - attack_range, which is just the type's own world-unit reach (converted once when
##     the registry built the type, not here -- runtime state stays world units).
##     soldier_reach() returns it directly, so engaged_ranks() and the melee standoff pick
##     the new reach up on the next tick with nothing else to update.
##
## Whether equip_weapon would accept `type_id`: a registered weapon that is either the one
## this regiment already holds, the one it deployed with, or the sidearm stowed beside it.
##
## A regiment may only ever hold one of the two weapons its own soldiers carry. Registry
## membership alone is too weak a test, because a switch order carries ONE weapon id for a
## whole selection and that id is derived from the selection's lead unit -- so without this
## guard a box-selected Cavalry regiment would take an Infantry lead's pilum, overwrite every
## per-soldier id with it, and have no way back to its own spatha, since the return leg reads
## the lead's deployed weapon too. Deciding it here rather than at each call site keeps the
## invariant true for every caller, the replayed order path included, and leaves a mixed
## selection switching exactly the units the id is genuinely valid for.
##
## Split out of equip_weapon so the rule has one home and two readers: equip_weapon is the
## authority and consumes it below, and the order feedback the player sees reads it to say
## how much of a mixed selection a switch will actually reach, instead of reporting success
## for every unit the order was issued to. A shared predicate rather than a second copy of
## the condition, so the two can never drift into disagreeing about which switches are valid.
func can_equip_weapon(type_id: int) -> bool:
	if LoadoutRegistry.weapon(type_id) == null:
		return false
	if type_id == weapon_type_id:
		return true
	if is_cavalry:
		return type_id == LoadoutRegistry.WEAPON_LANCE or type_id == LoadoutRegistry.WEAPON_SPATHA \
				or type_id == spawn_weapon_type_id or type_id == sidearm_type_id
	return type_id == spawn_weapon_type_id or type_id == sidearm_type_id


## Take a MissileProfile's fields as this unit's live missile parameters: range, cadence,
## damage factor, accuracy falloff, and launch angle, copied out of the interned type once
## (the profile is never referenced afterwards, so a shared instance is never mutated).
## Two dependent parameters follow the range: detection_range is raised to at least the
## missile range, since Unit._think only ever auto-acquires a target inside detection and
## a profile that out-reaches the 190-wu default would otherwise never fire at its own
## range (never lowered -- a scenario that widened detection keeps it); and the skirmish
## kite distance rescales to SKIRMISH_KITE_FRACTION of the range. Returns false, changing
## nothing, for an id the registry does not know, so a malformed loadout can't strand a
## unit on a range nothing authored. Equipping MISSILE_BOW is an exact no-op against the
## defaults, which is what keeps the roster's Archers bit-identical.
func equip_missile(type_id: int) -> bool:
	var profile: MissileProfile = LoadoutRegistry.missile(type_id)
	if profile == null:
		return false
	missile_type_id = type_id
	missile_range = profile.range_wu
	missile_interval = profile.interval_s
	missile_damage_factor = profile.damage_factor
	missile_accuracy_at_max = profile.accuracy_at_max
	missile_launch_angle = profile.launch_angle
	missile_ammo = profile.ammo
	missile_gravity = profile.gravity
	detection_range = maxf(detection_range, missile_range)
	skirmish_kite_distance = missile_range * SKIRMISH_KITE_FRACTION
	return true


## The fraction of nominal volley damage this unit delivers at `dist_wu` -- its own
## range-accuracy falloff (MissileProfile.accuracy_at over the live missile fields).
## Exactly 1.0 at every distance while missile_accuracy_at_max is at its 1.0 default.
func missile_accuracy(dist_wu: float) -> float:
	return MissileProfile.accuracy_at(dist_wu, missile_range, missile_accuracy_at_max)


## Whether this unit carries a non-default missile profile.
func carries_non_default_missile_profile() -> bool:
	return missile_type_id != LoadoutRegistry.MISSILE_BOW


## Whether this unit has ammunition remaining for ranged attacks.
func has_missile_ammo() -> bool:
	return missile_ammo < 0 or missile_ammo > 0


## Returns false, changing nothing, for any id can_equip_weapon rejects -- a malformed
## order can't strand the regiment holding a type nothing resolves, and a selection-wide
## id can't force a regiment onto a weapon its own soldiers never carried.
## Switching to the type already equipped is a no-op that reports success: re-issuing
## the same order must not churn the figure meshes.
func equip_weapon(type_id: int) -> bool:
	if not can_equip_weapon(type_id):
		return false
	if type_id == weapon_type_id:
		return true
	var w: Weapon = LoadoutRegistry.weapon(type_id)
	weapon_type_id = type_id
	attack_range = w.reach_wu
	if not _sim_soldier_weapon_id.is_empty():
		_sim_soldier_weapon_id.fill(type_id)
	# BOTH silhouettes carry the held weapon: the figure meshes pick the shaft glyph and its
	# rest-pose cant for the shafted types, and the flat mark meshes pick their own outline
	# from the same _foot_kind() call. Both are built once at setup, so a switch has to
	# rebuild both or the man keeps brandishing the weapon he just put away at whichever
	# zoom the rebuild missed -- and mark LOD is the DEFAULT, so missing it there is the
	# common case rather than the rare one. Null meshes mean the renderer was never set up
	# (a bare Unit.new() in a test), and _setup_flock_renderer builds them from the new type
	# when it runs.
	var mark_r: float = CAV_MARK_RADIUS if is_cavalry else MARK_RADIUS
	if _mark_body_mesh != null:
		_build_mark_meshes(mark_r)
	if _figure_body_mesh != null:
		_build_figure_meshes(mark_r)
	# Rebuilding the mesh resources is not enough on its own: the MultiMeshes hold their
	# own reference to whichever pair they were last handed, and _apply_lod_meshes is
	# normally reached only when the LOD level or the facing side FLIPS -- neither of
	# which a weapon switch does. Without this re-application the block keeps drawing the
	# old silhouette until the camera happens to cross a zoom threshold, and at mark LOD
	# nothing re-hands it at all: that branch would go on handing back the stale pair.
	if _mm_body != null:
		_apply_lod_meshes()
	return true


## Arm the attack cooldown for the swing about to land, picking the interval that
## matches the unit's stance: PIN_DOWN swings on PIN_DOWN_ATTACK_INTERVAL, bounded
## below by baseline_interval so a slow profile like the pilum never fires faster
## while pinning down, and opens its own exposure window.
## Every other stance uses the normal baseline (melee_attack_interval() or
## missile_interval). Called right before UnitCombat.strike() or shoot().
func _start_attack_cd(baseline_interval: float) -> void:
	if order_mode == ORDER_PIN_DOWN:
		_attack_cd = maxf(PIN_DOWN_ATTACK_INTERVAL, baseline_interval)
		_pin_down_exposure_cd = PIN_DOWN_EXPOSURE_DURATION
	else:
		_attack_cd = baseline_interval


## Whether `enemy` is a valid target for a not-yet-engaged per-unit decision: true
## unconditionally when there is no owning battle to ask (a bare unit built outside a battle
## scene, or an owner that predates ai_team_perceives -- both treated as "no gate", matching
## the historical unfogged behaviour) or when the owning battle itself is unfogged (its own
## ai_team_perceives already returns true for that case); otherwise delegates to the owning
## Battle's ai_team_perceives(team, enemy) -- the SAME Perception-based test Battle.
## _ai_perceptible_units uses for the command-level AI (General/Subcommander/UnitLeader), so
## none of this function's own callers can see an enemy the command layer itself couldn't.
## Duck-typed via has_method rather than a static Battle type -- see _owning_battle's own
## doc comment for why Unit.gd cannot safely preload Battle.gd.
##
## THE authoritative list of the branches this gates (Battle.ai_team_perceives' own doc
## comment points back here rather than duplicating it, to avoid the two drifting apart the
## way this comment itself once did when it named only one caller). Each branch below
## applies it either as a direct call or by handing it -- or fresh_pick_allowed, which wraps
## it with a melee-contact exemption -- to a UnitTargeting ranking function as the
## `predicate` that filters fresh candidates BEFORE ranking. No count is kept here: counts
## in this list went stale twice, so derive the sites with
## `grep -n "_enemy_is_perceived\|fresh_pick_allowed" scripts/*.gd`. UnitRelief.begin and
## FarTierCombat.engaged_target reach this gate externally -- see fresh_pick_allowed's own
## doc comment, right after this function:
## - _think()'s ranged-fire-at-standoff branch (loose a volley at a not-yet-melee target).
##   Runs for BOTH teams -- not AI-exclusive.
## - _think()'s auto-advance-on-detect fallback (march on a merely-detected target).
##   The ONE AI-exclusive branch here: gated on auto_advance_on_detect, which is false for a
##   player-commanded unit (it always holds formation and waits for an order instead).
## - _think()'s ORDER_SKIRMISH kite branch (a ranged unit backing off from a not-yet-melee
##   threat within skirmish_kite_distance, ~5 m). Runs for BOTH teams; not melee contact, so
##   not exempt the way the melee branch below is, even at that short a standoff.
## - _think()'s ORDER_SWEEP_ROUTERS acquisition, both call sites (the routing-enemy pick and
##   its current_target() fallback) -- gates the COMMIT to target_enemy, not just a later
##   read of it, so a fresh unperceived pick can't silently pass as an already-gated
##   commitment once it lands in target_enemy.
## - _think()'s ORDER_ROLL_THE_LINE acquisition: the fresh pick is filtered by the ranking
##   predicate, for the same reason as SWEEP_ROUTERS just above. An already-committed live
##   target_enemy is returned unfiltered and KEPT after perception of it lapses -- the same
##   disclosed exception as the chase branch's committed half below.
## - _start_promoted_attack's target_enemy commit (a just-promoted, unresolved ATTACK order
##   resolving to whatever current_target() returns) -- reachable from _think() via
##   retire_current_order(). Passes fresh_pick_allowed as the ranking predicate (own doc
##   comment, right after _enemy_is_perceived below): exempt when the candidate is already in
##   MELEE CONTACT (the intended "advance until contact" case this promotion exists for);
##   gated otherwise.
## - _think()'s chase-an-explicit-attack-order branch's OWN `chasing` half (see below --
##   this one call expression covers only the auto-acquired-quarry case, not the
##   already-committed-target_enemy case, which stays the disclosed exception it always was).
## - _support_tick's ranged-fire branch (a SUPPORT-stance unit firing on its ward's threat).
##   Runs for BOTH teams -- SUPPORT is a player-selectable order stance (HUD), not AI-only.
## - _support_tick's chase branch (closing on that threat to melee). Runs for BOTH teams, same
##   reason as its sibling ranged-fire branch above.
## - _target_routing(), the pace ladder's test for a routed quarry (_move_to, reached from
##   _think()): a horse canters after a routing quarry only once its own side perceives it.
##   Like the ranged-fire branches, and unlike the acquisition commits above, this gates a
##   COMMITTED target_enemy too, so the chase branch's committed-target exemption below does
##   not reach it: the horse still closes on the committed target, but its pace does not shift
##   from the trot to the canter on the tick an unseen quarry breaks. Runs for BOTH teams.
## - RunnerAhead.mark, for the same reason: the leader of a troop rides on after a runner
##   (leader_rides_on) only once his side has seen the quarry break. Runs for BOTH teams.
## - _think()'s under-fire scan, called on each enemy SHOOTER as u._enemy_is_perceived(self)
##   rather than on this unit: a shooter whose own side does not perceive this unit is not
##   counted as firing on it, mirroring the ranged-fire branches above, so a volley fog
##   withholds can't still jog this unit on AUTO or erode its morale. Runs for BOTH teams.
## Every branch above except auto-advance-on-detect runs for BOTH teams -- a deliberate
## symmetric design choice made during review, not an oversight carried over from an
## AI-only first pass: a player unit that could snipe or chase past its own player's fogged
## screen would itself be a fog-breaking exploit, and one shared rule is simpler than
## special-casing which side asked. See docs/fog-of-war-design.md's "What the AI can see"
## update for the fuller rationale.
## Deliberately NOT a caller: every MELEE-CONTACT combat resolution branch in this file
## (soldier-level combat already in melee stays unfogged, per docs/fog-of-war-design.md).
## This is narrower than "in weapon range" -- missile fire at standoff (the ranged-fire
## branches above) is itself gated even though the target is already within the shooter's
## own missile_range, precisely because it is not yet in melee contact.
##
## Also deliberately not a caller, for a related but distinct reason -- proximity rather than
## a targeting commit: _can_rally's broken-contact check (whether a man of a non-routing enemy
## stands in reach of one of its men, or, for a pair with no men to read, within
## RALLY_CONTACT_RADIUS or in frontal or side melee contact) decides only whether a routed unit
## rallies or shatters; there is no target_enemy assignment downstream of it at all. Its
## menless fallback is not a genuine melee-contact-distance check the way the combat-resolution
## exemption above is (RALLY_CONTACT_RADIUS is a fixed proximity radius, not attack_range + both
## radii): at 8 m it sits close in scale to DETECTION_RANGE (9.5 m), not to an actual melee
## contact distance -- exempt nonetheless, since rallying asks whether the fight is still
## physically pressing, not whether to engage a not-yet-perceived target.
##
## Also deliberately not a caller, but for a different reason -- a disclosed exception, not
## an in-scope combat-resolution branch: _think()'s chase-an-explicit-attack-order branch's
## `target_enemy != null` half closes on a target's CURRENT position every tick once that
## target has already been committed to, with no re-check of whether it is still perceived.
## That commitment WAS made through a perception-gated decision at the time (an explicit
## attack order, player- or AI-issued, or SWEEP_ROUTERS/ROLL_THE_LINE's own now-gated
## fresh-pick commits above); this half just doesn't re-verify it every tick afterward. See
## that branch's own comment for why (a genuine design question about whether an order
## should self-cancel on lost perception, not an oversight). The branch's OTHER half
## (`chasing and ...`) has no such prior commitment behind it and IS a caller -- see the
## list above.
##
## Sweep any NEW not-yet-engaged targeting decision added to this file against this same
## list -- and add it here -- rather than assuming _enemy_is_perceived's existence alone
## covers it.
##
## Every fresh-pick site above ranks its candidate through UnitTargeting's own `predicate`
## parameter (nearest_enemy/nearest_enemy_to/nearest_routing_enemy/roll_the_line_target/
## current_target all take one, forwarded to nearest_enemy_to's candidate loop -- see its
## own doc comment), passing either this function or fresh_pick_allowed as the predicate to
## match whichever exemption that site's own post-selection gate already granted. This is
## NOT the same as ranking unfiltered and rejecting the winner afterward: a closer candidate
## the gate would reject (out of contact, unperceived) must not be able to shadow a farther
## candidate it would have accepted out of consideration entirely, which a purely post-hoc
## gate cannot prevent -- if the nearest-of-any pick is rejected, a post-hoc gate has nothing
## left to fall back to, and the fresh acquisition comes up empty even though a farther,
## engageable candidate was sitting right there. Every post-selection gate in this file's own
## list above is KEPT regardless (most still catch a genuinely different case -- an
## ALREADY-committed target_enemy, returned by current_target/roll_the_line_target without
## ever consulting the predicate, whose perception can still lapse tick to tick after
## commitment); only _start_promoted_attack's and UnitRelief.begin's own post-selection
## fresh_pick_allowed re-checks were removable, because both sites confirm target_enemy is
## null immediately beforehand, so their fallback pick can only ever take the
## predicate-filtered path, never the already-committed one.
##
## Three callers live OUTSIDE this file:
## - FarTierCombat.engaged_target (scripts/FarTierCombat.gd) calls this externally
##   (u._enemy_is_perceived(target)), matching the near tier's OWN melee-vs-ranged split
##   rather than the chase branch's committed-vs-fresh one: a MELEE engagement is
##   unconditionally exempt (committed or fresh alike, same as the melee branch above), but
##   a RANGED/standoff exchange re-checks every tick regardless of commitment (same as the
##   ranged-fire branch above) -- see that function's own doc comment.
## - UnitRelief.begin (scripts/UnitRelief.gd) calls this externally via
##   u.fresh_pick_allowed(candidate) -- the same helper _start_promoted_attack uses, so the
##   two sites share one melee-contact/perception test rather than each carrying its own copy
##   -- to gate the FRESH fallback pick a relieving unit takes over when the tired unit it's
##   relieving has target_enemy == null (e.g. HOLD/BRACE standoff fire with no committed
##   target): the fallback is UnitTargeting.nearest_enemy, a bare, unfogged detection_range
##   scan, so it needs the same gate as every other fresh pick in this list. tired's OWN
##   target_enemy, when non-null, is taken over WITHOUT re-gating -- it was set one of three
##   ways: an explicit order, one of this file's own now-gated fresh-pick commits (both
##   perception-gated at the time), or _think()'s melee-contact branch (target_enemy = enemy,
##   set when in contact outside HOLD/MARCH_TO_CONTACT/BRACE), which is deliberately NOT a
##   caller of this function: contact-exempt rather than perception-gated, benign because
##   melee contact means the enemy's front rank is within weapon reach of this unit's, however
##   far apart two deep blocks' centres stand. Same already-committed
##   exemption the chase branch's target_enemy != null half relies on. See UnitRelief.begin's
##   own doc comment.
## - OrderGuards.enemy_in_range (scripts/OrderGuards.gd), which backs
##   Order.Guard.ENEMY_IN_RANGE, passes u.fresh_pick_allowed as nearest_enemy_to's ranking
##   predicate: a queued order's "enemy in range" wait condition counts only an enemy its
##   side perceives or one already in melee contact. It commits no target_enemy -- it decides
##   when a queued order advances -- but firing on a hidden enemy would leak that enemy's
##   position through the order's timing, the same leak a fresh targeting pick would.
##
## One more site reaches the SAME ai_team_perceives test directly rather than through this
## wrapper, because it already lives inside Battle.gd: Battle._apply_order_cmd's own
## DISTRIBUTED-attack candidate-pool scan. A distributed group ATTACK order pre-sorts every
## live enemy by proximity to the clicked/resolved target_unit and hands each OTHER ordered
## unit its own slot from that list -- a fresh pick at the group command layer, gated the same
## way every per-unit fresh pick above is. target_unit itself is exempt (visible by
## construction -- a player click SelectionManager already filtered to a visible enemy, or an
## AI decision that resolved it through perception), the same already-committed-target
## exemption every site in this list relies on. See that branch's own comment in Battle.gd.
func _enemy_is_perceived(enemy: Unit) -> bool:
	if _owning_battle == null or not _owning_battle.has_method("ai_team_perceives"):
		return true
	return _owning_battle.ai_team_perceives(team, enemy)


## Whether a not-yet-committed `candidate` may be assigned to target_enemy right now: true
## when it is already in melee contact with this unit (the "advance until contact" case is
## meant to land on its target the instant contact is made, so contact itself always
## clears the gate -- matching the melee invariant everywhere else), or when this unit's
## own side actually perceives it (_enemy_is_perceived). Factored out so
## _start_promoted_attack (below), UnitRelief.begin (scripts/UnitRelief.gd, called
## externally as u.fresh_pick_allowed(candidate)) and OrderGuards.enemy_in_range (passed as a
## ranking predicate) share one test rather than each carrying its own copy of the
## melee-contact-distance math. See _enemy_is_perceived's own doc comment (the authoritative
## caller list) for how each of those three sites fits in.
func fresh_pick_allowed(candidate: Unit) -> bool:
	var contact_dist: float = UnitTargeting.melee_contact_distance(attack_range, RADIUS, candidate)
	var in_contact: bool = in_melee_contact(candidate, contact_dist,
			position.distance_squared_to(candidate.position),
			UnitTargeting.melee_contact_attacker_radius(RADIUS, candidate))
	return in_contact or _enemy_is_perceived(candidate)


## Recompute _in_enemy_contact from scratch: true while one of this unit's men stood in reach of a
## foe man as the units began to act (ManContact.mark: a foe within the longer of the two men's
## weapon reach, or touching), routed or formed, this unit routing or not. Run
## every tick by _think() and, for a router (which never runs _think), by the rout branch of
## _physics_process -- contact is a
## physical fact, so a unit whose men are still pressed against an enemy's keeps colliding with
## it, and one whose men have all got clear stops, wherever the two regiments' centres stand.
##
## A pair where either side has no men (a far-tier block), and every pair on a frame the marks were
## not filled (reads_men_this_frame), is measured between the regiments instead: the pair's melee
## contact range plus MeleeFrontLine.contact_extension.
## TODO(#1996): a routing unit is held in contact by one man of a foe regiment that is not routing,
## standing in reach of one of its men, by the regiment's state rather than by what he does.
func _refresh_enemy_contact() -> void:
	_in_enemy_contact = reads_men_this_frame() \
			and _men_in_reach(ManContact.ROUTED_IN_REACH | ManContact.HELD)
	if _in_enemy_contact:
		return
	var contact_candidates: Array = get_tree().get_nodes_in_group("units")
	contact_candidates.append_array(get_tree().get_nodes_in_group("routers"))
	# The regiment-scale contact broadphase: every pair this scan measures between the regiments,
	# whether or not the early break below cuts it short (counted at the break, not the loop bound).
	var contact_checks: int = 0
	for u in contact_candidates:
		if u is Unit and u.team != team and u.state != State.DEAD and _no_men_between(u):
			contact_checks += 1
			var c_dist: float = maxf(attack_range, u.attack_range) + RADIUS + u.RADIUS
			var dist_sq: float = position.distance_squared_to(u.position)
			if not MeleeFrontLine.within_contact(self, u, c_dist, dist_sq):
				continue
			_in_enemy_contact = true
			break
	SimOps.add(SimOps.REGIMENT_CHECK, contact_checks)


## Whether one of this unit's men was marked with one of `bits` (ManContact.ROUTED_IN_REACH,
## ManContact.HELD) as the units began to act this tick.
func _men_in_reach(bits: int) -> bool:
	for v in _sim_in_reach:
		if v & bits:
			return true
	return false


## Whether a man of this unit and a man of `other` stood within the longer of their two weapons'
## reach of each other, or touched, as the units began to act this tick (_met, either way round),
## read off the marks ManContact.mark filled this frame only: the same answer whichever of the two
## acts first, and no third unit's men decide it.
func _men_meet(other: Unit) -> bool:
	if not reads_men_this_frame() or not other.reads_men_this_frame():
		return false
	return _met.has(other.get_instance_id()) or other._met.has(get_instance_id())


## Whether a man of this unit and a man of `other` stand body to body (_touched, either way round),
## read off the marks ManContact.mark filled this frame only, false when either unit has none.
func _men_touch(other: Unit) -> bool:
	if not reads_men_this_frame() or not other.reads_men_this_frame():
		return false
	return _touched.has(other.get_instance_id()) or other._touched.has(get_instance_id())


## Whether this unit is in melee contact with `other` for the decision to fight it: for two formed
## units that both have men to read (_no_men_between), exactly when one of its men and one of
## other's stood in reach of each other as the units began to act (_men_meet), wherever the two
## regiments' centres stand. A pair with a routing side (_contact_routed, as the units began to act)
## keeps the pursuit's range: a pursuer whose foe runs goes on running after the runners rather than
## standing to fight the first of them within reach while the rest get away, though the contact
## flag (_refresh_enemy_contact) still reads such a pair's men. So does a pair with no
## men to read: the regiments within `base` plus MeleeFrontLine.contact_extension (`dist_sq` their
## squared distance, `ra` this unit's radius in that extension).
func in_melee_contact(other: Unit, base: float, dist_sq: float, ra: float = RADIUS) -> bool:
	if _reads_pair_off_men(other):
		return _men_meet(other)
	return MeleeFrontLine.within_contact(self, other, base, dist_sq, ra)


## Whether this unit and `other` were both formed as the units began to act and a man of one stood
## in reach of a man of the other (_men_meet).
func meets_formed_men(other: Unit) -> bool:
	return _reads_pair_off_men(other) and _men_meet(other)


## Whether in_melee_contact reads this unit's contact with `other` off the men: both formed as the
## units began to act (_contact_routed), and both with men to read (_no_men_between).
func _reads_pair_off_men(other: Unit) -> bool:
	return not _no_men_between(other) and not _contact_routed and not other._contact_routed


## Whether this unit's men and `other`'s are in contact, routing or not: for a pair with men to
## read, exactly when one of its men and one of other's stood within the longer of their reaches
## of each other as the units began to act, on either side's marks (_men_meet), wherever the two
## regiments' centres stand. A runner who only runs counts here, as he stands in reach, though he
## sets no mark on the pursuer's own men and so leaves its contact flag (_refresh_enemy_contact)
## unset; for a pair with no men to read (_no_men_between),
## the regiments within `base` plus MeleeFrontLine.contact_extension (`dist_sq` their squared
## distance, `ra` this unit's radius in that extension). Unlike in_melee_contact, a routing pair is
## read off the men too: this asks whether the men touch or reach, not whether to stand and fight.
func in_physical_contact(other: Unit, base: float, dist_sq: float, ra: float = RADIUS) -> bool:
	if not _no_men_between(other):
		return _men_meet(other)
	return MeleeFrontLine.within_contact(self, other, base, dist_sq, ra)


## Whether ManContact.mark filled this unit's reach marks on this physics frame, so they may be
## read. Battle runs the marks every tick before the AI and any unit acts; on any other frame (the
## unit came on the field after the marks, or a test that did not mark), and while an order is
## applied (ManContact.applying_order), every pair is measured between the regiments, and none is
## read out of contact by a stale mark.
func reads_men_this_frame() -> bool:
	return not ManContact.applying_order and _in_reach_frame == Engine.get_physics_frames()


## Whether this unit or `other` has no men to read contact off (a far-tier block, one whose bodies
## are not yet laid, or one whose reach marks were not filled this frame: reads_men_this_frame), so
## the pair is measured between the regiments instead.
func _no_men_between(other: Unit) -> bool:
	return tier == FormationTier.FAR or _sim_soldier_pos.is_empty() \
			or other.tier == FormationTier.FAR or other._sim_soldier_pos.is_empty() \
			or not reads_men_this_frame() or not other.reads_men_this_frame()


## Decide what to do this frame: fight if in contact, otherwise move.
func _think(delta: float) -> void:
	# Physical contact with any live-or-routing enemy regiment, regardless of order_mode/state -- see
	# _in_enemy_contact's own doc comment. Computed first, before every other branch in
	# this function (including the order-response-delay/reform/turn/wheel early returns
	# below), so it's always fresh on every tick regardless of which branch a unit takes --
	# unlike _under_fire further down, which only needs to be fresh for the branches that
	# actually read it.
	SimOps.bump(SimOps.UNIT_THINK)
	_quarry = null
	_loosing = false
	_refresh_enemy_contact()

	_update_current_order()
	if not has_move_target and not FordPassage.chasing_over(self):
		GapPassage.tend_clear(self)
	# A cycle charge's pull-back is from the men of the foe struck: with him dead or gone it is
	# over, on every tick, before any hold below can keep it for a foe met later. A pull-back with
	# no foe taken yet (-1, as an older snapshot leaves it) is left for the loop to adopt its foe.
	if _cycle_recharging and _cycle_foe_uid != -1 and _live_foe_by_uid(_cycle_foe_uid) == null:
		_forget_cycle_charge()
	# Order-response delay: tick down on every frame. Non-fighting units are frozen
	# until the timer expires; fighting units are not gated — they keep executing
	# _think() normally, so a disengage or retarget order issued mid-combat takes
	# effect on the same frame, not after the delay. When the timer hits 0 this
	# tick, fall through so motion starts immediately rather than waiting an
	# extra frame.
	if _order_response_timer > 0.0:
		_order_response_timer = maxf(0.0, _order_response_timer - delta)
		# Also drain the reform hold's own timer concurrently so both run in parallel; the
		# effective delay before the march is max(order_response_delay, REFORM_DURATION).
		# Guard on the order timer still being positive: if it expires this very frame
		# (just hit 0 above), fall through so the reform block below ticks it once —
		# not twice.
		if _reform_holding() and _order_response_timer > 0.0 and not DealUnderWay.waited_for(self):
			var response_reform_leaf: Order = active_leaf()
			response_reform_leaf.reform_timer = maxf(0.0, response_reform_leaf.reform_timer - delta)
		if _order_response_timer > 0.0 and state != State.FIGHTING:
			return

	# Reform phase: unit holds position after the order-response delay expires until
	# the active leaf's own reform timer runs out, then commits the pending move. A fighting
	# unit skips the hold and commits immediately so combat orders are never gated by a
	# reform pause. A post-about-face reform (reform_until_settled) instead commits as soon
	# as every body stands on its re-squared slot -- its timer is only the safety timeout.
	# A foe who comes up while it holds is fought first: the hold waits (MetWhileForming).
	if _reform_holding() and not MetWhileForming.fights(self):
		if state == State.FIGHTING or MetWhileForming.leaves(self):
			_commit_pending_reform()
		else:
			var reform_leaf: Order = active_leaf()
			if not DealUnderWay.waited_for(self):   # the timeout is for the walk to their places
				reform_leaf.reform_timer = maxf(0.0, reform_leaf.reform_timer - delta)
			# Men with the walk of a re-form ahead settle as a re-form does, whatever the hold was for.
			var settled: float = REFORM_SETTLE_EPS_RESHAPE if OnHisWay.straight_in(self) \
					else reform_leaf.reform_settle_eps
			if reform_leaf.reform_until_settled and _reform_bodies_settled(settled):
				reform_leaf.reform_timer = 0.0   # ranks formed: no need to run out the timeout
			if reform_leaf.reform_timer > 0.0:
				state = State.IDLE
				# Use the hold to centre-pivot in place toward the pending destination, so
				# the ranks are already coming onto their heading before the first step. A
				# form-up instead SNAPS to its COMMANDED facing (deploy_facing) on the very
				# first hold tick -- not a gradual pivot like a plain move's -- because a
				# form-up ALSO reshapes the frontage (Battle._apply_order_cmd's set_frontage,
				# applied synchronously at order time): soldier_world_slots' grid depends on
				# BOTH facing and frontage, so gradually rotating facing while the frontage is
				# already fixed at its new shape makes the bodies chase a target that's
				# simultaneously resizing AND rotating every tick -- a visible swirl. Past
				# FACING_SNAP_ABSORB_THRESHOLD _face_dir's _formation_angle absorption means the
				# snap itself is invisible (bodies don't jump; only the facing/grid-angle
				# bookkeeping changes); a smaller snap here does turn the grid in one tick, on
				# top of the reshape the men are already walking to. A plain side-step or
				# back-step sets ordered_facing (to its OWN current facing) with no
				# deploy_facing, so it still holds and skips this branch, unchanged. So does a march
				# told to keep its front (march_front).
				if deploy_facing != Vector2.ZERO:
					_face_dir(deploy_facing)
				elif ordered_facing == Vector2.ZERO and march_front == Vector2.ZERO \
						and not DealUnderWay.waited_for(self) \
						and not GuideWay.wheel_to_come(self):   # nor turns its places under men standing fast
					var reform_dir: Vector2 = reform_leaf.target_pos - position
					if disciplined and not _is_move_order_in_haste():
						# Corner-man pacing, exactly as the marching pivot
						# (_move_to's pivot_as_formation): the hold's pivot rotates
						# the slot grid rigidly about the block's centre, and raw
						# TURN_RATE sweeps a wide block's flank slots several times
						# faster than any body can run -- the men scramble after
						# their slots and the block compresses into a blob before
						# the march has even begun. The marching pivot additionally
						# derates (see _formed_turn_gait_frac) because march velocity
						# compounds with slot rotation. The stationary hold has no
						# forward march compounding the corner slot's speed, so leaving
						# it un-derated at raw jog_speed footspeed preserves prompt
						# pre-march alignment.
						_rotate_facing_toward(reform_dir, delta,
								UnitManeuver.wheel_gait_rate(TURN_RATE, jog_speed, _pivot_arm()))
					else:
						_reface(reform_dir)
				return
			_commit_pending_reform()

	# In-place order turns (a rear MOVE's about-face phase, the standalone about-face /
	# quarter-turn drills): every soldier turns where they stand, the block does not advance
	# or pivot as a body. The turn state lives on the active leaf (current_order itself for
	# a standalone drill; a rear-move/lateral-pivot composite's own turn child otherwise).
	# Cancelled by engaging in combat or by a march starting under the order (defensive: a
	# waypoint append now queues BEHIND the turning order rather than pre-empting it, so has_move_target
	# stays false through the turn -- if a stray march does start, the partial rotation is
	# preserved by the settle fold). On arrival (or an interrupt) the settle folds the
	# turned angle into _formation_angle so the re-engaged arrival sees ~zero error and
	# every man holds his OWN slot.
	if is_order_turning():
		if state == State.FIGHTING or has_move_target:
			# Fold the partial turn so the bodies don't surge, and retire the maneuver --
			# a rear march parked on the order dies with it.
			_settle_order_turn()
			retire_current_order()
		else:
			if _advance_turn(active_leaf().turn_target, delta):
				_settle_order_turn()
				_finish_order_turn()
			state = State.IDLE
			return

	# Wheel (circumductio): the block swings about a fixed flank file. facing rotates and the
	# regiment centre slides along an arc so the hinge holds; _advance_wheel rigidly rotates the
	# centre and every body about the hinge, with the arrival frozen (as for the in-place
	# turns) so it doesn't fight the rotation. An interrupt by combat or a move order just
	# drops the wheel where it is — the partial swing is already a valid formation state
	# (position and facing are consistent), so no settle step is needed.
	if is_wheeling():
		if state == State.FIGHTING or has_move_target:
			active_leaf().turn_target = Vector2.ZERO
			retire_current_order()
		else:
			# Capture the leaf BEFORE advancing: on the tick the wheel finishes, _advance_wheel
			# (via _finish_wheel) moves the tree cursor onto the march leaf, so active_leaf()
			# afterward no longer names the wheel that actually ran this tick.
			var wheeling_leaf: Order = active_leaf()
			if ClearToWheel.held(self) or _advance_wheel(delta):
				_finish_wheel()
			# A standing wheel is a drill -- the block doesn't advance as a march, so it reads
			# IDLE, same as before this maneuver existed. A MOVING wheel keeps advancing the
			# whole time (that's the entire point), so _advance_moving_wheel already set
			# state = MOVING itself this tick -- don't stomp it back to IDLE here.
			if not wheeling_leaf.is_moving_wheel:
				state = State.IDLE
			return

	# Under-fire detection for AUTO pace and suppression morale (docs/longer-range-missile-design.md, phase 3):
	# true when any alive enemy ranged unit with ammunition has this unit inside ITS OWN missile range
	# and that shooter's own side perceives this unit -- the same u._enemy_is_perceived gate the
	# shooter's fire decision passes (see the ranged branch below), so a volley fog withholds can't
	# still jog this unit or erode its morale. With fog off the gate is unconditionally true.
	# _under_fire_can_reply is true only when under fire AND this unit has ranged capability, ammo,
	# and sufficient reach to reply to every enemy threatening it.
	# Must run before the ORDER_SUPPORT early return so _support_tick's _move_to
	# calls see the correct value.
	_under_fire = false
	_under_fire_can_reply = false
	var had_threat: bool = false
	var cannot_reply: bool = false
	for u in get_tree().get_nodes_in_group("units"):
		if u is Unit and u.team != team and u.is_ranged and u.has_missile_ammo() \
				and u.state != State.DEAD and u.state != State.ROUTING:
			if u._enemy_is_perceived(self) and MissileReach.within(u, self, u.missile_range):
				had_threat = true
				var can_reply_to_u: bool = is_ranged and has_missile_ammo() \
						and MissileReach.within(self, u, missile_range)
				if not can_reply_to_u:
					cannot_reply = true
	if had_threat:
		_under_fire = true
		_under_fire_can_reply = not cannot_reply

	# Support stance: guard a friendly ward — engage threats near it, else
	# shadow it. Handled up front so it overrides the normal target/move logic. If
	# the ward is gone (dead, routed, or cleared) the order is spent, so drop it and
	# fall through to NORMAL auto-behaviour.
	if order_mode == ORDER_SUPPORT:
		if UnitTargeting.support_valid(self):
			_support_tick(delta)
			return
		support_target = null
		order_mode = 0   # ward gone: revert to NORMAL

	# Sweep routers: prioritize routing enemies over still-fighting units. A router in
	# range always wins (forces the switch, even off an already-committed target). With
	# none in range, fall back through current_target() -- which keeps an already-live
	# target rather than re-scanning for the nearest -- so a newly-closer non-routing
	# enemy doesn't yank the sweeper off a target it's already engaging. (This mirrors
	# every other order mode's persistence, but unlike them, SWEEP_ROUTERS still commits
	# the result to target_enemy so a state inspection sees the acquired target the same
	# way it would mid-router-chase.) That commit is gated by the same "not disengaging"
	# check the combat branches below use: a plain move order clears target_enemy to null
	# and sets has_move_target to signal disengage, and committing an auto-acquired target
	# here unconditionally would silently override that signal one tick early, re-engaging
	# a fight the player just tried to break off from.
	# Also gated by _enemy_is_perceived: both UnitTargeting.nearest_routing_enemy and
	# current_target's own fresh-pick fallback are bare, unfogged detection_range scans --
	# without this, SWEEP_ROUTERS could commit target_enemy to a fresh, unsighted router,
	# which would then silently pass the chase branch's own "target_enemy != null" exemption
	# below as if it had been a genuinely perception-gated commitment. Passed to BOTH calls
	# as a RANKING predicate (not just applied after the pick): without it, a closer router
	# (or closer fallback candidate) this gate would reject wins the nearest-of-any ranking
	# and blocks a farther, perceived one from ever being considered -- the "closer hidden
	# enemy shadows a farther perceived one" fog-of-war gap UnitTargeting.nearest_enemy_to's
	# own `predicate` parameter closes (see its doc comment). Neither call passes
	# fresh_pick_allowed here (unlike the general current_target() call further below): a
	# router or a swept fallback candidate is not itself melee-contact-exempt at this commit
	# point, matching this branch's own strict _enemy_is_perceived re-check that follows each
	# pick.
	if order_mode == ORDER_SWEEP_ROUTERS:
		var routing_enemy: Unit = \
			UnitTargeting.nearest_routing_enemy(self, Callable(self, "_enemy_is_perceived"))
		if routing_enemy != null and _enemy_is_perceived(routing_enemy):
			target_enemy = routing_enemy
		elif target_enemy != null or not has_move_target:
			var swept: Unit = UnitTargeting.current_target(self, Callable(self, "_enemy_is_perceived"))
			if _enemy_is_perceived(swept):
				target_enemy = swept

	# Roll the line: a beaten (dead or routed) foe no longer holds this unit's attention --
	# it moves straight on to the next-closest enemy still actually fighting, instead of
	# either idling once the kill lands or grinding out a chase against a target that's
	# already broken (current_target's ordinary chase-to-destroy behaviour). Persist the
	# fresh pick to target_enemy itself (unlike current_target, which leaves that write to
	# an explicit order) -- ROLL_THE_LINE's whole point is to keep committing to a new foe
	# with no fresh player/AI order behind it, so the not-yet-in-contact chase branch below
	# (which reads the target_enemy field, not this local) needs it set too.
	# Also gated by _enemy_is_perceived, for the same reason as SWEEP_ROUTERS just above:
	# roll_the_line_target's own fresh-pick fallback is a bare, unfogged scan, and this
	# branch persists its result to target_enemy, which would otherwise silently pass the
	# chase branch's "already committed" exemption with no perception check ever having run.
	# Passed to roll_the_line_target as a RANKING predicate for the same reason as
	# SWEEP_ROUTERS just above: a closer unperceived enemy must not be able to shadow a
	# farther perceived one out of consideration during ranking itself. That predicate
	# already filters every fresh pick, so there is no second check here: the only other
	# thing roll_the_line_target returns is an already-live, non-routing committed
	# target_enemy (unfiltered -- see its own doc comment), and a committed target is kept
	# after perception of it lapses, the same disclosed exception the chase branch below
	# makes for its committed half.
	var enemy: Unit
	if order_mode == ORDER_ROLL_THE_LINE:
		enemy = UnitTargeting.roll_the_line_target(self, Callable(self, "_enemy_is_perceived"))
		target_enemy = enemy
	else:
		enemy = UnitTargeting.current_target(self, Callable(self, "fresh_pick_allowed"))
	_quarry = enemy
	# Cycle charge: a melee unit lands a charge, then peels back to a standoff and re-charges,
	# rather than grinding in a spent-bonus melee. Ranged units and a plain disengage move order
	# fall through to the normal paths. This gate owns the loop's life: on a tick that reaches it
	# with the loop not applying (no foe, another stance, a ranged unit, a march off the foe) the
	# pull-back, its way back and the foe held are forgotten, before anything below moves the unit,
	# so nothing of them carries to a later foe or order. A tick that returns before reaching it (an
	# order's response beat or reform hold, an order's turn or wheel, a support tick) holds the loop
	# as it stands, as it holds the rest of the unit, save a pull-back from a foe now dead or gone,
	# which the top of _think ends first.
	var cycle_charging: bool = enemy != null and not is_ranged \
			and order_mode == ORDER_CYCLE_CHARGE and (target_enemy != null or not has_move_target)
	if not cycle_charging:
		_forget_cycle_charge()
	if enemy != null:
		var dist_sq: float = position.distance_squared_to(enemy.position)
		# Melee contact is read off the men while both sides are formed and have men to read
		# (in_melee_contact): a man of each within the longer of their two weapons' reach of the
		# other, wherever the two regiments' centres stand, so a deep block whose front ranks meet
		# the foe's fights there rather than walking its men through his. A pair with a routing
		# side, or with no men to read, keeps the regiments' range below.
		# Melee contact distance: for two standing lines facing each other, the
		# engagement footprint spans weapon reach plus both formation radii. Against a
		# fleeing target (ROUTING), the pursuer must reach weapon reach against the
		# nearest fleeing bodies (attack_range + enemy.RADIUS) so soldiers can actually
		# strike; outside that reach, the pursuer falls through to the chase branch to
		# keep sprinting at full pace. Two blocks front to front reach further, to their real
		# front ranks, and a block on another's flank or rear to that block's end file or rear
		# rank (MeleeFrontLine.contact_extension); a router's flank or rear is met centre to
		# centre, since the side contact leaves a routing defender out.
		var contact_dist: float = UnitTargeting.melee_contact_distance(attack_range, RADIUS, enemy)
		var in_contact: bool = in_melee_contact(enemy, contact_dist, dist_sq,
				UnitTargeting.melee_contact_attacker_radius(RADIUS, enemy))
		# Chase: relentless pursuit. Everywhere else in this branch gates fighting/closing
		# on "target_enemy != null or not has_move_target" (an explicit attack order, or no
		# move order at all) — that's what lets a plain move order pull a unit off a foe it
		# only auto-acquired. A CHASE unit never takes that out: it keeps re-engaging and
		# re-closing on the SAME enemy regardless of any later move order, so it can't be
		# walked off a fleeing/repositioning target the way a normal unit can.
		var chasing: bool = order_mode == ORDER_CHASE
		# Cycle charge (gated above): handled up front (like skirmish) so it overrides the
		# press-and-grind melee below.
		if cycle_charging:
			if _cycle_charge_tick(enemy, in_contact, delta):
				return
		# Skirmish: a ranged unit kites — if a threat is inside the kite
		# distance it backs off (away from the threat, clamped to the field) rather
		# than standing to fire or being caught in melee; beyond it, it falls through
		# to the normal ranged fire below. Gated by the same "not disengaging" rule
		# as firing, so a plain move order still marches it off instead of kiting.
		# Also gated by _enemy_is_perceived: `enemy` (current_target, above) can be a bare,
		# unfogged detection_range pick, and kite_distance (~5 m) is standoff, not melee
		# contact -- so without this a skirmisher would visibly react to (and thereby
		# reveal) a threat its own side has never sighted, the same class of tell the
		# ranged-fire-at-standoff branch below already closes.
		if is_ranged and order_mode == ORDER_SKIRMISH \
				and (target_enemy != null or not has_move_target) \
				and _enemy_is_perceived(enemy) \
				and MissileReach.within(self, enemy, skirmish_kite_distance):
			var away: Vector2 = position - enemy.position
			if away.length_squared() < 0.000001:
				away = Vector2.UP if team == 0 else Vector2.DOWN   # degenerate: own back edge
			_move_to(UnitTargeting.clamp_to_field(self, position + away.normalized() * skirmish_kite_distance), delta)
			# Only commit to the retreat if it actually moved. If the unit is cornered
			# against the field edge (clamp snapped the target onto its position),
			# fall through to the fire/melee branches so it still shoots instead of
			# standing idle.
			if _moved_last_frame:
				return
		# Ranged units stand and loose volleys at any enemy inside their own missile_range
		# that hasn't closed to melee — they skirmish at distance instead of charging.
		# Gated by the same "not disengaging" rule as melee: a plain move order with
		# no explicit attack target marches them off rather than rooting them to fire.
		# MARCH_TO_CONTACT is the one exception: it widens this same disjunction so an
		# auto-acquired foe (target_enemy still null, not chasing) still stops the unit
		# to fire under a plain move order -- see ORDER_MARCH_TO_CONTACT's own doc comment
		# for why has_move_target is deliberately left untouched (the march resumes on its
		# own once the fight ends).
		# Also gated by _enemy_is_perceived(enemy): `enemy` (current_target/nearest_enemy,
		# above) is a bare detection_range scan with no LOS or fog test, and missile_range
		# can reach past what this unit's own side currently perceives under fog -- without
		# this, an idle unit would loose VISIBLE volleys at (and enter FIGHTING against) a
		# target none of its side has sighted, the same tell Unit._support_tick's own ranged
		# branch closes (see that function's doc comment). Melee-in-contact below is
		# unaffected -- soldier-level combat stays unfogged once bodies are touching. With
		# fog off, _enemy_is_perceived is unconditionally true, so this branch is unchanged
		# from before phase 5; applies uniformly to both teams (a player-controlled ranged
		# unit gets the identical treatment, so it cannot snipe blind past its own player's
		# fog-restricted screen either -- the check is symmetric by construction, not an
		# AI-only carve-out).
		if is_ranged and has_missile_ammo() and not in_contact \
				and (target_enemy != null or not has_move_target or chasing \
					or order_mode == ORDER_MARCH_TO_CONTACT) \
				and _enemy_is_perceived(enemy) and MissileReach.opens_fire(self, enemy):
			state = State.FIGHTING
			# Commit the auto-acquired foe so next tick's current_target() returns it
			# instead of re-running nearest_enemy() from scratch -- see the melee branch's
			# matching commit below for why an unpersisted pick thrashes facing, and why
			# ORDER_HOLD is excluded (the chase branch below has no HOLD guard, since
			# target_enemy previously only went non-null via an explicit order). MARCH_TO_
			# CONTACT is excluded for the identical reason: committing here would let the
			# chase branch below march this unit off after a foe that has broken contact,
			# instead of letting it go and resuming the queued move (see ORDER_MARCH_TO_
			# CONTACT's own doc comment).
			if order_mode != ORDER_HOLD and order_mode != ORDER_MARCH_TO_CONTACT \
					and order_mode != ORDER_BRACE:
				target_enemy = enemy
			# Turn to bear before loosing; a large swing turns in place gradually, a small one
			# at once, and either way the men keep where they stand. Fire is withheld until faced.
			_loosing = true
			if _face_for_action(enemy.position, delta, enemy) and _attack_cd <= 0.0:
				_start_attack_cd(missile_interval)
				UnitCombat.shoot(self, enemy)
			return
		# Fight when in contact, UNLESS the player gave a plain move order with no
		# explicit attack target — that's a disengage command, so march off and let
		# the unit break contact. (Pulling out exposes the rear; the enemy chasing
		# it strikes for the ×2 flank bonus, which is the cost of disengaging.) This
		# is a COMBAT decision only -- state stays MOVING, no strikes exchanged, no
		# combat morale loss -- not a physical one: the soldiers' own bodies still
		# can't walk through an enemy's while marching past (_in_enemy_contact feeds
		# soldier-level contact resolution independently of this state gate). A
		# CHASE unit never takes this disengage: it keeps fighting the same foe.
		# MARCH_TO_CONTACT never disengages from a foe it's already in contact with
		# either -- see ORDER_MARCH_TO_CONTACT's own doc comment for the stop-then-
		# resume mechanism this shares with the "obey a move order" branch below.
		# Nor does a block that waits its turn at a ford, or is at bay by the water: it fights, then marches on.
		var waits: bool = in_contact and target_enemy == null and has_move_target \
				and (FordTurn.stands_by(self, move_target) or RiverCrossing.at_bay(self, move_target))
		if in_contact and (target_enemy != null or not has_move_target or chasing \
				or order_mode == ORDER_MARCH_TO_CONTACT or waits):
			state = State.FIGHTING
			# Commit the auto-acquired foe: current_target() (UnitTargeting.gd) only keeps
			# returning an already-live target_enemy -- it never writes back the nearest_enemy()
			# fallback it resolves when target_enemy is null. Left unpersisted, a unit with no
			# explicit attack order (the common defending case) re-runs a full nearest-enemy scan
			# EVERY tick, and when two-plus enemies are both close (a multi-attacker press), tiny
			# jostles in relative distance flip which one is "nearest" tick to tick. Each flip
			# re-arms _face_for_action's engage-turn toward a new direction, so the whole grid
			# sweeps back and forth at the turn rate instead of settling on one foe -- visible as
			# soldiers "flying" once body coupling is fast enough to track it (see enemy contact
			# physics). Committing here (already gated against the disengage case above) gives
			# next tick's current_target() a live target to keep, so the turn settles.
			#
			# Skip the commit under ORDER_HOLD: the chase branch below (target_enemy != null)
			# has no HOLD guard, because until now target_enemy only ever went non-null via an
			# explicit order, which HOLD is meant to still obey ("HOLD only suppresses chasing a
			# DETECTED foe, not an explicitly-set target" -- .claude/memories/sparta.md). Committing
			# unconditionally here would let this auto-acquired pick pass as if it were that kind
			# of explicit target: the instant the fought enemy leaves contact (retreats, gets
			# knocked back, routs -- current_target() still returns a routing unit), in_contact
			# goes false, this branch stops firing, but target_enemy is still set, so the chase
			# branch marches the HELD unit off its position. Leaving target_enemy unset for HOLD
			# preserves the pre-existing contract at the cost of not fixing its own facing-whipsaw
			# case (an un-squared HOLD unit under a multi-attacker press) -- not a regression,
			# since that combination was never fixed by this change in the first place.
			#
			# Skip it under ORDER_MARCH_TO_CONTACT for the same reason, but for a different
			# consequence: MARCH_TO_CONTACT's whole point is to let a foe that breaks contact
			# go and resume the queued move, rather than following it (unlike CHASE, which
			# deliberately keeps pursuing). Committing target_enemy here would make the chase
			# branch below pursue it anyway the instant contact breaks -- exactly the HOLD
			# failure mode above, just reached via a plain move order instead of a HELD one.
			if order_mode != ORDER_HOLD and order_mode != ORDER_MARCH_TO_CONTACT \
					and order_mode != ORDER_BRACE and not waits:
				target_enemy = enemy
			# Re-face for action: a large swing off the current fronting turns the men in
			# place gradually (they hold their ground) before the line strikes; a small
			# correction snaps and fights now. _face_for_action reports when the front is
			# brought to bear — the strike is withheld until then.
			var faced: bool = _face_for_action(contact_point(enemy), delta, enemy)
			if faced:
				var due: bool = _attack_cd <= 0.0
				if due:
					_start_attack_cd(melee_attack_interval())
				# resolve_soldier_melee (via UnitCombat.strike's engaged branch) already fights
				# every adjacent engaged enemy simultaneously, per soldier -- no round-robin
				# needed to spread damage across a multi-attacker press; see that function's
				# own doc. Each man strikes on his own timer, so the pass runs every tick.
				UnitCombat.strike(self, enemy, due)
			# MULTIPLE_ENGAGE: reflow this regiment's own frontage toward the combined width
			# of every distinct enemy currently pressing it, once there are genuinely 2+ of
			# them in contact -- see _multiple_engage_reflow's own doc for the debounce/
			# hysteresis that keeps this from flapping every tick.
			if order_mode == ORDER_MULTIPLE_ENGAGE:
				_multiple_engage_reflow(_adjacent_engaged_enemy_units())
			if order_mode == ORDER_FLANKING_MANEUVER:
				_flanking_maneuver_reflow(enemy)
			# Press into contact: a committed melee unit keeps advancing onto the enemy
			# while it fights, so the lines close to body contact (separation provides the
			# counterforce, settling them at the engaged-enemy front-rank floor) instead
			# of trading blows at arm's length. A HOLD stance holds its ground and doesn't
			# press; ranged units don't melee-press at all. While still turning in place to
			# bring the front to bear, hold position — the men turn where they stand, so the
			# press waits until the turn fully finishes.
			# The press ends where the bodies meet: once a man of this unit stands body to body with
			# a man of the foe's (_men_touch), the lines are closed and the bodies hold the contact;
			# pressing on would drive the foe's men back however deep its block stands. Not
			# against a routing foe (as in_melee_contact keeps the pursuit's range): a runner
			# brushing one pursuer does not hold the whole pursuit, which presses on after the rest.
			# Whether the foe routs is read as the units began to act (_contact_routed, with the
			# marks), not off his state now, which a unit acting earlier this tick may have changed.
			var foe_routs: bool = enemy._contact_routed if enemy.reads_men_this_frame() \
					else enemy.state == State.ROUTING
			if _engage_turn_target == Vector2.ZERO and not is_ranged \
					and order_mode != ORDER_HOLD and order_mode != ORDER_BRACE \
					and (foe_routs or not _men_touch(enemy)):
				_press_into(contact_point(enemy), delta, foe_routs)
			return
		elif target_enemy != null or (chasing and not in_contact and _enemy_is_perceived(enemy)):
			# Explicit attack order (or a CHASE unit's auto-acquired quarry), not yet in
			# contact: chase past any move target. A flank/rear stance closes on the
			# enemy's side or back instead of head-on, so the strike on arrival lands with
			# the flank/rear bonus.
			# The `target_enemy != null` half is a DISCLOSED, deliberately-not-gated
			# exception to _enemy_is_perceived's own invariant: target_enemy was already
			# set one of three ways -- an explicit attack order (player- or AI-issued) or
			# SWEEP_ROUTERS/ROLL_THE_LINE's own now-gated fresh-pick commits above, both
			# perception-gated at the time, or this same function's own melee-contact branch
			# above (target_enemy = enemy, set when in contact outside HOLD/MARCH_TO_CONTACT/
			# BRACE, on some earlier tick), which is deliberately NOT a caller of
			# _enemy_is_perceived: contact-exempt rather than perception-gated, benign because
			# melee contact means the enemy's front rank is within weapon reach of this unit's,
			# however far apart two deep blocks' centres stand. Either way, this
			# branch then keeps closing on that same target's CURRENT live position every
			# tick with no re-check -- so a unit can keep chasing a target that has since
			# dropped out of its side's own current perception (it slipped behind occluding
			# terrain, or the ally that was granting sight died or moved off). Gating this
			# half naively would also break off a player's own already-issued attack order
			# the moment perception lapses, which is a genuine design question (does a
			# commander recall an order already given, or trust the last position reported?)
			# rather than a bug to silently patch here -- it wants the same last-known-contact
			# memory model this code's own perception layer does not yet have.
			# The `chasing and ...` half has NO such prior gated commitment behind it --
			# ORDER_CHASE alone can reach this branch with target_enemy still null (a purely
			# auto-acquired quarry, from current_target's own bare, unfogged fallback above),
			# so it gets its own _enemy_is_perceived(enemy) check rather than inheriting the
			# exemption the `target_enemy != null` half earned through an actual gated
			# commitment.
			# If the enemy broke contact mid-turn, settle the re-face first — the unit is
			# marching after it now, so the frozen arrival must release (the turn resumes on
			# the next contact when _face_for_action runs again).
			if _engage_turn_target != Vector2.ZERO:
				_settle_engage_turn()
			if order_mode == ORDER_ATTACK_FLANK or order_mode == ORDER_ATTACK_REAR:
				_move_to(UnitTargeting.attack_approach_point(self, enemy), delta, false, true)
			else:
				_close_on(enemy, delta)
			return

	# Obey a move order (disengaging if needed), else auto-advance on a near enemy.
	# A player move order marches orderly -- it centre-pivots gradually toward its heading
	# before advancing. The combat approach marches above pivot the same way (formed_turn),
	# without the orderly path's arrival braking -- a charge must carry its speed through
	# contact.
	if has_move_target:
		FacesFront.forget(self)
		# A resumed march must settle any in-progress engage turn first, the same way the
		# sibling chase/auto-advance/idle branches already do (see their own comments). This
		# branch didn't need the guard before MARCH_TO_CONTACT existed -- no other stance
		# reaches an armed _engage_turn_target while has_move_target is still true and
		# target_enemy stays null (every other route to a fight either commits target_enemy,
		# clears has_move_target, or both). MARCH_TO_CONTACT can arm an engage turn (an
		# off-axis auto-acquired foe) and then have that foe break contact before the turn
		# completes, with neither of those true -- so this is the only remaining path back to
		# a plain move that can find the turn still armed. Left unsettled, the stranded
		# _engage_turn_target permanently freezes SoldierBodies.step()'s slot-approach term
		# (the "early return...must settle" lesson in .claude/memories/sparta.md), producing a
		# visible blob/smear instead of a clean march resumption.
		if _engage_turn_target != Vector2.ZERO:
			_settle_engage_turn()
		# The disengage-time resume-vs-cancel decision for a heavily-engaged plain move --
		# see _resolve_disengage_move_order()'s own doc. Checked after the engage-turn settle
		# above (so that cleanup always runs first regardless) and before anything else below
		# reads move_target, since a cancel drops it via retire_current_order().
		if _resolve_disengage_move_order():
			return
		# Fighting withdrawal: a disciplined block marching out of melee peels back
		# holding its fighting facing, then hands the march to the drilled turn
		# decomposition once contact breaks -- see _fighting_withdrawal_step. Checked
		# after the disengage decision above (a guard-cancel wins outright) and before
		# the arrival checks below (the peel's synthetic steer goal is not the order's
		# destination and must never satisfy them).
		if _fighting_withdrawal_step(delta):
			return
		# Arrival at the FINAL destination requires both a close position AND a near-zero
		# speed -- not position alone. _move_to's braking ramps _current_speed down along
		# the arrival envelope on the route's last leg, so by the time the unit is within
		# 5px it should nearly be stopped; the speed guard keeps a moving unit decelerating instead
		# of finalizing early and hard-snapping via the "no momentum while stationary" reset
		# elsewhere in this tick. Intermediate waypoints pop on position alone, so a queued
		# route rolls through each corner at pace instead of halting leg by leg, unless the
		# next leg goes back the way it came (NextLeg.goes_back).
		var on_last_leg: bool = not _has_queued_move_leg()
		# A block keeping on its men marches by its guide (guide_route): the march is done when he
		# has walked it (SoldierKeepingGuide.arrived), and `position` only reads where the men are.
		var on_guide: bool = keeps_relationally(soldiers) and marches_on_guide()
		# Past friends standing in the way: where the march ends, and the point to head for.
		var way: PackedVector2Array = PackedVector2Array([move_target, Vector2.INF]) if on_guide \
				else MarchRoundFriends.way(self, move_target, true)
		var mark: Vector2 = way[0]
		if on_guide:
			GuideWay.step(self, delta)
			GuideWheel.step(self, delta)
			GuideGap.tend(self)
		var arrived: bool = SoldierKeepingGuide.arrived(self, delta) if on_guide \
				else position.distance_squared_to(mark) <= 25.0
		# Wait for the stop only when the unit can actually brake: a degenerate loadout
		# with no positive brake rate (decel <= 0) can never bleed speed, so it finalizes
		# on position alone -- the pre-braking contract -- instead of hanging on the
		# speed guard forever.
		# Or short of friends, whatever leg follows, or at a mark it turns about on for the next leg.
		var halts: bool = on_last_leg or mark != move_target or NextLeg.goes_back(self)
		var must_stop: bool = halts and arrival_brake_rate() > 0.0
		var no_nearer: bool = _comes_no_nearer(move_target, delta)
		# Or the block has come as far as its men can, some held short of their places at the mark
		# by what stands there (MarchHeld), or to the edge of water it cannot pass: the march is over.
		var held: bool = not on_guide and MarchHeld.arrived(self, mark) or RiverCrossing.ends_march(self, mark)
		if on_guide and not arrived and not held:
			state = State.MOVING   # the guide walks the march and the men follow him
			_moved_last_frame = true
		elif not on_guide and not held \
				and (not arrived or (must_stop and not no_nearer \
						and _current_speed > ARRIVE_SPEED_EPSILON)):
			var round_them: bool = way[1].is_finite()
			if _going_round_friends and not round_them:
				_settle_front_for(mark)   # past them: the rest is a march of its own
			_going_round_friends = round_them
			_move_to(mark, delta, true, false, false, way[1], halts)
		elif not on_last_leg:
			# Each queued leg marches on its own terms: drop any side-step hold from
			# the leg just finished so the next leg turns to face its own travel.
			ordered_facing = Vector2.ZERO
			# A queued waypoint leg IS a queued MOVE order (phase 3): end the finished
			# leg here, and retire its MOVE order -- the promoted next leg commits its
			# own march (retire_current_order -> _start_promoted_move), so the queue
			# reports the leg actually marching. A non-MOVE order that marched here (a
			# relief advancing onto the tired unit's slot with a route leg appended
			# behind it) is NOT retired by the route: it finishes by its own condition
			# (_update_current_order), and the promoted leg commits the march then.
			has_move_target = false
			if current_order != null and current_order.type == Order.Type.MOVE:
				var walked_to: Vector2 = move_target
				retire_current_order()
				# The legs retire as his route's points pass in SoldierKeepingGuide.step: a leg's end
				# within his reach of the one he has just walked he reaches with it, and one he
				# stands within reach of he has walked too, and goes on from. Only while his route
				# rolls on past it: its last point he walks to. With no guide he stands by none.
				# No order is on its way to the men here: a leg is walked only once arrived holds,
				# which it does not while one is, and a promoted leg starts no response delay.
				var guide: int = SoldierKeepingGuide.guide_of(self) if on_guide else SoldierKeepingGuide.NONE
				var post: Vector2 = _guide_post(guide)
				while on_guide and _has_queued_move_leg() and _rolls_on(current_order) and _rolls_on(orders[1]):
					if current_order.target_pos.distance_to(walked_to) > guide_reach():
						if not post.is_finite() \
								or _sim_soldier_pos[guide].distance_to(current_order.target_pos + post) > guide_reach():
							break
						walked_to = current_order.target_pos
					ordered_facing = Vector2.ZERO
					has_move_target = false
					retire_current_order()
		else:
			has_move_target = false
			march_ended_at = position
			guide_front_mark = Vector2.INF
			state = State.IDLE
			# The side-step maneuver is spent on arrival; the held facing stays (it is
			# already the unit's facing), so just drop the maneuver flag.
			ordered_facing = Vector2.ZERO
			march_front = Vector2.ZERO
			march_seen = GuideGap.seen(self) if on_guide else KeptWay.seen(self)
			# A drag-to-form-up order parks a deploy facing here; pivot to it on
			# arrival (the soldier bodies then ease into the rotated formation).
			if deploy_facing != Vector2.ZERO:
				facing = deploy_facing
				deploy_facing = Vector2.ZERO
				# A block that keeps on its men forms on its new front on the slot grid, and
				# keeps on its men again once they stand formed (stands_unordered).
				_forming_on_new_front = can_keep_relationally()
			# A hasty rear move deferred its reform until the march was done: the unit
			# stands at its destination now, so re-form the ranks square to the heading
			# (the bodies ease onto the re-squared slots while it stands idle).
			if _reform_on_arrival:
				_reform_on_arrival = false
				reform_ranks(true)
			# A lateral pivot kept its pre-pivot footprint for the whole march (no reform);
			# the destination-side close is a turn back to that original facing, not a
			# reshape -- arm it as a fresh turn child via begin_pivot, appended after the
			# turn/march children already spent so _finish_order_turn retires the whole
			# composite once it completes instead of routing it through the reform/march
			# handoff the opening turn takes.
			elif current_order != null and current_order.type == Order.Type.MOVE \
					and current_order.pivot_return_angle != 0.0:
				var return_angle: float = current_order.pivot_return_angle
				current_order.pivot_return_angle = 0.0
				begin_pivot(current_order, return_angle)
				# If begin_pivot refused (bodies not seeded, or fighting broke out on
				# arrival) it appended nothing, so the order just retires normally
				# (has_move_target false, active_leaf().turn_target still zero), leaving
				# the unit facing the pivoted heading instead of turning back.
	elif enemy != null and auto_advance_on_detect \
			and order_mode != ORDER_HOLD and order_mode != ORDER_BRACE \
			and _enemy_is_perceived(enemy):
		# Auto-advance on a near enemy the combat branches didn't engage this tick (out of
		# range/contact). Gated by auto_advance_on_detect: a directly player-commanded unit
		# leaves this false and holds formation instead (the else branch below), waiting for
		# an order rather than closing on a foe still outside weapon range; the AI-driven
		# enemy keeps it true so it still closes -- but only onto an enemy its own side
		# currently perceives (_enemy_is_perceived, below). `enemy` itself comes from
		# UnitTargeting.current_target()/nearest_enemy() above, a bare detection_range scan
		# of the live groups with no LOS or fog test at all -- without this extra gate, an
		# idle AI-driven unit under fog of war would keep marching, every physics tick, toward
		# any foe within detection_range regardless of whether its own side has actually
		# sighted it: an omniscient backdoor phase 5 (docs/battle-ai-design.md) exists to
		# close everywhere, not just in the command-level AI (_run_enemy_ai). With fog off,
		# _enemy_is_perceived is unconditionally true, so this branch is byte-for-byte
		# unchanged from before that phase. If a re-face turn was in progress, settle it
		# first: the unit is marching now, so the frozen arrival must release (folding the
		# partial rotation into _formation_angle) or the bodies would stay pinned and never
		# keep up with the march.
		if _engage_turn_target != Vector2.ZERO:
			_settle_engage_turn()
		_close_on(enemy, delta)
	else:
		# Idle: no enemy; a HOLD/BRACE stance that won't chase; or a directly
		# player-commanded unit holding formation (auto_advance_on_detect false) with nothing
		# in weapon range yet -- the paths above still fight/fire whatever reaches a held unit.
		# If the engaged enemy vanished
		# (died/routed/left range) while a re-face turn was still running, settle it here so
		# the soldier-body arrival doesn't stay frozen indefinitely (folding the partial
		# rotation into _formation_angle so the bodies don't surge when the arrival re-enables).
		# A block that keeps its ground turns to its own front again instead (FacesFront).
		if not FacesFront.turns_back(self, delta) and _engage_turn_target != Vector2.ZERO:
			_settle_engage_turn()
		state = State.IDLE


## Cycle-charge stance: one tick of the caracole loop against `enemy`. A melee unit
## drives in for a charge, lands the momentum-scaled impact strike, then peels back to
## CYCLE_CHARGE_STANDOFF to rebuild closing speed before charging again — so it keeps
## landing high-impact charge hits instead of grinding where the bonus is already spent.
## Returns true when it fully handled the tick (caller should return); false to fall
## through to the normal chase/melee paths (e.g. still closing on a distant target, so
## the ordinary approach builds _approach_velocity for the charge). Deterministic — pure
## geometry plus the shared strike cadence, so live play and replay stay in lockstep.
func _cycle_charge_tick(enemy: Unit, in_contact: bool, delta: float) -> bool:
	# The way back was taken against one foe: against another (the last one fell out of sight or
	# out of play, or another now stands nearest) it is kept unless it leads toward this foe's men,
	# and then turned clear of the men of this foe and of the last one fought while he is still in
	# play (_cycle_back_clear_of), so the riders ride back into neither of those two. Only the last
	# foe is kept (_cycle_foe_uid), so a foe fought before him is not checked.
	# A pull-back under way goes on against another foe only while the last one lives: the riders
	# still need their runway. A last foe dead or gone has ended it at the top of _think, so a way
	# back still held against him here is one noted before any strike, which the next strike keeps.
	# A foe not yet taken (-1, as an older snapshot leaves it) is adopted with nothing changed.
	var foe_uid: int = enemy.uid if enemy != null else -1
	if foe_uid != _cycle_foe_uid:
		if _cycle_foe_uid != -1:
			_cycle_back = _cycle_back_clear_of(enemy, _cycle_foe_uid)
		_cycle_foe_uid = foe_uid
	# Recharging: peel back to the standoff so the next run rebuilds closing speed. The
	# retire BRAKES onto the standoff (brake_arrival) rather than galloping through it:
	# the standoff is a turn-around point, and a rider cannot reverse a gallop in place --
	# momentum carried into the flip left the soldier bodies coasting far past the
	# standoff for seconds, dragging the regiment with them (SoldierBodies.couple) while
	# a fleeing target opened a lead the walk-pace stern chase could never close. The
	# canter pace for this leg lives in _move_to's own ladder (the _cycle_recharging arm).
	if _cycle_recharging:
		var away: Vector2
		var short: float   # how much further to pull back, 0 or less once opened
		if _reads_pair_off_men(enemy):
			# Contact was read off the men (in_melee_contact), so the pull-back is too: the riders
			# turn about and ride back the way they came in (_cycle_back: read off their own run as
			# they closed, else off the men as they first met, and turned off any other foe fought
			# since by _cycle_back_clear_of), until open ground of cycle_charge_runway_wu lies
			# between the nearest of them and the nearest foe man, wherever the two regiments'
			# centres then stand. The men are read as ManContact.mark filed them as the units began
			# to act (ManReach.nearest_pair), so no man killed or moved this tick changes it. Not
			# off the nearest foe man's bearing: riders mixed in among the foe's ranks have a
			# nearest man on every side, and steering off him turned them about inside the block.
			var met: PackedVector2Array = ManReach.nearest_pair(self, enemy)
			if met.is_empty():
				short = -INF   # no man of one side to measure from: nothing to open
			else:
				short = cycle_charge_runway_wu() - (met[0].distance_to(met[1])
						- soldier_body_radius() - enemy.soldier_body_radius())
			# With no way back noted at all (a pull-back whose strike noted none, as an older snapshot
			# can hold), it is taken off this foe's men as they now stand (_met_back). Not the riders'
			# own back: turned about for the pull-back, they face away from the foe.
			if _cycle_back == Vector2.ZERO:
				_cycle_back = _met_back(enemy)
			away = _cycle_back
		else:
			# Measured as contact is (MeleeFrontLine): the standoff opens past the pair's contact
			# extension, so two deep blocks keep the runway a centre-based contact would leave,
			# on the gap the extension measures, so an anchored block backs straight off.
			var standoff: float = CYCLE_CHARGE_STANDOFF \
					+ MeleeFrontLine.contact_extension(self, enemy)
			away = -MeleeFrontLine.last_gap
			# The square root in double precision, as the centre distance this replaced was read
			# (Vector2.length() rounds to single): a pair with no extension pulls back unchanged.
			short = standoff - sqrt(away.length_squared())
			if away.length_squared() < 0.000001:
				away = Vector2.UP if team == 0 else Vector2.DOWN   # degenerate: own back edge
		if short > CYCLE_CHARGE_STANDOFF_EPS:
			var goal: Vector2 = position + away.normalized() * short
			_move_to(UnitTargeting.clamp_to_field(self, goal), delta, false, false, true)
			# Cornered against the field edge with no room to peel off: give up the
			# retreat and fight in place so the unit isn't frozen.
			if not _moved_last_frame:
				_forget_cycle_charge()   # the next run is noted afresh
				return false
			return true
		# Opened to the runway or standoff: end the pull-back and let the normal approach below
		# drive the next charge run (return false so the caller falls through to it). The run
		# back is forgotten, so the next strike pulls back along the next run, not off this one.
		_forget_cycle_charge()
		return false

	# Charging: on contact, land the (charge-scaled) strike, then flip to recharging so
	# the unit pulls back next tick instead of pressing into a grind. Otherwise fall
	# through so the normal approach closes on the enemy and carries a charge velocity.
	if in_contact:
		state = State.FIGHTING
		_face(contact_point(enemy))
		# Met with no run of theirs noted (contact on the first tick under the order, or the foe
		# rode into them as they came about): note the way back now, as the men first meet,
		# before a hold through the cooldown mixes them in the foe's ranks.
		if _cycle_back == Vector2.ZERO:
			_cycle_back = _met_back(enemy)
		# Only peel back once a hit actually lands: flipping to recharging is gated on the
		# strike so a contact that arrives mid-cooldown holds and fights until the cooldown
		# clears, rather than retreating without having landed the charge. (For current
		# cavalry speeds the cycle period exceeds cavalry's own melee cadence, so this
		# rarely bites — but the gate keeps it correct if speed or the cadence is later
		# retuned.)
		if _attack_cd <= 0.0:
			_attack_cd = melee_attack_interval()
			UnitCombat.strike(self, enemy)
			_cycle_recharging = true
			_current_speed = DrawsOff.pace(self, _cycle_back)   # they turn about: the pace of the charge is spent
		return true
	# Closing on the foe, out of contact: note the line of the riders' own run (their mean body
	# velocity), the way they will ride back after the strike. Only here: in contact their bodies
	# are shoved and jostled, a hold through a cooldown included, and that is not the run. And only
	# a run toward the foe's men (from the nearest man of theirs toward the nearest foe man): the
	# riders braking or coming about after a pull-back still carry its run away, whose reverse
	# would lead the next pull-back into the foe. A tick that runs other than toward this foe's men
	# forgets any run noted before (the foe came round behind them, or another foe is now the one
	# they close on), so the strike pulls back off the men as they meet (_met_back) instead.
	var run := Vector2.ZERO
	for i in range(mini(_sim_body_vel.size(), _sim_soldier_pos.size())):
		if ManReach.alive(self, i):
			run += _sim_body_vel[i]
	_cycle_back = Vector2.ZERO
	# Only a pair read off the men pulls back along the run, and only its marks are this tick's: a
	# pair measured between the regiments (_reads_pair_off_men) notes none off men filed earlier.
	if run.length_squared() < 0.000001 or not _reads_pair_off_men(enemy):
		return false
	var met: PackedVector2Array = ManReach.nearest_pair(self, enemy)
	if not met.is_empty() and run.dot(met[1] - met[0]) > 0.0:
		_cycle_back = -run.normalized()
	return false


## Restart the cycle charge in its charging phase: no pull-back under way, no way back noted and
## no foe held, so the riders drive in and note their way back off their own next run. The loop's
## life has one owner, the cycle-charge gate in _think: a tick that reaches it with the loop not
## applying forgets it, so a foe lost, a stance changed, a march, a relief's retreat or a drill
## step leaves nothing for a later foe, while an order's response beat or other hold that returns
## before the gate keeps it. A pull-back is from one foe's men, so any tick, held or not, that
## finds that foe dead or gone forgets it first (the top of _think). Forgotten at once besides
## wherever the next tick could still run the loop against a foe: the pull-back opening out; an
## order in flight replaced, cancelled, cleared or retired by its guard (_interrupt_current_order);
## one of the five standalone drills, a turn, quarter-turn, wheel, countermarch or combo,
## installed (_start_atomic_response); a fresh order or a cycle-charge stance issued
## (Battle._apply_order_cmd); and a rout, which a router's ticks never reach. Every formation and
## width write, the square and a width ordered as an explicatio included, leaves the loop to the
## gate: a formation re-deals the men's slots wherever the block stands, and an explicatio is
## dealt only to a block standing IDLE (_can_deal_explicatio). A pull-back is set only on a
## FIGHTING tick (the strike), and every later tick that keeps it leaves the state FIGHTING or
## MOVING, never IDLE (a tick held by the order's response beat, or one standing on the pull-back's
## point, writes no state; the turn and reform holds that write IDLE before the gate start only
## from an order or drill that has already forgotten the loop), so a width ordered mid-pull-back
## is a plain width.
func _forget_cycle_charge() -> void:
	_cycle_recharging = false
	_cycle_back = Vector2.ZERO
	_cycle_foe_uid = -1


## The open ground a cycle charge's pull-back leaves before the next run (cycle_charge_runway):
## the field when set, else the ground a rider needs to reach his full sprint (move_speed) from a
## halt at his own acceleration.
func cycle_charge_runway_wu() -> float:
	if cycle_charge_runway >= 0.0:
		return cycle_charge_runway
	return move_speed * move_speed / (2.0 * maxf(accel, 0.001))


## The way back (_cycle_back) for riders now fighting `enemy`, who last fought the foe of uid
## `last_uid`. Kept as it stands unless it leads toward this foe's nearest man, the test the run
## noted while closing passes (_cycle_charge_tick). Leading toward him, it makes the smallest turn
## that leads toward neither his nearest man nor the last foe's, while that foe still lives and has
## men read this tick (clear_of_both): square to this foe's man where that already leads away from
## the last foe's (where the two men stand opposite, the way square to this foe's man is square to
## both); else square to one man and away from the other, whichever of those two lies nearer the
## old way. The bearings are the nearest men's, read to decide the turn and how far it goes; the
## old way is turned no further than clearing them needs, not replaced by the way straight back
## off this foe's man (_met_back), which riders held among a foe's ranks can have pointing into
## this foe or the last. Clear of both men, the way back passes the same test when the nearest foe
## flips back, so an A, B, A flip settles in one turn and does not whipsaw. With no way back
## noted, or this pair not read off this tick's men (_reads_pair_off_men), there is nothing to
## test it against and it is forgotten, as a strike then notes it afresh.
func _cycle_back_clear_of(enemy: Unit, last_uid: int) -> Vector2:
	if _cycle_back == Vector2.ZERO or not _reads_pair_off_men(enemy):
		return Vector2.ZERO
	var to_new: Vector2 = _toward_nearest_man(enemy)
	if _cycle_back.dot(to_new) <= 0.0:
		return _cycle_back
	return clear_of_both(_cycle_back, to_new, _toward_nearest_man(_live_foe_by_uid(last_uid)))


## The way nearest `way` that leads toward neither of two bearings (unit vectors, or ZERO for
## none), for a `way` that leads along `to_b`, as the caller has found it does: `way` with its part
## along `to_b` taken out, so square to `to_b`; and when that still leads along `to_a`, the nearer
## to `way` of the two ways square to one bearing and leading away from the other (`off_b` or
## `off_a`). Where a side's lead on the other bearing computes to exactly 0 (as it does for the
## same vector or exact opposites), neither side leads away from it, and the one taken is on the
## side `way` leans to; any other lead, however small, picks the side by its sign. A `way` pointing
## straight along `to_b` turns square to it, away from `to_a`, else to `to_b`'s left
## (Vector2.orthogonal). With no `to_b`, `to_a` takes its place: `way` is kept, normalized, unless
## it leads along `to_a`, and is then turned square to it. Returns a unit vector, except ZERO for a
## ZERO `way` with no `to_b`. _cycle_back_clear_of never passes a ZERO `to_b` (it keeps the way
## back before calling); the branch keeps the helper whole for any other caller.
static func clear_of_both(way: Vector2, to_b: Vector2, to_a: Vector2) -> Vector2:
	if to_b == Vector2.ZERO:
		if way.dot(to_a) <= 0.0:
			return way.normalized()
		return clear_of_both(way, to_a, Vector2.ZERO)
	var square: Vector2 = way - to_b * way.dot(to_b)
	if square.length_squared() < 0.000001:
		square = to_b.orthogonal()
		if square.dot(to_a) > 0.0:
			square = -square
	if square.dot(to_a) <= 0.0:
		return square.normalized()
	# Each side square to one bearing is the one leading away from the other bearing; where that
	# lead computes to exactly 0, neither side leads away, and the side is the one `way` leans to.
	var off_b: Vector2 = to_b.orthogonal()
	var off_b_lead: float = off_b.dot(to_a)
	if off_b_lead > 0.0 or (off_b_lead == 0.0 and off_b.dot(way) < 0.0):
		off_b = -off_b
	var off_a: Vector2 = to_a.orthogonal()
	var off_a_lead: float = off_a.dot(to_b)
	if off_a_lead > 0.0 or (off_a_lead == 0.0 and off_a.dot(way) < 0.0):
		off_a = -off_a
	return off_b if off_b.dot(way) >= off_a.dot(way) else off_a


## The foe of uid `foe_uid` while he lives, standing or routing, else null.
func _live_foe_by_uid(foe_uid: int) -> Unit:
	if foe_uid == -1 or not is_inside_tree():
		return null
	var candidates: Array = get_tree().get_nodes_in_group("units")
	candidates.append_array(get_tree().get_nodes_in_group("routers"))
	for node in candidates:
		var u: Unit = node as Unit
		if u != null and u.uid == foe_uid and u.team != team and u.state != State.DEAD:
			return u
	return null


## The bearing from the nearest man of this unit to the nearest man of `foe`
## (ManReach.nearest_pair), a unit vector; ZERO with no foe, the pair not read off this tick's men
## (_reads_pair_off_men), no men of one side filed, or the two at one spot.
func _toward_nearest_man(foe: Unit) -> Vector2:
	if foe == null or not _reads_pair_off_men(foe):
		return Vector2.ZERO
	var met: PackedVector2Array = ManReach.nearest_pair(self, foe)
	if met.is_empty() or met[0].distance_squared_to(met[1]) < 0.000001:
		return Vector2.ZERO
	return (met[1] - met[0]).normalized()


## The way back off `enemy` for riders who met it with no run of theirs noted (_cycle_back), or
## whose pull-back noted none: from the nearest foe man back past the nearest man of theirs, as the
## men first meet; with no such bearing (_toward_nearest_man), back the way the riders face
## (_riders_back).
func _met_back(enemy: Unit) -> Vector2:
	var toward: Vector2 = _toward_nearest_man(enemy)
	return -toward if toward != Vector2.ZERO else _riders_back()


## Back the way this unit's riders face: the reverse of their mean facing, else of the
## regiment's; with neither, the own back edge.
func _riders_back() -> Vector2:
	var faced := Vector2.ZERO
	for i in range(mini(_sim_soldier_facing.size(), _sim_soldier_pos.size())):
		if ManReach.alive(self, i):
			faced += _sim_soldier_facing[i]
	for v: Vector2 in [faced, facing]:
		if v.length_squared() >= 0.000001:
			return -v.normalized()
	return Vector2.UP if team == 0 else Vector2.DOWN


# --- Targeting & support order ----------------------------------------------
# The target-acquisition QUERIES (current target, nearest threat, ward validity, approach
# point, field clamp) live in UnitTargeting; the order EXECUTION that consumes them stays
# here (the AI brain in _think, and _support_tick below).

## Support stance: guard the ward. If an enemy has closed within
## SUPPORT_GUARD_RADIUS of the ward, peel off and engage it (firing at standoff if
## ranged, melee in contact, else closing on it, when perceived -- see the chase branch's
## own comment); otherwise shadow the ward, holding a short standoff so the supporter
## doesn't pile onto the unit it guards. Targeting keys off the WARD's position, so the
## supporter returns to its charge once a threat is dealt with. Deterministic (no RNG /
## wall-clock), matching the normal fire/melee cadence so live and replayed battles stay
## in lockstep.
func _support_tick(delta: float) -> void:
	var ward: Unit = support_target
	# Ranked with fresh_pick_allowed as a candidate predicate (not just checked after the
	# pick, below): without it, a threat closer to the ward that this team hasn't perceived
	# wins the nearest-of-any ranking and blocks a farther, perceived (or already-in-contact)
	# threat from ever being considered at all -- the closer-hidden-shadows-farther-visible
	# fog-of-war gap UnitTargeting.nearest_enemy_to's own `predicate` parameter closes (see
	# its doc comment). fresh_pick_allowed reads contact as the check just below does, through
	# in_melee_contact (off the men for a formed pair with men to read, at the regiments' range
	# otherwise), from THIS unit's own position, with the same range: nearest_enemy_to's default
	# include_routing (false, unchanged here) means a candidate reaching this predicate is never
	# ROUTING, so UnitTargeting.melee_contact_distance's routing case never applies.
	# A threat in frontal or side melee contact with the ward past the guard radius (two deep
	# blocks held at their front ranks, or a block held at the ward's flank file or rear rank)
	# still counts, when nothing inside the radius does.
	var threat: Unit = UnitTargeting.nearest_enemy_to(self, ward.position, SUPPORT_GUARD_RADIUS,
			false, false, Callable(self, "fresh_pick_allowed"), true, ward)
	if threat != null:
		var dist_sq: float = position.distance_squared_to(threat.position)
		var contact_dist: float = attack_range + RADIUS + threat.RADIUS
		var in_contact: bool = in_melee_contact(threat, contact_dist, dist_sq)
		if in_contact:
			state = State.FIGHTING
			if _face_for_action(contact_point(threat), delta, threat):
				var due: bool = _attack_cd <= 0.0
				if due:
					_attack_cd = melee_attack_interval()
				UnitCombat.strike(self, threat, due)
			return
		# Threat not yet in melee contact: fire at standoff (ranged) or chase it (closing to
		# melee), but only when this unit's own side currently perceives it
		# (_enemy_is_perceived) -- the same fog-of-war gate Unit._think()'s
		# auto-advance-on-detect fallback uses, and for the same reason: nearest_enemy_to
		# above is a bare-radius scan of the live groups with no LOS or fog test at all, so a
		# supporter -- AI-driven (an AI subcommander can issue SUPPORT) or player-commanded
		# (SUPPORT is a player-selectable order stance, key G) alike -- would otherwise fire
		# VISIBLE volleys at, or peel off to chase, a threat none of its own side has actually
		# sighted -- a starker tell for the ranged case specifically, since missile_range can
		# reach well past what the team's fog-restricted sight covers. Applies uniformly to
		# both teams by design, not an AI-only carve-out: a player unit that could snipe or
		# chase past its own player's fogged screen would itself be a fog-breaking exploit. In
		# contact above is unaffected -- soldier-level combat stays unfogged once bodies are
		# actually touching, matching every other in-range branch in this file. With fog off,
		# _enemy_is_perceived is unconditionally true, so this whole block is unchanged from
		# before phase 5. An unperceived threat falls through to the "shadow the ward"
		# behaviour below instead, exactly as if none had been detected at all.
		if _enemy_is_perceived(threat):
			if is_ranged and has_missile_ammo() and MissileReach.opens_fire(self, threat):
				state = State.FIGHTING
				_loosing = true
				if _face_for_action(threat.position, delta, threat) and _attack_cd <= 0.0:
					_attack_cd = missile_interval
					UnitCombat.shoot(self, threat)
				return
			# Settle a dangling re-face first so the frozen body arrival releases before
			# the march (the turn re-arms on the next contact).
			if _engage_turn_target != Vector2.ZERO:
				_settle_engage_turn()
			_close_on(threat, delta)
			return
	# No threat near the ward (none detected, or one out of weapon range that this unit's
	# side does not yet perceive): shadow it, holding station a short distance off so the
	# supporter doesn't crowd the unit it's guarding. If a re-face turn was still running
	# when the threat left (died/routed/cleared the guard radius, or dropped out of
	# perception), settle it here so the body arrival isn't left frozen indefinitely.
	if _engage_turn_target != Vector2.ZERO:
		_settle_engage_turn()
	ByHisWard.keep(self, delta)


# --- Movement --------------------------------------------------------------

## The rate an orderly march sheds speed with when braking onto its destination. Capped
## at what the soldier bodies can actually track: the bodies chase the marker's velocity
## (their feed-forward) under bounded acceleration -- maxf(accel, BODY_ACCEL_FLOOR), see
## SoldierBodies -- so a marker shedding speed faster than that leaves its bodies coasting
## past their slots, and the body->marker coupling then drags the whole regiment past its
## destination and back. Plain decel still governs every non-arrival slowdown (a mid-march
## downshift keeps the marker moving, so a transient body lag self-corrects there).
func arrival_brake_rate() -> float:
	return minf(decel, maxf(accel, SoldierBodies.BODY_ACCEL_FLOOR))


## The rate the idle coast-to-stop sheds speed with: the orderly arrival brake.
func idle_brake_rate() -> float:
	return arrival_brake_rate()


## This unit's men as a man of another unit sees them: while the bodies step
## (BodyStep.stepping), where they stood when the step began, so no man reads a step another
## unit took earlier in the same tick; at any other time, where they stand.
func seen_bodies() -> PackedVector2Array:
	return _pos_at_step if BodyStep.stepping else _sim_soldier_pos


## This unit's position as another unit reads it, the companion of seen_bodies: while the bodies
## step, where it stood when the step began (a unit's own step can move it, as an explicatio drill
## ending does); at any other time, where it stands.
func seen_position() -> Vector2:
	return _position_at_step if BodyStep.stepping else position


## Whether man `i` of this rallied unit still pulls up from his flight (SoldierBodies.pull_up).
func pulling_up(i: int) -> bool:
	return i < _sim_pulling_up.size() and _sim_pulling_up[i] != 0


## Whether any man of this rallied unit still pulls up from his flight (SoldierBodies.pull_up).
## A readout for the state dump, whose speed check allows such men the flee pace they are
## shedding, and for the tier switch (TierTransition.can_demote), which has no grid place to put a
## running man on.
func shedding_flight() -> bool:
	return _sim_pulling_up.has(1) and state != State.ROUTING


## Whether the current order is a genuine click-count-driven run/sprint MOVE -- too urgent
## for even a disciplined unit to execute a formed centre-pivot turn before marching. Shared
## by _move_to's pivot_as_formation gate and _think's reform-hold pivot so both agree on
## when a march is "in haste". Reads Order.haste rather than Order.gait directly: a
## Shift+right-click waypoint append also carries gait == RUN (for travel-speed continuity,
## not urgency), so it is not haste -- Order.new_move's callers are responsible for setting
## haste correctly (see Order.gd and Battle._apply_order_cmd).
func _is_move_order_in_haste() -> bool:
	return current_order != null and current_order.type == Order.Type.MOVE \
			and current_order.haste and not NarrowWay.passing(self)


## The pursuit-flavored stances: each exists to close on a (possibly fleeing) enemy --
## CHASE rides its quarry down, SWEEP_ROUTERS runs down routers, CYCLE_CHARGE re-approaches
## for the next momentum charge. _move_to's AUTO pace ladder jogs these toward the target
## beyond the sprint window instead of the default stamina-conserving walk, since a
## walk-pace stern chase never closes on a target fleeing at nearly walk pace, and a horse
## after a routed quarry canters (canter_speed, _target_routing). Under a plain attack order horse
## canters after a rout too, behind its leader (leader_rides_on).
func _pursuit_stance() -> bool:
	return order_mode == ORDER_CYCLE_CHARGE \
			or order_mode == ORDER_CHASE \
			or order_mode == ORDER_SWEEP_ROUTERS


## Whether the enemy this regiment is closing on this tick is in flight (State.ROUTING):
## the quarry _think chose (_quarry), committed or auto-acquired. Under fog of war the rout
## counts only once this side perceives the quarry (_enemy_is_perceived): a committed quarry is
## kept after it slips out of sight, and reading its state unseen would shift the horse from a
## trot to a canter on the tick an unseen enemy broke, a tell. A no-op with fog off.
func _target_routing() -> bool:
	return _quarry != null and is_instance_valid(_quarry) \
			and _quarry.state == State.ROUTING and _enemy_is_perceived(_quarry)


## Leftover of unit `dir` after removing every component that would walk this
## regiment into a contacting enemy. A unilateral contact constraint: the
## kinematic drive may slide along contact or walk away, but it must not
## command a step through a body that is already in physical contact. Returns
## Vector2.ZERO when `dir` is fully into contact. `dir` is a unit vector;
## the leftover's length is the remaining (tangential) fraction, 0..1.
## An enemy is in contact by in_physical_contact: off either side's men for a pair with men to
## read, wherever the centres stand; else between the regiments
## (`maxf` of both reaches + both RADII + MeleeFrontLine.contact_extension). The step is the
## regiment's, so it yields along the gap between the two blocks (MeleeFrontLine.toward).
func _yield_step_away_from_contact(dir: Vector2) -> Vector2:
	if not is_inside_tree():
		return dir
	var yielded: Vector2 = dir
	var normals: Array[Vector2] = []
	var candidates: Array = get_tree().get_nodes_in_group("units")
	candidates.append_array(get_tree().get_nodes_in_group("routers"))
	var contact_checks: int = 0
	for u in candidates:
		if u is Unit and u.team != team and u.state != State.DEAD:
			contact_checks += 1
			var other: Unit = u
			var c_dist: float = maxf(attack_range, other.attack_range) + RADIUS + other.RADIUS
			if in_physical_contact(other, c_dist, position.distance_squared_to(other.position)):
				# Away from the gap the contact test measured (MeleeFrontLine.toward).
				var toward: Vector2 = MeleeFrontLine.toward(self, other)
				if toward.length_squared() < 0.0001:  # tuned in wu
					continue
				normals.append(toward.normalized())
	SimOps.add(SimOps.REGIMENT_CHECK, contact_checks)
	if normals.is_empty():
		return dir
	# A single sequential pass is order-dependent when two or more enemies flank the
	# march; relaxation re-checks every normal until none still sees an into-contact
	# component, converging on the largest tangential step that violates none.
	var max_relax_iters: int = maxi(8, normals.size())  # tuned in wu
	for _iter in max_relax_iters:
		var changed: bool = false
		for normal in normals:
			var into: float = yielded.dot(normal)
			if into > 0.0:
				yielded -= normal * into
				changed = true
		if not changed:
			break
	if yielded.length_squared() < 0.0001:  # tuned in wu
		return Vector2.ZERO
	return yielded


## The point to head for on the way to `point` round the rock (PathField.next_step), at the room this
## block's half-extents `extents` need.
func step_past_rock(point: Vector2, extents: Vector2) -> Vector2:
	if PathField.active == null:
		return point
	# THIS leg's direction, not the block's facing (a pivot, side-step or file march can point anywhere):
	# terrain_clearance() needs it to know whether the block's width or its depth sweeps across.
	return PathField.for_unit(self).next_step(position, point, terrain_clearance(point - position, extents),
			funnel_lane_offset(point, extents), corner_clearance(extents), extents.x + soldier_body_radius())


## Close on `foe` where he stands now (a rout: on the runner its leader goes after, RunnerAhead), running in once this unit's men are near enough to his
## (ChargeGround).
func _close_on(foe: Unit, delta: float) -> void:
	_move_to(RunnerAhead.mark(self, foe), delta, false, true, false, Vector2.INF, false, foe)


## The pace (wu/s) this unit's order asks of it at `from` on its way to `point`, whoever sets it: the
## block's own march (_move_to), read at its centre, or the guide of one that keeps on its men
## (guide_speed), read where he stands. `foe` is the unit it closes on there, null for any other way;
## `orderly` as in _move_to.
func _order_pace(from: Vector2, point: Vector2, orderly: bool, foe: Unit = null) -> float:
	var maneuvering: bool = ordered_facing != Vector2.ZERO
	# Pace: a maneuver or walk-advance holds walk speed throughout. AUTO otherwise
	# walks by default, jogs under missile fire, and sprints at full speed once
	# close to the target. Each pace is this unit's own gait speed, not a fraction
	# of another -- see walk_speed/jog_speed/move_speed above.
	# A MOVE order with an explicit gait (from multi-click) overrides AUTO: single-click
	# forces walk, double-click forces jog, triple-click defaults to run, quadruple-click
	# forces sprint.
	var pace_speed: float
	# Check if current_order specifies a gait to use
	var override_gait: bool = current_order != null and current_order.type == Order.Type.MOVE \
			and current_order.gait >= 0
	if override_gait:
		match current_order.gait:
			GAIT_WALK:
				pace_speed = walk_speed
			GAIT_JOG:
				pace_speed = jog_speed
			GAIT_RUN:
				pace_speed = move_speed if from.distance_squared_to(point) <= SPRINT_START_DISTANCE_SQ else jog_speed
			GAIT_SPRINT:
				pace_speed = move_speed
			_:
				pace_speed = walk_speed  # fallback
	elif maneuvering or walk_advance:
		pace_speed = walk_speed
	elif order_mode == ORDER_CYCLE_CHARGE and _cycle_recharging:
		# Caracole pull-back: retire at a canter, the trot for a type with none. A trot is
		# no faster than men on foot run, so foot they had just charged kept up with them,
		# and a rider late in getting clear shoved a man along in front of him. The peel's
		# re-planted goal always sits inside SPRINT_START_DISTANCE, so the plain ladder
		# below would read it as a close destination and gallop AWAY at full sprint --
		# spending stamina on the recovery leg and arriving at the turn-around point with
		# the most momentum exactly where the flip back toward the enemy needs the least.
		pace_speed = maxf(jog_speed, canter_speed)
	elif from.distance_squared_to(point) <= charge_distance * charge_distance \
			or foe != null and ChargeGround.reached(self, point, foe):
		pace_speed = move_speed  # sprint distance beats under-fire: charge through the kill zone at full speed
	elif not orderly and canter_speed > 0.0 \
			and (_pursuit_stance() and _target_routing() or RunnerAhead.rides_on(self, foe)):
		# Horse going after a routed quarry, in a pursuit stance or behind its leader, canters (canter_speed):
		# men in flight run at their flee pace, faster than their own sprint, and riding
		# broken foot down was the horse's work. Above the under-fire branch, whose jog
		# would slow the pursuer, the reverse of what that branch is for.
		pace_speed = canter_speed
	elif _under_fire:
		pace_speed = jog_speed
	elif _pursuit_stance() and not orderly:
		# Pursuit approach beyond the sprint window: close at the jog (see
		# _pursuit_stance for which stances and why). An orderly march (a plain
		# disengage move order) keeps the ordinary walk, and so does a plain no-stance
		# attack on foot after a fleeing target -- conserving stamina is the default; running
		# a quarry down is what these stances opt into.
		pace_speed = jog_speed
	else:
		pace_speed = walk_speed
	# A rearguard detachment slows a pursuer through real contact/melee physics -- it's a
	# genuine engaged Unit blocking the way, not a flat multiplier applied here.
	# A planted close-order stance (shield wall, testudo, or the anti-cav square) caps
	# its top pace: the men hold a locked ring/wall and only creep, so the target pace
	# is scaled down before the ramp.
	pace_speed *= formation_speed_factor()
	# Wedge charge trades defense and fatigue (UnitCombat.order_mode_modifiers,
	# UnitMorale.tick_fatigue) for a faster approach -- the whole point of the stance is to
	# hit the enemy line harder and sooner, so the bonus applies to every pace, not just a
	# full sprint.
	if order_mode == ORDER_WEDGE_CHARGE:
		pace_speed *= WEDGE_CHARGE_SPEED_BONUS
	return pace_speed


func _move_to(point: Vector2, delta: float, orderly: bool = false, formed_turn: bool = false, brake_arrival: bool = false, round_by: Vector2 = Vector2.INF, halts: bool = false, foe: Unit = null) -> void:
	_body_march_orderly = orderly and not _is_move_order_in_haste()
	var over_water: bool = not round_by.is_finite() and FordPassage.bars(self, point)
	if over_water and not orderly:   # a march has its way already (_think)
		round_by = FordPassage.way(self, point)
	# Route around terrain via the pathfinding layer when one is active; with no
	# obstacles registered the next step is the target itself (straight line).
	# Where deep water lies across it and no ford leads there, he goes to the water's edge.
	var step: Vector2 = point
	var terrain_speed: float = 1.0
	# The live half-extents, computed once below when routing needs them and reused by
	# the formed pivot's arm (_pivot_arm), so one call never rebuilds them twice.
	var extents: Vector2 = UNKNOWN_EXTENTS
	if PathField.active != null:
		# _formation_local_half_extents() is deliberately UNCACHED (see its own doc
		# comment), so this call computes the live slot layout ONCE for the whole
		# PathField query and threads the result through terrain_clearance(),
		# funnel_lane_offset() (which needs it for its own internal terrain_clearance()
		# and corner_clearance() calls), and corner_clearance() below -- one O(soldiers)
		# rebuild per _move_to() call instead of three independent ones. A far-tier
		# block usually skips even that one rebuild: _far_tier_half_extents() reads the
		# same bounds off the headcount in O(1), falling back to the live slots only
		# during a relief swap (see its own doc comment).
		extents = _far_tier_half_extents() if tier == FormationTier.FAR \
				else _formation_local_half_extents()
		if not over_water and not round_by.is_finite():
			step = step_past_rock(point, extents)
		terrain_speed = PathField.active.speed_at(position)
	if round_by.is_finite():
		step = round_by   # friends or deep water across the way: his way past them (MarchRoundFriends)
	var to: Vector2 = step - position
	if to.length_squared() < 1.0:
		# Standing on the point already. An orderly (or brake_arrival) march bleeds any
		# residual speed at the brake rate here -- and flags itself as still moving so the
		# "no momentum while stationary" reset can't hard-snap the tail of the ramp to 0 --
		# so the whole stop reads as one continuous deceleration. Other combat movers keep
		# the old contract: their callers gate follow-up behaviour on _moved_last_frame
		# staying false (a stopped brake_arrival mover reads the same way once the bleed
		# finishes, so the caracole's cornered check still fires -- just after the stop).
		if (orderly or brake_arrival) and _current_speed > 0.0:
			_current_speed = move_toward(_current_speed, 0.0, arrival_brake_rate() * delta)
			_moved_last_frame = true
		return
	var dir: Vector2 = to.normalized()
	# A raw bearing to a nearby point is numerically unstable: its ANGLE is arbitrarily
	# sensitive to sub-pixel position noise as `to.length()` shrinks toward the arrival
	# threshold above (a routine, ever-present source of that noise is soldier-body
	# coupling, which nudges `position` by a fraction of a world unit most ticks -- see
	# SoldierBodies.couple). Chasing that noisy bearing with facing/pivot logic reads as
	# the whole regiment spinning in place near its destination, sometimes for hundreds of
	# ticks, since the turn-before-march speed damping below throttles advance toward zero
	# exactly when the bearing is most unstable (facing and dir disagree), which keeps the
	# unit hovering in the unstable zone instead of crossing back out of it. This is a
	# geometric artifact of the calculation, not a physical effect, so freezing the STEERING
	# direction (not the actual movement step below, which stays smooth and self-correcting)
	# once `to` is this small is the right fix rather than a "no top-down gimmicks" violation.
	var close: bool = to.length_squared() < BEARING_STEER_FREEZE_RADIUS * BEARING_STEER_FREEZE_RADIUS
	var steer_dir: Vector2 = facing if close else dir
	var in_gap: bool = round_by.is_finite() and NarrowWay.passing(self)
	if in_gap:
		steer_dir = KeptWay.heading(self, round_by)
	var stepping_off: bool = round_by.is_finite() and StepOff.on_leg(self)
	if stepping_off:
		steer_dir = facing   # it has no room to turn yet
	if orderly and march_front != Vector2.ZERO:
		steer_dir = march_front   # the commander's word (_settle_front_for)
	var maneuvering: bool = ordered_facing != Vector2.ZERO
	var pace_speed: float = _order_pace(position, point, orderly, foe)
	# Closing on a foe with its ranks still coming round: the pace the man on the outer end can hold.
	if foe != null:
		pace_speed = TurnOnTheRun.pace(self, pace_speed, extents)
	if stepping_off:
		pace_speed = minf(pace_speed, walk_speed)
	# Behind friends marching ahead: the pace that keeps its men out of their rear (KeepBehind).
	if orderly and extents.x >= 0.0:
		pace_speed = GapPassage.pace(self, step, KeepBehind.pace(self, step, extents, pace_speed))
	elif formed_turn and extents.x >= 0.0:
		var sent_at: Unit = foe if foe != null else BehindTheFight.beside_whom(self)
		pace_speed = BehindTheFight.pace(self, sent_at, step, extents, pace_speed)
		pace_speed = ByHisWard.pace(self, foe, step, extents, pace_speed)
		pace_speed = RunnerAhead.pace(self, foe, pace_speed)
	# Final approach: brake to a stop on the destination instead of holding pace to the
	# wire and letting the outer arrival check hard-reset _current_speed to 0 in a single
	# tick. The pace is capped at the (margin-derated) arrival envelope sqrt(2 * a * d) --
	# the speed from which the unit can still stop exactly at the point -- with a d/delta
	# ceiling so the target never asks to cross the point in one tick (the same arrive
	# profile the soldier bodies use for their slots). An orderly march brakes on its
	# route's LAST leg, or on one that halts short of friends or before the way back (`halts`), and a brake_arrival
	# combat mover (the caracole pull-back, whose goal is a turn-around point, not a target
	# to hit) brakes too. Other combat
	# chases and kiting must charge through at full pace (the strike spends
	# _approach_velocity, so braking would bleed the charge impact), and intermediate
	# waypoints roll through their corners at pace.
	var braking_to_stop: bool = false
	var dist_to_stop: float = 0.0
	var brake: float = arrival_brake_rate()
	if (halts or ((orderly or brake_arrival) and not _has_queued_move_leg())) and brake > 0.0 and delta > 0.0:
		dist_to_stop = position.distance_to(point)
		var envelope: float = minf(
			sqrt(2.0 * brake * ARRIVAL_ENVELOPE_MARGIN * dist_to_stop),
			dist_to_stop / delta)
		if envelope < pace_speed:
			pace_speed = envelope
			braking_to_stop = true
	# Ramp toward the selected pace instead of snapping there -- a unit takes real time
	# to build up to a pace (accel) and slows down rather than instantly stopping/downshifting
	# (decel), per-type rates set from the loadout's panoply-weight-scaled accel_mps2/decel_mps2.
	# Braking onto the destination uses the body-trackable brake rate instead of raw decel --
	# see arrival_brake_rate.
	var rate: float = accel if pace_speed > _current_speed else decel
	if braking_to_stop and pace_speed < _current_speed:
		rate = brake
	_current_speed = move_toward(_current_speed, pace_speed, rate * delta)
	# Facing. A side-step holds its commanded heading and shuffles sideways. An orderly
	# move order OR a formed_turn approach march (attack chase, auto-advance, support
	# shadow/intercept) from a DISCIPLINED unit centre-pivots gradually toward its travel
	# direction (the ranks turn in good order), tapering the pivot rate down as current
	# speed rises -- real turning capacity is bounded by the lateral force a moving
	# body/formation can exert without losing footing or cohesion. An undisciplined unit
	# (a mob/levy) skips that: it turns to face the destination immediately and walks
	# there directly, same as a close-quarters combat cycle (kiting, the caracole
	# peel-back, which must stay responsive) -- the soldier bodies' own slot-approach
	# still re-forms them onto the block as they arrive, so no separate "form up" step is
	# needed. A disciplined unit given an in-haste order (a triple/quadruple-click
	# RUN/SPRINT gait) temporarily marches the same undisciplined way -- there's no time
	# to execute a formed turn. On an orderly march, and on one that closes on a foe
	# (formed_turn), that heading goes through _reface, not a plain snap: a snap under
	# _face_dir's absorb threshold rotates the whole slot grid in one tick (up to ~75 deg),
	# sweeping flank slots far faster than any body can run, so the grid instead follows the
	# heading at a bounded rate. A march away from a foe (a kite, a caracole's peel) still
	# snaps: a trailing grid changed where its men stood and so where the body coupling drew its
	# anchor (in the catalog cycle_charge clip the caracole stopped landing its re-charge).
	var pivot_as_formation: bool = (orderly or formed_turn) and disciplined and not _is_move_order_in_haste()
	# A formed_turn approach only pivots for bearings under the fold-absorb threshold. At or
	# past it, the plain snap is already scramble-free by construction: _face_dir folds the
	# jump into _formation_angle, so the slot grid holds still while the unit answers the
	# threat -- and a centre pivot would be the wrong drill for a turn that large anyway (a
	# rear-sector target calls for an about-face + march decomposition, the same way orderly
	# move orders decompose big turns into drill maneuvers before _move_to ever sees them;
	# that decomposition for combat approaches is future maneuver work, not this taper).
	# Strictly-greater-than, matching _face_dir's own fold condition exactly: a bearing at
	# the exact threshold pivots (the safe path), so no offset can both skip the pivot here
	# AND miss the fold there.
	# A troop of horse that was wheeling onto its foe in the press on the tick before
	# (_wheel_combat_reface) carries that wheel on, however far it still has to come: contact comes
	# and goes in a press, and riders can't turn their mounts to a new front all in one instant.
	# Only that wheel: one onto a foe who has broken is over, since the riders go straight after
	# him, and an order onto a foe elsewhere is answered as it would be from a stand.
	# A troop supporting a friend closes on the friend's attacker (`foe`) and has no quarry of its own.
	# With neither, it is on its way back to the friend and wheels onto nobody.
	var closes_on: Unit = foe if foe != null else _quarry
	var off_line: float = absf(angle_difference(facing.angle(), steer_dir.angle()))
	var wheels_on: bool = formed_turn and not orderly and pivot_as_formation and not maneuvering \
			and off_line > combat_reface_snap_turn and closes_on != null \
			and _combat_wheel_running(closes_on, steer_dir) and _combat_wheel_applies(closes_on)
	if formed_turn and not orderly and pivot_as_formation and not wheels_on \
			and off_line > FACING_SNAP_ABSORB_THRESHOLD:
		pivot_as_formation = false
	if maneuvering:
		_reface(ordered_facing)
	elif pivot_as_formation:
		var speed_frac: float = clampf(_current_speed / move_speed, 0.0, 1.0)
		var pivot_rate: float = TURN_RATE * lerpf(1.0, TURN_RATE_TAPER_FLOOR, speed_frac)
		# A centre pivot rotates the slot grid rigidly about the block's centre, so the
		# farthest slot (the corner man, at the footprint's half-diagonal) covers
		# rate x radius of arc per second -- the same outer-file pacing bound the flank
		# wheel derives (UnitManeuver.wheel_gait_rate). Uncapped, TURN_RATE sweeps a wide
		# block's corner slots several times faster than any body can run, so the men
		# scramble after their slots instead of turning in good order and the block reads
		# as a blob until they catch up. Derating the corner slot's tangential pace below
		# the jog arrival cap reserves headroom for lagging bodies to close their distance
		# to moving slots and hold formation dressing -- but only once the formation is deep
		# enough to actually need that headroom (see _formed_turn_gait_frac): the pivot alone
		# never leaves a shallow line's men far behind their swinging slots, so it keeps its
		# full jog pace, and only a genuinely deep/wide block pays this fix's cost. (Men a
		# combat re-face throws far off their slots walk back direct on any march: see
		# SoldierBodies.advance_march_target_frac.)
		# _formed_turn_gait_frac already clamps its result to (0, 1] with a small positive
		# floor, not 0.0, so a caller-supplied formed_turn_tracking_frac outside that range
		# still produces a slow, real pivot -- never a stalled one, and never one that lets
		# the corner slot outrun the jog arrival cap the derate exists to stay under.
		pivot_rate = UnitManeuver.wheel_gait_rate(
				pivot_rate, jog_speed * _formed_turn_gait_frac(), _pivot_arm(extents))
		# wheel_gait_rate alone only bounds the corner man's TANGENTIAL footspeed -- a
		# purely geometric limit that says nothing about whether a body actually
		# CRUISING at speed could physically achieve that turn. Redirecting a body's own
		# (much larger, march-speed) velocity at this angular rate demands a centripetal
		# acceleration of _current_speed * pivot_rate; past a jog/sprint cruise this can
		# exceed the unit's own body_accel long before the corner man's footspeed cap
		# ever binds -- exactly the gap a sustained chase or a routing/terrain-detouring
		# pursuit keeps re-triggering, since the target's own motion re-aims steer_dir
		# again before the block has finished turning onto the last one. A pivot that
		# outpaces what an accelerating body can track doesn't blob outright (the soldier
		# bodies still arrive under their own bounded force) but the whole formation
		# lags the swinging slot grid by a growing amount the longer the mismatch
		# persists -- a real, cumulative shear, not a one-tick artifact.
		#
		# Gated to genuinely SPRINTING (current_speed strictly past this unit's own
		# jog_speed) -- not applied at walk/jog. At or below jog_speed, wheel_gait_rate's
		# own pace (jog-bounded by construction) already sits within what the unit's real
		# body_accel affords for any formation this game spawns, so this cap has nothing
		# to correct there and would only be an unmotivated extra brake on an ordinary
		# march. Verified against a default 120-soldier Infantry unit at plain walk pace
		# (accel 30 wu/s^2, walk_speed 26 wu/s, pivot_radius ~70 wu): the required
		# centripetal accel for wheel_gait_rate's own rate there is ~18.5 wu/s^2, safely
		# under the unit's 30 wu/s^2 budget, so this cap must not bind at that speed --
		# gating on jog_speed guarantees it structurally can't, rather than relying on
		# TURN_ACCEL_BUDGET_FRACTION alone to happen to come out loose enough. Cap the
		# pivot, once sprinting, at a share (TURN_ACCEL_BUDGET_FRACTION) of the same
		# body_accel floor SoldierBodies.step() uses for arrival -- so the ANCHOR never
		# demands a sharper turn than its own bodies could physically hold, and the
		# remaining share stays free for each soldier's OWN arrival correction to the
		# (still-swinging) slot, instead of the two competing for the exact same
		# acceleration every tick.
		if _current_speed > jog_speed:
			var turn_body_accel: float = maxf(accel, SoldierBodies.BODY_ACCEL_FLOOR) * TURN_ACCEL_BUDGET_FRACTION
			pivot_rate = minf(pivot_rate, UnitManeuver.max_turn_rate_for_speed(turn_body_accel, _current_speed))
		# One drill at a time: while its files fall back or come up the men in front hold their ground, so a
		# block that turned would swing about its front, and its rear into those beside it.
		var turned_before: float = _facing_turn_step
		if not FallBackLanes.under_way(self):
			_rotate_facing_toward(steer_dir, delta, pivot_rate)
		if wheels_on:   # still the same wheel, if contact comes back or this march's next tick asks
			_combat_wheel_tick = Engine.get_physics_frames()
			_combat_wheel_enemy_uid = closes_on.uid
			_combat_wheel_bearing = steer_dir.angle()
			_combat_wheel_rate = (_facing_turn_step - turned_before) / delta if delta > 0.0 else 0.0
	elif orderly or formed_turn:
		# Ranks left askew by a wide turn come square to meet a foe. A block keeping by a friend can turn
		# wide again and again on the way, and squaring after each turn would swing its ranks to and
		# fro, so they wait until it has a foe to close on. (A drilled block then pivots onto him as a
		# formation instead, above, and keeps what that friend march left askew.)
		_reface(steer_dir, closes_on != null and not orderly and not is_cavalry)
	else:
		_face_dir(steer_dir)
	var effective_speed: float = _current_speed * terrain_speed \
			* WaterUnderfoot.lead_pace(self, position, dir, _current_speed)
	# Turn-before-march: while centre-pivoting a formed march, scale the advance by how
	# far the unit has come onto its heading. A sharp turn (e.g. a 180° pivot to a rear
	# destination) nearly halts and pivots, then accelerates as it aligns -- so it
	# never slides backwards/sideways at speed. Full speed once within ~60 deg of the
	# heading; side-steps are exempt (they march at a fixed walk perpendicular), and so
	# is an undisciplined/in-haste march (it never pivots, so there's nothing to wait on).
	if pivot_as_formation and not maneuvering:
		var square: float = facing.dot(steer_dir)
		# On its way through a gap it turns where the way turns, and only then goes on: its front is as wide
		# as the gap allows, and the ranks behind it run deep.
		var least: float = cos(gap_turn_within) if in_gap else 0.0
		effective_speed *= clampf((square - least) * 2.0 / (1.0 - least), 0.0, 1.0)
	# Orderly (player-move / disengage) marches yield to contact: the kinematic
	# drive must not keep commanding the block through an enemy whose bodies are
	# already resisting, or the rear ranks compress into the arrested front.
	# Combat approaches (formed_turn, not orderly) still close -- they have to
	# cover the gap between either-side contact range and this unit's own
	# in_contact gate, then _press_into takes over once fighting. Yielding those
	# would stall a shorter-reach charger short of its own strike range.
	var travel_dir: Vector2 = dir
	var travel_frac: float = 1.0
	var goes_first: Unit = FordTurn.waits_for(self, point) if orderly else null
	if goes_first != null:
		_held_up_by = goes_first.uid
	if goes_first != null or over_water and not round_by.is_finite() and RiverCrossing.at_the_brink(self, dir):
		_current_speed = 0.0   # the front men stand; each man sheds his own way at his own rate
		state = State.MOVING
		_moved_last_frame = true
		_approach_velocity = FordTurn.standing_back(self, point, goes_first)
		position += _approach_velocity * delta
		return
	if orderly and _in_enemy_contact:
		var leftover: Vector2 = _yield_step_away_from_contact(dir)
		var leftover_len: float = leftover.length()
		if leftover_len < 0.0001:  # tuned in wu
			# Fully into contact: bleed commanded speed at the arrival brake rate
			# (same friction as standing on the ordered point). Flag still-moving
			# so the idle-coast block below cannot step forward into contact on
			# this tick or rebuild travel_dir from facing when velocity hits zero.
			_current_speed = move_toward(_current_speed, 0.0, arrival_brake_rate() * delta)
			state = State.MOVING
			_moved_last_frame = true
			_approach_velocity = Vector2.ZERO
			position.x = clampf(position.x, field_bounds.position.x, field_bounds.end.x)
			position.y = clampf(position.y, field_bounds.position.y, field_bounds.end.y)
			return
		travel_dir = leftover / leftover_len
		travel_frac = leftover_len
	# Inbound clamp: never step PAST the immediate goal point in a single tick -- the
	# same post-step guard the soldier-body arrival uses. Without it a fast unit whose
	# per-tick step exceeds the remaining distance crosses the point, the direction
	# flips, and it oscillates around the destination instead of settling on it. A
	# braking march additionally caps the step at the remaining distance to the FINAL
	# destination: near the target the pathfinding node can sit past the exact ordered
	# point, and stepping to the node would cross it. The recorded charge velocity below
	# stays the unclamped speed -- landing ON a target must not bleed the impact.
	var advance: float = minf(effective_speed * travel_frac * delta, to.length())
	if braking_to_stop:
		advance = minf(advance, dist_to_stop)
	position += travel_dir * advance
	# A non-routing unit stops at the field's own edge -- the retreat margin is for a
	# ROUTING unit to flee into (see Unit.retreat_bounds / _process_rout), not a place a
	# pursuer can follow it. This is the only thing that stops a unit chasing a routing
	# enemy from crossing into the margin after it: field_bounds is the same rect used
	# for skirmisher kiting (FIELD), just enforced here for ordinary chase/move movement.
	position.x = clampf(position.x, field_bounds.position.x, field_bounds.end.x)
	position.y = clampf(position.y, field_bounds.position.y, field_bounds.end.y)
	state = State.MOVING
	_moved_last_frame = true
	# Charge velocity; terrain-scaled so forest reduces the charge bonus (intentional — can't sprint in trees).
	_approach_velocity = travel_dir * effective_speed * travel_frac


## Lean into a melee: nudge the position toward `point` WITHOUT flipping to MOVING or
## carrying a charge velocity. Unlike _move_to, it leaves `state` (FIGHTING) and
## `_approach_velocity` untouched — a grinding melee mustn't re-charge every strike,
## and the cavalry's one-shot impact velocity must survive the cooldown wait. The
## separation / engaged-enemy front-rank floor counters the press, so the line settles
## at body contact instead of trading blows at arm's length.
## When pressing a fleeing target (pressing_router is true), press at routing_melee_press_fraction
## (default 1.0) rather than the standing melee fraction so the pursuer keeps pace with the fleeing body.
## Advances are clamped to the remaining distance so a full-speed routing press never steps past the target point in one tick and oscillates.
func _press_into(point: Vector2, delta: float, pressing_router: bool = false) -> void:
	var to: Vector2 = point - position
	if to.length_squared() < 1.0:
		return
	var frac: float = routing_melee_press_fraction if pressing_router else melee_press_fraction
	var dist: float = to.length()
	frac *= WaterUnderfoot.block_pace(self, to / dist, move_speed * frac)
	var step: float = minf(move_speed * frac * delta, dist)
	position += to / dist * step
	# Same field-edge stop as _move_to: a non-routing unit doesn't follow a routing
	# enemy into the retreat margin, even while pressing a lean into melee contact.
	position.x = clampf(position.x, field_bounds.position.x, field_bounds.end.x)
	position.y = clampf(position.y, field_bounds.position.y, field_bounds.end.y)


func _face(point: Vector2) -> void:
	_face_dir(point - position)


# Per-tick memo for _adjacent_engaged_enemy_units(), the same (frame -> result) idiom
# _engaged_indices_cache uses: the scan is cheap per call (it walks the regiment-level
# candidate list, not a per-soldier one), but MULTIPLE_ENGAGE's own call sites
# (_face_for_action, the frontage reflow, and the strike-target cycling, all in _think())
# can all fire in the same tick, so memoizing avoids recomputing the identical answer for
# each one. A frame-keyed cache, not captured
# by to_snapshot_dict/restore (see that function's own "what's deliberately NOT captured"
# note) -- it regenerates on the next tick exactly like a freshly spawned unit's would.
var _adjacent_engaged_cache: Array[Unit] = []
var _adjacent_engaged_cache_frame: int = -1

## Distinct enemy Unit instances currently in melee contact with this regiment --
## i.e. close enough for genuine simultaneous engagement, not merely detected at long range.
## Read off the men as the fight decision reads them (in_melee_contact); for a pair with a
## routing side or with no men to read, "contact range" is melee reach plus both bodies'
## collision radii (maxf(attack_range, other.attack_range) + RADIUS + other.RADIUS, plus
## MeleeFrontLine.contact_extension for a pair in frontal or side contact), the symmetric form of
## the reach-plus-radii rule the other contact checks in this file use, rather than inventing
## a second distance rule for what "adjacent" means.
##
## Queried from _adjacent_candidates(): the same broad-phase population _separate() itself
## scans (living units and routers, filtered here to a different, non-DEAD, enemy team), plus
## every foe whose men met this regiment's, however far off its centre stands. Used
## by MULTIPLE_ENGAGE's facing-hold (_face_for_action) and frontage-widening
## (_multiple_engage_reflow) logic to tell whether this unit is genuinely fighting more than
## one opponent at once -- not stance-specific itself, just the shared "who's actually
## pressing me right now" query both of that stance's effects need.
func _adjacent_engaged_enemy_units() -> Array[Unit]:
	var frame: int = Engine.get_physics_frames()
	if _adjacent_engaged_cache_frame == frame:
		return _adjacent_engaged_cache
	if not is_inside_tree():
		return _adjacent_engaged_cache
	var out: Array[Unit] = []
	for o in _adjacent_candidates():
		var other := o as Unit
		if other == null or other == self or other.state == State.DEAD:
			continue
		if other.team == team:
			continue
		var contact: float = maxf(attack_range, other.attack_range) + RADIUS + other.RADIUS
		if in_melee_contact(other, contact, position.distance_squared_to(other.position)):
			out.append(other)
	_adjacent_engaged_cache = out
	_adjacent_engaged_cache_frame = frame
	return out


## The units _adjacent_engaged_enemy_units tests: the separation broad phase's population near this
## regiment (_separation_candidates), and every foe one of whose men stood in reach of one of this
## regiment's as the units began to act (_met, off the marks), wherever its centre stands, since
## the broad phase's radius is a regiment's and a deep block's front ranks meet a foe's far outside
## it. The two men of a meeting pair note it on both units (ManReach.meet), a runner filed for no one
## included, so _met alone lists every pair _men_meet reads as meeting.
func _adjacent_candidates() -> Array:
	var near: Array = _separation_candidates(true)
	if not reads_men_this_frame() or _met.is_empty():
		return near
	var out: Array = near.duplicate()
	for id: int in _met:
		var u := instance_from_id(id) as Unit
		if u != null and not out.has(u):
			out.append(u)
	return out


# MULTIPLE_ENGAGE's frontage-widening cooldown: minimum ticks between two automatic
# set_frontage() calls this stance drives, so a target file count that's still settling
# (enemy formations reflow constantly under casualties/pressure) doesn't retrigger a reshape
# every tick. ~1 real second at the sim's fixed 60 Hz physics rate.
const MULTIPLE_ENGAGE_FRONTAGE_COOLDOWN_TICKS: int = 60

# MULTIPLE_ENGAGE's minimum file-count delta worth re-widening for. A target that differs
# from the current frontage by only one file is noise (enemy formations reflow constantly),
# not a real "another opponent joined the fight" moment.
const MULTIPLE_ENGAGE_FRONTAGE_HYSTERESIS: int = 1

## While genuinely fighting 2+ distinct adjacent enemy units at once (`adjacent`, from
## _adjacent_engaged_enemy_units()), widen this regiment's own frontage to roughly match the
## combined width of every adjacent enemy, so its line can actually reach all of them instead
## of presenting a narrower front than the fight has grown to. `enemy.formation_files(enemy.
## soldiers)` (not UnitFormation.frontage) reads each enemy's file count the same way
## _settle_engage_turn's own MATCH_TARGET branch already does, so a squared (SQUARE/
## SCHILTRON) adjacent enemy is matched by its real square file count rather than the wide-
## line frontage its soldiers aren't standing on.
##
## Debounced via _last_reshape_tick -- the tick stamp set_frontage() already records on every
## actual reshape, reused here rather than adding a second, parallel cooldown field, since it
## already records exactly what this needs: how long it's been since this regiment's frontage
## last actually changed. No-ops (frontage untouched) below 2 adjacent enemies, so a normal
## single-opponent fight under this stance looks identical to today.
func _multiple_engage_reflow(adjacent: Array[Unit]) -> void:
	if adjacent.size() < 2:
		return
	var target_files: int = 0
	for enemy in adjacent:
		target_files += enemy.formation_files(enemy.soldiers)
	target_files = clampi(target_files, 1, maxi(1, max_soldiers))
	var current_files: int = formation_files(soldiers)
	if abs(target_files - current_files) <= MULTIPLE_ENGAGE_FRONTAGE_HYSTERESIS:
		return
	if _last_reshape_tick >= 0 \
			and Engine.get_physics_frames() - _last_reshape_tick < MULTIPLE_ENGAGE_FRONTAGE_COOLDOWN_TICKS:
		return
	set_frontage(target_files)


## FLANKING_MANEUVER's default wing wrap file count (additional files beyond enemy frontage).
var flanking_maneuver_wrap_files: int = 4

## FLANKING_MANEUVER's frontage-widening cooldown in physics frames.
var flanking_maneuver_cooldown_ticks: int = 60

## FLANKING_MANEUVER's frontage hysteresis deadband: deltas <= this value (1 file) are ignored; deltas >= 2 trigger reflow.
var flanking_maneuver_hysteresis: int = 1

## FLANKING_MANEUVER stance: reflow this unit's frontage outward past the opposing unit's
## frontage (`enemy`), widening files so the outer ranks extend past the enemy line to
## wrap around its flanks.
func _flanking_maneuver_reflow(enemy: Unit = null, wrap_files: int = flanking_maneuver_wrap_files, cooldown_ticks: int = flanking_maneuver_cooldown_ticks, hysteresis: int = flanking_maneuver_hysteresis) -> void:
	if enemy == null:
		return
	var enemy_files: int = enemy.formation_files(enemy.soldiers)
	var target_files: int = clampi(enemy_files + wrap_files, 1, maxi(1, max_soldiers))
	var current_files: int = formation_files(soldiers)
	if abs(target_files - current_files) <= hysteresis:
		return
	if _last_reshape_tick >= 0 \
			and Engine.get_physics_frames() - _last_reshape_tick < cooldown_ticks:
		return
	set_frontage(target_files)

## Face `point` for an engage/attack action against `enemy_unit` (the target the turn is
## bringing the front to bear on; kept so the settle step can reshape toward it under
## MATCH_TARGET -- see engage_reshape_mode). A small heading correction snaps (stays
## responsive at close quarters); a large swing (>ENGAGE_TURN_THRESHOLD, ~a quarter-turn or
## more) turns the men in place gradually instead — the line pivots to bring its front to bear
## without the grid collapsing and re-expanding. Returns whether the unit is faced enough to
## fight this tick (true when snapping, or once a turn has closed to within
## ENGAGE_TURN_FIGHT_TOLERANCE); the caller withholds the strike while still turning. Reuses
## the drill turns' arrival-freeze + _formation_angle-absorb, so the bodies hold their ground.
func _face_for_action(point: Vector2, delta: float, enemy_unit: Unit = null) -> bool:
	FacesFront.note(self)
	# An omnidirectional formation (Square/Schiltron) presents no weak facing, so it never
	# needs to turn the whole grid to bring a "front" to bear on one specific attacker --
	# every side already stands ready. Skipping the engage-turn here isn't just an
	# optimization: with a real committed enemy, `dir` tracks that foe's bearing exactly,
	# and a crowded multi-attacker press can genuinely swing that bearing 100+ degrees in
	# a second or two as bodies jostle -- turning to chase it would drag every soldier's
	# target slot through that same arc, visible as the formation sweeping/soldiers
	# "flying" even with a single, stably-committed target. Treat the unit as always
	# faced; strike()/shoot() proceed on whatever heading the square is already holding.
	if in_square():
		# A unit can switch to Square mid-turn -- ORDER_FORMATION_ONLY's set_formation()
		# doesn't touch engage-turn state -- while an engage-turn armed before it squared is
		# still in progress. Without settling it here, every later call takes this early
		# return and _engage_turn_target is never cleared by anything else: it stays stuck
		# non-zero forever, which permanently freezes SoldierBodies.step's slot-approach term
		# (via is_maneuver_turning()) -- the squared body never eases onto its new slots.
		if _engage_turn_target != Vector2.ZERO:
			_settle_engage_turn()
		return true
	# MULTIPLE_ENGAGE, once genuinely fighting 2+ distinct adjacent enemy units at once: hold
	# the current facing instead of turning to bring the front to bear on whichever single foe
	# `point`/target_enemy currently resolves to. With several attackers already pressing from
	# different bearings, chasing any one of their headings would whipsaw the whole grid toward
	# whoever `dir` happens to point at this tick -- the same crowded-multi-attacker swing
	# in_square()'s own comment above describes, just without that formation's omnidirectional
	# brace to justify never turning at all. Below 2 adjacent enemies (still approaching, or
	# only one opponent in contact so far), fall through unchanged so a normal single-opponent
	# fight under this stance looks identical to any other stance.
	if order_mode == ORDER_MULTIPLE_ENGAGE and _adjacent_engaged_enemy_units().size() >= 2:
		if _engage_turn_target != Vector2.ZERO:
			_settle_engage_turn()
		return true
	# FLANKING_MANEUVER, while in active melee combat with the enemy: hold the line facing so the unit
	# maintains its forward engagement while the outer wings envelop the enemy flanks,
	# rather than rotating off-axis as wing soldier collisions jostle.
	if order_mode == ORDER_FLANKING_MANEUVER and state == State.FIGHTING:
		if _engage_turn_target != Vector2.ZERO:
			_settle_engage_turn()
		return true
	# A routed enemy shows no front to bring this one to bear on: his men run each his own way,
	# and their centre (SoldierBodies' readout of a router) can stand among this block's ranks,
	# where a bearing to it names no front. Only a unit following the rout turns onto it: horse
	# riding it down (SoldierPursuitStep.is_pursuing) or a block whose target it is
	# (SoldierFootPursuit), and only while their centre stands clear of its own block
	# (RoutedFront, which says what would replace it). With that centre among its ranks
	# it keeps its heading too. Any other unit keeps its heading, and its men strike the routed
	# men in their reach.
	# TODO(#1996): a man is a runner by what he does, not by his regiment's state.
	if enemy_unit != null and enemy_unit.state == State.ROUTING:
		var follows: bool = SoldierPursuitStep.is_pursuing(self) or target_enemy == enemy_unit
		if follows:
			point = RoutedFront.point(self, enemy_unit)
		if not follows or point == Vector2.INF:
			if _engage_turn_target != Vector2.ZERO:
				_settle_engage_turn()
			return true
	var dir: Vector2 = point - position
	if dir.length_squared() < 0.0001:
		return true
	var offset: float = absf(angle_difference(facing.angle(), dir.angle()))
	# A foe who stands near the middle of a foot block: the bearing from the middle of the block to
	# him names no front, and flips from side to side as he shifts a step, so the block turns to him
	# by neither a wide turn nor a small one, and does not wait to strike. It keeps its heading, and
	# the men within reach of him strike at once. Turned to him by small steps, its heading would
	# stand far off its ranks when he is dead, and the whole block would wheel to square with it. A
	# foe among the ranks further out, at the back of a wide line, still has a side he stands on, and
	# the block turns to him: one that gives ground before him would otherwise do it with its back to
	# him, and not get away.
	if _in_enemy_contact and _turns_man_by_man() and _enemy_at_own_middle(enemy_unit):
		if _engage_turn_target != Vector2.ZERO:
			_settle_engage_turn()
		return true
	# Already turning: keep rotating toward the (possibly moved) target and settle on arrival.
	if _engage_turn_target != Vector2.ZERO:
		_engage_turn_target = dir.normalized()
		_engage_turn_enemy = enemy_unit
		if _advance_turn(_engage_turn_target, delta):
			_settle_engage_turn()
		return absf(angle_difference(facing.angle(), dir.angle())) <= ENGAGE_TURN_FIGHT_TOLERANCE
	# Small offset: snap and fight now. In a foot block at grips each man turns to the foe where he
	# stands: the snap is folded into _formation_angle (_face_dir's absorb), so the heading comes
	# round while the slot grid stays under the men. Turned with the heading, the grid would swing
	# every place about the middle of the block at once, and the men at its corners would leave the
	# ground they fight on to walk after their places; a foe working round among the ranks would
	# wind it round under them. The heading is not held back, so nothing is stored to give back
	# later: the fold left behind (counted in _absorbed_fold) is squared on its own, a bounded turn
	# at a time, on every tick the block is out of contact (_bleed_absorbed_fold), or with the rest
	# of the fold by an order (_square_fold_for_order) or the rally. A later engage settle or
	# snap, or an order's re-square cut short, drops the count, and then only an order, the rally,
	# foot marching on a foe (_reface) or a later march's lag folded against it
	# (_count_fold_to_square) squares the fold.
	# Archers who loose at a foe moving across them do the same: each man turns where he stands,
	# and the block does not wheel after its mark.
	# A block whose men keep on each other and which is still closing on a foe turns its grid after
	# its heading only as fast as its men can follow (_reface).
	# Every other small re-face turns the grid with the heading. A troop of horse keeps its own front
	# to follow, since no man can turn his mount in its place in the press. A troop of
	# horse in contact turns the two together as a bounded wheel (_wheel_combat_reface), so its
	# deep grid never turns faster than the riders on its corners can follow.
	if offset <= ENGAGE_TURN_THRESHOLD:
		if _loosing or (_in_enemy_contact and _turns_man_by_man()):
			_face_dir(dir, true)
		elif _in_enemy_contact:
			return _wheel_combat_reface(dir, offset, delta, enemy_unit)
		elif can_keep_relationally():
			_reface(dir)
		else:
			_face_dir(dir)
		return true
	# A wheel that ran on the tick before onto this same enemy, standing among its ranks, keeps
	# wheeling past ENGAGE_TURN_THRESHOLD rather than stopping to turn in place
	# (_wheel_combat_reface says why).
	if _in_enemy_contact and _combat_wheel_running(enemy_unit, dir) \
			and _combat_wheel_applies(enemy_unit) and _enemy_inside_own_footprint(enemy_unit):
		return _wheel_combat_reface(dir, offset, delta, enemy_unit)
	# Large offset: begin a turn-in-place. Men hold their positions (arrival frozen) while
	# facing rotates; the strike is withheld until the front comes to bear. Capture the
	# pre-turn frontage and the enemy now, before anything reshapes or the target changes.
	_engage_turn_start_facing = facing
	_engage_turn_target = dir.normalized()
	_engage_turn_old_files = formation_files(soldiers)
	_engage_turn_enemy = enemy_unit
	if _advance_turn(_engage_turn_target, delta):
		_settle_engage_turn()
	return absf(angle_difference(facing.angle(), dir.angle())) <= ENGAGE_TURN_FIGHT_TOLERANCE


## Turn the heading of a cavalry block in enemy contact `offset` (rad) onto `dir` as a bounded
## wheel, and return whether the block is faced enough to strike. The slot grid is laid out
## from the heading, so it turns with it. A snap (_face_dir) turned the whole grid about the
## anchor in one tick while the riders, held in the press, stayed where they stood: a troop of
## horse stands deep, so its corner slot moved its radius times the turn at once, and a troop
## that swung onto its enemy that way could leave the fight formed but with its grid far off
## its riders. The wheel turns at most bounded_turn_rate, the rate at which the corner slot
## sweeps sideways at jog_speed, the pace the riders close on a moving slot, and its rate
## builds and sheds at bounded_turn_accel (bounded_turn_step), as the other bounded grid turns
## do, through zero when the bearing crosses to the heading's other side. The rate carries
## from one tick to the next in _combat_wheel_rate while the wheel runs on consecutive ticks
## onto the same enemy, or onto another close beside it (_combat_wheel_running), and starts
## from rest otherwise; it records the turn actually made, after any hold
## _rotate_facing_toward applies for an order's re-square (_hold_pivot_for_resquare).
## Like a turn in place (_advance_turn), the block withholds its blows while its heading is more
## than ENGAGE_TURN_FIGHT_TOLERANCE off the enemy, with two exceptions. It strikes an enemy whose
## centre stands inside the block's own footprint (_enemy_inside_own_footprint): the bearing from
## the anchor to a point among the ranks names no front. And it strikes while the wheel is
## falling behind (_combat_wheel_behind): an enemy sweeping round the block as fast as the
## heading can follow it would otherwise hold the heading a constant angle behind it and the
## blows withheld for as long as the fight lasts. The wheel starts falling behind once its
## offset after this tick's turn stands more than a band above the nearest it has come, and
## stops once the offset has come back more than the band below the furthest behind it fell, so
## a wheel catching up again holds its blows as it comes round. A wheel onto a different enemy
## away from the old bearing, or an offset that grew further in one tick than the band, starts
## the judging afresh, as a new re-face would. The band is combat_reface_snap_turn, a margin
## for the jostling of a press: judged tick by tick instead, against the offset one tick
## before, each tick the bearing wandered away let the blow through while the wheel was still
## closing on it, so jitter alone struck about every other tick. The offset to an enemy whose
## centre stands among the ranks usually grows less than the band in a tick, but now and then
## more, and each such tick restarts the judging; that costs nothing, since the block strikes
## such an enemy anyway. Onto an enemy outside the footprint, as a square beside the one just
## fought is, a restart holds the blows until the wheel falls behind again or comes round.
## A wheel still running (_combat_wheel_running) keeps running once its offset passes
## ENGAGE_TURN_THRESHOLD, rather than stopping to turn in place, while the enemy's centre stands
## inside the troop's own footprint (_face_for_action). That is where a wheel falls so far
## behind: the bearing to a point a few tens of wu from the anchor can run away faster than the
## wheel can turn, as it does for ticks on end in a deep troop's press.
## A turn in place there swung the heading round at the drill rate with the strike withheld,
## though the enemy stood among the ranks, and left the grid folded where the riders stood. A
## snap would swing the grid about the anchor, which is what the wheel exists to stop. The
## wheel keeps the grid turning with the heading at the bounded rate, and keeps striking an
## enemy among its ranks. Any other re-face past the threshold turns in place, as before: onto
## a new enemy, onto one outside the footprint, or onto one the troop no longer wheels onto.
## An enemy inside the footprint is still wheeled toward, rather than folded into the grid as a
## foot block folds its re-faces (_face_dir's absorb): a troop of horse with enemies among it
## keeps its own front to follow them, and folding would hold its grid where its riders stand
## while its heading went round, leaving the troop to fight with its ranks turned off its front.
## Some re-faces still snap, each for its own reason:
## - one within combat_reface_snap_turn, the margin for the jostling of a press: wheeling such
##   small corrections held the heading back off its enemy for the whole melee;
## - one onto a routing enemy: a pursuer in contact has to keep its front on a quarry that turns
##   away from it as fast as it flees, or it lands few blows and the router gets away;
## - one by a far-tier block, which has no bodies on its slots.
## A re-face onto a square or schiltron wheels like any other. Snapped, it fed on itself: the turn
## threw the places of a deep troop sideways, the riders went after them, the troop's middle went
## with the riders, and the bearing to the square swung further than the turn had closed.
## A gate on the bearing's own rate (snap whenever the contact bearing moves faster than the
## wheel can follow) was measured instead of the rule for routers and did not serve it: a router's
## contact point does not always move that fast, and a deep troop's bearing to an enemy pressed
## against it does, so the gate snapped most of the re-faces the wheel exists for.
func _wheel_combat_reface(dir: Vector2, offset: float, delta: float, enemy_unit: Unit = null) -> bool:
	var tick: int = Engine.get_physics_frames()
	var followed: bool = _combat_wheel_running(enemy_unit, dir)
	_combat_wheel_tick = tick
	_combat_wheel_enemy_uid = enemy_unit.uid if enemy_unit != null else -1
	_combat_wheel_bearing = dir.angle()
	if offset <= combat_reface_snap_turn or not _combat_wheel_applies(enemy_unit):
		_combat_wheel_rate = 0.0
		_combat_wheel_offset = 0.0
		_combat_wheel_last_offset = 0.0
		_combat_wheel_behind = false
		_combat_wheel_tick = -2   # a snap ends the wheel: the next one starts from rest
		_face_dir(dir)
		return true
	var radius: float = _formation_local_half_extents().length()
	var diff: float = angle_difference(facing.angle(), dir.angle())
	var rate: float = bounded_turn_step(_combat_wheel_rate if followed else 0.0, diff,
			bounded_turn_rate(radius), bounded_turn_accel(radius), delta)
	var step: float = rate * delta
	if signf(step) == signf(diff) and absf(step) > absf(diff):
		step = diff   # arrives this tick
	var before: float = _facing_turn_step
	if step != 0.0 and delta > 0.0:
		_rotate_facing_toward(Vector2.from_angle(facing.angle() + step), delta,
				absf(step) / delta)
	_combat_wheel_rate = (_facing_turn_step - before) / delta if delta > 0.0 else 0.0
	var after: float = absf(angle_difference(facing.angle(), dir.angle()))
	var band: float = combat_reface_snap_turn
	if not followed or offset > _combat_wheel_last_offset + band:
		# A new wheel, or an offset that grew further from the heading in one tick than the
		# band: judge from here, as a fresh re-face would.
		_combat_wheel_behind = false
		_combat_wheel_offset = after
	elif _combat_wheel_behind:
		_combat_wheel_offset = maxf(_combat_wheel_offset, after)   # the furthest behind
		if after < _combat_wheel_offset - band:
			_combat_wheel_behind = false   # catching up again
			_combat_wheel_offset = after
	else:
		_combat_wheel_offset = minf(_combat_wheel_offset, after)   # the nearest it has come
		if after > _combat_wheel_offset + band:
			_combat_wheel_behind = true   # falling behind
			_combat_wheel_offset = after
	_combat_wheel_last_offset = after
	return after <= ENGAGE_TURN_FIGHT_TOLERANCE or _combat_wheel_behind \
			or _enemy_inside_own_footprint(enemy_unit)


## Whether this block's combat wheel ran on the tick before and carries on toward `dir`: onto
## the same `enemy_unit`, or onto another one whose bearing lies within
## combat_reface_snap_turn of the one it ran toward. A block holding its ground against two
## enemies pressed side by side can have its target flip between them tick to tick as the men
## jostle; their bearings then lie close together, and restarting the wheel from rest on every
## flip held the heading all but still.
func _combat_wheel_running(enemy_unit: Unit, dir: Vector2) -> bool:
	if _combat_wheel_tick != Engine.get_physics_frames() - 1:
		return false
	if _combat_wheel_enemy_uid == (enemy_unit.uid if enemy_unit != null else -1):
		return true
	return absf(angle_difference(_combat_wheel_bearing, dir.angle())) <= combat_reface_snap_turn


## Whether a re-face in enemy contact onto `enemy_unit` is one this block wheels rather than
## snaps, whatever its size (_wheel_combat_reface lists why each other case snaps): a close-tier
## troop of horse facing an enemy that is not routing.
func _combat_wheel_applies(enemy_unit: Unit) -> bool:
	return tier != FormationTier.FAR and is_cavalry and not (enemy_unit != null
			and enemy_unit.state == State.ROUTING)


## Whether `enemy_unit`'s centre stands inside this block's own slot footprint (its half extents
## in its grid's frame, about the anchor).
func _enemy_inside_own_footprint(enemy_unit: Unit) -> bool:
	if enemy_unit == null:
		return false
	var half: Vector2 = soldier_block_half_extents()
	var local: Vector2 = (enemy_unit.position - position).rotated(-soldier_block_world_angle())
	return absf(local.x) <= half.x and absf(local.y) <= half.y


## Whether `enemy_unit`'s centre stands so near the middle of this block that the bearing to him
## names no front: nearer than the block is deep or wide to either side of its middle, whichever is
## less. Measured by distance alone, so it reads the same however far a turn has come.
func _enemy_at_own_middle(enemy_unit: Unit) -> bool:
	if enemy_unit == null:
		return false
	var half: Vector2 = soldier_block_half_extents()
	return position.distance_to(enemy_unit.position) <= minf(half.x, half.y)


## Whether the men of this unit, fighting, turn to a foe each on his own ground: any foot block. A
## turn of the whole grid about its middle would march the men at its corners off the ground they
## fight on, and the block after them. Horse can't turn a mount in its place in the press, and the
## far tier has no men to turn, so both go on turning as one body.
func _turns_man_by_man() -> bool:
	return not is_cavalry and tier != FormationTier.FAR


## Finish an engage turn-in-place: fold the rotation into _formation_angle (so the men keep
## their world positions and the block presents its new front without surging) and clear the
## turn state. Shares the settle math with the quarter-turn. Then, per engage_reshape_mode,
## optionally layers a frontage reshape on top of the turn that just completed -- RECREATE_WIDTH
## restores the file count the unit had before the turn, MATCH_TARGET adopts the enemy's own
## file count. Both go through set_frontage(), the SAME grid-op a manual [ / ] resize uses, so
## the bodies ease into the reshaped slots via the arrival dynamics (no teleport, no surge)
## instead of a new mechanism. KEEP_NEW_FRONTING (the default) reshapes nothing, matching the
## shipped MVP behavior exactly.
##
## Deliberately does NOT touch _formation_mirror_x. The _formation_angle fold above exists
## specifically to hold `ang` (soldier_world_slots' rotation) INVARIANT across the facing
## change -- that's what "the men keep their world positions... without surging" means.
## `_formation_mirror_x` doesn't affect whether `ang` is invariant (a mirrored slot rotated by
## the same `ang` is just as stable a mapping as an unmirrored one), so leaving it alone here
## preserves the no-surge guarantee. Forcing it to a new value in this same tick flips every
## off-centre soldier's target sign for that one tick even though `ang` itself didn't change:
## the exact point-reflection/flank-swap bug this file's countermarch fix exists to eliminate,
## just triggered by an engage re-face instead of a reform (reachable whenever a unit engages
## combat mid-march after a countermarched reform, since the mirror flag stays true through
## that march). The reshape branches above do take the mirror off, but without moving anyone:
## set_frontage() first bakes a standing mirror into the assignment (_bake_formation_mirror),
## which clears _formation_mirror_x, toggles _fallback_mirror_x and negates the anchor shift
## while leaving every man's slot exactly where it was, and only then changes the file COUNT.
## So a reshape still relabels slots the way any reshape does, and the bake adds no flank swap.
func _settle_engage_turn() -> void:
	var turned: float = angle_difference(_engage_turn_start_facing.angle(), facing.angle())
	_formation_angle = wrapf(_formation_angle - turned, -PI, PI)
	_drill_turn_fold = 0.0   # the fold no longer comes from drills alone
	_absorbed_fold = 0.0   # nor from absorbs alone (_bleed_absorbed_fold)
	_engage_turn_target = Vector2.ZERO
	_render_dirty = true
	match engage_reshape_mode:
		EngageReshapeMode.RECREATE_WIDTH:
			if _engage_turn_old_files > 0:
				set_frontage(_engage_turn_old_files)
		EngageReshapeMode.MATCH_TARGET:
			var enemy: Unit = _engage_turn_enemy
			if enemy != null and is_instance_valid(enemy) and enemy.state != State.DEAD:
				# formation_files (not UnitFormation.frontage) so a hollow-square enemy
				# (SQUARE/SCHILTRON) is matched by its actual square file count, the same
				# accessor the RECREATE_WIDTH branch above uses for the acting unit's own
				# pre-turn frontage.
				set_frontage(enemy.formation_files(enemy.soldiers))
	_engage_turn_old_files = 0
	_engage_turn_enemy = null


## Snap `facing` to `dir` instantly. Unless `absorb` is set (see below), a change up to
## FACING_SNAP_ABSORB_THRESHOLD is not absorbed here, so soldier_world_slots' facing-relative
## grid turns about the anchor by the whole change in one tick; a march that corrects its
## heading tick by tick without a formed pivot goes through _reface instead, which keeps the
## grid where the men stand and lets it follow at a bounded rate. A combat re-face
## (_face_for_action) and a form-up hold still snap here (a form-up reshapes its frontage in
## the same tick), except a foot block's combat re-face at grips, which sets `absorb`,
## and a cavalry block's in enemy contact larger than combat_reface_snap_turn, which wheels the
## heading and grid together at a bounded rate instead (_wheel_combat_reface).
## A LARGE snap (e.g. an idle unit's
## very first move order firing while it still faces its spawn heading, or a combat chase
## target appearing behind it) would instead swap every slot to the opposite side of the
## block in one tick --
## _formation_angle absorbs the jump the same way a completed drill turn does, so
## soldier_world_slots reproduces each body's own pre-snap slot under the new facing and no
## soldier surges across the formation. Unlike the drill turns, this is a same-tick snap, not
## an animated turn-in-place -- a combat/chase re-face must stay responsive, only the
## resulting slot-swap churn is what's being suppressed.
##
## Deliberately does NOT touch _formation_mirror_x, for the same reason
## _settle_engage_turn() doesn't: this fold holds `ang` invariant across the snap, and
## _formation_mirror_x has no bearing on whether `ang` is invariant, so leaving it alone
## preserves the "no soldier surges" guarantee above. Forcing it to a fixed value here flips
## every off-centre soldier's sign in the same tick `ang` is held constant, reproducing the
## exact point-reflection bug this file's countermarch fix exists to eliminate -- just via a
## large facing snap (e.g. a chase target appearing behind a unit still marching off a
## countermarched reform) instead of a reform.
##
## `absorb` folds the change into _formation_angle whatever its size, so no slot moves: a combat
## re-face at grips in a foot block (_face_for_action). The change is also counted in
## _absorbed_fold, and _advance_grid_lag squares that part of the fold on its own, a bounded turn
## at a time, on every tick the block is out of contact and not turning in place
## (_bleed_absorbed_fold); an order (_square_fold_for_order) or the rally squares it sooner with
## the rest of the fold. Like a snap-absorb, it clears the drill record (_drill_turn_fold).
## A drilled quarter under such a turn is thus not dealt again in one step: the block comes round as
## it marches off, where a re-deal sends its men back to form first and costs it ten seconds.
func _face_dir(dir: Vector2, absorb: bool = false) -> void:
	if dir.length_squared() <= 0.0001:
		return
	var new_facing: Vector2 = dir.normalized()
	var turn: float = angle_difference(facing.angle(), new_facing.angle())
	if absorb:
		_absorb_into_fold(-turn)
	elif absf(turn) > FACING_SNAP_ABSORB_THRESHOLD:
		_formation_angle = wrapf(_formation_angle - turn, -PI, PI)
		_drill_turn_fold = 0.0   # the fold no longer comes from drills alone
		_absorbed_fold = 0.0   # nor from absorbs alone (_bleed_absorbed_fold)
		_render_dirty = true
	facing = new_facing


## Turn the fold by `turn` and count it in _absorbed_fold, for _bleed_absorbed_fold to square
## once the block is out of contact.
func _absorb_into_fold(turn: float) -> void:
	if turn == 0.0:
		return
	if _absorbed_fold == 0.0:
		_absorbed_drill_turn = 0.0   # a fresh count: no drill under it yet
	# The drill record this clears is kept for the squaring to measure against.
	_absorbed_drill_turn = wrapf(_absorbed_drill_turn + _drill_turn_fold, -PI, PI)
	_formation_angle = wrapf(_formation_angle + turn, -PI, PI)
	_absorbed_fold = wrapf(_absorbed_fold + turn, -PI, PI)
	_drill_turn_fold = 0.0   # the fold no longer comes from drills alone
	if _absorbed_fold == 0.0:
		_restore_absorbed_drill_turn()   # the absorbs cancelled: back where the drills left it
	_render_dirty = true


## Turn `facing` onto `dir` at once, as _face_dir does, but keep the slot grid where the men
## stand. _face_dir leaves a change up to FACING_SNAP_ABSORB_THRESHOLD unfolded, so the whole
## grid turns about the anchor by it in one tick, and a block's corner slot moves its radius
## times that angle: for a deep block, hundreds of world units at a few tens of degrees, with
## every man then chasing his slot across the block. Here the change goes into _grid_lag
## instead, and _advance_grid_lag turns the grid after the heading no faster than the man on
## the farthest slot can follow. The heading itself is not slowed, so a march's travel
## direction answers exactly as before; only where the slots stand changes.
## A lag that grows past the threshold (a heading swinging faster than the grid follows) is
## folded into _formation_angle, as a single snap that large is, so the men turn where they
## stand, and counted there to be squared at the same bounded rate (_give_back_grid_lag).
## A change past the threshold goes to _face_dir, and so does any change on a far-tier
## block, which has no bodies on its slots. So does any change while the block is in enemy
## contact (an orderly march yielding to a press): a grid left trailing the heading with the
## front men held against the enemy's lets the blocks grind into each other, and a block that
## then breaks is held in the press. The callers are the ordered marches that do not pivot as
## a formation (an undisciplined or hasty move order, an undisciplined attack or chase, a held
## maneuver facing) and a hasty reform hold, and a block whose men keep on each other
## (can_keep_relationally) as it closes on a foe. Any other combat re-face (_face_for_action) and a march away from a foe
## (_move_to's kite and caracole) do not come here.
## A change past the threshold leaves the ranks askew. With `squares_after`, those ranks and any an
## earlier march left askew are turned out to their nearest square line at that same bounded rate
## (_count_fold_to_square), so on a foe behind them the rear rank comes to lead. The rate allows for a jog and not for the block's
## own pace: in the last run in, the men on the outer end have none to spare and fall some metres
## behind their places, which beats meeting the foe side-on. Foot marching on a foe ask for it, at any
## distance: a block too far from its foe to have bodies on its slots has them back by the time
## it meets him. Horse do not: in a chase they swing round again and again, and their ranks would
## never catch up.
func _reface(dir: Vector2, squares_after: bool = false) -> void:
	if dir.length_squared() <= 0.0001:   # _face_dir's own zero-direction guard
		return
	var new_facing: Vector2 = dir.normalized()
	var turn: float = angle_difference(facing.angle(), new_facing.angle())
	if absf(turn) > FACING_SNAP_ABSORB_THRESHOLD or tier == FormationTier.FAR or _in_enemy_contact:
		_face_dir(dir)
		if squares_after and absf(turn) > FACING_SNAP_ABSORB_THRESHOLD:
			if not _grid_lag_resquare:   # an order's re-square closes first, then this
				_formation_angle = wrapf(_formation_angle + _grid_lag, -PI, PI)
				_grid_lag = 0.0
			_absorbed_drill_turn = 0.0   # the snap dropped the drill record
			_count_fold_to_square()
		return
	# Ranks an earlier march left askew, as one to a friend does, are counted too. Like an order, a
	# march on a foe squares to the heading and forgets any drill turns; an order's re-square that
	# still waits reads them, and squares the ranks itself.
	if squares_after and not _resquare_pending \
			and (_absorbed_fold == 0.0 or _drill_turn_fold != 0.0 or _absorbed_drill_turn != 0.0):
		_drill_turn_fold = 0.0
		_absorbed_drill_turn = 0.0
		_count_fold_to_square()
	var lag_before: float = _grid_lag
	_grid_lag = wrapf(_grid_lag - turn, -PI, PI)
	facing = new_facing
	_render_dirty = true
	# Only a correction that grows the lag past the threshold folds it: an order's re-square
	# (_grid_lag_resquare) may already stand past it, and a turn that shrinks it closes it.
	if absf(_grid_lag) <= FACING_SNAP_ABSORB_THRESHOLD or absf(_grid_lag) <= absf(lag_before):
		return
	if not _grid_lag_resquare:
		_give_back_grid_lag()
		return
	# An order's re-square stays a lag while the re-square this re-runs (_run_waiting_resquare)
	# would still take the line the lag stands on. That re-run never re-deals a near-quarter fold
	# (that is only an order's own response to a block that is not marching: _square_fold_for_order's
	# `may_redeal`), so a near-quarter re-deal leaves at most QUARTER_REDEAL_BAND. For an order that
	# came to a block not marching, or whose half-turn moves no man, the re-run splits about the
	# nearer whole or half turn, so the lag stands on its line up to a quarter-turn; for one that
	# came to a marching block whose half-turn re-deals its men (_march_keeps_line) it keeps
	# square up to a quarter-turn plus MARCH_SQUARE_BAND (order_square_line), so a lag standing on
	# square stands up to that. A lag standing on the half-turn (a full grid's kept +-PI fold, the
	# block since left with a short rank) stands only up to a quarter-turn less the band, since
	# the band measures from square and the re-run takes square from there on (a lag that has not
	# grown past FACING_SNAP_ABSORB_THRESHOLD returns above, so one of up to that still stands).
	# Grown past that, the line has changed, so
	# it is folded where it stands and the re-square waits to run again from the new fold: the
	# block is out of contact here (_face_dir took the turn otherwise). _advance_grid_lag runs it
	# once the contact has cleared, on a tick that does not turn in place: this same tick, since
	# it runs right after _think, when the block is already clear and not turning in place.
	var reach: float = PI * 0.5
	if _march_keeps_line():
		if absf(_formation_angle) < 0.01:
			reach += MARCH_SQUARE_BAND
		elif absf(absf(wrapf(_formation_angle, -PI, PI)) - PI) < 0.01:
			reach -= MARCH_SQUARE_BAND
	if absf(_grid_lag) > reach:
		_fold_grid_lag()
		_resquare_pending = true


## Fold a march's lag into _formation_angle where the grid stands, and count it with the turns
## absorbed at grips, so that _bleed_absorbed_fold squares it when it squares those. The lag's
## rate is kept: a grid already turning the way it must go on turning does so without a jerk.
## Where giving the count back would only turn the grid away from its nearest square line (a count
## past a quarter-turn, or one that lies across an engage re-face or a snap folded before it), the
## count would be dropped (square_reach) and the block march on askew: what is left to that line is
## counted instead (_count_fold_to_square).
## A drilled quarter is a line to square to only while the ranks lay nearer it than their heading's own
## line before this lag. A block that turned to a foe on its flank and was drilled back to its old front
## stands square already, and measured against its drill it would turn side-on: the drill is forgotten.
func _give_back_grid_lag() -> void:
	if _grid_lag == 0.0:
		return
	if _absorbed_fold == 0.0:
		_absorbed_drill_turn = 0.0   # left from a count that is over
	if _off_square(_formation_angle) < _off_square(_formation_angle - _drill_turn_fold - _absorbed_drill_turn):
		_drill_turn_fold = 0.0
		_absorbed_drill_turn = 0.0
	_absorb_into_fold(_grid_lag)
	_grid_lag = 0.0
	var fold: float = wrapf(_formation_angle - _drill_turn_fold - _absorbed_drill_turn, -PI, PI)
	if square_reach(fold, -_absorbed_fold) == 0.0:
		_count_fold_to_square()


## Count what turns the fold, less any drills in it, out to its nearest square line (0 or +-PI),
## for _bleed_absorbed_fold. A half-turned grid is left so: no man is dealt another place on the
## march, and a short rear rank leads until the next order squares it.
func _count_fold_to_square() -> void:
	var fold: float = wrapf(_formation_angle - _drill_turn_fold - _absorbed_drill_turn, -PI, PI)
	_absorbed_fold = fold if absf(fold) <= PI * 0.5 else wrapf(fold - PI, -PI, PI)


## How far (rad) a fold of `angle` lies from its nearest square line, 0 or a half-turn.
static func _off_square(angle: float) -> float:
	return absf(wrapf(angle, -PI * 0.5, PI * 0.5))


## Fold whatever the slot grid still trails its heading by into _formation_angle, so the grid
## stays where it stands and the men keep their slots: an order's re-square that must start
## again, or a block that routs (the rout keeps the fold and the rally squares it). Like every
## other write to the fold that is not a drill turn, it drops the drill record.
func _fold_grid_lag() -> void:
	_grid_lag_rate = 0.0
	_grid_lag_resquare = false
	if _grid_lag == 0.0:
		return
	_formation_angle = wrapf(_formation_angle + _grid_lag, -PI, PI)
	_drill_turn_fold = 0.0
	_absorbed_fold = 0.0   # the fold no longer comes from absorbs alone (_bleed_absorbed_fold)
	_grid_lag = 0.0
	_render_dirty = true


## Called each non-routing tick after _think: turn the slot grid after its heading by at most
## one tick of a bounded turn (bounded_turn_step at bounded_turn_rate and bounded_turn_accel),
## easing to a stop as the lag closes, and record the rate in _grid_lag_rate for
## SoldierBodies.step to feed forward. A tick whose heading pivots or turns in place (is_turning)
## already moves the grid, so the lag waits and its turn starts again from rest. A lag the
## block carries into enemy contact (a march that turned just before it met the enemy) is
## folded into _formation_angle where the grid stands, as a rout folds it: a grid still turning
## under men whose front is held against the enemy's is what _reface keeps out of contact. An
## order's re-square folded that way waits again (_resquare_pending); a march's lag is counted
## with the turns absorbed at grips (_give_back_grid_lag). A waiting re-square runs
## here, before this tick's lag turn, once the block has been out of contact for
## RESQUARE_CONTACT_CLEAR_TIME (_contact_clear_time, counted here) on a tick it does not turn in
## place (is_maneuver_turning). A heading pivot does not hold it back: a chase re-aims nearly
## every tick, and _close_resquare_lag_in_pivot turns the residue out through the pivots. With
## no order's re-square waiting or turning out, a fold absorbed at grips
## (_absorbed_fold) is squared here a bounded step a tick on every tick out of contact
## (_bleed_absorbed_fold). A march lag standing on top of it joins the count, so the grid turns
## out the two as one turn: a chase re-aims and leaves a little lag nearly every tick, and an
## absorbed fold that waited for the lag to close would stand askew for the whole chase.
func _advance_grid_lag(delta: float) -> void:
	_contact_clear_time = 0.0 if _in_enemy_contact \
			else minf(_contact_clear_time + maxf(delta, 0.0), RESQUARE_CONTACT_CLEAR_TIME)
	if _grid_lag != 0.0 and _in_enemy_contact:
		if _grid_lag_resquare:
			# It waits the contact out, like a re-square ordered there.
			_resquare_pending = true
			_fold_grid_lag()
		else:
			_give_back_grid_lag()
			_grid_lag_rate = 0.0
		return
	if _resquare_pending and _contact_cleared() and not is_maneuver_turning():
		_run_waiting_resquare()
	if not _grid_lag_resquare and _absorbed_fold != 0.0 and delta > 0.0 and not _in_enemy_contact \
			and not _resquare_pending and not is_maneuver_turning() and not _loosing \
			and _front_wait == 0.0:   # men about to face front again do not wheel off it first
		_give_back_grid_lag()
		_bleed_absorbed_fold(delta)
		return
	if _grid_lag != 0.0 and delta > 0.0 and _grid_lag_resquare and _is_facing_turning \
			and not is_maneuver_turning():
		_close_resquare_lag_in_pivot(delta)
		return
	if _grid_lag == 0.0 or delta <= 0.0 or is_turning():
		_grid_lag_rate = 0.0
		return
	var radius: float = _formation_local_half_extents().length()
	var rate: float = bounded_turn_step(_grid_lag_rate, -_grid_lag, bounded_turn_rate(radius),
			bounded_turn_accel(radius), delta)
	var turn: float = rate * delta
	if signf(turn) == signf(-_grid_lag) and absf(turn) >= absf(_grid_lag):
		# Closes the lag this tick: turn exactly the rest of the way.
		_grid_lag_rate = -_grid_lag / delta
		_grid_lag = 0.0
		_grid_lag_resquare = false
	else:
		_grid_lag_rate = rate
		_grid_lag += turn
	_render_dirty = true


## One tick of an order's re-square (_grid_lag_resquare) while the heading pivots
## (_rotate_facing_toward this tick). A march lag waits out a pivot, which moves the grid at its
## own bounded rate, but a chase re-aims its heading a fraction of a degree nearly every tick, so
## a re-square that waited would leave the grid turned off its heading for the whole chase. The
## lag instead turns as it would with no pivot (bounded_turn_step: its rate builds and sheds at
## bounded_turn_accel and eases to a stop), held to whatever keeps the grid's own turn this tick
## (the pivot's step plus the lag's) within bounded_turn_rate, and turns by nothing when the
## pivot alone already turns the grid that fast against the lag. The speed bound wins where the
## two disagree: only the pivot's own rate can change faster than bounded_turn_accel. A pivot
## the same way the lag closes was already held back to what this tick's lag turn leaves of the
## bound (_hold_pivot_for_resquare), so the clamp binds only on a pivot the hold did not limit
## (one back toward the grid, or one taken before this tick's re-square started).
func _close_resquare_lag_in_pivot(delta: float) -> void:
	var radius: float = _formation_local_half_extents().length()
	var max_rate: float = bounded_turn_rate(radius)
	var pivot_rate: float = _facing_turn_step / delta
	var rate: float = bounded_turn_step(_grid_lag_rate, -_grid_lag, max_rate,
			bounded_turn_accel(radius), delta)
	rate = clampf(rate, -max_rate - pivot_rate, max_rate - pivot_rate)
	if signf(rate) != signf(-_grid_lag):
		rate = 0.0
	var step: float = rate * delta
	if absf(step) >= absf(_grid_lag):
		step = -_grid_lag
		rate = step / delta
	_grid_lag_rate = rate
	_grid_lag += step
	if _grid_lag == 0.0:
		_grid_lag_resquare = false
	_render_dirty = true


## One tick of squaring the counted part of the fold (_absorbed_fold: turns absorbed at grips, or
## all that was left to the nearest square line on a march on a foe), and only that part: the
## slot grid turns onto the heading by a bounded turn, its rate
## building and shedding at bounded_turn_accel and easing to a stop (bounded_turn_step), recorded
## in _grid_lag_rate for SoldierBodies.step to feed forward as a lag's turn is. A heading pivot
## this tick turns the grid too, so the step is held to what keeps the grid's own turn within
## bounded_turn_rate, as _close_resquare_lag_in_pivot holds an order's re-square. The step comes
## straight off _formation_angle rather than going through the lag, so the readers that mean
## the fold itself (reform_ranks, the drill record, the order footprint) see it turn smoothly as
## well as the readers of the grid (grid_fold). The rest of the fold (an engage re-face, a drill)
## stays where it stands, so a fold near a quarter-turn is never reflected by a half-turn to
## square a few degrees of it.
## The absorbed turns are given back only while that brings the grid nearer its nearest square
## line (square_reach): an absorb that ran against an engage fold made before it undid part of
## that fold, and giving it back would turn the grid further off its heading. The turn eases to a
## stop on the square line, and once it can bring the grid no nearer the rest of the count is
## dropped: it could only turn the grid off square, and an order squares the whole fold without
## it. The grid never turns away from square, so it never crosses a quarter-turn, and the gate
## cannot flip back and forth across one.
## Every other write to the fold since the absorb but a drill settling (an engage re-face, a
## snap-absorb, a lag folded by _fold_grid_lag, a re-square) drops the count, so the step only
## ever takes back what was counted and cannot carry the grid past a turn made on top of it. It keeps
## the drill record: it takes back only a turn made under any drills since, which leaves those
## drills' net turn standing, so the square line is measured on the fold net of those drills,
## and of any drills made before the absorbs that an absorb cleared from the record
## (_absorbed_drill_turn): a drilled quarter is a line to square to whichever came first. When
## the step reaches its target, the whole count given back or the grid on that line, the fold
## stands where the drills left it, so the drill record is restored for a later bout and an
## order's quarter re-deal. When the squaring stops short of the line (no step brings it nearer)
## the record stays cleared and the drills' turn is dropped with the count: the fold no longer
## comes from drills alone.
func _bleed_absorbed_fold(delta: float) -> void:
	var reach: float = square_reach(_formation_angle - _drill_turn_fold - _absorbed_drill_turn,
			-_absorbed_fold)
	var target: float = signf(-_absorbed_fold) * minf(absf(_absorbed_fold), reach)
	if target == 0.0:
		_absorbed_fold = 0.0   # no nearer square to give back toward
		_absorbed_drill_turn = 0.0   # and the fold stands off the drilled line
		_grid_lag_rate = 0.0
		return
	# Men who keep on each other come round about their guide, not about the middle of the block.
	var radius: float
	if _kept_on_men:
		radius = WheelRoom.reach(_sim_soldier_pos, _sim_soldier_pos[SoldierKeepingGuide.guide_of(self)])
	elif tier == FormationTier.FAR:
		radius = _far_tier_half_extents().length()   # the same size, without laying out every slot
	else:
		radius = _formation_local_half_extents().length()
	var max_rate: float = bounded_turn_rate(radius)
	var pivot_rate: float = _facing_turn_step / delta
	var rate: float = bounded_turn_step(_grid_lag_rate, target, max_rate,
			bounded_turn_accel(radius), delta)
	rate = clampf(rate, -max_rate - pivot_rate, max_rate - pivot_rate)
	if signf(rate) != signf(target):
		rate = 0.0
	var step: float = rate * delta
	if absf(step) >= absf(target):
		step = target
		rate = step / delta
	_grid_lag_rate = rate
	_formation_angle = wrapf(_formation_angle + step, -PI, PI)
	# Reaching the target either gives back the whole count or puts the grid on its square line.
	if step == target:
		_absorbed_fold = 0.0
		_restore_absorbed_drill_turn()
	else:
		_absorbed_fold += step
	_render_dirty = true


## Hand the drill turn the absorbs cleared (_absorbed_drill_turn) back to the drill record, once
## the fold stands where the drills left it again.
func _restore_absorbed_drill_turn() -> void:
	_drill_turn_fold = wrapf(_drill_turn_fold + _absorbed_drill_turn, -PI, PI)
	_absorbed_drill_turn = 0.0


## How far (rad, >= 0) a grid folded `fold` off its heading can turn the way `dir` points
## before it lies on its nearest square line (0 or +-PI): 0 when turning that way takes it
## further from square. A fold exactly a quarter-turn off lies as far from either line, so
## either way brings it nearer.
static func square_reach(fold: float, dir: float) -> float:
	var f: float = wrapf(fold, -PI, PI)
	var toward_zero: float = absf(f) if dir * f < 0.0 else 0.0
	var toward_half: float = PI - absf(f) if dir * f > 0.0 else 0.0
	if absf(f) < PI * 0.5:
		return toward_zero
	if absf(f) > PI * 0.5:
		return toward_half
	return maxf(toward_zero, toward_half)


## The slot grid's turn off the heading (rad): the fold the men turned in place
## (_formation_angle) plus the lag the grid still trails a small heading correction by
## (_grid_lag). soldier_world_slots lays the grid out at facing.angle() + PI/2 + grid_fold().
func grid_fold() -> float:
	return _formation_angle + _grid_lag


## Rotate `facing` toward `target_dir` by at most `rate` * delta this frame — the
## gradual turn primitive shared by the orderly move order's centre pivot and the
## conversio about-face, instead of snapping. Takes the shortest arc, so a 180°
## reversal turns through the nearer side.
func _rotate_facing_toward(target_dir: Vector2, delta: float, rate: float = TURN_RATE) -> void:
	if target_dir.length_squared() < 0.0001:
		return
	var cur: float = facing.angle()
	var diff: float = angle_difference(cur, target_dir.angle())
	if absf(diff) > 0.001:
		_is_facing_turning = true
	var step: float = _hold_pivot_for_resquare(clampf(diff, -rate * delta, rate * delta), delta)
	_facing_turn_step += step
	facing = Vector2.from_angle(cur + step)


## A heading pivot's step this tick (rad, from _rotate_facing_toward), held back while an order's
## re-square turns out (_grid_lag_resquare) so the re-square closes as fast as it would with no
## pivot. A pivot moves the slot grid with the heading, and the grid's whole turn is bounded at
## bounded_turn_rate (_close_resquare_lag_in_pivot). A pivot the same way the grid must turn to
## close the lag turns the heading away from the grid and spends that bound: a chase pivoting
## that way at nearly the bound left the lag closing at a few degrees a second, a deep block
## crabbing far off its heading for the whole chase (knockback_focus uid 8 at e55342c1: ordered
## at tick 361, still 71.6 degrees off at tick 660). So such a pivot gets only what the lag's own turn this tick
## (bounded_turn_step, as _close_resquare_lag_in_pivot reckons it) leaves of the bound, less any
## pivot already taken this tick. The heading waits for the grid instead of the grid chasing
## the heading; the grid itself turns no slower toward the pivot's goal, since it was held to
## the bound either way. This holds every pivot through _rotate_facing_toward, not only a chase:
## a formed march or a reform-hold pivot the same way waits too, and turn-before-march scales a
## march's speed by the held heading, so a march ordered far off the heading the way the lag
## closes makes little headway until the ranks come round. A pivot back toward the grid, a lag
## in a turn in place (which waits
## the turn out, _advance_grid_lag) and a march lag are not held.
func _hold_pivot_for_resquare(step: float, delta: float) -> float:
	if _grid_lag == 0.0 or not _grid_lag_resquare or delta <= 0.0 or is_maneuver_turning():
		return step
	var close: float = signf(-_grid_lag)
	if signf(step) != close:
		return step
	var radius: float = _formation_local_half_extents().length()
	var max_rate: float = bounded_turn_rate(radius)
	var lag_rate: float = bounded_turn_step(_grid_lag_rate, -_grid_lag, max_rate,
			bounded_turn_accel(radius), delta)
	var room: float = maxf(max_rate - absf(lag_rate), 0.0) * delta - close * _facing_turn_step
	return close * minf(absf(step), maxf(room, 0.0))


## The type multiplier on the battle's sight scale (fog of war):
## mounted beats ranged beats foot. A pure function of the two type flags,
## so a caller that changes them before _ready gets the matching default sight_range.
func sight_multiplier() -> float:
	if is_cavalry:
		return SIGHT_MOUNTED
	if is_ranged:
		return SIGHT_RANGED
	return SIGHT_FOOT


## Collision footprint by unit type. Cavalry get the widest body, spearmen a bit
## wider than infantry; all stay below attack reach so melee still presses.
func _type_separation_radius() -> float:
	if is_cavalry:
		return SEPARATION_RADIUS_CAVALRY
	if anti_cavalry:
		return SEPARATION_RADIUS_SPEARMEN
	return SEPARATION_RADIUS_INFANTRY


## The live slot grid's rank count on `files` files: UnitFormation.ranks_for's even split,
## or, for a file-major block, its deepest surviving file. file_major_block_slots centres the
## grid's depth on that file, and a casualty shortens only its own file, so a thinned
## file-major block stands deeper than the even split. Reads the assignment formation_slots
## last dealt, so it falls back to the even split until one exists for this headcount and
## file count. With the dealt ranks (_sim_soldier_rank) it is the deepest rank plus one, the
## figure file_major_block_slots itself centres on; without them, the fullest file.
##
## Cached against the assignment's generation (_file_assignment_gen, which every writer of
## _sim_soldier_file or _sim_soldier_rank bumps through note_file_assignment_changed), the
## headcount and the file count: O(1) while nothing re-deals, installs, restores or reaps.
func live_rank_count(files: int) -> int:
	var even: int = UnitFormation.ranks_for(soldiers, files)
	if in_square() or not _effective_file_major_reform() or _sim_soldier_file.size() != soldiers \
			or _file_assignment_files != files:
		return even
	if _live_rank_count_gen == _file_assignment_gen and _live_rank_count_soldiers == soldiers \
			and _live_rank_count_files == files:
		return _live_rank_count
	var deepest: int = 0
	if _sim_soldier_rank.size() == soldiers:
		for r in _sim_soldier_rank:
			deepest = maxi(deepest, r + 1)
	else:
		var counts := PackedInt32Array()
		counts.resize(files)
		for f in _sim_soldier_file:
			var c: int = clampi(f, 0, files - 1)
			counts[c] += 1
			deepest = maxi(deepest, counts[c])
	_live_rank_count = deepest if deepest > 0 else even
	_live_rank_count_gen = _file_assignment_gen
	_live_rank_count_soldiers = soldiers
	_live_rank_count_files = files
	return _live_rank_count


## Record that _sim_soldier_file or _sim_soldier_rank was written. Every writer calls it
## (a deal, an install, a snapshot restore, a reap's splice, a rank reversal, a tier
## demotion's clear), so live_rank_count's cache is never read against another assignment.
## A deal still being worked out (_deal_under_way) was for the assignment just written over, so a new
## one is due, unless the writer says what else becomes of it (`then`, DealUnderWay.Then).
func note_file_assignment_changed(then: DealUnderWay.Then = DealUnderWay.Then.AGAIN) -> void:
	_file_assignment_gen += 1
	DealUnderWay.rewritten(self, then)


# The file assignment's generation (note_file_assignment_changed) and live_rank_count's
# cache: the generation, headcount and file count it was computed for, and its value.
var _file_assignment_gen: int = 0
var _live_rank_count_gen: int = -1
var _live_rank_count_soldiers: int = -1
var _live_rank_count_files: int = -1
var _live_rank_count: int = 0


## The block's depth from its centre to its FRONT rank, in world units: how far the
## leading rank sits ahead of the unit centre along its facing (the formation is
## rank-major, front rank at -Y locally). Two enemy blocks whose centres are this far
## apart, summed, meet front-to-front — so engaged enemies use it as their separation
## floor, closing the lines to contact instead of holding a fixed gap.
func _front_depth() -> float:
	# Use the CURRENT formation's own file count (formation_files), not the wide-line
	# frontage() -- a SQUARE unit's grid is the square layout, so its front depth must be
	# measured against that same grid, not the line frontage its soldiers aren't standing on.
	var files: int = formation_files(soldiers)
	var ranks: int = int(ceil(float(soldiers) / float(files)))
	var depth: float = float(ranks - 1) * 0.5 * rank_pitch_wu()
	# Cap the depth used as the engaged-enemy separation floor. A very narrow,
	# deep player-set frontage would otherwise make the summed floor exceed melee
	# contact range, pushing fighting lines apart faster than they close and
	# stuttering the melee. Half the unit's own reach keeps the summed floor
	# (this + the foe's) safely inside contact distance for every unit type. Heavy
	# melee units at normal widths sit below their cap, so it only bites on
	# narrowed columns; short-reach archers can clip it even at auto width, but
	# that only allows fractionally more overlap and they kite rather than grind.
	return minf(depth, attack_range * 0.5)


## The corner man's half-diagonal of an even, centred slot grid, in world units, from
## the headcount alone (files and UnitFormation.ranks_for()). The formed pivot's actual
## pacing arm is _pivot_arm(), which takes the larger of this and the live slot grid's
## half-diagonal, since a standing anchor offset or an uneven file-major depth puts the
## farthest man further out than this even-split estimate. This value still sets
## _formed_turn_gait_frac's depth ratio and the O(1) congestion estimate.
func _pivot_radius() -> float:
	var files: int = maxi(1, formation_files(soldiers))
	var ranks: int = UnitFormation.ranks_for(soldiers, files)
	return Vector2(float(maxi(0, files - 1)) * file_pitch_wu(),
			float(maxi(0, ranks - 1)) * rank_pitch_wu()).length() * 0.5


## The arm a formed pivot's corner man actually swings on: the larger of _pivot_radius()
## and the live slot grid's half-diagonal about `position`. A pivot rotates the WHOLE
## local slot vector rigidly about `position`, so a standing frontage_anchor_offset (or
## a file-major block whose deepest surviving file outruns ranks_for()'s even split)
## puts the farthest man further out than _pivot_radius() assumes. The angular-rate
## caps (UnitManeuver.wheel_gait_rate) read this, so that man's tangential pace stays
## within the footspeed they budget. _formed_turn_gait_frac's depth ratio still reads
## _pivot_radius(): an anchor offset lengthens the arm without making the block deeper.
## A far-tier block uses the same O(1) headcount bounds _move_to's routing does.
## `extents` lets a caller that already holds the live half-extents pass them in, as
## corner_clearance() does, instead of paying for a second O(soldiers) rebuild.
func _pivot_arm(extents: Vector2 = UNKNOWN_EXTENTS) -> float:
	var half_extents: Vector2 = extents
	if half_extents.x < 0.0:
		half_extents = _far_tier_half_extents() if tier == FormationTier.FAR \
				else _formation_local_half_extents()
	return maxf(_pivot_radius(), half_extents.length())


## Depth-scoped corner-slot tracking fraction for a formed march turn (see
## FORMED_TURN_TRACKING_FRAC / FORMED_TURN_DEPTH_RATIO_REF / FORMED_TURN_FREE_DEPTH_RATIO's
## own doc comments for the calibration and the mechanism this derates against). Expresses
## the block's pivot radius as a DEPTH RATIO -- how many marching-corridor bands
## (file_pitch_wu() x SoldierBodies.MARCHING_CORRIDOR_PROXIMITY_MULT) wide the block's own
## footprint is -- rather than reading pivot_radius as an absolute world-unit distance,
## since a raw wu comparison can't tell a Cavalry block's wide per-mount spacing from a
## tightly-packed Spearmen block's depth: the same absolute radius means a very different
## "how many bodies deep" for each.
##
## A CONTINUOUS, MONOTONE (non-increasing) ramp in 1 / depth_ratio -- not a two-branch
## full-pace-then-derated form, which would snap discontinuously right at the reference
## ratio (a mid-battle jump whenever casualties change a block's files/ranks). Below the
## caller's own free depth ratio (formed_turn_tracking_frac x FORMED_TURN_DEPTH_RATIO_REF)
## the pivot alone never leaves a body further behind its swinging slot than the marching
## band's direct-arrival radius, so it runs at full jog_speed pace; the ramp then reaches
## formed_turn_tracking_frac exactly at FORMED_TURN_DEPTH_RATIO_REF and stays there for any
## deeper block still -- reserving exactly the catch-up headroom a block that size needs,
## instead of taxing every formed pivot by the same flat amount regardless of size. The free ratio scales with the
## caller's own (clamped) formed_turn_tracking_frac rather than the FORMED_TURN_TRACKING_FRAC
## default, so a caller-configured tracking fraction still lands exactly on itself at the
## reference ratio -- see FORMED_TURN_TRACKING_FRAC_FLOOR's own doc comment for why that
## clamp exists.
func _formed_turn_gait_frac() -> float:
	var pr: float = _pivot_radius()
	var band: float = file_pitch_wu() * SoldierBodies.MARCHING_CORRIDOR_PROXIMITY_MULT
	if pr <= 0.0 or band <= 0.0:
		return 1.0
	var depth_ratio: float = pr / band
	var safe_tracking_frac: float = clampf(
			formed_turn_tracking_frac, FORMED_TURN_TRACKING_FRAC_FLOOR, 1.0)
	var free_depth_ratio: float = safe_tracking_frac * FORMED_TURN_DEPTH_RATIO_REF
	return clampf(free_depth_ratio / depth_ratio, safe_tracking_frac, 1.0)


## Sentinel "not supplied" default for the optional `extents` parameter on
## terrain_clearance()/corner_clearance()/funnel_lane_offset()/
## _has_congested_same_team_router() below: a real _formation_local_half_extents()
## result is never negative on either axis, so a negative-coordinate Vector2 can
## never collide with a genuine value.
const UNKNOWN_EXTENTS := Vector2(-1.0, -1.0)

## The formation block's half-extents -- (half-width along its own file axis,
## half-depth along its own rank axis), in the block's LOCAL frame -- read directly
## off the LIVE slot layout instead of derived from the headcount. Three effects a
## headcount-only formula (files/ranks_for()/file_pitch_wu()/rank_pitch_wu()) misses,
## all fixed for free by reading the slots the layout actually produced:
##
## - A file-major reform's casualty reflow only shortens its OWN file's rear
##   (UnitFormation.file_major_block_slots: `rank_counts[file]` increments
##   independently per file, and `max_rank` -- what actually sets the grid's depth --
##   is the MAX over files, not the average), so the deepest SURVIVING file can be
##   deeper than UnitFormation.ranks_for()'s ceil(soldiers/files) estimate. See
##   _apply_relief_corridor_to_slots' own identical fix and its doc comment ("Rank geometry
##   is read OFF THE SLOTS, never recomputed from the headcount... a thinned
##   file-major block can be deeper than ceil(count / files)"), which this mirrors.
## - A standing frontage_anchor_offset shifts every non-square slot off centre
##   (UnitFormation.apply_frontage_anchor_offset, applied inside formation_slots'
##   both branches before rotation), so the farthest file can sit farther from
##   `position` than half the frontage alone -- reading the slots directly captures
##   that automatically, in `hw`, with no separate offset term needed.
## - An active RELIEF pass widens the ranks a live partner is passing through
##   (_apply_relief_corridor_to_slots: `out[i] = slot + ...relief_corridor_slot_offset(
##   slot, rank, ranks, corridor_perp, spread * gate)`, pushing back-rank flank bodies
##   OUTWARD along the corridor-perpendicular axis), so a relieving unit's real
##   footprint is wider than its base grid while the swap is under way.
##
## Passes `true` for formation_slots()'s own `apply_relief_corridor` argument (unlike
## soldier_block_half_extents()/SoldierFlock.compute_half_extents, which pass `false`
## deliberately: _apply_relief_corridor_to_slots calls `partner.soldier_block_half_
## extents()` to size the corridor gate, so if THAT call also asked for the relief-
## widened grid it would recurse into the partner's own corridor computation. This
## function is never called from inside that chain (it feeds PathField routing, not
## the corridor's own geometry), so it can safely read the fully relief-expanded
## slots with no such cycle.
##
## Deliberately the RAW, unpadded extent (no mark radius baked in, unlike
## soldier_block_half_extents()/SoldierFlock.compute_half_extents, which exist for a
## different job -- sizing render/relief-corridor reach): terrain_clearance() and
## corner_clearance() add soldier_body_radius() flat, AFTER their own direction-
## weighted recombination, the correct support-function treatment for a uniform disk
## padding on a rotated rectangle (baking it in per axis first, the way the render
## helper does, would under-add it at any oblique travel angle).
##
## O(soldiers) -- the same cost soldier_block_half_extents() itself already pays on
## every call (more, during an active relief pass, for the corridor widening's own
## extra O(soldiers) pass); there is no cached per-axis extent to reuse instead (only
## the isotropic circumradius _block_extent is a maintained field, and it discards
## the per-axis direction this function's callers need). Deliberately UNCACHED: an
## earlier revision memoized this per physics frame, invalidated either by reasoning
## about call ORDERING (a unit's self-writes always land after that tick's cache
## fill) or, when that stopped converging, by wrapping every Unit.gd mutator that
## writes a formation_slots() input with an explicit invalidation call -- and THAT
## kept finding one more write path it missed (a relief partner's own position/
## extents moving mid-frame with no write to this unit at all, the direct
## `host.position -=` line in UnitReinforce.commit, _settle_order_turn/
## _settle_engage_turn writing _formation_angle, the file_major_reform bool-proxy
## setter, the square-formation live-count path...). Enumerating every writer of a
## multi-field input, transitively through another unit's geometry, does not
## converge; storing nothing is what removes the question. Callers instead avoid
## redundant rebuilds by computing this ONCE and threading the result through --
## see _move_to()'s own doc comment for the specific case (terrain_clearance(),
## funnel_lane_offset(), and corner_clearance() all accept the already-computed
## extents as an optional argument) and _has_congested_same_team_router()'s for why
## a congestion SCAN over other units uses a cheap O(1) estimate instead of forcing
## an O(soldiers) rebuild on every scanned unit.
func _formation_local_half_extents() -> Vector2:
	var hw: float = 0.0
	var hd: float = 0.0
	for s in formation_slots(soldiers, true):
		hw = maxf(hw, absf(s.x))
		hd = maxf(hd, absf(s.y))
	return Vector2(hw, hd)


## Whether the point `offset` from this block's centre lies on the ground its own men's places
## cover as it stands: within its half-extents along its grid.
func _on_own_ground(offset: Vector2) -> bool:
	var half: Vector2 = _far_tier_half_extents() if tier == FormationTier.FAR \
			else _formation_local_half_extents()
	var across: Vector2 = facing.rotated(PI * 0.5 + grid_fold())
	return absf(offset.dot(across)) <= half.x and absf(offset.cross(across)) <= half.y


## The commander's word on how the block goes to `mark`, given once, with the order of a plain
## march: to a mark on the ground it stands on (_on_own_ground) it goes as it faces, its front held
## all the way (march_front) at the pace ordered; to any other it turns. It turns round its
## centre, and turning to a mark so close sweeps its flanks over whoever stands beside it, which
## drives the centre off its line and the bearing to the mark round with it. The word is his, off
## the mark he ordered: nothing on the way changes it, a corner of the route or a shove included,
## but for one thing. Once the guide has led the block round standing friends (MarchRoundFriends), the
## word is given again where he is past them, in the middle of the leg (_think): the rest of the way is
## a march of its own from where the block stands, and its front is settled by this same rule.
## Only a block that turns in formation is told so: an undisciplined or hurrying one just goes, one
## in the fight comes out of it by its own drill (_fighting_withdrawal_step), and one that keeps on
## its men follows its guide. A block that has come back to its mark out of a fight
## (`out_of_fight`) is told so too, though the foe still presses it: it steps up to the mark facing
## him. No source held here tells of it: this is the sim's own reading.
func _settle_front_for(mark: Vector2, out_of_fight: bool = false) -> void:
	march_front = facing if _keeps_front_to(mark, out_of_fight) else Vector2.ZERO


## A fresh order drops the front the last one gave: a form-up's, a side-step's, a march's.
func forget_ordered_front() -> void:
	deploy_facing = Vector2.ZERO
	ordered_facing = Vector2.ZERO
	march_front = Vector2.ZERO


## Whether this block has come no nearer `mark` for arrive_wait_s, faster than a man at rest moves. It
## has stopped then, whatever pace it is still told to make: men pressed where they stand hold it back as
## fast as it steps on (SoldierBodies.couple), and jostle its centre to and fro. No source held here says
## when a march is over: the wait is the sim's own.
func _comes_no_nearer(mark: Vector2, delta: float) -> bool:
	var off: float = position.distance_to(mark)
	if off <= _march_nearest - SoldierBodies.REST_SPEED * arrive_wait_s:
		_march_nearest = off
		_march_stuck_s = 0.0
	else:
		_march_stuck_s += delta
	return _march_stuck_s >= arrive_wait_s


func _keeps_front_to(mark: Vector2, out_of_fight: bool = false) -> bool:
	return ordered_facing == Vector2.ZERO and deploy_facing == Vector2.ZERO \
			and disciplined and not _is_move_order_in_haste() and (out_of_fight or not is_engaged()) \
			and not can_keep_relationally() and (_on_own_ground(mark - position) or LineFront.holds(self, mark - position))


## The destination a move order toward `dest` should actually be given: `dest` itself
## when this formation's footprint there is clear of impassable terrain and lies wholly
## on the field (field_bounds, or retreat_bounds while routing), otherwise the clear
## point nearest it back along the move from the current position, or the current
## position (hold) when nothing along the move is clear. The footprint is the block's
## half-extents (the far tier's O(1) reading for a far block, as _move_to() uses), grown
## by the soldiers' body radius, laid out in the grid the men will stand in on arrival:
## the facing the unit will hold there (see _order_held_facing()) turned by the standing
## _formation_angle fold, which a march carries along -- the same rotation
## soldier_world_slots() applies. The grid's lag (grid_fold less the fold) is left out: it is a
## grid still turning onto its heading, which it closes on the way, so the grid arrives at the
## fold. A half-turn fold maps the rectangle onto itself. Every
## writer that responds to a fresh order (Battle's plain march and nudge, disengage(),
## disengage_with_sacrifice()) calls start_order_response() before the write, so a quarter
## fold it re-squares is already gone when the footprint is laid out; writers that never
## respond never re-square either. `step` and `tolerance`
## default to this unit's order_clear_step and order_clear_tolerance. Water with no way across it
## halts the unit on the near side first (RiverCrossing).
func clamp_order_destination(dest: Vector2, step: float = -1.0, tolerance: float = -1.0) -> Vector2:
	var ctx: Dictionary = _order_clamp_context(dest)
	var halt: Vector2 = RiverCrossing.halt_short(self, dest, ctx["axis"], ctx["half"], order_clear_step)
	return OrderFootprint.clamp_destination(ctx["field"], position, halt, ctx["axis"],
			ctx["half"], step if step > 0.0 else order_clear_step,
			tolerance if tolerance > 0.0 else order_clear_tolerance, ctx["bounds"])


## The way this unit's ranks will run, as an angle, once it stands at `mark`: at the end of the move it
## is on (`under_way`), or of a plain one it would be given now (UnitManeuver.drill_for). A lateral pivot
## marches as a file and turns back each man where he stands, so its ranks run along the way it came; any
## other move ends on the facing held there (_order_held_facing), its ranks across it.
func ranks_on_arrival(mark: Vector2, under_way: bool) -> float:
	if under_way:
		var files_back: bool = current_order != null and current_order.pivot_return_angle != 0.0
		var fold: float = _formation_angle
		if is_order_turning():
			fold -= active_leaf().turn_start_facing.angle_to(active_leaf().turn_target)
		return _order_held_facing(mark).angle() + (0.0 if files_back else PI * 0.5 + fold)
	var drill: UnitManeuver.Drill = UnitManeuver.drill_for(self, mark - position)
	if drill == UnitManeuver.Drill.LATERAL_PIVOT \
			or drill == UnitManeuver.Drill.FROM_FLANK and FlankMarch.stays_by_flank(self, mark - position):
		return (mark - position).angle()
	var keeps_front: bool = drill == UnitManeuver.Drill.SIDE_STEP or drill == UnitManeuver.Drill.BACK_STEP \
			or drill == UnitManeuver.Drill.MARCH and _keeps_front_to(mark)
	return (facing if keeps_front else _order_held_facing(mark)).angle() + PI * 0.5


## The terrain, field bounds and footprint clamp_order_destination() tests `dest` against.
func _order_clamp_context(dest: Vector2) -> Dictionary:
	var field: PathField = PathField.for_unit(self)
	if field != null and not field.has_block_terrain():
		field = null
	var extents: Vector2 = _far_tier_half_extents() if tier == FormationTier.FAR \
			else _formation_local_half_extents()
	var body: float = soldier_body_radius()
	return {
		"field": field,
		"bounds": retreat_bounds if state == State.ROUTING else field_bounds,
		"half": extents + Vector2(body, body),
		"axis": _order_held_facing(dest).rotated(PI * 0.5 + _formation_angle),
	}


## Tell whoever gave this order that it was amended or refused. `requested` is the
## destination asked for and `granted` what clamp_order_destination() returned for it: the
## unit's own position means nothing along the move was clear (a hold), anything else is a
## pull-back, blamed on terrain or the field edge by OrderFootprint.binding_constraint.
## Derived only from sim state, so a replay reproduces it. Reports each (order, request)
## once; see order_outcome_reported.
func _report_order_outcome(requested: Vector2, granted: Vector2) -> void:
	if last_order_report != null and _reported_order == current_order \
			and _reported_request == requested:
		return
	var reason: int = OrderOutcomeReport.Reason.REFUSED_HOLD
	if granted != position:
		var ctx: Dictionary = _order_clamp_context(requested)
		var bound: int = OrderFootprint.binding_constraint(ctx["field"], requested,
				ctx["axis"], ctx["half"], ctx["bounds"])
		reason = OrderOutcomeReport.Reason.CLAMPED_FIELD_EDGE \
				if bound == OrderFootprint.Constraint.FIELD_EDGE \
				else OrderOutcomeReport.Reason.CLAMPED_TERRAIN
	_reported_order = current_order
	_reported_request = requested
	last_order_report = OrderOutcomeReport.create(self, requested, granted, reason)
	order_outcome_reported.emit(last_order_report)


## The facing this unit will hold at a move's destination `dest`, which the caller turns
## by the standing _formation_angle fold into the grid the men stand in. The target facing
## is a maneuver's held facing (a side-step, back-step, disengage, or reinforcing reserve
## holds ordered_facing; a form-up holds deploy_facing; a march to a mark on the block's own ground
## holds march_front) or otherwise the bearing to `dest`.
## A formed march (disciplined, not hasty) pivots its grid onto that bearing. Every other
## turn goes through _face_dir() or _reface(), which snap facing and, past
## FACING_SNAP_ABSORB_THRESHOLD, fold the snap into _formation_angle so the grid keeps its
## current orientation (a smaller _reface turn is only a passing _grid_lag): a held
## facing or an undisciplined/hasty bearing that far off the current facing returns the
## current facing. The bearing is the straight line to `dest`; a routed path may bend on
## the way, and the march facing follows the route, so the grid can arrive turned by a
## detour's last leg. These are the known approximations.
func _order_held_facing(dest: Vector2) -> Vector2:
	var current: Vector2 = facing.normalized() if facing != Vector2.ZERO else Vector2.DOWN
	var target: Vector2
	var snaps: bool = true
	if ordered_facing != Vector2.ZERO:
		target = ordered_facing.normalized()
	elif deploy_facing != Vector2.ZERO:
		target = deploy_facing.normalized()
	elif march_front != Vector2.ZERO:
		return march_front.normalized()
	else:
		var travel: Vector2 = dest - position
		if travel.length_squared() <= 0.0001:   # tuned in wu, solver epsilon
			return current
		target = travel.normalized()
		snaps = not disciplined or _is_move_order_in_haste()
	if snaps and absf(angle_difference(current.angle(), target.angle())) > FACING_SNAP_ABSORB_THRESHOLD:
		return current
	return target


## The half-extents the tier pass reads for this block at either tier: the headcount
## reading _far_tier_half_extents() gives, which is O(1) except during a relief swap.
func tier_half_extents() -> Vector2:
	return _far_tier_half_extents()


## O(1) half-extents for a FAR-tier block, derived from the headcount instead of read
## off the slots -- what _move_to() uses for a far-tier mover, which otherwise would pay
## _formation_local_half_extents()'s O(soldiers) slot rebuild on every physics tick.
##
## Of the three live-slot effects _formation_local_half_extents() exists to capture,
## two cannot apply to a far block, and the third is handed back to it:
## - no casualty reflow: TierTransition.demote drops the persistent file/rank
##   assignment with the bodies, so a far block's file-major layout is the fresh
##   full-ranks-then-centred-partial fill, whose depth is exactly ranks_for(); a
##   row-major layout's held cell pairing only permutes the same grid cells;
## - no traverse flank arcs: they need live bodies;
## - a relief corridor is NOT tier-gated (nothing keeps a far block out of a relief
##   swap), so while a relief partner exists this defers to the live-slot reading.
##   The partner lookup is O(1) unless some order links to this unit (see
##   _relief_swap_partner()), so the common no-link tick stays O(1); a relief swap is
##   short, so the O(soldiers) rebuild is paid only then.
## What is left -- files, ranks, the two pitches (a square's depth runs at file pitch,
## UnitFormation.block_slots' own default), and the standing frontage_anchor_offset,
## which formation_slots() applies to every non-square layout -- is all read here. A
## partial rear rank only ever sits INSIDE these bounds, so it never under-clears. A
## headcount under one full rank is measured exactly instead, since reading the whole
## declared frontage there would re-create the oversized detour this margin exists to
## avoid: a row-major (or square) rank closes onto the centre and spans soldiers - 1
## gaps, while a file-major block keeps the full frontage's columns and fills the
## centred run UnitFormation.file_capacities() starts at (files - soldiers) / 2. Either
## way the half-width is the farther end of that occupied span from the unit centre
## once the signed anchor shift is applied. A test pins every far-tier layout against
## the live-slot reading.
func _far_tier_half_extents() -> Vector2:
	if soldiers <= 0:
		return Vector2.ZERO
	if _relief_swap_partner() != null:
		return _formation_local_half_extents()
	var files: int = maxi(1, formation_files(soldiers))
	var ranks: int = UnitFormation.ranks_for(soldiers, files)
	var squared: bool = in_square()
	var depth_pitch: float = file_pitch_wu() if squared else rank_pitch_wu()
	# The front rank's occupied span, in file gaps either side of the frontage centre.
	var hi: float = float(files - 1) * 0.5
	var lo: float = -hi
	if soldiers < files:
		if not squared and _effective_file_major_reform():
			lo = float((files - soldiers) / 2) - hi
			hi = lo + float(soldiers - 1)
		else:
			hi = float(soldiers - 1) * 0.5
			lo = -hi
	# formation_slots() shifts every non-square slot by the SIGNED anchor offset, so the
	# half-width is whichever end of that shifted span lies farther from the unit centre.
	var anchor: float = 0.0 if squared else frontage_anchor_offset
	var pitch: float = file_pitch_wu()
	return Vector2(maxf(absf(lo * pitch + anchor), absf(hi * pitch + anchor)),
			float(maxi(0, ranks - 1)) * depth_pitch * 0.5)


## Open ground this regiment needs between its centre and impassable terrain, for a
## STRAIGHT march leg travelling in `travel_dir`: the block's own footprint rectangle
## (per _formation_local_half_extents() above) projected onto the axis PERPENDICULAR
## to travel -- the width the block actually sweeps sideways as its centre follows
## that leg -- plus its soldiers' body radius. Passed to every PathField query as the
## base `clearance` (the initial blocked check, and which rect a detour rounds; the
## detour legs themselves run at corner_clearance()) -- terrain footprints themselves
## are exact, and the margin around them is the querying unit's real geometry, not a
## routing-grid artifact: a 10-man squad skims an obstacle a 140-man line must round
## wide.
##
## `travel_dir` need not be normalized (only its direction matters) and defaults to
## ZERO, meaning "direction unknown" -- every caller that doesn't yet know which way it
## is about to move (or is querying in the abstract) gets corner_clearance()'s full
## pivot-radius margin back, the SAFE value for any direction: the projection formula
## below is a weighted sum of |cos| and |sin| against the block's own facing, which
## peaks at exactly sqrt(hw^2 + hd^2) -- corner_clearance()'s own diagonal -- when the
## travel angle threads the two terms evenly, so corner_clearance() already bounds
## every direction-aware answer this function can give.
##
## A regiment does not always travel along its own facing: Unit._move_to's
## pivot_as_formation branch advances at speed while still turning onto a new bearing,
## a NUDGE_LEFT/RIGHT side-step holds facing fixed and moves perpendicular to it, and a
## lateral file-march or a drag-to-form-up can point `point - position` anywhere
## relative to the current facing. A block moving SIDEWAYS sweeps its DEPTH across the
## direction of travel, not its frontage, so reading the frontage alone regardless of
## `travel_dir` (as an earlier version of this fix did) under-clears a deep, narrow
## column moving off its own facing.
##
## The projection axis is the block's TRUE world-space file axis -- `facing.rotated(PI *
## 0.5 + _formation_angle)`, the same rotation soldier_world_slots() applies to every
## local slot (see soldier_block_world_angle(), which returns exactly this angle) --
## NOT raw `facing`. A folded quarter-turn (_formation_angle == +/-PI/2, a countermarch or
## about-face reform still settling) rotates the live grid 90 degrees without moving
## facing at all, so the file and depth axes swap relative to facing: reading raw facing
## (as an earlier version of this fix did) silently returns the WRONG one of the two
## half-extents while a fold is in progress -- under-clearing exactly the deep column
## this whole fix exists to protect, in precisely the maneuver where the block is
## already at its most vulnerable to a routing mistake.
##
## The grid's lag behind the fold (_grid_lag) is read only while it is an order's re-square
## (_grid_lag_resquare), which can stand at up to a quarter-turn: the clearance is then the
## widest swept width over every angle the grid has still to turn through, from where it
## stands back to the fold (max_swept_width), which narrows smoothly onto the fold's own
## width as the re-square closes. A march's small heading lag is left out, as reading it
## steered the march off the heading the lag was closing on and fed the lag back.
## The re-square lag is read only by a disciplined block not marching in haste
## (lag_reading_cannot_feed_back). Such a block's march turns its heading by a formed pivot
## (_rotate_facing_toward), which turns the slot grid with the heading and leaves the lag
## alone, or, while a maneuver holds its facing, through _reface onto a facing the order fixed.
## That _reface does write the lag, but only by the turn onto the fixed facing, which the
## clearance does not steer. A pivot's rate does bound how fast the re-square closes on a
## pivoting tick (_close_resquare_lag_in_pivot), but it never turns the lag away from the fold
## nor moves the fold it closes onto. Either way the clearance cannot grow the lag or move
## where it ends, so the loop a march lag closes cannot form. An undisciplined or hasty march
## turns its heading onto the path's bearing through _reface, which writes every correction
## into the lag, so it reads the fold alone, as before.
##
## Deliberately NOT the flat corner_clearance() (the corner man's full half-diagonal,
## folding in BOTH width and depth unconditionally) for a KNOWN travel direction: a
## straight, unturning leg only needs the width actually swept along that specific
## leg, not the worst case over every possible orientation. See corner_clearance()
## below for the margin PathField.next_step() still uses for every detour leg (the
## funnel corner, or the corridor waypoint it falls back to) -- a route can only
## reorient where a detour leg turns off the straight leg's bearing, so the fuller,
## pivot-radius-based allowance stays there regardless of the leg's own travel
## direction.
##
## `extents` lets a caller that already paid for _formation_local_half_extents() this
## tick (_move_to()) pass the value straight through instead of rebuilding it; UNKNOWN_
## EXTENTS (the default) means "not supplied," and this recomputes fresh -- every
## coordinate-negative sentinel works since a real half-extent is never negative.
func terrain_clearance(travel_dir: Vector2 = Vector2.ZERO, extents: Vector2 = UNKNOWN_EXTENTS) -> float:
	var half_extents: Vector2 = extents if extents.x >= 0.0 else _formation_local_half_extents()
	if travel_dir.length_squared() < 0.0001:
		return corner_clearance(half_extents)
	var dir: Vector2 = travel_dir.normalized()
	# The block's true world-space file-axis direction -- see the doc comment above for
	# why this can't be raw `facing` once a fold (_formation_angle != 0) is in progress.
	# u_axis.cross(dir) / u_axis.dot(dir) play the same role facing.cross(dir) /
	# facing.dot(dir) did before a fold was accounted for (u_axis reduces to
	# facing.rotated(PI*0.5) when _formation_angle == 0, and the two pairs of
	# cross/dot values are equal up to sign in that case, which absf() erases). The grid a
	# small heading correction left trailing (_grid_lag) is left out: it closes within a
	# bounded turn, and a clearance that read it would steer the march off the heading the
	# lag is still closing on, which turns the heading again and feeds the lag back.
	# An order's re-square (_grid_lag_resquare) is different: its lag can stand at up to a
	# quarter-turn, so the fold alone can name the wrong one of the two half-extents while the
	# grid turns out. The grid still has to pass through every angle between where it stands
	# and the fold, so the clearance is the widest swept width over those angles
	# (max_swept_width). That interval only narrows onto the fold as the re-square turns out,
	# so the clearance shrinks smoothly to the fold's own swept width as the lag closes,
	# rather than jumping, and a few degrees of residue clear about what the fold alone does.
	# Only where the march's heading cannot write the lag (see the doc comment above).
	if _grid_lag_resquare and _grid_lag != 0.0 and lag_reading_cannot_feed_back():
		var fold_axis: float = facing.angle() + PI * 0.5 + _formation_angle - dir.angle()
		return max_swept_width(half_extents, fold_axis, _grid_lag) + soldier_body_radius()
	var u_axis: Vector2 = Vector2.RIGHT.rotated(facing.angle() + PI * 0.5 + _formation_angle)
	var swept: float = half_extents.x * absf(u_axis.cross(dir)) + half_extents.y * absf(u_axis.dot(dir))
	return swept + soldier_body_radius()


## Whether this block's march turns its heading without writing the turn into the grid's lag:
## a disciplined block not marching in haste pivots as a formation (_move_to's
## pivot_as_formation), and a pivot turns the slot grid with the heading. An undisciplined or
## hasty march re-faces onto its path's bearing through _reface instead, which moves the lag
## by every heading correction, so a clearance that read the lag could steer it.
func lag_reading_cannot_feed_back() -> bool:
	return disciplined and not _is_move_order_in_haste()


## The widest a rectangle of half-extents `he` (local x, local y) sweeps across a line of
## travel while its local x axis turns from `from_angle` (rad, measured from the travel
## direction) through `sweep` more: he.x * |sin| + he.y * |cos| over that interval. It peaks
## at the rectangle's diagonal, so it is the larger end unless a diagonal angle lies within.
static func max_swept_width(he: Vector2, from_angle: float, sweep: float) -> float:
	var best: float = maxf(_swept_width(he, from_angle), _swept_width(he, from_angle + sweep))
	if sweep == 0.0:
		return best
	var lo: float = minf(from_angle, from_angle + sweep)
	var hi: float = maxf(from_angle, from_angle + sweep)
	var diag: float = atan2(he.x, he.y)
	for peak in [diag, PI - diag, PI + diag, -diag]:
		var k: float = ceilf((lo - peak) / TAU)
		if peak + k * TAU <= hi:
			return he.length()
	return best


static func _swept_width(he: Vector2, angle: float) -> float:
	return he.x * absf(sin(angle)) + he.y * absf(cos(angle))


## The margin PathField.next_step() uses for every detour leg -- rounding a blocking
## rect's corner in _funnel_corner, or the corridor waypoint it falls back to --
## the corner man's full half-diagonal (per _formation_local_half_extents() above,
## which already folds in a standing frontage_anchor_offset and any file-major
## depth imbalance -- see that function's own doc comment) plus his body radius,
## unlike terrain_clearance()'s direction-aware, travel-perpendicular swept width
## above. A detour leg is exactly where the route's direction -- and so the block's
## orientation relative to it -- can change, so the fuller, worst-case-over-any-
## orientation allowance belongs there regardless of which way the straight leg
## travels; see terrain_clearance()'s own doc comment for the split this answers.
## Also the value terrain_clearance() itself falls back to when its own travel
## direction is unknown, since this is exactly the maximum the direction-aware
## formula can ever return (both read the identical half-extents; a rotated
## rectangle's support function over every direction peaks at its own diagonal).
##
## Deliberately NOT the same value as _pivot_radius(): that one is still derived from
## files/UnitFormation.ranks_for()/pitches (the average-case headcount estimate), and
## can therefore read narrower than this function's live-slot extent -- a standing
## frontage_anchor_offset, or a file-major block with unevenly distributed survivors,
## both widen the real footprint past what _pivot_radius() assumes. The formed pivot's
## footspeed cap (UnitManeuver.wheel_gait_rate) reads _pivot_arm(), which takes the
## larger of the two; _formed_turn_gait_frac's depth ratio keeps _pivot_radius().
##
## `extents` -- see terrain_clearance()'s own doc comment for the sentinel convention.
func corner_clearance(extents: Vector2 = UNKNOWN_EXTENTS) -> float:
	var half_extents: Vector2 = extents if extents.x >= 0.0 else _formation_local_half_extents()
	return half_extents.length() + soldier_body_radius()


# How far apart two same-type units' funnel corners land, as a fraction of the
# clearance each already carries around the obstacle. Two units offset in
# opposite directions end up this many clearances apart -- enough to break
# the exact-tie deadlock (see funnel_lane_offset's own doc) without forcing
# either unit into a much more oblique detour than its un-offset corner.
# A tuned fraction, not a gameplay parameter: it exists purely to break a
# routing tie, the same role CORNER_STANDOFF plays in PathField itself.
#
# Deliberately SMALL, not "as large as the deadlock fix could tolerate": a
# larger fraction (tried up to 0.85) resolves the deadlock equally well, but
# forces the funnel-losing unit onto a visibly sharper, more oblique corner
# geometry that its own soldier bodies negotiate less smoothly -- a transient
# self-compression (this unit's own bodies packing tightly against each
# other while it threads the sharper turn), verified via the demo-defect
# scan's `overlap` check on demos/inputs/hill-cavalry-crowding.json. That
# relationship is NOT monotonic in the fraction -- 0.5 and 0.85 both produced
# a worse compression than 0.15 does, with a narrow, fraction-sensitive band
# around 0.75-0.8 that only barely cleared the check's floor (a margin under
# 0.05 world units, too thin to trust against any future retune or platform
# float difference) before getting worse again just above it. 0.15 is the
# smallest fraction that still reliably breaks the deadlock over a long
# trace (verified out to tick 1600) while keeping a comfortable margin
# (>0.4 wu at every checked tick, not a knife's edge) on every demo-defect
# verdict for both units.
const FUNNEL_LANE_SEPARATION_FRACTION := 0.15   # tuned

## A small, deterministic per-unit lateral offset passed to PathField.next_step's
## funnel corner, so two units of the same type routing around the same obstacle
## on the same side don't steer for the literal identical point.
##
## PathField deliberately never reads a unit's position or identity -- it's a
## pure function of the static obstacle set and the querying unit's own
## clearance, precisely so routing stays deterministic and replay-safe (see
## PathField's own class doc on why NavigationAgent2D's RVO was rejected). That
## means two same-type regiments (same terrain_clearance()) rounding the same
## corner compute the exact same waypoint. Regiment-level _separate() can't
## break the tie either -- it only pushes ENEMY pairs apart now; a same-team
## crowd is resolved purely by soldier-body collision, which fights the shared
## slot-grid target pulling both blocks right back onto each other and can take
## hundreds of ticks to give way.
##
## The fix is to break the tie before the units ever converge, not rely on
## physics to break it after they're jammed: derive a stable left/right lane
## from `uid`, the same idiom _separate() already uses for its own co-located
## push-apart tie-break (uid, not get_instance_id(), so it's replay-stable).
## The offset is applied along the corner's tangent direction, and only outward (see
## PathField._funnel_corner and RoundRock.lane_corner), so it never pulls a unit closer to the obstacle
## than its own clearance already allows -- the offset corner still has to
## pass the same full-margin sightline check as the unaffected one.
##
## Gated on two things, so a unit that isn't actually contesting a corner with
## anyone gets its exact, un-nudged geometric corner back instead of a perturbed
## one: (1) `point` is only reachable through a detour at all (PathField.active
## .is_leg_blocked) -- a unit on a clear straight line never reaches
## PathField._funnel_corner regardless, so there is nothing to tie-break; and
## (2) _has_congested_same_team_router() -- some other living unit on the same
## team is actually close enough, heading similarly enough, to plausibly be
## steering for this same corner right now. Applying the offset unconditionally
## to every detouring unit measurably perturbs routing on demos with no
## crowding at all -- solo terrain-routing is unaffected by either gate.
##
## The lane must stay a PURE function of this unit's own uid (never of which
## other units happen to be nearby right now) -- an earlier version derived it
## from a rank within the live congestion scan below, and that made the lane
## fluctuate as which other same-team units transiently satisfied the
## proximity/heading gate changed tick to tick, even for a genuine, stable
## two-unit contest (a third unit briefly marching in a similar direction
## nearby was enough to shift the rank). That showed up as new per-soldier
## body deformation on the standard demo catalog and was reverted in favor of
## this fixed-modulus scheme, which keeps the same time-invariance the
## original two-lane version had.
##
## FUNNEL_LANE_COUNT buckets spread evenly across the same [-1, +1] range the
## original two-lane scheme used (so the tuned FUNNEL_LANE_SEPARATION_FRACTION
## geometry stays valid), collapsing to the exact original -1/+1 split at
## FUNNEL_LANE_COUNT == 2. A larger bucket count means two contesters sharing
## the same uid-parity (e.g. uid 0 and uid 2) usually land in different
## buckets instead of colliding on the identical lane -- not a guarantee for
## every possible uid pair (two contesters exactly FUNNEL_LANE_COUNT apart
## still collide), but a large reduction from the original two-bucket split.
const FUNNEL_LANE_COUNT := 3   # tuned: see the doc comment above funnel_lane_offset()


## `extents` -- see terrain_clearance()'s own doc comment for the sentinel convention;
## _move_to() passes the extents it already computed this call through.
func funnel_lane_offset(point: Vector2, extents: Vector2 = UNKNOWN_EXTENTS) -> float:
	var travel_dir: Vector2 = point - position
	if PathField.active == null or not PathField.for_unit(self).is_leg_blocked(position, point, terrain_clearance(travel_dir, extents)):
		return 0.0
	if not _has_congested_same_team_router(extents):
		return 0.0
	var lane: float = (2.0 * float(posmod(uid, FUNNEL_LANE_COUNT)) / float(FUNNEL_LANE_COUNT - 1)) - 1.0
	# corner_clearance(), not terrain_clearance(): the waypoint this offset perturbs is
	# the shared FUNNEL CORNER itself (PathField._funnel_corner, grown by
	# corner_clearance() -- see _move_to's next_step call), not the straight-leg
	# sightline. Scaling from the smaller, direction-aware terrain_clearance() instead
	# under-separates two contesting units: for a deep, narrow column the two can differ
	# by more than an order of magnitude (~22.5wu of straight-leg clearance against a
	# ~356wu corner grow for the same 3-file column), so the tie-break lane would be a
	# few world units wide against a corner over a hundred wu wide -- nowhere near
	# enough to break a same-corner deadlock between two such columns.
	return lane * corner_clearance(extents) * FUNNEL_LANE_SEPARATION_FRACTION


# How far apart two same-team units' own corner clearances may sum to (as a
# multiple) and still count as "close enough to plausibly be funneling onto
# the same corner" -- see _has_congested_same_team_router. Scales with each
# pair's own footprint (corner_clearance already does, per-unit) rather than
# a flat world-unit distance, so a pair of small skirmishers doesn't inherit
# a cavalry pair's much wider "nearby" radius. A tuned fraction, the same
# family as FUNNEL_LANE_SEPARATION_FRACTION above: it exists purely to decide
# when the tie-break is worth paying for, not a gameplay parameter. Verified
# against a repro of two Cavalry regiments spawned 229 wu apart, each carrying
# ~219 wu of corner clearance -- comfortably inside this radius at every tick
# of the march -- and the site's wider demo catalog.
const FUNNEL_CONGESTION_RANGE_FACTOR := 1.0   # tuned

## Whether another living same-team unit is close enough, and heading closely
## enough in the same general direction, that it could plausibly be steering
## for this same (or a directly conflicting) funnel corner right now -- the
## condition funnel_lane_offset() gates its tie-break nudge on.
##
## Deliberately coarse: proximity plus heading alignment, not "is the other
## unit also blocked by literally the same rect right now" -- confirming that
## would need a second PathField query (and the other unit's own current
## destination, which Unit doesn't expose to a third party) for every
## candidate, exactly the complexity this check exists to avoid. Two same-team
## units genuinely converging on the same fixed corner necessarily close
## distance with each other well before either reaches the obstacle itself --
## the corner is a static point (PathField never reads position or identity),
## so marching toward it is marching toward each other too -- so proximity
## alone reliably fires with room to spare before the pair is anywhere close
## to actual soldier-body contact.
##
## `extents` -- see terrain_clearance()'s own doc comment for the sentinel convention;
## used only for THIS unit's own corner_clearance(). Every SCANNED unit `u` instead
## gets a cheap O(1) estimate, `u._pivot_radius() + u.soldier_body_radius()` -- the
## old pivot-radius clearance formula, not `u.corner_clearance()`'s exact live-slot
## value. This is deliberately the one place this fix keeps the coarser estimate: the
## property this fix corrects (an anchored, uneven file-major, or relief-widened block's
## live-slot corner extent can be WIDER than _pivot_radius() assumes, so that estimate
## is not an upper bound and must not be relied on as one) matters for a unit's OWN
## terrain/corner queries, which directly bound how close IT routes to solid terrain
## -- but here `u` is a candidate in a same-team congestion HEURISTIC, compared only
## against a squared-distance threshold to decide whether a tie-break nudge is worth
## computing at all. Under- or over-estimating that gate by the same margin this fix
## corrects for elsewhere changes nothing about whether either unit's own routing
## stays clear of terrain; it only shifts, by a small margin, which ticks two
## contesting units' funnel corners get nudged apart on. Calling u.corner_clearance()
## here instead would force an O(soldiers) formation_slots() rebuild on every
## same-team unit in the scene, every tick, for every moving unit doing the
## scanning -- O(units^2 x soldiers) in the worst case -- to refine a value this
## function only ever compares to a squared distance.
func _has_congested_same_team_router(extents: Vector2 = UNKNOWN_EXTENTS) -> bool:
	# corner_clearance(), not terrain_clearance(): the corner this gate is checking
	# proximity to is itself placed using corner_clearance()'s margin (PathField's
	# own corner_clearance argument), so the "are we both plausibly funneling onto
	# the SAME corner" radius has to match that, not the smaller, direction-aware
	# straight-leg margin -- a deep column travelling along its own facing has a
	# much smaller terrain_clearance() than the corner it may actually be
	# converging on with a teammate.
	var own_corner_clearance: float = corner_clearance(extents)
	for node in get_tree().get_nodes_in_group("units"):
		var u: Unit = node as Unit
		if u == null or u == self or u.team != team or u.state == State.DEAD:
			continue
		var u_radius: float = u._pivot_radius() + u.soldier_body_radius()
		var nearby_radius: float = (own_corner_clearance + u_radius) * FUNNEL_CONGESTION_RANGE_FACTOR
		# OPTIMIZATION: Use distance_squared_to instead of distance_to to avoid expensive sqrt
		if position.distance_squared_to(u.position) > nearby_radius * nearby_radius:
			continue
		if facing.dot(u.facing) < 0.0:   # roughly the same general direction, not opposed
			continue
		return true
	return false


## The formation grid's per-axis SLOT-CENTER pitch in world units: the per-type
## file/rank spacing scaled by the formation-mode density (TIGHT/LOOSE/shield wall).
## Every slot-geometry consumer reads these two accessors rather than combining the
## raw fields, so the density scaling can't be forgotten on one axis.
func file_pitch_wu() -> float:
	return file_pitch * spacing_scale


func rank_pitch_wu() -> float:
	return rank_pitch * spacing_scale


## Empty edge-to-edge gap between adjacent files, derived from the stored
## slot-center pitch minus the two soldiers' half-widths. Synaspismos / cavalry
## knee-to-knee sit at ~0 (marks touch); a negative value is overlapping bodies
## (Shield Wall / Testudo squeeze below the floor). This -- not a close/regular
## label -- is what file-through relief keys off. Same identity as rank_clearance_wu
## (center pitch minus body half-extents); cavalry uses the horse body, foot the man.
func file_clearance_wu() -> float:
	return file_pitch_wu() - 2.0 * soldier_body_radius()


## Empty edge-to-edge gap between adjacent ranks, same identity as file_clearance_wu:
## slot-center pitch minus two body half-extents. The sim body is still a circle
## (MARK_RADIUS / CAV_MARK_RADIUS), so rank currently subtracts the same radius as
## file. Cavalry's 3 m rank pitch therefore reports a large derived gap; a horse
## AABB whose length is ~3x shoulder width (Aelian) would bring stacked-rank
## clearance near zero the way knee-to-knee files already are.
func rank_clearance_wu() -> float:
	return rank_pitch_wu() - 2.0 * soldier_body_radius()


## Formation spacing scale for a given formation `mode`, pure and independent of a live
## unit. This is the piece of set_formation's mode dispatch that Battle._spawn_line also
## needs -- to size a regiment's formation footprint (UnitFormation.half_width_for_soldiers)
## BEFORE the Unit node exists to call set_formation on. set_formation itself calls this
## rather than repeating the mapping, so the two can't drift apart.
static func spacing_scale_for_mode(mode: int) -> float:
	if mode == FORMATION_SHIELD_WALL:
		return SHIELD_WALL_SPACING_SCALE
	if mode == FORMATION_TESTUDO:
		return TESTUDO_SPACING_SCALE
	if mode == FORMATION_LOOSE:
		return LOOSE_SPACING_SCALE
	if mode == FORMATION_NORMAL:
		return NORMAL_SPACING_SCALE
	return TIGHT_SPACING_SCALE   # TIGHT, SQUARE, SCHILTRON stay on the authored floor


## Change the regiment's formation and recalculate its separation footprint.
## Uses _base_separation_radius (which absorb() keeps updated) so a formation
## cycle on a merged unit doesn't discard the merge-widened body.
##
## A change of formation while the block opens out for a drill (_begin_opening) is a newer order:
## it ends the opening and drops the drill that waits on it. The opening itself takes open order
## before it is under way, and a drill ends before it changes the order, so neither ends itself.
func set_formation(mode: int) -> void:
	if mode != formation_mode:
		squared_up_from = NOT_HIS_SQUARE
		if _drill_opening:
			_end_explicatio_drill()
		# A new stance re-deals every slot, so no man is still walking to the slot a
		# hold-ground re-square gave him.
		clear_couple_transit()
		# A deliberate reshape. The square slot pairing is taken from where the men
		# stand at the moment the square forms (_ensure_square_slot_assignment), so a
		# pairing left over from an earlier square must not survive a spell back in
		# line: the bodies have moved since, and reusing it would put the reform back
		# on an arbitrary labelling. -1 forces the next query to pair fresh.
		_square_slot_files = -1
		_apply_moving_reshape_penalty()
		# The stance's own pitch/footprint is about to change, so every body still has to
		# cross from its old spacing to the new one -- arm the standoff watch the same as any
		# other re-slot, sized off the current (pre-change) file count's own reform bound.
		_arm_standoff_settle_window(_reform_timeout())
	formation_mode = mode
	var base := _base_separation_radius
	# The close-order stances all build on TIGHT's locked-shield collision footprint.
	# SQUARE and SCHILTRON also pack to that floor but relay out their GRID as a real
	# square (soldier_world_slots / UnitFormation.square_slots), not the wide line --
	# they're the same hollow-square geometry, differing only in their combat tuning
	# (see the constants above). SHIELD_WALL and TESTUDO go further and squeeze the grid
	# spacing itself below the floor -- a real, measurably tighter block -- on top of
	# sharing the tight collision footprint.
	if mode == FORMATION_TIGHT or mode == FORMATION_SQUARE or mode == FORMATION_SCHILTRON:
		separation_radius = base * TIGHT_SEPARATION_SCALE
	elif mode == FORMATION_SHIELD_WALL:
		separation_radius = base * TIGHT_SEPARATION_SCALE
	elif mode == FORMATION_TESTUDO:
		separation_radius = base * TIGHT_SEPARATION_SCALE
	elif mode == FORMATION_LOOSE:
		separation_radius = minf(SEPARATION_RADIUS_MAX, base * LOOSE_SEPARATION_SCALE)
	else:
		separation_radius = base
	spacing_scale = spacing_scale_for_mode(mode)
	_reset_shield_hold_angles()
	note_front_depth()   # a square or a narrower stance can deepen the block


## Penalize mid-move formation density, stance, or frontage changes when moving
## faster than walk speed: drop to walk_speed, clear charge gait, and inflict
## transient cohesion and fatigue penalties.
func _apply_moving_reshape_penalty() -> void:
	if _current_speed > walk_speed:
		_current_speed = walk_speed
		if _approach_velocity.length_squared() > 0.0001:
			_approach_velocity = _approach_velocity.normalized() * _current_speed
		if current_order != null and current_order.gait > GAIT_WALK:
			current_order.gait = GAIT_WALK
		cohesion = maxf(SPRINT_RESHAPE_COHESION_FLOOR, cohesion - SPRINT_RESHAPE_COHESION_PENALTY)
		fatigue = minf(100.0, fatigue + SPRINT_RESHAPE_FATIGUE_PENALTY)


## The rest-pose hold angle for this unit's weapon type (docs/soldier-loadout-design.md
## phase 3): read by _build_figure_meshes to orient the figure's held-item glyph (today,
## only the FOOT_SPEAR spear glyph -- see UnitMeshes.figure_mesh's own doc comment for
## why the others don't consume it yet). An unknown weapon id resolves to 0.0, the same
## defensive fallback shield_rest_angle below uses.
func weapon_rest_angle() -> float:
	var w: Weapon = LoadoutRegistry.weapon(weapon_type_id)
	if w == null:
		return 0.0
	return w.default_hold_angle


## The rest-pose hold angle for this unit's shield type: the single source every
## hold-angle default reads (SoldierBodies.seed, its tail resize, and the
## formation-change reset below). An unknown shield id resolves to 0.0 —
## defensive; the registry resolves every id the spawn path seeds.
func shield_rest_angle() -> float:
	var shield: Shield = LoadoutRegistry.shield(shield_type_id)
	if shield == null:
		return 0.0
	return shield.default_hold_angle


## Reset every soldier's shield hold angle (see docs/soldier-loadout-design.md,
## phase 2) back to its shield type's rest pose. Called on every set_formation()
## so posture state never carries a stale angle across a formation change. Today
## every soldier in a regiment carries the same shield type (phase 1's
## uniform-per-unit loadout), so this is a uniform fill; a real per-formation
## "locked" angle (shield-wall's edge-to-edge lock, testudo's overhead roof) is
## the formation-geometry work's concept to define spatially — this phase only
## keeps the data available and correctly defaulted, it does not yet compute a
## formation-specific angle. Representational only: nothing reads this array for
## combat or rendering yet (rendering is phase 3).
func _reset_shield_hold_angles() -> void:
	if _sim_soldier_shield_hold_angle.is_empty():
		return   # bodies not seeded yet; SoldierBodies.seed will fill it from scratch
	_sim_soldier_shield_hold_angle.fill(shield_rest_angle())


## Set the regiment's frontage (file count), and optionally an anchor shift for an
## asymmetric explicatio/duplicatio (UnitFormation.anchor_shift; 0.0 is the plain
## centred behaviour). Clamped to [1, max_soldiers]; the formation grid
## (UnitFormation.slots) picks both up on the next tick and the soldier bodies ease
## toward the reshaped slots at velocity (no teleport).
## `anchor_offset` is in the unmirrored local frame (unmirrored_anchor_offset is the standing
## offset in that frame), so a standing about-face mirror is baked first: written under the
## mirror, the shift would land on the opposite flank.
##
## `explicatio_drill` (UnitFormation.ExplicatioDrill) names the drill a widen is (the B key, the
## turn-and-unfold combo), as against any other change of width that happens to double the
## files (NONE). A standing file-major block doubled by a drill does the drill
## (_begin_explicatio), from wherever its men stand: each man follows a man he can see until
## every man has taken his place (_can_deal_explicatio says which blocks can). Any other change,
## a drill that cannot double the files, a block on the march, a block whose grid stands
## turned from its facing, and the combo's widen, which doubles the turned block's files against
## the width it had before the turn and so is the drill only for a block as deep as it was wide,
## re-deal the files from the bodies as before (_ensure_file_assignment). `held_flank` is the
## flank the order holds (UnitFormation.Anchor: -1 left, +1 right, 0 about the middle), whose
## file stands (UnitFormation.explicatio_lane_split); it is the order's choice, not read off
## `anchor_offset`, which a held widen before this one leaves standing.
## `explicatio_side` (UnitFormation.ExplicatioSide) is the side of each file its interval opens
## on, and `explicatio_ground` (UnitFormation.ExplicatioGround) whether the widened line keeps
## its file pitch or its ground. A widen that keeps its ground closes the block by one order of
## spacing (denser_formation_mode) as its files double, drill or lateral deal; a block with no
## closer order to take cannot keep its ground, and that widen is reported as an error, with
## the width left as it was (Battle.enqueue_file_double never issues one, and no live combo does:
## quarter_turn_explicatio always lengthens). A widen on the same ground opens every interval on one side
## (UnitFormation.explicatio_ground_side: the spear side for OUTWARD or INWARD about the middle,
## the side away from a held flank), so every file it had keeps its ground.
## A narrowing to half the files with an `explicatio_drill` other than NONE, of a block whose
## files an explicatio dealt (explicatio_undoable), is that explicatio in reverse
## (_begin_duplicatio): the men who went up the intervals go back, on the file the explicatio
## stood on (the flank it held, _explicatio_held), not on `held_flank`, so a held flank does not
## move. It keeps the ground the explicatio kept (_explicatio_ground), not
## `explicatio_ground`: an explicatio on the same ground is undone by opening the block one order
## (sparser_formation_mode), where there is a looser line order to take; else the files close up.
## `duplicatio_march` (DuplicatioMarch.Reading) is how the men who went up march back: walking,
## or facing about; any other change of width ignores it. `explicatio_opening`
## (ExplicatioOpening.Reading) is whether a drilled widen's files open out before its men step
## into the intervals (ExplicatioOpening.hold_unopened) or as they do.
## `close_order` (CloseOrderDrill.Reading) is what a drill, the explicatio or the duplicatio that
## undoes it, does when the block stands closer than open order (in_close_order): the block opens
## out to open order first (_begin_opening) and then does the drill, or the order is refused, said
## out loud, with the width left as it was. A change of width that is not dealt as the drill
## ignores it. A drilled widen about the middle with rock in the way of one wing only holds the flank
## beside the rock instead (OpensAway), on new ground from open order or as the close block opens out.
func set_frontage(files: int, anchor_offset: float = 0.0,
		explicatio_drill: int = UnitFormation.ExplicatioDrill.NONE,
		held_flank: int = UnitFormation.Anchor.CENTRE,
		explicatio_side: int = UnitFormation.ExplicatioSide.OUTWARD,
		explicatio_ground: int = UnitFormation.ExplicatioGround.LENGTHEN,
		duplicatio_march: int = DuplicatioMarch.Reading.WALK,
		explicatio_opening: int = ExplicatioOpening.Reading.TOGETHER,
		close_order: int = CloseOrderDrill.Reading.OPEN_FIRST) -> void:
	var old_files: int = UnitFormation.frontage(self)
	FilesFallBack.forget(self)   # the front the order gives is the block's now
	var target_files: int = clampi(files, 1, maxi(1, max_soldiers))
	var marching: bool = explicatio_drill != UnitFormation.ExplicatioDrill.NONE \
			and MarchingExplicatio.can(self, old_files, target_files, explicatio_ground)
	if marching and not MarchingExplicatio.is_ready(self):
		if close_order == CloseOrderDrill.Reading.REFUSE and in_close_order(formation_mode):
			drill_refused.emit(CloseOrderDrill.refusal("explicatio"))
		else:
			MarchingExplicatio.form_first(self, {"kind": "frontage", "from": old_files,
					"files": files, "anchor_offset": anchor_offset, "pitch": file_pitch_wu(),
					"drill": explicatio_drill, "held": held_flank, "side": explicatio_side,
					"ground": explicatio_ground, "march": duplicatio_march,
					"opening": explicatio_opening, "close_order": close_order})
		return
	IntervalsOpen.all_step_in(self)
	_widens_when_square = {}
	if explicatio_drill != UnitFormation.ExplicatioDrill.NONE and target_files > old_files \
			and _stands_to_deal_explicatio(old_files, target_files):
		if SquaresFirst.dresses(self):
			# It dresses first, and does the drill once its ranks are square (SquaresFirst.step).
			_widens_when_square = {"kind": "frontage", "from": old_files, "files": files,
					"anchor_offset": anchor_offset, "pitch": file_pitch_wu(),
					"drill": explicatio_drill, "held": held_flank, "side": explicatio_side,
					"ground": explicatio_ground, "march": duplicatio_march,
					"opening": explicatio_opening, "close_order": close_order}
			return
		if SquaresFirst.turned_about(self):
			anchor_offset = SquaresFirst.count_from_new_front(self, old_files, anchor_offset)
	var close: bool = in_close_order(formation_mode)
	var widen: bool = explicatio_drill != UnitFormation.ExplicatioDrill.NONE and target_files > old_files \
			and _can_deal_explicatio(old_files, target_files)
	var opens: bool = close and close_order == CloseOrderDrill.Reading.OPEN_FIRST
	var lengthens: bool = not close and explicatio_ground == UnitFormation.ExplicatioGround.LENGTHEN
	if widen and (opens or lengthens):
		# With rock in the way of one wing, the file beside it stands, as the block opens out and in the drill.
		var beside: int = OpensAway.held(self, target_files, held_flank)
		if beside != held_flank:
			anchor_offset += UnitFormation.anchor_shift(old_files, target_files, file_pitch_wu(), beside)
			held_flank = beside
	if explicatio_drill != UnitFormation.ExplicatioDrill.NONE and close:
		var undo: bool = target_files * 2 == old_files and _undo_opens_first()
		if widen or undo:
			if close_order == CloseOrderDrill.Reading.REFUSE:
				# A refusal the player chose (CloseOrderDrill.Reading.REFUSE): an expected outcome,
				# said through the signal, not an error.
				drill_refused.emit(CloseOrderDrill.refusal(
						"explicatio" if widen else "duplicatio"))
				return
			# The file that stands in the drill stands while the block opens: the explicatio's on
			# the flank this order holds, the duplicatio's on the flank its explicatio held.
			var stand: int = UnitFormation.explicatio_stand_old_file(old_files, held_flank) \
					if widen else _explicatio_stand_file
			if _begin_opening(stand, {"kind": "frontage", "files": files,
					"anchor_offset": anchor_offset, "pitch": file_pitch_wu(),
					"drill": explicatio_drill, "held": held_flank, "side": explicatio_side,
					"ground": explicatio_ground, "march": duplicatio_march,
					"opening": explicatio_opening, "close_order": close_order}):
				return
	var denser: int = -1
	if explicatio_ground == UnitFormation.ExplicatioGround.SAME_GROUND \
			and explicatio_drill != UnitFormation.ExplicatioDrill.NONE and target_files > old_files:
		denser = denser_formation_mode(formation_mode)
		if denser < 0:
			push_error("Unit.set_frontage: a widen on the same ground needs a closer order than "
					+ "formation %d, and there is none; the width stays %d" % [formation_mode,
					old_files])
			return
	# A drilled narrowing of a block whose files an explicatio dealt is that explicatio in reverse.
	var back: Dictionary = {}
	var sparser: int = -1
	if explicatio_drill != UnitFormation.ExplicatioDrill.NONE and target_files * 2 == old_files \
			and explicatio_undoable():
		back = DuplicatioDrill.reverse_assignment(_sim_soldier_file, _sim_soldier_rank,
				_sim_soldier_role, target_files, _explicatio_lane_split, _explicatio_inward)
		# The stations they go back to are on the ground the explicatio kept, not the order's reading now.
		if _explicatio_ground == UnitFormation.ExplicatioGround.SAME_GROUND:
			sparser = sparser_formation_mode(formation_mode)
	_bake_formation_mirror()
	_end_explicatio_drill()   # a new width supersedes a drill still under way
	var dealt: Dictionary = {}
	var side: int = UnitFormation.explicatio_ground_side(explicatio_side, explicatio_ground,
			held_flank)
	var split: int = UnitFormation.explicatio_lane_split(old_files, held_flank, side)
	var inward: bool = UnitFormation.explicatio_inward(held_flank, side)
	if explicatio_drill != UnitFormation.ExplicatioDrill.NONE \
			and _can_deal_explicatio(old_files, target_files):
		dealt = UnitFormation.explicatio_assignment(_sim_soldier_file, _sim_soldier_rank,
				old_files, split, explicatio_drill, inward)
		if (dealt["files"] as PackedInt32Array).size() != soldiers:
			# _can_deal_explicatio checked the assignment the deal splits, so this is a bug: say
			# so, and widen with the lateral deal rather than leave the files half dealt.
			push_error("Unit.set_frontage: the explicatio deal of %d men on %d files came back "
					% [soldiers, old_files] + "empty; widening with the lateral deal instead")
			dealt = {}
	frontage_override = target_files
	frontage_anchor_offset = anchor_offset
	if frontage_override != old_files:
		clear_couple_transit()   # a new frontage re-deals every slot (see set_formation)
		_last_reshape_tick = Engine.get_physics_frames()
		_last_reshape_widened = frontage_override > old_files
		_apply_moving_reshape_penalty()
		# File-doubling is the lateral-file-crossing case the standoff pass exists for --
		# arm the watch using the reshape-specific bound (old shape's diagonal plus the
		# new one's), captured before the frontage actually changes underneath it.
		_arm_standoff_settle_window(_reshape_timeout(old_files))
	if denser >= 0:
		set_formation(denser)   # the inserted files halve the pitch on the same ground
	if sparser >= 0:
		set_formation(sparser)   # the files go back out of the gaps, and the line keeps its ground
	if not dealt.is_empty():
		_begin_explicatio(dealt, old_files, held_flank, explicatio_drill, split, inward)
		_explicatio_opening = explicatio_opening
		_explicatio_ground = explicatio_ground
		_explicatio_held = held_flank
	if not back.is_empty():
		_begin_duplicatio(back, target_files, _explicatio_held, duplicatio_march)
	if marching:
		MarchingExplicatio.begin(self, old_files, split, explicatio_drill, inward,
				explicatio_opening)
		_explicatio_ground = explicatio_ground
		_explicatio_held = held_flank
	elif frontage_override != old_files and dealt.is_empty() and back.is_empty():
		send_to_new_places(_reshape_timeout(old_files))
	note_front_depth()   # a narrower frontage deepens the block


## The next closer order of spacing than formation `mode`, the one a widen on the same ground
## takes (UnitFormation.ExplicatioGround.SAME_GROUND): open order (LOOSE, four times the
## authored pitch) into compact (NORMAL, twice it), and compact into locked shields (TIGHT, the
## authored pitch), as Asclepiodotus 4.1's four cubits, two and one. -1 for every other
## formation, which has no closer line order to take.
static func denser_formation_mode(mode: int) -> int:
	if mode == FORMATION_LOOSE:
		return FORMATION_NORMAL
	if mode == FORMATION_NORMAL:
		return FORMATION_TIGHT
	return -1


## Of the files with a leader (`led`, keyed by file id), the one nearest `wanted`, the lower of a
## tie; -1 when no file has one. The file that stands in a duplicatio (_begin_duplicatio).
static func nearest_led_file(led: Dictionary, wanted: int) -> int:
	var best: int = -1
	for f in led:
		var d: int = absi(f - wanted)
		if best < 0 or d < absi(best - wanted) or (d == absi(best - wanted) and f < best):
			best = f
	return best


## Whether formation `mode` stands closer than open order (FORMATION_LOOSE, four times the authored
## pitch, Asclepiodotus 4.1's four cubits), where the drills that march men between the files or
## through the block are done (CloseOrderDrill): compact, locked shields, the shield wall and the
## testudo do; open order does not.
static func in_close_order(mode: int) -> bool:
	return spacing_scale_for_mode(mode) < LOOSE_SPACING_SCALE


## The next opener order than formation `mode`, the one a duplicatio on the same ground takes as
## the men an explicatio inserted go back out of the gaps (denser_formation_mode's reverse):
## locked shields into compact, compact into open order. -1 for open order and every other
## formation, which keep their pitch: their files close up instead.
static func sparser_formation_mode(mode: int) -> int:
	if mode == FORMATION_TIGHT:
		return FORMATION_NORMAL
	if mode == FORMATION_NORMAL:
		return FORMATION_LOOSE
	return -1


## Whether a duplicatio of this block can be dealt as the explicatio that dealt its files done in
## reverse (DuplicatioDrill): the files, ranks and roles stand as an explicatio dealt them, whichever
## man holds each since (NeighboursTrade; a re-deal of the files takes the roles away), and the block
## is a file-major line
## standing square to its facing, not fighting, as for the explicatio (_can_deal_explicatio).
## A countermarch or about-face since the explicatio turns the block about and takes the roles
## away (reform_ranks), and while the mirror it arms stands over the files (_formation_mirror_x)
## the block is refused as well. Battle.enqueue_file_double asks it to mark a narrowing as the
## drill.
func explicatio_undoable() -> bool:
	if soldiers <= 0 or in_square() or not _effective_file_major_reform() \
			or _sim_soldier_pos.size() < soldiers or state != State.IDLE or has_move_target \
			or is_engaged() or cos(grid_fold()) < 1.0 - 1e-6 or _formation_mirror_x \
			or _sim_soldier_role.size() != soldiers:
		return false
	var files: int = UnitFormation.frontage(self)
	if files % 2 != 0 or _file_assignment_files != files:
		return false
	var back: Dictionary = DuplicatioDrill.reverse_assignment(_sim_soldier_file,
			_sim_soldier_rank, _sim_soldier_role, files / 2, _explicatio_lane_split,
			_explicatio_inward)
	return not back.is_empty()


## The drill a duplicatio of this block undoes (UnitFormation.ExplicatioDrill), read off the
## roles the explicatio left (DuplicatioDrill.reverse_assignment); NONE when it cannot be undone
## (explicatio_undoable). Battle.enqueue_file_double records it on the narrowing.
func explicatio_undo_drill() -> int:
	if not explicatio_undoable():
		return UnitFormation.ExplicatioDrill.NONE
	return DuplicatioDrill.reverse_assignment(_sim_soldier_file, _sim_soldier_rank,
			_sim_soldier_role, UnitFormation.frontage(self) / 2, _explicatio_lane_split,
			_explicatio_inward)["drill"]


## Begin the explicatio in reverse that `back` (DuplicatioDrill.reverse_assignment) sets out onto
## `new_files` files held on `held_flank` (-1 left, +1 right, 0 about the middle): install each
## man's old file and rank, with no roles, and choose the file that stands
## (UnitFormation.explicatio_stand_old_file), or the nearest file with a leader. Its leader holds
## his ground and every other man follows a man he can see (_refresh_duplicatio_follow) until
## every man has taken his place, as in the explicatio (_advance_explicatio_drill). When `march`
## (DuplicatioMarch.Reading) is FACE_ABOUT the men take their own facings, so the men who went up
## can face about (_turn_men_to_their_fronts).
func _begin_duplicatio(back: Dictionary, new_files: int, held_flank: int,
		march: int = DuplicatioMarch.Reading.WALK) -> void:
	var files_out: PackedInt32Array = back["files"]
	var ranks_out: PackedInt32Array = back["ranks"]
	var led: Dictionary = {}
	for i in range(soldiers):
		if ranks_out[i] == 0:
			led[files_out[i]] = i
	var stand_file: int = Unit.nearest_led_file(led,
			UnitFormation.explicatio_stand_old_file(new_files, held_flank))
	_sim_soldier_file = files_out
	_sim_soldier_rank = ranks_out
	_sim_soldier_role = PackedByteArray()   # the roles belonged to the files the explicatio dealt
	_file_assignment_files = new_files
	note_file_assignment_changed(DealUnderWay.Then.OVER)
	_explicatio_reverse = true
	_duplicatio_returning = back["returning"]
	_explicatio_stand_file = stand_file
	_explicatio_stand_point = _sim_soldier_pos[led[stand_file]]
	_explicatio_following = PackedByteArray()
	_explicatio_following.resize(soldiers)
	_explicatio_following.fill(1)
	_explicatio_seen_at = PackedVector2Array()   # nobody has seen anybody for a tick yet
	_explicatio_touched = PackedVector2Array()
	_explicatio_drill = back["drill"]
	_explicatio_follow_frame = -1
	_duplicatio_march = march
	if march == DuplicatioMarch.Reading.FACE_ABOUT:
		# TODO(#1955): a unit-level hold on the men's facings, after the existing per-soldier
		# facing ownership; facing that comes from the men retires it.
		_per_soldier_facing = true
		_duplicatio_facing_owned = true


## Open the block out to open order before the drill `then` asks for (CloseOrderDrill.OPEN_FIRST):
## the block takes open order's pitch (set_formation(FORMATION_LOOSE)), and its men open out to it
## from where they stand, each keeping his file and rank, read as the duplicatio reads files that
## all stay (DuplicatioDrill.follow_plan, _refresh_duplicatio_follow with nobody going back):
## every man behind the head of his file a rank pitch behind the man ahead of him, on his file
## leader's line; every file leader a file pitch across from the next one toward the file that
## stands (`stand_wanted`, or the nearest file with a leader), level with the guide; and that
## file's leader holding the ground he stands on. Nobody walks to a slot. Once every man has taken
## his place (_advance_explicatio_drill) the block does `then` from open order (_after_opening).
## A standing about-face mirror is baked first, so the file ids run to the men's right, as for the
## drill. False, with the order left to go on as it came, when no file has a leader to stand.
func _begin_opening(stand_wanted: int, then: Dictionary) -> bool:
	_bake_formation_mirror()
	_end_explicatio_drill()   # a new order supersedes a drill still under way
	var files: int = formation_files(soldiers)
	_ensure_file_assignment(soldiers, files)
	if _sim_soldier_file.size() != soldiers or _sim_soldier_pos.size() < soldiers or soldiers <= 0:
		return false
	write_down_ranks()   # the opening follows by rank
	var led: Dictionary = {}
	for i in range(soldiers):
		if _sim_soldier_rank[i] == 0:
			led[_sim_soldier_file[i]] = i
	var stand: int = Unit.nearest_led_file(led, stand_wanted)
	if stand < 0:
		return false
	set_formation(FORMATION_LOOSE)
	_drill_opening = true
	_duplicatio_returning = PackedByteArray()
	_duplicatio_returning.resize(soldiers)   # nobody goes back: every man keeps his file
	_explicatio_stand_file = stand
	_explicatio_stand_point = _sim_soldier_pos[led[stand]]
	_explicatio_following = PackedByteArray()
	_explicatio_following.resize(soldiers)
	_explicatio_following.fill(1)
	_explicatio_seen_at = PackedVector2Array()   # nobody has seen anybody for a tick yet
	_explicatio_touched = PackedVector2Array()
	_explicatio_follow_frame = -1
	_opening_then = then
	return true


## Whether a drilled change of width in `direction` (+1 the explicatio, -1 the duplicatio that
## undoes it) would be dealt to this block as the drill while it stands in close order
## (in_close_order), so that CloseOrderDrill's reading applies to it (set_frontage): the widen
## doubles the files the block can deal the drill on (_can_deal_explicatio, which brings the
## assignment up to date as a slot query would), the narrowing undoes an explicatio.
func drill_in_close_order(direction: int) -> bool:
	if not in_close_order(formation_mode) or direction == 0:
		return false
	var files: int = UnitFormation.frontage(self)
	if direction > 0:
		var wide: int = UnitFormation.widened_files(soldiers, files)
		return _can_deal_explicatio(files, wide) or (_stands_to_deal_explicatio(files, wide)
				and (SquaresFirst.under_way(self) or SquaresFirst.turned_about(self)))
	return _undo_opens_first()


## Whether a duplicatio undoing this block's explicatio from close order opens the block first: it
## does unless the explicatio kept its ground (SAME_GROUND) and the block still stands one order
## from open order: the reverse then takes the men back out of the intervals and so opens the order
## itself (Asclepiodotus 10.20 on 10.17), the drill in open order run backward. A block closed
## further since (locked shields after the same-ground widen) opens first like any other.
func _undo_opens_first() -> bool:
	if not explicatio_undoable() or not in_close_order(formation_mode):
		return false
	if _explicatio_ground != UnitFormation.ExplicatioGround.SAME_GROUND:
		return true
	return in_close_order(sparser_formation_mode(formation_mode))


## Do the order `then` that waited on the block opening out (_begin_opening), now from open order:
## the change of width (set_frontage), its anchor shift scaled from the pitch it was given at to
## open order's, since the shift is files times the pitch (UnitFormation.anchor_shift), or the
## countermarch. Nothing for an empty `then`.
func _after_opening(then: Dictionary) -> void:
	match String(then.get("kind", "")):
		"frontage":
			var given: float = float(then["pitch"])
			var scale: float = file_pitch_wu() / given if given > 0.0 else 1.0
			set_frontage(int(then["files"]), float(then["anchor_offset"]) * scale,
					int(then["drill"]), int(then["held"]), int(then["side"]), int(then["ground"]),
					int(then["march"]), int(then["opening"]), int(then["close_order"]))
		"countermarch":
			countermarch(int(then["variant"]), int(then["close_order"]))


## Whether a change from `old_files` to `new_files` can be done as an explicatio drill, from what
## the men are doing: a file-major line (not a square) doubling its files, standing (the drill
## on the march is still to do), not fighting, with an assignment on the old files for the drill to
## split, whose files run the way its men face. The men need not stand on their slots: the drill
## reads each man's file, rank and body where he is. But each man follows the man ahead of him in
## his file and dresses to his own right, so the grid's front must be the men's front: a block
## whose grid stands turned from its facing (the half-turn fold an about-face leaves, or a lag the
## grid still trails) has its file leaders behind its men and its file ids growing to their left,
## and a drill dealt on it would send each file through the file beside it. Brings the assignment
## up to date first, as a slot query would, which deals the files from where the men stand when
## the width has changed under them.
func _can_deal_explicatio(old_files: int, new_files: int) -> bool:
	if not _stands_to_deal_explicatio(old_files, new_files) or not SquaresFirst.is_square(self):
		return false
	_ensure_file_assignment(soldiers, old_files)
	return _sim_soldier_file.size() == soldiers and _file_assignment_files == old_files


## _can_deal_explicatio less its last condition, that the block's files run the way its men face.
func _stands_to_deal_explicatio(old_files: int, new_files: int) -> bool:
	return new_files == old_files * 2 and soldiers > 0 and not in_square() \
			and _effective_file_major_reform() and _sim_soldier_pos.size() >= soldiers \
			and state == State.IDLE and not has_move_target and not is_engaged()


## Begin the explicatio `drill` the deal `dealt` (UnitFormation.explicatio_assignment) sets out,
## from `old_files` files held on `held_flank` (-1 left, +1 right, 0 about the middle): install
## each man's new file, rank and role, and choose the file that stands
## (UnitFormation.explicatio_stand_old_file), or the nearest file casualties have left a man in.
## Its leader holds the ground he stands on; every other man follows a man he can see
## (UnitFormation.explicatio_follow_plan, _refresh_explicatio_follow) until every man has taken
## his place (_advance_explicatio_drill). Its intervals split at `split`
## (UnitFormation.explicatio_lane_split) and open toward the middle when `inward`
## (UnitFormation.explicatio_inward), as the deal did.
func _begin_explicatio(dealt: Dictionary, old_files: int, held_flank: int, drill: int,
		split: int, inward: bool) -> void:
	var files_out: PackedInt32Array = dealt["files"]
	var ranks_out: PackedInt32Array = dealt["ranks"]
	var wanted: int = UnitFormation.explicatio_stand_old_file(old_files, held_flank)
	# The file leader of each old file that still has men stays at rank 0 of its new file.
	var stand: int = -1
	var stand_file: int = -1
	for d in range(old_files):
		for k in [wanted - d, wanted + d]:
			if k < 0 or k >= old_files or stand >= 0:
				continue
			var f: int = 2 * k + (0 if UnitFormation.explicatio_opens_right(k, split, inward) else 1)
			for i in range(soldiers):
				if files_out[i] == f and ranks_out[i] == 0:
					stand = i
					stand_file = f
					break
	if stand < 0:
		push_error("Unit._begin_explicatio: no file leader to stand among %d men; the drill "
				% soldiers + "does not start and the men take their slots")
	_sim_soldier_file = files_out
	_sim_soldier_rank = ranks_out
	_sim_soldier_role = dealt["roles"]
	_file_assignment_files = old_files * 2
	note_file_assignment_changed(DealUnderWay.Then.OVER)
	if stand < 0:
		return
	_explicatio_lane_split = split
	_explicatio_inward = inward
	_explicatio_stand_file = stand_file
	_explicatio_stand_point = _sim_soldier_pos[stand]
	_explicatio_following = PackedByteArray()
	_explicatio_following.resize(soldiers)
	_explicatio_following.fill(1)
	_explicatio_released = PackedByteArray()
	_explicatio_waited = PackedByteArray()
	_explicatio_start = _sim_soldier_pos.slice(0, soldiers)
	_explicatio_seen_at = PackedVector2Array()   # nobody has seen anybody for a tick yet
	_explicatio_touched = PackedVector2Array()
	_explicatio_word_passed = PackedByteArray()
	_explicatio_drill = drill
	_explicatio_follow_frame = -1


## Each of the first `count` men's place by the deal (UnitFormation.explicatio_follow_plan,
## SoldierFollow.places), read from where the men stand now, before anyone is held in his file
## (ExplicatioOpening.hold_unopened): the place a man is making for once his file has opened, the
## way his files-first readings (_explicatio_seen) and his touch (ExplicatioTouch) are read along.
## The men dress on the guide this tick's plan has read, or, unread, on the one last kept.
func explicatio_dealt_places(count: int) -> PackedVector2Array:
	var read: bool = _explicatio_follow_frame == Engine.get_physics_frames() \
			and _explicatio_follow_count == count
	var stand_file: int = _explicatio_guide_file if read else _explicatio_stand_file
	var stand: Vector2 = _explicatio_guide_point if read else _explicatio_stand_point
	return _explicatio_places_by(LeavesRoom.lay(UnitFormation.explicatio_follow_plan(_sim_soldier_file,
			_sim_soldier_rank, _sim_soldier_role, _explicatio_lane_split, stand_file,
			file_pitch_wu(), rank_pitch_wu(), _explicatio_inward), self, stand_file, stand), count, stand)


## Each of the first `count` men's place by the follow plan `plan` (explicatio_follow_plan, or
## that plan with the files-first hold laid on it), read from where the men stand now
## (SoldierFollow.places), the whole block making for the guide's ground, `stand`.
func _explicatio_places_by(plan: Dictionary, count: int, stand: Vector2) -> PackedVector2Array:
	var points := PackedVector2Array()
	points.resize(count)
	points.fill(stand)
	return SoldierFollow.places(_sim_soldier_pos.slice(0, count),
			_sim_soldier_facing.slice(0, count), plan["leaders"], plan["offsets"], points,
			plan["guides"])


## What the first `count` men's bodies show the men behind them this tick, for the files-first
## hold (ExplicatioSettled.men), each man's place read from the deal (explicatio_follow_plan) before
## anyone is held in his file: "at_rest" (_explicatio_rest); "stopped", his own reading, at rest or
## pressed (ExplicatioSettled.pressed) and no nearer his own place (ExplicatioSettled.stopped), or
## come to it, within one tick's step of it at his own pace (as _men_formed_on_grid reads a man come
## to his place), however the men beside him jostle him there;
## "moved", over a body radius from where he stood when the drill began (_explicatio_start);
## "placed", within REFORM_SETTLE_EPS of his place; "pinned", off it with rock between him and it
## and against him (ExplicatioRock.in_way) and no nearer it than on the last tick by more than a
## body at rest goes in a tick, or stopped off it with a body of another regiment touching him in
## his way on the last tick (_explicatio_touched); "blocked", stopped off it with a man of another
## old file directly in his way to it who stands there by his body alone (ExplicatioSettled.stands)
## and is gone from his own starting ground or has his body against rock
## (ExplicatioSettled.body_in_way), or stands so with his body pressed into j's, wherever his ground
## was (ExplicatioSettled.pressed_in_way), or, a man of an interval file, with a man of another
## file standing so in the lane he comes up (ExplicatioSettled.lane_stood); and "places", each
## man's own place by the deal. Of another man only his body is read, never his place. No man's
## drill state is read, and nothing is written: the last tick is what the advance kept
## (_advance_explicatio_drill).
## Each man's place is the dealt one: `dealt`, when the caller has read it this tick from the
## deal it holds, else explicatio_dealt_places.
func _explicatio_seen(count: int, dealt: PackedVector2Array = PackedVector2Array()) -> Dictionary:
	var bodies: PackedVector2Array = _sim_soldier_pos.slice(0, count)
	var own: PackedVector2Array = dealt if dealt.size() == count \
			else explicatio_dealt_places(count)
	var at_rest: PackedByteArray = _explicatio_rest(count)
	var blocked := PackedByteArray()
	blocked.resize(count)
	var placed := PackedByteArray()
	placed.resize(count)
	var r: float = soldier_body_radius()
	var field: PathField = PathField.for_unit(self)
	var touched: PackedVector2Array = _explicatio_touched
	var seen_at: PackedVector2Array = _explicatio_seen_at
	var still: float = SoldierBodies.REST_SPEED / float(SimClock.ticks_per_s)
	var pinned := PackedByteArray()
	pinned.resize(count)
	var moved := PackedByteArray()
	moved.resize(count)
	if _explicatio_start.size() == count:
		for j in range(count):
			moved[j] = 1 if bodies[j].distance_to(_explicatio_start[j]) > r else 0
	var rock: Array[Rect2] = []
	if field != null:
		rock = field.grown_block_rects(r)
	var ok: int = count if own.size() == count else 0
	var clear: float = explicatio_lane_clear()
	var cell: float = maxf(maxf(rank_pitch_wu(), clear), 2.0 * r)
	var cells: Dictionary = _explicatio_cells(bodies, cell)
	var near: Array = []
	near.resize(count)
	for j in range(count):
		near[j] = _explicatio_cell_men(cells, bodies[j], bodies[j], cell, 0.0, cell)
	# Pressed by another body, not by the rock face alone; and pressed by either.
	var no_rock: Array[Rect2] = []
	var shoved: PackedByteArray = ExplicatioSettled.pressed(bodies, touched, no_rock, r, near)
	var on_rock := PackedByteArray()
	on_rock.resize(count)
	var pressed: PackedByteArray = shoved.duplicate()
	if not rock.is_empty():
		for j in range(count):
			if ExplicatioRock.against(bodies[j], rock):
				on_rock[j] = 1
				pressed[j] = 1
	var stopped: PackedByteArray = ExplicatioSettled.stopped(bodies, own, seen_at, at_rest, pressed,
			still)
	for j in range(ok):
		var to_place: Vector2 = own[j] - bodies[j]
		placed[j] = 1 if to_place.length() <= REFORM_SETTLE_EPS else 0
		if to_place.length() <= walk_speed / float(SimClock.ticks_per_s):
			stopped[j] = 1
		if placed[j] == 1:
			continue
		# Rock between him and his place, against him (ExplicatioRock.in_way), and however he
		# jostles on it he gets no nearer his place: his own progress since the last tick, which he
		# feels. One sliding along the face toward it gets nearer, and is not held. Or, stopped, a
		# body of another regiment touching him in his way (ExplicatioTouch, the side "touched"
		# shows); one on his far flank holds nothing.
		var no_nearer: bool = seen_at.size() == count \
				and seen_at[j].distance_to(own[j]) - to_place.length() <= still
		if (no_nearer and ExplicatioRock.in_way(bodies[j], own[j], rock)) \
				or (stopped[j] == 1 and touched.size() == count and touched[j] != Vector2.ZERO \
					and touched[j].dot(to_place) > 0.0):
			pinned[j] = 1
	# What man j reads of another man is his body alone (ExplicatioSettled.stands): 1, at rest; 2,
	# pressed by another body (not by the rock face alone: a man sliding along it is pressed by it
	# all the way), and he stands only while he draws no farther from j than a body at rest goes in
	# a tick. Never his place, nor whether he gets nearer it. A man of another file in his way
	# holds him only when he stands so and is gone from his own ground or his body is against rock;
	# one walking off from him, or sliding along the rock face with no body pressing him, is no stop.
	var holding := PackedByteArray()
	holding.resize(count)
	var standing := PackedByteArray()
	standing.resize(count)
	for k in range(count):
		holding[k] = 1 if at_rest[k] == 1 else (2 if shoved[k] == 1 else 0)
		if moved[k] == 1 or on_rock[k] == 1:
			standing[k] = holding[k]
	for j in range(ok):
		if placed[j] == 1 or pinned[j] == 1 or stopped[j] == 0:
			continue
		# Touching is two radii and no more, as ExplicatioTouch reads it: no margin past contact.
		# One standing with his body pressed into j's stands there wherever his ground was.
		if ExplicatioSettled.body_in_way(j, own[j], bodies, _sim_soldier_file, standing, r, 0.0,
				seen_at, still) or ExplicatioSettled.pressed_in_way(j, own[j], bodies, _sim_soldier_file,
				holding, r, seen_at, still):
			blocked[j] = 1
			continue
		if UnitFormation.explicatio_file_stays(_sim_soldier_file[j], _explicatio_lane_split,
				_explicatio_inward):
			continue
		var front: Vector2 = _sim_soldier_facing[j].normalized()
		var level: Vector2 = own[j] + front * (bodies[j] - own[j]).dot(front)
		var lane_men: PackedInt32Array = _explicatio_cell_men(cells, bodies[j], level, cell, clear, r)
		# The lane rule (_explicatio_lane_rooms) holds him for any man of another file in his lane,
		# wherever that man's ground was, so a man who stands there holds him the same wherever his
		# ground was: read by his body alone (holding), as pressed_in_way reads it.
		if ExplicatioSettled.lane_stood(bodies[j], _sim_soldier_facing[j], own[j], bodies, lane_men,
				_sim_soldier_file, _sim_soldier_file[j], holding, clear, rank_pitch_wu(), r, seen_at,
				still):
			blocked[j] = 1   # the lane he comes up holds a man who stands there
	return {"at_rest": at_rest, "stopped": stopped, "moved": moved, "blocked": blocked,
			"placed": placed, "pinned": pinned, "places": own}


## What the first `count` men's bodies show of whether each stands at rest this tick, the one
## reading every man of the drill takes of another: 1 for a man gone no further since the last tick
## (_explicatio_seen_at, kept by the advance) than a body at SoldierBodies.REST_SPEED, the speed the
## bodies themselves count as at rest, carries in a tick: read from his body alone. A man on his
## place stands at rest, so a man behind him reads that too from the body. Fails closed: with no
## reading of where the men stood on the last tick that lines up with them, nobody is seen at
## rest.
func _explicatio_rest(count: int) -> PackedByteArray:
	var rest := PackedByteArray()
	rest.resize(count)
	var seen_at: PackedVector2Array = _explicatio_seen_at
	if seen_at.size() != count or _sim_soldier_pos.size() < count:
		return rest
	var still: float = SoldierBodies.REST_SPEED / float(SimClock.ticks_per_s)
	for j in range(count):
		rest[j] = 1 if _sim_soldier_pos[j].distance_to(seen_at[j]) <= still else 0
	return rest


## Whether an explicatio drill is under way, or the block opens out before one (_begin_opening):
## the men follow each other, not the slot grid.
func explicatio_drill_active() -> bool:
	return _explicatio_drill != UnitFormation.ExplicatioDrill.NONE or _drill_opening


## Read this physics tick's follow plan of the explicatio under way into the caches
## (_explicatio_leaders, _explicatio_places, _explicatio_rooms), once a tick, from where the men
## stand (UnitFormation.explicatio_follow_plan, SoldierFollow.places,
## SoldierFollowSteer.lane_blockers). A man in an interval, its leader and every man of his
## column, comes up while nobody of another file stands in his lane, from level with him to a
## rank ahead, within explicatio_lane_clear() of his place's line; every other man has all the
## room he needs. The men are looked up in cells of the block's own frame
## (_explicatio_cells), so each man reads only the men near his way. Read afresh when the tick
## or `count` changes, so a casualty during the tick is read anew. Files first, who waits and who
## has stepped out and passed the word this tick go into caches too (_explicatio_waiting,
## _explicatio_released_now, _explicatio_word_now), and so does the guide the men dress on, when the
## last has fallen (_explicatio_guide_file, _explicatio_guide_point), read from what the last
## advance kept; only the advance keeps them, once a battle tick. So a read with no battle tick (a
## paused preview, a demo dump, a read after a restore or a casualty) moves no drill on. True when
## the caches hold a plan for `count` men; false, with them empty, when no drill is under way, the
## arrays do not line up, or no file that stays has a leader to be the guide.
func _refresh_explicatio_follow(count: int) -> bool:
	var frame: int = Engine.get_physics_frames()
	if _explicatio_follow_frame == frame and _explicatio_follow_count == count:
		return _explicatio_places.size() == count
	_explicatio_leaders = PackedInt32Array()
	_explicatio_places = PackedVector2Array()
	_explicatio_rooms = PackedFloat32Array()
	_explicatio_dealt = PackedVector2Array()
	_explicatio_waiting = PackedByteArray()
	_explicatio_released_now = PackedByteArray()
	_explicatio_word_now = PackedByteArray()
	_explicatio_guide_file = _explicatio_stand_file
	_explicatio_guide_point = _explicatio_stand_point
	_explicatio_follow_frame = frame
	_explicatio_follow_count = count
	_duplicatio_steer = PackedVector2Array()
	_duplicatio_fronts = PackedVector2Array()
	if (_explicatio_reverse or _drill_opening) and explicatio_drill_active():
		return _refresh_duplicatio_follow(count)
	if not explicatio_drill_active() or _sim_soldier_pos.size() < count \
			or _sim_soldier_file.size() != count or _sim_soldier_rank.size() != count \
			or _sim_soldier_role.size() != count or _sim_soldier_facing.size() < count \
			or not _read_explicatio_guide(count):
		return false
	var plan: Dictionary = UnitFormation.explicatio_follow_plan(_sim_soldier_file,
			_sim_soldier_rank, _sim_soldier_role, _explicatio_lane_split, _explicatio_guide_file,
			file_pitch_wu(), rank_pitch_wu(), _explicatio_inward)
	var leaders: PackedInt32Array = plan["leaders"]
	if leaders.size() != count:
		return false
	plan = LeavesRoom.lay(plan, self, _explicatio_guide_file, _explicatio_guide_point)
	var shut: Dictionary = plan["shut"]
	var files_first: bool = _explicatio_opening == ExplicatioOpening.Reading.FILES_FIRST
	# Where each man is dealt, before anyone is held in his file. Files first, a waiting man is
	# held on his place in his old file, but the place he crosses to once released is his dealt one,
	# and the lane rule below reads that: it is the lane he will walk across.
	var dealt := PackedVector2Array()
	if files_first or not shut.is_empty():
		dealt = _explicatio_places_by(plan, count, _explicatio_guide_point)
		var seen: Dictionary = _explicatio_seen(count, dealt)
		seen["word"] = _explicatio_word_passed
		plan = ExplicatioOpening.hold_unopened(plan, _sim_soldier_file, _sim_soldier_rank,
				_sim_soldier_pos.slice(0, count), _sim_soldier_facing.slice(0, count),
				_explicatio_lane_split, _explicatio_inward, _explicatio_following,
				seen, _explicatio_released, file_pitch_wu(),
				rank_pitch_wu(), shut, not files_first)
		leaders = plan["leaders"]
		_explicatio_waiting = plan["waiting"]
		_explicatio_released_now = plan["released"]
		_explicatio_word_now = plan.get("word_passed", PackedByteArray())
	_explicatio_leaders = leaders
	_explicatio_places = _explicatio_places_by(plan, count, _explicatio_guide_point)
	if dealt.size() == count and _explicatio_waiting.size() == count:
		# A man held in his file keeps his rank pitch behind the man ahead of him in it, but is not
		# carried past his own place's rank by his own facing: had he been, he would come back over
		# that ground through the men behind him once he went on (the sim's inference).
		for i in range(count):
			if _explicatio_waiting[i] == 0:
				continue
			var hf: Vector2 = _sim_soldier_facing[i].normalized()
			var past: float = (_explicatio_places[i] - dealt[i]).dot(hf)
			if past > 0.0:
				_explicatio_places[i] -= hf * past
			if shut.has(_sim_soldier_file[i] / 2):
				dealt[i] = _explicatio_places[i]   # with no ground to go on to, he makes for no other
	# Each man's dealt place: read above files first, else the follow plan's, which is then the same.
	_explicatio_dealt = dealt if dealt.size() == count else _explicatio_places
	_explicatio_rooms = _explicatio_lane_rooms(count, _explicatio_dealt)
	return true


## The room each of the first `count` men has this tick to step into his place (_explicatio_places)
## under the lane rule, the plan read (_refresh_explicatio_follow): 0 for a man of an interval while
## somebody of another file stands in his lane, from level with him to a rank ahead, within
## explicatio_lane_clear() of his place's line, or has still to cross it to his place in
## `crossing` (SoldierFollowSteer.lane_blockers); 1 for every other man. `crossing` is the place
## each man is making for: his dealt place (_explicatio_dealt), not the one a files-first hold
## keeps him on in his old file while he waits, since once released he crosses to the dealt one
## and walks across the lanes on the way to it. A read: nothing is kept.
func _explicatio_lane_rooms(count: int, crossing: PackedVector2Array) -> PackedFloat32Array:
	var rooms := PackedFloat32Array()
	rooms.resize(count)
	rooms.fill(1.0)
	var bodies: PackedVector2Array = _sim_soldier_pos.slice(0, count)
	var clear: float = explicatio_lane_clear()
	var reach: float = maxf(rank_pitch_wu(), clear)
	var cells: Dictionary = _explicatio_cells(bodies, reach)
	# The block's men across its front: a man still to cross a lane may stand anywhere across it
	# (SoldierFollowSteer.lane_blockers, read with the places they are making for).
	var right: Vector2 = SoldierFollow.right_of(facing.normalized())
	var span := Vector2(INF, -INF)
	for j in range(count):
		span = Vector2(minf(span.x, bodies[j].dot(right)), maxf(span.y, bodies[j].dot(right)))
	for i in range(count):
		var f: int = _sim_soldier_file[i]
		if UnitFormation.explicatio_file_stays(f, _explicatio_lane_split, _explicatio_inward) \
				or (_explicatio_waiting.size() == count and _explicatio_waiting[i] == 1):
			continue   # a man still in his old file steps into no interval yet
		# His place's line where it passes level with him, along his own facing: a man turned a
		# little off the block's facing has his line pass level with him well off his place's.
		var own_front: Vector2 = _sim_soldier_facing[i].normalized()
		var level: Vector2 = _explicatio_places[i] \
				+ own_front * (bodies[i] - _explicatio_places[i]).dot(own_front)
		var near: PackedInt32Array = _explicatio_cell_men(cells, bodies[i], level, reach, clear,
				soldier_body_radius(), span)
		var lane: PackedInt32Array = SoldierFollowSteer.lane_blockers(bodies[i],
				_sim_soldier_facing[i], _explicatio_places[i], bodies, near, _sim_soldier_file, f,
				clear, rank_pitch_wu(), soldier_body_radius(), crossing)
		if not lane.is_empty():
			rooms[i] = 0.0
	return rooms


## _refresh_explicatio_follow for the explicatio in reverse (_begin_duplicatio): every man follows
## the man who will stand ahead of him in his file (DuplicatioDrill.follow_plan), or, a man of an
## interval column, the man of his column behind him, its rear man leading (DuplicatioMarch.
## march_plan, under either reading), and covers his
## file leader, taking his line across his front from where the leader stands, so a file closes
## as its leader does and no man of it cuts ahead of him into the next file's way. A man steps
## across to that line only while nobody of the other part of the block (the men who went up the
## intervals, or the men who stayed in the files) stands level with him, within
## explicatio_lane_clear() along his front, between him and it, nor, for a man who stayed, any man
## of the intervals ahead of the last man who stayed in the file the stayer closes, if that man of
## the intervals goes back past the men who stayed in the file he goes back to
## (duplicatio_waits_on; the stayer's file closes on its leader's line, so stepping across closes
## the interval along the file's whole depth): until then he heads for the point of his own line
## level with his place (_duplicatio_steer), so the men of an interval fall back down it, the rear
## man first, and each steps across to his file's line once he is behind its last man who stayed;
## and the files close up only once the intervals beside them are empty. When the
## whole file that stands has fallen, the leader of the nearest file left becomes the guide and
## holds the ground he stands on, as in the explicatio.
func _refresh_duplicatio_follow(count: int) -> bool:
	if _sim_soldier_pos.size() < count or _sim_soldier_file.size() != count \
			or _sim_soldier_rank.size() != count or _sim_soldier_facing.size() < count \
			or _duplicatio_returning.size() != count:
		return false
	var led: Dictionary = {}
	for i in range(count):
		if _sim_soldier_rank[i] == 0:
			led[_sim_soldier_file[i]] = i
	if not led.has(_explicatio_guide_file):
		var f: int = Unit.nearest_led_file(led, _explicatio_guide_file)
		if f < 0:
			return false
		# He holds the ground he stands on, as the explicatio's guide does
		# (_read_explicatio_guide); the other files close on him by their relations.
		_explicatio_guide_file = f
		_explicatio_guide_point = _sim_soldier_pos[led[f]]
	var plan: Dictionary = DuplicatioDrill.follow_plan(_sim_soldier_file, _sim_soldier_rank,
			_explicatio_guide_file, file_pitch_wu(), rank_pitch_wu())
	if _drill_opening:
		plan = LeavesRoom.lay(plan, self, _explicatio_guide_file, _explicatio_guide_point, true)
	var points := PackedVector2Array()
	points.resize(count)
	points.fill(_explicatio_guide_point)
	var bodies: PackedVector2Array = _sim_soldier_pos.slice(0, count)
	# Each man's front for the drill: his own facing, or, for a man who went up an interval and
	# faces about, his file leader's, since his own is turned about.
	var fronts: PackedVector2Array = _sim_soldier_facing.slice(0, count)
	if _duplicatio_march == DuplicatioMarch.Reading.FACE_ABOUT:
		var heads := PackedInt32Array()
		heads.resize(count)
		for i in range(count):
			heads[i] = int(led.get(_sim_soldier_file[i], -1))
		fronts = DuplicatioMarch.drill_fronts(fronts, _duplicatio_returning, heads, facing)
		_duplicatio_fronts = fronts
	# Each column goes back with its rear man leading, faced about or stepping back facing front:
	# the man at its head cannot go back through the men of his column behind him.
	var march: Dictionary = DuplicatioMarch.march_plan(_sim_soldier_file, _sim_soldier_rank,
			_duplicatio_returning, plan["leaders"], plan["offsets"], rank_pitch_wu())
	plan["leaders"] = march["leaders"]
	plan["offsets"] = march["offsets"]
	var places: PackedVector2Array = SoldierFollow.places(bodies, fronts, plan["leaders"],
			plan["offsets"], points, plan["guides"])
	for i in range(count):
		var head: int = int(led.get(_sim_soldier_file[i], -1))
		if head >= 0 and head != i:
			var right: Vector2 = SoldierFollow.right_of(fronts[i].normalized())
			places[i] += right * (bodies[head] - places[i]).dot(right)
	_explicatio_leaders = plan["leaders"]
	_explicatio_places = places
	_duplicatio_steer = places.duplicate()
	_explicatio_rooms.resize(count)
	_explicatio_rooms.fill(1.0)
	var clear: float = explicatio_lane_clear()
	var reach: float = maxf(rank_pitch_wu(), clear)
	var cells: Dictionary = _explicatio_cells(bodies, reach)
	# The men going back, by the strip of the block's front each stands in, for the men who stay:
	# a man of the intervals going back past his file's men who stayed, still ahead of their last
	# man, however far, has yet to pass the file, and stepping across before he has would close
	# the interval on him.
	var block_front: Vector2 = facing.normalized()
	var block_right: Vector2 = SoldierFollow.right_of(block_front)
	var strips: Dictionary = {}
	for j in range(count):
		if _duplicatio_returning[j] == 1:
			var k: int = floori(bodies[j].dot(block_right) / reach)
			if not strips.has(k):
				strips[k] = PackedInt32Array()
			strips[k].push_back(j)
	var out_strips: int = ceili((reach * sin(EXPLICATIO_TILT_MAX) + clear) / reach)
	var rears: Dictionary = _duplicatio_file_rears(count, bodies)
	for i in range(count):
		var front: Vector2 = fronts[i].normalized()
		var right: Vector2 = SoldierFollow.right_of(front)
		var across: float = (places[i] - bodies[i]).dot(right)
		var blocked: bool = false
		var near: PackedInt32Array = _explicatio_cell_men(cells, bodies[i], places[i], reach,
				clear, clear)
		if _duplicatio_returning[i] == 0:
			near = PackedInt32Array()
			var lo: float = minf(bodies[i].dot(block_right), places[i].dot(block_right))
			var hi: float = maxf(bodies[i].dot(block_right), places[i].dot(block_right))
			for k in range(floori(lo / reach) - out_strips, floori(hi / reach) + out_strips + 1):
				if strips.has(k):
					near.append_array(strips[k])
		# How far behind him a man of the intervals still stands beside his file: level with him
		# for a man going back; for a man who stays, as far back as his file's last man who stays,
		# since the file closes on its leader's line and so closes the interval along its depth.
		var behind: float = clear
		var stays: bool = _duplicatio_returning[i] == 0
		if stays:
			behind += bodies[i].dot(block_front) - float(rears["along"][_sim_soldier_file[i]])
		for j in near:
			if _duplicatio_returning[j] == _duplicatio_returning[i]:
				continue
			var along: float = (bodies[j] - bodies[i]).dot(front)
			var passes: bool = _sim_soldier_rank[j] \
					>= int(rears["rank"].get(_sim_soldier_file[j], -1))
			if not duplicatio_waits_on(stays, along, clear, behind, passes):
				continue
			var a: float = (bodies[j] - bodies[i]).dot(right) * signf(across)
			if a > 0.0 and a < absf(across) + clear:
				blocked = true
		# A man of the intervals going back behind his file's men who stayed steps across to its
		# line only once he stands behind the last of them: stepping across sooner, level with
		# them, puts his body on the line they close onto, wherever they stand.
		var f_i: int = _sim_soldier_file[i]
		if not stays and rears["along"].has(f_i) \
				and _sim_soldier_rank[i] >= int(rears["rank"].get(f_i, -1)) \
				and bodies[i].dot(block_front) > float(rears["along"][f_i]) - clear:
			blocked = true
		if blocked:
			_duplicatio_steer[i] = bodies[i] + front * (places[i] - bodies[i]).dot(front)
	return true


## Whether a man in a duplicatio waits on a man of the other part of the block standing `along`
## ahead of him along his front (negative behind), if that man also stands between him and his
## line (_refresh_duplicatio_follow): when he stands level with him, within `clear`, and, for a
## man who `stays`, anywhere from ahead of him back to `behind` behind him (the last man who
## stayed in the stayer's own file, plus `clear`) while the other man `passes` the men who stayed
## in the file he goes back to. A man going back to a rank between them (every second man) never
## passes a file at all, so he is waited on only while level.
static func duplicatio_waits_on(stays: bool, along: float, clear: float, behind: float,
		passes: bool) -> bool:
	if absf(along) < clear:
		return true
	return stays and passes and along > -behind


## Each file's men who stay in it in a duplicatio (_duplicatio_returning 0), keyed by file:
## "along", how far along the block's facing the rearmost of their bodies stands, and "rank",
## the highest rank the deal gave any of them.
func _duplicatio_file_rears(count: int, bodies: PackedVector2Array) -> Dictionary:
	var front: Vector2 = facing.normalized()
	var along: Dictionary = {}
	var rank: Dictionary = {}
	for k in range(count):
		if _duplicatio_returning[k] == 0:
			var f: int = _sim_soldier_file[k]
			along[f] = minf(float(along.get(f, INF)), bodies[k].dot(front))
			rank[f] = maxi(int(rank.get(f, -1)), _sim_soldier_rank[k])
	return {"along": along, "rank": rank}


## The most a man's own facing is taken to turn off the block's while an explicatio runs, for the
## cells his lane is read from (_explicatio_cell_men): a quarter of a radian, about 14 degrees.
const EXPLICATIO_TILT_MAX: float = 0.25


## How far off a man's way in an explicatio another file's man must stand for him not to stand
## in it: the lesser of a body's width, so that two bodies pass side by side without touching,
## and the file pitch less REFORM_SETTLE_EPS, since the men beside his line will stand no farther
## off it than the pitch, and on their places only to within that distance. 8 wu at the 9 wu
## pitch of close order, 9 wu (a body) in open order, 5.75 wu in a 6.75 wu shield wall.
func explicatio_lane_clear() -> float:
	return minf(2.0 * soldier_body_radius(), file_pitch_wu() - REFORM_SETTLE_EPS)


## `bodies` filed into square cells `cell` wu wide in the block's own frame (its facing and its
## right), keyed Vector2i(across, along), for _explicatio_cell_men.
func _explicatio_cells(bodies: PackedVector2Array, cell: float) -> Dictionary:
	var front: Vector2 = facing.normalized()
	var right: Vector2 = SoldierFollow.right_of(front)
	var cells: Dictionary = {}
	for j in range(bodies.size()):
		var key := Vector2i(floori(bodies[j].dot(right) / cell), floori(bodies[j].dot(front) / cell))
		if not cells.has(key):
			cells[key] = PackedInt32Array()
		cells[key].push_back(j)
	return cells


## The men of `cells` (_explicatio_cells, `cell` wu wide) in the cells around a man at `pos`
## whose place's line passes level with him at `place`, his lane `clear` wide each side of it,
## from `behind` behind him to `cell` ahead: every cell that lane could touch for a man whose own
## facing is turned up to EXPLICATIO_TILT_MAX off the block's. Across, out from the nearer and
## the farther of him and that line by the lane's far corner, `cell` sin(EXPLICATIO_TILT_MAX) +
## `clear` across from the line, in whole cells. Along, from the cell of the lane's rearmost point
## to that of its foremost: a lane corner stands `clear` + d (d his distance off his line)
## across his own front, which a turn of up to EXPLICATIO_TILT_MAX carries (`clear` + d)
## sin(EXPLICATIO_TILT_MAX) along the block's, behind him past `behind` and ahead past `cell`.
## `span`, when given (x <= y), widens the cells across to take in everything from x to y across
## the block's front as well: the whole block, for the men whose way crosses the lane from afar.
func _explicatio_cell_men(cells: Dictionary, pos: Vector2, place: Vector2, cell: float,
		clear: float, behind: float, span: Vector2 = Vector2(INF, -INF)) -> PackedInt32Array:
	var front: Vector2 = facing.normalized()
	var right: Vector2 = SoldierFollow.right_of(front)
	var out_cells: int = ceili((cell * sin(EXPLICATIO_TILT_MAX) + clear) / cell)
	var a0: int = floori(minf(minf(pos.dot(right), place.dot(right)), span.x) / cell) - out_cells
	var a1: int = floori(maxf(maxf(pos.dot(right), place.dot(right)), span.y) / cell) + out_cells
	var sway: float = (clear + (place - pos).length()) * sin(EXPLICATIO_TILT_MAX)
	var l0: int = floori((pos.dot(front) - behind - sway) / cell)
	var l1: int = floori((pos.dot(front) + cell + sway) / cell)
	var out := PackedInt32Array()
	var nobody := PackedInt32Array()   # an empty cell's men
	for x in range(a0, a1 + 1):
		for y in range(l0, l1 + 1):
			out.append_array(cells.get(Vector2i(x, y), nobody))
	return out


## Read the guide's file into this tick's plan (_explicatio_guide_file, _explicatio_guide_point; the
## advance keeps it): while the leader of the file that stands leads it, nothing changes. When he
## has fallen and nobody has closed up into his place, the leader of the nearest file that stays
## (UnitFormation.explicatio_guide_file) becomes the guide, holding the ground he stands on, so
## the front rank dresses on a man, never on a point no man occupies. False, said out loud, when
## no file that stays has a leader left: the drill then has no guide and ends.
func _read_explicatio_guide(count: int) -> bool:
	var leader_of: Dictionary = {}
	for i in range(count):
		if _sim_soldier_rank[i] == 0:
			leader_of[_sim_soldier_file[i]] = i
	var f: int = UnitFormation.explicatio_guide_file(leader_of, _explicatio_stand_file,
			_explicatio_lane_split, _explicatio_inward)
	if f < 0:
		push_error("Unit._read_explicatio_guide: no file that stays has a leader to be the "
				+ "guide; the explicatio ends with the grid laid on the men")
		return false
	if f != _explicatio_stand_file:
		_explicatio_guide_file = f
		_explicatio_guide_point = _sim_soldier_pos[leader_of[f]]
	return true


## Whom man `i` follows this tick (SoldierFollow): the index of that man, or SoldierFollow.STAND or
## HOLD for a man who follows nobody but keeps to his place; SoldierFollow.NOT_FOLLOWING, keeping
## to his slot, for every man when no explicatio is under way. While one is, every man dresses on
## the man he follows until it ends, a man who is done too (_advance_explicatio_drill), so he keeps
## his place as that man settles rather than drifting with the block toward a grid not yet laid.
func follow_leader(i: int) -> int:
	if not _refresh_explicatio_follow(soldiers) or i < 0 or i >= soldiers \
			or _explicatio_following.size() != soldiers:
		return SoldierFollow.NOT_FOLLOWING
	return _explicatio_leaders[i]


## The front man `i` steers on for his place this tick (SoldierFollowSteer.steer_point): his own
## facing, but a man who went up an interval and faces about on his way back steers by his file's
## front (_refresh_duplicatio_follow), as he would facing it: his station lies behind it.
func follow_front(i: int) -> Vector2:
	if i >= 0 and i < _duplicatio_fronts.size() and _refresh_explicatio_follow(soldiers):
		return _duplicatio_fronts[i]
	return _sim_soldier_facing[i] if i >= 0 and i < _sim_soldier_facing.size() else facing


## Whether man `i` may come up along his front this tick (SoldierFollowSteer.steer_point's
## `room`): 0 while another file's man stands in his lane, else 1, as for a man in no interval.
func follow_room(i: int) -> float:
	if not _refresh_explicatio_follow(soldiers) or i < 0 or i >= soldiers:
		return 1.0
	return _explicatio_rooms[i]


## How far off his place's line a following man still gains no ground along it
## (SoldierFollowSteer.steer_point): a body's width, beyond which he clears the man of his own
## line, or the file pitch where the files stand closer than that, beyond which he stands on
## the next file's line.
func follow_line_width() -> float:
	return minf(file_pitch_wu(), 2.0 * soldier_body_radius())


## Whether the block keeps on its men where its order lets it (keeps_relationally): it is opted
## in (relational_keeping), and it keeps files and ranks, file-major, as a disciplined foot block
## does. Cavalry and a row-major block have no files to keep, so they stand on their slots.
func can_keep_relationally() -> bool:
	return relational_keeping and disciplined and _effective_file_major_reform()


## Whether `count` men step on SoldierKeeping this tick: the block can keep (can_keep_relationally),
## it is not squared, and no explicatio has its own plan.
## A drill turn or a wheel (is_maneuver_turning) turns the men's facings under them, so the slot
## grid still runs it until the men take their facings from each other. Once a turn in place is
## made, to a flank or about, and the block stands, each keeps on the same men as before it
## (GuideFlank.fronts), and on a march they go off so (GuideFlank.goes_as_turned). The grid
## keeps them on a march to contact that finds them turned, after an about-face taken into the files (_formation_mirror_x),
## and while a resquaring grid unwinds its lag (grid_fold), as it does for the
## explicatio (explicatio_undoable). The men keep on each other only on a march their guide walks
## (marches_on_guide) or while the block stands unordered (stands_unordered); under any other
## order, in a fight, or on any move of the unit's own (a support, a chase, a skirmisher's kiting,
## a withdrawal), that order moves the block on the slot grid.
func keeps_relationally(count: int) -> bool:
	return can_keep_relationally() and count > 0 and (marches_on_guide() or stands_unordered()) \
			and not in_square() \
			and not explicatio_drill_active() and not is_maneuver_turning() \
			and not _formation_mirror_x and (not GuideFlank.stands_turned(self) \
					or stands_unordered() and is_zero_approx(_grid_lag) or GuideFlank.goes_as_turned(self)) \
			and _sim_soldier_file.size() >= count \
			and (_sim_soldier_rank.size() >= count or _sim_soldier_rank.is_empty()) \
			and _sim_soldier_pos.size() >= count and _sim_body_vel.size() >= count \
			and _sim_soldier_facing.size() >= count


## Each of the first `count` men's rank in his file: the dealt rank, or, where none is stored,
## his depth in his file in array order (SoldierKeepingPlan.ranks_in_index_order).
func soldier_ranks(count: int) -> PackedInt32Array:
	if _sim_soldier_rank.size() >= count:
		return _sim_soldier_rank.slice(0, count)
	return SoldierKeepingPlan.ranks_in_index_order(_sim_soldier_file.slice(0, count))


## Have every man of a block as it was drawn up hold the rank he stands in by name, so that men can
## change places or follow by rank: his order among the earlier men of his file, as an empty rank
## array reads. Nobody moves. A block whose ranks are dealt keeps them.
func write_down_ranks() -> void:
	if _sim_soldier_rank.size() != soldiers:
		_sim_soldier_rank = soldier_ranks(soldiers)
		note_file_assignment_changed()


## Whether the march under way is one a keeping block's guide walks: the step of the order under
## way (active_leaf) is a plain march, not a turn or a reform hold, so a reform before the march
## holds on the slot grid and the march after it goes to the guide; with no facing to take up on
## arrival or to hold on the way (a side-step, a back-step), no enemy to close with or friend to
## support, not a fighting withdrawal's peel, and in a stance that only marches (the default, hold
## or brace: a march to contact, a chase or a skirmisher's march acts on the enemy it meets). The
## order goes to the guide (guide_route) and the men follow him. Until it has reached the men
## (order_response_delay) it does so only if they were keeping on each other when it came
## (_kept_on_men); a block on the slot grid stays on it until then.
func marches_on_guide() -> bool:
	return has_move_target and (_order_response_timer <= 0.0 or _kept_on_men) \
			and target_enemy == null and support_target == null \
			and deploy_facing == Vector2.ZERO and ordered_facing == Vector2.ZERO \
			and not _withdrawal_peeling \
			and _marching_mode(order_mode) and _plain_march_step(active_leaf())


## Whether `leaf`, a step of an order, is a plain march: a MOVE with no steps of its own and no
## phase (a turn or a reform hold).
static func _plain_march_step(leaf: Order) -> bool:
	return leaf != null and leaf.type == Order.Type.MOVE and leaf.children.is_empty() \
			and leaf.phase == Order.Phase.NONE


## Whether the block stands with no order and nothing of its own to do: not fighting or in flight,
## not moved by the unit's own hand this tick (_move_to sets _moved_last_frame), with no march, no
## enemy and no friend to support, and no order but one whose march step was just walked (it
## retires on the next tick, _update_current_order). A march cancelled before it reached the men
## leaves MOVING standing until _think next runs, which is still a block standing. Its men then
## keep on each other, the guide walking guide_path if he has one.
func stands_unordered() -> bool:
	return (state == State.IDLE or state == State.MOVING) and not _moved_last_frame \
			and not _forming_on_new_front \
			and not has_move_target and target_enemy == null and support_target == null \
			and (current_order == null or _plain_march_step(active_leaf()))


## The points the guide (man `guide`) walks: on a march (marches_on_guide), his own post in the
## block laid at the order's destination on the leg's front (GuideWheel; unchanged where it does not wheel), where the order's geometry puts
## the right-hand file leader, then his post at the end of each queued leg that will march on him
## too (_rolls_on) with no wheel between, so he walks a route of legs through without halting at each,
## short of one the men turn about for (NextLeg.needs_a_turn_about), where he halts first; otherwise
## guide_path. That he walks on through a leg's end, slowing only for the turn
## (SoldierKeepingGuide.step), is the sim's own modelling. Until the order has reached the men
## (order_response_delay) he keeps walking what he was walking when it came (_guide_held_route,
## SoldierKeepingGuide.hold): a standing guide stands, and a walking or halting one walks on to
## his old mark. Only the guide reads it; every other man keeps on the men he sees.
func guide_route(guide: int) -> PackedVector2Array:
	if not marches_on_guide():
		return guide_path
	if _order_response_timer > 0.0:
		return _guide_held_route
	var post: Vector2 = _guide_post(guide)
	if not post.is_finite():
		return guide_path
	var route := PackedVector2Array([GuideWay.mark(self) + post])
	if not GuideWay.on_last_leg(self):
		return route
	if GuideWay.mark(self) == move_target:
		route[0] = ComingOut.led_to(self, move_target) + post
	for k in range(1, orders.size()):
		if not _rolls_on(orders[k]) or (k == 1 and NextLeg.needs_a_turn_about(self)) \
				or GuideWheel.wheels_between(self, orders[k - 1].target_pos \
				if k > 1 else move_target, orders[k].target_pos):
			break
		route.append(orders[k].target_pos + post)
	return route


## Man `guide`'s post in the block off its centre, turned with the block (formation_slots), which
## guide_route lays at each leg's end; Vector2.INF when the block has no such man.
func _guide_post(guide: int) -> Vector2:
	if guide < 0:
		return Vector2.INF
	var local: PackedVector2Array = formation_slots(mini(soldiers, _sim_soldier_pos.size()), false,
			false)
	if guide >= local.size():
		return Vector2.INF
	return local[guide].rotated(soldier_block_world_angle() + GuideWheel.left(self))


## How near the guide comes to a point of his route before he heads on for the next
## (SoldierKeepingGuide.step): two body radii, the room one man takes beside another.
func guide_reach() -> float:
	return 2.0 * soldier_body_radius()


## Whether a queued order `leg` is a march the guide walks on from the leg before without
## halting: a plain march step (_plain_march_step) in a stance that only marches.
static func _rolls_on(leg: Order) -> bool:
	return _plain_march_step(leg) and _marching_mode(leg.order_mode)


## Whether stance `mode` only marches: the default, hold or brace.
static func _marching_mode(mode: int) -> bool:
	return mode == 0 or mode == ORDER_HOLD or mode == ORDER_BRACE


## The guide's gait (wu/s): on a march, the pace the order asks where he stands on his way to its end
## (_order_pace), as of any other block, slowed by the ground and the water at his feet; otherwise guide_gait, or walk_speed while that is negative.
## Until a march order has reached the men the guide keeps the gait he was walking at when it came
## (_guide_held_pace), whatever the new order asks.
func guide_speed() -> float:
	if not marches_on_guide():
		return guide_gait if guide_gait >= 0.0 else walk_speed
	if _order_response_timer > 0.0:
		return _guide_held_pace
	if GuideFlank.turning(self):
		return 0.0   # nor does he step off before the men have turned
	var share: float = 1.0
	if GuideWheel.left(self) != 0.0:
		if not _is_move_order_in_haste():
			return 0.0   # he marks time while the block wheels round him
		share = guide_haste_pace
	var here: Vector2 = GuideWay.middle(self)
	var ground: float = 1.0 if PathField.active == null \
			else PathField.active.speed_at(_sim_soldier_pos[SoldierKeepingGuide.guide_of(self)])
	var pace: float = _order_pace(here, GuideWay.end(self), true) * ground * share
	return GuideGap.pace(self, pace * WaterUnderfoot.lead_pace(self, _sim_soldier_pos[SoldierKeepingGuide.guide_of(self)],
			here.direction_to(GuideWay.mark(self)), pace))


## Advance an explicatio drill under way, before the bodies step. Each man who is still
## following takes his place, and stops following for good, once he stands within
## REFORM_SETTLE_EPS of it and the man he dresses on stands at rest (or he follows nobody), read
## from that man's body (_explicatio_rest), never from what the drill made of him. Every other
## man keeps following: a man held off his place, by rock, a friend's body or a man of another
## regiment pressing him, stands where it holds him and goes on the tick nothing does, as the
## bodies make him. Files first, a man still in his unopened old file waits
## (ExplicatioOpening.hold_unopened). A man who is done still dresses on the man he follows
## (follow_leader). The drill ends once no man is still following and every man stands within
## REFORM_SETTLE_EPS of his place this tick; the slot grid is then laid on the men where they stand
## (_end_explicatio_drill, explicatio_grid_position). Each place hangs off the man ahead and the
## grid is fitted by centroid, so the move of a man's target as it ends is a measurement, not a
## bound: at most 0.10 wu in the cases the tests walk (measured 2026-12-01, the half-file and
## alternate-rank drills centred and held, files first, a man killed mid-drill, the guide's whole
## file shot down, a friend pressing and going, a block freed from rock). A
## man the rock or a friend holds short keeps the drill going until a new order or contact ends
## it. It also ends at once when the block marches, fights, routs, squares, changes width, loses
## its file-major grid, or its men no longer line up with the roles the drill dealt them (a
## reinforcement re-deals the block).
## What each man shows the men behind on the next tick, where he stands, whether a body of
## another regiment touches him, whether he has stepped out of his file and whether he has passed
## the word back, is kept here and only here, once a battle tick (_explicatio_seen_at,
## _explicatio_touched from the touches ExplicatioTouch.read_all read before any regiment moved,
## _explicatio_released and _explicatio_word_passed from this tick's plan).
func _advance_explicatio_drill() -> void:
	if not explicatio_drill_active():
		return
	if not explicatio_drill_holds():
		_end_explicatio_drill()
		return
	# The order a block opened out for (_begin_opening) goes on from open order once the opening
	# ends of itself: every man placed, or no plan left to read (a man fell, so the arrays no
	# longer line up), never when the block marches, fights or takes another order.
	var then: Dictionary = _opening_then
	if not _refresh_explicatio_follow(soldiers):
		_end_explicatio_drill()
		_after_opening(then)
		return
	var rest: PackedByteArray = _explicatio_rest(soldiers)
	var still: bool = false
	# TODO(#1954): the drill ends, and the grid is laid, only once every man is placed and no man
	# still follows: a unit-level end, kept until the drill's end is read from the men.
	for i in range(soldiers):
		var placed: bool = _sim_soldier_pos[i].distance_to(_explicatio_places[i]) \
				<= REFORM_SETTLE_EPS
		if not placed:
			still = true   # the grid is laid only on men who stand on their places
		if _explicatio_following[i] == 0:
			continue
		if _explicatio_waiting.size() == soldiers and _explicatio_waiting[i] == 1:
			still = true   # his old file has not opened past him yet
			continue
		var a: int = _explicatio_leaders[i]
		if placed and (a < 0 or rest[a] == 1):
			_explicatio_following[i] = 0   # on his place behind a man he sees at rest
		else:
			still = true
	_explicatio_seen_at = _sim_soldier_pos.slice(0, soldiers)
	_explicatio_stand_file = _explicatio_guide_file   # a new guide holds the ground he stands on
	_explicatio_stand_point = _explicatio_guide_point
	_explicatio_released = _explicatio_released_now
	_explicatio_word_passed = _explicatio_word_now
	_explicatio_waited = _explicatio_waiting
	_explicatio_touched = _explicatio_touch_now
	if _explicatio_touched.size() != soldiers:   # not read this tick, or a man fell since
		_explicatio_touched = PackedVector2Array()
		_explicatio_touched.resize(soldiers)
	_explicatio_touch_now = PackedVector2Array()
	if not still:
		_end_explicatio_drill()
		_after_opening(then)


## Whether an explicatio drill under way goes on this tick, before its plan is read: the block is
## idle with no move order, not fighting, not in square, still file-major with the files the drill
## dealt, and one following flag for each man. Otherwise the advance ends it, and nothing reads its
## plan first (ExplicatioTouch.read_all), so a block about to end its drill takes up no new guide.
func explicatio_drill_holds() -> bool:
	return explicatio_drill_active() and state == State.IDLE and not has_move_target \
			and not is_engaged() and not in_square() and _effective_file_major_reform() \
			and soldiers > 0 and _file_assignment_files == formation_files(soldiers) \
			and _explicatio_following.size() == soldiers


## End an explicatio drill under way: the slot grid takes over, laid on the men where they stand
## (explicatio_grid_position).
func _end_explicatio_drill() -> void:
	if not explicatio_drill_active():
		return
	_explicatio_drill = UnitFormation.ExplicatioDrill.NONE
	_explicatio_reverse = false
	_drill_opening = false
	_opening_then = {}   # an opening cut short drops the order it opened for
	_duplicatio_returning = PackedByteArray()
	_duplicatio_steer = PackedVector2Array()
	_duplicatio_fronts = PackedVector2Array()
	_duplicatio_march = DuplicatioMarch.Reading.WALK   # a man still turned turns on to his front
	_explicatio_places = PackedVector2Array()
	_explicatio_rooms = PackedFloat32Array()
	_explicatio_dealt = PackedVector2Array()
	_explicatio_waiting = PackedByteArray()
	_explicatio_waited = PackedByteArray()
	_explicatio_released = PackedByteArray()
	_explicatio_start = PackedVector2Array()
	_explicatio_seen_at = PackedVector2Array()
	_explicatio_touched = PackedVector2Array()
	_explicatio_touch_now = PackedVector2Array()
	_explicatio_word_passed = PackedByteArray()
	_explicatio_released_now = PackedByteArray()
	_explicatio_word_now = PackedByteArray()
	_explicatio_leaders = PackedInt32Array()
	_explicatio_following = PackedByteArray()
	_explicatio_follow_frame = -1
	position = explicatio_grid_position()
	_render_dirty = true


## Where `position` puts the slot grid on the men as they stand: the grid's centroid on theirs.
## While an explicatio is under way the block's position is this reading of its men, taken each
## tick (SoldierBodies.couple), and the grid is laid there when the drill ends.
func explicatio_grid_position() -> Vector2:
	var n: int = mini(soldiers, _sim_soldier_pos.size())
	if n <= 0:
		return position
	var local: PackedVector2Array = formation_slots(n, false, false)
	if local.size() != n:
		return position
	var ang: float = soldier_block_world_angle()
	var body_sum := Vector2.ZERO
	var slot_sum := Vector2.ZERO
	for i in range(n):
		var slot: Vector2 = local[i]
		if _formation_mirror_x:
			slot.x = -slot.x
		slot_sum += slot.rotated(ang)
		body_sum += _sim_soldier_pos[i]
	return (body_sum - slot_sum) / float(n)


## `slots` (slot frame) with each man's slot set to his place in the explicatio under way, so
## whatever reads the slots this tick, the bodies' steering and the demo dumps included, reads
## where the man is going.
func _apply_explicatio_places(slots: PackedVector2Array, count: int) -> PackedVector2Array:
	if slots.size() != count or not _refresh_explicatio_follow(count):
		return slots
	if _duplicatio_steer.size() == count:
		return to_slot_frame(_duplicatio_steer)   # the reverse: the point he heads for this tick
	return to_slot_frame(_explicatio_places)


## Every field of the explicatio or duplicatio drill (each named _explicatio_* or _duplicatio_*),
## by name: whatever a read of the plan (_refresh_explicatio_follow) writes is among them.
## A reader with no battle tick (a demo dump) takes them before it reads and puts them back after
## (put_back_explicatio_drill), so it moves no drill on and the next tick reads the plan itself.
## The arrays are kept as they are, not copied, so the very
## arrays the tick left come back, shared as it left them (the tick keeps _explicatio_waiting as
## _explicatio_waited, one array): a plan read replaces them with new ones and writes into none
## it did not make, which the tests of a dump hold it to by comparing deep copies. Every cache a
## plan read writes must carry one of the two prefixes, or this list and the dump miss it; a test
## diffs every script variable around a read to hold the code to that.
func explicatio_drill_fields() -> Dictionary:
	var out: Dictionary = {}
	for p in get_property_list():
		var field: String = p["name"]
		if field.begins_with("_explicatio_") or field.begins_with("_duplicatio_"):
			out[field] = get(field)
	return out


## Put back the drill fields explicatio_drill_fields took.
func put_back_explicatio_drill(kept: Dictionary) -> void:
	for field in kept:
		set(field, kept[field])


## Multiplier applied to incoming ranged damage. Shielded stances raise shields to
## cut missile casualties:
##   TIGHT       — shields raised, all directions.
##   TESTUDO     — shields locked overhead too, stronger, all directions.
##   SHIELD_WALL — a locked wall, strongest of all, but only to the FRONT; a shot
##                 into the flank or rear bypasses the wall and lands full.
## SQUARE is deliberately NOT given a missile bonus: its shields face outward at the
## horizon to meet a charge on every side, not angled up against plunging arrows, so an
## orbis is no better against shot than an open line -- its all-around bonus is against
## melee/charge, not missiles. When `attacker` is given, SHIELD_WALL checks the incoming
## direction against the unit's facing; with no attacker (a plain query) it grants its
## frontal value. Normal/loose: no modifier.
func missile_defense_factor(attacker: Unit = null) -> float:
	match formation_mode:
		FORMATION_TIGHT:
			return 1.0 - TIGHT_MISSILE_DEFENSE
		FORMATION_TESTUDO:
			return 1.0 - TESTUDO_MISSILE_DEFENSE
		FORMATION_SHIELD_WALL:
			if _is_frontal_attack(attacker):
				return 1.0 - SHIELD_WALL_MISSILE_DEFENSE
			return 1.0
		_:
			return 1.0


## Multiplier applied to incoming MELEE damage. A locked SHIELD_WALL blunts a frontal
## melee assault (flank/rear blows slip past the wall and land full). Other stances: none.
func melee_defense_factor(attacker: Unit = null) -> float:
	if formation_mode == FORMATION_SHIELD_WALL and _is_frontal_attack(attacker):
		return 1.0 - SHIELD_WALL_MELEE_DEFENSE
	return 1.0


## Multiplier applied to THIS UNIT'S OWN defense stat (both melee and ranged --
## unlike melee_defense_factor/missile_defense_factor, the exposure isn't tied to the
## incoming attack's direction) while it's in a PIN_DOWN attack frame. A pinning unit
## commits its whole body to the stalled attack, so it's measurably easier to hit for
## PIN_DOWN_EXPOSURE_DURATION after each swing lands -- the cost side of the stall/pin
## tradeoff (see the PIN_DOWN_* constants above _attack_cd). Every other stance, or a
## PIN_DOWN unit between exposure windows, defends at full value.
func pin_down_defense_factor() -> float:
	if order_mode == ORDER_PIN_DOWN and _pin_down_exposure_cd > 0.0:
		return PIN_DOWN_DEFENSE_FACTOR
	return 1.0


## Multiplier applied to this unit's OWN melee output for shielded stances. A TESTUDO's
## men are packed head-down under overhead cover and can barely swing, so they hit softer.
## (The anti-cav SQUARE has its own offence penalty in formation_attack_factor, which
## covers both melee and ranged.) Other stances: full.
func formation_melee_attack_factor() -> float:
	return 1.0 - TESTUDO_MELEE_PENALTY if formation_mode == FORMATION_TESTUDO else 1.0


## Cap on this unit's top pace, as a fraction of normal. The planted close-order stances
## (shield wall, testudo, and the two square variants) barely move; others march at full
## speed. Orbis and schiltron share the same crawl -- SQUARE_MOVE_FACTOR -- their
## divergence is offence/charge-bracing, not mobility.
func formation_speed_factor() -> float:
	match formation_mode:
		FORMATION_SHIELD_WALL:
			return SHIELD_WALL_SPEED_SCALE
		FORMATION_TESTUDO:
			return TESTUDO_SPEED_SCALE
		FORMATION_SQUARE, FORMATION_SCHILTRON:
			return SQUARE_MOVE_FACTOR
		_:
			return 1.0


## Whether an attack from `attacker` lands on this unit's frontal arc (in the forward
## hemisphere -- strictly ahead of the line abreast, so a pure side/rear blow is not
## frontal). A null attacker counts as frontal (a plain defensive query, no direction).
##
## The frontal arc here (full forward hemisphere, dot > 0) is deliberately WIDER than
## the flank-bonus threshold in UnitCombat.flank_multiplier (which starts the 1.5x flank
## bonus once the attacker is more than ~70 deg off-front). A locked shield wall faces a
## whole hemisphere with its shields, so it earns its frontal cover across that arc; the
## flank casualty bonus is a separate, narrower geometric effect. So an attack in the
## ~70-90 deg band both gets the flank casualty bonus AND meets a shield-wall's front --
## a glancing hit on the shoulder of the wall that is neither a clean frontal push nor a
## clean flank envelopment. That overlap is intended, not a mismatch to reconcile.
func _is_frontal_attack(attacker: Unit) -> bool:
	if attacker == null or not is_instance_valid(attacker):
		return true
	# The bearing of the gap a pair in contact is measured on (MeleeFrontLine.toward), as
	# UnitCombat.flank_multiplier reads it.
	var to_attacker: Vector2 = MeleeFrontLine.toward(self, attacker)
	if to_attacker.length_squared() < 0.000001:
		return true
	return facing.dot(to_attacker.normalized()) > 0.0


## True when the unit is holding either hollow-square variant (orbis / SQUARE, or
## schiltron / SCHILTRON): the all-around defensive ring. Combat reads this to negate
## the flank/rear multiplier and brace a charge from any direction; movement reads it
## for the mobility penalty; the formation-geometry helpers read it for the square grid.
func in_square() -> bool:
	return formation_mode == FORMATION_SQUARE or formation_mode == FORMATION_SCHILTRON


## True when the unit is specifically in the schiltron variant (the cavalry specialist),
## as opposed to the orbis (plain SQUARE). Combat reads this for schiltron's stronger
## charge brace and deeper offence penalty; morale erosion reads its complement (orbis
## alone gets the last-stand resistance).
func in_schiltron() -> bool:
	return formation_mode == FORMATION_SCHILTRON


## True when the unit's formation is close-order (TIGHT, SHIELD_WALL, TESTUDO, SQUARE,
## SCHILTRON), giving soldiers tighter containment, closer spacing, and the tight-formation
## bracing bonus in soldier_brace().
func is_tight_formation() -> bool:
	return formation_mode == FORMATION_TIGHT \
			or formation_mode == FORMATION_SHIELD_WALL \
			or formation_mode == FORMATION_TESTUDO \
			or formation_mode == FORMATION_SQUARE \
			or formation_mode == FORMATION_SCHILTRON


## True for the two formations whose stance bonus depends on the shields staying locked
## with a soldier's neighbours in one particular direction: SHIELD_WALL's frontal melee/
## missile defense, and TESTUDO's all-round missile cover and melee-output penalty. A
## soldier genuinely surrounded in either of these can individually "break" -- see
## SoldierEncirclement. SQUARE/SCHILTRON are deliberately excluded: their whole point is an
## all-around stance built to be attacked from every side at once, so being surrounded is
## the design working as intended, not a breakdown to react to.
func breaks_under_encirclement() -> bool:
	return formation_mode == FORMATION_SHIELD_WALL or formation_mode == FORMATION_TESTUDO


## Whether soldier `i` is CURRENTLY broken from the formation's shield-lock: both that its
## own _sim_soldier_broken flag is set AND that the unit's present formation can actually
## break in the first place. The second half matters because _sim_soldier_broken isn't
## cleared by set_formation() itself -- only by SoldierEncirclement.accumulate()'s own
## per-tick fill(0), which skips a unit entirely the instant it leaves SHIELD_WALL/TESTUDO
## (see that class's own doc comment) -- so a flag left over from before a formation change
## must not still read as broken. The single canonical check shared by both consumers: the
## per-soldier combat-multiplier override in SoldierMelee.resolve, and the render tint in
## _soldier_is_broken_for_render.
func is_soldier_broken(i: int) -> bool:
	return breaks_under_encirclement() and i < _sim_soldier_broken.size() and _sim_soldier_broken[i] == 1


## Offensive-output scale from the formation stance. Both square variants hunker to
## defend on every side, so they hit softer -- schiltron harder still than orbis
## (SCHILTRON_ATTACK_FACTOR < SQUARE_ATTACK_FACTOR), trading offence for the stronger
## anti-cavalry brace below. Every other stance is 1.0.
func formation_attack_factor() -> float:
	if formation_mode == FORMATION_SCHILTRON:
		return SCHILTRON_ATTACK_FACTOR
	if formation_mode == FORMATION_SQUARE:
		return SQUARE_ATTACK_FACTOR
	return 1.0


## Scale applied to morale erosion from a casualty (UnitCombat.register_casualties). Orbis
## is tuned as the last-stand ring: it holds its nerve better under losses
## (ORBIS_MORALE_EROSION_RESIST -- less erosion per casualty). Schiltron is the cavalry
## specialist, not a morale stance, so it takes normal erosion like any other formation;
## every other mode is unscaled too.
func formation_morale_erosion_factor() -> float:
	return ORBIS_MORALE_EROSION_RESIST if formation_mode == FORMATION_SQUARE else 1.0


## Push out of any overlapping unit so regiments form a solid line instead of
## passing through each other. Each pair shares the correction half each by
## default; an anti-cavalry spearman yields nothing to enemy cavalry (a hard
## block — see _push_share). Since units move sequentially (each only moves
## itself), one frame reduces an overlap by ~75%; it converges within a few frames.
## The correction is applied as a capped velocity impulse (SEPARATION_SPEED_CAP),
## then integrated into position -- the same additive-then-clamp shape every other
## collision response in this codebase already uses (SoldierCombat's knockback) --
## rather than writing position directly.
func _separate(delta: float) -> void:
	_separation_velocity = Vector2.ZERO
	if state == State.DEAD:
		return
	# Shared budget so N simultaneously-overlapping neighbors can't each add up to
	# SEPARATION_SPEED_CAP independently -- the same write-back-clamp-the-total
	# shape SoldierEnemyContact.accumulate already uses for per-soldier contact
	# impulses, applied here as a running budget so each pair can still move
	# position immediately (preserving the existing sequential-convergence
	# behavior, where a later pair's overlap is measured against the position an
	# earlier pair already shifted this same tick).
	var speed_budget: float = SEPARATION_SPEED_CAP
	# Consider living units and routers alike: nobody gets walked through.
	for o in _separation_candidates(true):
		var other: Unit = o as Unit
		# DEAD: queue_free'd but not yet removed from its group this frame.
		if other == null or other == self or other.state == State.DEAD:
			continue
		# Phase 5 (slice 1): friendly regiments no longer collide as circles -- their
		# spacing is resolved at the soldier level (SoldierSteering's friendly tier feeds
		# the body->regiment coupling). The regiment circle now only separates ENEMIES; the
		# enemy front-rank closeup and the spear-vs-cavalry hard block below still apply
		# (their own gating condition is now proximity-based too -- see _in_enemy_contact).
		# (The move-through-idle / relief exemptions were friendly-only, so they re-home to
		# the steering pass too.)
		if other.team == team:
			continue
		# (The move-through-idle / relief exemptions were friendly-only, so once friendlies
		# are skipped there's nothing left to exempt here -- the checks re-home to the
		# steering pass. _separation_exempt is still used there.)
		var min_dist: float
		var men_shift := Vector2.ZERO
		# Contact is read off the men, and each unit's flag is refreshed as it acts, so one side's
		# flag can lead the other's (and a formed man holds a runner who holds no one): the marks
		# either side's men took as the units began to act put the pair in contact (_men_meet), so
		# its bodies resist rather than the regiments' circles pushing them apart, whichever unit
		# acts first.
		if ((is_engaged() or _in_enemy_contact) and (other.is_engaged() or other._in_enemy_contact)) \
				or _men_meet(other):
			# Lines in melee contact (fighting, or merely physically close -- see
			# _in_enemy_contact's own doc comment) close until their FRONT RANKS meet
			# (centres a block-depth apart on each side), then the per-soldier collision
			# pass holds the contact and packs the soldiers — so the spacing emerges from
			# the bodies, not a fixed enemy gap. No type-specific standoff here: a spear's
			# reach standoff is meant to emerge from knockback, not a separation rule.
			# _front_depth() is capped at half the reach, so for blocks deeper than about
			# three ranks the capped floor alone lets the centres close until each grid is
			# ordered most of its depth into the other. For blocks in frontal or side contact,
			# MeleeFrontLine.floor_from adds the rest of each block's reach back: its front
			# depth, or the defender's end file or rear rank on a flank or rear.
			# Only a pair within the extension's upper bound pays for it: one past that bound
			# is rejected below with or without it. An extended floor holds the two blocks' men
			# apart, so the push runs along the gap MeleeFrontLine measured (last_gap), which
			# moves toward the men's centres by the same weight: no jump as the weight leaves 0.
			min_dist = _front_depth() + other._front_depth()
			var floor_bound: float = min_dist + MeleeFrontGeometry.extension_depth(self) \
					+ MeleeFrontGeometry.extension_depth(other)
			if position.distance_squared_to(other.position) \
					< floor_bound * floor_bound * SoldierEnemyContact.SQRT_SKIP_BAND:
				var p: Vector3 = MeleeFrontLine.pair(self, other)
				if p.x > 0.0:
					min_dist += MeleeFrontLine.floor_from(p, self, other)
					men_shift = -MeleeFrontLine.last_gap - (position - other.position)
		else:
			min_dist = separation_radius + other.separation_radius
			if _is_melee_intermixing_with(other):
				var dissolve := minf(_combat_intermixing, other._combat_intermixing)
				min_dist *= (1.0 - dissolve)
		var offset: Vector2 = position - other.position + men_shift
		# Squared reject skips the square root for clearly separated pairs;
		# in-band survivors take the exact test so rounding never flips a push.
		if offset.length_squared() >= min_dist * min_dist * SoldierEnemyContact.SQRT_SKIP_BAND:
			continue
		var d: float = offset.length()
		if d >= min_dist:
			continue

		# Share of the correction this unit takes: 0.5 soft (the pair splits it),
		# but a spear line holds firm against enemy cavalry — 0 for the spearman,
		# 1 for the horse — so cavalry can't ride through a screen (hard block).
		var share: float = _push_share(other)
		var push: Vector2
		if d > 0.01:
			push = offset / d * ((min_dist - d) * share)
		else:
			# Exactly co-located: both units of the pair derive the SAME angle
			# (from the lower stable uid, for determinism) and push in OPPOSITE
			# directions, so they reliably fan apart instead of drifting
			# together. Using each unit's own id here would push near-adjacent
			# ids in almost the same direction and never separate them.
			#
			# Key off uid, NOT get_instance_id(): instance ids are assigned per
			# launch and differ between a live run and its replay, which would
			# desync co-located pushes. uid is the stable per-battle id. posmod
			# buckets the unspawned default (-1) into a valid 0..99 angle slot.
			# The push SIGN also comes from uid, except when both share a uid
			# (e.g. two unspawned test units, both -1): there's no stable order to
			# break the tie, so fall back to instance id for the sign alone — it's
			# always distinct, so the pair still fans apart instead of stacking.
			var lo: int = mini(uid, other.uid)
			var angle: float = float(posmod(lo, 100)) / 100.0 * TAU
			var dir: float
			if uid != other.uid:
				dir = 1.0 if uid > other.uid else -1.0
			else:
				dir = 1.0 if get_instance_id() > other.get_instance_id() else -1.0
			push = Vector2.RIGHT.rotated(angle) * dir * (min_dist * share)
		# push is this tick's desired displacement; express it as a velocity (capped
		# by whatever's left of this tick's shared budget) and integrate that, not
		# the raw displacement, so a pathological overlap -- even summed across every
		# overlapping neighbor -- can't move the regiment further in one tick than
		# SEPARATION_SPEED_CAP*delta allows. In the ordinary case (every measured
		# overlap is far below the cap) this integrates to exactly `push`, same as
		# before.
		var desired_vel: Vector2 = push / delta if delta > 0.0 else Vector2.ZERO
		var step_vel: Vector2 = desired_vel.limit_length(speed_budget)
		speed_budget = maxf(0.0, speed_budget - step_vel.length())
		_separation_velocity += step_vel
		position += step_vel * delta


## Advance or decay this unit's intermixing meter. Rises while a non-ranged unit is
## actively fighting without a hold or brace order; decays at 4x speed when not fighting.
func _tick_intermixing(delta: float) -> void:
	if state == State.FIGHTING and order_mode != ORDER_HOLD and order_mode != ORDER_BRACE \
			and not is_ranged:
		_combat_intermixing = minf(MELEE_INTERMIX_MAX,
				_combat_intermixing + MELEE_INTERMIX_RATE * delta)
	else:
		_combat_intermixing = maxf(0.0,
				_combat_intermixing - MELEE_INTERMIX_DECAY_RATE * delta)


## True when mutual melee intermixing should soften the separation push between
## this unit and `other`, so their lines close into contact. Both must be actively
## fighting without a hold or brace order (a braced line holds its own footing
## rigidly, the same as a held one).
func _is_melee_intermixing_with(other: Unit) -> bool:
	if other.team == team:
		return false
	return state == State.FIGHTING \
			and other.state == State.FIGHTING \
			and order_mode != ORDER_HOLD and order_mode != ORDER_BRACE \
			and other.order_mode != ORDER_HOLD and other.order_mode != ORDER_BRACE


# --- Individual-soldier simulation (simulated bodies, rendered + authoritative melee) ---
# The soldiers you SEE are the simulated bodies. Each tick Battle advances every
# regiment's persistent parent-local `_sim_soldier_pos` at velocity (SoldierBodies): a
# body arrives at its formation slot under bounded force, feeds the friendly-avoidance
# steering velocity forward (SoldierSteering), and holds any knockback the melee dealt it
# (SoldierMelee) —
# no body teleports, and there is no position-correction separation pass. The render
# loop reads `_sim_soldier_pos` directly, so the cross-regiment per-soldier
# spacing is visible. The engaged positions are AUTHORITATIVE for per-soldier melee (who
# is in reach of whom), but movement, morale, and `_separate()` still read the regiment
# circle, so those OUTCOMES come from the circle. Full plan in
# docs/individual-collision-design.md.

# Master switch for the soldier layer. ON: the persistent soldier bodies advance one
# velocity step per tick (steering + knockback, no separation pass) and the soldier
# render follows them. Per-soldier melee reads the engaged bodies; regiment
# movement/morale still run off the circle.
const INDIVIDUAL_COLLISION: bool = true

# A soldier's global id is `uid * SOLDIER_ID_STRIDE + index`: a unique,
# replay-stable key per soldier for ordering and tie-breaks, stable even as a
# regiment loses soldiers. The stride exceeds any plausible max_soldiers
# (default 120), so two regiments' id ranges never overlap.
const SOLDIER_ID_STRIDE: int = 1024

# Parent-local positions (relative to the unit's transform, i.e. built from
# `unit.position` — compare against `.position`, not `.global_position`) of this
# regiment's simulated soldiers, index-aligned with their ids.
var _sim_soldier_pos: PackedVector2Array = PackedVector2Array()

# Persistent per-body velocity (parent-local, same frame as _sim_soldier_pos),
# index-aligned with _sim_soldier_pos.
# Phase 4 gives the bodies persistent dynamics: instead of re-seeding their positions
# from the formation every tick (phase 3), each engaged body arrives at its slot under
# bounded force and integrates this velocity, so a soldier displaced by separation HOLDS
# the displacement and eases back rather than snapping to formation. The arrival dynamics
# themselves live in SoldierBodies; this is the state it advances. Still non-authoritative.
var _sim_body_vel: PackedVector2Array = PackedVector2Array()

# Per-soldier friendly-avoidance steering velocity (parent-local, same frame as
# _sim_soldier_pos), index-aligned with _sim_soldier_pos. Recomputed each tick by
# SoldierSteering for the engaged subset (zero
# elsewhere); SoldierBodies feeds it forward so an engaged body drifts off a crowding
# friendly instead of overlapping it. Velocity-based — it never moves a body directly.
var _sim_steer: PackedVector2Array = PackedVector2Array()

# Per-soldier health pool (phase 4b), index-aligned with _sim_soldier_pos: each body
# accumulates wounds across ticks and dies (removed, re-packing the formation) when it
# reaches 0. Seeded to the per-type max health (see SoldierBodies.seed). A near-dead
# soldier also fights worse, via SoldierCombat.condition, so wounds compound.
var _sim_soldier_hp: PackedFloat32Array = PackedFloat32Array()

# Per-soldier weapon/shield TYPE ids, index-aligned with _sim_soldier_pos: each
# entry is an interned LoadoutRegistry id — a reference to one shared type object,
# never a per-soldier allocation. Every soldier currently carries its unit's
# weapon_type_id / shield_type_id (seeded by SoldierBodies.seed, kept aligned
# through resize and casualty compaction), so a per-soldier loadout still
# resolves to the same numbers as the unit's type. Strike-time combat reads
# THROUGH these ids (soldier_lethality / soldier_shield_block below), so a
# later phase's per-soldier write (weapon switching) changes combat immediately.
var _sim_soldier_weapon_id: PackedInt32Array = PackedInt32Array()
var _sim_soldier_shield_id: PackedInt32Array = PackedInt32Array()

# Per-soldier shield hold angle (phase 2, docs/soldier-loadout-design.md),
# index-aligned with _sim_soldier_pos: radians relative to the soldier's own
# facing, the actual per-soldier hold STATE (resting, braced, locked into a
# wall/roof) as opposed to the shield TYPE's default_hold_angle rest pose.
# Lives in its own array (never on the shared Shield instance) precisely
# because it varies per soldier — two soldiers carrying the same interned
# scutum must not be able to fight over one shared hold angle. Seeded from
# LoadoutRegistry.shield(shield_id).default_hold_angle at spawn (see
# SoldierBodies.seed) and kept aligned through resize/casualty compaction like
# every other _sim_* array. set_formation() resets every soldier back to the
# shield's rest pose on a formation change; nothing else writes it yet.
# Representational only — nothing reads this for combat or rendering (that is
# phase 3), so no gameplay or visual outcome changes.
var _sim_soldier_shield_hold_angle: PackedFloat32Array = PackedFloat32Array()

# Per-soldier prone timer (phase 4b), index-aligned with _sim_soldier_pos: seconds-to-rise
# remaining (0 = standing). A knockback impulse can fell a soldier (SoldierCombat.prone_chance);
# a prone soldier loses active defence and can't strike until the timer decays to 0
# (SoldierBodies.step decrements it). Seeded to 0 (everyone standing).
var _sim_prone: PackedFloat32Array = PackedFloat32Array()

# Per-soldier: seconds until each man has recovered from his last blow and may strike again
# (0 = his arm is free; SoldierBlowReady), index-aligned with _sim_soldier_pos from the unit's first
# tick on.
var _sim_attack_cd: PackedFloat32Array = PackedFloat32Array()

# Per-soldier compression: the force (mass * wu/s^2) the bodies and rock touching each man
# pressed on him over the last soldier tick, summed over every contact (PushBackUnits.resolve).
# 0 for a man nothing presses on. Rewritten every soldier tick and indexed like _sim_soldier_pos
# as that pass left it. A reaped casualty closes it up with him (SoldierMelee.reap), and men seeded
# or joining afresh, or the block going over to the far tier, empty it (SoldierBodies.seed,
# append_soldier_bodies, TierTransition.demote); men taken off the count (soldiers -=, which may
# take off several at once) leave it too long by as many men from the tail trim
# (SoldierBodies.step) to the next push-back, and men a merge adds to the count without their
# bodies (Unit.absorb) leave it as much too short from the tail's growth in that step to the
# next push-back, so a reader outside the tick that wrote it checks that its size still matches
# _sim_soldier_pos.
# Saved in a snapshot, so a restored battle's readouts match the run it rewinds.
var _sim_compression: PackedFloat32Array = PackedFloat32Array()

# Per-soldier way (wu) from where he stands to his own place, as he read it when he stepped this
# soldier tick (SoldierBodies.step_all_sim_soldiers): what SoldierPushBack's rule of the road
# reads to tell which of two men in each other's way is the farther from where he is going, and
# which side of the other's way he stands on. Rewritten each tick the men step, empty for a
# routed unit (no man of it has a place to go to, which its reader takes as no place in a file
# either), closed up over the dead (SoldierMelee.reap), emptied when men are seeded or join afresh
# or the block goes over to the far tier (SoldierBodies.seed, append_soldier_bodies,
# TierTransition.demote), size-checked by its reader, and saved in a snapshot.
var _sim_to_place: PackedVector2Array = PackedVector2Array()

# Per-soldier index of the man he dresses on while the block keeps on its men (SoldierKeeping), -1
# for nobody; empty while it does not. Rewritten each tick the men step
# (SoldierBodies.step_all_sim_soldiers) for the push-back (PushBackDress), size-checked by its
# reader, and saved in a snapshot beside _sim_to_place.
var _sim_dresses_on: PackedInt32Array = PackedInt32Array()

# Per-soldier velocity the man he dresses on came on at him last tick (PushBackDress._feel), ZERO for
# no press; empty while the men dress on nobody. Written by the push-back (PushBackScatter) and read
# by the next tick's step (SoldierBodies.step_all_sim_soldiers), so it is saved in a snapshot; the
# reader checks its size.
var _sim_pressed: PackedVector2Array = PackedVector2Array()

# Per-soldier the comrades (by index in the unit) he felt against him last tick: he stopped short of
# them, or their bodies touched his (PushBackFelt). Written by the push-back and read by the next
# tick's change of places (NeighboursTrade) and by the reading of a march held short (MarchHeld), so
# it is saved in a snapshot. A reap closes it up over the dead (PushBackFelt.forget), and men
# seeded or joining afresh, or a block going over to the far tier (TierTransition.demote), have
# felt nobody yet. A casualty taken off the count (soldiers -=) leaves it too long, and men a merge
# adds (Unit.absorb) too short, like _sim_compression, until the next push-back.
var _sim_felt: Array = []

# Per-soldier the seconds he has found a comrade standing on his place since the block's men set off
# for places dealt them: he presses in and stands clear by turns (StandsClear). Empty while they are
# not on their way so.
var _sim_shut_out: PackedFloat32Array = PackedFloat32Array()

# Per-soldier RENDER-only prone progress (0 = standing, 1 = fully fallen), index-aligned
# with _sim_prone/_sim_soldier_pos -- _refresh_flock_render eases each soldier's mark toward
# _sim_prone[i] > 0.0's target every frame (PRONE_EASE_RATE below), the same "ease toward a
# target, never snap" idiom ROUTING_ALPHA/_render_alpha already uses for the regimental flag.
# Purely cosmetic: _sim_prone itself (the real gameplay timer -- active defence, striking)
# is untouched by this and still flips instantly. Lazily resized in _refresh_flock_render
# (PackedFloat32Array.resize zero-fills new entries, so a growing regiment's new soldiers
# start standing, not mid-fall).
var _render_prone_progress: PackedFloat32Array = PackedFloat32Array()
# Per-second rate _render_prone_progress eases toward its target -- tuned so a fall/rise
# reads as a quick, visible stumble (a quarter of a second) rather than either an instant
# snap or a sluggish drift.
const PRONE_EASE_RATE: float = 4.0
# Whether ANY soldier's _render_prone_progress is still short of its target -- set by
# _refresh_flock_render's own loop, read by _process's refresh gate below. Needed because a
# knocked-down soldier's body velocity settles to rest (clearing _render_dirty) well before
# the ease finishes, and once combat moves the whole unit out of FIGHTING none of the other
# gate conditions fire either -- without this flag the ease would freeze mid-transition
# forever instead of completing, the same "inert number" class of bug already
# fixed for _current_speed/position.
var _prone_easing_active: bool = false

# Per-soldier RENDER-only "striking" lunge progress (docs/soldier-loadout-design.md
# phase 3; 0 = idle/marching, 1 = fully lunged in), index-aligned with _sim_soldier_pos --
# mirrors _render_prone_progress's derived-not-simulated pattern exactly, just eased
# toward a different sim signal: 1.0 while the soldier's index is in
# engaged_soldier_indices() (the sim's own melee/contact selection -- the same set the
# engaged-highlight debug overlay already reads), 0.0 otherwise. _refresh_flock_render
# consumes it to nudge the MARK/FIGURE render position forward along the soldier's own
# facing (_soldier_strike_offset below) -- purely cosmetic: _sim_soldier_pos (the real
# combat/collision position) is untouched, so this can't affect combat outcomes or
# determinism. Lazily resized in _refresh_flock_render, same as _render_prone_progress.
var _render_strike_progress: PackedFloat32Array = PackedFloat32Array()
# Per-second rate _render_strike_progress eases toward its target -- faster than
# PRONE_EASE_RATE so a lunge reads as a quick, punctuated thrust rather than either an
# instant snap or a sluggish drift.
const STRIKE_EASE_RATE: float = 6.0
# How far (world units) a fully-lunged soldier's render position shifts forward along its
# own facing, as a fraction of the mark radius -- large enough to read as a visible push
# into contact at both LODs, small enough that neighbouring soldiers' marks don't overlap.
const STRIKE_LUNGE_RADIUS_FRACTION: float = 0.55
# Whether ANY soldier's _render_strike_progress is still short of its target -- the
# strike-pose counterpart to _prone_easing_active, needed for the identical reason: a
# soldier can stop being engaged (ENGAGED_LINGER decaying, or the whole unit leaving
# FIGHTING) well before its lunge has eased back out, and none of _process's other
# refresh-gate conditions are guaranteed to keep firing once that happens.
var _strike_easing_active: bool = false

# Per-soldier stamina pool (slice D), index-aligned with _sim_soldier_pos: current stamina
# in [0, max_stamina] where max_stamina is the per-type value from combat_profile(). Drained
# by every strike thrown (KAPPA_A), by every blow met (KAPPA_D*phi*(1+c)), and by rising from
# prone (KAPPA_P); and by the regiment's pace (a jog drains slowly, a sprint fast --
# stamina_flow_per_s), which is also what restores it at rest (stamina_rest_regen_per_s
# per second in SoldierBodies.step). Low stamina reduces both offence and active
# defence through SoldierCombat.stamina_factor (g(sigma)).
var _sim_soldier_stamina: PackedFloat32Array = PackedFloat32Array()

# Per-soldier "broken from the shield-lock" flag (1 = broken, 0 = holding), index-aligned
# with _sim_soldier_pos: recomputed every tick by SoldierEncirclement.accumulate for a
# SHIELD_WALL/TESTUDO unit's engaged soldiers only (see breaks_under_encirclement() and that
# class's own doc comment) -- every other formation, and every soldier SoldierEncirclement
# doesn't currently touch, stays 0. A soldier genuinely contacted by enemies spanning more
# than a single facing's hemisphere can't be defended by either stance's shield-lock
# assumption any more, so it fights as an unmodified individual (SoldierMelee.resolve reads
# this per soldier to drop the stance's attack/defense multiplier for just that one body) and
# steers toward the widest gap between its attackers instead of holding its formation slot.
# Cleared the instant the soldier is no longer surrounded -- no latch/hysteresis, so "breaks"
# and "rejoins" both track the live contact geometry tick to tick.
var _sim_soldier_broken: PackedByteArray = PackedByteArray()

# Persistent per-soldier file (column) assignment for file_major_reform, index-aligned with
# _sim_soldier_pos: _sim_soldier_file[i] is soldier i's file id (0..files-1). Kept in sync
# through an ordinary casualty by SoldierMelee.reap() removing the dead soldier's entry at
# the same index as every other per-soldier array -- a survivor's file id therefore never
# changes just because a soldier in ANOTHER file died. Rebuilt fresh, by LATERAL PROXIMITY
# from where the men stand, only on a genuine reflow event (a size mismatch, or a deliberate
# frontage change) -- see _ensure_file_assignment(). Unused (left empty) while
# file_major_reform is false or the unit is squared (in_square()).
var _sim_soldier_file: PackedInt32Array = PackedInt32Array()
# Persistent per-soldier RANK (depth within its own file), the other half of the same
# assignment and index-aligned with it: _sim_soldier_rank[i] is how far back in file
# _sim_soldier_file[i] soldier i stands. Dealt alongside the file ids, front to back by where
# the men actually stand (UnitFormation.deal_ranks_by_depth), and closed up over a casualty's
# gap by SoldierMelee.reap() (UnitFormation.drop_rank_assignment) so a file's ranks stay
# contiguous from 0. Stored rather than derived from array order because array order is
# arbitrary for men who have just been dealt into a file by a reshape -- deriving it there
# routinely swaps two neighbours' depths, sending them walking through each other.
var _sim_soldier_rank: PackedInt32Array = PackedInt32Array()
# The file count _sim_soldier_file was last built against; a mismatch against the CURRENT
# formation_files(count) means a deliberate reshape happened (set_frontage, explicatio/
# duplicatio, the automatic ranks-closed narrowing) and the assignment should reflow fresh
# rather than keep stale file ids from a now-different frontage. -1 = never assigned yet.
var _file_assignment_files: int = -1
# The deal of a block too big to be dealt its places in one tick, while its men wait for it, or null.
var _deal_under_way: DealUnderWay = null
# Whether the last deal begun was dropped before it was done (DealUnderWay.drop), so that the men's
# places may still send two of them past each other.
var _deal_dropped: bool = false
# Whether the men have been given the places of a deal they waited for and have not walked there yet, nor
# has the block gone off, so that they have that walk ahead of them whatever order it holds for.
var _deal_given: bool = false
# Each man's role (UnitFormation.SoldierRole), index-aligned with _sim_soldier_pos: the man an
# explicatio made leader of his column up an interval (the hemilochites of a half-file, the
# epistates of the alternate-rank drill). The follow plan reads it: only the man with the role
# leads his column (UnitFormation.explicatio_follow_plan). It belongs to the files the explicatio
# dealt: SoldierMelee.reap trims it and hands a fallen leader's role to the man who closes up into
# his place, two men who change places hand it over with the place (NeighboursTrade), and any re-deal
# of the files clears it (_ensure_file_assignment, install_file_assignment, append_soldier_bodies).
# Empty when no explicatio dealt the files.
var _sim_soldier_role: PackedByteArray = PackedByteArray()
# The explicatio drill under way (UnitFormation.ExplicatioDrill; NONE when none is): while it
# runs, every man follows a man he can see (_refresh_explicatio_follow) until he has taken his
# place, and `position` is read from the men (explicatio_grid_position). _explicatio_lane_split
# is where its intervals open (UnitFormation.explicatio_lane_split), _explicatio_stand_file the
# file whose leader holds his ground, _explicatio_stand_point that ground, and
# _explicatio_following 1 for each man, index-aligned with the bodies, who has not yet taken his
# place (_advance_explicatio_drill).
var _explicatio_drill: int = UnitFormation.ExplicatioDrill.NONE
# Whether the drill under way is an explicatio done in reverse, a duplicatio (_begin_duplicatio),
# _duplicatio_returning 1 for each man, index-aligned with the bodies, who went up an interval,
# and _duplicatio_steer this tick's point each man heads for (_refresh_duplicatio_follow).
var _explicatio_reverse: bool = false
# Whether the block is opening out to open order before a drill ordered in close order
# (_begin_opening, CloseOrderDrill.OPEN_FIRST), and the order it opens for (_after_opening): {} when
# none waits.
var _drill_opening: bool = false
var _opening_then: Dictionary = {}
# The drilled widen that waits for the block's ranks to come square (SquaresFirst), as _opening_then
# holds one, with the files the block stood on when it was given ("from"); {} when none waits. On the
# march ("marching", MarchingExplicatio) it waits for the block to form in open order, or holds the files
# whose men wait for their intervals ("shut") with the drill, the opening and the widen after it ("next").
var _widens_when_square: Dictionary = {}
var _duplicatio_returning: PackedByteArray = PackedByteArray()
var _duplicatio_steer: PackedVector2Array = PackedVector2Array()
# This tick's front each man steers by under FACE_ABOUT (follow_front); empty otherwise.
var _duplicatio_fronts: PackedVector2Array = PackedVector2Array()
# How the men who went up march back (DuplicatioMarch.Reading), and whether the countermarch holds
# the men's facings until every man faces the front again (_turn_men_to_their_fronts).
var _duplicatio_march: int = DuplicatioMarch.Reading.WALK
var _duplicatio_facing_owned: bool = false
var _explicatio_lane_split: int = 0
# Whether its wings' intervals open toward the middle (UnitFormation.explicatio_inward).
var _explicatio_inward: bool = false
# Whether it kept its pitch or its ground (UnitFormation.ExplicatioGround), which a duplicatio
# that undoes it keeps too (set_frontage).
var _explicatio_ground: int = UnitFormation.ExplicatioGround.LENGTHEN
# The flank it held (UnitFormation.Anchor), whose file a duplicatio that undoes it stands on.
var _explicatio_held: int = UnitFormation.Anchor.CENTRE
var _explicatio_stand_file: int = -1
var _explicatio_stand_point: Vector2 = Vector2.ZERO
var _explicatio_following: PackedByteArray = PackedByteArray()
# This tick's follow plan of the explicatio under way (_refresh_explicatio_follow): whom each man
# follows, his place and the room he has to step into it, read once a tick from where the men
# stand, and the tick it was read on.
var _explicatio_leaders: PackedInt32Array = PackedInt32Array()
var _explicatio_places: PackedVector2Array = PackedVector2Array()
var _explicatio_rooms: PackedFloat32Array = PackedFloat32Array()
# Each man's dealt place this tick (explicatio_dealt_places), read once by
# _refresh_explicatio_follow: the place the lane rule reads he still has to cross to
# (_explicatio_lane_rooms) and his touch is read along (ExplicatioTouch.read_all). Files
# first it differs from _explicatio_places for a man held in his old file; else the two agree.
var _explicatio_dealt: PackedVector2Array = PackedVector2Array()
# 1 for a man of an old file not yet opened past him, in the files-first reading
# (ExplicatioOpening.hold_unopened): he has not yet seen the man ahead of him in it settle
# (ExplicatioSettled.men) or step out.
var _explicatio_waiting: PackedByteArray = PackedByteArray()
# Who waited as the advance last kept it (_explicatio_waiting of the plan the last battle tick
# read), for readers outside the step (DemoState): empty at the start of a drill and cleared at its
# end, a casualty takes his entry out with him (SoldierMelee.reap), and it rides a snapshot, so a
# reader never reads the plan itself and never writes the sim.
var _explicatio_waited: PackedByteArray = PackedByteArray()
# 1 for a man who has stepped out of his unopened old file in the files-first reading, gone and
# off his leader's line (ExplicatioOpening.hold_unopened): he never waits in it again, as a man who
# has taken his place never follows again. Empty at the start of a drill; a casualty takes his
# entry out with him (SoldierMelee.reap), as it does his following flag.
var _explicatio_released: PackedByteArray = PackedByteArray()
# Where each man stood when the drill began, and where he stood on the last tick, as the men
# behind him saw: the files-first hold reads from them who has gone (Unit._explicatio_seen), and
# every man whether the man he dresses on stands at rest (Unit._explicatio_rest). Kept by each
# advance; empty on a drill's first tick, when nobody has yet seen anybody for a tick. A casualty
# takes his entries out with him (SoldierMelee.reap), and both ride a snapshot.
var _explicatio_start: PackedVector2Array = PackedVector2Array()
var _explicatio_seen_at: PackedVector2Array = PackedVector2Array()
# For each man, where the nearest body of another regiment touching him stood from him on the last
# tick, Vector2.ZERO for none (ExplicatioTouch, kept by the advance): the men behind read him
# held short when it stands along his way (_explicatio_seen). Closes up with a casualty
# (SoldierMelee.reap) and rides a snapshot.
var _explicatio_touched: PackedVector2Array = PackedVector2Array()
# This tick's touches, read for every regiment before any of them moves
# (ExplicatioTouch.read_all) and taken into _explicatio_touched by the advance in the same step.
# Lives only within one Unit.step_all_sim_soldiers call, so no snapshot carries it.
var _explicatio_touch_now: PackedVector2Array = PackedVector2Array()
# 1 for each man who has settled and passed the word back to the man behind him
# (ExplicatioSettled.men), files first: a man on his place settles once he has the word from the
# man he dresses on, passed a tick before, so the word goes back man by man, the sim's inference.
# It is read twice: to settle, a man reads the word of the man he dresses on by the deal
# (ExplicatioSettled.men); to go, a man waiting in his file reads the word of the man ahead of him
# in it, the nearest by the bodies (ExplicatioOpening.hold_unopened), who for a half-file
# hemilochites or an alternate-rank man of the file that stays is not the man he dresses on.
# Closes up with a casualty (SoldierMelee.reap) and rides a snapshot.
var _explicatio_word_passed: PackedByteArray = PackedByteArray()
# When the files open, against when the men step in (ExplicatioOpening.Reading).
var _explicatio_opening: int = ExplicatioOpening.Reading.TOGETHER
# This tick's _explicatio_released and _explicatio_word_passed as read with the plan
# (_refresh_explicatio_follow), kept into them by the advance alone, once a battle tick: a cache
# like _explicatio_waiting, cleared with it, so no snapshot carries them.
var _explicatio_released_now: PackedByteArray = PackedByteArray()
var _explicatio_word_now: PackedByteArray = PackedByteArray()
# The file whose leader the men dress on by this tick's plan and the ground he holds: those kept in
# _explicatio_stand_file and _explicatio_stand_point, or a new guide's when that leader has fallen
# (_read_explicatio_guide). Kept into them by the advance alone, like the two above.
var _explicatio_guide_file: int = -1
var _explicatio_guide_point: Vector2 = Vector2.ZERO
var _explicatio_follow_frame: int = -1
var _explicatio_follow_count: int = -1

# Persistent per-soldier SQUARE slot assignment, index-aligned with _sim_soldier_pos:
# _sim_soldier_square_slot[i] is the index, within the square grid UnitFormation.block_slots
# lays out, of the cell soldier i occupies. Empty (and unread) for every other formation,
# which keeps its own layout. Paired from where the men ACTUALLY stand
# (UnitFormation.pair_slots_rear_rank_first) only on a deliberate reshape -- forming the
# square, or its file count changing -- and otherwise closed up over a casualty from the cells
# alone (close_up_square_slots, and _ensure_square_slot_assignment for a regiment-path loss or
# a gain), so the slot targets a squared block steers onto never churn tick to tick while it
# takes losses: one loss moves only the fallen man's file and the back of the block, and a
# volley can deal the survivors again by lateral file from the cells they held.
var _sim_soldier_square_slot: PackedInt32Array = PackedInt32Array()
# The file count _sim_soldier_square_slot was last paired against; a mismatch against the
# current formation_files(count) means the grid has genuinely reshaped and the pairing
# should be recomputed from the live bodies. -1 = never paired, or invalidated by a
# formation change (see set_formation) -- either way the next query pairs fresh.
var _square_slot_files: int = -1

# Persistent per-soldier ROW-MAJOR slot assignment, index-aligned with _sim_soldier_pos:
# _sim_soldier_row_slot[i] is the cell, within the wide-line grid UnitFormation.slots lays
# out, that soldier i occupies. EMPTY, the state until one of the events below, means the
# historical identity layout (soldier i takes cell i) -- unlike the square and file-major
# assignments, this one is not built up front, because an unbroken block's index order
# already places every man.
#
# It is populated by four events, each of which would otherwise send men through the block:
# - a HOLD-GROUND reform's depth reflection, which would otherwise relabel the entire block
#   and march every man through the oncoming half to reach a slot another man is vacating in
#   the same tick. The pairing that cancels it (UnitFormation.depth_reflection_pairing) is
#   exact integer arithmetic over the grid, so it needs no live-body read and no proximity
#   search -- it is deterministic, replay-safe, and correct before the bodies seed;
# - a quarter-turn fold's re-square (_pair_after_quarter_fold);
# - a change of the grid's file count (a resize, an explicatio/duplicatio, the automatic
#   ranks-closed narrowing -- see _ensure_row_slot_assignment), where cell i's column moves
#   with the file count, so the identity layout would walk a third of the block across its
#   own centreline;
# - a casualty (close_up_row_slots), which holds the identity layout first if nothing else did.
# The quarter fold and the file-count change are dealt from where the men stand
# (UnitFormation.pair_slots_by_lateral_file, and for a file-count change
# UnitFormation.pair_slots_rear_rank_first).
#
# A casualty closes the pairing up over the dead man's cell (UnitFormation.
# close_up_slot_assignment): the men behind him in his file step up and the rear rank fills the
# back of that file, as drilled men close up, where the identity layout's index order would send
# every man behind him one cell on and a rank's first man to the far end of the rank ahead.
# SoldierMelee.reap() closes it up over the man it names; a regiment-path casualty, which never
# says who died, is closed up over the tail men the body layer trims (see
# _ensure_row_slot_assignment). An absorb that adds men gives them the tail cells.
var _sim_soldier_row_slot: PackedInt32Array = PackedInt32Array()
# The file count _sim_soldier_row_slot was paired against. A mismatch against the current
# formation_files(count) means the grid has genuinely reshaped, so the cells the pairing names
# no longer mean what they did: it is never reinterpreted against a different grid.
# -1 = no pairing held, which is the ordinary state.
var _row_slot_files: int = -1
# The file count the row-major layout was last laid out at, whichever layout that was (the
# identity grid or a held pairing). The identity layout holds no pairing, so this is what
# tells _ensure_row_slot_assignment that a block which never paired has changed its file
# count. -1 = never laid out yet, so the first layout is the identity grid the bodies seed from.
var _row_layout_files: int = -1

# Per-soldier facing (the drill-maneuver foundation), index-aligned with
# _sim_soldier_pos. By default every body faces the unit heading (kept synced each
# tick in SoldierBodies.step). A per-soldier maneuver -- about-face (conversio),
# the quarter-turn -- takes ownership via set_all_soldier_facing/set_soldier_facing
# (which raise the _per_soldier_facing flag); the bodies then keep their own
# facings until release_soldier_facing() hands control back to the unit heading.
var _sim_soldier_facing: PackedVector2Array = PackedVector2Array()
# How each man's body is turned, index-aligned with _sim_soldier_facing: it comes round to the way he is to
# face at his own pace (BodyTurn).
var _sim_body_facing: PackedVector2Array = PackedVector2Array()
# While true, _sim_soldier_facing is owned by a maneuver and NOT re-synced to the
# unit heading each tick. False = bodies track unit.facing (the default).
var _per_soldier_facing: bool = false
# The in-place drill turns (about-face / quarter-turn, and a rear move's about-face phase)
# and the wheel keep their in-progress state ON current_order (turn_target /
# turn_start_facing / pivot -- see Order.gd and is_order_turning / is_wheeling), not in
# parallel Unit fields. SoldierBodies.step drops the arrival term while a maneuver runs
# (is_maneuver_turning) so bodies don't drift to intermediate slot positions; on completion
# or an interrupt _settle_order_turn folds however far the turn got into _formation_angle,
# so every soldier holds its OWN world position and facing is the only thing that changes
# (a true drill turn, not an index-swap relabel). A wheel is NOT an in-place turn -- one
# flank file stays fixed while the whole block swings about it like a door on a hinge, so
# `position` slides along an arc as `facing` rotates and the men ride the rigid rotation;
# an interrupted wheel just stops where it is (a partial swing is a valid formation state).
# Non-zero while a unit is turning in place to bring its front to bear on an enemy it is
# engaging (an attack order or auto-engage that arrives ~>75° off the current fronting). The
# target facing (toward the enemy); unit.facing rotates toward it each tick with the arrival
# frozen, exactly like the drill turns, so the men hold their ground and the block does not
# collapse-and-re-expand. The start heading is kept so _formation_angle absorbs however far it
# turned when the turn finishes (or is interrupted), leaving the men where they stood — the
# unit then fights with the fronting it now presents. Unlike the drill turns this runs WHILE
# FIGHTING (a re-face for action, not an idle maneuver); a fresh combat re-face is throttled so
# it does not re-arm every tick.
var _engage_turn_target: Vector2 = Vector2.ZERO
# The front a block that keeps its ground stood on when its men turned to a foe, ZERO for none, and for
# how many seconds since it has stood with no foe to keep it turned (FacesFront).
var _own_front: Vector2 = Vector2.ZERO
var _front_wait: float = 0.0
# How long its officer waits before he has it face front again. The sim's own figure.
@export var front_again_after: float = 3.0
var _engage_turn_start_facing: Vector2 = Vector2.ZERO
# The file count the unit presented just BEFORE the turn was armed, and the enemy it is
# turning to face -- captured once at arm time so the settle step can reshape the frontage
# per engage_reshape_mode without either value drifting mid-turn (the enemy may itself be
# maneuvering, and the unit's own live frontage changes the instant the turn starts folding
# into _formation_angle). The enemy ref is not re-validated here; _settle_engage_turn checks
# is_instance_valid/State.DEAD itself before reading it, same as every other target_enemy use.
var _engage_turn_old_files: int = 0
var _engage_turn_enemy: Unit = null
# Beyond this heading offset (radians) an engage/attack re-face turns in place gradually
# instead of snapping. Below it a small correction snaps, keeping close-quarters combat
# responsive; only a large swing (roughly a quarter-turn or more) turns the men in place.
const ENGAGE_TURN_THRESHOLD: float = deg_to_rad(75.0)
# The unit strikes once its front is within this offset of the enemy — a turn-in-place brings
# the line to bear before it fights, but it need not be dead-on. Slightly under a flank
# boundary so a re-faced unit lands frontal blows.
const ENGAGE_TURN_FIGHT_TOLERANCE: float = deg_to_rad(50.0)
# The largest re-face (rad) a cavalry block in enemy contact still snaps onto its enemy in one
# tick (_wheel_combat_reface); a larger one, up to ENGAGE_TURN_THRESHOLD, wheels the heading and
# grid together at bounded_turn_rate. The bearing from a block pressed in a melee to its enemy
# wanders a degree or two every tick as the men jostle. Wheeling those corrections too held a
# deep troop's heading several degrees off where the snaps put it for the whole melee, which
# changed the press it made and where its enemy went, while the re-faces the wheel is for turn
# tens of degrees in a few ticks. A snap this size moves a corner slot 500 wu from the anchor
# by about 26 wu. The same wander is the band a wheel's offset must move past before the wheel
# counts as falling behind, or as catching up again (_wheel_combat_reface). Default for
# combat_reface_snap_turn.
const COMBAT_REFACE_SNAP_TURN: float = deg_to_rad(3.0)
var combat_reface_snap_turn: float = COMBAT_REFACE_SNAP_TURN
# The bounded wheel's state between ticks (_wheel_combat_reface): the rate (rad/s, signed) it
# turned the heading at, the physics tick it last ran on, the uid of the enemy it ran onto and
# the world bearing (rad) it ran toward, the heading's offset (rad) from that enemy after last
# tick's turn, whether the wheel is falling behind, and the offset the fallen-behind band is
# judged from: the nearest the wheel has come while it is keeping up, or the furthest behind
# it has fallen while it is falling behind. A wheel that did not run on the tick before onto
# the same enemy, or onto one close beside it (_combat_wheel_running), starts again from rest.
# The snapshot saves the tick as how many ticks ago it was, since the physics frame counter
# does not rewind on a replay seek.
var _combat_wheel_rate: float = 0.0
var _combat_wheel_tick: int = -2
var _combat_wheel_offset: float = 0.0
var _combat_wheel_last_offset: float = 0.0
var _combat_wheel_behind: bool = false
var _combat_wheel_enemy_uid: int = -1
var _combat_wheel_bearing: float = 0.0
# Beyond this heading offset (radians) an instant facing snap (_face_dir) folds the jump into
# _formation_angle instead of leaving soldier_world_slots' facing-relative grid to swap every
# slot to the new side of the block. Below it _face_dir leaves the change unfolded, so the
# grid turns with the heading; a march's small travel-direction correction therefore goes
# through _reface, which out of contact holds the grid back as _grid_lag
# and turns it after the heading at a bounded rate, folding the lag in once it passes this same
# threshold.
# Same threshold as ENGAGE_TURN_THRESHOLD (roughly a quarter-turn or more): past that angle
# the slot swap is large enough to read as the formation collapsing and re-expanding.
const FACING_SNAP_ABSORB_THRESHOLD: float = ENGAGE_TURN_THRESHOLD

# A rear-sector move order parks its march destination and its reform choice on the Order
# itself (target_pos / reform -- has_move_target stays false during the turn so _think's
# march path doesn't pre-empt it), and _finish_order_turn commits them when the about-face
# completes. _reform_on_arrival carries the hasty variant's deferred reform through the
# march; cleared by a fresh order, an interrupt, or a rout. (The hold itself -- reform_timer/
# reform_until_settled/reform_settle_eps -- lives on the REFORM leaf order Slice 1 installs;
# see Order.gd's "REFORM leaf state" and _reform_holding()/_commit_pending_reform() below.)
var _reform_on_arrival: bool = false

## Stable, globally-unique id for soldier `index` in this regiment. Pure — a
## function of the regiment uid and the index — so it survives across ticks and
## reproduces exactly on replay. Keys off `uid`, not `get_instance_id()`, for the
## same reason `_separate()` does: instance ids differ between a run and its replay.
func soldier_id(index: int) -> int:
	return uid * SOLDIER_ID_STRIDE + index


## World-space formation slots for `count` soldiers: the local formation grid
## (front rank toward the unit's facing) rotated by the facing and offset to the
## regiment position. Deterministic in (count, position, facing) given the unit's own
## current file-assignment state — reproduces exactly on replay and is unit-testable —
## but is not side-effect-free: when _effective_file_major_reform() resolves true, this
## lazily rebuilds _sim_soldier_file the first time it goes out of sync with (count, files)
## (see formation_slots -> _ensure_file_assignment), an idempotent cache fill rather than a
## per-call recomputation, so repeated calls this tick with the same (count, files) are
## true no-ops. Reuses the render's slot grid and facing convention, minus the
## cosmetic jitter, so the sim layer stays exactly reproducible.
##
## Single-use handoff from SoldierBodies.step() to SoldierBodies.couple() within the same
## physics tick: step() already computes soldier_world_slots(soldiers) to steer bodies onto
## their targets, and couple() needs the IDENTICAL slot geometry moments later in the same
## tick (couple_all_sim_soldiers only starts once step_all_sim_soldiers has finished for
## every unit, so nothing in between can change this unit's position/facing/formation
## state) to compute its own slot centroid. Without this, both calls independently redo the
## same O(soldiers) computation every tick for every unit; the file-major path's own per-call
## cost (file_major_block_slots does an extra pass over what the historical single-pass
## block_slots did in one) made that pre-existing redundancy expensive enough to show up as
## a measured benchmark regression. Cleared immediately after either function reads it, so
## a stale value from an earlier tick can never be mistaken for this tick's -- and even
## without the clear, step() always runs before couple() every tick that processes this
## unit at all (the two are separate full loops over every unit, never interleaved), so a
## read can only ever see this tick's own fresh value or none.
var _step_slots_for_couple: PackedVector2Array = PackedVector2Array()
var _step_slots_for_couple_valid: bool = false

## The REAL positions of the `count` live soldiers nearest `local_point` (parent-local,
## same frame as `position` -- see _sim_soldier_pos's own doc comment), or an empty array
## when the soldier layer has no bodies. Actual body positions, never an averaged point or
## a synthetic scatter -- when a caller doesn't know exactly which soldiers died (the
## regiment-formula path), these stand in as honest positions for "roughly where these men
## actually are," biased toward whatever `local_point` represents (typically the attacker)
## rather than the whole regiment, which can be spread far from the point of interest (a
## still-forming battle line with rear ranks not yet engaged, knockback carrying some
## bodies away from the rest).
func live_soldiers_near(local_point: Vector2, count: int) -> PackedVector2Array:
	if _sim_soldier_pos.is_empty() or count <= 0:
		return PackedVector2Array()
	var indices: Array = range(_sim_soldier_pos.size())
	indices.sort_custom(func(a, b):
		return _sim_soldier_pos[a].distance_squared_to(local_point) \
			< _sim_soldier_pos[b].distance_squared_to(local_point))
	var n: int = mini(count, indices.size())
	var out := PackedVector2Array()
	for i in range(n):
		out.push_back(_sim_soldier_pos[indices[i]])
	return out


## Every man's slot in world space. `apply_relief_corridor` as formation_slots: false keeps the
## grid's own shape, reading no relief partner.
func soldier_world_slots(count: int, apply_relief_corridor: bool = true) -> PackedVector2Array:
	var out := PackedVector2Array()
	var slots := formation_slots(count, apply_relief_corridor)
	# _formation_angle lets a quarter-turn rotate every soldier's facing without moving the
	# grid: it cancels the heading rotation here, so the slots (and the men) stay put.
	var ang: float = facing.angle() + PI * 0.5 + grid_fold()
	for i in range(slots.size()):
		var slot: Vector2 = slots[i]
		if _formation_mirror_x:
			# A countermarch reform: negate the local file (x) coordinate before rotating by
			# the CURRENT ang, instead of just rotating the raw slot. A plain rotation by ang
			# is a point reflection of the pre-reform grid (it swaps a soldier to the opposite
			# flank -- see the _formation_mirror_x field doc); negating x first turns that into
			# a depth-only reflection, so a body keeps its own flank and only trades its rank
			# (front <-> rear) -- a real countermarch, not a mirror-image swap.
			slot.x = -slot.x
		out.push_back(position + slot.rotated(ang))
	return out


## The file count (frontage) UNDER THE CURRENT formation_mode, for `count` soldiers.
## Either square variant (in_square(): SQUARE/orbis or SCHILTRON) lays out its own square
## grid (UnitFormation.square_files, files ~= ranks), not the wide-line frontage every
## other formation uses (UnitFormation.frontage). This is the SINGLE source of truth for
## "how many files is the live grid" -- formation_slots, soldier_world_facings, AND the
## combat geometry that reasons about ranks (_front_depth, engaged_soldier_indices) all key
## off this, so a squared unit's front-rank/engaged-soldier math always agrees with the
## grid its soldiers are actually standing on, instead of the render reading one file count
## and combat reading another. Pure -- a function of (count, formation_mode, the unit's
## frontage inputs).
func formation_files(count: int) -> int:
	if in_square():
		return UnitFormation.square_files(count)
	return UnitFormation.frontage(self)


## Resolves file_major_reform_mode to a plain file-major/row-major choice.
## Cavalry is structureless under the Phase 3 interim model (no line-infantry files), so it
## always reflows row-major as a cohesive block without persistent file identity.
## FILE_MAJOR/ROW_MAJOR pass straight through; AUTO defers to this unit's own `disciplined`
## flag (see file_major_reform_mode's own doc comment for why AUTO ties to `disciplined` and
## not `training`) -- a disciplined regiment reflows file-major, an undisciplined one
## reflows row-major. Pure -- a function of (is_cavalry, file_major_reform_mode, disciplined) -- so
## formation_slots below stays deterministic and replay-safe.
func _effective_file_major_reform() -> bool:
	if is_cavalry:
		return false
	match file_major_reform_mode:
		ReformMode.FILE_MAJOR:
			return true
		ReformMode.ROW_MAJOR:
			return false
		_:   # ReformMode.AUTO
			return disciplined


## Local-space slot layout for `count` soldiers under the CURRENT formation_mode. Either
## square variant lays out a real square grid (UnitFormation.square_slots -- files ~=
## ranks, bbox aspect ~1) instead of the wide line frontage, so the block's actual
## footprint -- and everything sized off it (soldier_world_slots, the render
## extent/shadow) -- reads as a square, not just a combat-multiplier flag. A square/
## schiltron NEVER uses the file-major layout: formation_files() recomputes its file count
## continuously as casualties shrink the live count, so there is no stable "file" to
## preserve -- the hollow-square perimeter already has its own live-position staleness fix
## (UnitFormation.live_perimeter_indices). What it DOES keep is a per-soldier pairing onto
## that square grid (_sim_soldier_square_slot -- see _ensure_square_slot_assignment): the
## square's file count differs from the line's, so handing soldier i cell i sends the men
## walking past each other to cells they were never near. The grid itself is unchanged;
## only WHICH man stands on which of its cells is decided by proximity instead of by array
## order. Otherwise, _effective_file_major_reform() true
## gives each soldier a persistent file assignment (_sim_soldier_file, rebuilt only on a
## genuine reflow -- see _ensure_file_assignment) laid out by
## UnitFormation.file_major_block_slots, so a casualty only shortens its OWN file's rear.
## False keeps the wide-line grid (UnitFormation.slots), which recomputes fresh from the
## live count every tick (row-major), cascading survivors across the whole block on any
## casualty -- SHIELD_WALL/TESTUDO already pack tighter via spacing_scale (set in
## set_formation) regardless of which of the two casualty-reflow layouts applies. Pure --
## a function of (count, formation_mode, file_major_reform_mode, disciplined, spacing_scale,
## the unit's frontage inputs, and -- for the square and file-major branches -- the unit's
## own assignment state) -- so it stays deterministic and replay-safe like the callers below.
##
## `apply_relief_corridor` defaults true so a live relief partner can open a centre
## lane in the ranks the partner is passing through -- and only when this block's
## derived file clearance is already positive: a 0.45 m (or 1 m cavalry) locked
## interval keeps files packed. Pass false when measuring the block's BASE footprint
## (soldier_block_extent / half_extents): those helpers feed the corridor's own
## spread-strength distance gate and the rank-overlap window, and calling
## formation_slots(true) from there would recurse forever through
## _relief_corridor_spread_strength / soldier_block_half_extents -> formation_slots.
##
## `apply_drill_places` false leaves out the places of a drill under way (_apply_explicatio_places)
## and of files fallen back behind the others (FallBackLanes), for the plain grid under them, such
## as the footprint a demo dump measures.
func formation_slots(count: int, apply_relief_corridor: bool = true,
		apply_drill_places: bool = true) -> PackedVector2Array:
	_formation_slots_call_count += 1   # test-only instrumentation; see its own doc comment
	if in_square():
		var square_file_count: int = formation_files(count)
		var square_grid: PackedVector2Array = UnitFormation.block_slots(
				count, square_file_count, file_pitch_wu())
		_ensure_square_slot_assignment(count, square_file_count, square_grid)
		return UnitFormation.permute_slots(square_grid, _sim_soldier_square_slot)
	var slots: PackedVector2Array
	if _effective_file_major_reform():
		var files: int = formation_files(count)
		_ensure_file_assignment(count, files)
		var out := UnitFormation.file_major_block_slots(
				_sim_soldier_file, files, file_pitch_wu(), rank_pitch_wu(), _sim_soldier_rank)
		slots = UnitFormation.apply_frontage_anchor_offset(out, frontage_anchor_offset)
		if apply_drill_places:
			slots = FallBackLanes.places(self, _apply_explicatio_places(slots, count))
	else:
		var row_files: int = formation_files(count)
		var row_grid: PackedVector2Array = UnitFormation.slots(self, count)
		# A held pairing (a hold-ground reflection, a quarter-fold re-square, or a file-count
		# change dealt from the live bodies) places the men; with none held (the ordinary case)
		# this is the historical identity layout, cell i for soldier i. The file-count guard
		# drops a pairing whose grid has since reshaped rather than reinterpreting its cell ids
		# against a frontage they were never computed for.
		_ensure_row_slot_assignment(count, row_files, row_grid)
		if _sim_soldier_row_slot.size() == count and _row_slot_files == row_files:
			slots = UnitFormation.permute_slots(row_grid, _sim_soldier_row_slot)
		else:
			slots = UnitFormation.permute_slots(row_grid, _fallback_assignment(count, row_files))
	if apply_relief_corridor:
		return _apply_relief_corridor_to_slots(slots)
	return slots


## Rebuild the persistent per-soldier file-major assignment (_sim_soldier_file) FRESH
## whenever it is out of sync with the current live `count`/`files`: either the array size
## doesn't match `count` (the first-ever call, or a count jump from something other than an
## ordinary casualty -- e.g. a unit merge) or `files` has changed (a deliberate reshape --
## set_frontage, explicatio/duplicatio, the automatic ranks-closed narrowing -- which SHOULD
## reflow every soldier's file assignment, since those are intentional reform events, not
## passive casualty gap-filling). An ordinary casualty never triggers a rebuild here:
## SoldierMelee.reap() already trims _sim_soldier_file at the dead soldier's own index,
## exactly like every other per-soldier array, so `count` and _sim_soldier_file.size() stay
## in sync through it and each survivor keeps its own file id.
##
## The block's SHAPE comes from UnitFormation.file_capacities: full ranks first (every file
## gets one soldier per rank), then -- if `count` isn't an exact multiple of `files` -- the
## partial last rank on a CENTRED span of files (the same "(full - partial)/2" centring
## UnitFormation.block_slots already uses for its own partial rear rank), not raw file index
## order. Without this, a plain `i % files` divide piles the leftover onto whichever files
## happen to land first in the row-major count, always the SAME edge of the block -- so a
## fresh, zero-casualty spawn would read as lopsided (one flank permanently a rank deeper)
## for any unit whose headcount isn't a clean multiple of its file count, i.e. almost every
## unit in the game.
##
## WHICH man fills which of those files is then decided by LATERAL PROXIMITY
## (UnitFormation.deal_file_ids_by_lateral_order) from where the men actually stand: the
## leftmost men take the leftmost file, and so on across the block. Dealing the same
## capacities in raw array order instead sends a man to whatever file his array index names,
## which on a frontage change is nowhere near him -- measured over a 140-man duplicatio and a
## 60-man drag-resize, the men covered roughly 1.5x the ground the same reshape needs, with
## between a fifth and half the block crossing its own centreline to get there. The shape is
## untouched either way; only the labelling differs.
##
## A FILE_GROUP block is dealt the same way. Re-forming its files from the ids it held kept
## every retained man in his file, but the new grid re-centres under him anyway, so he still
## stepped half a file pitch, and the men of the folded or peeled files went to whichever
## file had room, often on the far flank. On bare blocks at an 18 wu file and rank pitch,
## 46 men going from 10 files to 9 sent one 165.5 wu across the block, against 12.7 wu
## dealt from the bodies, and 80 men going from 5 files to 4 sent the folded file's front
## man 259.8 wu to the opposite rear corner, against 37.1 wu.
##
## WHERE IN his file each man stands is settled the same way, front to back by live depth
## (UnitFormation.deal_ranks_by_depth into _sim_soldier_rank). A file's depth order would
## otherwise be the array-index order of whoever the deal happened to send there, which
## swaps neighbouring men's depths for almost no extra distance -- but they walk through
## each other to trade places, and that is most of what remains on the route metrics once
## the file half is right.
##
## The two together still split an old file front from rear between two new ones, whose men then
## meet. UncrossedDeal exchanges such places until no two men have places the other way about from
## where the two stand: here and at once, or over the next ticks for a block of more than
## DealUnderWay.MOST_MEN, whose men stand fast meanwhile.
##
## Falls back to the index-order fill (UnitFormation.file_ids_in_index_order) when there are
## no live bodies to deal against -- a fresh spawn or a tier promotion builds the bodies FROM
## these slots, so nobody has a prior position to stay near, which makes index order the
## correct answer there rather than a degraded one. The rank array is cleared with it, since
## an index-order fill already lays each file out front to back in array order.
##
## Idempotent and side-effect-free once in sync -- safe to call from every formation_slots()
## query in a tick, not just the first.
##
## Returns true when this call dealt the files and ranks from the live bodies (a reshape with
## bodies to read), so the ranks already follow where the men stand.
func _ensure_file_assignment(count: int, files: int) -> bool:
	if _sim_soldier_file.size() == count and _file_assignment_files == files:
		return false
	var capacities: PackedInt32Array = UnitFormation.file_capacities(count, files)
	# Only a genuine RESHAPE -- the file count itself changing -- re-chooses which man stands
	# where. The other way into this function is a size mismatch with the frontage unchanged
	# (the first assignment, a merge, or a regiment-path casualty that dropped `soldiers`
	# without splicing the per-soldier arrays), and that keeps the historical index-order
	# fill. Dealing THOSE from live bodies would re-read every man's file off positions that
	# contact impulses are shoving around, on the tick of every casualty, for the whole of a
	# melee -- the target-slot churn this sim has been bitten by before, and it measurably
	# worsens the residual melee-lock swirl.
	var reshaped: bool = _file_assignment_files != files
	if reshaped:
		keep_guide_file = -1   # the files are new, so the guide is the new right-hand file's leader
		guide_awaits_right = false
	var live := _slot_frame_positions(count) if reshaped else PackedVector2Array()
	var dealt: bool = false
	_sim_soldier_role = PackedByteArray()   # the roles belonged to the files an explicatio dealt
	FilesLostPlaces.lose(self)   # and so did the places of any that had fallen back
	if live.is_empty():
		_sim_soldier_file = UnitFormation.file_ids_in_index_order(capacities)
		_sim_soldier_rank = PackedInt32Array()   # array order IS the depth order here
		if _fallback_mirror_x:
			# The baked mirror's lateral reflection, reapplied to the fresh fill: reversing the
			# file ids keeps each file's men in the same array order, so their depths stand.
			for i in range(_sim_soldier_file.size()):
				_sim_soldier_file[i] = files - 1 - _sim_soldier_file[i]
	else:
		_sim_soldier_file = UnitFormation.deal_file_ids_by_lateral_order(live, capacities)
		_sim_soldier_rank = UnitFormation.deal_ranks_by_depth(live, _sim_soldier_file)
		dealt = true
	note_file_assignment_changed()
	if dealt:
		DealUnderWay.begin(self, live)
	# _slot_frame_positions returns nothing unless the body layer holds at least `count`
	# entries, so a reshape can find FEWER bodies than live soldiers -- `count` having run
	# ahead of the bodies, as a reinforcement does before SoldierBodies.step resizes them to
	# match. The index-order fill it falls back on is a placeholder for that tick, not an
	# answer, so the file count stays invalid and the next query deals again; committing it
	# would satisfy this function's own early-out forever after and freeze the placeholder.
	# With NO bodies at all -- a fresh spawn, a far-tier unit -- the index-order fill IS the
	# answer, because the bodies are built FROM these slots, so there is nothing to wait for
	# and it commits like any other. That is the whole job of the _sim_soldier_pos test below:
	# it separates 'too few bodies to deal from' from 'no bodies by design'.
	var placeholder: bool = reshaped and live.is_empty() and not _sim_soldier_pos.is_empty()
	_file_assignment_files = -1 if placeholder else files
	return dealt


## The live soldier bodies expressed in the SLOT GRID's own local frame -- the exact inverse
## of the mirror-then-rotate mapping soldier_world_slots applies on the way out, so a
## position here is directly comparable against a formation_slots()/block_slots() offset.
## The _formation_angle term inside soldier_block_world_angle() is not optional: a completed
## about-face folds it to +/-PI and a quarter-turn to +/-PI/2, which is exactly when a
## de-rotation into the wrong frame would be furthest off.
##
## Returns an EMPTY array only when the body layer holds FEWER than `count` soldiers -- a
## far-tier unit with no bodies, or a not-yet-seeded spawn -- which callers read as "there
## is nothing here to compare against".
##
## MORE bodies than `count` is normal rather than a fault, and is read from the first `count`
## entries instead of being discarded. A casualty taken through the regiment path
## (UnitCombat.take_casualties) drops `soldiers` WITHOUT splicing the per-soldier arrays, and
## SoldierBodies.step queries the slots before it resizes those arrays to match. Since resize()
## trims at the tail, the leading `count` bodies are exactly the survivors, still index-aligned
## -- so they are the right thing to pair against. Treating that window as "no data" instead
## silently reverted a settled square to the index-order layout on its first melee strike.
func _slot_frame_positions(count: int) -> PackedVector2Array:
	if count <= 0 or _sim_soldier_pos.size() < count:
		return PackedVector2Array()
	return to_slot_frame(_sim_soldier_pos.slice(0, count))


## `points` (parent-local, like _sim_soldier_pos) expressed in THIS unit's slot-grid frame --
## the transform _slot_frame_positions applies to its own bodies, exposed so another
## regiment's men can be dealt onto this grid (a reinforcement insertion reads the reserve's
## lateral order in the host's frame). Pure; the mirror and rotation are this unit's own.
func to_slot_frame(points: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	var ang: float = soldier_block_world_angle()
	out.resize(points.size())
	for i in range(points.size()):
		var local: Vector2 = (points[i] - position).rotated(-ang)
		if _formation_mirror_x:
			local.x = -local.x
		out[i] = local
	return out


## Append `other`'s per-soldier body arrays onto this unit's, index-aligned with
## _sim_soldier_pos, for a reinforcement insertion. Both regiments' bodies live in the
## shared parent's frame, so positions concatenate without a transform. This is
## SoldierMelee.reap in reverse: reap removes one index from each array, this appends
## `other`'s entries at the tail. The file/rank ids are NOT carried -- the caller installs
## the interleaved assignment (install_file_assignment) -- and the render-only progress
## arrays resize lazily on the next draw, as they do after a reap.
func append_soldier_bodies(other: Unit) -> void:
	_sim_attack_cd.resize(_sim_soldier_pos.size())
	_sim_attack_cd.append_array(other._sim_attack_cd)
	_sim_soldier_pos.append_array(other._sim_soldier_pos)
	_sim_body_vel.append_array(other._sim_body_vel)
	_sim_steer.append_array(other._sim_steer)
	_sim_soldier_hp.append_array(other._sim_soldier_hp)
	_sim_prone.append_array(other._sim_prone)
	_sim_soldier_stamina.append_array(other._sim_soldier_stamina)
	_sim_soldier_broken.append_array(other._sim_soldier_broken)
	_sim_soldier_weapon_id.append_array(other._sim_soldier_weapon_id)
	_sim_soldier_shield_id.append_array(other._sim_soldier_shield_id)
	_sim_soldier_shield_hold_angle.append_array(other._sim_soldier_shield_hold_angle)
	BodyTurn.join(self)
	BodyTurn.join(other)
	_sim_soldier_facing.append_array(other._sim_soldier_facing)
	_sim_body_facing.append_array(other._sim_body_facing)
	# The insertion re-deals the files, so no man leads a column an explicatio dealt; an
	# explicatio under way then ends (_advance_explicatio_drill).
	_sim_soldier_role = PackedByteArray()
	# Nor has any man felt a comrade beside him in the new order, nor a force on him, nor read his way
	# to a place in it: the next step and push-back fill those in (PushBackFelt), and till then nobody
	# changes places, and no arrival is read at all, since MarchHeld._come_up finds the force on the
	# men no longer one to a man and reads nothing. Men taken off the count before the join leave
	# those readings as long as the men again, so their size cannot tell the old men's from none.
	_sim_felt = []
	_sim_compression = PackedFloat32Array()
	_sim_to_place = PackedVector2Array()


## Install an explicit file-major assignment -- `file_ids` and `ranks` index-aligned with the
## bodies, over `files` files -- together with the frontage that matches it. Writing
## _file_assignment_files alongside the ids is what stops _ensure_file_assignment from
## re-dealing the files by lateral order on the next slot query (a frontage change is exactly
## the event that triggers that re-deal), so an interleave survives; set_frontage cannot do
## this, which is why an insertion needs its own setter. Stamps the reshape tick as
## set_frontage does, so the unit reports FILE_DOUBLE_WIDEN on the commit tick. A flank
## held by a prior anchored widen stays held: the standing offset is kept and the width
## delta is added the way enqueue_frontage accumulates it, with the held side read off the
## offset's sign (an anchored widen only ever shifts the grid away from its held flank).
## `old_files` is the frontage the change is measured against; the default reads the
## current one, and a caller that has already pooled strength (which can move the automatic
## frontage) passes the value it read beforehand so the reshape is still stamped.
func install_file_assignment(file_ids: PackedInt32Array, ranks: PackedInt32Array, files: int,
		old_files: int = -1) -> void:
	if old_files < 0:
		old_files = UnitFormation.frontage(self)
	FilesFallBack.forget(self)
	clear_couple_transit()   # a fresh file assignment re-deals every slot (see set_formation)
	_sim_soldier_role = PackedByteArray()   # the roles belonged to the files an explicatio dealt
	_sim_soldier_file = file_ids
	_sim_soldier_rank = ranks
	note_file_assignment_changed(DealUnderWay.Then.OVER)
	frontage_override = clampi(files, 1, maxi(1, max_soldiers))
	_file_assignment_files = frontage_override
	if frontage_anchor_offset != 0.0:
		var held: int = UnitFormation.Anchor.RIGHT if frontage_anchor_offset < 0.0 \
				else UnitFormation.Anchor.LEFT
		frontage_anchor_offset += UnitFormation.anchor_shift(old_files, frontage_override,
				file_pitch_wu(), held)
	if frontage_override != old_files:
		_last_reshape_tick = Engine.get_physics_frames()
		_last_reshape_widened = frontage_override > old_files
		_apply_moving_reshape_penalty()
		_arm_standoff_settle_window(_reshape_timeout(old_files))


## Rebuild the square slot pairing (_sim_soldier_square_slot) whenever it is out of sync
## with the current (count, files): the first query after the square forms, a file-count
## change (the live count crossing a perfect-square boundary), or a count jump from
## something other than an ordinary casualty (a merge, a tier promotion). `slots` is the
## caller's already-computed block_slots grid, passed in rather than recomputed, so a tick's
## repeated formation_slots/soldier_world_facings queries stay cheap.
##
## Pairs by proximity from where the men actually stand, the short rear rank dealt on its own
## (UnitFormation.pair_slots_rear_rank_first, as for a row-major block: its cells are centred, so
## dealt with the left-hand files they send men already on their places round in a ring of
## swaps), whenever the body layer is available, and falls back to the identity pairing -- the
## historical index-order layout -- when it is not. Identity is the CORRECT answer there, not a
## degraded one: a fresh spawn and a tier promotion both build the bodies FROM these slots, so
## nobody has a prior position to stay near.
##
## A per-soldier casualty deliberately does NOT land here: SoldierMelee.reap() closes the
## pairing up over the men it removes (close_up_square_slots), keeping the array size and
## `count` in sync. A headcount change at the file count the pairing was dealt for is worked
## out from the cells too, as the row-major pairing's is (_ensure_row_slot_assignment): a
## regiment-path casualty (UnitCombat.take_casualties) leaves `count` smaller than the pairing,
## and the body layer trims its tail, so the pairing closes up over the tail men; a gain (an
## absorb or a merge appends men at the tail) gives the newcomers the tail cells. Either way the
## men already held keep their cells, rather than the whole block being dealt again from wherever a
## press has pushed it.
## Only a file-count change, or a pairing never dealt (or left as a placeholder), deals again.
##
## Returns true when this call dealt the pairing again (from the bodies, or the identity
## placeholder); a close-up or an extension returns false. Idempotent and side-effect-free once
## in sync, like _ensure_file_assignment above, so it is safe to call from every query in a
## tick rather than only the first.
func _ensure_square_slot_assignment(count: int, files: int, slots: PackedVector2Array) -> bool:
	if _sim_soldier_square_slot.size() == count and _square_slot_files == files:
		return false
	var held: int = _sim_soldier_square_slot.size()
	if not _square_slot_body_deal_pending(count, files):
		if held > count:
			var tail := PackedInt32Array()
			for i in range(count, held):
				tail.push_back(i)
			_sim_soldier_square_slot = _closed_up_slots(_sim_soldier_square_slot, tail, files,
					file_pitch_wu())
		else:
			_sim_soldier_square_slot = _extended_slots(_sim_soldier_square_slot, count, files)
		return false
	var live: PackedVector2Array = _slot_frame_positions(count)
	if live.is_empty():
		_sim_soldier_square_slot = _fallback_assignment(count, files)
	else:
		# A square's ranks stand a file pitch apart, so half of it steps both its depths and files.
		_sim_soldier_square_slot = UnitFormation.pair_slots_rear_rank_first(live, slots, files,
				file_pitch_wu() * 0.5, file_pitch_wu() * 0.5)
	# Commit the file count ONLY when the pairing was actually computed from live bodies. A
	# fallback pairing is a placeholder for a tick whose body layer could not be read, not an
	# answer: committing it here would satisfy this function's own early-out forever after, so
	# the placeholder would outlive the window that produced it and never be re-paired.
	# Leaving the count invalid instead makes the next in-sync query redo the pairing properly.
	_square_slot_files = files if not live.is_empty() else -1
	return true


## Whether the square layout's next query for (count, files) would deal the pairing again rather
## than work it out from the cells (see _ensure_square_slot_assignment): the pairing is out of
## step, and it was not dealt for this file count, holds nobody, or has no bodies beside it. Pure.
func _square_slot_body_deal_pending(count: int, files: int) -> bool:
	if _sim_soldier_square_slot.size() == count and _square_slot_files == files:
		return false
	return _square_slot_files != files or _sim_soldier_square_slot.is_empty() \
			or count <= 0 or _sim_soldier_pos.is_empty()


## Whether the row-major layout's next query for (count, files) would rebuild the pairing (see
## _ensure_row_slot_assignment): the file count changed since the last layout, or the headcount
## changed under a held pairing. Only a file-count change is dealt from the live bodies
## (_row_slot_body_deal_pending); a headcount change is worked out from the cells alone, a loss
## closed up over the tail men and a gain given the tail cells. Pure: reads state, changes none.
func _row_slot_deal_pending(count: int, files: int) -> bool:
	var resized: bool = _row_slot_files == files and _sim_soldier_row_slot.size() != count
	return _row_slot_body_deal_pending(count, files) or resized


## Whether the row-major layout's next query for (count, files) would deal the pairing from the
## live bodies: the file count changed since the last layout. A headcount change under a held
## pairing reads no body (see _row_slot_deal_pending), so it is not one. Pure.
func _row_slot_body_deal_pending(count: int, files: int) -> bool:
	return _row_layout_files > 0 and _row_layout_files != files


## Whether the next slot query for (count, files) would rebuild this block's assignment, in
## whichever layout it uses: the square pairing, the file-major file assignment, or the row-major
## pairing. Each mirrors its own ensure function's early-out exactly. Pure: reads state, changes
## none. reform_ranks reads it to skip its slot capture: a rebuild of any kind, a row-major
## close-up included, moves slots off where the men stand, so the capture would misjudge who
## walks (measured: capturing over a pending regiment-path close-up dragged the anchor 4.4 wu
## through an about-face re-square). For whether the rebuild reads the bodies, use
## _slot_body_deal_pending.
func _slot_deal_pending(count: int, files: int) -> bool:
	if in_square():
		return _sim_soldier_square_slot.size() != count or _square_slot_files != files
	if _effective_file_major_reform():
		return _sim_soldier_file.size() != count or _file_assignment_files != files
	return _row_slot_deal_pending(count, files)


## Whether the next slot query for (count, files) would deal this block's assignment from the
## live bodies: _slot_deal_pending, less the row-major rebuilds worked out from the cells alone (a
## close-up over a loss, or the tail cells for a gain). A square's pending rebuild counts as a deal
## from the bodies even when an ordinary query would close it up from the cells, because a
## hold-ground re-square that meets one deals it from the bodies (_apply_square_slot_reflection).
## A caller that relies on the block having
## been dealt where its men stand reads this one. Pure.
func _slot_body_deal_pending(count: int, files: int) -> bool:
	if in_square() or _effective_file_major_reform():
		return _slot_deal_pending(count, files)
	return _row_slot_body_deal_pending(count, files)


## Keep the row-major pairing (_sim_soldier_row_slot) in step with the grid it places men on,
## for the two events that change that grid under a block without going through a reform:
##
## - Its FILE COUNT changes (a resize, an explicatio/duplicatio, the automatic ranks-closed
##   narrowing), measured against _row_layout_files, the count the last layout used, so a
##   block holding no pairing is covered too. Cell i's column moves with the file count, so
##   neither the identity layout nor a pairing dealt for the old grid can stand: measured on
##   a 60-man block that never turned, the identity layout sent 19 men across the centreline
##   on a resize from 8 files to 7, and 20 when closing ranks took 11 files to 5.
## - The HEADCOUNT changes under a held pairing without SoldierMelee.reap() closing it up over
##   the dead man's own index (which keeps the two in step, see close_up_row_slots). A
##   regiment-path casualty (UnitCombat.take_casualties) drops `soldiers` without splicing the
##   per-soldier arrays, leaving the pairing longer than the block; an absorb or a merge appends
##   men the pairing has no entry for, leaving it shorter.
##
## A regiment-path casualty never says which man died, but the body layer settles it: it trims
## its arrays at the tail, so the men who leave are the tail entries. The pairing is closed up
## over those, as reap closes it up over the men it names
## (UnitFormation.close_up_slot_assignment_over), so the survivors close up within their files
## and keep their places, from the cells alone. That is what the identity layout already does
## for a regiment-path casualty (its tail is its rear rank), so a block keeps behaving the same
## once a reap has made it hold a pairing. Dropping to the identity layout instead walks men the
## pairing exists to keep still, and dealing the survivors again from where they stand would
## re-pair a block in a press from wherever the press has pushed its men.
##
## A gain at an unchanged file count (an absorb, a merge or a reinforcement appends men at the
## tail) gives the newcomers the tail cells and leaves every man already held on his own cell
## (_extended_slots), as the identity layout does: dealing the whole block again from where
## it stands would move men who had not moved for newcomers who may still be on their way.
##
## A file-count change is dealt again from where the men stand, by lateral file, with
## the short rear rank dealt on its own (UnitFormation.pair_slots_rear_rank_first), as a squared
## block's regiment-path casualty already re-pairs. The bodies are read in the slot frame, so
## the deal holds whatever lateral reflection the block carries and needs no _fallback_mirror_x.
## With _formation_mirror_x armed it deals in the frame the bake would leave instead (bodies and
## grid both laterally reflected, the anchor shift negated) and relabels the result with
## UnitFormation.lateral_reflection_pairing, the bake's own relabelling. The deal fills files
## from one flank, so dealing in the mirrored frame would fill them from the other and could
## place men differently; this way a block deals the same whether or not its mirror has been
## baked yet, as the bake requires of every layout. A block that holds no pairing and keeps its
## file count is untouched: its identity layout already closes a regiment-path casualty at the
## tail, where the body layer trims, exactly as the close-up would.
##
## With no bodies at all (a fresh spawn, a far-tier unit) the identity layout is the answer, as
## it is for the square: the bodies are built from these slots. A file-count change met with
## some bodies but fewer than `count` (a reinforcement or an absorb that has run ahead of the
## body layer) uses the identity layout as a placeholder for the tick and commits nothing, so
## the next query deals again: committing it would make the placeholder permanent. A headcount
## change at an unchanged file count needs no body read, so it is settled at once.
##
## Returns true when this call dealt a fresh pairing from the live bodies (a close-up reads no
## body, so it returns false). Idempotent once in sync, so it is safe to call from every
## formation_slots() query in a tick.
func _ensure_row_slot_assignment(count: int, files: int, grid: PackedVector2Array) -> bool:
	if count <= 0 or files <= 0:
		return false
	if not _row_slot_deal_pending(count, files):
		_row_layout_files = files
		return false
	var held_rows: int = _sim_soldier_row_slot.size()
	if not _row_slot_body_deal_pending(count, files) and not _sim_soldier_pos.is_empty():
		if held_rows > count:
			var tail := PackedInt32Array()
			for i in range(count, held_rows):
				tail.push_back(i)
			_sim_soldier_row_slot = _closed_up_slots(_sim_soldier_row_slot, tail, files, rank_pitch_wu())
		else:
			_sim_soldier_row_slot = _extended_slots(_sim_soldier_row_slot, count, files)
		_row_layout_files = files
		return false
	var live: PackedVector2Array = _slot_frame_positions(count)
	if live.is_empty():
		if _sim_soldier_pos.is_empty():
			_sim_soldier_row_slot = PackedInt32Array()
			_row_slot_files = -1
			_row_layout_files = files
		return false
	if _formation_mirror_x:
		for i in range(live.size()):
			live[i].x = -live[i].x
		var unmirrored_grid: PackedVector2Array = UnitFormation.apply_frontage_anchor_offset(
				UnitFormation.block_slots(count, files, file_pitch_wu(), rank_pitch_wu()),
				unmirrored_anchor_offset())
		_sim_soldier_row_slot = _composed_pairing(
				UnitFormation.lateral_reflection_pairing(count, files),
				UnitFormation.pair_slots_rear_rank_first(live, unmirrored_grid, files,
						rank_pitch_wu() * 0.5, file_pitch_wu() * 0.5))
	else:
		_sim_soldier_row_slot = UnitFormation.pair_slots_rear_rank_first(
				live, grid, files, rank_pitch_wu() * 0.5, file_pitch_wu() * 0.5)
	_row_slot_files = files
	_row_layout_files = files
	return true


## Have every man of a row-major block hold his own cell of the grid by name, so that two men can
## change places. A block that holds no pairing yet has each man on his own layout's cell.
func hold_row_places() -> void:
	var files: int = formation_files(soldiers)
	if _sim_soldier_row_slot.size() != soldiers or _row_slot_files != files:
		_sim_soldier_row_slot = _fallback_assignment(soldiers, files)
		_row_slot_files = files


## Close the row-major pairing up over the men SoldierMelee.reap() removes at the indices in
## `dead`, from a block of `count_before` (UnitFormation.close_up_slot_assignment_over): the men
## behind each in his file step up, and the rear rank fills the back of that file, so every
## survivor keeps his place or one beside it, on his own side of the centreline. Under the
## identity layout (no pairing held) that layout is held first, as the fallback that placed the
## men, so the close-up has cells to work on; it then stays held, as a dealt pairing would. Its
## index order would otherwise send every man behind a vacancy one cell on, and a rank's first
## man to the far end of the rank ahead.
##
## Row major only. A squared or file-major block keeps its dormant row pairing index-aligned
## with the plain trim (UnitFormation.drop_slot_assignment), as does a pairing dealt for a file
## count the block has since left, which the next query deals again from the bodies anyway; an
## identity layout whose file count changed since it was laid out is left for that deal too.
func close_up_row_slots(dead: PackedInt32Array, count_before: int) -> void:
	if dead.is_empty():
		return
	var files: int = formation_files(count_before)
	var row_major: bool = not in_square() and not _effective_file_major_reform()
	if row_major and _sim_soldier_row_slot.is_empty() and _row_layout_files == files:
		_sim_soldier_row_slot = _fallback_assignment(count_before, files)
		_row_slot_files = files
	if row_major and _row_slot_files == files:
		_sim_soldier_row_slot = _closed_up_slots(_sim_soldier_row_slot, dead, files,
				rank_pitch_wu())
		return
	var order: Array = Array(dead)
	order.sort()
	order.reverse()
	for i in order:
		_sim_soldier_row_slot = UnitFormation.drop_slot_assignment(_sim_soldier_row_slot, i)


## Close the square pairing up over the men SoldierMelee.reap() removes at the indices in `dead`,
## from a block of `count_before`, as close_up_row_slots does for the row-major pairing. The
## square grid is a row-major block_slots grid whose ranks lie a file pitch apart, so the men
## behind each fallen man step up in his file; a single loss leaves everyone else on his cell,
## and several at once may be dealt again by lateral file instead. Renumbering every
## cell behind the vacancy (UnitFormation.drop_slot_assignment) sends each rank's first
## man to the far end of the rank ahead, through the middle of the square.
##
## A pairing not held for this block (a placeholder, one of another length, or one left over
## while the block stands in line) keeps the plain trim, index-aligned for the deal the next
## query makes anyway.
func close_up_square_slots(dead: PackedInt32Array, count_before: int) -> void:
	if dead.is_empty():
		return
	var files: int = formation_files(count_before)
	if in_square() and _square_slot_files == files \
			and _sim_soldier_square_slot.size() == count_before:
		_sim_soldier_square_slot = _closed_up_slots(_sim_soldier_square_slot, dead, files,
				file_pitch_wu())
		return
	var order: Array = Array(dead)
	order.sort()
	order.reverse()
	for i in order:
		_sim_soldier_square_slot = UnitFormation.drop_slot_assignment(_sim_soldier_square_slot, i)


## The pairing `held`, onto a row-major block_slots grid of `files` files whose ranks lie `depth`
## apart (the row-major grid's rank pitch, or the square's file pitch), closed up over the men at
## `dead` (UnitFormation.close_up_slot_assignment_over). With _formation_mirror_x armed it closes
## up in the frame the bake would leave, then relabels the result back with
## UnitFormation.lateral_reflection_pairing (an involution), as the file-count deal does: the
## close-up breaks ties toward one flank, so closing up in the armed frame could place men
## differently, and a block must close up the same whether or not its mirror has been baked.
func _closed_up_slots(held: PackedInt32Array, dead: PackedInt32Array, files: int,
		depth: float) -> PackedInt32Array:
	if not _formation_mirror_x:
		return UnitFormation.close_up_slot_assignment_over(
				held, dead, files, file_pitch_wu(), depth)
	var baked: PackedInt32Array = _composed_pairing(
			UnitFormation.lateral_reflection_pairing(held.size(), files), held)
	var closed: PackedInt32Array = UnitFormation.close_up_slot_assignment_over(
			baked, dead, files, file_pitch_wu(), depth)
	return _composed_pairing(UnitFormation.lateral_reflection_pairing(closed.size(), files), closed)


## The pairing `held`, onto a grid of `files` files, extended to `count` men: the men it holds
## keep their cells and the men appended after them take the tail cells, in order. With
## _formation_mirror_x armed the extension is made in the frame the bake would leave and
## relabelled back, as _closed_up_slots does, so a baked block and its armed twin agree.
func _extended_slots(held: PackedInt32Array, count: int, files: int) -> PackedInt32Array:
	if _formation_mirror_x:
		held = _composed_pairing(UnitFormation.lateral_reflection_pairing(held.size(), files), held)
	var out := PackedInt32Array(held)
	for c in range(held.size(), count):
		out.push_back(c)
	if not _formation_mirror_x:
		return out
	return _composed_pairing(UnitFormation.lateral_reflection_pairing(count, files), out)


## World-space per-soldier facing directions for `count` soldiers, index-aligned with
## soldier_world_slots. Either square variant points every soldier on the block's outer
## ring radially OUTWARD from the block centre -- the anti-cav ring actually presents
## shields/spears on every side, not one uniform facing -- while the interior fill keeps
## the unit's own heading. Every other formation is uniform at the unit's heading (the
## prior behaviour). Pure -- deterministic in (count, position, facing, formation_mode,
## spacing_scale) -- so it reproduces exactly on replay like soldier_world_slots.
func soldier_world_facings(count: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(count)
	if not in_square():
		out.fill(facing)
		return out
	var files: int = formation_files(count)
	var slots := UnitFormation.block_slots(count, files, file_pitch_wu())
	_ensure_square_slot_assignment(count, files, slots)
	var ang: float = facing.angle() + PI * 0.5 + grid_fold()
	for i in range(slots.size()):
		# Read the CELL this soldier was paired onto, not its raw array index. The
		# pairing is what decides who ends up standing on the ring, so a facing keyed
		# off the index would point interior men outward and leave ring men facing
		# along the unit heading -- the two arrays would disagree about the same body.
		var cell: int = _sim_soldier_square_slot[i] if i < _sim_soldier_square_slot.size() else i
		if UnitFormation.square_is_perimeter(cell, count, files) \
					and slots[cell].length_squared() > 0.0001:
			out[i] = slots[cell].rotated(ang).normalized()
		else:
			out[i] = facing   # interior fill / degenerate centre slot keeps the unit heading
	return out


## --- Per-soldier facing (drill-maneuver foundation) -------------------------
## By default each body faces the unit heading; these let a maneuver orient bodies
## individually. _sim_soldier_facing is index-aligned with _sim_soldier_pos.

## Point every body at `dir` and take maneuver ownership (the per-tick re-sync to
## the unit heading stops until release_soldier_facing()). No-op for a zero dir.
func set_all_soldier_facing(dir: Vector2) -> void:
	# No bodies yet (pre-seed): take no ownership, so a later seed/step doesn't
	# leave the flag set with the bodies silently facing the unit heading.
	if dir.length_squared() < 0.0001 or _sim_soldier_facing.is_empty():
		return
	_per_soldier_facing = true
	var d: Vector2 = dir.normalized()
	for i in range(_sim_soldier_facing.size()):
		_sim_soldier_facing[i] = d


## Point a single body at `dir` and take maneuver ownership. Out-of-range index or
## a zero dir is a no-op.
func set_soldier_facing(index: int, dir: Vector2) -> void:
	if index < 0 or index >= _sim_soldier_facing.size() or dir.length_squared() < 0.0001:
		return
	_per_soldier_facing = true
	_sim_soldier_facing[index] = dir.normalized()


## Hand facing control back to the unit heading: clear the maneuver flag and
## re-sync every body to the current unit facing.
func release_soldier_facing() -> void:
	_per_soldier_facing = false
	if _sim_soldier_facing.size() > 0:
		_sim_soldier_facing.fill(facing)


## True when the unit can arm a standalone drill (about-face / quarter-turn / wheel) right
## now: standing idle -- not fighting, bodies seeded, no march or attack/support duty in
## flight, not parked in a reform hold, and no other maneuver already running. The drills
## are unrecorded gestures, so refusing them while any live behaviour runs keeps them from
## clobbering the order that behaviour runs off (and keeps the live queue no further from
## its replay than the old drill flags did).
func _can_drill() -> bool:
	return DrillRefusal.why(self) == ""


## _can_drill() for a drill the unit was ordered (`what`, "wheel"): when it cannot, it says why.
func _can_start(what: String) -> bool:
	if _can_drill():
		return true
	drill_refused.emit(DrillRefusal.words(self, what))
	return false


## Conversio (about-face, Vegetius III): every soldier turns in place to reverse 180° at
## CONVERSIO_TURN_RATE rad/s (~0.5 s for a full reversal). The grid keeps its footprint —
## the block does not pivot, neither about its centre (a move order) nor on a flank
## (a wheel / circumductio); each man just turns where they stand, holding their OWN
## world position for the whole turn -- zero displacement per soldier, only facing changes.
## unit.facing tracks the turn each tick so the sim always knows the soldiers' current
## facing (shield side, etc.). SoldierBodies.step drops the arrival term while
## it turns, so bodies stay at their grid positions instead of drifting to intermediate
## slot targets. On arrival (or an interrupt) _settle_order_turn folds the rotation into
## _formation_angle -- the same mechanism the quarter-turn and engage-turn use -- so
## soldier_world_slots reproduces each body's own pre-turn slot under the new facing,
## instead of the front/rear ranks trading slots. The standalone drill is a queue entry
## (an ABOUT_FACE order created here, unrecorded); it no-ops unless the unit stands idle.
func conversio() -> void:
	if not _can_start("face about"):
		return
	var order := Order.new_about_face()
	_arm_in_place_turn(order)
	set_current_order(order)
	_start_atomic_response()


## Quarter-turn (90° in-place turn, Aelian/Asclepiodotus): every soldier pivots a quarter
## turn to the left (`dir` = -1) or right (`dir` = +1); the unit's frontage and depth swap
## relative to the field, but the men do not march and the internal grid is NOT reorganized —
## each man just turns where they stand. facing rotates toward the target with the arrival frozen so
## the bodies hold their ground; on arrival _formation_angle absorbs the rotation so
## soldier_world_slots reproduces the men's positions (no transpose, no relabel). A queue
## entry like the about-face drill (a QUARTER_TURN order, unrecorded); it no-ops unless the
## unit stands idle -- re-arming mid-turn would reset the start heading and corrupt the
## settled offset.
func quarter_turn(dir: int) -> void:
	if dir == 0 or not _can_start("turn to a flank"):
		return
	var order := Order.new_quarter_turn(dir)
	_arm_in_place_turn(order)
	set_current_order(order)
	_start_atomic_response()


## Arm a standalone in-place turn leaf (ABOUT_FACE or QUARTER_TURN) from the CURRENT
## facing: the goal is a full reversal for an about-face, or a quarter turn to `order.dir`'s
## side (-1 left / +1 right, Vector2.rotated's convention) for a quarter-turn. Shared by the
## standalone drills above and by a combo arming its next step (_arm_combo_step), where
## "current facing" is whatever the previous step left -- which is exactly why the goal is
## read here, at arming time, and not at issue time.
func _arm_in_place_turn(order: Order) -> void:
	order.turn_start_facing = facing
	if order.type == Order.Type.ABOUT_FACE:
		order.turn_target = Vector2(-facing.x, -facing.y)
	else:
		order.turn_target = facing.rotated(signf(order.dir) * PI * 0.5)


# --- Combos: drill primitives chained into one order ------------------------------------
# docs/orders-queue-design.md, "Macro expansion". A combo is a COMBO composite whose children
# are the atomic steps in order; the tree cursor walks them exactly as it walks a rear-move
# composite's turn/reform/march children, and _advance_order_tree arms each promoted step
# (see _arm_combo_step) instead of leaving that "commit" half to a per-composite caller.

## The step kinds a combo may chain today: the two in-place turns, and a file-double (a
## FRONTAGE step, relative -- Order.new_file_double -- or absolute). Closed on purpose, like
## Order.Guard's vocabulary: a step's arming has to be written here (_arm_combo_step), so
## an unlisted kind is refused up front rather than silently skipped mid-combo.
const COMBO_STEP_TYPES: Array[int] = [
	Order.Type.ABOUT_FACE, Order.Type.QUARTER_TURN, Order.Type.FRONTAGE,
]


## Chain `steps` (each a fresh, un-armed Order of a COMBO_STEP_TYPES kind) into one COMBO
## order and start it: installs the composite as current_order, arms its first step, and
## lets any instantaneous opening step (a file-double) cascade straight into the next.
## Gated like every standalone drill (_can_drill: idle, bodies seeded, nothing else in
## flight); returns false -- installing nothing -- when refused, when `steps` is empty, or
## when any step is not a supported kind (a push_error names it, since a caller building an
## unsupported chain is a programming error, not a battlefield refusal).
func begin_combo(steps: Array[Order]) -> bool:
	if steps.is_empty() or not _can_start("turn and widen"):
		return false
	for step in steps:
		if not COMBO_STEP_TYPES.has(step.type):
			push_error("Unit.begin_combo: unsupported combo step %s" % Order.type_name(step.type))
			return false
	var combo := Order.new_combo(steps)
	set_current_order(combo)
	_start_atomic_response()
	var first: Order = combo.children[0]
	if not _arm_combo_step(first):
		# An instantaneous opening step is already spent: cascade onto the next one (or
		# retire the whole combo, when that was its only step).
		_advance_order_tree(first)
	return true


## The first concrete combo (docs/orders-queue-design.md): a quarter-turn to `dir`'s side
## (-1 left / +1 right, as quarter_turn), then an explicatio measured against the NEW facing
## -- the frontage the block presents after turning (its old depth) doubles, and its new
## depth (the old frontage) halves. A column marching by files quarter-turns to bring its
## long side to the front and then unfolds into line; the one gesture historically combines
## the two evolutions. Recorded (Battle.enqueue_turn_explicatio / ORDER_TURN_EXPLICATIO):
## unlike the visual-only quarter-turn drill, the explicatio reshapes the block, which the
## sim reads, so it must replay -- the same reasoning as a countermarch or a file-double.
## `close_order` (CloseOrderDrill.Reading) is what the widen does if the turned block stands in
## close order: opens out first, or is refused (_apply_file_double_step).
func quarter_turn_explicatio(dir: int,
		close_order: int = CloseOrderDrill.Reading.OPEN_FIRST) -> bool:
	if dir == 0:
		return false
	var steps: Array[Order] = [Order.new_quarter_turn(dir), Order.new_file_double(1,
			UnitFormation.ExplicatioDrill.HALF_FILE, UnitFormation.ExplicatioSide.OUTWARD,
			UnitFormation.ExplicatioGround.LENGTHEN, ExplicatioOpening.Reading.TOGETHER,
			close_order)]
	return begin_combo(steps)


## Arm `step` -- just promoted to the combo's active child -- from the unit's state at this
## moment. Returns true when the step now runs over the coming ticks (an in-place turn,
## driven by _think's is_order_turning() branch until _finish_order_turn cascades past it),
## or false when it completed on arming (a file-double: applied at once, exactly as
## Battle._apply_order_cmd applies a standalone FRONTAGE command), so the caller keeps
## cascading. An unsupported kind never reaches here -- begin_combo refuses the chain.
func _arm_combo_step(step: Order) -> bool:
	match step.type:
		Order.Type.ABOUT_FACE, Order.Type.QUARTER_TURN:
			# The turn is the later step, so a re-square the last one left waiting is dropped, as a
			# drill on its own drops one (_start_atomic_response): it would square this turn away.
			_resquare_pending = false
			_arm_in_place_turn(step)
			return true
		Order.Type.FRONTAGE:
			_apply_file_double_step(step)
			return false
		_:
			push_error("Unit._arm_combo_step: unsupported combo step %s" % Order.type_name(step.type))
			return false


## Apply a combo's FRONTAGE step. A relative step (step.dir != 0) resolves its target file
## count from the block's live width IN THE FRAME OF THE CURRENT FACING: a completed
## quarter-turn leaves the slot grid laid along the PRE-turn axes (its rotation folded into
## _formation_angle so nobody moved), so "frontage" -- the extent across the facing -- is
## then the grid's RANK count, not its file count. Transposing first (UnitFormation.
## transposed_files) and dropping the fold re-squares the grid to the new heading at the
## same footprint, and the widen/narrow then lands across the direction the men now face.
## _holds_quarter_fold reads the fold's nearest quarter, so a quarter-turn made on a skewed
## block transposes too, and its leftover skew is squared away with the fold.
## Without the transposition an explicatio after a quarter-turn would double the grid's
## files along what is now the block's DEPTH -- a duplicatio in everything but name. An
## about-face fold (+-PI) needs no such step: files stay lateral under a half-turn. An
## absolute step (dir == 0, `frontage` set) applies as-is. Either way the bodies ease onto
## the reshaped slots at velocity (set_frontage); nothing snaps.
## A lag the grid still trails (grid_fold less the fold) closes onto the fold, so the files must
## lie across the facing both where the grid stands now and where it ends. The live file count
## is read where the grid stands (_holds_quarter_fold), since that is the axis the men are on:
## - Standing a quarter off (an order's re-square can leave the fold square with the grid still
##   a quarter-turn off it): the files run along the depth now, so they are transposed, and the
##   whole grid is squared to the heading -- the fold and the lag, and with the lag any
##   re-square still turning or waiting to run.
## - Standing square or a half-turn off, but over a fold a quarter off (a re-square lag turning
##   the grid back from a quarter fold the other way, or a march's lag still trailing when a
##   quarter-turn drill folds a quarter under it, wide enough that the grid stands nearer square
##   or a half-turn than the quarter: an eighth turn either way over an exact quarter fold,
##   but only 20 degrees toward the half-turn over a 115 degree fold, which still reads as a
##   quarter): the files lie across the facing now, but would run along the depth once the lag
##   closed. The lag is folded where the grid stands (_fold_grid_lag), so the grid stays put
##   and the widened files stay across the facing. Whichever lag was folded, a re-square then waits to run
##   (_resquare_pending) and squares whatever the new fold leaves off square or a half-turn, at
##   a bounded rate.
## - The transposition turns the grid from where it stands onto the heading, which is a quarter
##   turn plus the grid's residue however the fold and lag split it (a fold of a half-turn with
##   a lag of minus 60 degrees turns the grid by 120, exactly as a 120 degree fold would): the
##   fold never drops a half-turn as a point reflection here.
## - Otherwise the fold and the grid agree, and a lag goes on closing.
## A widening drill step from close order does what its close-order reading says (set_frontage,
## step.close_order, CloseOrderDrill): opens the block first, or is refused, said out loud.
func _apply_file_double_step(step: Order) -> void:
	var files: int = step.frontage
	if step.dir != 0:
		var current: int = UnitFormation.frontage(self)
		if _holds_quarter_fold():
			current = UnitFormation.transposed_files(soldiers, current)
			# The held files now run along the depth: the next deal reads them afresh from
			# where the men stand, across the new facing.
			_file_assignment_files = -1
			_formation_angle = 0.0
			_absorbed_fold = 0.0
			_drill_turn_fold = 0.0
			_grid_lag = 0.0
			_grid_lag_rate = 0.0
			_grid_lag_resquare = false
			_resquare_pending = false
			_render_dirty = true
			if step.dir > 0:
				# The turned block stands `current` files wide across its new facing, so the
				# widen doubles those files from where the men stand, as a B on the turned block.
				frontage_override = current
		elif _grid_lag != 0.0 and is_quarter_turn_off(_formation_angle):
			# Any lag folded this way leaves a re-square waiting to run from the new fold, as
			# _reface and a lag carried into contact leave an order's, so a grid left between
			# square and a quarter is still squared. A march's lag would have closed onto the
			# quarter fold, which the widened files no longer fit, so it is squared the same.
			_fold_grid_lag()
			_resquare_pending = true
		files = UnitFormation.widened_files(soldiers, current) if step.dir > 0 \
				else UnitFormation.narrowed_files(current)
	set_frontage(files, step.frontage_anchor_offset,
			step.explicatio_drill if step.dir > 0 else UnitFormation.ExplicatioDrill.NONE,
			UnitFormation.Anchor.CENTRE, step.explicatio_side, step.explicatio_ground,
			DuplicatioMarch.Reading.WALK, step.explicatio_opening, step.close_order)


## True while the slot grid's turn off the heading (grid_fold: the folded maneuver rotation plus
## any lag the grid still trails) is nearer a quarter turn either way than a square or
## a half-turn -- the grid's file axis then runs nearer the block's depth than across its
## facing. False for a square grid and for an about-face fold, whose file axis is still lateral.
## Read from the grid rather than the fold alone, since an order's re-square can stand the fold
## on its square line with the grid still turning out up to a quarter-turn from it (the lag).
## Read from the fold's nearest quarter, not from an exact quarter, because a quarter-turn
## composed onto a leftover snap-absorb fold lands off one (a 25 degree residue plus 90 is 115)
## while its files still run along the depth. Nor from the drills that made it: a quarter-turn
## onto a 56 degree residue folds to 146, nearer a half-turn, so its files are nearer lateral.
## A fold exactly between two quarters falls to roundi's tie-break, half away from zero: 45
## degrees reads as a quarter and 135 as a half-turn.
func _holds_quarter_fold() -> bool:
	return is_quarter_turn_off(grid_fold())


## True when a grid turned `turn` (rad) off its heading lies nearer a quarter turn either way
## than a square or a half-turn (the tie-break as _holds_quarter_fold describes).
static func is_quarter_turn_off(turn: float) -> bool:
	var quarters: int = roundi(wrapf(turn, -PI, PI) / (PI * 0.5))
	return quarters % 2 != 0


## Take the grid as it lies under the men, what it still trails the heading by included, for a fold their
## own turns made: nothing is then left to swing round once they turn again (FlankMarch).
func stand_fold_on_men() -> void:
	_formation_angle = wrapf(grid_fold(), -PI, PI)
	_drill_turn_fold = _formation_angle
	_grid_lag = 0.0
	_grid_lag_resquare = false


## Arm the in-place turn opening (or, on a second call, closing) a phased MOVE order,
## turning `angle` radians (signed, Vector2.rotated's convention) from the current facing.
## The FIRST call on a fresh `order` splits it into a two-child tree -- this turn, and a
## MARCH leaf carrying order.target_pos -- so _finish_order_turn can hand off to the march
## by advancing the tree cursor (see _advance_order_tree) instead of overwriting `order`
## itself. A SECOND call (the lateral pivot's return leg, armed once the march arrives --
## see the arrival handler above) instead APPENDS a third child and makes it active, since
## the first two are already spent. Builds an ABOUT_FACE-typed turn child for a full (angle
## == PI) reversal and a QUARTER_TURN-typed one otherwise, so about_face_goal() can read the
## child's own type instead of re-deriving "was this a reversal" from the turned vectors.
## `order` must already be current -- set_current_order has interrupted whatever ran before,
## so nothing else is turning. Returns false when the unit can't turn in place right now
## (fighting, or the soldier bodies aren't seeded yet); the caller falls back to a plain
## march.
func begin_pivot(order: Order, angle: float) -> bool:
	if state == State.FIGHTING or _sim_soldier_facing.is_empty():
		return false
	var turn_leaf: Order = Order.new_about_face() if is_equal_approx(absf(angle), PI) \
			else Order.new_quarter_turn(int(signf(angle)))
	turn_leaf.turn_start_facing = facing
	turn_leaf.turn_target = facing.rotated(angle)
	turn_leaf.parent = order
	if order.children.is_empty():
		var march_leaf := Order.new_move(order.target_pos)
		march_leaf.parent = order
		order.children = [turn_leaf, march_leaf]
		order._active_child = 0
	else:
		order.children.append(turn_leaf)
		order._active_child = order.children.size() - 1
	return true


## Arm the about-face (TURN) phase of a rear-sector MOVE order: an in-place 180°
## reversal. See begin_pivot for the general primitive -- conversio is always a full
## reversal, so this is just that call with angle = PI.
func begin_about_face(order: Order) -> bool:
	return begin_pivot(order, PI)


## Arm the about-face + flank-pivot (wheel) opening of a WHEEL-TURN move order
## (UnitManeuver.is_wheel_turn -- a rear-sector move oblique enough that the about-face's
## own 180° reversal alone would leave a sizeable leftover misalignment to the
## destination): the same in-place reversal begin_about_face arms, with a WHEEL leaf
## spliced in right after it. The wheel's own swing goal/hinge are NOT set here -- Unit.
## wheel()'s own doc says the caller captures them "once when the wheel is armed", and this
## composite's wheel doesn't actually arm until the about-face completes and facing/
## _formation_angle reflect it (see _finish_order_turn's WHEEL hand-off, which fills them in
## at that exact moment). `wheel_dir` is the flank it will hinge toward
## (UnitManeuver.wheel_turn_dir's convention). Like a lateral pivot, this composite never
## reforms between its turn phases and the march -- it reforms on arrival instead (see
## _finish_wheel) -- so, unlike a plain about-face-then-march, the player's reform-before-
## move choice is not consulted here. Returns false (falls back to a plain about-face +
## march, the same as begin_about_face's own refusal) when the unit can't turn in place
## right now.
func begin_about_face_with_wheel(order: Order, wheel_dir: int) -> bool:
	if not begin_pivot(order, PI):
		return false
	var wheel_leaf := Order.new_wheel(wheel_dir)
	wheel_leaf.parent = order
	order.children.insert(1, wheel_leaf)
	return true


## Arm a MOVING wheel (UnitManeuver.is_moving_wheel_turn): unlike wheel()'s standing drill
## (a fixed 90° swing from a full standstill, _can_drill()-gated) or
## begin_about_face_with_wheel's about-face-then-wheel composite (two discrete phases, the
## unit facing away from its destination throughout the first), this is a SINGLE continuous
## wheel phase straight from the current facing to the destination bearing -- any signed
## angle, including one past 180° -- with the hinge itself advancing forward at the unit's
## own live pace the whole time (see _advance_moving_wheel), immediately followed by a plain
## MARCH leg once the swing completes. No about-face, no reform hold, no forced halt: a
## mounted unit already marching (or about to) keeps advancing throughout, matching
## "wheel while continuing to advance" rather than the foot-drill halt-first composites.
##
## `dir` is the flank the wheel hinges toward (Unit.wheel's own convention: +1 the unit's
## own right, -1 its own left). `turn_angle` is the signed rotation (radians,
## Vector2.rotated's convention) the swing sweeps through from the CURRENT facing --
## ordinarily UnitManeuver.moving_wheel_turn_angle's result (magnitude at most PI, since no
## destination needs more than a half-turn to face it directly), but not itself capped here:
## a caller with reason to sweep further (holding a specific hinge flank through a
## near-reversal) can pass a larger magnitude and the swing still completes correctly in one
## continuous motion (see wheel_turn_remaining's own doc on Order.gd).
##
## Builds a two-child tree on `order` (a WHEEL leaf, then a MARCH leaf carrying
## order.target_pos), mirroring begin_pivot's own tree-splice. Refused (returns false,
## falling back to a plain march) under the same conditions begin_pivot refuses under:
## fighting, or the soldier bodies not seeded yet. Cavalry-only is a caller-side
## classification choice (is_moving_wheel_turn), not enforced here -- like begin_pivot, this
## primitive itself has no opinion on which units should use it.
func begin_moving_wheel(order: Order, dir: int, turn_angle: float) -> bool:
	if dir == 0 or state == State.FIGHTING or _sim_soldier_facing.is_empty():
		return false
	var wheel_leaf := Order.new_wheel(dir)
	wheel_leaf.is_moving_wheel = true
	wheel_leaf.pivot = _wheel_pivot_point(dir)
	wheel_leaf.turn_start_facing = facing
	wheel_leaf.turn_target = facing.rotated(turn_angle)
	wheel_leaf.wheel_translate_dir = facing   # stable reference: the PRE-wheel heading
	wheel_leaf.wheel_turn_remaining = turn_angle
	wheel_leaf.parent = order
	var march_leaf := Order.new_move(order.target_pos)
	march_leaf.parent = order
	order.children = [wheel_leaf, march_leaf]
	order._active_child = 0
	return true


## Whether a moving wheel toward `dest` suits this block as it stands now: whether the swing
## round its inner front corner, at the rate and hinge pace _advance_moving_wheel would ride
## it, leaves the block nearer `dest` with `dest` still ahead (UnitManeuver.moving_wheel_suits).
## A block many ranks deep wheeled toward a mark behind or beside it would swing out farther
## from the mark, so it takes the route a foot block would instead, as it does where a friend stands in
## the swing (ClearToWheel). Read from the block's live shape and pace.
func moving_wheel_suits(dest: Vector2) -> bool:
	var move_vec: Vector2 = dest - position
	var angle: float = UnitManeuver.moving_wheel_turn_angle(facing, move_vec)
	var hinge: Vector2 = _wheel_pivot_point(1 if angle >= 0.0 else -1)
	var rate: float = _moving_wheel_rate(hinge)
	return UnitManeuver.moving_wheel_suits(position, facing, hinge, angle, _current_speed, rate, dest) \
			and ClearToWheel.clear(self, hinge, angle, _current_speed, rate)


## The rate (rad/s) a moving wheel about `hinge` swings at: its outer file rides at no more
## than the pace the hinge man leaves spare (move_speed less his own live pace), under the
## MOVING_WHEEL_TURN_RATE ceiling. See _advance_moving_wheel for why the spare pace.
func _moving_wheel_rate(hinge: Vector2) -> float:
	return UnitManeuver.wheel_gait_rate(MOVING_WHEEL_TURN_RATE,
			maxf(0.0, move_speed - _current_speed), _wheel_outer_radius(hinge))


## Countermarch (exelismos, Asclepiodotus Ch.10 / Aelian Ch.27-28): reverse which end of the
## block faces the enemy by marching FILES through and around each other, rather than the
## whole block pivoting in place (that's conversio, above) or on a flank (a wheel). Built as a
## rear-move-style composite -- an about-face, then reform_ranks() brings a full rank to the
## new front (see reform_ranks()'s own doc: "a real countermarch... a body keeps its own flank
## and only trades its rank"), then a march -- so every step reuses that exact, already-tested
## machinery; `variant` (CountermarchVariant) only changes how far, and which way, the march
## leg carries the whole regiment. Always reforms BEFORE marching (order.reform = true) so the
## full rank leads the whole way for every variant, historical timing nuances aside -- a
## reasonable, stated simplification for this prototype (see the PR description for the design
## note). A standalone drill queue entry like conversio/quarter_turn/wheel: no-ops (per
## _can_drill()) unless the unit stands idle. UNLIKE the visual-only conversio/quarter-turn
## drills, a Macedonian/Laconian countermarch moves the regiment (position, not just facing),
## which the sim reads -- so, like a wheel, it is issued through the recorded order path
## (Battle.enqueue_countermarch / ORDER_COUNTERMARCH), not called directly by the input layer.
## Its men cross the block (the reform marches the short rear rank's files through to the new
## front, and arms the mirror) only when its rear rank is short: a full block's half-turn already
## fronts a full rank, and nobody crosses (reform_ranks). Bodies do not pass through each other,
## so from close order (in_close_order) such a block cannot cross, and `close_order`
## (CloseOrderDrill.Reading) says what it does: opens out to open order first (_begin_opening,
## the file in the middle standing, or the one beside rock or a friend, OpensAway) and then countermarches, or
## refuses, said out loud.
func countermarch(variant: int,
		close_order: int = CloseOrderDrill.Reading.OPEN_FIRST) -> void:
	if not _can_start("countermarch"):
		return
	if in_close_order(formation_mode) and countermarch_crosses():
		if close_order == CloseOrderDrill.Reading.REFUSE:
			# A refusal the player chose: expected, said through the signal, not an error.
			drill_refused.emit(CloseOrderDrill.refusal("countermarch"))
			return
		var files: int = maxi(1, formation_files(soldiers))
		if _begin_opening(UnitFormation.explicatio_stand_old_file(files,
				OpensAway.held(self, files, UnitFormation.Anchor.CENTRE)),
				{"kind": "countermarch", "variant": variant, "close_order": close_order}):
			return
	var order := Order.new_move(_countermarch_target(variant))
	order.reform = true
	order.countermarch_variant = variant
	# Hold the post-about-face heading through the reform hold and the march -- an ordinary
	# move's centre-pivot (or the reform hold's own "face the parked destination" fallback)
	# would otherwise re-aim the block toward wherever it's marching, which for LACONIAN
	# points BEHIND the new facing and would rotate the about-face right back open. Cleared
	# automatically on arrival, the same as a side-step's held facing (see _think's arrival
	# handler). Set before set_current_order/begin_about_face, matching the order Battle.gd's
	# own side-step/back-step dispatch sets it in -- neither call touches this field, so the
	# order doesn't matter functionally, but this keeps the convention consistent.
	ordered_facing = -facing
	deploy_facing = Vector2.ZERO   # clear any stale form-up facing that would outrank it
	set_current_order(order)
	has_move_target = false
	begin_about_face(order)
	_start_atomic_response()


## Whether a countermarch of this block marches men through it (countermarch): a file-major line,
## not a square, more than one rank deep, whose rear rank is short.
func countermarch_crosses() -> bool:
	var files: int = maxi(1, formation_files(soldiers))
	return not in_square() and _effective_file_major_reform() \
			and UnitFormation.ranks_for(soldiers, files) > 1 and soldiers % files != 0


## The countermarch's march destination for `variant`, computed from the CURRENT facing/
## position before the about-face turns it -- the about-face always reverses facing exactly,
## so "the direction the unit is about to face" is simply -facing here. MACEDONIAN advances
## onto that new-facing ground; LACONIAN withdraws back along the OLD facing instead;
## CHORAL/PERSIAN stays put (a zero-length "march" resolves as an immediate arrival --
## _think's arrival check is a plain distance-to-target test, so it needs no special case).
func _countermarch_target(variant: int) -> Vector2:
	var depth: float = _countermarch_march_distance()
	match variant:
		CountermarchVariant.MACEDONIAN:
			return position - facing * depth
		CountermarchVariant.LACONIAN:
			return position + facing * depth
		_:
			return position


## How far a countermarch's march leg carries the whole regiment (MACEDONIAN/LACONIAN only --
## CHORAL never marches): the block's own current front-to-back depth, the ground a file's
## soldiers actually cover marching past their file-mates, not a flat/tuned constant. Distinct
## from _front_depth() (half this span, and capped at attack_range * 0.5 for the combat-contact
## floor) -- the countermarch needs the full, uncapped span.
func _countermarch_march_distance() -> float:
	var files: int = maxi(1, formation_files(soldiers))
	var ranks: int = UnitFormation.ranks_for(soldiers, files)
	return float(maxi(0, ranks - 1)) * rank_pitch_wu()


## The exelismos variant (CountermarchVariant) the current order is executing, or -1 when it
## isn't a countermarch (no current order, or any other order kind). Mirrors about_face_goal()'s
## "read straight off current_order" shape.
## While the block opens out for a countermarch ordered in close order (_begin_opening), it has no
## order yet, and this reads the variant that waits on the opening (_opening_then).
func countermarch_variant() -> int:
	if _drill_opening and String(_opening_then.get("kind", "")) == "countermarch":
		return int(_opening_then["variant"])
	return current_order.countermarch_variant if current_order != null else -1


## What the block is opening out for (_begin_opening): "explicatio" for a widen, "duplicatio" for
## the narrowing that undoes one, "countermarch, <variant>" for a countermarch; "" when it is not
## opening. The HUD names the drill by it (order_summary).
func opening_for() -> String:
	if not _drill_opening:
		return ""
	match String(_opening_then.get("kind", "")):
		"frontage":
			return "explicatio" if int(_opening_then["files"]) > UnitFormation.frontage(self) \
					else "duplicatio"
		"countermarch":
			return "countermarch, %s" % COUNTERMARCH_VARIANT_NAMES.get(
					int(_opening_then["variant"]), "?")
	return "a drill"


## Fold the rotation the active leaf's in-place turn applied (start heading -> current
## heading) into _formation_angle, and clear the turn. A completed about-face turns exactly
## 180° and a quarter-turn exactly 90°, but this also settles an interrupted partial turn
## correctly (whatever angle actually turned), so soldier_world_slots always reproduces each
## body's own pre-turn slot and the arrival sees ~zero error either way — no man ever surges
## to a different soldier's slot.
func _settle_order_turn() -> void:
	clear_turn_start_slots()   # this turn is over; the next one captures its own slots
	var leaf := active_leaf()
	var turned: float = angle_difference(leaf.turn_start_facing.angle(), facing.angle())
	_formation_angle = wrapf(_formation_angle - turned, -PI, PI)
	# Every leaf that settles here is a drill turn: is_order_turning() admits only a leaf with a
	# turn target that is not a WHEEL, and only _arm_in_place_turn and begin_pivot arm one, on an
	# ABOUT_FACE or QUARTER_TURN leaf (a rear move's or a lateral pivot's turn child included).
	# So every settled turn adds to the drill record.
	_drill_turn_fold = wrapf(_drill_turn_fold - turned, -PI, PI)
	leaf.turn_target = Vector2.ZERO
	_render_dirty = true


## Advance the order tree's cursor once `leaf` (the turn this tick just completed) is
## spent: bump the immediate parent's _active_child to the next sibling, cascading upward
## through grandparents whenever a level's own children are exhausted, until either an
## ancestor still has a next child to start or the cascade reaches this unit's OWN
## top-level order -- which retires exactly like a flat queue entry always has. A leaf
## with no parent (a standalone drill, or the tree's own top-level order) retires
## immediately, the same as today. Mirrors retire_current_order/_start_promoted_move's own
## "promote, then commit the promoted order's first tick" shape, just run one level higher
## in the tree instead of only ever at the queue's own head -- the caller still does the
## "commit" half itself, since what that means (arm a march, retire outright) depends on
## the kind of step being promoted to. The one composite that commits its own promoted
## step here is a COMBO (see begin_combo): its steps are self-contained drill primitives
## with a single arming routine (_arm_combo_step), so the cascade arms each one as it is
## promoted, and an instantaneous step is treated as spent at once so the cascade keeps
## going -- the MOVE composites' turn/reform/march children are untouched by this branch.
##
## Stops at `current_order` specifically, not merely at a null `parent`: a per-unit order
## that belongs to a multi-unit form-up group has its own `parent` pointing at the shared
## FORM_UP tag (Battle._apply_order_cmd), which this unit never executes and whose
## `_active_child` means nothing (the group's per-unit orders run concurrently, not in
## sequence). No current dispatch path can actually reach this case today -- a
## FORM_UP-grouped order is always a childless plain MOVE, so this function is never
## called on one (see test_lateral_pivot_maneuver.gd's grouped-parent regression test,
## which arms the case by hand). This guard hardens the cascade against a hypothetical
## future composite type that could combine with a group parent, rather than fixing a
## reachable bug today.
func _advance_order_tree(leaf: Order) -> void:
	var node := leaf
	while node != current_order and node.parent != null:
		var parent: Order = node.parent
		parent._active_child += 1
		if parent._active_child < parent.children.size():
			if parent.type != Order.Type.COMBO:
				return
			# A combo's steps are self-contained drill primitives, so the cascade arms the
			# promoted step itself (the "commit" half the MOVE composites leave to their own
			# callers): an in-place turn is now running and needs ticks, while an
			# instantaneous step (a file-double) is spent on arming, so treat it as the
			# just-completed leaf and keep cascading -- onto the next step, or out to the
			# combo's own retirement when it was the last.
			var next_step: Order = parent.children[parent._active_child]
			if _arm_combo_step(next_step):
				return
			node = next_step
			continue
		node = parent
	retire_current_order()


## Complete the active leaf's in-place turn: hand a rear-move or lateral-pivot composite's
## OPENING turn (its first child) off to its next step -- insert a REFORM leaf to re-form the
## ranks square to the new heading first (the drilled default; the countermarch brings a full
## rank to the new front instead of the old partial rear rank), arm the flank pivot for a
## wheel-turn composite (see begin_about_face_with_wheel), or step off at once with the
## flipped grid and reform on arrival (the hasty variant). Either way the block faces travel,
## so it advances forward, not backward. Any OTHER turn completing -- a lateral pivot's
## closing return leg (its last child), or a standalone ABOUT_FACE / QUARTER_TURN drill (no
## children at all) -- has no further step to hand off to, so the tree just cascades
## (retiring the whole composite, or the standalone drill itself).
func _finish_order_turn() -> void:
	var leaf := active_leaf()
	var opening_turn: bool = current_order.type == Order.Type.MOVE \
			and not current_order.children.is_empty() and current_order._active_child == 0
	if not opening_turn:
		_advance_order_tree(leaf)
		return
	var next_leaf: Order = current_order.children[current_order._active_child + 1]
	if next_leaf.type == Order.Type.WHEEL:
		# Arm the flank pivot NOW -- the instant the about-face has just completed and
		# facing/_formation_angle already reflect it (Unit.wheel's own doc: "the caller
		# captures it once when the wheel is armed"). The swing target is the destination
		# direction itself, straight off the click point -- position hasn't moved during the
		# about-face, so `current_order.target_pos - position` is exactly the original move
		# vector -- the destination facing is determined by the vector between the current
		# centre position and the destination clicked position, per the maneuver's design.
		next_leaf.pivot = _wheel_pivot_point(next_leaf.dir)
		next_leaf.turn_start_facing = facing
		next_leaf.turn_target = (current_order.target_pos - position).normalized()
		_advance_order_tree(leaf)
		return
	# Hold ground for an ordinary order, while a countermarch drill keeps the full traversal.
	var hold_ground: bool = current_order.countermarch_variant < 0
	# The turn held every man on his slot, so the re-square may judge its walkers by where the
	# men stand (see reform_ranks' bodies_on_old_slots).
	if current_order.reform and reform_ranks(hold_ground, true):
		# Splice a REFORM leaf in right after the turn (still at index 0 -- this handoff runs
		# the instant it completes) and ahead of the march already at index 1, then advance the
		# cursor onto it the same way any other completed leaf hands off to its next sibling.
		var reform_leaf := Order.new_move(current_order.target_pos)
		reform_leaf.phase = Order.Phase.REFORM
		reform_leaf.parent = current_order
		reform_leaf.reform_timer = _reform_timeout()
		reform_leaf.reform_until_settled = true
		reform_leaf.reform_settle_eps = REFORM_SETTLE_EPS
		current_order.children.insert(1, reform_leaf)
		_advance_order_tree(leaf)
	else:
		# A lateral pivot (pivot_return_angle != 0) never reforms on arrival either -- it
		# keeps its pre-pivot footprint for the whole march and only turns back once it gets
		# there (the arrival handler above), so _reform_on_arrival stays false for it even
		# though reform is also false.
		_reform_on_arrival = not current_order.reform and current_order.pivot_return_angle == 0.0
		_advance_order_tree(leaf)
		move_target = active_leaf().target_pos
		has_move_target = true


## Reform the ranks (a standalone, composable drill phase -- NOT part of the conversio
## primitive, which stays a pure in-place facing reversal): re-square the slot grid to the
## CURRENT heading by dropping the folded maneuver rotation, so soldier_world_slots lays the
## front rank -- always a full one, by block_slots' construction -- toward `facing` again.
## The bodies then march themselves onto the re-squared slots under the normal arrival
## dynamics, a countermarch: the depleted rank the flip left leading returns to the rear and
## a full one fronts the heading in its place. No body teleports, and nothing but the
## file-major DEPTH assignment is relabelled -- per-soldier identity, health and combat state
## are untouched, exactly as under a frontage reshape's own slot pairing.
##
## `hold_ground` re-squares to the SAME footprint without that traversal, for a caller that
## needs the fold dropped rather than the drill performed -- a post-turn re-square
## (an about-face or about-face+wheel) or a rally, where nothing ordered a countermarch and
## the fold is only bookkeeping the turn/flight left behind. Under the file-major layout the
## depth reflection is then cancelled per file by reversing each file's own rank order, so the
## men in a full-depth file stand on the ground they already hold and only the SHORT files --
## the ones the partial rear rank never reached -- step forward one rank pitch to close the line.
## The resulting grid is identical either way; only which man holds which slot differs, so this
## buys the same shape for a step instead of a march through the block.
## Default false: a deliberate countermarch drill keeps the full traversal.
##
## No-ops (returns false) when there is nothing to bring forward: the grid is already square
## to the heading (its front rank is full by construction), or it is flipped a half-turn but
## has NO partial rank -- a full grid is centre-symmetric, so the flip already fronts a full
## rank and a reform would only churn every man through the block for zero shape change.
## Returns true when a reform actually starts. The two half-turn early returns need the fold to
## measure +-PI:
## an about-face fold made by drills on top of a residue still has the residue to square, so it
## re-squares (returns true) even for a full grid or a single rank. A full grid then holds its
## ground whatever `hold_ground` says, as there is no countermarch to run.
##
## The ±PI case (an about-face fold) arms _formation_mirror_x rather than just dropping the
## fold: a plain rotation by the post-reform ang is a POINT reflection of the pre-reform grid
## (it would swap every soldier to the OPPOSITE FLANK, not just trade rank order -- see
## soldier_world_slots and the field doc), so the ±PI case needs the depth-only reflection
## that flag arms instead. Any other fold (a quarter-turn, e.g. a lateral-pivot move's TURN
## phase) keeps the plain drop: nothing but an about-face produces the point-reflection
## hazard the flag exists for. A fold whose drills net a half-turn (_drill_turn_fold) counts as
## an about-face fold too while it is nearer a half-turn than square, even off +-PI by a
## leftover snap-absorb residue; the residue is then squared by the same drop.
##
## The single-rank early-return above is scoped to the ±PI case specifically: a half-turn of
## a single centred rank really is a no-op (it's still the same row, just read backwards), but
## a QUARTER-turn is not -- the grid axis is genuinely rotated relative to facing even with
## only one rank, so it still needs _formation_angle dropped to re-square the line.
##
## `bodies_on_old_slots` says the men stand on the slots they held before this re-square, which
## is true only for the re-square that ends an in-place turn (the turn holds every man where he
## stands). arm_couple_transit needs it when an out-of-step assignment had to be re-dealt from
## the bodies and no pre-deal slots could be read: it then judges the walkers by where the men
## stand, which would flag every man of a block still braking out of a flight. Default false.
## `full_too` squares a half-turned full grid as well, which has no gap to tuck away: its files can fall back then.
func reform_ranks(hold_ground: bool = false, bodies_on_old_slots: bool = false, full_too: bool = false) -> bool:
	_absorbed_fold = 0.0   # the whole fold is squared here (or reads square), absorbed part too
	var angle: float = wrapf(_formation_angle, -PI, PI)
	if absf(angle) < 0.01:
		_drill_turn_fold = 0.0
		return false
	if absf(angle) > PI * 0.25:
		FilesLostPlaces.lose(self)   # turned about, or to a flank, no file knows the place it left
	var files: int = maxi(1, formation_files(soldiers))
	var is_quarter_fold: bool = absf(absf(angle) - PI * 0.5) < 0.01
	var is_half_fold: bool = absf(absf(angle) - PI) < 0.01
	# A half-turn of drill (an about-face, or two quarter-turns the same way) composed onto a
	# leftover snap-absorb fold lands off a half-turn: a -25 degree residue plus 180 folds to
	# 155. Dropping that fold swings the grid 155 degrees under the men, so it is reflected like
	# an about-face instead, which leaves only the residue's own 25 degrees to square. Only
	# while the fold is nearer a half-turn than square, though: past a 90 degree residue the
	# plain drop is the shorter swing (a 124 degree residue plus 180 drops by 56), and a fold
	# that measures a quarter keeps the quarter re-pair below.
	var drilled_half: bool = not is_half_fold and not is_quarter_fold \
			and absf(angle) > PI * 0.5 and absf(absf(_drill_turn_fold) - PI) < 0.01
	var is_about_face_fold: bool = is_half_fold or drilled_half
	# Turned about, the heads of an explicatio's intervals stand at its rear: the roles that
	# would undo it (explicatio_undoable) go, once no drill under way still reads them, on a full
	# grid too, where the reform below has nothing to re-deal.
	if is_about_face_fold and not explicatio_drill_active():
		_sim_soldier_role = PackedByteArray()
	# A single rank has no rear to tuck a gap into under a HALF-turn (its one rank IS the
	# fullest, and a half-turn of it is just a lateral mirror of the same centred row) --
	# but that's only true for the ±PI fold; any other fold still needs squaring below.
	if is_half_fold and not full_too and UnitFormation.ranks_for(soldiers, files) <= 1:
		return false
	if is_half_fold and not full_too and soldiers % files == 0:
		return false
	# A drilled half-turn on a full grid still has its residue to square, but nothing to bring
	# forward either, so it holds its ground: no countermarch runs, as none runs for the exact
	# half-turn above. (A single rank needs no such force: its slots have no depth, so the
	# depth reflection and its cancellation land every man on the same slot.)
	if drilled_half and soldiers % files == 0:
		hold_ground = true
	# This reform re-deals the slots, so any walker an earlier hold-ground re-square flagged is
	# now bound for a different slot: drop the old flags (the branch below re-arms its own).
	# The early returns above re-deal nothing, so they leave a walk in progress flagged.
	clear_couple_transit()
	# Past this point the reform re-slots the block (an about-face's depth reflection, or a
	# quarter-turn's re-square) -- the file-crossing traversal the standoff pass exists to
	# police, including the hasty variant's deferred call once the march that carried it
	# arrives (Unit._physics_process's _reform_on_arrival hand-off). The one exception is
	# the hold-ground about-face below, which cancels the reflection on the assignment
	# arrays: an exact one marches no body anywhere, so nothing crosses a file. A drilled
	# half-turn's residue does turn its men about the centre, but no window would watch that
	# either: while the mirror is armed and the bodies are still moving, SoldierBodies stands
	# the separation pass down as a deliberate pass-through, so a window could only run over
	# the block once it had already formed. Neither arms one.
	if not (hold_ground and is_about_face_fold):
		_arm_standoff_settle_window(_reform_timeout())
	# An about-face fold is reflected below, never proximity-paired, whatever turns made it.
	var drilled_quarter: bool = not is_about_face_fold \
			and absf(absf(_drill_turn_fold) - PI * 0.5) < 0.01
	# Where each man's slot stood before the re-deal, so a hold-ground re-square can tell
	# which men it actually sent somewhere (see arm_couple_transit). step() lays these slots
	# out every tick, so reading them here normally fills no cache that was not already filled.
	# The exception is a block whose assignment is out of step with its grid (a file count or
	# headcount changed since the last slot query, in any of the three layouts): reading its
	# slots would deal the assignment from the bodies before the mirror below is armed, while
	# the branch below must deal it after. That block skips the capture, and arm_couple_transit
	# judges the re-dealt slots against where the men stand instead (see its own doc).
	var slots_before := PackedVector2Array()
	if hold_ground and is_about_face_fold and not _slot_deal_pending(soldiers, files):
		slots_before = soldier_world_slots(soldiers)
	_formation_angle = 0.0
	_drill_turn_fold = 0.0
	# An about-face reflection toggles the mirror rather than setting it. A block that is
	# already mirrored (a second re-square inside one order, such as a queued leg's turn) has
	# its lateral axis reversed once already, so a second depth-only reflection takes it off
	# again, and any other fold leaves it standing. Setting it outright would instead flip
	# every off-centre man to the other flank whenever the two disagree.
	_formation_mirror_x = _formation_mirror_x != is_about_face_fold
	if is_quarter_fold or drilled_quarter:
		_pair_after_quarter_fold(soldiers)
	# The mirror reflects the grid in depth, which negates every man's slot depth while
	# leaving his lateral position alone. Reversing each file's own rank order cancels that
	# reflection, so a hold-ground reform re-squares to the same footprint without marching
	# the block through itself.
	# A squared block cancels the reflection on its OWN assignment array. It must not reach
	# either branch below: the square grid never touches the file arrays, so
	# _ensure_file_assignment here would commit a square-derived file count that nothing
	# invalidates when the unit later leaves square, and the row-major branch would commit
	# the same contaminated count one array over. Its grid comes from the same block_slots
	# generator, so the same cell pairing applies -- only which array holds it differs.
	if hold_ground and is_about_face_fold:
		if in_square():
			_apply_square_slot_reflection(soldiers, files)
		elif _effective_file_major_reform():
			# A file-count change no query has laid out yet is dealt from the live bodies here,
			# through the mirror armed above, so the deal already ranks each man by the ground
			# he holds. Reversing its ranks would reapply the reflection the deal has just
			# absorbed and walk men the block's depth, as for the row-major and square layouts
			# (_apply_row_slot_reflection). A reshape that finds too few bodies reads none and
			# keeps the reversal: it holds an index-order placeholder that the next query deals
			# again.
			if not _ensure_file_assignment(soldiers, files):
				_sim_soldier_rank = UnitFormation.reversed_ranks_within_files(
						_sim_soldier_file, _sim_soldier_rank)
				note_file_assignment_changed()
		else:
			# Row-major has no per-soldier depth array to reverse, so the same cancellation
			# is expressed as a slot pairing instead: each man takes the cell whose reflected
			# position is the one he already stands on. Composed onto whatever pairing is
			# already held (identity, normally) rather than overwriting it, so a second
			# hold-ground reform undoes the first exactly -- the pairing is an involution.
			_apply_row_slot_reflection(soldiers, files)
		# On an exact half-turn the full files keep their slots and the short files' slots move
		# up a rank, in every layout; a drilled half-turn's residue also swings every slot by the
		# residue. Keep the men whose slot moved out of the anchor
		# coupling until they arrive, so `position` holds the ground the rest of the block
		# holds. arm_couple_transit arms nothing for a block whose slots are centred on
		# `position` (a full grid squaring a residue), where the walk is symmetric and reads
		# no drift. Covers the drilled REFORM hold, the hasty variant's re-square on arrival
		# (which runs outside any hold) and a rally's re-square alike.
		arm_couple_transit(slots_before, _reform_timeout(), bodies_on_old_slots)
	_render_dirty = true
	return true


## Re-pair the men onto the grid a quarter-turn fold has just been squared to.
##
## Dropping a +/-PI/2 fold to 0 swings the slot grid a quarter-turn under the men, so the cell
## each man held now lies on another side of the block. Keeping the old pairing (soldier i in
## cell i for row major, the old file ids for file major) sends men marching through the block
## to reach it, and their centroid drifts off the order line while they do. Pairing from where
## they stand instead, by the same lateral-file rule a line-to-square reform uses, keeps
## each man near his cell. reform_ranks gates the call on a quarter-turn's origin as well as its
## angle: it re-pairs a fold within 0.01 rad of a quarter, or one whose drills net a
## quarter (_drill_turn_fold), so a drill composed onto a leftover snap-absorb fold (a 25 degree
## residue plus 90 lands at 115) is still re-paired. A fold whose last change was a snap-absorb,
## an absorbed combat re-face (_face_dir's absorb) or an engage re-face is not, unless it
## measures a quarter: those can be any angle, and re-dealing them by lateral order reshuffled
## blocks that were not crossing (68, 112 and 156 degree folds on two
## catalog clips), so that write drops the drill record (see _drill_turn_fold). An order to a
## block that is not marching, of a shape that suits it (_quarter_redeal_suits_shape), with such a
## fold within QUARTER_REDEAL_BAND of a quarter first moves the part off the quarter into the
## grid's lag (order_square_line), so the fold reform_ranks reads then measures a quarter and is
## re-paired at it, and the lag turns the rest out. Nor is an about-face
## fold, whatever turns made it: that one is reflected, not paired. A squared block keeps its own
## square assignment.
## A row-major unit with no bodies to read (far tier, not yet seeded) keeps its pairing; a
## file-major one gets _ensure_file_assignment's own no-body fill. A FILE_GROUP
## unit's files are re-dealt too: after a quarter-turn its old file groups run along the new
## heading, so keeping them would be the crossing this avoids.
func _pair_after_quarter_fold(count: int) -> void:
	if count <= 0 or in_square():
		return
	var files: int = maxi(1, formation_files(count))
	if _effective_file_major_reform():
		# An invalid file count reads as a reshape, which deals files and ranks from the
		# live bodies (or holds a placeholder until they exist).
		_file_assignment_files = -1
		_ensure_file_assignment(count, files)
		return
	var live: PackedVector2Array = _slot_frame_positions(count)
	if live.is_empty():
		return
	_sim_soldier_row_slot = UnitFormation.pair_slots_by_lateral_file(
			live, UnitFormation.slots(self, count), files)
	_row_slot_files = files
	_row_layout_files = files


## Take the lateral mirror off the grid without moving any man's slot: the slot map with the
## mirror armed and the one with it baked in agree for every soldier.
##
## The mirror negates each slot's local X before the block's rotation. Its exact equivalent
## without the flag is a lateral relabelling of the assignment, plus the frontage anchor
## shift negated, since the anchor is added in the same local frame the mirror reflects.
## Every assignment array that holds a pairing of the live count is relabelled, whether or
## not the live grid reads it right now, because a dormant one (the line pairing of a squared
## block) comes back into use later:
## - file major: file f becomes file (files - 1 - f), against the file count the ids were
##   dealt for. Ranks stay as they are, so each man keeps his depth, and
##   file_major_block_slots places file positions symmetrically.
## - row major and square: compose UnitFormation.lateral_reflection_pairing, over the
##   pairing's own file count, onto the held pairing. A row pairing of another length than
##   the block (a regiment-path casualty no query has closed up yet, or men appended that it
##   has not yet extended over) is relabelled over its own length, the grid its cells name, so
##   the close-up or extension that follows reads it in the new frame.
## No array holds the index-order layout a grid falls back to when its pairing is missing or
## out of sync: row major's identity grid (no pairing held, or a frontage change or a
## regiment-path casualty with no bodies to deal from), file major's
## index-order fill (a size mismatch at an unchanged frontage, such as that casualty), and
## the square's identity fill (no bodies to read). Those fills read _fallback_mirror_x
## instead, toggled here (see _fallback_assignment), so a fallback keeps every man on the
## flank the mirror had him on. A fallback that deals from the live bodies (a file-major
## reshape, a square re-pair) needs nothing: the bodies already stand where the mirrored
## slots put them.
func _bake_formation_mirror() -> void:
	if not _formation_mirror_x:
		return
	_formation_mirror_x = false
	_fallback_mirror_x = not _fallback_mirror_x
	frontage_anchor_offset = -frontage_anchor_offset
	var count: int = soldiers
	if _file_assignment_files > 0 and _sim_soldier_file.size() == count:
		for i in range(count):
			_sim_soldier_file[i] = _file_assignment_files - 1 - _sim_soldier_file[i]
		if keep_guide_file >= 0:   # the guide's file is relabelled with him
			keep_guide_file = _file_assignment_files - 1 - keep_guide_file
		note_file_assignment_changed()
	# Relabelled by its own length, like the row pairing below: a pairing a regiment-path loss
	# has left longer than the headcount is closed up from its cells on the next query
	# (_ensure_square_slot_assignment), so it has to be in the baked frame by then.
	var held_square: int = _sim_soldier_square_slot.size()
	if _square_slot_files > 0 and held_square > 0:
		_sim_soldier_square_slot = _composed_pairing(
				UnitFormation.lateral_reflection_pairing(held_square, _square_slot_files),
				_sim_soldier_square_slot)
	var held_rows: int = _sim_soldier_row_slot.size()
	if _row_slot_files > 0 and held_rows > 0:
		_sim_soldier_row_slot = _composed_pairing(
				UnitFormation.lateral_reflection_pairing(held_rows, _row_slot_files),
				_sim_soldier_row_slot)
	_render_dirty = true


## The standing frontage anchor shift in the unmirrored local frame: the frame resize grips
## and anchored file-doubling name their LEFT/RIGHT flanks in (local +X along the facing's
## right-hand file axis), and the value frontage_anchor_offset takes once the mirror is baked.
## Callers that compose a new anchored offset start from this, not from the raw field.
func unmirrored_anchor_offset() -> float:
	return -frontage_anchor_offset if _formation_mirror_x else frontage_anchor_offset


## The index-order layout a grid of `count` men on `files` files falls back to when no
## pairing is held: cell i for soldier i, laterally reflected while _fallback_mirror_x
## stands (see _bake_formation_mirror).
func _fallback_assignment(count: int, files: int) -> PackedInt32Array:
	if _fallback_mirror_x:
		var mirrored: PackedInt32Array = UnitFormation.lateral_reflection_pairing(count, files)
		if mirrored.size() == count:
			return mirrored
	return UnitFormation.identity_assignment(count)


## `pairing` applied after `held`: soldier i, who holds cell held[i], takes cell
## pairing[held[i]]. Both arrays are `pairing.size()` long.
func _composed_pairing(pairing: PackedInt32Array, held: PackedInt32Array) -> PackedInt32Array:
	var n: int = pairing.size()
	var out := PackedInt32Array()
	out.resize(n)
	for i in range(n):
		out[i] = pairing[clampi(held[i], 0, n - 1)]
	return out


## Cancel a hold-ground reform's depth reflection for the ROW-MAJOR layout, by composing the
## reflection's own cell pairing onto this unit's persistent slot assignment.
##
## The file-major branch cancels the same reflection by reversing each file's rank order, which
## it can do because that layout already carries a per-soldier depth. Row major carries nothing
## -- soldier i takes cell i -- so the cancellation has to name cells directly.
##
## COMPOSES rather than overwrites. A soldier currently holding cell `a[i]` stands on that
## cell's pre-reflection ground, so to keep standing there he must now hold the cell that
## inherits that ground, `pairing[a[i]]`. Overwriting with the bare pairing would instead be
## correct only from the identity layout, and would silently corrupt a unit that already holds
## one -- and since the pairing is an involution, composing also makes a second hold-ground
## reform undo the first exactly, which is what the maneuver means.
##
## The held assignment is first brought in step with the grid the way formation_slots() brings
## it (_ensure_row_slot_assignment: a file-count or headcount change is dealt from the
## bodies). One still out of sync after that (none held, or bodies that cannot be read)
## is treated as the fallback layout (_fallback_assignment: identity, or its lateral reflection
## after a baked mirror) rather than reinterpreted: its cell ids were computed against a grid
## that no longer exists. That is the same judgment formation_slots() makes when it declines to
## apply such an assignment, kept consistent here so the two never disagree about which layout
## is in force.
func _apply_row_slot_reflection(count: int, files: int) -> void:
	if count <= 0 or files <= 0:
		return
	var pairing: PackedInt32Array = UnitFormation.depth_reflection_pairing(count, files)
	if pairing.size() != count:
		return
	# A file-count or headcount change no query has laid out yet is dealt from the live bodies
	# first. That deal reads them through the mirror the caller armed a moment
	# ago, so it already lands each man on the ground he holds; composing the reflection onto
	# it would undo that and walk the block through itself in depth, as for the square (see
	# _apply_square_slot_reflection).
	if _ensure_row_slot_assignment(count, files, UnitFormation.slots(self, count)):
		return
	var held: bool = _sim_soldier_row_slot.size() == count and _row_slot_files == files
	var base: PackedInt32Array = _sim_soldier_row_slot if held \
			else _fallback_assignment(count, files)
	var out := PackedInt32Array()
	out.resize(count)
	for i in range(count):
		out[i] = pairing[clampi(base[i], 0, count - 1)]
	_sim_soldier_row_slot = out
	_row_slot_files = files


## Cancel a hold-ground reform's depth reflection for a SQUARED block, on the square's own
## per-soldier assignment (_sim_soldier_square_slot) rather than the row-major one.
##
## Same cancellation, same primitive, different array. The square grid is
## `block_slots(count, square_files(count), ...)` -- the very generator
## depth_reflection_pairing's derivation is stated against -- so the cell pairing that
## cancels the reflection for a row-major grid cancels it here unchanged. The pairing is
## exact integer arithmetic over (count, files) alone, so the square's differing pitch (it
## passes no separate rank_pitch, making depth equal file spacing) scales the geometry
## without touching which cell pairs with which.
##
## Only the ARRAY differs, and it has to: writing the row-major array for a squared unit
## would commit a square-derived file count into _row_slot_files, which is exactly the
## contamination the old `not in_square()` guard existed to prevent -- just moved one array
## over. Square keeps its own gap, as it always has.
##
## Re-pairs first rather than assuming an assignment is in hand, because
## _ensure_square_slot_assignment deliberately leaves _square_slot_files invalid (-1) on a
## tick whose body layer could not be read, so that a placeholder never satisfies its own
## early-out forever after. Composing onto that placeholder would defeat the very guard
## that keeps it re-pairable, and committing `files` alongside it would make the placeholder
## permanent -- strictly worse than the traversal being fixed here. So a still-invalid count
## after the ensure means the bodies genuinely cannot be read this tick, and the right answer
## is to leave the assignment alone and let the next in-sync query pair it properly.
##
## A rebuild that DOES succeed is the answer on its own, though, so the composition below is
## skipped in that case -- see the comment at that return for why composing onto a fresh
## pairing applies the reflection twice.
func _apply_square_slot_reflection(count: int, files: int) -> void:
	# One guard rather than two. depth_reflection_pairing returns an empty array for a
	# non-positive count or file count and an exactly-count-sized one otherwise, so a
	# separate `files <= 0` check ahead of it could never fail on its own -- it would be
	# unreachable, and so permanently uncovered. Comparing the size instead still bounds
	# the index read below if that contract ever loosens, and both ways in are reachable.
	var pairing: PackedInt32Array = UnitFormation.depth_reflection_pairing(count, files)
	if count <= 0 or pairing.size() != count:
		return
	# An assignment out of step with (count, files) is dealt again from the bodies here, even a
	# headcount change an ordinary query would close up from the cells: on a grid whose short
	# rank is centred, the reflection composed over a close-up sends the outer files' men the
	# whole depth of the block, where a deal from where the men stand sends none more than half
	# of it. The deal has then done this job. _slot_frame_positions reads the mirror that the
	# caller armed a moment ago, so a pairing computed from live bodies lands them in the frame
	# the render will actually use -- the depth reflection is baked into it. Composing again
	# would undo it and leave the bare lateral mirror standing, which walks the whole block
	# through itself: the exact defect this reflection exists to prevent.
	if _sim_soldier_square_slot.size() != count or _square_slot_files != files:
		_square_slot_files = -1
	var grid: PackedVector2Array = UnitFormation.block_slots(count, files, file_pitch_wu())
	if _ensure_square_slot_assignment(count, files, grid):
		return
	if _sim_soldier_square_slot.size() != count or _square_slot_files != files:
		return
	var out := PackedInt32Array()
	out.resize(count)
	for i in range(count):
		out[i] = pairing[clampi(_sim_soldier_square_slot[i], 0, count - 1)]
	_sim_soldier_square_slot = out


## True when every soldier body stands within REFORM_SETTLE_EPS of its formation slot --
## the ranks have re-formed. Trivially true before the bodies seed. Deterministic (pure
## positions, no RNG), so live play and replay agree tick for tick.
func _reform_bodies_settled(eps: float = REFORM_SETTLE_EPS) -> bool:
	var slots: PackedVector2Array = soldier_world_slots(soldiers)
	var n: int = mini(slots.size(), _sim_soldier_pos.size())
	for i in range(n):
		if _sim_soldier_pos[i].distance_squared_to(slots[i]) > eps * eps:
			return false
	return true


## Whether every man has come to his place on the slot grid, read off his own body the way
## SoldierKeepingGuide.arrived reads the guide's: he stands within one tick's step at the pace he
## closes on a place (jog_speed, SoldierBodies' arrival cap) of it, moving no faster than one
## tick of his body's acceleration can stop. The grid is read without the relief corridor, so
## no relief partner's live state enters it.
func _men_formed_on_grid(delta: float) -> bool:
	var slots: PackedVector2Array = soldier_world_slots(soldiers, false)
	var n: int = mini(slots.size(), mini(_sim_soldier_pos.size(), _sim_body_vel.size()))
	var reach: float = jog_speed * delta
	var stop: float = maxf(accel, SoldierBodies.BODY_ACCEL_FLOOR) * delta
	for i in range(n):
		if _sim_soldier_pos[i].distance_squared_to(slots[i]) > reach * reach \
				or _sim_body_vel[i].length_squared() > stop * stop:
			return false
	return true


## Safety timeout (seconds) for the post-about-face reform hold. Re-squaring a half-turned
## grid moves every slot to its point-reflection through the block centre, so the longest
## march any body makes in the countermarch is the block's full DIAGONAL (a corner man
## crosses both the width and the depth), and the slowest mover is a body stepping backward
## at the back-pace fraction of jog. Double that worst leg (the arrival ramps up from rest
## under bounded acceleration and decelerates to land, so the average pace runs well under
## the cap) and add a fixed buffer. The hold normally ends before this via
## _reform_bodies_settled -- the timeout only bounds a pathological hold (e.g. bodies
## jostled off their slots by a crowding friendly regiment). Derived from the unit's own
## shape and pace stats, no tuned magic number.
func _reform_timeout() -> float:
	return _reshape_timeout(formation_files(soldiers))


## Safety timeout for a reshape FROM a different starting file count (a form-up's frontage
## change, not the ±angle fold _reform_timeout's own callers use): the worst-case body travel
## is bounded by the OLD shape's own diagonal (a body starting at one extreme of the old grid)
## PLUS the NEW shape's diagonal (its target slot at the opposite extreme of the new grid), not
## just the new shape's diagonal alone -- a wholesale frontage change can relocate a body much
## further than a same-shape rank-swap ever would. Pass the file count captured just BEFORE
## set_frontage() ran; the current (post-change) shape is read directly off `self`.
func _reshape_timeout(old_files: int) -> float:
	var new_files: int = maxi(1, formation_files(soldiers))
	var new_ranks: int = UnitFormation.ranks_for(soldiers, new_files)
	var new_crossing: float = Vector2(
			float(maxi(0, new_files - 1)) * file_pitch_wu(),
			float(maxi(0, new_ranks - 1)) * rank_pitch_wu()).length()
	var old_crossing: float = 0.0
	if old_files != new_files:
		var old_ranks: int = UnitFormation.ranks_for(soldiers, maxi(1, old_files))
		old_crossing = Vector2(
				float(maxi(0, old_files - 1)) * file_pitch_wu(),
				float(maxi(0, old_ranks - 1)) * rank_pitch_wu()).length()
	var slowest: float = maxf(1.0, jog_speed * back_speed_fraction)
	return (old_crossing + new_crossing) / slowest * 2.0 + 1.0


## Notice a unit that was FIGHTING or ROUTING on its previous tick and no longer is, and
## arm the standoff watch for it: the melee press packs the block below pitch and a rout
## scatters it, so the bodies' walk back onto their slots crosses files exactly as a
## re-slot does. Runs on every live tick from _physics_process, ahead of the rout branch,
## so a routing tick records ROUTING and the rally is seen on the next tick.
func _arm_standoff_on_leaving_fight_or_rout() -> void:
	var prev: int = _standoff_prev_state
	_standoff_prev_state = state
	if state == prev:
		return
	if prev == State.FIGHTING or prev == State.ROUTING:
		_arm_standoff_settle_window(_reform_timeout())


## Arm (or extend) _standoff_settle_until_tick so SoldierBodies._separate_same_unit keeps
## running for `timeout_sec` more seconds -- called by every re-slot site (set_formation,
## set_frontage, reform_ranks) at the moment it actually moves bodies to new slots. Only
## ever moves the deadline forward: a second re-slot landing before the first one's window
## lapses (e.g. a frontage change during an in-progress reform) extends the watch instead of
## shortening it. Ceil'd up to whole ticks so a fractional-second timeout never rounds down
## to zero and skips the very tick it was armed for.
func _arm_standoff_settle_window(timeout_sec: float) -> void:
	var ticks: int = int(ceil(timeout_sec * float(SimClock.ticks_per_s)))
	_standoff_settle_until_tick = maxi(_standoff_settle_until_tick, Engine.get_physics_frames() + ticks)


## Hold `position` against the body-centroid coupling for `timeout_sec` more seconds (see
## _anchor_hold_until_tick). Only ever moves the deadline forward, like the standoff window.
func hold_position_anchor(timeout_sec: float) -> void:
	var ticks: int = int(ceil(timeout_sec * float(SimClock.ticks_per_s)))
	_anchor_hold_until_tick = maxi(_anchor_hold_until_tick, Engine.get_physics_frames() + ticks)


## True while a hold_position_anchor window is in effect.
func position_anchor_held() -> bool:
	return Engine.get_physics_frames() < _anchor_hold_until_tick


## Flag every man whose slot the re-deal moved by more than REFORM_SETTLE_EPS as in transit
## (see _couple_transit), for `timeout_sec` at most. `slots_before` is each man's slot just
## before the re-deal, or empty when the re-square had to re-deal an out-of-step assignment
## from the bodies. With it empty, each man's body stands in for his old slot only when
## `bodies_on_old_slots` says the men stand on them (the re-square that ends an in-place turn);
## otherwise nothing is armed. Called by a hold-ground about-face re-square. On an exact half-turn the
## full files keep their slots, so only the men of the short files are flagged. A block with a
## short rank has its slot centroid off `position`, and those men's walk moves the body
## centroid by a good fraction of a rank pitch; left in the drift average, it would drag
## `position` back to meet them and walk the full files off the ground they hold.
## Keyed on the slot moving, not on the man standing off it: a block rallying out of a flight
## re-squares while its men are still braking well off their slots, and that lag is exactly
## what the coupling has to keep following.
## Arms nothing when the new slots are centred on `position` (within
## COUPLE_TRANSIT_CENTRED_EPS): a full grid squaring a drilled half-turn's residue swings
## every slot, but symmetrically, so the walk reads no drift and the coupling can keep
## following any push.
## The flags are sized to the live soldier count, like the slots. During a regiment-path
## casualty's window (soldiers already dropped, body arrays not yet trimmed) couple() does
## not run, and the flags take effect once step() trims the arrays to match.
func arm_couple_transit(slots_before: PackedVector2Array, timeout_sec: float,
		bodies_on_old_slots: bool = false) -> void:
	clear_couple_transit()
	var slots: PackedVector2Array = soldier_world_slots(soldiers)
	var n: int = slots.size()
	if n == 0:
		return
	# With no pre-deal slots (the caller's assignment had to be re-dealt from the bodies, see
	# reform_ranks), judge the new slots against where the men stand, but only after an
	# in-place turn, which leaves them on the slots they held before it. A block braking out of
	# a flight stands off its slots, so every man would read as a walker: arm nothing then. A
	# regiment-path casualty trims the rear bodies, so the first `n` line up with the new slots.
	var reference: PackedVector2Array = slots_before
	if reference.size() != n:
		if not bodies_on_old_slots or _sim_soldier_pos.size() < n:
			return
		reference = _sim_soldier_pos.slice(0, n)
	var centroid := Vector2.ZERO
	for p in slots:
		centroid += p
	if (centroid / float(n)).distance_to(position) <= COUPLE_TRANSIT_CENTRED_EPS:
		return
	var flags := PackedByteArray()
	flags.resize(n)
	flags.fill(0)
	var any: bool = false
	for i in range(n):
		if reference[i].distance_squared_to(slots[i]) > REFORM_SETTLE_EPS * REFORM_SETTLE_EPS:
			flags[i] = 1
			any = true
	if not any:
		return
	_couple_transit = flags
	var ticks: int = int(ceil(timeout_sec * float(SimClock.ticks_per_s)))
	_couple_transit_until_tick = Engine.get_physics_frames() + ticks


## Flag every man as walking to his place (see _couple_transit), for `timeout_sec` at most:
## called by a change of width dealt by the lateral order (set_frontage), which gives the whole
## block new places at once. SoldierBodies.couple reads the block's ground off the men who
## stand on their places, and drops a man's flag the tick he does, so a man whose new place is
## the one he stands on is read from the start. The men on their way are held up by the comrades
## they meet, some far longer than others, so they say nothing of where the block stands:
## measured over the whole block, the last of them drew its grid to him. The grid being centred
## on `position` (arm_couple_transit) does not excuse this walk, since the waits are uneven.
func send_to_new_places(timeout_sec: float) -> void:
	_couple_transit = PackedByteArray()
	_couple_transit.resize(soldiers)
	_couple_transit.fill(1)
	_couple_transit_until_tick = Engine.get_physics_frames() \
			+ int(ceil(timeout_sec * float(SimClock.ticks_per_s)))


## True while _couple_transit flags `count` bodies and its deadline has not passed. A count
## that no longer matches (a casualty dropped a body and shifted the arrays) or a lapsed
## deadline clears the flags, so couple() falls back to its plain whole-regiment average.
func couple_transit_active(count: int) -> bool:
	if _couple_transit.is_empty():
		return false
	if _couple_transit.size() != count or Engine.get_physics_frames() >= _couple_transit_until_tick:
		clear_couple_transit()
		return false
	return true


## Drop every in-transit flag (see _couple_transit).
func clear_couple_transit() -> void:
	_couple_transit = PackedByteArray()
	_couple_transit_until_tick = -1


## The slots SoldierBodies.couple measures drift against during an in-place turn: `current`
## (this tick's slots) as they stood on the turn's first coupled tick, shifted by however far
## `position` has moved since. The first call of a turn (no capture yet, or a different turn's
## goal facing) captures `current` and returns it unchanged.
## Through the turn the men stand fast while the slots swing about `position`; against these
## captured slots the swing reads as no drift, while a push on the bodies still does.
## A casualty mid-turn must not recapture: by then the slots have swung, and the men still
## stand on the start grid. SoldierMelee.reap splices the dead man's slot out of the capture,
## like his body; the regiment-path casualty trims the rear bodies, so the capture trims its
## tail to match. Only a block that grew mid-turn recaptures.
func turn_start_slots(current: PackedVector2Array) -> PackedVector2Array:
	var leaf := active_leaf()
	var target: Vector2 = leaf.turn_target if leaf != null else Vector2.ZERO
	if not _turn_start_slots.is_empty() and target == _turn_start_target \
			and _turn_start_slots.size() > current.size():
		_turn_start_slots.resize(current.size())
	if _turn_start_slots.size() != current.size() or target != _turn_start_target:
		_turn_start_slots = current.duplicate()
		_turn_start_position = position
		_turn_start_target = target
		return current
	var shift: Vector2 = position - _turn_start_position
	var out := PackedVector2Array()
	out.resize(current.size())
	for i in range(current.size()):
		out[i] = _turn_start_slots[i] + shift
	return out


## Drop the turn's captured slots (see turn_start_slots). couple() calls it on every tick the
## unit is not turning, so the next turn captures afresh.
func clear_turn_start_slots() -> void:
	if not _turn_start_slots.is_empty():
		_turn_start_slots = PackedVector2Array()
		_turn_start_position = Vector2.ZERO
		_turn_start_target = Vector2.ZERO


## Advance an in-place turn one tick: rotate `facing` toward `target` at the drill rate and
## report whether it arrived this tick (snapping exactly onto the target so the completion step
## runs on an exact heading — the conversio's body reverse, the quarter-turn's offset settle).
## Shared by the conversio and the quarter-turn.
func _advance_turn(target: Vector2, delta: float) -> bool:
	_rotate_facing_toward(target, delta, CONVERSIO_TURN_RATE)
	if facing.dot(target) > 1.0 - 0.0001:
		facing = target
		return true
	return false


## Parent-local hinge point for a wheel to `dir` (-1 wheel-left / +1 wheel-right): the front of
## the standing flank file. The formation grid (soldier_world_slots) lays its local +X along the
## world direction `facing.rotated(PI/2 + _formation_angle)` and its front (local -Y) along
## `facing.rotated(_formation_angle)`, so the flanks sit ±half_width along the file axis and the
## front rank sits front_depth ahead along the front axis. `_formation_angle` is normally 0, but a
## completed quarter-turn leaves it non-zero (it absorbs the heading change to keep the slots put),
## so the axes MUST fold it in — otherwise a quarter-turn-then-wheel chain hinges about the wrong
## point and the "standing" flank doesn't hold. The offset puts the hinge at the standing file's
## leading man rather than the block centre, so the line pivots about its corner like a real hinge.
## Parent-local (like `_sim_soldier_pos`): built from `position` and used in arithmetic with the
## bodies. Pure of the turn's progress — a function of the CURRENT position/facing/shape — so the
## caller captures it once when the wheel is armed.
func _wheel_pivot_point(dir: int) -> Vector2:
	# The same current-grid file count as _front_depth/engaged_soldier_indices, so a
	# wheel hinges against the grid the regiment is actually laid out on.
	var files: int = formation_files(soldiers)
	var half_width: float = float(files - 1) * 0.5 * file_pitch_wu()
	var file_axis: Vector2 = facing.rotated(PI * 0.5 + grid_fold())   # slot-grid local +X direction
	var front_axis: Vector2 = facing.rotated(grid_fold())             # slot-grid local -Y (toward front)
	if front_axis.dot(facing) < -0.5:
		# A completed about-face folds _formation_angle to ±PI, which spins BOTH grid axes
		# 180°. The rectangular slot lattice is identical under that spin, but "front" and
		# "left/right" must stay facing-relative here: keeping the spun axes puts the hinge
		# at the rear corner of the OPPOSITE flank, and the whole block then wheels
		# backward around it instead of the standing flank's leading man holding ground.
		# Re-pick the lattice frame's other (facing-aligned) representative. The -0.5
		# threshold (not 0.0) keeps a quarter-turn fold (±PI/2) untouched even under
		# float noise -- its dot is zero only mathematically, and a sign-of-noise flip
		# here would mirror the tested chained-quarter-turn hinge at random.
		file_axis = -file_axis
		front_axis = -front_axis
	var flank: Vector2 = position + file_axis * (half_width * signf(dir))
	# The front rank sits ahead of the centre along the front axis by the block's front depth, so
	# the hinge is the leading man of the standing file (a door hinges at its edge post, not its mid).
	var ranks: int = int(ceil(float(soldiers) / float(maxi(1, files))))
	var front_depth: float = float(ranks - 1) * 0.5 * rank_pitch_wu()
	return flank + front_axis * front_depth


## Pure geometry for disengage()'s backward step: `step_distance` (default
## DISENGAGE_STEP_DISTANCE) straight opposite `unit_facing`, world space -- the same
## shape as Battle.nudge_offset's BACK case, kept as its own tiny static so the
## distance/direction math is directly unit-testable without a live battle (Unit.gd
## doesn't preload Battle.gd; see the NUDGE_*/ORDER_* mirror-constant comments above
## for why).
static func disengage_offset(unit_facing: Vector2, step_distance: float = DISENGAGE_STEP_DISTANCE) -> Vector2:
	var fwd: Vector2 = unit_facing.normalized() if unit_facing.length_squared() > 0.0001 else Vector2.UP
	return -fwd * step_distance


## Disengage and step back (melee maneuver): a controlled withdrawal a short
## distance to reset spacing, distinct from a full retreat/rout. Breaks contact with the
## unit's current opponent(s) and marches disengage_step_distance (default
## DISENGAGE_STEP_DISTANCE) straight back, holding facing the whole way -- the same "shuffle backward, don't pivot to face travel" style an
## arrow-key NUDGE back-step already uses (Order.new_nudge/NUDGE_BACK), just reachable from
## melee, where Battle._apply_order_cmd's own drill-step nudge deliberately refuses to fire
## on a FIGHTING unit ("don't yank a unit out of melee with a drill step"). No-op unless the
## unit is actually engaged right now -- an idle/marching unit already has the plain
## arrow-key back-step for repositioning, so this stays scoped to its one job: peeling a
## currently-fighting unit off its fight -- or under CHASE, whose whole point is to never
## let go of the unit's current foe (see the ORDER_CHASE doc comment above): a disengage
## there would just leave a stale NUDGE order parked forever, since the chase branch
## re-engages every tick regardless of has_move_target/target_enemy.
##
## The withdrawal needs no new combat mechanism: clearing target_enemy and committing a
## move order is already how ANY plain move order disengages a fighting unit (see _think()'s
## "Fight when in contact, UNLESS the player gave a plain move order with no explicit attack
## target" branch below) -- this method's whole job is driving that existing machinery from
## a dedicated, combat-legal trigger, exactly the way Battle._apply_order_cmd's general move
## dispatch already would if it weren't gated to non-FIGHTING units for NUDGE specifically.
## start_order_response(), called before the step is written, folds any in-flight engage
## re-face turn in where the men stand and settles the fold for the order, as a fresh order
## does elsewhere, so no extra settling is needed here. A fighting block is in contact, so
## its fold is kept for now and the step is validated in the folded grid it stands in; the
## re-square waits until the block has stepped clear (_square_fold_for_order), and when it
## runs the step's destination is validated again in the squared grid
## (_run_waiting_resquare). The enemy
## keeps swinging (with the flank/rear bonus) for as long as it can still reach the
## retreating line; that ongoing cost is the already-documented price of disengaging, not
## something this maneuver adds.
func disengage() -> void:
	if state != State.FIGHTING or order_mode == ORDER_CHASE:
		return
	set_current_order(Order.new_nudge(NUDGE_BACK))
	target_enemy = null
	support_target = null
	deploy_facing = Vector2.ZERO
	_reform_on_arrival = false
	ordered_facing = facing   # hold facing: step straight back, no pivot toward travel
	# Respond before the write, so the step is validated in the grid the block steps back in:
	# in contact, its folded grid, until the waiting re-square validates it again.
	start_order_response()
	move_target = position + disengage_offset(facing, disengage_step_distance)
	has_move_target = true


## Disengage with sacrifice (rearguard detachment): a deliberate rearguard
## trade-off where a front-line detachment splits off to stay engaged and screen the
## advancing enemy while the surviving main body steps back to safety. Reduces this
## unit's own soldier count and starts its retreat; does NOT spawn the rearguard itself
## (that needs a live Battle reference this class deliberately doesn't hold -- Battle
## calls Unit, never the reverse). Returns {"sacrifice_count": int, "delay_sec": float}
## so the caller (Battle._apply_order_cmd, at ORDER_DISENGAGE_SACRIFICE) can spawn it via
## Battle._spawn_rearguard_detachment with the delay this specific call actually used
## (the default, or a caller override) -- sacrifice_count is 0 (nothing to spawn) on
## every no-op guard below.
func disengage_with_sacrifice(step_distance: float = disengage_step_distance,
		sacrifice_frac: float = rearguard_sacrifice_frac,
		delay_sec: float = rearguard_delay_sec) -> Dictionary:
	if state != State.FIGHTING or order_mode == ORDER_CHASE or soldiers <= 1:
		return {"sacrifice_count": 0, "delay_sec": delay_sec}
	var sacrifice_count: int = maxi(1, int(round(float(soldiers) * sacrifice_frac)))
	# Cap below `soldiers` (not at it): the maneuver's whole point is a surviving main body
	# stepping back to safety, so the sacrifice must never annihilate the unit itself.
	sacrifice_count = mini(sacrifice_count, soldiers - 1)
	soldiers -= sacrifice_count
	var prev_foe: Unit = target_enemy
	set_current_order(Order.new_nudge(NUDGE_BACK))
	target_enemy = null
	support_target = null
	deploy_facing = Vector2.ZERO
	_reform_on_arrival = false
	ordered_facing = facing   # hold facing: step straight back, no pivot toward travel
	start_order_response()   # before the write, as in disengage()
	move_target = position + disengage_offset(facing, step_distance)
	has_move_target = true
	return {"sacrifice_count": sacrifice_count, "delay_sec": delay_sec, "target_enemy": prev_foe}


## Wheel (circumductio, Aelian/Asclepiodotus): the block swings about one fixed flank file like a
## door on a hinge, reorienting the whole line 90° to the left (`dir` = -1) or right (`dir` = +1)
## while preserving internal order. UNLIKE the quarter-turn — which turns every man in place and
## does not move the block — the standing flank file holds its ground and every other file marches
## an arc around it, so `position` slides along that arc as `facing` rotates. _advance_wheel
## rigidly rotates the centre and every soldier body about the hinge in lockstep, with the arrival
## term frozen (the same freeze the in-place turns use) so it doesn't fight the
## rigid rotation — the men swing to their new slots at velocity, no body teleports. A queue
## entry like the other drills (a WHEEL order created here, carrying the swing goal and the
## captured hinge); it no-ops unless the unit stands idle.
func wheel(dir: int) -> void:
	if dir == 0 or not _can_start("wheel"):
		return
	var order := Order.new_wheel(dir)
	order.pivot = _wheel_pivot_point(dir)
	order.turn_start_facing = facing
	order.turn_target = facing.rotated(signf(dir) * PI * 0.5)
	set_current_order(order)
	_start_atomic_response()


## Advance a wheel one tick: rotate `facing` toward the order's swing goal at the drill rate,
## then rigidly rotate the WHOLE regiment — the centre `position` and every soldier body — about
## the order's fixed hinge by the same increment. Because the slots (soldier_world_slots) are a
## rigid function of position + facing and the bodies are rotated by the same arc step, body and
## slot stay locked together through the swing: the standing flank man holds his ground, the far
## end sweeps, and no body teleports (each tick is a small arc step). SoldierBodies.step freezes
## the restoring force while the wheel swings (is_wheeling), so it doesn't fight this rigid
## rotation. Returns true on arrival (snapping facing exactly onto the goal). Velocities are
## rotated too, so any residual body motion carries through cleanly rather than snapping
## direction.
func _advance_wheel(delta: float) -> bool:
	var leaf := active_leaf()
	if leaf.is_moving_wheel:
		return _advance_moving_wheel(leaf, delta)
	var goal: Vector2 = leaf.turn_target
	var hinge: Vector2 = leaf.pivot
	var before: float = facing.angle()
	var rate: float = UnitManeuver.wheel_gait_rate(
			WHEEL_TURN_RATE, jog_speed, _wheel_outer_radius(hinge))
	_rotate_facing_toward(goal, delta, rate)
	var step: float = angle_difference(before, facing.angle())
	_wheel_from()
	position = hinge + (position - hinge).rotated(step)
	for i in range(_sim_soldier_pos.size()):
		_sim_soldier_pos[i] = hinge + (_sim_soldier_pos[i] - hinge).rotated(step)
		_sim_body_vel[i] = _sim_body_vel[i].rotated(step)
	_render_dirty = true
	if facing.dot(goal) > 1.0 - 0.0001:
		facing = goal
		return true
	return false


## Advance a MOVING wheel one tick (Unit.begin_moving_wheel): the same rigid-rotation
## kinematics as the standing wheel above -- the block (position + every soldier body)
## rotates about a hinge while facing tracks the same step -- but the hinge ITSELF
## translates forward first, at the unit's own live _current_speed along the reference
## direction captured when the wheel armed (leaf.wheel_translate_dir, the PRE-wheel
## facing). The offset each body rotates about the OLD hinge position; the rotated result
## is added onto the NEW (translated) hinge -- so the standing-flank soldier, whose offset
## from the old hinge is ~zero, ends up simply carried forward by the translation with no
## rotational contribution ("the pivot person keeps current pace while turning"), while
## every other file's motion is the vector sum of that same translation plus its own arc
## term -- automatically faster than the hinge file, with no separate per-file speed
## formula needed (the issue's own "outer ranks accelerate temporarily").
##
## Progress is tracked by leaf.wheel_turn_remaining -- signed radians still left to sweep
## -- rather than the standing wheel's "how close is facing to the goal vector" check: a
## goal-vector proximity check cannot tell a sweep that has genuinely completed from one
## still mid-swing on the long way around (a sweep past 180° can pass close to the goal's
## own bearing well before it is actually done), where a monotonically-shrinking remaining
## angle always reaches exactly zero only once the full requested rotation has run.
##
## Rate-capped by MOVING_WHEEL_TURN_RATE against the unit's own SPARE pace headroom
## (move_speed minus the hinge's own live _current_speed), not jog_speed the standing wheel
## uses (see begin_moving_wheel's doc) -- the moving wheel is a full-tilt cavalry maneuver,
## so its outer file is expected to run faster than a standing wheel's. The rotational arc
## term alone is what wheel_gait_rate bounds; a body's TOTAL speed is that arc term plus the
## hinge's own translation (vector sum -- see the class doc above), and by triangle
## inequality the sum of two vectors never exceeds the sum of their magnitudes, so capping
## the arc term at (move_speed - _current_speed) guarantees no body's combined speed ever
## exceeds move_speed even at the worst-case instant the two happen to align (a real
## super-physical-check violation would otherwise show up exactly where a wide/cruising
## block's arc term and hinge translation both point the same way mid-swing). A unit
## already at (or very near) full sprint when the wheel arms is left very little rotational
## headroom -- physically apt: a horse already at a full gallop cannot ALSO carve a sharp
## turn without slowing first, the same reason a real cavalry wheel at speed reads as
## deliberate, not instantaneous.
##
## Keeps the unit reading as MOVING (not IDLE, unlike the standing wheel -- the whole point
## is that it keeps advancing) and sets _moved_last_frame each tick, the same bookkeeping
## _move_to itself performs, so the per-tick idle-coast decay in _physics_process never
## fires mid-swing. _approach_velocity is zeroed, not fed a live travel vector, for a subtle
## but important reason: SoldierBodies.step() already treats is_maneuver_turning() (which
## is_wheeling() feeds) as "freeze the arrival term, but still apply _approach_velocity as
## feed-forward" -- exactly right for the standing wheel and the in-place turns, where
## _approach_velocity is already ~zero (they only ever arm from a standstill), but this
## maneuver's translation motion is already fully and exactly applied above via the rigid
## rotation -- a nonzero _approach_velocity here would double-count that same translation
## through SoldierBodies.step()'s own feed-forward on the same tick, measurably outrunning
## the gait cap above despite it being computed correctly.
func _advance_moving_wheel(leaf: Order, delta: float) -> bool:
	var rate: float = _moving_wheel_rate(leaf.pivot)
	var max_step: float = rate * delta
	var step: float = clampf(leaf.wheel_turn_remaining, -max_step, max_step)
	leaf.wheel_turn_remaining -= step
	facing = facing.rotated(step)
	var hinge_old: Vector2 = leaf.pivot
	var hinge_new: Vector2 = hinge_old + leaf.wheel_translate_dir * (_current_speed * delta)
	leaf.pivot = hinge_new
	_wheel_from()
	position = hinge_new + (position - hinge_old).rotated(step)
	for i in range(_sim_soldier_pos.size()):
		var p: Vector2 = _sim_soldier_pos[i]
		_sim_soldier_pos[i] = UnitManeuver.bounded_wheel_carry(p,
				hinge_new + (p - hinge_old).rotated(step),
				_sim_body_vel[i], move_speed * superphysical_speed_frac, delta)
		_sim_body_vel[i] = _sim_body_vel[i].rotated(step)
	state = State.MOVING
	_moved_last_frame = true
	_approach_velocity = Vector2.ZERO
	_render_dirty = true
	var arrived: bool = absf(leaf.wheel_turn_remaining) < 0.0001
	if arrived:
		facing = leaf.turn_target   # snap exactly onto the captured goal, absorbing float drift
	return arrived


## Note where the men stand as the wheel is about to carry them: each steps along the arc from there, and
## a body in his way stops him as it stops any other step (PushBackUnits.gather).
func _wheel_from() -> void:
	_pos_before_wheel = _sim_soldier_pos.duplicate()


## The farthest soldier's distance from the wheel's hinge — the radius that paces the whole
## swing (UnitManeuver.wheel_gait_rate). Read from the LIVE bodies, not the slot grid, so a
## body still out of place (or a block thinned by casualties mid-swing) paces the wheel by
## where the men actually stand; under the wheel's own rigid rotation each body's distance to
## the hinge is invariant, so the value stays steady through the swing. Falls back to the
## formation slots when the bodies haven't seeded (a bare unit in a headless test).
func _wheel_outer_radius(hinge: Vector2) -> float:
	var max_sq: float = 0.0
	for p in _sim_soldier_pos:
		max_sq = maxf(max_sq, hinge.distance_squared_to(p))
	if max_sq > 0.0:
		return sqrt(max_sq)
	for s in soldier_world_slots(soldiers):
		max_sq = maxf(max_sq, hinge.distance_squared_to(s))
	return sqrt(max_sq)


## Complete a WHEEL leaf that just finished its swing: clear its turn goal, then hand off.
## A standalone wheel drill (no parent -- the V/Q/E-style case) just retires outright, the
## same as before this leaf/active_leaf split existed. A wheel spliced into an about-face +
## wheel + march composite (Unit.begin_about_face_with_wheel) instead advances the order tree
## onto the march leaf and commits it immediately -- the same turn-to-march handoff
## _finish_order_turn's own about-face completion uses, just triggered from the wheel's own
## completion site since is_order_turning() explicitly excludes WHEEL leaves (a wheel is never
## routed through _finish_order_turn). Reforms on arrival (like a plain rear move's own
## default, un-checked case) since the composite's opening about-face leaves the same
## partial-rank-at-front state a plain rear move does -- the wheel itself is a rigid rotation
## that doesn't touch which rank leads. A MOVING wheel (Unit.begin_moving_wheel) has no
## opening about-face -- no rank was ever flipped to the rear, so there is nothing to bring
## back to the front -- so it skips the forced reform-on-arrival entirely, marching straight
## on with no halt at either end of the maneuver.
func _finish_wheel() -> void:
	var leaf := active_leaf()
	leaf.turn_target = Vector2.ZERO
	if leaf.parent == null:
		retire_current_order()
		return
	_reform_on_arrival = not leaf.is_moving_wheel
	_advance_order_tree(leaf)
	move_target = active_leaf().target_pos
	has_move_target = true


## The way body `index` is turned; the unit heading for an out-of-range index (so
## callers never index past a mid-resize array).
func soldier_facing(index: int) -> Vector2:
	return BodyTurn.of(self, index)


## Half-extent of the seeded soldier block around the regiment center: the
## containment radius the parallel layer must stay within while the regiment
## circle is authoritative. Reuses the render's block-extent math.
## Uses the BASE grid (no relief-corridor widen) so extent queries that feed the
## corridor's own spread gate cannot recurse through formation_slots.
func soldier_block_extent() -> float:
	return SoldierFlock.compute_extent(self, formation_slots(soldiers, false))


## Per-axis counterpart to soldier_block_extent(): (half-width, half-depth) of the seeded
## soldier block in its own LOCAL frame (files along x, ranks along y). Lets a caller bound
## the block's reach along one specific direction (soldier_block_world_angle() gives the
## rotation to express that direction in) instead of every direction via the circumradius.
func soldier_block_half_extents() -> Vector2:
	return SoldierFlock.compute_half_extents(self, formation_slots(soldiers, false))


## The soldier block's current world-space rotation: the same facing + in-progress-maneuver
## formula soldier_world_slots() rotates its local slots by, factored out so a caller
## working with soldier_block_half_extents() (also local-frame) can convert a world
## direction into that same local frame without duplicating the formula.
func soldier_block_world_angle() -> float:
	return facing.angle() + PI * 0.5 + grid_fold()


## The render block's current half-size: the cached extent _process maintains as
## the block forms and takes casualties (what _draw sizes the state ring and
## bars to). Unlike soldier_block_extent(), this returns the maintained field rather than a
## fresh recompute, so what is placed by it matches the drawn block.
func render_block_extent() -> float:
	return _block_extent


## The slot grid's own centre in the block's LOCAL frame: the standing frontage
## anchor shift for the wide-line formations, and ZERO for SQUARE/SCHILTRON --
## formation_slots ignores the anchor there (block_slots centres the ring on
## `position`) while nothing clears frontage_anchor_offset on entry, so a squared
## block must read as centred even when a stale offset still stands. Single source
## for block_centre_offset and the chrome-extent measurements, so the two can't
## disagree about where the grid actually sits.
func _slot_anchor_centre() -> Vector2:
	if frontage_anchor_offset == 0.0 or in_square():
		return Vector2.ZERO
	return Vector2(frontage_anchor_offset, 0.0)


## Report this block's live MeleeFrontGeometry.query_extension to the frame's grid, so a
## front-line lookup that runs after a mid-tick deepening widens enough to find it (see
## SpatialHash.refresh_query_extension). A no-op without a current grid.
func note_front_depth() -> void:
	if SpatialHash.is_current(Engine.get_physics_frames()):
		SpatialHash.note_query_extension(MeleeFrontGeometry.query_extension(self))


## The point to face and press toward against `enemy` in melee contact: this unit's position
## plus the gap MeleeFrontLine measures the pair on (MeleeFrontLine.toward). For an anchored
## frontage in frontal or side contact with `enemy` that gap runs between the two blocks' men; otherwise
## it is the positions' own gap, and the point is the enemy's position.
func contact_point(enemy: Unit) -> Vector2:
	return position + MeleeFrontLine.toward(self, enemy)


## World-aligned offset of the soldier block's footprint centre from `position`: the
## standing frontage anchor shift (an asymmetric explicatio/duplicatio, or a
## flank-anchored grip resize), expressed through the same local-to-world mapping
## soldier_world_slots applies to the slots themselves (mirror fold, then the block's
## world rotation). ZERO for a centred block. Chrome that frames the block -- the
## state ring, stat bars, flag, shadow, and resize grips -- centres
## here rather than on `position`, which a standing offset leaves sitting off-centre
## inside the block's true footprint.
func block_centre_offset() -> Vector2:
	var local: Vector2 = _slot_anchor_centre()
	if local == Vector2.ZERO:
		return Vector2.ZERO
	if _formation_mirror_x:
		local.x = -local.x
	return local.rotated(soldier_block_world_angle())


## Live world positions of this unit's soldiers. Reads `_sim_soldier_pos` when populated
## (close tier and active sim), or falls back to `soldier_world_slots(soldiers)` (far tier
## or unseeded state).
func soldier_world_positions() -> PackedVector2Array:
	if not _sim_soldier_pos.is_empty():
		return _sim_soldier_pos
	return soldier_world_slots(soldiers)


## Distance-squared from `world_pos` to this unit's pickable body (soldiers, formation block,
## and regiment center), or -1.0 if `world_pos` does not hit the unit.
## When `world_pos` falls within any soldier's marker (+pad), inside the formation block
## (+pad), or within the regiment center radius (+pad), returns the squared distance to the
## nearest hit element so SelectionManager can tiebreak overlapping candidates.
func pick_distance_squared(world_pos: Vector2, pad: float = 6.0) -> float:
	if state == State.DEAD or soldiers <= 0:
		return -1.0
	var is_hit: bool = false
	var min_dist_sq: float = INF

	# 1. Regiment center disc
	var d_center_sq: float = global_position.distance_squared_to(world_pos)
	var center_hit_r: float = RADIUS + pad
	if d_center_sq <= center_hit_r * center_hit_r:
		is_hit = true
		min_dist_sq = d_center_sq

	# 2. Formation block oriented bounding box
	var files: int = formation_files(soldiers)
	var ranks: int = UnitFormation.ranks_for(soldiers, files)
	var mark_r: float = soldier_body_radius()
	var half_w: float = float(maxi(0, files - 1)) * 0.5 * file_pitch_wu()
	var half_d: float = float(maxi(0, ranks - 1)) * 0.5 * rank_pitch_wu()
	var ext: Vector2 = Vector2(half_w + mark_r + pad, half_d + mark_r + pad)
	var b_center: Vector2 = global_position + block_centre_offset()
	var b_angle: float = soldier_block_world_angle()
	var rel: Vector2 = (world_pos - b_center).rotated(-b_angle)
	if absf(rel.x) <= ext.x and absf(rel.y) <= ext.y:
		is_hit = true
		var d_block_sq: float = rel.length_squared()
		if d_block_sq < min_dist_sq:
			min_dist_sq = d_block_sq

	# 3. Individual soldier markers
	var mark_hit_r: float = mark_r + pad
	var mark_hit_r_sq: float = mark_hit_r * mark_hit_r
	var poses: PackedVector2Array = soldier_world_positions()
	for p in poses:
		var gp: Vector2 = global_position + (p - position)
		var d_sq: float = gp.distance_squared_to(world_pos)
		if d_sq <= mark_hit_r_sq:
			is_hit = true
			if d_sq < min_dist_sq:
				min_dist_sq = d_sq

	return min_dist_sq if is_hit else -1.0


## Whether this unit's pickable body or flag intersects or is enclosed by `rect`.
## Matches the criteria for drag-box selection.
func intersects_rect(rect: Rect2) -> bool:
	if state == State.DEAD or soldiers <= 0:
		return false
	if rect.has_point(global_position):
		return true
	var mark_r: float = soldier_body_radius()
	var grown_rect: Rect2 = rect.grow(mark_r)
	for p in soldier_world_positions():
		var gp: Vector2 = global_position + (p - position)
		if grown_rect.has_point(gp):
			return true
	var flag_center: Vector2 = global_position \
			+ UnitSprites.standard_bounds(render_block_extent(), block_centre_offset()).get_center()
	if rect.has_point(flag_center):
		return true
	var b_center: Vector2 = global_position + block_centre_offset()
	if rect.has_point(b_center):
		return true
	return false


## Seed the parallel soldier-body layer from the current formation. Deterministic
## and side-effect-free beyond `_sim_soldier_pos`. Read by the global separation
## pass and the flock render (phase 3), but NOT by gameplay (the regiment circle
## stays authoritative), so it changes no combat/movement/morale outcome.
func seed_sim_soldiers() -> void:
	SoldierBodies.seed(self)


## Advance this regiment's persistent soldier bodies one fixed step. The dynamics
## live in SoldierBodies.step (the engaged front ranks arrive at their slots under
## bounded force and hold displacement; the unengaged bulk tracks its moving slots).
func step_sim_soldiers(delta: float) -> void:
	SquaresFirst.step(self)
	_advance_explicatio_drill()
	_turn_men_to_their_fronts(delta)
	SoldierBodies.step(self, delta)
	BodyTurn.step(self, delta)


## While a duplicatio whose men face about holds their facings (_duplicatio_facing_owned), each
## man turns at CONVERSIO_TURN_RATE toward the way he faces: about, if he went up an interval and
## has not yet taken his station (DuplicatioMarch.faces_about), else the block's front. Once every
## man faces the front again the facings go back to the block's heading (release_soldier_facing),
## the drill over or not.
func _turn_men_to_their_fronts(delta: float) -> void:
	if not _duplicatio_facing_owned:
		return
	if not _per_soldier_facing:
		_duplicatio_facing_owned = false   # another hand took the facings back
		return
	var n: int = _sim_soldier_facing.size()
	var all_front: bool = true
	for i in range(n):
		var about: bool = i < _duplicatio_returning.size() and i < _explicatio_following.size() \
				and DuplicatioMarch.faces_about(_duplicatio_march, _duplicatio_returning[i] == 1,
				_explicatio_following[i] == 1)
		var wanted: Vector2 = -facing if about else facing
		_sim_soldier_facing[i] = DuplicatioMarch.turn_toward(_sim_soldier_facing[i], wanted,
				CONVERSIO_TURN_RATE * delta)
		all_front = all_front and _sim_soldier_facing[i].dot(facing) > 1.0 - 1e-6
	if all_front:
		_duplicatio_facing_owned = false
		release_soldier_facing()


# --- Individual-soldier simulation: engaged tier --------------------------
# The expensive per-soldier work (the friendly-avoidance steering pass and per-soldier
# melee) runs only for *engaged* soldiers — the front ranks of a regiment in (or just out
# of) melee — while the unengaged bulk keeps following its formation slot cheaply. This is
# the level-of-detail split from docs/individual-collision-design.md: it bounds the work
# to ~the contact faces rather than every soldier on the field. The steering pass is
# global across all regiments (see Battle's per-tick soldier orchestration and
# SoldierSteering), so friendly front ranks avoid each other across regiment lines.

# A regiment is "engaged" while FIGHTING and for ENGAGED_LINGER seconds after, so
# the tier boundary has hysteresis and soldiers don't flap between full-sim and
# formation-follow at the threshold. The front engaged_ranks() worth of ranks run the
# full pass -- see that function's own doc comment for why it isn't a flat constant.
const ENGAGED_LINGER: float = 0.5

# Cap on engaged_ranks()'s reach-derived depth (below), so a hypothetical future
# long-reach weapon can't blow the engaged tier -- and every per-tick pass gated on it
# (SoldierSteering, SoldierEnemyContact, SoldierMelee) -- out to dozens of ranks. A spear
# (reach 48wu) at the historical 9wu rank pitch already computes to 6 ranks, so this cap
# doesn't bind for any current loadout; it exists purely as a future-proofing ceiling.
const ENGAGED_RANKS_CAP: int = 6

# Ceiling on body_tier_ranks()'s geometry-derived depth, mirroring ENGAGED_RANKS_CAP's role
# for engaged_ranks(): a future formation with an extremely compressed rank pitch can't blow
# the body-dynamics tier out to arbitrary depth. No current loadout/formation reaches it
# (TESTUDO, the tightest, computes to 2).
const BODY_TIER_RANKS_CAP: int = 3

# Soldier->regiment coupling (phase 5): each tick the regiment center slides a fraction
# FOLLOW_RATE*delta of the way toward its soldiers' centroid (geometric decay, stable for
# FOLLOW_RATE*delta < 1; ~10%/tick at 60 Hz). The step is capped at MAX_FOLLOW_SPEED*delta
# so the center can never teleport -- it only ever moves at a bounded velocity, like the
# soldier bodies. During a clean march the bodies stand only the march's own step ahead of
# their slots, which couple() leaves out, so the drift is ~0 and the coupling is silent; it
# activates only when bodies are pushed off formation.
#
# MAX_FOLLOW_SPEED must exceed the fastest a regiment can advance (CHARGE_REFERENCE_SPEED
# 170, up to ~1.3x that under a wedge-charge bonus) -- otherwise the cap is structurally
# incapable of ever correcting a real, sustained drift, no matter how strong the soldier-
# level contact resistance holding the bodies back is: a velocity-only soldier push
# against a bounded, too-low coupling cap can never counteract a full-speed _move_to
# charge. Set comfortably above any charge pace so SoldierEnemyContact's real contact
# impulses can actually win: once a braced line's bodies hold position while _move_to
# keeps advancing regardless, the resulting drift correction here outpaces the runaway,
# so `position` settles back onto where the bodies actually are -- the regiment visibly
# arrests on contact instead of riding through it.
const FOLLOW_RATE: float = 6.0
const MAX_FOLLOW_SPEED: float = 300.0

# > 0 while engaged; FIGHTING refreshes it, otherwise it decays on the fixed tick.
var _engaged_linger: float = 0.0


## Advance the engaged-tier latch. Deterministic — driven by combat state and the
## fixed-step delta, never wall-clock — so it reproduces on replay.
func tick_engaged(delta: float) -> void:
	if state == State.FIGHTING:
		_engaged_linger = ENGAGED_LINGER
	else:
		_engaged_linger = maxf(0.0, _engaged_linger - delta)


## True while this regiment is in the engaged tier (its front ranks run the full
## per-soldier pass). Reads the latch OR the live FIGHTING state, matching
## ENGAGED_LINGER's stated contract ("engaged while FIGHTING and for ENGAGED_LINGER
## seconds after"). The latch alone cannot express the "while FIGHTING" half on the
## opening tick: _physics_process runs _think() -- which is where a unit enters
## FIGHTING and lands its first strike -- BEFORE tick_engaged() arms the latch. Reading
## state directly closes that one-tick hole, so a unit that is fighting right now counts
## as engaged for the strike it is making right now, and melee casualties resolve per
## soldier from the first blow instead of falling through to the regiment formula.
func is_engaged() -> bool:
	return _engaged_linger > 0.0 or state == State.FIGHTING


## Battle AI phase 4 (docs/battle-ai-design.md): whether the player has delegated this unit to
## an AI subcommander group. A function of player_group_id only -- see its own doc comment.
func is_delegated() -> bool:
	return player_group_id != UNDELEGATED


## Whether this unit is assigned to the front line (line_index == 0).
func is_front_line() -> bool:
	return line_index == 0


## Whether this unit is assigned to a reserve/rear line (line_index > 0).
func is_reserve_line() -> bool:
	return line_index > 0


## How braced (set to receive) this regiment's soldiers are, in [0, 1], graded per
## docs/combat-model.md's `br` formula. A regiment engaged and not skirmishing
## is "at attention" -- some footing, not fully set. Being under way (current_speed > 0)
## costs footing: a body still translating can't plant. Holding ORDER_BRACE, once genuinely
## stationary for BRACE_SETTLE_TIME (this is the doc's T_post -- "you must be set before it
## arrives," not an instant switch), adds the full braced bonus. A tight formation adds a
## further margin (w_f in the doc). Front-facing is enforced at the call site
## (SoldierMelee's rearward file walk only buttresses front-facing blows), not here -- adding
## it here too would double-count it.
const BRACE_BASELINE_ENGAGED: float = 0.35  # br_0: merely engaged, not explicitly set
const BRACE_SET_BONUS: float = 0.65         # added once ORDER_BRACE has settled
const BRACE_TIGHT_BONUS: float = 0.15       # w_f: any close-order formation (is_tight_formation()) gets extra margin
const BRACE_MOTION_PENALTY: float = 0.5     # scaled by how fast the regiment is moving
const BRACE_MOTION_REF_SPEED: float = CHARGE_REFERENCE_SPEED
const BRACE_STILL_SPEED: float = 5.0        # wu/s; at or below this counts as "stationary"
const BRACE_SETTLE_TIME: float = 1.0        # seconds (T_post) held still+ordered before the bonus applies

# Seconds this regiment has been continuously stationary (current_speed <= BRACE_STILL_SPEED)
# while under ORDER_BRACE; resets the instant either condition breaks. Deterministic --
# driven by combat/movement state and the fixed-step delta, never wall-clock.
var _brace_settled_time: float = 0.0

func tick_brace_settle(delta: float) -> void:
	if order_mode == ORDER_BRACE and current_speed <= BRACE_STILL_SPEED:
		_brace_settled_time += delta
	else:
		_brace_settled_time = 0.0

func soldier_brace() -> float:
	if not is_engaged() or order_mode == ORDER_SKIRMISH:
		return 0.0
	var motion_term: float = BRACE_MOTION_PENALTY \
			* clampf(current_speed / BRACE_MOTION_REF_SPEED, 0.0, 1.0)
	var set_term: float = BRACE_SET_BONUS \
			if (order_mode == ORDER_BRACE and _brace_settled_time >= BRACE_SETTLE_TIME) else 0.0
	var tight_term: float = BRACE_TIGHT_BONUS if is_tight_formation() else 0.0
	return clampf(BRACE_BASELINE_ENGAGED + set_term + tight_term - motion_term, 0.0, 1.0)


## Indices of the engaged soldiers: the front engaged_ranks() ranks' worth of an engaged
## regiment, or none when it isn't engaged. `files*engaged_ranks()` (using `files` FROM
## THE SAME GRID the regiment is actually laid out on -- formation_files, not the
## wide-line frontage() a SQUARE unit no longer uses) sizes the selection, but WHICH
## soldiers fill it is read from LIVE positions (UnitFormation.live_front_indices), not
## the first files*engaged_ranks() array indices: the formation grid is rank-major at
## SPAWN (rank = index / files, rank 0 = front), but `SoldierMelee.reap()` splices dead
## soldiers out of the per-soldier arrays as casualties mount, shifting every later
## index down -- so "index i is rank i/files" goes stale the moment the first soldier
## dies, the same staleness `live_perimeter_indices` below documents for the SQUARE
## case. Selecting by live forward-projection instead keeps the chosen soldiers the
## ones actually closest to the enemy, regardless of how compacted the array has become.
##
## An omnidirectional formation (in_square()) has no single front to speak of --
## _face_for_action never turns it to bear on one attacker, since every side already
## stands ready -- so a fixed rank-0 wedge would sit at whatever direction the grid
## happened to be laid out on, unrelated to which side is actually under attack.
## It instead selects every LIVING soldier with a real enemy soldier currently within
## STRIKING distance -- either side's own reach counts (SoldierEnemyProximity.
## has_enemy_within), so a longer-reach soldier (e.g. a spear) is never dropped just
## because a nearer, shorter-reach enemy's OWN reach alone wouldn't close the gap; see
## its class doc for the cross-unit spatial hash this reads. Membership tracks actual
## multi-attacker contact instead of a fixed-size
## geometric guess. Sized by real contact, not `square_is_perimeter`'s ring
## count: under heavy multi-side pressure this can exceed the old ring size
## (more soldiers are genuinely in reach and should be able to fight), and it
## shrinks back down as contact eases. When nothing is currently within reach
## (freshly engaged, contact just broke, or an isolated no-enemy scenario),
## falls back to the live-position ring (UnitFormation.live_perimeter_indices)
## so an engaged unit still has *some* defenders selected rather than none --
## `square_is_perimeter`'s index-to-position mapping goes stale the moment
## `SoldierMelee.reap()` compacts the per-soldier arrays after a casualty, so
## the fallback reads `_sim_soldier_pos` directly rather than by slot index.
## Melee/contact resolution can then find a real target regardless of which
## side a foe closes on, even mid-battle with casualties already taken. Pure
## and deterministic -- `_sim_soldier_pos`/`_sim_soldier_hp` are this tick's
## frozen snapshot, and SoldierEnemyProximity's rebuild reads the same
## snapshot from every unit in the scene tree, no RNG, no wall-clock.
## Memoized per physics tick: this is called from several places (SoldierMelee.resolve for
## the attacker, SoldierSteering.accumulate, SoldierEnemyContact.accumulate,
## SoldierBodies.step, SoldierBodies.couple, and the engaged-highlight / strike-lunge
## draw), all of which can run within the same tick. Keyed by
## (Engine.get_physics_frames(), count, is_engaged()) rather than the frame alone: every
## caller always passes a freshly-read `_sim_soldier_pos.size()`, so if SoldierMelee.reap()
## splices a soldier out mid-tick (this unit was the DEFENDER in some other unit's strike,
## resolved earlier in this same tick's _physics_process pass), the next caller's `count`
## no longer matches the cached call's `count` and the cache misses -- recomputing against
## the current (post-reap) array rather than returning stale indices. The engaged bit is
## the same idea for the opening-tick latch: _compute returns empty while idle, then the
## unit enters FIGHTING and strikes later in the SAME physics frame. Without the bit, that
## first strike would reuse the idle empty set and land no per-soldier blows. No explicit
## reap() invalidation hook needed.
##
## The (frame, count) key is NOT enough on its own to cover every caller, though:
## SoldierBodies.step() calls this BEFORE it integrates this tick's body positions, while
## SoldierBodies.couple() (the last soldier-layer sub-step) calls it AFTER every unit's
## step() has already run -- so on a tick with no casualty (count unchanged), couple()'s call
## would otherwise hit the cache and silently reuse a selection computed from pre-integration
## positions instead of the just-integrated ones the unmemoized code always read. Every other
## caller (both SoldierMelee.resolve() calls, SoldierSteering.accumulate,
## SoldierEnemyContact.accumulate, and step()'s own internal call) genuinely shares one
## frozen snapshot -- `_sim_soldier_pos` as it stood at the end of the PREVIOUS tick's
## soldier-layer pass, since nothing between them writes to it. couple() passes
## `use_cache = false` to bypass the cache entirely (neither reads nor writes it) and always
## recompute against whatever `_sim_soldier_pos` holds at its own call time.
var _engaged_indices_cache: PackedInt32Array = PackedInt32Array()
var _engaged_indices_cache_frame: int = -1
var _engaged_indices_cache_count: int = -1
var _engaged_indices_cache_engaged: bool = false

## Persists SoldierBodies.step()'s engaged-body <-> canonical-target-slot PAIRING across
## ticks, so an engaged body's steering target stays fixed for a real reaction cadence
## (SoldierBodies.ENGAGED_TARGET_REASSIGN_TICKS) instead of being recomputed fresh every
## physics tick. An earlier fix stopped the target itself from being a stale post-casualty
## array index, but the target could still relocate by tens of world units tick to tick, as
## engaged_soldier_indices()'s live-position selection jostled by a soldier-width -- a body
## then chases the new target smoothly under bounded accel (no snap in the body's OWN
## motion), but a few ticks of otherwise-correct pursuit toward a discontinuously-relocated
## goal still reads as a sudden launch.
##
## Caches the ASSIGNMENT only -- parallel arrays of (engaged body index, canonical slot
## index) pairs -- not resolved positions. `SoldierBodies.step()` rebuilds its `target_slots`
## array fresh from the current tick's `slots` every tick regardless, so an unengaged body's
## target (and an engaged body's actual target POSITION, via `slots[canonical_idx]`) always
## tracks live formation state; only WHICH slot index a given engaged body is paired with
## is held fixed. Caching resolved positions here instead would freeze every unengaged
## body's target too, since `slots` shifts continuously as the unit marches, turns, or gets
## pushed by SoldierBodies.couple()'s own position-following.
##
## Index-aligned to `_sim_soldier_pos` as of the tick this was last (re)computed;
## SoldierBodies.step() forces an early recompute the moment the soldier count changes (a
## casualty spliced the arrays, so the cached indices no longer mean the same bodies) rather
## than waiting out the interval.
var _engaged_target_pairing_engaged: PackedInt32Array = PackedInt32Array()
var _engaged_target_pairing_canonical: PackedInt32Array = PackedInt32Array()
var _engaged_target_reassign_frame: int = -1
var _engaged_target_soldier_count: int = -1

func engaged_soldier_indices(count: int, use_cache: bool = true) -> PackedInt32Array:
	if not use_cache:
		return _compute_engaged_soldier_indices(count)
	var engaged: bool = is_engaged()
	# The front noted at this battle tick's soldier tick, less the men who fell since: the one its
	# melee strikes with, restored with the unit by a seek. It is read afresh only once the unit has
	# taken men in since (append_soldier_bodies), which leaves the count noted short.
	if engaged and _front_tick == SoldierFlight.tick and _front_count == count:
		return _front_at_act
	var frame: int = Engine.get_physics_frames()
	if _engaged_indices_cache_frame == frame and _engaged_indices_cache_count == count \
			and _engaged_indices_cache_engaged == engaged:
		return _engaged_indices_cache
	var result: PackedInt32Array = _compute_engaged_soldier_indices(count)
	_engaged_indices_cache = result
	_engaged_indices_cache_frame = frame
	_engaged_indices_cache_count = count
	_engaged_indices_cache_engaged = engaged
	return result


func _compute_engaged_soldier_indices(count: int) -> PackedInt32Array:
	if not is_engaged() or count <= 0:
		return PackedInt32Array()
	return _men_before_the_foe(count, facing)


## The men a foe meets: the ranks the men have in front of them and, in a block whose men have turned
## off its front, whoever behind those has a foe before him too: before him facing `toward`, or on any
## side of him when it is zero (MenAhead). A square: its threatened men.
func _men_before_the_foe(count: int, toward: Vector2) -> PackedInt32Array:
	var line: PackedInt32Array = _select_near_front_indices(count, near_front_forward(), -1,
			MenAhead.in_reach(self, count))
	return line if in_square() or not MenAhead.off_their_front(self) else MenAhead.with_foes_before(self, count, line, toward)


## Which of this regiment's own soldiers get soldier-level contact/melee resolution, for
## PHYSICAL COLLISION purposes -- gated on _in_enemy_contact (pure proximity) as well as
## is_engaged() (combat state), unlike engaged_soldier_indices() above (state only). See
## _in_enemy_contact's own doc comment: a unit "disengaging" under a plain move order still
## has soldiers whose BODIES must not walk through an enemy's, even though it isn't
## fighting (no melee/steering changes -- those stay on the state-gated function above, so
## disengaging still means no strikes exchanged and no combat morale loss). A body meets a foe on any
## side of it, so riders who turn to draw off as they strike home still meet the men they ride into.
## Deliberately NOT cached like engaged_soldier_indices(): its callers (SoldierEnemyContact.accumulate,
## OrderGuards.current_engaged_fraction, position_anchor_indices) are few per tick.
##
## A runner who only runs puts a formed unit in no contact (ManContact), so its men are not in this
## selection for him: what keeps his body off theirs is the push-back (PushBackUnits.resolve), which
## takes in every man of every unit.
func contact_soldier_indices(count: int) -> PackedInt32Array:
	if not (is_engaged() or _in_enemy_contact) or count <= 0:
		return PackedInt32Array()
	return _men_before_the_foe(count, Vector2.ZERO)


## Which of this regiment's own soldiers get ENGAGED BODY DYNAMICS in SoldierBodies.step()
## -- the same combat-state gate and the same near-front geometry as
## engaged_soldier_indices(), but scoped to BODILY contact depth (body_tier_ranks) rather
## than weapon-reach depth -- so a real unengaged bulk always remains.
##
## Why this is a SEPARATE selector rather than a reuse of engaged_soldier_indices(): the two
## answer different questions, and only one of them is about weapon reach.
##
## engaged_soldier_indices() answers "who can STRIKE", so engaged_ranks() derives its depth
## from the regiment's own reach -- correctly: a spear phalanx really does project six ranks
## of points into contact, and all six deal and take blows.
##
## SoldierBodies.step() asks something else: whose BODY is being shoved around by the enemy
## line. That is a question about body geometry, not reach -- a sixth-rank spearman strikes
## past five ranks of his own men without anything touching him -- so it takes
## body_tier_ranks() below. Answering it with reach conflates the two: a block shallower than
## its own reach depth (a 40-man, 9-file spear regiment is 5 ranks deep against an engaged
## depth of 6) has EVERY soldier "engaged", which is right for melee and wrong here, because
## step()'s engaged branch is written relative to an unengaged bulk -- see
## BODY_TIER_RANKS_CAP's neighbouring commentary and this function's callers.
##
## Same class of split as contact_soldier_indices() above: one selection geometry, several
## consumers, each with its own gate and its own depth.
##
## Deliberately NOT memoized the way engaged_soldier_indices() is, for the same reason
## contact_soldier_indices() isn't: that cache exists to spare its SEVERAL same-tick callers
## (SoldierMelee, SoldierEncirclement, OrderGuards -- SoldierBodies took the split below and
## no longer calls it) a repeat of one selection,
## whereas this has a single caller and so would compute exactly once per unit per tick with
## or without a cache. The cost this does add is that one bounded heap selection -- the same
## O(n log k) shape the melee tier's own selection already runs, and below the benchmark's
## noise floor in practice.
func body_tier_soldier_indices(count: int) -> PackedInt32Array:
	if not is_engaged() or count <= 0:
		return PackedInt32Array()
	return _select_near_front_indices(count, grid_front_forward(), body_tier_cap(count))


## How many ranks deep this regiment's soldiers are actually in BODILY contact with an enemy
## line pressed against its front -- as opposed to engaged_ranks()'s reach-derived "can strike"
## depth. Contact is a body-geometry question: a soldier is only shoved by what physically
## touches him, so the depth is how many ranks one body DIAMETER spans at this formation's own
## rank pitch. At the standard 0.45 m pitch a 0.45 m body spans exactly one rank -- only the
## front rank is in contact. A formation that compresses its ranks below a body diameter
## (SHIELD_WALL at 0.75, TESTUDO at 0.6) genuinely puts a second rank in contact, and this
## reports that; cavalry's roomy 3.0 m rank pitch keeps a 1 m horse to a single rank.
##
## Derived from the same dumped constants everything else in the soldier layer scales off, so
## a retune of body size or formation spacing retunes this with it rather than desyncing from
## a hand-picked rank count.
func body_tier_ranks() -> int:
	var diameter: float = soldier_body_radius() * 2.0
	return clampi(ceili(diameter / maxf(rank_pitch_wu(), 0.01)), 1, BODY_TIER_RANKS_CAP)


## The most soldiers body_tier_soldier_indices() may select: its body-contact depth in ranks,
## converted to a head count. Expressed as a COUNT rather than a rank depth so it also bounds
## Square/Schiltron's perimeter selection -- which has no rank concept -- on the same terms as
## the line grid's.
func body_tier_cap(count: int) -> int:
	var files: int = maxi(1, formation_files(count))
	return maxi(1, mini(count, files * body_tier_ranks()))


## Pure geometry: which near-front (or, in_square(), near-threat/perimeter) soldier
## indices to select, given this regiment already qualifies for soldier-level resolution.
## Shared by engaged_soldier_indices() (combat-state-gated), contact_soldier_indices()
## (proximity-gated) and body_tier_soldier_indices() (combat-state-gated, capped) so all
## three use identical selection logic -- only the GATE, the cap and the axis differ.
##
## `forward` is the axis a line ranks its men along (a square ignores it), and `in_line` how many
## men along it count, when that is not the engaged ranks of the grid's own front. The striking and
## contact sets take near_front_forward, the side the men face. The body-tier set keeps the grid's own
## front (grid_front_forward), as the position anchor does: both are read against the front places of
## the grid (canonical_target_slot_indices), and men of another side dealt those places would walk
## through their own block to them.
##
## `max_selected` bounds how many indices come back; -1 (the default) means "no bound", the
## historical behaviour every caller but body_tier_soldier_indices() still wants. A bound is
## applied by NARROWING the selection itself, not by trimming the result, so what comes back
## is still the most-forward (or, in square, most-exposed) soldiers rather than an arbitrary
## subset -- both underlying selections take the target count as an input.
func _select_near_front_indices(count: int, forward: Vector2,
		max_selected: int = -1, in_line: int = -1) -> PackedInt32Array:
	if in_square():
		MenAhead.look_round(self)
		var r: float = soldier_body_radius()
		var reach: float = soldier_reach()
		var threatened := PackedInt32Array()
		for i in range(count):
			if SoldierEnemyProximity.has_enemy_within(_sim_soldier_pos[i], team, r, reach):
				threatened.push_back(i)
		if not threatened.is_empty():
			# An unbounded caller takes the threatened set as-is. A bounded one narrows it
			# to its most exposed members -- but only ever WITHIN the threatened set, never
			# by re-selecting over the whole block. Under a one-sided press a square can
			# have far more soldiers in reach than the body tier admits, and ranking the
			# whole block by centroid distance there would return corner men with nothing
			# near them while dropping men actually in contact: the exact inverse of what
			# this selection means, and a violation of body_tier ⊆ engaged_tier.
			if max_selected < 0 or threatened.size() <= max_selected:
				return threatened
			return UnitFormation.most_exposed_among(
					_sim_soldier_pos, threatened, max_selected)
		var square_file_count: int = formation_files(count)
		var ring_size: int = 0
		for i in range(count):
			if UnitFormation.square_is_perimeter(i, count, square_file_count):
				ring_size += 1
		if max_selected >= 0:
			ring_size = mini(ring_size, max_selected)
		return UnitFormation.live_perimeter_indices(_sim_soldier_pos, ring_size)
	var cutoff: int = in_line if in_line >= 0 else mini(count, formation_files(count) * engaged_ranks())
	if max_selected >= 0:
		cutoff = mini(cutoff, max_selected)
	return UnitFormation.live_front_indices(_sim_soldier_pos, cutoff, position, forward)


## The direction the men who meet a foe (_men_before_the_foe) and the interior-strike footprint are
## ranked along: out of the side of the slot grid nearest the way the men face. Every man faces the
## heading (soldier_world_facings), so once they have turned in place against a foe on their flank or
## rear (an engage re-face, an about-face), that flank's files or the grid's rear rank are the line in
## front of them (MenAhead.quarters). The fold and the lag count only together, as the grid stands.
func near_front_forward() -> Vector2:
	return grid_front_forward().rotated(MenAhead.quarters(self) * PI * 0.5)


## The slot grid's own front along its depth axis, whichever way the men face: the heading
## turned by grid_fold (the fold plus any lag), the same rotation soldier_world_slots lays the
## grid out at, so it moves only when the grid does. An order's re-square that hands most of
## the fold to the lag in one tick leaves it where it was. What near_front_forward reads while the
## men face within half a quarter-turn of it, and what the position anchor
## (near_front_soldier_indices) and the body tier read at any turn.
func grid_front_forward() -> Vector2:
	return Vector2(0.0, -1.0).rotated(soldier_block_world_angle())


## True while the men have the slot grid's rear rank rather than its front before them, of the two:
## the grid's turn off the heading (grid_fold, the fold plus any lag) is past a quarter-turn, so
## the men, who face the heading, have the grid's rear rank in front of them. Read from the grid
## rather than the fold alone, so it agrees with grid_front_forward and does not flip when an
## order's re-square hands the fold to the lag in one tick while the grid stands still.
##
## It has no hysteresis. The lag turns tick by tick and closes onto the heading turned by the
## fold, so it carries the grid across the threshold only when the fold and the grid stand on
## opposite sides of a quarter-turn: an out-of-contact _reface on top of an engage fold near a
## quarter, for one, can flip the reversal as its lag closes. A lag is folded on contact, and in
## practice none flipped it: on the seed-0 catalog at 3183eecf the reversal, sampled once a
## tick, flipped 82 times on 42 blocks, on the same ticks and to the same values as when it read
## the fold alone (main ec95f85f), so none of those flips came from the lag turning. 18 came
## within 5 degrees of the threshold.
func near_front_reversed() -> bool:
	return absf(wrapf(grid_fold(), -PI, PI)) > QUARTER_TURN_PAST


## True while an in-place reshape or turn is actively changing what "the front" even means:
## an order-driven turn, a wheel, a reactive engage re-face (all three covered by
## is_maneuver_turning), or the interstitial reform hold a rear-move/about-face/form-up
## settles through before it commits. During any of these the live near-front membership has
## no stable answer yet -- a quarter-turn temporarily scatters bodies relative to the NEW
## heading, and a reform is, by definition, mid-refill of exactly the ranks a narrowed anchor
## would read -- so SoldierBodies.couple() falls back to the wider engaged-ranks selection
## (which averages the churn away) until the unit settles.
func _position_anchor_unstable() -> bool:
	return is_maneuver_turning() or _reform_holding()


## Depth (in ranks) the position anchor narrows the engaged selection to, once a regiment has
## settled (see _position_anchor_unstable) -- the ANCHOR_RANKS-worth of soldiers nearest the
## enemy, out of the full engaged_ranks() depth that fights/steers. Narrower than that so
## a casualty-thinned or knocked-back deeper rank pulls `position` around less than before,
## but deliberately NOT narrowed to a single rank: an earlier attempt at exactly one rank
## measurably re-aggravated the melee-lock swirl regression
## test_residual_melee_swirl_battle.gd guards against -- a matched, prolonged infantry clash
## pivoted ~38 degrees by tick 700, back near its pre-fix baseline, against the test's <28
## degree gate. A single live rank is too small a sample for the coupling average to damp the
## per-tick contact-torque noise SoldierEnemyContact already injects (see sparta.md's
## "melee-lock swirl" notes); two ranks keeps that test's margin while still excluding the
## deepest engaged rank from the anchor.
const ANCHOR_RANKS: int = 2


## Indices of the live near-front ranks (ANCHOR_RANKS-worth, narrower than the full engaged
## selection) -- the position anchor's counterpart to `engaged_soldier_indices` (which
## selects the whole engaged depth, `engaged_ranks()` ranks, for combat/steering scope). A real
## formation's position should read off its leading edge, not an average a casualty-thinned or
## knocked-back deeper rank can pull around -- see `SoldierBodies.couple()`, the only caller.
## Square/Schiltron has no single front to speak of (the ring wraps the whole block), so it
## returns empty there; the caller keeps using the existing perimeter-based contact selection
## for that formation instead. Live-position selection (UnitFormation.live_front_indices),
## same as engaged_soldier_indices, for the same reason: a casualty splices the per-soldier
## arrays, so a fixed-index "first N slots" reading would go stale the moment the array
## compacts.
##
## Gated on is_engaged() OR _in_enemy_contact, like contact_soldier_indices -- a regiment
## merely in physical contact (not fighting) still needs its position anchored on its real
## front-rank bodies, or couple() dilutes the anchor over the whole, mostly-static block the
## same way an earlier fix closed for a fighting regiment's kinematic charge (see
## docs/individual-collision-design.md's "Physical contact is proximity-based" section).
##
## A prior attempt at this exact gate widening made a live 900-tick battle regression test
## (test_collision_knockback_battle.gd) hang indefinitely and was reverted, un-root-caused.
## Re-verified before re-landing: the identical diff, run against the identical Godot 4.7.0
## build on both Windows and native Linux, passes that test AND the full 2642-test suite
## cleanly (under seven minutes, no hang) on both platforms. The original hang's cause was
## never identified -- most likely a platform/build-specific floating-point divergence this
## sim's own chaos-sensitivity is already documented to produce elsewhere (ANCHOR_RANKS'
## own docstring), not a deterministic property of this code. If a live-battle test in this
## family ever hangs again, that history is the first thing to revisit.
func near_front_soldier_indices(count: int) -> PackedInt32Array:
	if not (is_engaged() or _in_enemy_contact) or count <= 0 or in_square():
		return PackedInt32Array()
	var cutoff: int = mini(count, formation_files(count) * ANCHOR_RANKS)
	# The anchor reads the grid's own front ranks even once the men have turned to another side,
	# where the striking selections rank toward that side (near_front_forward). Anchoring on the
	# rear ranks there changed the testudo_under_fire clip (seed 0) from no contact between the
	# archers and the testudo to the archers' block running into it, centre to centre within
	# about 10 wu, with the testudo's heading flicking about 23 degrees each way every tick from
	# tick 86: 664 one-tick grid turns over 20 degrees in the clip, against 3 with this front
	# (and 3 on main 799b0bca).
	return UnitFormation.live_front_indices(_sim_soldier_pos, cutoff, position, grid_front_forward())


## The soldier-index selection `SoldierBodies.couple()` anchors `position` on: the live
## near-front ranks (`near_front_soldier_indices`) for a settled, non-Square regiment, or the
## wider engaged-depth selection of the grid's own front otherwise (Square/Schiltron, or any of the three
## unstable-transition cases `_position_anchor_unstable` names). Empty when neither fighting
## nor in physical contact -- `couple()` falls back to the whole-block centroid in that case.
##
## Gated on is_engaged() OR _in_enemy_contact (not is_engaged() alone): a "disengaging" unit
## (a plain move order with no attack target) never fights, but its regiment position still
## needs to anchor on its real contact-resisted front ranks while it's physically touching an
## enemy, or its kinematic march dilutes right through that contact the same way an earlier
## fix closed for a fighting regiment's charge -- see docs/individual-collision-design.md.
## See near_front_soldier_indices' own docstring for the re-verification history behind this
## gate.
func position_anchor_indices(count: int) -> PackedInt32Array:
	if not (is_engaged() or _in_enemy_contact):
		return PackedInt32Array()
	if in_square() or _position_anchor_unstable():
		return _select_near_front_indices(count, grid_front_forward())
	return near_front_soldier_indices(count)


## Whether the block, in a fight or in touch with a foe, stands where its men stand
## (GivingGround.read_off_men). While a reserve's men are still walking in from behind
## (position_anchor_held) they would draw it back, so it goes by its front men then.
func stands_on_its_men_at_grips() -> bool:
	return (is_engaged() or _in_enemy_contact) and not position_anchor_held()


## The `count` formation SLOTS (not live bodies) that count as "the front" of a line -- the
## canonical counterpart to `engaged_soldier_indices`, on the STATIC `slots` array instead of live
## `_sim_soldier_pos`. `engaged_soldier_indices`
## picks bodies by their CURRENT position, so after a casualty compacts the per-soldier
## arrays (SoldierMelee.reap's remove_at splice), the returned array indices can land
## anywhere in the grid -- `slots[i]` for those same indices is then just whatever canonical
## cell array position `i` happens to hold post-compaction, not "the front of the
## formation". This gives SoldierBodies.step()/couple() a like-for-like reference: the
## live-engaged group's actual bodies vs. where a group that size belongs by the formation's
## own design, rather than each body vs. its own (possibly scattered) slot. A square has no front
## to belong to, and step() and couple() both read each of its men against his own place instead.
## Pure -- `slots` is a caller-supplied snapshot, so this has no side effects and is directly
## unit-testable.
func canonical_target_slot_indices(slots: PackedVector2Array, count: int) -> PackedInt32Array:
	# `slots` is always a fresh rank-major grid (soldier_world_slots), where every slot in
	# the same rank scores identically along the forward axis and ties break by ascending
	# index -- so the front `count` slots are always exactly 0..count-1, without needing
	# live_front_indices' general heap selection (which exists for LIVE, out-of-grid body
	# positions, not this static snapshot).
	var out := PackedInt32Array()
	for i in range(mini(count, slots.size())):
		out.push_back(i)
	return out


## Sort `indices` (each an index into `positions`) into the order SoldierBodies.step's
## engaged/canonical pairing should walk them in, so the k-th live-engaged body pairs with
## the k-th canonical target slot NEAREST ITS OWN ACTUAL POSITION rather than by raw
## surviving array rank -- a live body's array index tracks casualty-reindexed spawn order,
## not where it currently stands, so pairing by rank alone can hand a body at one end of the
## live front rank a target slot at the opposite end. NORMAL/line formations sort rank-major
## (depth tier first, then lateral position within the tier -- UnitFormation.
## sort_indices_by_rank_then_lateral): the engaged budget normally spans several ranks
## (engaged_ranks()), and every rank shares the same span of file positions, so a LATERAL-only
## sort would interleave ranks instead of keeping each one together. `forward`/`file_axis` are
## the same axes `_compute_engaged_soldier_indices`/`_wheel_pivot_point` already use.
## A square is never paired: its engaged men keep their own places. Pure -- a function of
## (indices, positions, facing, formation_mode, _formation_angle, formation_files) -- so both
## the live and the canonical call sort by the identical criterion and stay comparable.
func pairing_sort_indices(indices: PackedInt32Array, positions: PackedVector2Array) -> PackedInt32Array:
	var forward: Vector2 = facing.rotated(grid_fold())               # slot-grid local -Y direction
	var file_axis: Vector2 = facing.rotated(PI * 0.5 + grid_fold())   # slot-grid local +X direction
	var files: int = formation_files(indices.size())
	return UnitFormation.sort_indices_by_rank_then_lateral(indices, positions, position, forward, file_axis, files)


## A soldier body's radius for this regiment's type — the drawn mark radius, so
## cavalry (horses) take more room than foot. The center-to-center floor between
## two soldiers is the sum of their radii, mirroring the regiment circle's
## `separation_radius + other.separation_radius`.
func soldier_body_radius() -> float:
	return CAV_MARK_RADIUS if is_cavalry else MARK_RADIUS


## Extra world-unit "personal space" this regiment's formation contributes to the
## enemy-contact test radius against an attacking body -- SoldierEnemyContact.accumulate
## adds this to the raw soldier_body_radius() sum on BOTH sides of a cross-team pair, so
## a tightly-packed formation resists an attacker well before its soldiers' bodies would
## actually overlap, gating melee-intermixing depth by the DEFENDER's own formation_mode
## (docs/individual-collision-design.md). Shield-wall-class formations (TIGHT/SQUARE/
## SCHILTRON/SHIELD_WALL/TESTUDO) get the full margin, UNCONDITIONALLY -- shields interlock
## with a soldier's live neighbours, not with any one man's own footing, so the front ranks
## hold contact with effectively no depth-wise intermixing. NORMAL gets a smaller, ALSO
## unconditional margin (FORMATION_CONTAINMENT_SCALE_NORMAL) -- "a couple of ranks deep",
## not a full block. LOOSE stays at zero: the design intent is explicitly that a loose
## formation "can become deeply enmeshed".
##
## An earlier version of NORMAL's margin instead zeroed out for a specific prone body
## (letting a felled defender's own slot briefly cede ground, matching the "as a knockback
## consequence" half of the design intent) -- but that made the enemy-contact contact-PAIR
## SET vary per soldier, per tick, based on which individual bodies happened to be prone,
## and this exact subsystem is already the documented dominant source of the "melee-lock
## swirl" torque bias (.claude/memories/sparta.md; see also test_residual_melee_swirl_battle.gd's
## own regression guard and the ANCHOR_RANKS doc comment above). That per-soldier
## heterogeneity measurably reintroduced the swirl on CI (Linux) even though it stayed
## under the guard's threshold locally on Windows -- this sim is only deterministic WITHIN
## a build/platform, not bit-exact across them (see docs/individual-collision-design.md's
## "Decisions" section), so a chaotic-sensitive regression like this one can clear a local
## run and still fail CI. Reverted, then replaced with the FLAT value used here: every
## NORMAL soldier gets the identical margin regardless of prone state or tick, so the
## contact-pair set this feature resolves against never varies over time -- the same
## structural shape as TIGHT's own always-on margin, which is not itself a swirl source.
##
## Cavalry never contributes a margin: a mounted formation doesn't interlock shields, and
## budgeting for CAV_MARK_RADIUS's wider body would eat most of SoldierSpatialHash.
## CELL_SIZE's own headroom over the raw separation floor it's pinned against.
func formation_containment_margin() -> float:
	if is_cavalry:
		return 0.0
	match formation_mode:
		FORMATION_SHIELD_WALL, FORMATION_TESTUDO, FORMATION_TIGHT, FORMATION_SQUARE, FORMATION_SCHILTRON:
			return soldier_body_radius() * FORMATION_CONTAINMENT_SCALE_TIGHT
		FORMATION_NORMAL:
			return soldier_body_radius() * FORMATION_CONTAINMENT_SCALE_NORMAL
		_:
			return 0.0


## This regiment's per-soldier strike reach, in world units: the weapon reach
## (attack_range, set per type from #233 — e.g. spear 48 vs sword 26). A soldier can
## strike an enemy body within this center-to-center distance; a longer reach lets a
## soldier strike foes who cannot strike back — the spear-vs-sword standoff (#240).
func soldier_reach() -> float:
	return attack_range


## How many ranks deep this regiment's engaged tier runs, from its OWN weapon reach and
## rank spacing -- not a flat constant across unit types, since both vary per loadout. A
## fixed depth (the previous ENGAGED_RANKS=3 constant) left a longer-reach unit's rear
## ranks unable to ever land a strike within their own weapon's reach: they were never
## even included in the engaged candidate set SoldierMelee.resolve searches, regardless of
## whether they were geometrically close enough to reach an enemy. Scaling with
## soldier_reach()/rank_pitch_wu() instead means a soldier is included in the engaged tier
## whenever its OWN rank could plausibly strike forward into contact -- e.g. a 48wu-reach,
## 9wu-rank-pitch spear regiment fields up to ENGAGED_RANKS_CAP ranks, while a 30wu-reach,
## 60wu-rank-pitch cavalry regiment (a mounted soldier's much deeper rank spacing) fields
## only its front rank. Clamped to at least 1 (every engaged regiment fields SOME ranks)
## and at most ENGAGED_RANKS_CAP (see that constant's own doc comment).
func engaged_ranks() -> int:
	return clampi(ceili(soldier_reach() / maxf(rank_pitch_wu(), 0.01)), 1, ENGAGED_RANKS_CAP)


## Step every regiment's persistent soldier bodies one fixed tick. Called by Battle each
## tick, after the steering pass has set the bodies' friendly-avoidance velocity bias.
## Order-free across regiments, so it stays replay-safe: the one cross-regiment read in the
## step, which men of a drilling regiment another regiment's bodies touch, is taken for every
## regiment before any of them moves (ExplicatioTouch.read_all). A far-tier regiment is skipped:
## it carries no bodies, and running the step would re-seed them from the formation
## (SoldierBodies.step's resize path), silently undoing the demotion every tick.
static func step_all_sim_soldiers(units: Array, delta: float) -> void:
	ExplicatioTouch.read_all(units)
	for o in units:
		var u: Unit = o as Unit
		if u != null and u.state != State.DEAD and u.tier != FormationTier.FAR:
			u.step_sim_soldiers(delta)


## Slide every regiment's center toward its soldiers' centroid (phase 5), after the bodies
## have integrated this tick. Order-free across regiments (each reads only its own bodies
## and writes only its own position), so it stays replay-safe. Called by Battle each tick
## as the last soldier sub-step. A far-tier regiment is skipped alongside the body step:
## with no bodies there is no centroid to couple to (couple() would no-op on n == 0
## anyway; the guard keeps the two soldier sub-steps gated identically).
static func couple_all_sim_soldiers(units: Array, delta: float) -> void:
	for o in units:
		var u: Unit = o as Unit
		if u != null and u.state != State.DEAD and u.tier != FormationTier.FAR:
			SoldierBodies.couple(u, delta)


# --- Individual-soldier combat profile -------------------------------------
# The per-soldier combat MATH lives in SoldierCombat.gd (the opposed land contest,
# the wound, the charge term, the facing gate, the per-type profile). Unit just
# exposes its own profile, reading its type flags and training.

## Recompute and cache the per-soldier combat profile and max_stamina scalar from
## this regiment's type flags, training, and panoply.
func update_combat_profile() -> void:
	_cached_combat_profile = SoldierCombat.profile_for(
			is_cavalry, anti_cavalry, is_ranged, training,
			armor_type_id, mount_type_id)
	max_stamina = _cached_combat_profile["max_stamina"]


## This regiment's per-soldier combat profile, from its own type flags, training,
## and typed panoply (armour protection and mount mass resolve through the interned
## armor/mount ids). Cached so callers pay no Dictionary allocation per call.
## See SoldierCombat.profile_for / docs/combat-model.md "Soldier attributes".
func combat_profile() -> Dictionary:
	if _cached_combat_profile.is_empty():
		update_combat_profile()
	return _cached_combat_profile


## Flee pace while routing (move_speed * FLEE_SPEED_MULTIPLIER): a routed man's top pace
## (SoldierFlightStep), and a far-tier router's (_far_flight) and its stamina band.
func flee_speed() -> float:
	return move_speed * FLEE_SPEED_MULTIPLIER


## The march speed at which a soldier body's arrival target is wholly the marching one
## (walk_speed * march_target_walk_frac; see SoldierBodies.march_target_ramp_s).
func march_target_full_speed() -> float:
	return walk_speed * march_target_walk_frac


## The stamina band this regiment's live pace puts its soldiers in (StaminaFlow.BAND_REST
## or GAIT_WALK/GAIT_JOG/GAIT_SPRINT): read off _current_speed against this unit's own
## walk, jog, and sprint paces, the same continuous-speed reading bracing uses rather than
## a named posture. ARRIVE_SPEED_EPSILON is the rest threshold, so a unit the arrival check
## already treats as stopped is resting here too.
func stamina_band() -> int:
	if state == State.FIGHTING:
		return StaminaFlow.BAND_REST
	# A far-tier router is billed at its aggregate flight's pace; a close-tier router's men are
	# each billed at their own (man_stamina_flow_per_s).
	if state == State.ROUTING:
		return StaminaFlow.band_for_speed(_far_flee_pace, walk_speed, jog_speed, move_speed,
				ARRIVE_SPEED_EPSILON)
	return StaminaFlow.band_for_speed(_current_speed, walk_speed, jog_speed, move_speed, ARRIVE_SPEED_EPSILON)


## How many ticks a routed man takes to look round again: rout_reaction_time at the physics rate,
## never under one tick.
func rout_reaction_ticks() -> int:
	return maxi(1, roundi(rout_reaction_time * SimClock.ticks_per_s))


## Signed stamina change per second for man `i` from his own pace, the speed his body carries
## (StaminaFlow.band_for_speed against this unit's walk, jog and sprint paces): a routed man
## runs at his own pace, not the regiment's. On ground that leaves him `share` of his pace he is
## billed at the pace the same effort gives on firm ground. A man with no body reads as resting.
func man_stamina_flow_per_s(i: int, share: float = 1.0) -> float:
	var speed: float = _sim_body_vel[i].length() / maxf(share, 0.001) if i >= 0 and i < _sim_body_vel.size() else 0.0
	return StaminaFlow.flow_per_s(StaminaFlow.band_for_speed(speed, walk_speed, jog_speed,
			move_speed, ARRIVE_SPEED_EPSILON), stamina_rest_regen_per_s, stamina_walk_regen_per_s,
			stamina_jog_drain_per_s, stamina_sprint_drain_per_s)


## Signed stamina change per second every soldier of this regiment sees from its pace
## alone (positive regenerates, negative drains), before melee's own per-strike costs.
func stamina_flow_per_s() -> float:
	return StaminaFlow.flow_per_s(stamina_band(), stamina_rest_regen_per_s,
			stamina_walk_regen_per_s, stamina_jog_drain_per_s, stamina_sprint_drain_per_s)


## Mean of the living per-soldier stamina pool (hp > 0); the type's full pool when there are no
## bodies (a far-tier unit, or one not yet seeded) or no living soldiers, so a reader never
## sees a spurious zero.
func mean_soldier_stamina() -> float:
	if tier == FormationTier.FAR:
		return far_stamina if far_stamina >= 0.0 else max_stamina
	if _sim_soldier_stamina.is_empty():
		return max_stamina
	if _sim_soldier_hp.is_empty():
		var sum_all: float = 0.0
		for s in _sim_soldier_stamina:
			sum_all += s
		return sum_all / _sim_soldier_stamina.size()
	var sum: float = 0.0
	var count: int = 0
	var n: int = mini(_sim_soldier_stamina.size(), _sim_soldier_hp.size())
	for i in range(n):
		if _sim_soldier_hp[i] > 0.0:
			sum += _sim_soldier_stamina[i]
			count += 1
	if count == 0:
		return max_stamina
	return sum / count


## Apply the per-gait flow to the far tier's aggregate pool. The close tier applies the
## same flow per body in SoldierBodies.step, which a far-tier regiment skips (it has no
## bodies), so without this a far-tier jog approach would be free.
func _tick_far_stamina(delta: float) -> void:
	if tier != FormationTier.FAR:
		return
	var pool: float = far_stamina if far_stamina >= 0.0 else max_stamina
	far_stamina = StaminaFlow.apply(pool, stamina_flow_per_s(), delta, max_stamina)


## The lethality of the weapon soldier `i` carries: the per-soldier weapon id
## resolved through the interned registry, so a per-soldier loadout change (a
## future weapon switch) changes combat immediately. Falls back to the unit's
## own type id when the array is out of sync (defensive; seed, resize, and
## casualty compaction keep it aligned), then to the baseline lethality 1 —
## a blow always has a real wounding power behind it.
func soldier_lethality(i: int) -> float:
	var type_id: int = _sim_soldier_weapon_id[i] if i < _sim_soldier_weapon_id.size() else weapon_type_id
	var w: Weapon = LoadoutRegistry.weapon(type_id)
	if w == null:
		w = LoadoutRegistry.weapon(weapon_type_id)
	return w.lethality if w != null else 1.0


## The block value of the shield soldier `i` carries, resolved through the
## per-soldier shield id — the shield's OWN contribution to active defence.
## The full defensive shield weight composes as the type's stance residual
## (combat_profile()'s "shield_residual") plus this block value; SoldierMelee
## does that addition at strike time. Same fallback chain as soldier_lethality;
## an unresolvable shield blocks nothing.
func soldier_shield_block(i: int) -> float:
	var type_id: int = _sim_soldier_shield_id[i] if i < _sim_soldier_shield_id.size() else shield_type_id
	var s: Shield = LoadoutRegistry.shield(type_id)
	if s == null:
		s = LoadoutRegistry.shield(shield_type_id)
	return s.block_value if s != null else 0.0


## Whether the weapon soldier `i` carries deals piercing damage (spears, lances,
## daggers, pilum thrusts). Resolved through the per-soldier weapon id. Piercing hits
## penetrate armor with minimal whole-body knockback, while non-piercing hits deliver
## a full mix of knockback and standard-armor damage. Same fallback chain as soldier_lethality.
func soldier_is_piercing(i: int) -> bool:
	var type_id: int = _sim_soldier_weapon_id[i] if i < _sim_soldier_weapon_id.size() else weapon_type_id
	var w: Weapon = LoadoutRegistry.weapon(type_id)
	if w == null:
		w = LoadoutRegistry.weapon(weapon_type_id)
	return w.is_piercing if w != null else false


# --- Order summary (for the HUD / selection overlay) -----------------------

## Human-readable description of this unit's current order — what the player
## told it to do (attack a target, move to a point) or, failing an explicit
## order, what it's doing on its own. Shown in the HUD's selected-unit panel.
func order_summary() -> String:
	if state == State.ROUTING:
		return "Routing!"
	# A SUPPORT order is reported by its ward, ahead of the target/move lookups
	# below — a supporter holds no target_enemy/move_target of its own.
	if order_mode == ORDER_SUPPORT and UnitTargeting.support_valid(self):
		return "Supporting %s" % support_target.unit_name
	# A just-killed unit lingers one frame before queue_free() prunes it, and may
	# still hold a stale target_enemy. Skip the order lookups for it (and for an
	# idle unit) and fall through to the neutral "holding" text below.
	if state != State.DEAD:
		# A live relief reads off its order's swap link (phase 3), ahead of the target
		# lookup -- the reliever holds the tired unit's foe as target_enemy, which would
		# otherwise report a plain "Attacking".
		if current_order != null and current_order.type == Order.Type.RELIEF \
				and current_order.friendly_target != null \
				and is_instance_valid(current_order.friendly_target):
			return "Relieving %s" % current_order.friendly_target.unit_name
		if current_order != null and current_order.type == Order.Type.REINFORCE \
				and current_order.friendly_target != null \
				and is_instance_valid(current_order.friendly_target):
			return "Reinforcing %s" % current_order.friendly_target.unit_name
		# A routing target still counts (it's still a live, fightable enemy --- see
		# UnitTargeting.nearest_enemy's include_routing), so the HUD keeps reporting
		# "Attacking" rather than falling through to "Holding position".
		var has_target: bool = target_enemy != null and is_instance_valid(target_enemy) \
				and target_enemy.state != State.DEAD
		if has_target:
			return "Attacking %s" % target_enemy.unit_name
		# A block opening out before a drill ordered in close order has no order yet; the panel
		# names the drill it opens for rather than "Holding position".
		if _drill_opening:
			return "Opening order (%s)" % opening_for()
		if _widens_when_square.has("marching"):
			return "Opening out (explicatio)"
		if not _widens_when_square.is_empty():
			return "Dressing ranks (explicatio)"
		# A maneuver in flight reads straight off the queue (phase 2): the drills and the
		# wheel used to fall through to "Holding position" here.
		# A countermarch composite reads first -- its opening phase IS an about-face turn
		# (Order.Type.ABOUT_FACE), so is_order_turning()'s own "About-facing" text below would
		# otherwise mask which drill is actually running for the turn/reform/march's whole
		# duration (current_order.countermarch_variant stays set throughout).
		if current_order != null and current_order.countermarch_variant >= 0:
			return "Countermarching (%s)" % COUNTERMARCH_VARIANT_NAMES.get(
					current_order.countermarch_variant, "?")
		if is_wheeling():
			return "Wheeling"
		if is_order_turning():
			# Read the LEAF's type, not current_order's: a combo's turn step is a child of a
			# COMBO order, and a rear move's turn phase a child of a MOVE order.
			var turning: String = "Quarter-turning" \
					if active_leaf().type == Order.Type.QUARTER_TURN \
					else "About-facing"   # the V-key drill, or a rear move's turn phase
			return _combo_step_summary(turning)
		if _reform_holding():
			# A REFORM leaf's hold: a plain move's reform-before-move pause, a form-up's
			# reshape, or a rear-move composite's middle step (the ranks counter-march square
			# to the new heading before the march steps off). Without this the panel would
			# say "Holding position", reading as if the order had been dropped.
			return "Re-forming"
		if has_move_target:
			# A distance and compass point from the unit, never the raw world-unit
			# coordinates: a coordinate pair means nothing to the player in any unit.
			# The distance is to the current leg's end; queued legs follow as a count.
			var travel: String = DistanceLegend.travel_label(move_target - position)
			var legs: int = queued_move_points().size()
			var dest: String = "Moving %s" % travel
			if travel.is_empty():
				# A route rolls through a corner at pace only when the very next order is
				# another MOVE (_has_queued_move_leg, the same test the arrival brake reads);
				# any other next order stops the unit here, so that is an arrival.
				dest = "At waypoint" if _has_queued_move_leg() else "Arriving"
			if legs > 0:
				dest += " (+%d waypoint%s)" % [legs, "" if legs == 1 else "s"]
			return dest
		if state == State.FIGHTING:
			return "Engaged"
		if state == State.MOVING:
			return "Advancing on enemy"
	return "Holding position"


## `text` (a running step's own order_summary wording) suffixed with its place in the
## combo when current_order is a COMBO -- "Quarter-turning (step 1 of 2)" -- so the panel
## says the drill is one beat of a chain rather than a standalone command; unchanged for
## every other order.
func _combo_step_summary(text: String) -> String:
	if current_order == null or current_order.type != Order.Type.COMBO:
		return text
	return "%s (step %d of %d)" % [text, current_order._active_child + 1,
			current_order.children.size()]


## Human-readable gait names for the HUD, keyed by the GAIT_* constants above.
const GAIT_NAMES := {GAIT_WALK: "Walk", GAIT_JOG: "Jog", GAIT_RUN: "Run", GAIT_SPRINT: "Sprint"}


## The explicitly ordered gait for the current MOVE order (a GAIT_* value), or -1
## when the unit paces itself (no order, a non-move order, or AUTO -- no explicit
## gait on the move). Display helper for the HUD stat sheet.
func ordered_gait() -> int:
	if current_order != null and current_order.type == Order.Type.MOVE and current_order.gait >= 0:
		return current_order.gait
	return -1


## Nominal top pace (world units/s) this unit's own stats give a gait -- what the
## gait ORDERS, before the formation/terrain caps and before RUN's close-in
## switchover (_move_to's pace selection stays authoritative for actual movement;
## this is a display helper for the HUD stat sheet). The unknown-value fallback
## mirrors _move_to's own walk fallback.
func gait_pace(gait: int) -> float:
	match gait:
		GAIT_JOG:
			return jog_speed
		GAIT_RUN, GAIT_SPRINT:
			return move_speed
		_:
			return walk_speed


## Player-facing formation label: the live slot-center pitch as metres (e.g.
## "0.9 m", "0.45 m locked", "1.8 m", "2 x 6 m"), plus a stance qualifier only
## when the mode forks combat or geometry (Tight's locked-shield bonuses on the
## packed floor, Square, Shield Wall, Testudo, Schiltron). Normal and Loose are
## the interval itself -- they are not a second prestige name. Cavalry is
## anisotropic (file then rank) on the same identity; foot is isotropic so one
## number suffices. Square/schiltron captions omit rank because that grid is
## isotropic at file pitch.
func formation_summary() -> String:
	return formation_label_for_mode(formation_mode)


## Label for `mode` as if this unit switched to it, using this unit's own unscaled
## file/rank pitch (so cavalry's 1 m x 3 m Tight preset labels as metres of
## horse-width and horse-length, not the infantry 0.45 m floor). Square and
## schiltron lay out an isotropic grid at file pitch, so their caption omits rank.
func formation_label_for_mode(mode: int) -> String:
	var scale: float = spacing_scale_for_mode(mode)
	var file_wu: float = file_pitch * scale
	if mode == FORMATION_SQUARE or mode == FORMATION_SCHILTRON:
		return formation_interval_label(mode, file_wu)
	return formation_interval_label(mode, file_wu, rank_pitch * scale)


## Player-facing label for a formation `mode` whose live file interval is
## `pitch_wu` world units (already density-scaled slot-center pitch). Optional
## `rank_wu` adds "file x rank" when the two pitches differ (cavalry). Static so
## the HUD can stamp a caption with no live unit; the transcript analyzer rebuilds
## the same string via DistanceLegend.interval_pair_label without loading this file.
static func formation_interval_label(mode: int, pitch_wu: float, rank_wu: float = -1.0) -> String:
	var interval: String = DistanceLegend.interval_pair_label(pitch_wu, rank_wu)
	match mode:
		FORMATION_TIGHT:
			return "%s locked" % interval
		FORMATION_SQUARE:
			return "%s Square" % interval
		FORMATION_SCHILTRON:
			return "%s Schiltron" % interval
		FORMATION_SHIELD_WALL:
			return "%s Shield Wall" % interval
		FORMATION_TESTUDO:
			return "%s Testudo" % interval
		_:
			return interval


## The other unit in a live line-relief pass-through swap, if any. The link normally
## lives on the reliever's RELIEF order; the tired side discovers it by reverse lookup.
## That lookup scans every unit, and it runs on every formation_slots() call with the
## corridor applied -- every frame per unit, plus each close-tier _move_to()'s extents
## query -- so it is skipped whenever incoming_friendly_links is zero: the scan can only
## find a unit whose current order names this one, and every such link is counted there
## (it never under-counts; see its own doc comment). The common no-link case is O(1).
func _relief_swap_partner() -> Unit:
	if current_order != null and current_order.friendly_target != null \
			and is_instance_valid(current_order.friendly_target):
		return current_order.friendly_target
	if incoming_friendly_links <= 0 or not is_inside_tree():
		return null
	_relief_reverse_scan_count += 1   # test-only instrumentation; see its own doc comment
	for node in get_tree().get_nodes_in_group("units"):
		var u: Unit = node as Unit
		if u != null and u != self and _friendly_target_names(u, self):
			return u
	return null


## True when this block's derived file clearance is already open enough that a
## relief partner may widen a lane. Keys off actual density (slot-center pitch
## minus body half-widths), not a close/regular label: Tight / Square / Schiltron
## sit on the packed floor (derived gap ~0) and stall; Normal (pyknosis) and
## Loose (open order) leave a gap, so the corridor may open. Shield Wall /
## Testudo squeeze below the floor and stay packed.
func _relief_corridor_opens_files() -> bool:
	return file_clearance_wu() > 0.0


## 0..RELIEF_CORRIDOR_SPREAD_MAX spread strength for a live relief swap with `partner`.
## Zero when derived file clearance is not positive, even at full overlap. Otherwise
## peaks when the two blocks overlap, fades as they clear apart. Takes the partner
## rather than re-deriving it so the one caller pays for a single _relief_swap_partner()
## lookup per formation_slots() call -- that lookup falls back to a whole-group scan,
## and this runs every frame per unit.
func _relief_corridor_spread_strength(partner: Unit) -> float:
	if partner == null or not is_instance_valid(partner):
		return 0.0
	if not _relief_corridor_opens_files():
		return 0.0
	# Always positive: soldier_block_extent() floors at Unit.RADIUS plus a mark radius and
	# margin (SoldierFlock.compute_extent), so the sum can never reach zero and the ratio
	# below is safe to take unguarded.
	var contact: float = separation_radius + partner.separation_radius \
			+ soldier_block_extent() + partner.soldier_block_extent()
	var dist: float = position.distance_to(partner.position)
	var overlap_frac: float = clampf(1.0 - dist / contact, 0.0, 1.0)
	return RELIEF_CORRIDOR_SPREAD_MAX * overlap_frac


## Widen slot spacing in the ranks a live relief partner is passing through.
## A no-op when derived file clearance is not positive (locked-shields /
## knee-to-knee).
func _apply_relief_corridor_to_slots(slots: PackedVector2Array) -> PackedVector2Array:
	var partner: Unit = _relief_swap_partner()
	var spread: float = _relief_corridor_spread_strength(partner)
	if spread <= 0.0 or slots.is_empty():
		return slots
	# A spread above zero already established a live, valid partner, so partner is non-null
	# from here on.
	var approach_world: Vector2 = partner.position - position
	if approach_world.length_squared() < 0.25:
		approach_world = Vector2.RIGHT   # blocks sitting on top of each other: pick an axis
	var block_ang: float = soldier_block_world_angle()
	# rotated() preserves length, so approach_local inherits the non-degenerate magnitude
	# the fallback above guarantees and normalized() below cannot divide by zero.
	var approach_local: Vector2 = approach_world.rotated(-block_ang)
	var corridor_perp: Vector2 = approach_local.rotated(PI * 0.5).normalized()
	var depth: float = rank_pitch_wu()
	if depth <= 0.0:
		return slots
	# Rank geometry is read OFF THE SLOTS, never recomputed from the headcount.
	# file_major_block_slots centres depth on the live max_rank -- the deepest
	# SURVIVING file -- and a casualty there shortens only its own file's rear
	# rather than rebalancing the block, so a thinned file-major block can be
	# deeper than ceil(count / files). Deriving y0 from ranks_for() then shifts
	# the whole rank axis and mislabels ranks, including handing a real back
	# rank the front rank's zero spread. Reading the extent back off the grid
	# the layout actually produced is exact for both layouts and needs to know
	# nothing about how either deals its files.
	var y_min: float = INF
	var y_max: float = -INF
	for s in slots:
		y_min = minf(y_min, s.y)
		y_max = maxf(y_max, s.y)
	var ranks: int = maxi(1, int(round((y_max - y_min) / depth)) + 1)
	var y0: float = y_min
	var partner_half: Vector2 = partner.soldier_block_half_extents()
	var rel_ang: float = partner.soldier_block_world_angle() - block_ang
	var partner_half_along_rank: float = UnitFormation.relief_corridor_partner_half_along_rank(
			partner_half, rel_ang)
	var lookahead: float = depth * RELIEF_CORRIDOR_LOOKAHEAD_RANKS
	var out := slots.duplicate()
	for i in range(out.size()):
		var slot: Vector2 = out[i]
		var rank: int = clampi(int(round((slot.y - y0) / depth)), 0, ranks - 1)
		var gate: float = UnitFormation.relief_corridor_rank_gate(
				slot.y, approach_local.y, partner_half_along_rank, lookahead)
		if gate <= 0.0:
			continue
		out[i] = slot + UnitFormation.relief_corridor_slot_offset(
				slot, rank, ranks, corridor_perp, spread * gate)
	return out


## Shared "collision-exemption" primitive: a moving unit may pass cleanly through
## an IDLE friendly (and vice versa), so the pair interpenetrates instead of
## shoving. Re-enables on its own once the mover stops (both IDLE) or the friendly
## moves off. Enemies are never exempt; two non-idle friendlies are not exempt;
## routers (a separate state/group) are never exempt and still get shouldered.
## Line relief and merging build on this same exemption.
func _separation_exempt(other: Unit) -> bool:
	if _friendly_target_paired_with(other):
		return true   # a live friendly_target link lets the pair interpenetrate (e.g. a relief swap)
	if other.team != team:
		return false
	# FIGHTING and ROUTING are implicitly non-exempt (neither is IDLE/MOVING), so
	# only a moving unit and a stationary idle friendly pass through each other.
	return (state == State.MOVING and other.state == State.IDLE) \
		or (state == State.IDLE and other.state == State.MOVING)


## True when this unit and `other` are the two sides of a live friendly_target link. The
## link's execution state lives on whichever order armed it (Order.friendly_target -- a
## generic hook any order type can set, not just RELIEF), so the pair check reads either
## side: my current order names the other, or the other's current order names me. The
## named-but-not-linking side carries no state of its own.
func _friendly_target_paired_with(other: Unit) -> bool:
	return _friendly_target_names(self, other) or _friendly_target_names(other, self)


## Whether `a`'s current order has a live friendly_target link naming `b`.
static func _friendly_target_names(a: Unit, b: Unit) -> bool:
	var o: Order = a.current_order
	return o != null and o.friendly_target == b


## This unit's share of a separation correction. Normally a pair splits it 50/50
## (soft separation). But an anti-cavalry spearman HOLDS THE LINE against enemy
## cavalry: the spearman yields nothing (0) and the charging horse is shoved fully
## clear (1), so cavalry can't ride through a spear screen. The total correction
## still sums to 1.0, so separation speed is unchanged — only who yields differs.
## Friendly pairs and every other enemy matchup stay soft (0.5).
func _push_share(other: Unit) -> float:
	if other.team == team:
		# A unit locked in melee is ANCHORED against arriving friendlies: the newcomer
		# yields and flows around it, instead of shoving the fighting unit out of
		# position (which made it rotate to re-face the enemy). Both engaged, or
		# neither, split the correction evenly as before.
		if is_engaged() == other.is_engaged():
			return 0.5
		if is_engaged():
			return 0.0   # I'm fighting — hold the line; the newcomer gives way
		return 1.0       # the other is fighting — I give way fully and flow around it
	if anti_cavalry and not is_cavalry and other.is_cavalry:
		return 0.0   # spearman holds firm against the charging cavalry
	if is_cavalry and other.anti_cavalry and not other.is_cavalry:
		return 1.0   # cavalry is shoved fully clear of the spear line
	return 0.5


## Neighbours to test for overlap. Uses the per-frame spatial hash that Battle
## rebuilds at the start of each tick (a local 3x3-block lookup, O(k) in the
## neighbourhood rather than O(n) over all units); falls back to a full
## units+routers group scan when no grid is current for this frame — e.g. a unit
## test that calls _separate() directly with no Battle running.
##
## The lookup covers every unit within SpatialHash.CELL_SIZE, which bounds the centre-based
## floors and contact ranges. A pair's MeleeFrontLine extensions (frontal or side contact)
## reach further, by up to each block's reach past its radius along any axis (a line's
## half-diagonal, a square's depth plus half-width) plus its anchor shift, so `front_line`
## (for a caller that applies them)
## widens the lookup to MeleeFrontGeometry.query_radius against the deepest block in the grid.
## It widens for every eligible unit, a one-rank block included, so a pair finds each other
## from both sides.
##
## A front-line lookup reports this unit's live depth to the hash first, and is kept for the
## frame: four callers ask each tick (_separate, the engaged fraction, the morale tick and
## _adjacent_engaged_enemy_units), and the grid is fixed for the frame, so the same cell and
## ring count return the same list.
func _separation_candidates(front_line: bool = false) -> Array:
	var frame: int = Engine.get_physics_frames()
	if SpatialHash.is_current(frame):
		if not front_line:
			return SpatialHash.query(position)
		note_front_depth()
		var radius: float = MeleeFrontGeometry.query_radius(self, SpatialHash.max_query_extension())
		var cell: Vector2i = SpatialHash._key(position)
		var key := Vector4i(frame, cell.x, cell.y, maxi(1, ceili(radius / SpatialHash.CELL_SIZE)))
		if key != _front_line_candidates_key:
			_front_line_candidates = SpatialHash.query(position, radius)
			_front_line_candidates_key = key
		return _front_line_candidates
	var all: Array = get_tree().get_nodes_in_group("units")
	all.append_array(get_tree().get_nodes_in_group("routers"))
	return all


# _separation_candidates' front-line lookup for the frame: (frame, cell, rings) and the list.
var _front_line_candidates_key := Vector4i(-1, 0, 0, 0)
var _front_line_candidates: Array = []
# MeleeFrontLine's cached measurements of this block (MeleeFrontProfile.of).
var _front_profile: MeleeFrontProfile = null


# --- Combat -----------------------------------------------------------------
# The regiment-level combat resolution (charge multiplier, strike, volley,
# friendly-fire interception, casualty/morale/rout bookkeeping) lives in UnitCombat;
# the AI brain and support tick call UnitCombat.strike/shoot. Only resolve_soldier_melee
# stays here — a thin delegate to the per-soldier SoldierMelee, kept for _strike and the
# soldier-melee tests.

## Resolve a melee cadence per soldier against `enemy` AND every other enemy unit this
## regiment is genuinely adjacent to and engaged with right now -- not just `enemy` alone --
## so a soldier fights whoever's actually next to it instead of being confined to whichever
## regiment `target_enemy` happens to resolve to. `enemy` is unioned in explicitly rather than
## solely relied on from _adjacent_engaged_enemy_units(): UnitCombat.strike's own gate already
## guarantees the attacker is engaged and both sides have a soldier layer before calling
## this, so the common single-enemy case stays exact and unconditional regardless of that
## query's own contact-range geometry. The actual
## resolution (the opposed contest, the wound to per-soldier health, and the death/re-pack)
## lives in SoldierMelee.resolve; this wrapper just gathers the defender population. Every man who
## strikes is added to `struck_out` (filled in place).
func resolve_soldier_melee(enemy: Unit, struck_out: PackedInt32Array = PackedInt32Array()) -> void:
	var defenders: Array[Unit] = [enemy]
	for other in _adjacent_engaged_enemy_units():
		if other != enemy and other.is_engaged() and not other._sim_soldier_pos.is_empty():
			defenders.append(other)
	SoldierMelee.resolve(self, defenders, struck_out)


# --- Order response & merge -------------------------------------------------
# The per-tick condition updates live in UnitMorale and the line-relief swap in
# UnitRelief (Unit's _physics_process calls UnitMorale.tick_* and UnitRelief.update each
# frame); the order-response countdown and the regiment merge (absorb) stay here.

## Start the order-response countdown. Called by Battle after stamping new
## motion fields onto the unit. The unit holds its current action for
## order_response_delay seconds before executing the new order.
## With `keeps_places` the men keep the places they march in, however the block is turned (FlankMarch).
func start_order_response(keeps_places: bool = false) -> void:
	_order_response_timer = order_response_delay
	# A new order replaces the guide's old route. On a plain march he walks what is left of it,
	# from what he holds, until the order reaches the men (SoldierKeepingGuide.hold); any other
	# order moves the block on the slot grid and the route is simply gone.
	guide_path = PackedVector2Array()
	guide_front_mark = Vector2.INF
	guide_aside_mark = Vector2.INF
	guide_way = PackedVector2Array()
	_guide_turn_rate = 0.0
	# A move/attack order squares a folded unit back to its heading, so it marches as a proper
	# line rather than crabbing sideways, without swinging the slot grid under the men in one
	# tick except for a quarter fold, a far-tier block, or a near-quarter fold on a block that is
	# not marching (_square_fold_for_order). An engage re-face turn still in flight is superseded
	# by the order: its partial turn is folded in where the men stand, since dropping it would
	# leave the grid turned by it with nobody on it.
	_fold_engage_turn_in_progress()
	# Hold ground for an ordinary response unless the pending order is a countermarch. The order's
	# own march target is written after this response, so state here still says whether the block
	# was marching when the order came (MOVING, on a move, an attack or a chase). has_move_target
	# adds the plain move; some order paths clear it before responding, so it cannot stand alone.
	_order_square_marching = has_move_target or state == State.MOVING
	if keeps_places or GuideFlank.goes_as_turned(self):
		_resquare_pending = false
		return
	_square_fold_for_order(current_order == null or current_order.countermarch_variant < 0,
			not _order_square_marching)


## Square the fold for a fresh order (start_order_response) without stepping the slot grid in
## one tick.
##
## A block in enemy contact keeps its fold for now: its men are held against the enemy's where
## they stand, and the fold is what keeps the grid under them, so the re-square waits
## (_resquare_pending) and runs, holding ground, once the block has been out of contact for
## RESQUARE_CONTACT_CLEAR_TIME and is not turning in place (_advance_grid_lag). A block that
## left contact less than that ago counts as still in it: a fight lets go of a block for a few
## ticks at a time between bouts, and a re-square started in such a gap is cut short where it
## stands when the contact resumes. An order that marches a block out of a melee still squares
## it, once it is clear; one re-issued to a block that fights on changes nothing.
##
## Out of contact, the grid's whole turn off the heading (grid_fold: the fold plus any lag)
## splits into its nearer whole or half turn and a residue of at most a quarter-turn (less
## QUARTER_REDEAL_BAND when `may_redeal`, below; up to MARCH_SQUARE_BAND more for a marching
## block, last below).
## reform_ranks() takes the half, through the same countermarch-aware path _finish_order_turn
## takes -- NOT a naked `_formation_angle = 0.0`, which point-reflects an about-faced block and
## swaps every man to the opposite flank and rank at once. It leaves a full block's +-PI fold in
## place and reflects a partial one in depth, holding ground (or, for a countermarch, running
## the drill), so no man is sent across the block. The residue goes to the slot grid's lag as a
## re-square (_grid_lag_resquare), which turns the grid after the heading no faster than the man
## on its farthest slot can jog (_advance_grid_lag).
##
## With `may_redeal` (an order's own response to a block that is not marching:
## start_order_response), a grid turned within QUARTER_REDEAL_BAND of a quarter-turn on a block
## that suits it (_quarter_redeal_suits_shape: not in square, no wider than
## QUARTER_REDEAL_MAX_ASPECT times its depth) splits about that quarter instead
## (order_square_line): the quarter is dealt again from where the men stand
## (_pair_after_quarter_fold) in one step, and only the residue, at most the band, is turned out
## after the heading. The re-deal swaps the grid's axes, but each man takes the cell nearest him
## and few cross the block, as in a frontage reshape, where a quarter-turn wheel about the centre
## would march the far files round the whole block. The band and the shape were measured on
## blocks squared holding ground; a marching block, and a re-square that waited for contact to
## clear (_run_waiting_resquare), are not re-dealt.
##
## A block marching when the order came whose half-turn would re-deal its men in depth
## (_march_keeps_line) keeps square, the line such a grid stands on, up to MARCH_SQUARE_BAND past
## a quarter-turn (order_square_line), so a fold drifting a few degrees across a quarter does not
## turn a wheel into its mirror, and a grid already reflected is not reflected back.
##
## Two cases keep the whole re-square in one tick. A quarter-turn fold (one measuring a quarter,
## or whose drills net one, as reform_ranks reads both) is dealt again with nothing lagged, even
## when its drills sit on a residue. A far-tier block has no bodies on its slots to strand.
## `hold_ground` as for reform_ranks.
func _square_fold_for_order(hold_ground: bool, may_redeal: bool = false) -> void:
	_resquare_pending = false
	var fold: float = wrapf(_formation_angle, -PI, PI)
	var in_fight: bool = _in_enemy_contact or not _contact_cleared()
	if tier != FormationTier.FAR and in_fight and (absf(fold) >= 0.01 or _grid_lag != 0.0):
		_resquare_pending = true
		return
	var quarter: bool = absf(absf(fold) - PI * 0.5) < 0.01 or (
			absf(absf(_drill_turn_fold) - PI * 0.5) < 0.01 and absf(absf(fold) - PI) >= 0.01)
	if tier == FormationTier.FAR or quarter or in_fight:
		reform_ranks(hold_ground)
		return
	var total: float = wrapf(_formation_angle + _grid_lag, -PI, PI)
	var line: float = order_square_line(total, may_redeal and _quarter_redeal_suits_shape(),
			_march_keeps_line())
	var residue: float = wrapf(total - line, -PI, PI)
	if residue != 0.0 or _grid_lag != 0.0:
		_formation_angle = line
		_drill_turn_fold = 0.0   # the fold no longer comes from drills alone
		_grid_lag = residue
		_grid_lag_resquare = residue != 0.0
		_render_dirty = true
		if absf(line) == PI * 0.5:
			_last_redeal_tick = Engine.get_physics_frames()   # reform_ranks re-deals it below
	reform_ranks(hold_ground)


## Whether an order's re-square (_square_fold_for_order), a re-run of it that waited, and a march's
## correction of its lag (_reface) keep square across MARCH_SQUARE_BAND: the block was marching
## when the order came (_order_square_marching), and its half-turn would re-deal its men in depth.
## reform_ranks keeps a full grid's +-PI fold and a single rank's as they stand, moving no man,
## so those blocks take the nearer split. The band measures from square, whatever angle the
## fold stands at (a full grid's kept +-PI fold, the block since left with a short rank,
## included); a reflection by reform_ranks leaves the fold at square under a toggled mirror.
func _march_keeps_line() -> bool:
	if not _order_square_marching:
		return false
	var files: int = maxi(1, formation_files(soldiers))
	return UnitFormation.ranks_for(soldiers, files) > 1 and soldiers % files != 0


## The line an order's re-square (_square_fold_for_order) takes in one step out of a grid turned
## `total` (rad) off its heading, leaving the rest to turn out at the bounded rate: the quarter
## turn on `total`'s side when `total` lies within QUARTER_REDEAL_BAND of it and `redeal` allows
## it (the block is not marching and suits a re-deal: _square_fold_for_order), otherwise the
## nearer of square (0) and the half-turn (+-PI).
## reform_ranks re-deals a quarter from where the men stand (_pair_after_quarter_fold) and
## reflects a half-turn in depth. Folds a few degrees either side of a quarter therefore take the
## same quarter and turn out residues of opposite sign, rather than one wheeling nearly a
## quarter-turn and the other reflecting by a half-turn and wheeling back.
## With `keep_line` (a marching block whose half-turn re-deals its men: _march_keeps_line) there
## is no re-deal at the quarter; the grid keeps square while `total` lies within a quarter-turn
## plus MARCH_SQUARE_BAND of it, and takes the half-turn past that, so a fold a few degrees
## either side of a quarter takes the same line on the march too.
static func order_square_line(total: float, redeal: bool = true, keep_line: bool = false) -> float:
	var t: float = wrapf(total, -PI, PI)
	if redeal and not keep_line and absf(absf(t) - PI * 0.5) <= QUARTER_REDEAL_BAND:
		return signf(t) * PI * 0.5
	var cut: float = PI * 0.5 + MARCH_SQUARE_BAND if keep_line else PI * 0.5
	return 0.0 if absf(t) <= cut else signf(t) * PI


## Whether an order's re-square of a near-quarter fold may deal this block again at the quarter
## (order_square_line): its slot grid is no wider than QUARTER_REDEAL_MAX_ASPECT times its depth,
## measured between its outermost slot centres (files and ranks at their pitches). A single rank
## has no depth and never qualifies, nor does a block in square, whose quarter re-square keeps
## its own square assignment (_pair_after_quarter_fold) rather than dealing from the men. The
## comparison allows QUARTER_REDEAL_ASPECT_EPS of rounding, so a grid exactly at the cut (15 files
## on 6 ranks at equal pitches) qualifies whatever its pitches round to.
func _quarter_redeal_suits_shape() -> bool:
	if in_square():
		return false
	var files: int = maxi(1, formation_files(soldiers))
	var ranks: int = UnitFormation.ranks_for(soldiers, files)
	var width: float = float(files - 1) * file_pitch_wu()
	var depth: float = float(maxi(ranks - 1, 0)) * rank_pitch_wu()
	return depth > 0.0 \
			and width <= QUARTER_REDEAL_MAX_ASPECT * depth * (1.0 + QUARTER_REDEAL_ASPECT_EPS)


## True once the block has been out of enemy contact for RESQUARE_CONTACT_CLEAR_TIME
## (_contact_clear_time), so a re-square of its fold no longer counts it as in the fight.
func _contact_cleared() -> bool:
	return not _in_enemy_contact \
			and _contact_clear_time >= RESQUARE_CONTACT_CLEAR_TIME - RESQUARE_CONTACT_CLEAR_EPS


## Run a fresh order's re-square that waited for the block to leave enemy contact
## (_resquare_pending), holding ground, and validate the order's destination again in the grid
## it squares to. The order was validated (clamp_order_destination, which reads the fold) while
## the block still stood in its folded grid; the re-square turns the footprint after that, so
## the march leg is checked again from here, as any write of move_target is. A destination
## still clear is kept as it is.
func _run_waiting_resquare() -> void:
	_square_fold_for_order(true)
	if has_move_target and has_requested_move_target:
		move_target = requested_move_target


## Fold an engage turn-in-place still in progress into _formation_angle where the men stand, and
## clear it. The men hold their places while the heading turns (the slot grid turns with it and
## the bodies wait), so dropping the turn instead would leave the grid turned by the partial
## turn with every man off his slot. No frontage reshape follows (_settle_engage_turn's): the
## turn did not finish. A no-op when no engage turn is in progress.
func _fold_engage_turn_in_progress() -> void:
	if _engage_turn_target == Vector2.ZERO:
		return
	var turned: float = angle_difference(_engage_turn_start_facing.angle(), facing.angle())
	if turned != 0.0:
		_formation_angle = wrapf(_formation_angle - turned, -PI, PI)
		_drill_turn_fold = 0.0   # the fold no longer comes from drills alone
		_absorbed_fold = 0.0   # nor from absorbs alone (_bleed_absorbed_fold)
		_render_dirty = true
	_engage_turn_target = Vector2.ZERO
	_engage_turn_enemy = null
	_engage_turn_old_files = 0


## Arm the atomic-drill response beat: the unit holds for atomic_response_delay seconds
## before _think starts advancing the freshly-installed drill order. Reuses the same
## _order_response_timer freeze move orders count down (start_order_response above), so
## the two delays compose via max rather than stacking, and the drill inherits the
## freeze's existing contract (a fighting unit is never gated -- _can_drill refuses
## drills in combat anyway). Unlike start_order_response this does NOT re-square the
## grid or drop an engage turn: a drill manages its own geometry.
##
## It drops an order's re-square still waiting on contact (_resquare_pending). The drill is the
## later order, and a later order decides afresh. Left waiting, the re-square would run once the
## drill settles and square the whole fold, the drill's turn with it (_square_fold_for_order
## cannot tell the two apart), undoing the drill. It cannot run first: a re-square still waiting
## when the drill is ordered is one whose block has not been clear of contact for
## RESQUARE_CONTACT_CLEAR_TIME (or one held by an engage turn), since a cleared one runs on the
## tick it clears (_advance_grid_lag). The next move or attack order squares whatever fold then
## stands. A re-square already turning out (_grid_lag_resquare) is kept: it is a lag behind the
## heading, which the drill turns along with the fold, so it squares only its own residue.
func _start_atomic_response() -> void:
	_resquare_pending = false
	guide_path = PackedVector2Array()   # a drill is a new order too: the old route is gone
	_forget_cycle_charge()   # and no pull-back or way back outlives it
	_order_response_timer = maxf(_order_response_timer, atomic_response_delay)


## Commit a pending reform-before-move hold: hand the REFORM leaf's stored destination off to
## the normal move machinery and advance the tree cursor onto that leaf's next sibling (the
## march this hold was parked in front of) -- the same upward cascade _advance_order_tree
## already uses for any other completed leaf. Called when the hold's timer expires (or it
## settles early) or a fighting unit receives a move order with reform=true (fights can't be
## made to hold for reform).
func _commit_pending_reform() -> void:
	var reform_leaf: Order = active_leaf()
	move_target = reform_leaf.target_pos
	has_move_target = true
	_advance_order_tree(reform_leaf)


## Fold another friendly regiment into this one: pool soldiers, blend the
## combat stats weighted by strength, and start with a cohesion debuff that
## decays. The absorbed unit is removed. Caller guarantees same team.
func absorb(other: Unit) -> void:
	if not pool_strength(other, MERGE_COHESION_FLOOR):
		return
	set_formation(formation_mode)
	other._merged_away()
	queue_redraw()


## The strength half of a merge, shared with reinforcement insertion: pool `other`'s
## soldiers and max_soldiers into this unit, blend the combat stats weighted by strength,
## drop cohesion to `cohesion_floor`, and widen the body. Leaves `other` in play and the
## formation untouched -- absorb adds the spatial finish (a set_formation re-square and the
## removal), an insertion carries the bodies across itself and must NOT re-square, which
## would reset every shield hold angle the transfer just preserved. False when there is
## nothing to pool (both empty), in which case nothing changes.
func pool_strength(other: Unit, cohesion_floor: float) -> bool:
	var a: float = float(soldiers)
	var b: float = float(other.soldiers)
	var total: float = a + b
	if total <= 0.0:
		return false
	pooling.emit(other)
	max_soldiers += other.max_soldiers
	# Strength-weighted blend so the bigger regiment dominates the result.
	attack = int(round((attack * a + other.attack * b) / total))
	defense = int(round((defense * a + other.defense * b) / total))
	morale = (morale * a + other.morale * b) / total
	fatigue = (fatigue * a + other.fatigue * b) / total
	soldiers += other.soldiers
	# Strangers debuff and a wider body for the combined regiment -- capped so the
	# footprint never grows past melee reach (which would deadlock contact).
	cohesion = cohesion_floor
	separation_radius = minf(maxf(separation_radius, other.separation_radius) + 2.0,
		SEPARATION_RADIUS_MAX)
	_base_separation_radius = separation_radius
	note_front_depth()   # pooled strength deepens the block mid-tick
	return true


## Remove a unit that has been absorbed by a merge (not a battle death). Any relief this
## unit was running dies with its orders queue (_remove_from_play -> clear_orders); a
## partner's relief pointing AT this unit resolves via UnitRelief.update's gone check.
func _merged_away() -> void:
	_remove_from_play()



# --- Death & routing -------------------------------------------------------

## Annihilated: every soldier lost to combat while still on the field (see
## UnitCombat.register_casualties's soldiers <= 0 check) --- distinct from a routing unit
## being shattered (stays in play, fleeing) or escaping (leaves play, but got away).
func _die() -> void:
	_remove_from_play()


## Shared teardown for leaving the battle (a death or a merge): mark dead,
## deselect, leave the units group, and free.
func _remove_from_play() -> void:
	state = State.DEAD
	selected = false
	clear_orders()
	remove_from_group("units")
	remove_from_group("routers")   # no-op unless removing a routing unit
	queue_free()


func _rout() -> void:
	if state == State.ROUTING:
		return
	# A routed unit is no formation: each man runs on his own (SoldierFlightStep), from the speed
	# his own body carries, so the unit keeps no travel of its own. A far-tier unit has no men,
	# and its aggregate record starts its flight (_far_flight) from whatever speed it was already
	# carrying toward its refuge: none for a FIGHTING unit, whose _approach_velocity can still
	# hold the lean-in toward its opponent until the first strike spends it.
	if state == State.FIGHTING:
		_far_flee_pace = 0.0
	else:
		var refuge: Vector2 = SoldierFlight.refuge_direction(self, position)
		_far_flee_pace = clampf(_approach_velocity.dot(refuge), 0.0, flee_speed())
	# _process_rout returns before the idle decay, so a pre-rout velocity left here would sit
	# frozen through the rout and coast the rallied unit off along it on its first idle tick.
	_approach_velocity = Vector2.ZERO
	_current_speed = 0.0
	_sim_pulling_up = PackedByteArray()
	_fighting_men = PackedInt32Array()   # a routed man fights only when cornered (SoldierBreakOut)
	_fighting_men_prev = PackedInt32Array()
	_sim_rally_post = PackedByteArray()
	RallyLeaders.note_posts(self)   # before the first of them falls in the flight
	_sim_flight_dir = PackedVector2Array()
	_sim_is_cornered = PackedByteArray()
	_sim_flight_own = PackedByteArray()
	_sim_chase_dir = PackedVector2Array()
	_sim_chase_seen = PackedVector2Array()
	_sim_riding_back = PackedByteArray()
	_sim_rounds = PackedVector2Array()
	state = State.ROUTING
	selected = false
	target_enemy = null
	has_move_target = false
	# A rout drops every in-progress maneuver: clear_orders interrupts the current order
	# (any in-place turn, wheel, or the rear-move march parked on it dies with the queue,
	# taking any REFORM leaf hold with it).
	clear_orders()
	_reform_on_arrival = false
	_engage_turn_target = Vector2.ZERO # cancel any engage re-face turn
	FacesFront.forget(self)
	_engage_turn_enemy = null
	# A cycle charge's pull-back and the way back it rides on die with the rout: a rallied unit
	# drives in afresh, noting its way back off its own next run. Forgotten here, since a router
	# never thinks, and clear_orders forgets it only for a unit with an order in flight.
	_forget_cycle_charge()
	_pin_down_exposure_cd = 0.0        # a rout ends the exposure window instead of freezing it open
	# The men leave the grid: nothing lays them out or steers them onto it while they run, and
	# the rally deals the grid afresh from where they stand (_rally). What the grid carried is
	# settled here so nothing reads it stale: a lag still trailing the heading is folded in, a
	# re-square waiting on contact is dropped with the order, and an armed mirror is baked.
	_fold_grid_lag()
	_resquare_pending = false
	_absorbed_fold = 0.0
	_contact_clear_time = 0.0   # a router's ticks do not count it (_advance_grid_lag)
	_bake_formation_mirror()
	_drill_turn_fold = 0.0
	clear_couple_transit()             # the flight scatters the walkers; nothing is in transit
	_rout_timer = rout_time
	# Deliberately no `_shattered = false` here: a fresh rout starts "broken" (recoverable)
	# only when it wasn't already permanently shattered, and leaving `_shattered` untouched is
	# what keeps that guarantee from being quietly undone by a later morale collapse.
	_combat_intermixing = 0.0
	remove_from_group("units")   # no longer counts as a fighting unit
	add_to_group("routers")
	# Routing is contagious: shake nearby friends. Guarded like the shockwave spawn below --
	# tick_morale() can drive a unit to _rout() from outside the scene tree (a bare Unit in
	# a unit test, or any other caller that never added it), and get_tree() is null there.
	if is_inside_tree():
		for u in get_tree().get_nodes_in_group("units"):
			var friend: Unit = u as Unit
			if friend != null and friend.team == team:
				# OPTIMIZATION: Use distance_squared_to instead of distance_to to avoid expensive sqrt
				if position.distance_squared_to(friend.position) < ROUT_SHOCK_RADIUS * ROUT_SHOCK_RADIUS:
					friend.morale -= 12.0
	# Cosmetic morale-shock ripple marking the area allies were shaken. Spawned on
	# the deterministic sim tick but animated/faded on render time, in no sim group, so
	# it has no simulation/replay/determinism impact. Guarded like the volley trail.
	if is_inside_tree():
		RoutShockwave.spawn(get_parent(), global_position, ROUT_SHOCK_RADIUS, team_color)
	queue_redraw()


## One routing tick of the unit itself. Its men flee on their own (SoldierFlightStep, run by
## Battle's soldier tick), and `position` reads their centroid (SoldierBodies.couple); a far-tier
## unit, which has no men, runs its aggregate flight instead (_far_flight). The unit escapes once
## every man has left retreat_bounds (_fled_clear). Morale, the rally and the shatter stay the
## regiment's own, as morale does everywhere in the sim.
func _process_rout(delta: float) -> void:
	if tier == FormationTier.FAR:
		if not _far_flight(delta):
			return
	elif _fled_clear():
		_escape()
		return

	# A SHATTERED unit has lost its nerve for good: it just keeps fleeing, with no morale
	# recovery and no rally check ever again. The only way out from here is _escape().
	if _shattered:
		queue_redraw()
		return

	# Still "broken" (recoverable): the regiment's nerve steadies as it flees, while below
	# the baseline morale ticks up toward it at a rate proportional to the remaining gap,
	# so it recovers quickly at first and levels off. A unit already above the baseline has
	# nothing to recover toward.
	if morale < ROUT_RALLY_BASELINE:
		morale += (ROUT_RALLY_BASELINE - morale) * ROUT_MORALE_RECOVER_RATE * delta

	# Rally the moment morale recovers past the threshold, provided contact is broken and
	# enough men remain -- the unit needn't run out the full timer or reach the edge.
	# Note: a unit that enters routing with morale already >= rally_morale_threshold rallies
	# on the first call here (a one-tick rout). In practice routing is triggered by depleted
	# morale so this is dormant; keep it in mind if non-morale rout triggers are ever added.
	if morale >= rally_morale_threshold and _can_rally():
		_rally()
		return

	_rout_timer -= delta
	if _rout_timer > 0.0:
		queue_redraw()
		return
	# Timer ran out: a unit that broke contact and kept enough men RALLIES back into
	# the fight; one still in contact, or gutted past reforming, SHATTERS --- it keeps
	# fleeing (still on the field, still fightable) but can never recover morale or rally
	# again from here on.
	if _can_rally():
		_rally()
	else:
		_shatter()


## Whether every man of this close-tier router has left retreat_bounds, the field plus the
## margin a router may flee into. A unit with no bodies reads its `position` instead.
func _fled_clear() -> bool:
	if _sim_soldier_pos.is_empty():
		return not retreat_bounds.has_point(position)
	for p in _sim_soldier_pos:
		if retreat_bounds.has_point(p):
			return false
	return true


## A far-tier router's aggregate flight: far tier keeps one record per formation and no men, so
## the record runs from its centre toward the refuge its men know (SoldierFlight.
## refuge_direction) at a pace that builds to flee_speed() at `accel`. Returns false once the
## step would leave retreat_bounds, after escaping.
## TODO(#2019): the record's facing does not follow its flight, and a far rally keeps its old fold.
func _far_flight(delta: float) -> bool:
	_far_flee_pace = move_toward(_far_flee_pace, flee_speed(), accel * delta)
	var way: Vector2 = SoldierFlight.refuge_direction(self, position)
	var next: Vector2 = position + way * _far_flee_pace * delta * WaterUnderfoot.block_pace(self, way, _far_flee_pace)
	if next.x < retreat_bounds.position.x or next.x > retreat_bounds.end.x \
			or next.y < retreat_bounds.position.y or next.y > retreat_bounds.end.y:
		_escape()
		return false
	position = next
	return true


## One tick of a bounded turn still `diff` (rad) off its target: the turn rate moves from
## `rate` toward the fastest rate that can still stop on the target at `turn_accel` (sqrt(2 a d),
## the profile a body arrives on its slot with), capped at `max_rate`, and changes by at most
## `turn_accel` * `delta`. Returns this tick's rate. Used by the slot grid's turn after a small
## heading correction (_advance_grid_lag) and a small combat re-face's wheel.
static func bounded_turn_step(rate: float, diff: float, max_rate: float, turn_accel: float,
		delta: float) -> float:
	var wanted: float = signf(diff) * minf(max_rate, sqrt(2.0 * turn_accel * absf(diff)))
	return move_toward(rate, wanted, turn_accel * delta)


## The fastest a block's slot grid turns at a bounded rate (rad/s), after a small heading
## correction (_advance_grid_lag). It is the rate at which the farthest slot (the block's
## corner, at _formation_local_half_extents().length() from the anchor) sweeps sideways at
## jog_speed, the pace a body's arrival term closes on a moving slot at (SoldierBodies.step caps
## arrival at jog_speed). INF for a block with no extent. `radius` lets a caller that already
## holds that corner radius pass it in instead of paying for a second O(soldiers) slot walk.
func bounded_turn_rate(radius: float = -1.0) -> float:
	if radius < 0.0:
		radius = _formation_local_half_extents().length()
	return jog_speed / radius if radius > 0.0 else INF


## How fast a bounded grid turn's rate builds or sheds (rad/s^2): the rate at which the block's
## farthest slot's sideways speed changes at the bodies' own acceleration (SoldierBodies.step's
## max(accel, BODY_ACCEL_FLOOR)). INF for a block with no extent. `radius` as for
## bounded_turn_rate.
func bounded_turn_accel(radius: float = -1.0) -> float:
	if radius < 0.0:
		radius = _formation_local_half_extents().length()
	return maxf(accel, SoldierBodies.BODY_ACCEL_FLOOR) / radius if radius > 0.0 else INF


## Whether a routed unit recovers rather than shatters when its rout times out:
## it must have broken contact and still field enough men to reform (>= shatter_strength_frac
## of its max). Contact is broken when no man of a living enemy regiment that is not routing
## stood in reach of one of its men as the units began to act (ManContact.HELD): each man knows
## whether a foe still stands within a weapon's reach of him, and the regiment cannot re-form
## while one of its men is still in the press, wherever the regiments' centres stand.
## TODO(#1996): the rally stays the regiment's, as its morale is, until each man breaks and
## recovers on his own.
## A pair where either side has no men to read (a far-tier block, or marks not filled this frame:
## _no_men_between) is measured between the regiments:
## an enemy within RALLY_CONTACT_RADIUS, or in frontal or side melee contact past it
## (MeleeFrontLine), holds the rally. Positions + counts only, so it's deterministic and
## replay-safe.
## Its men must also have a leader of their own near them to rally on (RallyLeaders.leader).
func _can_rally() -> bool:
	return _clear_to_rally() and (not _rallies_on_a_man() \
			or RallyLeaders.leader(self, _enough_to_rally()) != RallyLeaders.NOBODY)


## The fewest men this unit can re-form with (shatter_strength_frac of its full strength).
func _enough_to_rally() -> int:
	return int(round(max_soldiers * shatter_strength_frac))


## Whether this unit's men look for a man of their own to rally on. A unit with no bodies has none.
func _rallies_on_a_man() -> bool:
	return rally_on != RallyLeaders.On.ANYWHERE and tier != FormationTier.FAR \
			and not _sim_soldier_pos.is_empty()


## Whether enough of this unit's men are left to re-form and none is still in the press.
func _clear_to_rally() -> bool:
	if soldiers < _enough_to_rally():
		return false
	if reads_men_this_frame() and _men_in_reach(ManContact.HELD):
		return false
	for o in get_tree().get_nodes_in_group("units"):
		var e: Unit = o as Unit
		if e == null or e.team == team or e.state == State.DEAD or not _no_men_between(e):
			continue
		# Strictly inside the radius, or in melee contact at the pair's frontal or side range.
		var d_sq: float = position.distance_squared_to(e.position)
		if d_sq < RALLY_CONTACT_RADIUS * RALLY_CONTACT_RADIUS or MeleeFrontLine.within_contact(
				self, e, maxf(attack_range, e.attack_range) + RADIUS + e.RADIUS, d_sq):
			return false
	return true


## Recover from a rout: the unit reforms under the player's control at low,
## fragile morale and rejoins the fightable units -- the inverse of the state/group
## changes _rout() made. It can be re-ordered, and can break again, from here.
## The unit's grid is laid at once where its men will stop (_reform_where_men_will_stop), and each
## man pulls up from his run on his own, at his braking rate, until his own speed is under a jog
## and he can stop at his place, then walks to it (SoldierBodies.pull_up).
func _rally() -> void:
	state = State.IDLE
	# Keep whatever nerve the unit steadied to while fleeing, but never below the fragile
	# floor -- a unit that rallies the instant its timer expires still reforms shaken.
	morale = maxf(morale, RALLY_MORALE)
	_rout_timer = 0.0
	_far_flee_pace = 0.0
	# A close-tier unit's men pull up from their run each on his own; a far-tier unit has no men to
	# pull up, and its aggregate flight stops where it rallies.
	if tier != FormationTier.FAR:
		var leader: int = RallyLeaders.leader(self, _enough_to_rally()) if _rallies_on_a_man() \
				else RallyLeaders.NOBODY
		_reform_where_men_will_stop(leader)
		_sim_rally_post = PackedByteArray()
		_sim_pulling_up = PackedByteArray()
		_sim_pulling_up.resize(_sim_soldier_pos.size())
		_sim_pulling_up.fill(1)
	# The orders queue (route legs included) was already dropped by _rout()'s
	# clear_orders(), so a rallied unit reforms with no orders.
	remove_from_group("routers")
	add_to_group("units")
	queue_redraw()


## Lay a rallied unit's grid out on where its men will stop (rally_stops): its centre on their
## centroid, and each man dealt from his own stopping point (_reform_where_men_stand, which reads
## the bodies, reads the stopping points in their place for the deal). Every man counts, and no
## man waits on another: each then pulls up on his own (SoldierBodies.pull_up). A grid whose
## footprint would reach past the field's edge (field_bounds) or lie on rock is drawn back toward
## where the men stand now until the whole of it is on clear field, as a move order's destination
## is (OrderFootprint.clamp_destination, clamp_order_destination), so no man is dealt a place
## inside the rock or off the field. Men who stand off the field already are drawn in no deeper.
## TODO(#1954): a unit that falls in on its own men, rather than on a grid laid while they still run.
## The men re-form on the man `leader`, if there is one: the grid is laid with his own place where
## he will stop, and the others are on their way to it (_reform_on).
func _reform_where_men_will_stop(leader: int = RallyLeaders.NOBODY) -> void:
	var stops: PackedVector2Array = rally_stops()
	if stops.is_empty():
		_reform_where_men_stand()
		return
	var here: PackedVector2Array = _sim_soldier_pos
	var now := Vector2.ZERO
	for p in here:
		now += p
	now /= float(maxi(1, here.size()))
	_sim_soldier_pos = stops
	var centre := Vector2.ZERO
	for p in stops:
		centre += p
	position = centre / float(stops.size())
	_reform_where_men_stand()
	formation_slots(soldiers, false)   # a square or file-major deal is made now, from the stops
	_sim_soldier_pos = here
	if leader == RallyLeaders.NOBODY or not _reform_on(leader, stops[leader], now):
		position = _drawn_onto_open_field(now, position)
		KeepersRally.form_up(self)


## Where the grid laid at `at` comes to lie once drawn back toward `now`, the men's centroid, as far
## as its footprint reaches past the field's edge or lies on rock.
func _drawn_onto_open_field(now: Vector2, at: Vector2) -> Vector2:
	var field: PathField = PathField.for_unit(self)
	if field != null and not field.has_block_terrain():
		field = null
	var body: float = soldier_body_radius()
	return OrderFootprint.clamp_destination(field, now, at, facing.rotated(PI * 0.5),
			_formation_local_half_extents() + Vector2(body, body), order_clear_step,
			order_clear_tolerance, field_bounds)


## Re-form on the man `leader`, who will stop at `stop`: his own place comes to lie there, and every
## other man is on his way to his (_sim_riding_back), as riders are who come back to their troop from
## a chase: until he is in it, the unit stands where the leader and those in their places stand
## (SoldierBodies.couple). So it forms where the leader is, not at the middle of its scattered men.
## Returns false, and moves nothing, when he will stop where the unit has no room to form on him, by
## the field's edge or a rock (_drawn_onto_open_field, from the men's centroid `now`).
func _reform_on(leader: int, stop: Vector2, now: Vector2) -> bool:
	KeepersRally.form_on(self, leader)
	var places: PackedVector2Array = soldier_world_slots(soldiers)
	if leader >= places.size():
		return false
	var at: Vector2 = position + stop - places[leader]
	if _drawn_onto_open_field(now, at).distance_to(at) > soldier_body_radius():
		return false
	position = at
	_sim_riding_back.resize(_sim_soldier_pos.size())
	_sim_riding_back.fill(SoldierPursuitStep.BACK)
	_sim_riding_back[leader] = SoldierPursuitStep.LEADS
	return true


## Where each man will come to rest running on along his velocity at his braking rate
## (SoldierBodies.body_brake_accel_for or decel, the faster): v^2 / (2 a) ahead of him. A man whose run meets
## rock slides on along its face, braking, as the body guard leaves him only the part of his
## velocity along it (GrownRock.run_stop).
func rally_stops() -> PackedVector2Array:
	var out := PackedVector2Array()
	var rate: float = maxf(SoldierBodies.body_brake_accel_for(self), decel)
	if rate <= 0.0:
		return out
	var field: PathField = PathField.for_unit(self)
	var grown: Array[Rect2] = []
	if field != null and field.has_block_terrain():
		grown = field.grown_block_rects(soldier_body_radius())
	out.resize(_sim_soldier_pos.size())
	for i in range(out.size()):
		var at: Vector2 = _sim_soldier_pos[i]
		var v: Vector2 = _sim_body_vel[i] if i < _sim_body_vel.size() else Vector2.ZERO
		out[i] = GrownRock.run_stop(at, v * (v.length() / (2.0 * rate)), grown)
	return out


## Lay a rallied unit's grid out where its men stand: square to the heading they face, which
## couple() read off them while they ran, at their centroid, where couple() left `position`. The
## re-deal is stamped (_last_redeal_tick), so the demo defect scan judges the men's walk to their
## places as a transit, and it arms the standoff settle window as every other re-slot does, so the
## men walking to their places keep apart by the same body contact
## (SoldierBodies._separate_same_unit). With rally_deal STAND each man is then dealt the place
## nearest where he stands (deal_slots_where_men_stand); with OWN each keeps his own place in his
## own file.
func _reform_where_men_stand() -> void:
	_sim_flight_dir = PackedVector2Array()
	_sim_is_cornered = PackedByteArray()
	_sim_flight_own = PackedByteArray()
	_sim_chase_dir = PackedVector2Array()
	_sim_chase_seen = PackedVector2Array()
	_fold_grid_lag()
	_formation_angle = 0.0
	_absorbed_fold = 0.0
	_drill_turn_fold = 0.0
	_render_dirty = true
	_last_redeal_tick = Engine.get_physics_frames()   # the men walk to their new places
	_arm_standoff_settle_window(_reform_timeout())
	if rally_deal == RallyDeal.STAND:
		deal_slots_where_men_stand()


## Deal this unit's men places on its grid from where they stand, in whichever layout it uses:
## the row-major pairing at once, by lateral file with the short rear rank dealt on its own
## (UnitFormation.pair_slots_rear_rank_first), and the square pairing or the file-major
## assignment on their next slot query, by marking their file count stale so the query deals
## them from the bodies (_ensure_square_slot_assignment, _ensure_file_assignment). A unit with
## too few bodies to read keeps its current layout.
func deal_slots_where_men_stand() -> void:
	if in_square():
		_square_slot_files = -1
		return
	if _effective_file_major_reform():
		_file_assignment_files = -1
		return
	var live: PackedVector2Array = _slot_frame_positions(soldiers)
	if live.is_empty():
		return
	var files: int = maxi(1, formation_files(soldiers))
	var grid: PackedVector2Array = UnitFormation.slots(self, soldiers)
	_sim_soldier_row_slot = UnitFormation.pair_slots_rear_rank_first(live, grid, files,
			rank_pitch_wu() * 0.5, file_pitch_wu() * 0.5)
	_row_slot_files = files
	_row_layout_files = files


## Shatter: a routed ("broken") unit that couldn't recover in time --- still in contact,
## or gutted past reforming --- loses its nerve for good. It does NOT leave play: it stays
## on the field, still simulated, still fightable, and keeps fleeing forever (see
## _process_rout's _shattered branch) with no more morale recovery and no more rallying.
## The only way it ever leaves play from here is to flee clear of the map (_escape()), or
## be run down and annihilated in combat (soldiers reach zero, see UnitCombat).
func _shatter() -> void:
	_shattered = true


## Escape: a routing unit (broken or shattered) whose flight carried it past the
## retreat_bounds margin has fled clear of the battlefield entirely --- gone for good, but
## got away rather than being run down. The terminal counterpart to a rally; reuses the
## synchronous group teardown so it never lingers in a spatial-hash / separation scan
## after leaving play (queue_free() alone defers to end of frame).
func _escape() -> void:
	escaped.emit()
	_remove_from_play()


# --- Visuals ------------------------------------------------------------------

# Individual-soldier rendering (Stage A). The regiment is drawn as a formation
# block of one small mark per living soldier (cosmetic only — never fed back into the
# sim), packed roughly within the unit's footprint so the on-field size still matches
# the collision RADIUS. Wider-than-deep, like a real formation.
# Historically-grounded metric values: FORMATION_SPACING is the synaspismos
# ("locked shields") SLOT-CENTER pitch, ~0.45 m (Battle.WORLD_UNITS_PER_METER = 20).
# The interval includes the soldier (Asclepiodotus Tactics 4: right-shoulder to
# right-shoulder); derived edge-to-edge clearance is file_clearance_wu(). That
# floor is FORMATION_TIGHT. FORMATION_NORMAL is pyknosis at 2x (~0.9 m), the
# default fighting order. FORMATION_LOOSE is true open order at 4x (~1.8 m),
# the marching / file-relief density. See NORMAL_SPACING_SCALE /
# LOOSE_SPACING_SCALE and docs/SPEED_VERIFICATION.md. A foot soldier's mark is
# sized to match the Tight floor -- shoulder-to-shoulder at synaspismos, no gap
# and no overlap. Cavalry marks are sized to a horse's ~1 m body width, and the
# loadout's 1 m x 3 m pitches are the Tight / knee-to-knee preset on the same
# identity. World-units, not px.
const FORMATION_SPACING: float = 0.45 * WorldScaleRef.WU_PER_M   # metres between soldier marks (synaspismos density)
const FORMATION_ASPECT: float = 1.7     # files-to-ranks ratio (> 1 = wider than deep)
const MARK_RADIUS: float = 0.225 * WorldScaleRef.WU_PER_M   # foot soldier mark (0.45 m across)
const CAV_MARK_RADIUS: float = 0.5 * WorldScaleRef.WU_PER_M   # cavalry marks are larger (1 m horse body)

# Zoom level-of-detail. Zoomed out, each soldier is a flat geometric mark (a
# disc / rect / diamond) — cheap and legible at a glance. Zoomed in past
# LOD_ZOOM_IN the marks become detailed figure silhouettes (a standing soldier,
# a mounted rider), so the regiment reads as a crowd of individuals rather than a
# field of dots. The swap reverts below LOD_ZOOM_OUT; the gap between the two is
# hysteresis so the figures don't flicker on and off at the threshold.
const LOD_ZOOM_IN: float = 1.55
const LOD_ZOOM_OUT: float = 1.30
# The figure-silhouette geometry and its foot-render-kind enum (FOOT_INFANTRY / SPEAR /
# ARCHER) live in UnitMeshes; _foot_kind maps a unit's type flags onto one of them.
const FLAG_POLE_BASE_GAP: float = 34.0  # px above the block extent where the pole foot sits
const FLAG_POLE_HEIGHT: float = 18.0    # pole from above-bar to flag attachment point
const FLAG_FINIAL_OFFSET: float = 1.5   # brass finial centre above the pole tip
const FLAG_FINIAL_RADIUS: float = 1.6   # brass finial radius
const FLAG_WIDTH: float = 12.0          # horizontal extent of the flag rectangle
const FLAG_HEIGHT: float = 8.0          # vertical extent of the flag rectangle
# Facing pip size, as a fraction of the mark radius -- small enough to read as
# a facing cue on the figure, not a second body.
const FACING_PIP_RADIUS_FRACTION: float = 0.35


const PRONE_COLOR: Color = Color(0.22, 0.22, 0.22, 0.80)   # dark grey, 80% alpha — felled soldiers are slightly translucent; stacks with rout modulate (0.45) to 0.36 for "prone AND routing"

# Dev/debug visual (Settings.show_engaged_highlight): tints a soldier bright amber when its
# index is in engaged_soldier_indices() -- i.e. the sim actually treats it as a melee/contact
# candidate this tick. Distinct from PRONE_COLOR (dark grey) and team colors (which stay pure
# hues) so it reads unambiguously at a glance.
const ENGAGED_HIGHLIGHT_COLOR: Color = Color(1.0, 0.80, 0.05)

# Always-on visual (not a debug toggle -- see _sim_soldier_broken's own doc comment): tints a
# soldier that has individually broken from its unit's shield-lock under encirclement. A
# distinct hue from ENGAGED_HIGHLIGHT_COLOR's amber so the two never read as the same thing --
# a broken soldier is a real gameplay-relevant state change the player should be able to see
# at a glance, not an opt-in dev overlay.
const BROKEN_HIGHLIGHT_COLOR: Color = Color(0.85, 0.15, 0.15)


## Which color a single soldier's mark should draw in this frame -- prone always wins (a felled
## soldier's dark tint is a more important signal than either highlight), then the broken tint
## (a real gameplay state, always shown), then the engaged debug highlight (opt-in, only when
## the debug toggle is on AND this soldier is actually in the engaged set), else the normal
## white. `prone_progress` (0 = standing, 1 = fully fallen) LERPS toward PRONE_COLOR rather than
## switching to it at a threshold, so the tint eases in alongside the pose transform instead of
## snapping the instant the soldier goes down -- at the exact endpoints (0.0 / 1.0) this returns
## the identical colors the old boolean form did. Pure -- a function of its four args only, so
## it's directly unit-testable without a live MultiMesh (whose instance data isn't
## synchronously readable back in headless tests -- see the MultiMesh instance-transform
## gotcha this mirrors).
static func _soldier_render_color(prone_progress: float, engaged_highlight_on: bool, is_engaged: bool,
		is_broken: bool = false) -> Color:
	var base: Color = Color.WHITE
	if is_broken:
		base = BROKEN_HIGHLIGHT_COLOR
	elif engaged_highlight_on and is_engaged:
		base = ENGAGED_HIGHLIGHT_COLOR
	# Special-cased at the exact endpoints rather than trusting lerp(..., 1.0)/lerp(..., 0.0)
	# to land bit-exact -- floating-point rounding through the lerp arithmetic can differ from
	# the literal constant in the last bit, which fails an exact Color equality check even
	# though the two are visually and numerically identical.
	if prone_progress >= 1.0:
		return PRONE_COLOR
	if prone_progress <= 0.0:
		return base
	return base.lerp(PRONE_COLOR, prone_progress)


# --- Soldier mark rendering ----------------------------------------------
# Render-time only: each living soldier draws as a mark at its simulated body position
# (_sim_soldier_pos). The render reads the sim; it never writes back into it.


## Build the cosmetic render layer: a ground shadow (Polygon2D) and two MultiMeshes
## (outline behind, body in front) for the soldier marks. z_index is RELATIVE to this
## node (z=3), so the children sit at: shadow eff 1, outline/body eff 2 — under this
## node's chrome (_draw at eff 3) but above the field (z=0). The body is added after the
## outline so it draws in front of it at the same effective z. One-time setup in _ready().
func _setup_flock_renderer() -> void:
	var mark_r: float = CAV_MARK_RADIUS if is_cavalry else MARK_RADIUS
	# Two LOD variants per unit: the flat geometric mark (zoomed out) and the
	# detailed figure silhouette (zoomed in). Both are built up front; _update_lod
	# swaps which pair the MultiMeshes draw as the camera zooms.
	_build_mark_meshes(mark_r)
	_build_figure_meshes(mark_r)

	_shadow = Polygon2D.new()
	_shadow.polygon = _ellipse_polygon()
	_shadow.color = Color(0, 0, 0, 0.22)
	_shadow.z_index = -2   # eff 1: above the field, below the marks
	add_child(_shadow)

	_mm_outline = MultiMesh.new()
	_mm_outline.transform_format = MultiMesh.TRANSFORM_2D
	_mm_outline.use_colors = true   # required for set_instance_color; outline always stays WHITE (body carries the prone tint)
	_mm_outline.mesh = _mark_outline_mesh
	_mmi_outline = MultiMeshInstance2D.new()
	_mmi_outline.multimesh = _mm_outline
	_mmi_outline.z_index = -1   # eff 2
	add_child(_mmi_outline)

	_mm_body = MultiMesh.new()
	_mm_body.transform_format = MultiMesh.TRANSFORM_2D
	_mm_body.use_colors = true     # per-instance tint for prone soldiers
	_mm_body.mesh = _mark_body_mesh
	_mmi_body = MultiMeshInstance2D.new()
	_mmi_body.multimesh = _mm_body
	_mmi_body.z_index = -1   # eff 2, added after the outline -> drawn in front of it
	add_child(_mmi_body)

	# Facing pip: a small directional mark layered on the figure at figure LOD only
	# (instance_count 0 -- and so invisible -- at mark LOD, where the mark itself rotates).
	# White so it reads against any team colour; sized well below the figure/mark radius so
	# it's a facing cue, not a second body.
	_facing_pip_mesh = UnitMeshes.pointer_mesh(mark_r * FACING_PIP_RADIUS_FRACTION)
	_mm_facing_pip = MultiMesh.new()
	_mm_facing_pip.transform_format = MultiMesh.TRANSFORM_2D
	_mm_facing_pip.mesh = _facing_pip_mesh
	_mmi_facing_pip = MultiMeshInstance2D.new()
	_mmi_facing_pip.multimesh = _mm_facing_pip
	_mmi_facing_pip.modulate = Color(1, 1, 1, 0.9)
	_mmi_facing_pip.z_index = -1   # eff 2, drawn in front of the body (added last)
	add_child(_mmi_facing_pip)

	# The render reads _sim_soldier_pos directly; those bodies are seeded on the first
	# physics tick (Battle._on_soldier_tick -> SoldierBodies.step), so the marks appear
	# from frame 1. Size the shadow/chrome from the formation extent up front, measured
	# about the slot grid's own centre so a standing anchor offset can't inflate the ring.
	_block_extent = SoldierFlock.compute_extent(self, formation_slots(soldiers),
			_slot_anchor_centre())
	_update_shadow()


## Flat geometric mark meshes (zoomed-out LOD). Per-type shapes so soldiers read
## differently at a glance: spearmen = tall thin rectangle (shaft), archers =
## All three are now compact *directional* glyphs so that rotating each instance by its
## soldier's facing reads as an arrow at any angle: spearmen = a flat-backed dart, archers
## = a directional kite, cavalry/infantry = the standard pointer (semicircle + triangle
## tip). All three reach about as far forward as the pointer and stay no longer along the
## facing axis, so a rotated rank can't merge into a bar. The earlier spearmen rect and
## archer diamond were elongated/symmetric and, laid flat across a rank, striped.
## Keyed off _foot_kind() (docs/soldier-loadout-design.md phase 3), so the mark shape and
## the figure-LOD silhouette below share one archetype source instead of duplicating the
## selection logic.
func _build_mark_meshes(mark_r: float) -> void:
	match _foot_kind():
		UnitMeshes.FOOT_SPEAR:
			_mark_body_mesh    = UnitMeshes.dart_mesh(mark_r * 1.15)
			_mark_outline_mesh = UnitMeshes.dart_mesh(mark_r * 1.15 + 0.6)
			_mark_edge_mesh    = UnitMeshes.dart_mesh((mark_r * 1.15 + 0.6) * selected_mark_edge_scale)
		UnitMeshes.FOOT_ARCHER:
			_mark_body_mesh    = UnitMeshes.kite_mesh(mark_r * 1.15)
			_mark_outline_mesh = UnitMeshes.kite_mesh(mark_r * 1.15 + 0.6)
			_mark_edge_mesh    = UnitMeshes.kite_mesh((mark_r * 1.15 + 0.6) * selected_mark_edge_scale)
		_:
			_mark_body_mesh    = UnitMeshes.pointer_mesh(mark_r)
			_mark_outline_mesh = UnitMeshes.pointer_mesh(mark_r + 0.6)
			_mark_edge_mesh    = UnitMeshes.pointer_mesh((mark_r + 0.6) * selected_mark_edge_scale)


## Detailed figure-silhouette meshes (zoomed-in LOD): a standing soldier for foot,
## a mounted rider for cavalry. Both are shared/cached like the mark meshes. Foot
## soldiers carry a per-type item (spear / bow / shield) matching their mark shape,
## oriented at that item's actual weapon/shield type's rest-pose hold angle
## (docs/soldier-loadout-design.md phase 3 -- weapon_rest_angle/shield_rest_angle,
## which resolve through LoadoutRegistry). Each is baked facing right and mirrored
## facing left, so the render can swap meshes to face the unit's march direction.
## Both angles are threaded through uniformly for every foot_kind, even though
## _foot_figure_polys only reads whichever one matches the kind's own held item
## (weapon for FOOT_SPEAR, shield for the infantry kind, neither for FOOT_ARCHER's
## bow) -- simpler than special-casing figure_mesh's cache key per kind, at the cost
## of an occasional cache entry that's geometrically identical to another one under
## a different unused angle.
func _build_figure_meshes(mark_r: float) -> void:
	var foot_kind: int = _foot_kind()
	var weapon_hold: float = weapon_rest_angle()
	var shield_hold: float = shield_rest_angle()
	_figure_body_mesh = UnitMeshes.figure_mesh(is_cavalry, foot_kind, mark_r, false, false,
			weapon_hold, shield_hold)
	_figure_outline_mesh = UnitMeshes.figure_mesh(is_cavalry, foot_kind, mark_r, true, false,
			weapon_hold, shield_hold)
	_figure_body_mesh_flip = UnitMeshes.figure_mesh(is_cavalry, foot_kind, mark_r, false, true,
			weapon_hold, shield_hold)
	_figure_outline_mesh_flip = UnitMeshes.figure_mesh(is_cavalry, foot_kind, mark_r, true, true,
			weapon_hold, shield_hold)
	_figure_edge_mesh = UnitMeshes.figure_mesh(is_cavalry, foot_kind, mark_r, true, false,
			weapon_hold, shield_hold, selected_figure_edge)
	_figure_edge_mesh_flip = UnitMeshes.figure_mesh(is_cavalry, foot_kind, mark_r, true, true,
			weapon_hold, shield_hold, selected_figure_edge)


## Which foot-figure variant this unit uses, mirroring the per-type mark shapes
## (spearmen = shaft, archers = bow, everything else = shield). Cavalry ignores it.
##
## Prefers the soldier's actual equipped weapon type (docs/soldier-loadout-design.md
## phase 3) over the coarse anti_cavalry/is_ranged flags, since weapon_type_id is the
## field a weapon-switch order writes -- reading it here means the render follows a switch
## immediately instead of needing its own update. When Spearmen (anti_cavalry = true) draw
## their secondary sidearm blade, they switch from the spear shaft to the infantry shield/blade
## figure. Falls back to the flags when weapon_type_id doesn't resolve to either archetype
## (such as a synthetic unit built in a test that sets flags directly).
func _foot_kind() -> int:
	# Both shafted types share the shaft glyph: a held pilum reads as a shaft at this
	# scale, so a legionary switching pilum -> gladius visibly drops the shaft and
	# shows his shield instead (equip_weapon rebuilds these meshes).
	if weapon_type_id == LoadoutRegistry.WEAPON_SPEAR \
			or weapon_type_id == LoadoutRegistry.WEAPON_PILUM \
			or weapon_type_id == LoadoutRegistry.WEAPON_LANCE:
		return UnitMeshes.FOOT_SPEAR
	if weapon_type_id == LoadoutRegistry.WEAPON_SIDEARM:
		if anti_cavalry and weapon_type_id != spawn_weapon_type_id:
			return UnitMeshes.FOOT_INFANTRY
		return UnitMeshes.FOOT_ARCHER
	if anti_cavalry:
		return UnitMeshes.FOOT_SPEAR
	if is_ranged:
		return UnitMeshes.FOOT_ARCHER
	return UnitMeshes.FOOT_INFANTRY


## Unit-radius ellipse outline (pre-squished) for the ground shadow; scaled in _update_shadow().
func _ellipse_polygon(segments: int = 18) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(segments):
		var a: float = TAU * float(i) / float(segments)
		pts.push_back(Vector2(cos(a) * 1.1, sin(a) * 0.36))
	return pts



func _process(delta: float) -> void:
	_update_lod()
	if state == State.DEAD:
		if _mm_body.instance_count != 0:
			_mm_body.instance_count = 0
			_mm_outline.instance_count = 0
			_mm_facing_pip.instance_count = 0   # else pips linger a frame after a figure-LOD death
		return
	# Ease the flag's routing/normal translucency toward its target rather than snapping
	# (see ROUTING_ALPHA/ALPHA_FADE_RATE above) -- purely cosmetic, no gameplay effect.
	# Lives here (frame-rate _process), not _physics_process: a ROUTING unit's
	# _physics_process takes an early return before ever reaching its render tail, so an
	# update placed there would never run while a unit is actually routing -- the one
	# state that needs it. _draw() (where the flag is drawn) only re-executes on
	# queue_redraw(), so request one while the fade is still moving; once it settles,
	# stop asking for redraws on its account.
	var target_alpha: float = ROUTING_ALPHA if state == State.ROUTING else 1.0
	_render_alpha = move_toward(_render_alpha, target_alpha, ALPHA_FADE_RATE * delta)
	if not is_equal_approx(_render_alpha, _render_last_alpha):
		_render_last_alpha = _render_alpha
		queue_redraw()
	# Block extent depends only on the soldier count, frontage, and formation mode
	# (SQUARE/SHIELD_WALL/TESTUDO reshape the grid itself, not just frontage), not body
	# positions, so recompute (and reshape the shadow/chrome) only when one of those
	# changes — not the fresh PackedVector2Array the old path allocated every frame.
	var fr: int = UnitFormation.frontage(self)
	if soldiers != _render_extent_n or fr != _render_extent_frontage \
			or formation_mode != _render_extent_mode:
		_render_extent_n = soldiers
		_render_extent_frontage = fr
		_render_extent_mode = formation_mode
		# A far-tier block draws its marks on the formation grid itself, so a shape change
		# (count / frontage / density-mode) must relay the grid marks, not just the chrome.
		# Nothing else raises _render_dirty for a far unit (no bodies step), so raise it here.
		_render_dirty = true
		var new_extent: float = SoldierFlock.compute_extent(self, formation_slots(soldiers),
				_slot_anchor_centre())
		if not is_equal_approx(new_extent, _block_extent):
			_block_extent = new_extent
			_update_shadow()
			queue_redraw()
	# A standing anchor offset shifts the chrome's centre (block_centre_offset), which
	# also rotates with the block -- so chrome must re-place when the effective centre
	# changes (an offset set or cleared, or a square entry/exit dropping/re-arming a
	# standing one) and, while one stands, whenever the heading turns. A centred
	# block's chrome is facing-invariant and skips this entirely.
	var anchor_centre_x: float = _slot_anchor_centre().x
	if anchor_centre_x != _render_last_anchor_offset \
			or (anchor_centre_x != 0.0 and facing != _render_last_facing):
		_render_last_anchor_offset = anchor_centre_x
		_update_shadow()
		queue_redraw()
	# Marks mirror the simulated bodies. Refresh only when something visible changed: a body
	# moved (SoldierBodies.step raised _render_dirty), the facing turned (mark rotation,
	# figure mirror and conversio squash all key off it), the unit is fighting (front-rank
	# churn / prone flips), the instance count drifted from the body count, or a soldier's
	# prone-progress or strike-lunge ease is still mid-transition (_prone_easing_active /
	# _strike_easing_active, both set by the refresh itself below) -- a knocked-down
	# soldier's body velocity settles to rest (and ENGAGED_LINGER can outlast FIGHTING)
	# well before either ease finishes, and none of the other conditions fire once combat
	# moves on, so without these flags the ease would freeze partway instead of completing
	# (the exact "inert number" failure class already fixed for _current_speed/position).
	# The routing fade does NOT belong here -- it never touches the marks (see _apply_flock_color).
	if _render_dirty or facing != _render_last_facing or state == State.FIGHTING \
			or _mm_body.instance_count != _render_body_count() \
			or _prone_easing_active or _strike_easing_active:
		_render_dirty = false
		_render_last_facing = facing
		_refresh_flock_render(delta)


## Swap the soldier meshes between the flat marks and the detailed figures based on
## the camera zoom, with hysteresis so the two don't flicker at the threshold. Cheap:
## a viewport lookup, a float compare, and a MultiMesh.mesh reassignment only on the
## frame the level actually flips. Runs at render time, like the rest of the flock.
func _update_lod() -> void:
	if _mm_body == null:
		return
	var cam := get_viewport().get_camera_2d()
	if cam == null:
		return
	var want: bool = SoldierFlock.lod_should_detail(_detailed_lod, cam.zoom.x)
	# At the figure LOD the mesh also depends on facing: figures are mirrored to face the
	# unit's march direction. Re-evaluate when either the LOD level or the facing side flips.
	var flip: bool = want and facing.x < 0.0
	if want == _detailed_lod and flip == _figure_faces_left:
		return
	_detailed_lod = want
	_figure_faces_left = flip
	_apply_lod_meshes()


## Assign the mesh pair the MultiMeshes draw for the current LOD and, at the figure LOD,
## facing side. The flat marks are symmetric, so only the figures pick a left/right mirror.
## The facing pip only shows at figure LOD -- the flat mark already rotates to show
## facing, so a second indicator there would be redundant. _refresh_flock_render() runs
## right after so the pip's transforms are populated the same frame it appears, not a
## frame late (delta=0.0 here -- see that call's own comment).
func _apply_lod_meshes() -> void:
	_pick_lod_meshes()
	_mm_facing_pip.instance_count = _render_body_count() if _detailed_lod else 0
	# delta=0: this is a one-off re-application triggered by an LOD swap, not a per-frame
	# animation step -- it just re-renders at whatever prone progress each soldier already
	# has; the next regular _process tick continues easing it with a real delta.
	_refresh_flock_render(0.0)


## Hand the MultiMeshes the body and outline meshes for the current LOD, facing side and
## highlight.
func _pick_lod_meshes() -> void:
	var lit: bool = is_highlighted()
	if not _detailed_lod:
		_mm_body.mesh = _mark_body_mesh
		_mm_outline.mesh = _mark_edge_mesh if lit else _mark_outline_mesh
	elif _figure_faces_left:
		_mm_body.mesh = _figure_body_mesh_flip
		_mm_outline.mesh = _figure_edge_mesh_flip if lit else _figure_outline_mesh_flip
	else:
		_mm_body.mesh = _figure_body_mesh
		_mm_outline.mesh = _figure_edge_mesh if lit else _figure_outline_mesh


## Whether this unit's men are drawn with the selected edge.
func is_highlighted() -> bool:
	return selected or selected_in_replay


## Put the selected edge on the men, or take it off. Touches only meshes and colour, so it
## shows at once while the battle is paused and reads nothing from the simulation.
func _show_highlight() -> void:
	if _mm_body == null:
		return
	_pick_lod_meshes()
	_apply_flock_color()


## Number of marks the flock render draws: the simulated bodies at close tier, or the
## aggregate living count at far tier (whose marks sit on the formation grid — a far-tier
## unit carries no per-soldier positions to mirror, but it must still be visible).
func _render_body_count() -> int:
	return soldiers if tier == FormationTier.FAR else _sim_soldier_pos.size()


## Whether soldier `i` should render the broken-formation tint this frame: is_soldier_broken's
## own gate (see that method) plus the far-tier exclusion (a far-tier unit has no simulated
## bodies to tint). `far_tier` is passed in rather than read from `tier` directly so the
## caller's own far-tier check (already computed once per _refresh_flock_render call) isn't
## redone per soldier. Extracted as its own method (rather than inlined at the
## _refresh_flock_render call site) for the same reason _soldier_render_color/
## _facing_pip_transform are: MultiMesh instance data isn't synchronously readable back in
## headless tests, so the gating logic needs to be directly testable on its own.
func _soldier_is_broken_for_render(i: int, far_tier: bool) -> bool:
	return not far_tier and is_soldier_broken(i)


## Push the current mark positions/colours into the two MultiMeshes (1 instance per mark).
## The figures' facing is handled by a mesh swap (see _apply_lod_meshes), not a per-instance
## transform — MultiMesh 2D can't store a reflected (mirrored) instance transform. At figure
## LOD the facing pip carries the exact per-soldier facing instead, since the figure
## itself only mirrors left/right.
func _refresh_flock_render(delta: float) -> void:
	# A far-tier unit has no simulated bodies: draw its marks on the formation grid itself —
	# a pure function of the unit's aggregate fields (count, facing, formation shape), so this
	# is presentation only and revives no per-soldier sim state. The grid offsets are local to
	# the unit node (which itself marches), so a translating far block needs no per-frame
	# rewrite; facing/count/formation changes re-enter here via the _process refresh checks.
	var far_tier: bool = tier == FormationTier.FAR
	var far_locals := PackedVector2Array()
	var far_facings := PackedVector2Array()
	if far_tier:
		far_locals = formation_slots(soldiers)
		var grid_ang: float = facing.angle() + PI * 0.5 + grid_fold()
		for fi in range(far_locals.size()):
			far_locals[fi] = far_locals[fi].rotated(grid_ang)
		far_facings = soldier_world_facings(far_locals.size())
	var n: int = _render_body_count()
	if _mm_body.instance_count != n:
		_mm_body.instance_count = n
		_mm_outline.instance_count = n
	if _detailed_lod and _mm_facing_pip.instance_count != n:
		_mm_facing_pip.instance_count = n
	var sim_prone_n: int = _sim_prone.size()
	# Grown/shrunk to match n every call -- PackedFloat32Array.resize() preserves existing
	# values and zero-fills new entries, so a newly-added soldier starts standing (0.0), never
	# mid-fall, and a reaped one's slot is simply gone (any transient index-compaction mismatch
	# this causes is a purely cosmetic, one-frame-ish artifact, the same limitation every other
	# index-aligned per-soldier array in this file already accepts).
	if _render_prone_progress.size() != n:
		_render_prone_progress.resize(n)
	if _render_strike_progress.size() != n:
		_render_strike_progress.resize(n)
	# The engaged-soldier set -- the sim's own melee/contact selection -- feeds TWO
	# consumers now: the pre-existing Settings.show_engaged_highlight dev tint below, and
	# the always-on strike-lunge render offset (docs/soldier-loadout-design.md phase 3), so
	# it's built unconditionally at the close tier rather than gated behind the debug
	# toggle. A far-tier unit has no simulated bodies to look up (_render_body_count()
	# reads `soldiers`, not _sim_soldier_pos, for it), so both stay close-tier only, where
	# n == _sim_soldier_pos.size() as engaged_soldier_indices expects. Already per-frame
	# cached by engaged_soldier_indices() and read by other systems most ticks a unit is
	# actually fighting, so unconditional construction adds no new expensive path.
	var engaged_highlight_on: bool = Settings.show_engaged_highlight and not far_tier
	var engaged_lookup := PackedByteArray()
	if not far_tier:
		engaged_lookup.resize(n)
		for idx in engaged_soldier_indices(n):
			if idx >= 0 and idx < n:
				engaged_lookup[idx] = 1
	var mark_r: float = CAV_MARK_RADIUS if is_cavalry else MARK_RADIUS
	var lunge_dist: float = mark_r * STRIKE_LUNGE_RADIUS_FRACTION
	var still_easing: bool = false
	var still_easing_strike: bool = false
	for i in range(n):
		# Prone: ease the mark's squash/rotate and dark tint in via _render_prone_progress,
		# rather than switching at a threshold -- see that field's own doc comment.
		# (A far-tier unit tracks no prone timers; everyone draws standing.)
		var prone: bool = i < sim_prone_n and _sim_prone[i] > 0.0
		var prone_target: float = 1.0 if prone else 0.0
		_render_prone_progress[i] = move_toward(_render_prone_progress[i],
				prone_target, PRONE_EASE_RATE * delta)
		var pp: float = _render_prone_progress[i]
		if pp != prone_target:
			still_easing = true
		# Strike lunge: ease the mark/figure position forward while the soldier is in the
		# sim's engaged set, same "ease toward a target, never snap" idiom as prone above --
		# see _render_strike_progress's own doc comment. (A far-tier unit has no engaged set
		# either; everyone stays at rest.)
		var strike_target: float = 1.0 if not far_tier and engaged_lookup[i] == 1 else 0.0
		_render_strike_progress[i] = move_toward(_render_strike_progress[i],
				strike_target, STRIKE_EASE_RATE * delta)
		if _render_strike_progress[i] != strike_target:
			still_easing_strike = true
		var pos: Vector2 = far_locals[i] if far_tier else _sim_soldier_pos[i] - position
		var sf: Vector2 = facing
		if far_tier:
			sf = far_facings[i]
		else:
			sf = BodyTurn.of(self, i)
		if not far_tier:
			pos += _soldier_strike_offset(_render_strike_progress[i], sf, lunge_dist)
		var t: Transform2D
		if pp > 0.0:
			if _detailed_lod:
				t = Transform2D(lerp(0.0, PI * 0.5, pp), pos)
			else:
				var stand_basis := Transform2D(sf.angle(), Vector2.ZERO)
				t = Transform2D(stand_basis.x.lerp(Vector2(1.3, 0.0), pp),
						stand_basis.y.lerp(Vector2(0.0, 0.3), pp), pos)
		elif _detailed_lod and about_face_goal() != Vector2.ZERO:
			var progress: float = (facing.dot(-about_face_goal()) + 1.0) * 0.5
			var squash: float = abs(cos(progress * PI))
			t = Transform2D(Vector2(squash, 0.0), Vector2(0.0, 1.0), pos)
		elif not _detailed_lod:
			t = Transform2D(sf.angle(), pos)
		else:
			t = Transform2D(0.0, pos)
		_mm_body.set_instance_transform_2d(i, t)
		_mm_outline.set_instance_transform_2d(i, t)
		var is_engaged: bool = engaged_highlight_on and engaged_lookup[i] == 1
		var is_broken: bool = _soldier_is_broken_for_render(i, far_tier)
		_mm_body.set_instance_color(i, _soldier_render_color(pp, engaged_highlight_on, is_engaged, is_broken))
		_mm_outline.set_instance_color(i, Color.WHITE)
		if _detailed_lod:
			_mm_facing_pip.set_instance_transform_2d(i, _facing_pip_transform(pp, sf, pos))
	_prone_easing_active = still_easing
	_strike_easing_active = still_easing_strike
	_apply_flock_color()


## The facing pip's instance transform for one soldier: points along its exact
## facing at figure LOD (the figure mesh itself only mirrors left/right). A fully prone
## soldier has no meaningful facing to point along, so its pip collapses to zero scale
## instead of drawing an arrow off a body that's on the ground -- `prone_progress` (0 =
## standing, 1 = fully fallen) scales the pip down smoothly as the soldier falls, rather
## than switching to zero scale at a threshold; at the exact endpoints this returns the
## identical transforms the old boolean form did. Pure -- unit-testable independent of the
## live MultiMesh (whose instance data isn't synchronously readable back in headless tests).
static func _facing_pip_transform(prone_progress: float, sf: Vector2, pos: Vector2) -> Transform2D:
	var t := Transform2D(sf.angle(), pos)
	var scale: float = 1.0 - prone_progress
	t.x *= scale
	t.y *= scale
	return t


## The forward "lunge" render offset for a soldier actively striking
## (docs/soldier-loadout-design.md phase 3 -- engaged_soldier_indices()), easing in via
## `strike_progress` (0 = idle/marching, 1 = fully lunged) rather than a hard cosmetic
## snap -- see _render_strike_progress's own doc comment. Purely additive to the render
## position; combat/collision (_sim_soldier_pos) is untouched, so this can't change
## outcomes or determinism. `sf` is the soldier's own facing (assumed already a unit
## vector, matching every other caller in _refresh_flock_render that uses it via
## `.angle()` without renormalizing). Pure -- a function of its three args only, directly
## unit-testable without a live MultiMesh (whose instance data isn't synchronously
## readable back in headless tests, the same reason _soldier_render_color/
## _facing_pip_transform are extracted this way).
static func _soldier_strike_offset(strike_progress: float, sf: Vector2, lunge_dist: float) -> Vector2:
	if strike_progress <= 0.0:
		return Vector2.ZERO
	return sf * (lunge_dist * strike_progress)



## Tint the marks via the MultiMeshInstance modulate (one colour for the whole block, so
## no per-instance colour buffer): team colour for the body, a darkened shade for the
## outline. Only re-applied when the colour actually changes.
func _apply_flock_color() -> void:
	# Member icons never fade, even while routing -- only the regimental flag does
	# (ROUTING_ALPHA/_render_alpha, applied in _draw()). The soldiers themselves are
	# still physically present and fighting/fleeing; dimming their marks would read as
	# them becoming see-through, which isn't what a routing state means.
	var alpha: float = 1.0
	var body_c := Color(team_color.r, team_color.g, team_color.b, alpha)
	if body_c == _flock_color and is_highlighted() == _flock_highlighted:
		return
	_flock_color = body_c
	_flock_highlighted = is_highlighted()
	_mmi_body.modulate = body_c
	_mmi_outline.modulate = selected_edge_color if _flock_highlighted \
			else Color(body_c.r * 0.35, body_c.g * 0.35, body_c.b * 0.35, alpha)
	_mmi_facing_pip.modulate = Color(1.0, 1.0, 1.0, alpha * 0.9)


## Size/position the ground shadow ellipse to the current block extent, centred on
## the block's footprint (which a standing anchor offset shifts off `position`).
func _update_shadow() -> void:
	if _shadow == null:
		return
	var r: float = _block_extent * 0.95
	_shadow.position = block_centre_offset() + Vector2(0, _block_extent * 0.45)
	_shadow.scale = Vector2(r, r)


func _draw() -> void:
	# Chrome (bars, state ring, soldier-ID text) always stays fully opaque -- only the
	# regimental flag fades while routing (see the flag call at the end of this
	# function, which uses _render_alpha directly instead of this constant).
	var alpha: float = 1.0

	# The soldier marks (Stage B) are rendered by the flocking MultiMeshes and the
	# ground shadow by a Polygon2D — both child nodes layered under this chrome via
	# z_index. _draw() handles only the screen-relative chrome: state ring and
	# stat bars. `_block_extent` (maintained by _process) sizes
	# them to the live block rather than the bare collision radius, and `centre`
	# places them on the block's footprint, which a standing anchor offset shifts
	# off this node's origin (`position`).
	var extent: float = _block_extent
	var centre: Vector2 = block_centre_offset()

	# State ring around the block: red = engaged, orange = routing.
	# Rendered as a subtle translucent ring (STATE_RING_ALPHA) rather than an opaque circle,
	# softened further at figure LOD (_detailed_lod) and completely toggleable via
	# Settings.show_combat_state_rings so combat feedback leaves unit footprints, commander
	# hitboxes, and soldier glyphs readable during melee.
	if Settings.show_combat_state_rings:
		var ring_alpha: float = STATE_RING_ALPHA * (STATE_RING_LOD_ALPHA_SCALE if _detailed_lod else 1.0)
		match state:
			State.FIGHTING:
				var ring_width: float = STATE_RING_WIDTH_LOD if _detailed_lod else STATE_RING_WIDTH
				draw_arc(centre, extent + 2.0, 0, TAU, 36,
						Color(STATE_RING_FIGHTING_COLOR.r, STATE_RING_FIGHTING_COLOR.g,
								STATE_RING_FIGHTING_COLOR.b, ring_alpha * alpha), ring_width)
			State.ROUTING:
				var ring_width: float = STATE_RING_WIDTH_LOD if _detailed_lod else STATE_RING_WIDTH_ROUTING
				draw_arc(centre, extent + 2.0, 0, TAU, 36,
						Color(STATE_RING_ROUTING_COLOR.r, STATE_RING_ROUTING_COLOR.g,
								STATE_RING_ROUTING_COLOR.b, ring_alpha), ring_width)

	# Strength bar + morale bar stacked above the block.
	var bw: float = 38.0
	var by: float = centre.y - extent - 16.0
	var frac: float = clampf(float(soldiers) / float(max_soldiers), 0.0, 1.0)
	var morale_frac: float = clampf(morale / 100.0, 0.0, 1.0)
	var morale_color: Color
	if morale_frac > 0.60:
		morale_color = Color(0.30, 0.80, 0.30, alpha)
	elif morale_frac > 0.30:
		morale_color = Color(0.85, 0.75, 0.10, alpha)
	else:
		morale_color = Color(0.85, 0.20, 0.10, alpha)

	var font := ThemeDB.fallback_font
	var bx: float = centre.x - bw * 0.5
	draw_string(font, Vector2(bx, by - 3.0), str(soldiers),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1, 1, 1, alpha))
	# Strength (green).
	draw_rect(Rect2(bx, by, bw, 5.0), Color(0.15, 0.15, 0.15, alpha))
	draw_rect(Rect2(bx, by, bw * frac, 5.0), Color(0.30, 0.80, 0.30, alpha))
	# Morale (green → yellow → red as it degrades).
	draw_rect(Rect2(bx, by + 7.0, bw, 4.0), Color(0.15, 0.15, 0.15, alpha))
	draw_rect(Rect2(bx, by + 7.0, bw * morale_frac, 4.0), morale_color)

	# Soldier ID overlay (dev/debug visual, figure-LOD gated, selected unit only).
	# _sim_soldier_pos is parent-local (like the body MultiMesh above), so convert to this
	# node's own local drawing space the same way the body loop does: subtract `position`,
	# not to_local() (which expects a global/world position and would double-convert).
	if selected and Settings.show_soldier_ids and _detailed_lod:
		var id_mark_r: float = CAV_MARK_RADIUS if is_cavalry else MARK_RADIUS
		for i in range(_sim_soldier_pos.size()):
			draw_string(font, (_sim_soldier_pos[i] - position) + Vector2(-4, -id_mark_r),
					str(i), HORIZONTAL_ALIGNMENT_CENTER, -1, 9, Color(1, 1, 1, 0.9))

	# Position-anchor marker (dev/debug visual, any LOD): a small cyan dot at Vector2.ZERO,
	# this node's own local-space origin -- which IS `position`, the regiment's kinematic
	# anchor SoldierBodies.couple() slides toward the engaged bodies' centroid. Distinct
	# from any individual soldier mark, so a reviewer can see the anchor track the front
	# rank rather than drift with a casualty-thinned or knocked-back rear.
	if Settings.show_position_anchor:
		draw_circle(Vector2.ZERO, 4.0, Color(0.2, 0.9, 0.95, alpha))

	# The regimental flag is the one element that fades while routing (a wavering
	# standard reads as morale faltering); a separate faded color, not the chrome's
	# always-opaque alpha above.
	var flag_c := Color(team_color.r, team_color.g, team_color.b, _render_alpha)
	UnitSprites.flag(self, flag_c, _render_alpha, extent, centre)


# --- Derived replay state snapshots ----------------------------------------
# Battle.capture_snapshot()/restore_snapshot() use these to let a replay rewind resume from
# a cached mid-battle moment instead of resimulating from tick 0. A snapshot is never part
# of the canonical .replay file -- it's a plain in-memory Dictionary, cached by
# ReplaySnapshotCache for the life of one Battle instance only.
#
# What's captured: every field that feeds `_think`/movement/combat decisions -- the spawn-
# time stats (a restore respawns a fresh node rather than mutating a live one, so these
# travel with it instead of being re-derived from a loadout table), the mutable runtime
# state, the orders queue, and the per-soldier body arrays (position/velocity/hp/prone/
# stamina/facing -- the "bottom-up physics" state the block's on-screen shape actually
# depends on; skipping these would restore a visually-snapped-to-a-fresh-grid block instead
# of the true mid-fight positions).
#
# What's deliberately NOT captured: purely cosmetic/render-cache fields (_render_dirty, the
# MultiMesh/mesh handles, _flock_color) and frame-keyed lookup caches
# (_engaged_indices_cache and friends, keyed by Engine.get_physics_frames()) -- both
# regenerate on the next tick/draw exactly as they already do for a freshly spawned unit
# that hasn't ticked or drawn yet, so restoring into a fresh node needs no special handling
# for them. Order.friendly_target is captured by uid on Order -- see Order.to_dict()'s doc.

## Everything needed to resume simulating this unit from this exact moment. Unit references
## (target_enemy, support_target, _engage_turn_enemy) are written as bare uids -- the caller
## (Battle.restore_snapshot) resolves them to live Unit refs in a second pass, once every
## unit in the snapshot has been respawned.
func to_snapshot_dict() -> Dictionary:
	return {
		# Spawn-time identity/stats.
		"uid": uid, "unit_name": unit_name, "team": team,
		"anti_cavalry": anti_cavalry, "is_cavalry": is_cavalry, "is_ranged": is_ranged,
		"max_soldiers": max_soldiers, "attack": attack, "defense": defense,
		"move_speed": move_speed, "walk_speed": walk_speed, "jog_speed": jog_speed,
		"canter_speed": canter_speed,
		"stamina_rest_regen_per_s": stamina_rest_regen_per_s,
		"stamina_walk_regen_per_s": stamina_walk_regen_per_s,
		"stamina_jog_drain_per_s": stamina_jog_drain_per_s,
		"stamina_sprint_drain_per_s": stamina_sprint_drain_per_s,
		"back_speed_fraction": back_speed_fraction,
		"fights_singly": fights_singly,
		"go_in_within": go_in_within,
		"go_in_stand_frac": go_in_stand_frac,
		"forms_on_standard": forms_on_standard,
		"superphysical_speed_frac": superphysical_speed_frac,
		"accel": accel, "decel": decel, "march_target_walk_frac": march_target_walk_frac,
		"march_share_from_pitches": march_share_from_pitches,
		"march_share_full_pitches": march_share_full_pitches,
		"march_share_max_accel_mult": march_share_max_accel_mult,
		"march_target_stop_grace_ticks": march_target_stop_grace_ticks,
		"standoff_off_slot_pitches": standoff_off_slot_pitches,
		"push_back_accel_mult": push_back_accel_mult, "pull_up_accel": pull_up_accel,
		"attack_range": attack_range, "sight_range": sight_range,
		"weapon_type_id": weapon_type_id, "shield_type_id": shield_type_id,
		# The deployed weapon and the carried second one travel with the clone too: a
		# rearguard detachment inherits its parent's loadout, and dropping these would
		# reset both to the class defaults -- silently making the detachment unable to
		# switch at all, and contradicting spawn_weapon_type_id's own fixed-for-life
		# contract for any parent whose weapon differs from that default.
		"spawn_weapon_type_id": spawn_weapon_type_id, "sidearm_type_id": sidearm_type_id,
		"armor_type_id": armor_type_id, "mount_type_id": mount_type_id,
		# Live missile profile parameters and dependent values. Dropping these would revert
		# a restored unit or rearguard clone to the default bow profile and reset detection
		# and kite distances.
		"missile_type_id": missile_type_id,
		"missile_range": missile_range,
		"missile_interval": missile_interval,
		"missile_damage_factor": missile_damage_factor,
		"missile_volley_men": missile_volley_men,
		"missile_accuracy_at_max": missile_accuracy_at_max,
		"missile_launch_angle": missile_launch_angle,
		"missile_ammo": missile_ammo,
		"missile_gravity": missile_gravity,
		"under_fire_morale_floor": under_fire_morale_floor,
		"under_fire_morale_erosion": under_fire_morale_erosion,
		"detection_range": detection_range,
		"skirmish_kite_distance": skirmish_kite_distance,
		"missile_bearing_share": missile_bearing_share,
		"missile_closing_fraction": missile_closing_fraction,
		"order_response_delay": order_response_delay,
		"atomic_response_delay": atomic_response_delay,
		"training": training, "disciplined": disciplined,
		"relational_keeping": relational_keeping, "guide_path": guide_path.duplicate(),
		"guide_gait": guide_gait, "keep_close_rate": keep_close_rate, "dress_past": dress_past,
		"stray_distance": stray_distance,
		"keep_guide_file": keep_guide_file,
		"guide_awaits_right": guide_awaits_right,
		"guide_wheels": guide_wheels, "guide_wheel_least": guide_wheel_least,
		"guide_haste_pace": guide_haste_pace,
		"guide_wheel_worth": guide_wheel_worth,
		"guide_wheel_pace": guide_wheel_pace,
		"guide_front": guide_front, "guide_front_mark": guide_front_mark,
		"guide_way": guide_way.duplicate(), "guide_way_to": guide_way_to,
		"guide_ample_way": guide_ample_way, "guide_goes_on_at": guide_goes_on_at, "obstacle_look": obstacle_look, "slide_friction": slide_friction,
		"guide_turn_rate": _guide_turn_rate, "guide_sidesteps": guide_sidesteps,
		"guide_aside": guide_aside, "guide_aside_mark": guide_aside_mark, "turned_aside": _turned_aside,
		"guide_held_route": _guide_held_route.duplicate(), "guide_held_pace": _guide_held_pace,
		"forming_on_new_front": _forming_on_new_front, "kept_on_men": _kept_on_men,
		"field_bounds": field_bounds, "retreat_bounds": retreat_bounds,
		"separation_radius": separation_radius,
		"base_separation_radius": _base_separation_radius,
		"spacing_scale": spacing_scale, "file_pitch": file_pitch, "rank_pitch": rank_pitch,
		"team_color": team_color,

		# Mutable runtime state.
		"soldiers": soldiers, "morale": morale, "morale_ladder": morale_ladder_name(), "combat_status": combat_status_name(), "fatigue": fatigue, "cohesion": cohesion,
		"state": state, "facing": facing, "position": position,
		"move_target": move_target, "has_move_target": has_move_target,
		"requested_move_target": requested_move_target,
		"has_requested_move_target": has_requested_move_target,
		"march_ended_at": march_ended_at, "march_seen": march_seen,
		"stands_beside_uid": stands_beside_uid,
		"order_mode": order_mode, "knockback_push_indefinite": knockback_push_indefinite,
		"formation_mode": formation_mode, "squared_up_from": squared_up_from,
		"rank_relief": rank_relief,
		"player_group_id": player_group_id, "subcommander_rank_title": subcommander_rank_title,
		"engage_reshape_mode": engage_reshape_mode, "tier": tier, "far_stamina": far_stamina,
		"frontage_override": frontage_override,
		"frontage_anchor_offset": frontage_anchor_offset,
		"last_reshape_tick": _last_reshape_tick,
		"last_reshape_widened": _last_reshape_widened,
		"last_redeal_tick": _last_redeal_tick,
		"order_square_marching": _order_square_marching,
		"standoff_settle_until_tick": _standoff_settle_until_tick,
		"standoff_settle_remaining_ticks": (
				_standoff_settle_until_tick - Engine.get_physics_frames()
				if _standoff_settle_until_tick > Engine.get_physics_frames() else -1
		),
		"anchor_hold_until_tick": _anchor_hold_until_tick,
		"anchor_hold_remaining_ticks": (
				_anchor_hold_until_tick - Engine.get_physics_frames()
				if _anchor_hold_until_tick > Engine.get_physics_frames() else -1
		),
		"turn_start_slots": _turn_start_slots.duplicate(),
		"turn_start_position": _turn_start_position,
		"turn_start_target": _turn_start_target,
		"couple_transit": _couple_transit.duplicate(),
		"off_his_place": _off_his_place.duplicate(),
		"stood_off": _stood_off,
		"stood_ticks_ago": Engine.get_physics_frames() - _stood_tick if _stood_tick >= 0 else -1,
		"couple_transit_remaining_ticks": (
				_couple_transit_until_tick - Engine.get_physics_frames()
				if _couple_transit_until_tick > Engine.get_physics_frames() else -1
		),
		"reinforce_cohesion_floor": reinforce_cohesion_floor,
		"standoff_prev_state": _standoff_prev_state,
		"ranks_closed": _ranks_closed, "formation_angle": _formation_angle,
		"grid_lag": _grid_lag, "grid_lag_rate": _grid_lag_rate,
		"grid_lag_resquare": _grid_lag_resquare, "resquare_pending": _resquare_pending,
		"absorbed_fold": _absorbed_fold, "absorbed_drill_turn": _absorbed_drill_turn,
		"contact_clear_time": _contact_clear_time,
		"drill_turn_fold": _drill_turn_fold,
		"formation_mirror_x": _formation_mirror_x,
		"fallback_mirror_x": _fallback_mirror_x,
		"deploy_facing": deploy_facing, "ordered_facing": ordered_facing,
		"march_front": march_front,
		"walk_advance": walk_advance, "reform_before_move": reform_before_move,
		"file_major_reform_mode": file_major_reform_mode,
		# Declared subunit structure. Rides the snapshot like the three settings above rather
		# than being re-derived: a restore that dropped it would silently reset every unit to
		# the class default (NONE/0), losing the per-type declaration the spawn path applied.
		"subunit_structure": subunit_structure, "subunit_size": subunit_size,
		"file_assignment_files": _file_assignment_files,
		"deal_under_way": DealSnapshot.saved(_deal_under_way, _deal_dropped, _deal_given),
		"square_slot_files": _square_slot_files,
		"row_slot_files": _row_slot_files,
		"row_layout_files": _row_layout_files,
		"explicatio_drill": _explicatio_drill,
		"explicatio_lane_split": _explicatio_lane_split,
		"explicatio_inward": _explicatio_inward,
		"explicatio_ground": _explicatio_ground,
		"explicatio_opening": _explicatio_opening,
		"explicatio_held": _explicatio_held,
		"explicatio_reverse": _explicatio_reverse,
		"drill_opening": _drill_opening,
		"opening_then": _opening_then.duplicate(),
		"widens_when_square": _widens_when_square.duplicate(true),
		"duplicatio_returning": _duplicatio_returning.duplicate(),
		"duplicatio_march": _duplicatio_march,
		"duplicatio_facing_owned": _duplicatio_facing_owned,
		"explicatio_following": _explicatio_following.duplicate(),
		"explicatio_start": _explicatio_start.duplicate(),
		"explicatio_seen_at": _explicatio_seen_at.duplicate(),
		"explicatio_touched": _explicatio_touched.duplicate(),
		"explicatio_word_passed": _explicatio_word_passed.duplicate(),
		"explicatio_released": _explicatio_released.duplicate(),
		"explicatio_waited": _explicatio_waited.duplicate(),
		"explicatio_stand_file": _explicatio_stand_file,
		"explicatio_stand_point": _explicatio_stand_point,
		"sim_soldier_role": _sim_soldier_role.duplicate(),
		"under_fire": _under_fire, "under_fire_can_reply": _under_fire_can_reply,
		"in_enemy_contact": _in_enemy_contact,
		"attack_cd": _attack_cd, "pin_down_exposure_cd": _pin_down_exposure_cd,
		"rout_timer": _rout_timer, "shattered": _shattered,
		"far_tier_casualty_carry": _far_tier_casualty_carry,
		"order_response_timer": _order_response_timer,
		"engaged_linger": _engaged_linger, "brace_settled_time": _brace_settled_time,
		"moved_last_frame": _moved_last_frame,
		"approach_velocity": _approach_velocity, "current_speed": _current_speed,
		"grid_angle_at_step": _grid_angle_at_step,
		"going_round_friends": _going_round_friends,
		"kept_way": _kept_way,
		"fronts_before": _fronts_before, "override_before": _override_before,
		"sim_soldier_fell_back": _sim_soldier_fell_back.duplicate(), "coming_up_from": _coming_up_from,
		"least_gap_files": least_gap_files,
		"gap_drill_price": gap_drill_price,
		"gap_turn_within": gap_turn_within,
		"ground_box": _ground_box,
		"march_box": _march_box,
		"held_up_by": _held_up_by,
		"gives_way_to": _gives_way_to,
		"march_nearest": _march_nearest, "march_stuck_s": _march_stuck_s,
		"arrive_wait_s": arrive_wait_s, "wheel_held_lag": wheel_held_lag,
		"body_follow_vel": _body_follow_vel, "cycle_recharging": _cycle_recharging,
		"cycle_back": _cycle_back, "cycle_foe_uid": _cycle_foe_uid,
		"cycle_charge_runway": cycle_charge_runway,
		"charge_distance": charge_distance,
		"charge_stragglers": charge_stragglers,
		"combat_intermixing": _combat_intermixing,
		"per_soldier_facing": _per_soldier_facing,
		"engage_turn_target": _engage_turn_target,
		"own_front": _own_front, "front_wait": _front_wait, "front_again_after": front_again_after,
		"engage_turn_start_facing": _engage_turn_start_facing,
		"engage_turn_old_files": _engage_turn_old_files,
		"reform_on_arrival": _reform_on_arrival,
		"move_order_peak_engaged_fraction": _move_order_peak_engaged_fraction,
		"is_rearguard_detachment": is_rearguard_detachment,
		"rearguard_lifetime_timer": _rearguard_lifetime_timer,
		"line_index": line_index,
		"withdrawal_peeling": _withdrawal_peeling,
		"separation_velocity": _separation_velocity,
		"far_flee_pace": _far_flee_pace, "sim_pulling_up": _sim_pulling_up.duplicate(),
		"runner_uid": _runner_uid, "runner_at": _runner_at,
		"fought_uids": _fought_uids.duplicate(), "fighting_men": _fighting_men.duplicate(),
		"fighting_men_prev": _fighting_men_prev.duplicate(), "fighting_tick": _fighting_tick,
		"front_at_act": _front_at_act.duplicate(), "front_count": _front_count,
		"front_tick": _front_tick,
		"sim_flight_dir": _sim_flight_dir.duplicate(),
		"sim_is_cornered": _sim_is_cornered.duplicate(),
		"sim_flight_own": _sim_flight_own.duplicate(),
		"sim_chase_dir": _sim_chase_dir.duplicate(),
		"sim_chase_seen": _sim_chase_seen.duplicate(),
		"sim_riding_back": _sim_riding_back.duplicate(),
		"sim_rounds": _sim_rounds.duplicate(),
		"body_march_ff_prev": _body_march_ff_prev, "body_march_orderly": _body_march_orderly,
		"stepped_off": _stepped_off, "pos_at_step": _pos_at_step.duplicate(),
		"vel_at_step": _vel_at_step.duplicate(),
		"march_target_frac": _march_target_frac,
		"march_stopped_ticks": _march_stopped_ticks,
		# Not reset before a routing unit's early return, so a router keeps reading it.
		"is_facing_turning": _is_facing_turning,

		# Spawn-time role and per-unit tunables a caller may have set before spawn. A restore
		# respawns a fresh node, so without these a rewound general stops being the general
		# and a tuned unit reverts to the shared defaults.
		"is_general": is_general,
		"order_clear_step": order_clear_step, "order_clear_tolerance": order_clear_tolerance,
		"formed_turn_tracking_frac": formed_turn_tracking_frac,
		"melee_press_fraction": melee_press_fraction,
		"routing_melee_press_fraction": routing_melee_press_fraction,
		"disengage_step_distance": disengage_step_distance,
		"rearguard_sacrifice_frac": rearguard_sacrifice_frac,
		"rearguard_delay_sec": rearguard_delay_sec,
		"rout_time": rout_time, "rout_refuge": rout_refuge, "rout_follow": rout_follow,
		"rout_follow_shares": rout_follow_shares.duplicate(),
		"behind_the_fight": behind_the_fight, "rally_on": rally_on, "rally_radius": rally_radius,
		"sim_rally_post": _sim_rally_post.duplicate(),
		"rout_refuge_shares": rout_refuge_shares.duplicate(),
		"rout_herding": rout_herding, "rout_refuge_weight": rout_refuge_weight,
		"rout_herd_radius": rout_herd_radius,
		"rally_deal": rally_deal, "rout_reaction_time": rout_reaction_time,
		"foot_pursuit": foot_pursuit, "foot_chase_pace": foot_chase_pace, "horse_pursuit": horse_pursuit,
		"leader_rides_on": leader_rides_on,
		"riders_a_runner": riders_a_runner,
		"cornered": cornered,
		"combat_reface_snap_turn": combat_reface_snap_turn,
		"combat_wheel_rate": _combat_wheel_rate, "combat_wheel_offset": _combat_wheel_offset,
		"combat_wheel_last_offset": _combat_wheel_last_offset,
		"combat_wheel_behind": _combat_wheel_behind, "combat_wheel_enemy_uid": _combat_wheel_enemy_uid,
		"combat_wheel_bearing": _combat_wheel_bearing,
		"combat_wheel_ticks_ago": (
				Engine.get_physics_frames() - _combat_wheel_tick if _combat_wheel_tick >= 0 else -1
		),
		"interior_strike_margin": interior_strike_margin,
		"melee_front_line_scale": melee_front_line_scale,
		"melee_front_line_min_cos": melee_front_line_min_cos,
		"melee_side_contact_max_cos": melee_side_contact_max_cos,
		"shatter_strength_frac": shatter_strength_frac,
		"rally_morale_threshold": rally_morale_threshold,
		"flanking_maneuver_wrap_files": flanking_maneuver_wrap_files,
		"flanking_maneuver_cooldown_ticks": flanking_maneuver_cooldown_ticks,
		"flanking_maneuver_hysteresis": flanking_maneuver_hysteresis,

		# Unit references, resolved by uid after every unit in the snapshot is restored.
		"target_enemy_uid": target_enemy.uid if is_instance_valid(target_enemy) else -1,
		"support_target_uid": support_target.uid if is_instance_valid(support_target) else -1,
		"engage_turn_enemy_uid":
				_engage_turn_enemy.uid if is_instance_valid(_engage_turn_enemy) else -1,

		# Orders queue (Order is a plain RefCounted; see Order.to_dict()). current_order is
		# always orders[0] (or null) -- see set_current_order -- so it isn't captured twice.
		"orders": orders.map(func(o: Order) -> Dictionary: return o.to_dict()),
		"last_order_report": OrderOutcomeReport.saved(self),

		# Per-soldier bodies, duplicated so a later live mutation of this unit's own arrays
		# can never alias (and silently corrupt) a cached snapshot.
		"sim_soldier_pos": _sim_soldier_pos.duplicate(),
		"sim_body_vel": _sim_body_vel.duplicate(),
		"sim_steer": _sim_steer.duplicate(),
		"sim_soldier_hp": _sim_soldier_hp.duplicate(),
		"sim_soldier_weapon_id": _sim_soldier_weapon_id.duplicate(),
		"sim_soldier_shield_id": _sim_soldier_shield_id.duplicate(),
		"sim_soldier_shield_hold_angle": _sim_soldier_shield_hold_angle.duplicate(),
		"sim_prone": _sim_prone.duplicate(),
		"sim_attack_cd": _sim_attack_cd.duplicate(),
		"sim_compression": _sim_compression.duplicate(),
		"sim_to_place": _sim_to_place.duplicate(),
		"sim_dresses_on": _sim_dresses_on.duplicate(),
		"sim_pressed": _sim_pressed.duplicate(),
		"sim_felt": _sim_felt.duplicate(true),
		"sim_shut_out": _sim_shut_out.duplicate(),
		"sim_soldier_stamina": _sim_soldier_stamina.duplicate(),
		"sim_soldier_facing": _sim_soldier_facing.duplicate(),
		"sim_body_facing": _sim_body_facing.duplicate(),
		"sim_soldier_file": _sim_soldier_file.duplicate(),
		"sim_soldier_rank": _sim_soldier_rank.duplicate(),
		"sim_soldier_square_slot": _sim_soldier_square_slot.duplicate(),
		"sim_soldier_row_slot": _sim_soldier_row_slot.duplicate(),
		"sim_soldier_broken": _sim_soldier_broken.duplicate(),
		# The engaged-target pairing SoldierBodies.step() keeps between reassignments: its
		# body and slot index lists (aligned to the soldier arrays above), the soldier count
		# it was built for, and its age in ticks -- the absolute frame it was built on means
		# nothing to a restore into another battle, so it travels as an age like the timers.
		"engaged_target_pairing_engaged": _engaged_target_pairing_engaged.duplicate(),
		"engaged_target_pairing_canonical": _engaged_target_pairing_canonical.duplicate(),
		"engaged_target_soldier_count": _engaged_target_soldier_count,
		"engaged_target_pairing_age_ticks": (
				Engine.get_physics_frames() - _engaged_target_reassign_frame
				if _engaged_target_reassign_frame >= 0 else -1
		),
	}


## Applies a to_snapshot_dict() payload onto this unit. Intended to be called once, right
## after spawning a fresh node with its spawn-time identity fields already set and added to
## the tree (mirrors Battle._spawn_unit's own two-phase field application) -- see
## Battle.restore_snapshot. Leaves target_enemy/support_target/_engage_turn_enemy at their
## defaults; the caller resolves those uids once every unit in the snapshot exists.
func apply_snapshot_dict(d: Dictionary) -> void:
	uid = int(d["uid"])
	unit_name = String(d["unit_name"])
	team = int(d["team"])
	anti_cavalry = bool(d["anti_cavalry"])
	is_cavalry = bool(d["is_cavalry"])
	is_ranged = bool(d["is_ranged"])
	max_soldiers = int(d["max_soldiers"])
	attack = int(d["attack"])
	defense = int(d["defense"])
	move_speed = float(d["move_speed"])
	walk_speed = float(d["walk_speed"])
	jog_speed = float(d["jog_speed"])
	# Optional: a snapshot taken before units had a canter restores with none.
	canter_speed = float(d.get("canter_speed", 0.0))
	stamina_rest_regen_per_s = float(
			d.get("stamina_rest_regen_per_s", SoldierCombat.RHO_STAMINA))
	stamina_walk_regen_per_s = float(
			d.get("stamina_walk_regen_per_s", SoldierCombat.RHO_STAMINA_WALK))
	stamina_jog_drain_per_s = float(
			d.get("stamina_jog_drain_per_s", SoldierCombat.KAPPA_JOG))
	stamina_sprint_drain_per_s = float(
			d.get("stamina_sprint_drain_per_s", SoldierCombat.KAPPA_SPRINT))
	back_speed_fraction = float(d["back_speed_fraction"])
	fights_singly = bool(d["fights_singly"])
	go_in_within = float(d["go_in_within"])
	go_in_stand_frac = float(d["go_in_stand_frac"])
	forms_on_standard = bool(d.get("forms_on_standard", true))
	# Defaulted rather than required: a snapshot written before this field existed still
	# applies, falling back to the same shared constant the @export default uses.
	superphysical_speed_frac = float(
			d.get("superphysical_speed_frac", GaitLimitsRef.SUPERPHYSICAL_SPEED_FRAC))
	accel = float(d["accel"])
	decel = float(d["decel"])
	march_target_walk_frac = float(d.get("march_target_walk_frac", march_target_walk_frac))
	march_share_from_pitches = float(d.get("march_share_from_pitches", march_share_from_pitches))
	march_share_full_pitches = float(d.get("march_share_full_pitches", march_share_full_pitches))
	march_share_max_accel_mult = float(d.get("march_share_max_accel_mult",
			march_share_max_accel_mult))
	march_target_stop_grace_ticks = int(d.get("march_target_stop_grace_ticks",
			march_target_stop_grace_ticks))
	standoff_off_slot_pitches = float(d.get("standoff_off_slot_pitches",
			standoff_off_slot_pitches))
	push_back_accel_mult = float(d.get("push_back_accel_mult", push_back_accel_mult))
	pull_up_accel = float(d.get("pull_up_accel", pull_up_accel))
	attack_range = float(d["attack_range"])
	weapon_type_id = int(d["weapon_type_id"])
	shield_type_id = int(d["shield_type_id"])
	# Defaulted rather than required: a snapshot written before these fields existed still
	# applies, falling back to the weapon the clone is already holding (which is the right
	# answer for a pre-switch snapshot) and to no second weapon.
	spawn_weapon_type_id = int(d.get("spawn_weapon_type_id", weapon_type_id))
	sidearm_type_id = int(d.get("sidearm_type_id", 0))
	armor_type_id = int(d["armor_type_id"])
	mount_type_id = int(d["mount_type_id"])
	# Defaulted rather than required.
	# A snapshot written before these fields existed still applies, falling back to
	# the default bow profile and the baseline detection and kite distances.
	missile_type_id = int(d.get("missile_type_id", LoadoutRegistry.MISSILE_BOW))
	missile_range = float(d.get("missile_range", RANGED_RANGE))
	missile_interval = float(d.get("missile_interval", RANGED_INTERVAL))
	missile_damage_factor = float(d.get("missile_damage_factor", RANGED_DAMAGE_FACTOR))
	missile_volley_men = int(d.get("missile_volley_men", RANGED_VOLLEY_MEN))
	missile_accuracy_at_max = float(d.get("missile_accuracy_at_max", RANGED_ACCURACY_AT_MAX))
	missile_launch_angle = float(d.get("missile_launch_angle", ProjectilePhysics.ANGLE_ARCED))
	missile_ammo = int(d.get("missile_ammo", MissileProfile.AMMO_UNLIMITED))
	missile_gravity = float(d.get("missile_gravity", ProjectileField.GRAVITY))
	under_fire_morale_floor = float(d.get("under_fire_morale_floor", UnitMorale.UNDER_FIRE_MORALE_FLOOR))
	under_fire_morale_erosion = float(d.get("under_fire_morale_erosion", UnitMorale.UNDER_FIRE_MORALE_EROSION_PER_SEC))
	detection_range = float(d.get("detection_range", DETECTION_RANGE))
	skirmish_kite_distance = float(d.get("skirmish_kite_distance", SKIRMISH_KITE_DISTANCE))
	missile_bearing_share = float(d.get("missile_bearing_share", missile_bearing_share))
	missile_closing_fraction = float(d.get("missile_closing_fraction", missile_closing_fraction))
	order_response_delay = float(d["order_response_delay"])
	atomic_response_delay = float(d["atomic_response_delay"])
	# Defaulted rather than required: a snapshot written before this field existed still
	# applies, falling back to the type-derived default.
	sight_range = float(d.get("sight_range", DEFAULT_SIGHT_SCALE * sight_multiplier()))
	training = float(d["training"])
	disciplined = bool(d["disciplined"])
	# Defaulted: a snapshot written before relational keeping existed keeps to the slots.
	relational_keeping = bool(d.get("relational_keeping", false))
	guide_path = PackedVector2Array(d.get("guide_path", PackedVector2Array()))
	guide_gait = float(d.get("guide_gait", -1.0))
	keep_close_rate = float(d.get("keep_close_rate", KEEP_CLOSE_RATE))
	dress_past = float(d.get("dress_past", DressOnTheLine.PAST))
	obstacle_look = float(d.get("obstacle_look", StepRound.LOOK))
	slide_friction = float(d.get("slide_friction", FallenMan.SLIDE_FRICTION))
	stray_distance = float(d.get("stray_distance", STRAY_DISTANCE))
	keep_guide_file = int(d.get("keep_guide_file", -1))
	guide_awaits_right = bool(d.get("guide_awaits_right", false))
	guide_wheels = bool(d.get("guide_wheels", true))
	guide_wheel_least = float(d.get("guide_wheel_least", GuideWheel.LEAST))
	guide_haste_pace = float(d.get("guide_haste_pace", GuideWheel.HASTE_PACE))
	guide_wheel_worth = float(d.get("guide_wheel_worth", GuideWheel.WORTH))
	guide_wheel_pace = float(d.get("guide_wheel_pace", GuideWheel.PACE))
	guide_front = d.get("guide_front", Vector2.ZERO)
	guide_front_mark = d.get("guide_front_mark", Vector2.INF)
	guide_way = PackedVector2Array(d.get("guide_way", PackedVector2Array()))
	guide_way_to = d.get("guide_way_to", Vector2.INF)
	guide_ample_way = d.get("guide_ample_way", GuideLooks.AMPLE_WAY)
	guide_goes_on_at = d.get("guide_goes_on_at", GuideWay.GOES_ON_AT)
	_guide_turn_rate = float(d.get("guide_turn_rate", 0.0))
	guide_sidesteps = float(d.get("guide_sidesteps", UnitManeuver.SIDESTEP_MAX_DISTANCE))
	guide_aside = float(d.get("guide_aside", 0.0))
	guide_aside_mark = d.get("guide_aside_mark", Vector2.INF)
	_turned_aside = float(d.get("turned_aside", 0.0))
	_guide_held_route = PackedVector2Array(d.get("guide_held_route", PackedVector2Array()))
	_guide_held_pace = float(d.get("guide_held_pace", 0.0))
	_forming_on_new_front = bool(d.get("forming_on_new_front", false))
	_kept_on_men = bool(d.get("kept_on_men", false))
	field_bounds = d["field_bounds"]
	retreat_bounds = d["retreat_bounds"]
	separation_radius = float(d["separation_radius"])
	_base_separation_radius = float(d["base_separation_radius"])
	spacing_scale = float(d["spacing_scale"])
	file_pitch = float(d["file_pitch"])
	rank_pitch = float(d["rank_pitch"])
	team_color = d["team_color"]

	soldiers = int(d["soldiers"])
	morale = float(d["morale"])
	fatigue = float(d["fatigue"])
	cohesion = float(d["cohesion"])
	state = int(d["state"])
	facing = d["facing"]
	position = d["position"]
	_move_target = d["move_target"]   # already validated; see move_target
	has_move_target = bool(d["has_move_target"])
	requested_move_target = d.get("requested_move_target", _move_target)
	has_requested_move_target = bool(d.get("has_requested_move_target", has_move_target))
	march_ended_at = d.get("march_ended_at", Vector2.INF)
	stands_beside_uid = int(d.get("stands_beside_uid", -1))
	march_seen = d.get("march_seen", PackedInt32Array())
	order_mode = int(d["order_mode"])
	knockback_push_indefinite = bool(d["knockback_push_indefinite"])
	formation_mode = int(d["formation_mode"])
	squared_up_from = int(d.get("squared_up_from", squared_up_from))
	rank_relief = bool(d["rank_relief"])
	player_group_id = int(d["player_group_id"])
	subcommander_rank_title = String(d["subcommander_rank_title"])
	engage_reshape_mode = int(d["engage_reshape_mode"])
	tier = int(d["tier"])
	# Absent from snapshots written before the far tier carried stamina: read as "never
	# demoted", the same value a fresh unit starts with.
	far_stamina = float(d.get("far_stamina", -1.0))
	frontage_override = int(d["frontage_override"])
	frontage_anchor_offset = float(d["frontage_anchor_offset"])
	_last_reshape_tick = int(d["last_reshape_tick"])
	_last_reshape_widened = bool(d["last_reshape_widened"])
	_last_redeal_tick = int(d.get("last_redeal_tick", -1))
	_order_square_marching = bool(d.get("order_square_marching", false))
	if d.has("standoff_settle_remaining_ticks"):
		var rem_standoff: int = int(d["standoff_settle_remaining_ticks"])
		_standoff_settle_until_tick = (
				Engine.get_physics_frames() + rem_standoff if rem_standoff > 0 else -1
		)
	else:
		_standoff_settle_until_tick = int(d.get("standoff_settle_until_tick", -1))
	if d.has("anchor_hold_remaining_ticks"):
		var rem_anchor: int = int(d["anchor_hold_remaining_ticks"])
		_anchor_hold_until_tick = (
				Engine.get_physics_frames() + rem_anchor if rem_anchor > 0 else -1
		)
	else:
		_anchor_hold_until_tick = int(d.get("anchor_hold_until_tick", -1))
	# An older snapshot carries no turn capture: a restore mid-turn then captures the slots
	# on its first coupled tick, as a turn that had just begun would.
	_turn_start_slots = (d.get("turn_start_slots", PackedVector2Array()) as PackedVector2Array).duplicate()
	_turn_start_position = d.get("turn_start_position", Vector2.ZERO)
	_turn_start_target = d.get("turn_start_target", Vector2.ZERO)
	# An older snapshot carries no transit flags: it restores none, and couple() averages
	# every body as it did before they existed.
	_couple_transit = (d.get("couple_transit", PackedByteArray()) as PackedByteArray).duplicate()
	_off_his_place = (d.get("off_his_place", PackedByteArray()) as PackedByteArray).duplicate()
	_stood_off = d.get("stood_off", Vector2.ZERO)
	var stood_ago: int = d.get("stood_ticks_ago", -1)
	_stood_tick = Engine.get_physics_frames() - stood_ago if stood_ago >= 0 else -1
	var rem_transit: int = int(d.get("couple_transit_remaining_ticks", -1))
	_couple_transit_until_tick = Engine.get_physics_frames() + rem_transit if rem_transit > 0 else -1
	if _couple_transit_until_tick < 0:
		_couple_transit = PackedByteArray()
	reinforce_cohesion_floor = float(d.get("reinforce_cohesion_floor", REINFORCE_COHESION_FLOOR))
	_standoff_prev_state = int(d.get("standoff_prev_state", state))
	_ranks_closed = bool(d["ranks_closed"])
	_formation_angle = float(d["formation_angle"])
	_grid_lag = float(d.get("grid_lag", _grid_lag))
	_grid_lag_rate = float(d.get("grid_lag_rate", _grid_lag_rate))
	_grid_lag_resquare = bool(d.get("grid_lag_resquare", false))
	_resquare_pending = bool(d.get("resquare_pending", false))
	_absorbed_fold = float(d.get("absorbed_fold", 0.0))
	_absorbed_drill_turn = float(d.get("absorbed_drill_turn", 0.0))
	_contact_clear_time = float(d.get("contact_clear_time", RESQUARE_CONTACT_CLEAR_TIME))
	# A snapshot from before the rename carries the quarter-turn-only record under its old key.
	_drill_turn_fold = float(d.get("drill_turn_fold", d.get("quarter_turn_fold", 0.0)))
	_formation_mirror_x = bool(d["formation_mirror_x"])
	_fallback_mirror_x = bool(d.get("fallback_mirror_x", false))
	deploy_facing = d["deploy_facing"]
	ordered_facing = d["ordered_facing"]
	march_front = d.get("march_front", Vector2.ZERO)
	walk_advance = bool(d["walk_advance"])
	reform_before_move = bool(d["reform_before_move"])
	file_major_reform_mode = int(d["file_major_reform_mode"])
	subunit_structure = int(d["subunit_structure"])
	subunit_size = int(d["subunit_size"])
	_file_assignment_files = int(d["file_assignment_files"])
	_square_slot_files = int(d["square_slot_files"])
	_row_slot_files = int(d.get("row_slot_files", -1))
	_row_layout_files = int(d.get("row_layout_files", -1))
	_under_fire = bool(d["under_fire"])
	_under_fire_can_reply = bool(d.get("under_fire_can_reply", false))
	_in_enemy_contact = bool(d["in_enemy_contact"])
	_attack_cd = float(d["attack_cd"])
	_pin_down_exposure_cd = float(d["pin_down_exposure_cd"])
	_rout_timer = float(d["rout_timer"])
	_shattered = bool(d["shattered"])
	_far_tier_casualty_carry = float(d.get("far_tier_casualty_carry", 0.0))
	_order_response_timer = float(d["order_response_timer"])
	_engaged_linger = float(d["engaged_linger"])
	_brace_settled_time = float(d["brace_settled_time"])
	_moved_last_frame = bool(d["moved_last_frame"])
	_approach_velocity = d["approach_velocity"]
	_current_speed = float(d["current_speed"])
	_body_follow_vel = d["body_follow_vel"]
	_going_round_friends = bool(d.get("going_round_friends", false))
	_kept_way = d.get("kept_way", {})
	_fronts_before = d.get("fronts_before", PackedInt32Array())
	_override_before = int(d.get("override_before", 0))
	_sim_soldier_fell_back = (d.get("sim_soldier_fell_back", PackedByteArray()) as PackedByteArray).duplicate()
	_coming_up_from = int(d.get("coming_up_from", 0))
	least_gap_files = int(d.get("least_gap_files", LEAST_GAP_FILES))
	gap_drill_price = float(d.get("gap_drill_price", GAP_DRILL_PRICE))
	gap_turn_within = float(d.get("gap_turn_within", GAP_TURN_WITHIN))
	_grid_angle_at_step = float(d.get("grid_angle_at_step", 0.0))
	_ground_box = d.get("ground_box", Rect2())
	_march_box = d.get("march_box", Rect2())
	_held_up_by = int(d.get("held_up_by", -1))
	_gives_way_to = int(d.get("gives_way_to", -1))
	_march_nearest = float(d.get("march_nearest", INF))
	_march_stuck_s = float(d.get("march_stuck_s", 0.0))
	arrive_wait_s = float(d.get("arrive_wait_s", arrive_wait_s))
	wheel_held_lag = float(d.get("wheel_held_lag", wheel_held_lag))
	_cycle_recharging = bool(d["cycle_recharging"])
	_cycle_back = d.get("cycle_back", Vector2.ZERO)
	_cycle_foe_uid = int(d.get("cycle_foe_uid", _cycle_foe_uid))
	cycle_charge_runway = float(d.get("cycle_charge_runway", cycle_charge_runway))
	charge_distance = float(d.get("charge_distance", charge_distance))
	charge_stragglers = float(d.get("charge_stragglers", charge_stragglers))
	_combat_intermixing = float(d["combat_intermixing"])
	_per_soldier_facing = bool(d["per_soldier_facing"])
	_engage_turn_target = d["engage_turn_target"]
	_own_front = d.get("own_front", Vector2.ZERO)
	_front_wait = float(d.get("front_wait", 0.0))
	front_again_after = float(d.get("front_again_after", front_again_after))
	_engage_turn_start_facing = d["engage_turn_start_facing"]
	_engage_turn_old_files = int(d["engage_turn_old_files"])
	_reform_on_arrival = bool(d["reform_on_arrival"])
	_move_order_peak_engaged_fraction = float(d["move_order_peak_engaged_fraction"])
	is_rearguard_detachment = bool(d["is_rearguard_detachment"])
	_rearguard_lifetime_timer = float(d["rearguard_lifetime_timer"])
	# Defaulted rather than required: a snapshot written before these fields were captured
	# still applies. This runs on a freshly spawned node, so each field's current value is
	# the default a fresh unit starts with.
	line_index = int(d.get("line_index", line_index))
	_withdrawal_peeling = bool(d.get("withdrawal_peeling", _withdrawal_peeling))
	_separation_velocity = d.get("separation_velocity", _separation_velocity)
	_far_flee_pace = float(d.get("far_flee_pace", _far_flee_pace))
	_sim_pulling_up = PackedByteArray(d.get("sim_pulling_up", PackedByteArray()))
	_fought_uids = PackedInt32Array(d.get("fought_uids", PackedInt32Array()))
	_runner_uid = int(d.get("runner_uid", -1))
	_runner_at = d.get("runner_at", RunnerAhead.NOBODY)
	_fighting_men = PackedInt32Array(d.get("fighting_men", PackedInt32Array()))
	_fighting_men_prev = PackedInt32Array(d.get("fighting_men_prev", PackedInt32Array()))
	_fighting_tick = int(d.get("fighting_tick", -1))
	_front_at_act = PackedInt32Array(d.get("front_at_act", PackedInt32Array()))
	_front_count = int(d.get("front_count", -1))
	_front_tick = int(d.get("front_tick", -1))
	_sim_flight_dir = PackedVector2Array(d.get("sim_flight_dir", PackedVector2Array()))
	_sim_is_cornered = PackedByteArray(d.get("sim_is_cornered", PackedByteArray()))
	_sim_flight_own = PackedByteArray(d.get("sim_flight_own", PackedByteArray()))
	_sim_chase_dir = PackedVector2Array(d.get("sim_chase_dir", PackedVector2Array()))
	_sim_chase_seen = PackedVector2Array(d.get("sim_chase_seen", PackedVector2Array()))
	_sim_riding_back = PackedByteArray(d.get("sim_riding_back", PackedByteArray()))
	_sim_rounds = PackedVector2Array(d.get("sim_rounds", PackedVector2Array()))
	_body_march_ff_prev = d.get("body_march_ff_prev", _body_march_ff_prev)
	_body_march_orderly = bool(d.get("body_march_orderly", _body_march_orderly))
	_stepped_off = bool(d.get("stepped_off", false))
	_pos_at_step = (d.get("pos_at_step", PackedVector2Array()) as PackedVector2Array).duplicate()
	_vel_at_step = (d.get("vel_at_step", PackedVector2Array()) as PackedVector2Array).duplicate()
	_march_target_frac = float(d.get("march_target_frac", _march_target_frac))
	_march_stopped_ticks = int(d.get("march_stopped_ticks", _march_stopped_ticks))
	_is_facing_turning = bool(d.get("is_facing_turning", _is_facing_turning))
	is_general = bool(d.get("is_general", is_general))
	order_clear_step = float(d.get("order_clear_step", order_clear_step))
	order_clear_tolerance = float(d.get("order_clear_tolerance", order_clear_tolerance))
	formed_turn_tracking_frac = float(d.get("formed_turn_tracking_frac", formed_turn_tracking_frac))
	melee_press_fraction = float(d.get("melee_press_fraction", melee_press_fraction))
	routing_melee_press_fraction = float(d.get("routing_melee_press_fraction", routing_melee_press_fraction))
	disengage_step_distance = float(d.get("disengage_step_distance", disengage_step_distance))
	rearguard_sacrifice_frac = float(d.get("rearguard_sacrifice_frac", rearguard_sacrifice_frac))
	rearguard_delay_sec = float(d.get("rearguard_delay_sec", rearguard_delay_sec))
	rout_time = float(d.get("rout_time", rout_time))
	rout_refuge = int(d.get("rout_refuge", rout_refuge))
	rout_follow = int(d.get("rout_follow", rout_follow))
	rally_on = int(d.get("rally_on", rally_on))
	behind_the_fight = int(d.get("behind_the_fight", behind_the_fight))
	rally_radius = float(d.get("rally_radius", rally_radius))
	_sim_rally_post = PackedByteArray(d.get("sim_rally_post", PackedByteArray()))
	rout_follow_shares = PackedFloat64Array(d.get("rout_follow_shares", rout_follow_shares))
	rout_refuge_shares = PackedFloat64Array(d.get("rout_refuge_shares", rout_refuge_shares))
	rout_herding = float(d.get("rout_herding", rout_herding))
	rout_herd_radius = float(d.get("rout_herd_radius", rout_herd_radius))
	rout_refuge_weight = float(d.get("rout_refuge_weight", rout_refuge_weight))
	rally_deal = int(d.get("rally_deal", rally_deal))
	foot_pursuit = int(d.get("foot_pursuit", foot_pursuit))
	foot_chase_pace = float(d.get("foot_chase_pace", foot_chase_pace))
	leader_rides_on = bool(d.get("leader_rides_on", leader_rides_on))
	horse_pursuit = int(d.get("horse_pursuit", horse_pursuit))
	riders_a_runner = int(d.get("riders_a_runner", riders_a_runner))
	cornered = int(d.get("cornered", cornered))
	rout_reaction_time = float(d.get("rout_reaction_time", rout_reaction_time))
	combat_reface_snap_turn = float(d.get("combat_reface_snap_turn", combat_reface_snap_turn))
	_combat_wheel_rate = float(d.get("combat_wheel_rate", _combat_wheel_rate))
	_combat_wheel_offset = float(d.get("combat_wheel_offset", _combat_wheel_offset))
	_combat_wheel_last_offset = float(d.get("combat_wheel_last_offset", _combat_wheel_last_offset))
	_combat_wheel_behind = bool(d.get("combat_wheel_behind", _combat_wheel_behind))
	_combat_wheel_enemy_uid = int(d.get("combat_wheel_enemy_uid", _combat_wheel_enemy_uid))
	_combat_wheel_bearing = float(d.get("combat_wheel_bearing", _combat_wheel_bearing))
	var wheel_ago: int = int(d.get("combat_wheel_ticks_ago", -1))
	_combat_wheel_tick = Engine.get_physics_frames() - wheel_ago if wheel_ago >= 0 else -2
	interior_strike_margin = float(d.get("interior_strike_margin", interior_strike_margin))
	melee_front_line_scale = float(d.get("melee_front_line_scale", melee_front_line_scale))
	melee_front_line_min_cos = float(d.get("melee_front_line_min_cos", melee_front_line_min_cos))
	melee_side_contact_max_cos = float(d.get("melee_side_contact_max_cos",
			melee_side_contact_max_cos))
	shatter_strength_frac = float(d.get("shatter_strength_frac", shatter_strength_frac))
	rally_morale_threshold = float(d.get("rally_morale_threshold", rally_morale_threshold))
	flanking_maneuver_wrap_files = int(d.get("flanking_maneuver_wrap_files", flanking_maneuver_wrap_files))
	flanking_maneuver_cooldown_ticks = int(d.get("flanking_maneuver_cooldown_ticks", flanking_maneuver_cooldown_ticks))
	flanking_maneuver_hysteresis = int(d.get("flanking_maneuver_hysteresis", flanking_maneuver_hysteresis))

	var restored: Array[Order] = []
	for od in d.get("orders", []):
		restored.append(Order.from_dict(od))
	orders = restored
	current_order = orders[0] if not orders.is_empty() else null
	OrderOutcomeReport.restore(self, d.get("last_order_report", {}))

	_sim_soldier_pos = (d["sim_soldier_pos"] as PackedVector2Array).duplicate()
	_sim_body_vel = (d["sim_body_vel"] as PackedVector2Array).duplicate()
	_sim_steer = (d["sim_steer"] as PackedVector2Array).duplicate()
	_sim_soldier_hp = (d["sim_soldier_hp"] as PackedFloat32Array).duplicate()
	_sim_soldier_weapon_id = (d["sim_soldier_weapon_id"] as PackedInt32Array).duplicate()
	_sim_soldier_shield_id = (d["sim_soldier_shield_id"] as PackedInt32Array).duplicate()
	_sim_soldier_shield_hold_angle = \
			(d["sim_soldier_shield_hold_angle"] as PackedFloat32Array).duplicate()
	_sim_prone = (d["sim_prone"] as PackedFloat32Array).duplicate()
	_sim_attack_cd = PackedFloat32Array(d.get("sim_attack_cd", PackedFloat32Array()))
	_sim_compression = PackedFloat32Array(d.get("sim_compression", PackedFloat32Array()))
	_sim_to_place = PackedVector2Array(d.get("sim_to_place", PackedVector2Array()))
	_sim_dresses_on = PackedInt32Array(d.get("sim_dresses_on", PackedInt32Array()))
	_sim_pressed = PackedVector2Array(d.get("sim_pressed", PackedVector2Array()))
	_sim_felt = []
	for felt in d.get("sim_felt", []):
		_sim_felt.append(PackedInt32Array(felt))
	_sim_shut_out = PackedFloat32Array(d.get("sim_shut_out", PackedFloat32Array()))
	_sim_soldier_stamina = (d["sim_soldier_stamina"] as PackedFloat32Array).duplicate()
	_sim_soldier_facing = (d["sim_soldier_facing"] as PackedVector2Array).duplicate()
	_sim_body_facing = PackedVector2Array(d.get("sim_body_facing", _sim_soldier_facing))
	_sim_soldier_file = (d["sim_soldier_file"] as PackedInt32Array).duplicate()
	_sim_soldier_rank = (d["sim_soldier_rank"] as PackedInt32Array).duplicate()
	note_file_assignment_changed(DealUnderWay.Then.OVER)
	_deal_under_way = DealSnapshot.restored(d.get("deal_under_way", {}))
	_deal_dropped = (d.get("deal_under_way", {}) as Dictionary).has("dropped")
	_deal_given = (d.get("deal_under_way", {}) as Dictionary).has("given")
	# An explicatio under way rides the assignment just restored; an older snapshot carries
	# none, and the men take their slots.
	_explicatio_drill = int(d.get("explicatio_drill", UnitFormation.ExplicatioDrill.NONE))
	_explicatio_lane_split = int(d.get("explicatio_lane_split", 0))
	_explicatio_inward = bool(d.get("explicatio_inward", false))
	_explicatio_ground = int(d.get("explicatio_ground", UnitFormation.ExplicatioGround.LENGTHEN))
	_explicatio_held = int(d.get("explicatio_held", UnitFormation.Anchor.CENTRE))
	_explicatio_opening = int(d.get("explicatio_opening", ExplicatioOpening.Reading.TOGETHER))
	_explicatio_reverse = bool(d.get("explicatio_reverse", false))
	_drill_opening = bool(d.get("drill_opening", false))
	_opening_then = (d.get("opening_then", {}) as Dictionary).duplicate()
	_widens_when_square = (d.get("widens_when_square", {}) as Dictionary).duplicate(true)
	_duplicatio_returning = (d.get("duplicatio_returning", PackedByteArray()) as PackedByteArray) \
			.duplicate()
	_duplicatio_march = int(d.get("duplicatio_march", DuplicatioMarch.Reading.WALK))
	_duplicatio_facing_owned = bool(d.get("duplicatio_facing_owned", false))
	_explicatio_following = (d.get("explicatio_following", PackedByteArray()) as PackedByteArray) \
			.duplicate()
	# Where each man stood when the drill began, which the men behind him in an unopened file saw.
	_explicatio_start = (d.get("explicatio_start", PackedVector2Array()) as PackedVector2Array) \
			.duplicate()
	_explicatio_seen_at = (d.get("explicatio_seen_at", PackedVector2Array()) \
			as PackedVector2Array).duplicate()
	_explicatio_touched = (d.get("explicatio_touched", PackedVector2Array()) \
			as PackedVector2Array).duplicate()
	_explicatio_word_passed = (d.get("explicatio_word_passed", PackedByteArray()) \
			as PackedByteArray).duplicate()
	_explicatio_released = (d.get("explicatio_released", PackedByteArray()) as PackedByteArray) \
			.duplicate()
	_explicatio_waited = (d.get("explicatio_waited", PackedByteArray()) as PackedByteArray) \
			.duplicate()
	_explicatio_stand_file = int(d.get("explicatio_stand_file", -1))
	_explicatio_stand_point = d.get("explicatio_stand_point", Vector2.ZERO)
	_explicatio_follow_frame = -1
	# Each man's role; an older snapshot carries none, so nobody leads a column.
	_sim_soldier_role = (d.get("sim_soldier_role", PackedByteArray()) as PackedByteArray) \
			.duplicate()
	# An older snapshot without the pairing restores none, and the first step re-pairs. So
	# does a restore into an engine younger than the pairing's age (the frame would be
	# negative, which SoldierBodies reads as no pairing): a fresh pairing, not a crash.
	_engaged_target_pairing_engaged = PackedInt32Array(
			d.get("engaged_target_pairing_engaged", PackedInt32Array()))
	_engaged_target_pairing_canonical = PackedInt32Array(
			d.get("engaged_target_pairing_canonical", PackedInt32Array()))
	_engaged_target_soldier_count = int(d.get("engaged_target_soldier_count", -1))
	var pairing_age: int = int(d.get("engaged_target_pairing_age_ticks", -1))
	_engaged_target_reassign_frame = (
			maxi(-1, Engine.get_physics_frames() - pairing_age) if pairing_age >= 0 else -1
	)
	_sim_soldier_square_slot = \
			(d["sim_soldier_square_slot"] as PackedInt32Array).duplicate()
	_sim_soldier_row_slot = \
			(d.get("sim_soldier_row_slot", PackedInt32Array()) as PackedInt32Array).duplicate()
	_sim_soldier_broken = (d.get("sim_soldier_broken",
			PackedByteArray()) as PackedByteArray).duplicate()
	update_combat_profile()

