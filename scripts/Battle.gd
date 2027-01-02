extends Node2D
## Sets up the battlefield, spawns both armies, runs the enemy AI, and decides
## when the battle is won or lost.

# Preload instead of relying on Unit's global class_name, so the project loads
# without the editor-built global-class cache (works headless / first run / CI).
const UnitRef = preload("res://scripts/Unit.gd")
const CampaignBattle = preload("res://scripts/campaign/CampaignBattle.gd")
const CampaignRollRef = preload("res://scripts/campaign/CampaignRoll.gd")
const ParadeGround = preload("res://scripts/ParadeGround.gd")
const AllTeamsControl = preload("res://scripts/AllTeamsControl.gd")
const CustomMatchup = preload("res://scripts/CustomMatchup.gd")
const FactionRef = preload("res://scripts/Faction.gd")
const WorldScaleRef = preload("res://scripts/WorldScale.gd")
const BattleMapRef = preload("res://scripts/BattleMap.gd")
const PerceptionRef = preload("res://scripts/Perception.gd")
const FogGhostLayerRef = preload("res://scripts/FogGhostLayer.gd")
const FogOverlayRef = preload("res://scripts/FogOverlay.gd")

## Signals emitted for battle-significant events
signal tide_of_battle_changed(stronger_team: int)
signal army_half_destroyed(team: int)
signal army_tired(team: int)
signal general_killed_or_routed(team: int, general_unit: Node, cause: String)

# 80 x 134 m at 20 wu/m, running from y = -960 to y = 1720. Each line-spawned block
# dresses its FRONT rank on its spawn line and stands back from it (see
# _dress_front_on_line), so the field holds the deepest default block -- a cavalry
# squadron, 9 ranks at 6 m, 960 wu from front to rear -- behind each line, with 300 wu
# to spare behind team 0 and 100 behind team 1. The field grew upward and downward from
# its earlier 1600x1200, keeping team 0's line and the terrain band at their long-standing
# coordinates so custom scenarios placed around them stay valid; the negative top edge is
# the ground behind team 0. That edge is a multiple of 320 wu, so the grids laid out from
# the field's corner -- PathField's 64 wu routing cells and the 40 wu fog cells -- keep the
# same alignment to the terrain they had with the corner at the origin. The two fronts stand 360 wu (18 m) apart, the band the terrain sits in with
# 80 wu either side. The tier pass measures the gap between block edges, so that
# 360 wu front gap, below both FormationTier.PROMOTE_RANGE and DEMOTE_RANGE, is what
# opens every block, cavalry included, at close-tier fidelity; deploying at genuinely historical distances means
# far-tier openings and a paced advance, a separate design step.
const FIELD := Rect2(0, -960, 1600, 2680)

# Extra room beyond the field that a ROUTING unit may flee into before it's removed from
# play (see Unit._escape()). Fixed and known up front (not sized per unit) since it's drawn
# once as a visible margin strip at battle start (see _draw()). Sized to the farthest a unit
# can be noticed at BY DEFAULT -- UnitRef.DETECTION_RANGE -- so a fleeing unit stays a
# plausible target for as long as it's still visible, rather than vanishing early. Follows
# detection alone, not the missile reach: a router does not have to outrun the longest
# missile profile on the field to be gone, and the reach is per unit now anyway. Reads the
# class constant, not any one unit's own detection_range field, since
# this margin is a single battle-wide strip, not sized per unit. Fog of war does not alter
# the rout margin or retreat bounds -- unlike AI/order targeting elsewhere (see
# ai_team_perceives' own doc comment), this specific value is untouched by it either way.
const ROUT_MARGIN: float = UnitRef.DETECTION_RANGE
var rout_margin: float = ROUT_MARGIN
var field_with_margin: Rect2 = FIELD.grow(ROUT_MARGIN)

# Terrain patches; type keys into TERRAIN_COLOR. kind="block" is impassable; kind="slow" is a speed zone.
const TERRAIN: Array = [
	{"rect": Rect2(200,  380, 250, 200), "type": "forest", "kind": "slow", "speed": 0.6,
			"ground": "woods"},
	{"rect": Rect2(1150, 380, 250, 200), "type": "hill",   "kind": "block"},
]
# Default spawn-line anchors for the standard two-army battle: team 0's line and team 1's.
# Each is where that army's front rank stands (see _dress_front_on_line). See FIELD above
# and _spawn_line's call sites for the deployment-gap reasoning behind the values.
const SPAWN_LINE_YS: Array = [300.0, 660.0]

# The live per-battle MAP: battlefield rect, terrain patches, and spawn-line anchors, as
# instance data a caller may override BEFORE the node enters the tree (the same
# set-before-_ready contract drill_mode/scenario/ai_doctrine already follow). The consts
# above are the DEFAULT map's values — kept as consts so the many external readers
# (tests, docs) keep a stable reference — and these fields are what the battle actually
# runs on: parameters a caller could reasonably want to vary are caller-configurable
# with today's values as defaults (see CLAUDE.md's code conventions). The demo recorder
# sets them from an input script's `map` block; a replay restores them from its header
# (Replay.map) so playback reconstructs the battlefield it was recorded on.
var field: Rect2 = FIELD
var terrain: Array = TERRAIN
# Rivers across the field, and which of data/wading.json's limits men wade to ("" for its default).
var rivers: Array[River] = []
var wading_limit: String = ""
# Whether the army of team 1 defends, and so holds the bank of a river between it and the foe (HoldsTheBank).
var holds_bank: bool = false
# The hills men can climb (`hill` terrain patches are rock nobody can).
var rises: Array[Rise] = []
var spawn_line_ys: Array = SPAWN_LINE_YS
# Distance in metres between the two spawn lines, for a caller that wants the battle to
# open wider (or narrower) than the map's own lines: _ready applies it through
# BattleMap.with_line_gap, which keeps team 0's line where it is, moves team 1's line to
# that distance below it, and grows the field with it so team 1 keeps its ground behind
# the line. <= 0 (the default) keeps `spawn_line_ys`/`field` exactly as set, so every
# existing battle, demo, and replay is unchanged. Settable BEFORE the node enters the
# tree, like the map fields above: a campaign clash fills it from CampaignBattle.pending's
# deployment_gap_m (the defended province's own value), a custom battle from what the player
# picked (CustomMatchup.ground), the demo recorder from an input script's field of the same name. Authored in metres, like the loadout's reaches and
# gaits, and converted once at the spawn boundary in _ready.
var deployment_gap_m: float = -1.0
# The kind of country the battle is fought in (Country, data/countries.json), and the seed of the
# place, from which its ground is dealt: _ready lays them out between the two lines in place of
# `terrain`. "" (the default) keeps `terrain` as set. Settable BEFORE the node enters the tree.
var country: String = ""
var country_seed: int = 0
const TERRAIN_COLOR := {
	"forest": Color(0.12, 0.28, 0.10),
	"hill":   Color(0.55, 0.48, 0.32),
	"marsh":  Color(0.27, 0.29, 0.19),
}
# Base grass green: the palette anchor for the field's procedural texture, its flat
# fallback, and the dimmer retreat margin -- one constant so they can't drift apart.
const FIELD_COLOR := Color(0.34, 0.42, 0.27)

# Sentinel order target: a move order carrying this as its `target` appends
# its destination to the units' waypoint queue instead of replacing the route.
# Overloads the existing int field (like merge/relief) so the replay format is
# unchanged — real merge/attack/relief targets are uids >= 0, a plain move is -1.
const ORDER_APPEND_WAYPOINT := -2
# Sentinel for a formation-change-only order (no movement, no target). Handled
# before the main move/attack/merge logic so it doesn't clear waypoints or stances.
const ORDER_FORMATION_ONLY := -3
# Sentinel for a frontage-resize-only order (widen/narrow the line). Carries an
# absolute "frontage" (the target file count, resolved per unit at enqueue time, so
# re-applying on the tick is idempotent). Handled like the formation-only order,
# leaving movement untouched.
const ORDER_FRONTAGE_ONLY := -4
# Sentinel for a wheel order (circumductio, hinge pivot): the block swings 90° about a fixed
# flank file. Carries the direction in the "x" field (-1 wheel-left / +1 wheel-right). UNLIKE
# the conversio and quarter-turn — which touch only per-soldier facing and so never enter the
# replay stream — a wheel moves the regiment (position and facing), which the sim reads, so it
# IS recorded and replayed like a move. Handled before the main move/attack/merge logic.
const ORDER_WHEEL := -5
# Sentinel for an arrow-key nudge: a small fixed-distance drill move that holds
# facing. The nudge direction rides the "frontage" field (1 = left, 2 = right,
# 3 = back, 4 = forward), so the replay format is unchanged. Each unit steps
# from its own facing, so a mixed-facing selection nudges correctly per unit.
const ORDER_NUDGE := -6
enum NudgeDir { LEFT = 1, RIGHT = 2, BACK = 3, FORWARD = 4 }
# Sentinel for a standalone stance-change order (no movement, no target): writes the
# durable order_mode and/or the intra-unit rank-relief mode on each unit, leaving all
# movement state untouched. The stance rides the existing "mode" field (-1 = leave the
# stance unchanged) and the rank-relief toggle rides the "frontage" field (RankRelief),
# so the replay format is unchanged. Handled like the formation-only order.
const ORDER_STANCE_ONLY := -7
# Rank-relief toggle values for a stance order's "frontage" field: LEAVE keeps each
# unit's current setting; ON/OFF write the durable Unit.rank_relief mode.
enum RankRelief { LEAVE = 0, ON = 1, OFF = 2 }
# Sentinel for a countermarch order (exelismos): reverses which end of the block faces the
# enemy, each file going round on itself, in one of three historical variants
# (Unit.CountermarchVariant -- Macedonian/withdraw, Laconian/advance, Choral-Persian/same
# ground), carried in the "x" field. Unit.countermarch() installs its own order when the unit
# stands idle, and no-ops otherwise -- the same refusal contract Unit.wheel() already has.
# Recorded and replayed like a move (see ORDER_WHEEL).
const ORDER_COUNTERMARCH := -8
# Sentinel for a unit-settings-only order (no movement, no target): writes the durable
# per-unit walk_advance, reform_before_move, file_major_reform_mode toggles and/or
# line_index integer (>= 0 or LINE_INDEX_UNCHANGED), leaving all movement/formation/stance
# state untouched. Mirrors ORDER_STANCE_ONLY's
# shape, but for the settings the player toggles per-unit from the info panel
# (SelectionManager.set_selected_walk_advance/set_selected_reform_before_move/
# cycle_selected_file_major_reform_mode) or assigns via tray row moves rather than the
# order-mode stance -- see enqueue_unit_settings. walk_advance/reform_before_move each
# ride their own tri-state UnitSettingToggle field ("walk_advance_toggle"/"reform_toggle"),
# so a mixed selection's untouched setting isn't silently forced to one value;
# file_major_reform_mode rides its own "file_major_reform_mode_toggle" field (see
# REFORM_MODE_TOGGLE_LEAVE below) since it's a 3-value mode, not a plain on/off; line_index
# rides "line" (>= 0 to assign, -1 = LINE_INDEX_UNCHANGED). "press_in_toggle" says whether the unit
# presses in among friends who fight across its way or waits behind them (BehindTheFight).
const ORDER_UNIT_SETTINGS_ONLY := -9
# Tri-state toggle values for a unit-settings order's "walk_advance_toggle"/"reform_toggle"
# fields, mirroring RankRelief's LEAVE/ON/OFF shape above.
enum UnitSettingToggle { LEAVE = 0, ON = 1, OFF = 2 }
# Sentinel for a unit-settings order's "file_major_reform_mode_toggle" field: leaves
# Unit.file_major_reform_mode untouched. Can't reuse UnitSettingToggle.LEAVE (0) the way
# walk_advance_toggle/reform_toggle do, because 0 is a legitimate Unit.ReformMode value
# (FILE_MAJOR) here, not a spare sentinel slot -- so this toggle uses -1 for "leave it alone"
# and the raw Unit.ReformMode ordinal (0/1/2) to set that mode.
const REFORM_MODE_TOGGLE_LEAVE := -1
# Sentinel for enqueue_form_up's line_index parameter (and a form-up cmd's "line" field):
# leaves each ordered unit's persistent Unit.line_index untouched. A plain (non-checkerboard,
# non-tray-grid) form-up slice carries no line assignment of its own -- writing 0 unconditionally
# would silently demote a reserve-line unit back to the front line on every ordinary drag, which
# is exactly the bug this sentinel exists to prevent. Mirrors REFORM_MODE_TOGGLE_LEAVE's shape:
# -1 can't collide with a real line index (line_index is always >= 0), so it's a safe "unchanged"
# marker. A cmd missing the "line" key entirely (an older replay, or a non-form-up order) is the
# same "unchanged" case -- see _apply_order_cmd's read below.
const LINE_INDEX_UNCHANGED := -1
# The Unit fields a staged scenario may set to say how a unit's men run once it breaks
# (SoldierFlight.Follow, SoldierFlight.Refuge), whom they rally on (RallyLeaders.On) and what its horse
# do behind friends already fighting (BehindTheFight.Way).
const FLIGHT_READINGS: Array[String] = ["rout_follow", "rout_refuge", "rally_on", "behind_the_fight"]
# How far a single arrow-key nudge shifts the unit (world units). 30 wu is ~1.5 m
# (WORLD_UNITS_PER_METER = 20) — a few soldier-widths, and under the side-step
# distance ceiling (UnitManeuver.SIDESTEP_MAX_DISTANCE) so a lateral nudge always
# reads as a shuffle rather than a turn-and-march.
const NUDGE_DISTANCE := 30.0
# Sentinel for a disengage-and-step-back order: a melee-engaged unit breaks
# contact with its current opponent(s) and marches a short, fixed distance straight back,
# holding facing -- the combat-legal counterpart to the arrow-key NUDGE back-step above,
# which refuses to fire on a FIGHTING unit (see ORDER_NUDGE's own "don't yank a unit out
# of melee with a drill step" guard). Unit.disengage() creates and installs its own order
# when the unit stands FIGHTING, and no-ops otherwise -- the same refusal contract
# Unit.wheel()/countermarch() already have, just inverted (idle refuses; engaged
# requires). Moves the regiment (position), which the sim reads, so it IS recorded and
# replayed like a move (see ORDER_WHEEL).
const ORDER_DISENGAGE := -10
# Sentinel for a disengage-with-sacrifice order: a rearguard detachment stays engaged
# to delay the enemy while the rest of the unit retreats.
const ORDER_DISENGAGE_SACRIFICE := -11
# Sentinel for a player-delegation-only order (no movement, no target): phase 4 of the
# chain-of-command battle AI (docs/battle-ai-design.md). Writes the durable Unit.
# player_group_id (and, for a fresh delegation, Unit.subcommander_rank_title) on each unit,
# leaving all movement/formation/stance state untouched -- mirrors ORDER_STANCE_ONLY's shape.
# The delegated group id (Unit.UNDELEGATED to revoke, or a player-chosen id >= 0) rides the
# existing "frontage" field, so the replay format is unchanged (see enqueue_delegation).
const ORDER_DELEGATION_ONLY := -12
const ORDER_CANCEL_ONLY := -13
# Sentinel for a standalone weapon-switch order (no movement, no target): re-equips each
# unit to another LoadoutRegistry weapon type (docs/soldier-loadout-design.md phase 4),
# rewriting the per-soldier weapon ids so strike-time combat resolves through the new
# type from the next tick. The target weapon id rides the existing "mode" field -- a
# weapon switch carries no order_mode of its own, and "mode" is always recorded -- so the
# replay format is unchanged. Handled like the stance-only order.
const ORDER_SWITCH_WEAPON := -14
# Sentinel for the quarter-turn -> explicatio combo (docs/orders-queue-design.md, "Macro
# expansion"): each unit quarter-turns in place to the side carried in the "x" field (-1
# left / +1 right, as the Q/E drill) and, the instant the turn completes, doubles the
# frontage it now presents (an explicatio measured against the NEW facing). Unit.
# quarter_turn_explicatio() builds and installs its own COMBO composite when the unit
# stands idle, and no-ops otherwise -- the same refusal contract Unit.wheel()/
# countermarch() have. Recorded and replayed like a file-double (see ORDER_FRONTAGE_ONLY).
const ORDER_TURN_EXPLICATIO := -15
# Sentinel for every man turning where he stands (V, Q and E): which way rides in the "x" field
# (TurnInPlace). Which way a block faces decides what it sees, whom it strikes and how hard it is
# struck, so the turn is recorded like any other order, and goes to the unit as any other does.
const ORDER_TURN_IN_PLACE := -16
enum TurnInPlace { LEFT = -1, RIGHT = 1, ABOUT = 2 }
# Sentinel for the general's signal: each unit that holds an order told beforehand (a command with
# "on_signal" set, see SignalOrders) now carries it out. Recorded like any other order.
const ORDER_ON_SIGNAL := -17

## Order modes: the "stance" an order applies to its units. NORMAL is the
## standard move/attack behaviour. Stances are chosen by the player's armed
## mode (SelectionManager), recorded in the replay ("mode") and stamped on
## Unit.order_mode with corresponding per-unit tactical behaviours in Unit.gd.
## NORMAL is 0 so it matches Unit.order_mode's default.
enum OrderMode { NORMAL, HOLD, ATTACK_FLANK, ATTACK_REAR, SKIRMISH, SUPPORT, CYCLE_CHARGE, SWEEP_ROUTERS, ROLL_THE_LINE, PIN_DOWN, ALL_OUT_ATTACK, CHASE, WEDGE_CHARGE, KNOCKBACK_FOCUS, GIVE_GROUND, PUSH, MULTIPLE_ENGAGE, MARCH_TO_CONTACT, BRACE, FLANKING_MANEUVER }

## Movement gait for a MOVE order: WALK (single click), JOG (double), RUN (triple),
## or SPRINT (quadruple) -- see SelectionManager._gait_from_click_count. Applies to
## any unit that receives an explicit gait; an order with no gait set (-1, AUTO) keeps
## the old walk/jog-under-fire/sprint-at-close-range logic in Unit._move_to. There are
## only three real per-type speeds (walk/jog/sprint -- for cavalry, walk/trot/gallop);
## RUN has no speed of its own, it's jog while far from the target and sprint once
## inside SPRINT_START_DISTANCE (see Unit._move_to).
enum Gait { WALK, JOG, RUN, SPRINT }

## The engaged-fraction threshold for a plain MOVE's disengage-time policy
## (Order.Guard.ENGAGED_FRACTION_ABOVE; the decision itself is
## Unit._resolve_disengage_move_order(), not a per-tick guard check -- see that function and
## the enum member's own doc comment for why).
##
## Two corrections to what this threshold might look like it does, from how it actually
## behaves in practice:
##
## - This order is issued with target_enemy == null, which Unit._think()'s melee-contact gate
##   deliberately treats as a disengage command -- the unit marches off immediately and never
##   re-enters State.FIGHTING for this order, it does NOT pause while still fighting. What
##   actually delays the resume-vs-cancel decision by ~ENGAGED_LINGER (0.5s) is that latch
##   decaying on an ALREADY-MARCHING unit, not a fight holding the order in place.
## - OrderGuards.current_engaged_fraction() evaluates real per-soldier contact/weapon reach
##   against adjacent enemy soldiers. A light flank or corner graze where fewer than ~10% of
##   the unit's soldiers are in reach records a low peak fraction (< 0.10) and allows the
##   march to resume automatically without cancelling, whereas a heavier engagement (>= 0.10)
##   vets the destination on disengage.
##
## What ships:
##
## - The fight never crossed the threshold (e.g. a brief flank graze): the march resumes
##   automatically once disengaged.
## - It crossed the threshold, but the destination is still clear of any living enemy: the march
##   resumes anyway -- a real fight happened, but the original plan is still valid, so the
##   commander isn't forced to re-decide something that isn't actually stale.
## - It crossed the threshold AND the destination now sits inside a living enemy's own footprint:
##   the order cancels outright, rather than blindly marching into ground the enemy now holds --
##   the actual motivating case for gating a plain move on engagement at all.
##   A destination farther from him than the unit stands is no such ground: the unit is drawing off
##   (OrderGuards.move_target_occupied_by_enemy).
##
## Only a NORMAL-stance plain move gets this guard (see _apply_order_cmd's two
## Order.new_move call sites): HOLD, CHASE, MARCH_TO_CONTACT, and every other non-NORMAL
## order_mode already represent a deliberate, already-committed decision to fight (or to
## hold ground / press an attack) that this default should not second-guess.
const ENGAGED_FRACTION_CANCELS_MOVE: float = 0.10

## How a multi-unit attack or line-relief order distributes its target among the
## ordered units. Focused (default): every unit attacks the same enemy, or (for a
## relief) every reliever swaps with the one clicked friendly. Distributed: units
## spread across nearby enemies (attack) or nearby engaged friendlies (relief),
## sorted by proximity to the clicked target; extra units cycle through the list.
enum GroupAttackMode { FOCUSED = 0, DISTRIBUTED = 1 }

## Reinforcement insertion axis carried on an order whose target is a friendly outside the
## selection (docs/reinforcement-insertion-design.md): NONE is every ordinary order (and the
## omitted default in a recorded replay); FILES interjects the reserve's men as whole files,
## doubling the host's frontage; RANKS interjects men as whole ranks, deepening the host.
enum ReinforceAxis { NONE = 0, FILES = 1, RANKS = 2 }

const GROUP_ATTACK_MODE_NAMES := {
	GroupAttackMode.FOCUSED: "Group order: focused",
	GroupAttackMode.DISTRIBUTED: "Group order: distributed",
}

const GAIT_NAMES := {
	Gait.WALK: "Walk",
	Gait.JOG: "Jog",
	Gait.RUN: "Run",
	Gait.SPRINT: "Sprint",
}

## Human-readable mode names for the HUD / cursor indicator.
const ORDER_MODE_NAMES := {
	OrderMode.NORMAL: "Normal",
	OrderMode.HOLD: "Hold",
	OrderMode.ATTACK_FLANK: "Attack flank",
	OrderMode.ATTACK_REAR: "Attack rear",
	OrderMode.SKIRMISH: "Skirmish",
	OrderMode.SUPPORT: "Support",
	OrderMode.CYCLE_CHARGE: "Cycle charge",
	OrderMode.SWEEP_ROUTERS: "Sweep routers",
	OrderMode.ROLL_THE_LINE: "Roll the line",
	OrderMode.PIN_DOWN: "Pin down",
	OrderMode.ALL_OUT_ATTACK: "All-out attack",
	OrderMode.CHASE: "Chase",
	OrderMode.WEDGE_CHARGE: "Wedge charge",
	OrderMode.KNOCKBACK_FOCUS: "Knockback focus",
	OrderMode.GIVE_GROUND: "Give ground",
	OrderMode.PUSH: "Push",
	OrderMode.MULTIPLE_ENGAGE: "Multiple engage",
	OrderMode.MARCH_TO_CONTACT: "March to contact",
	OrderMode.BRACE: "Brace",
	OrderMode.FLANKING_MANEUVER: "Flanking maneuver",
}

## Rebindable order-mode hotkeys, in menu/HUD order. Each entry pairs the
## OrderMode it arms with a stable cfg "slug"; the Settings autoload persists
## slug -> physical keycode (defaults in Settings.DEFAULT_ORDER_BINDINGS), and the
## keybindings dialog labels rows via ORDER_MODE_NAMES. NORMAL (Esc, "clear stance")
## is intentionally absent — it stays a fixed, non-rebindable key.
const ORDER_MODE_HOTKEYS := [
	{"mode": OrderMode.HOLD, "slug": "hold"},
	{"mode": OrderMode.ATTACK_FLANK, "slug": "attack_flank"},
	{"mode": OrderMode.ATTACK_REAR, "slug": "attack_rear"},
	{"mode": OrderMode.SKIRMISH, "slug": "skirmish"},
	{"mode": OrderMode.SUPPORT, "slug": "support"},
	{"mode": OrderMode.CYCLE_CHARGE, "slug": "cycle_charge"},
	{"mode": OrderMode.SWEEP_ROUTERS, "slug": "sweep_routers"},
	{"mode": OrderMode.ROLL_THE_LINE, "slug": "roll_the_line"},
	{"mode": OrderMode.PIN_DOWN, "slug": "pin_down"},
	{"mode": OrderMode.ALL_OUT_ATTACK, "slug": "all_out_attack"},
	{"mode": OrderMode.CHASE, "slug": "chase"},
	{"mode": OrderMode.WEDGE_CHARGE, "slug": "wedge_charge"},
	{"mode": OrderMode.KNOCKBACK_FOCUS, "slug": "knockback_focus"},
	{"mode": OrderMode.GIVE_GROUND, "slug": "give_ground"},
	{"mode": OrderMode.PUSH, "slug": "push"},
	{"mode": OrderMode.MULTIPLE_ENGAGE, "slug": "multiple_engage"},
	{"mode": OrderMode.MARCH_TO_CONTACT, "slug": "march_to_contact"},
	{"mode": OrderMode.BRACE, "slug": "brace"},
	{"mode": OrderMode.FLANKING_MANEUVER, "slug": "flanking_maneuver"},
]

# Global movement multiplier applied on top of each unit's real-world speed (which
# the loadout now states in metres/second). 1.0 = units move at the authored m/s;
# lower it to slow the whole battle uniformly without disturbing relative speeds.
const SPEED_SCALE := 1.0

# World scale: how many sim/world units make up one metre. Used to express
# real-world lengths (weapon reach, and later movement speed) in metres and
# convert them to the world units the sim runs in. These are WORLD units, not
# screen pixels: Godot renders the fixed FIELD onto any window via the viewport
# stretch (canvas_items / expand) and the Camera2D zoom, so the display
# resolution is independent of this scale. At 20 u/m the 1600 wu wide field is an
# 80 m engagement frontage. It's a single named knob, so the world's
# unit scale can be rebased here without hunting down hard-coded distances --
# WorldScale.gd is that knob's single home; this name is a re-export so the many
# existing consumers (HUD, SelectionManager, tests, docs) compile unmodified.
const WORLD_UNITS_PER_METER := WorldScaleRef.WU_PER_M

# Enemy AI re-evaluates on a fixed tick cadence (not a wall-clock timer) so the
# simulation is deterministic and replayable. 60 ticks == 1 second at 60 Hz.
# This is the DEFAULT cadence -- ai_period below is the live instance field a
# caller may override (see its own comment).
const AI_PERIOD := 60

# Live enemy-AI re-evaluation cadence, in ticks -- a caller-configurable parameter
# (CLAUDE.md's code conventions) defaulting to AI_PERIOD above. Settable BEFORE the
# node enters the tree, the same set-before-_ready contract drill_mode/scenario/
# ai_doctrine already follow, so a demo/test/campaign battle can run its AI on a
# different cadence without touching the default every other caller relies on.
var ai_period: int = AI_PERIOD

# Fraction of the remaining distance the demo camera closes toward its recorded
# target each tick (exponential smoothing). < 1 low-passes any jitter in the
# recorded presentation track so the clip glides instead of snapping keyframe to
# keyframe; ~0.15/tick at 60 Hz settles a step in ~0.3 s — smooth but responsive.
# This is the DEFAULT smoothing -- camera_smoothing below is the live instance
# field a caller may override (see its own comment).
const CAMERA_SMOOTHING := 0.15

# Live camera-smoothing factor -- a caller-configurable parameter (CLAUDE.md's code
# conventions) defaulting to CAMERA_SMOOTHING above. Settable BEFORE the node enters
# the tree, the same set-before-_ready contract drill_mode/scenario/ai_doctrine/
# ai_period already follow, so a demo/test can trade a snappier or looser camera
# without touching the default every other caller relies on.
var camera_smoothing: float = CAMERA_SMOOTHING

@onready var _units: Node2D = $Units
@onready var _hud = $HUD
@onready var _camera: Camera2D = $Camera2D
@onready var _selection = $SelectionManager

# Fixed-step clock driving the whole simulation; also the timeline for replays.
var _tick: int = 0
## Whether the men have taken their first step (_on_soldier_tick), which comes before the first tick.
var _men_have_stepped: bool = false
## The tick whose men's step (_on_soldier_tick) has been taken: it comes ahead of the tick itself.
var _stepped_tick: int = -1
## PLAYBACK: the tick whose orders between two steps have been given (_give_orders_between_steps).
var _given_tick: int = -1
var _ended: bool = false
# Battle-event signal tracking state
var _last_tide_stronger_team: int = -2
var _army_half_destroyed_emitted: Array[bool] = [false, false]
var _army_tired_emitted: Array[bool] = [false, false]
var _initial_team_headcount: Array[int] = [0, 0]
var _general_killed_emitted: Dictionary = {}
var _general_routed_emitted: Dictionary = {}
# Procedural ground/terrain art (TerrainArt), built once in _ready. Render-only: the
# textures are a pure function of a fixed art seed and the TERRAIN table, never of any
# sim/replay RNG, so no battle state or transcript shifts with them. Null until built --
# _draw falls back to the flat placeholder rects when they aren't (a bare-instanced
# battle in a test).
var _ground_texture: ImageTexture = null
var _terrain_textures: Array = []
var _river_textures: Array[ImageTexture] = []
var _photo_ground: PhotoGround = null   # built the first time the setting asks for it
var _rise_texture: ImageTexture = null   # all the rises in one picture

# Drill / solo mode: deploy only the player army (team 0) and never auto-end on "no enemies",
# so a unit can rehearse a maneuver with no combat. Set BEFORE the node enters the tree (the
# demo recorder sets it from the input script's "drill" field) so _ready reads it. Off = the
# normal two-army battle.
var drill_mode: bool = false

# All-teams control (debug/testing): the player commands every team's units
# directly instead of only team 0, and team 1's AI (_run_enemy_ai) is skipped entirely
# for the whole battle. Both armies still spawn as normal -- unlike drill_mode, the
# point is a real clash the tester drives on both sides, not a no-opponent rehearsal.
# Settable BEFORE the node enters the tree (like drill_mode/scenario above) so a demo/
# test can force it. Off = the normal team-0-vs-AI battle.
var all_teams_control: bool = false

# Fog of war (Settings.fog_of_war; Perception.gd). Per-battle sight scale every unit's
# type multiplier applies to (Unit.sight_multiplier). A gameplay legibility parameter,
# not an eyesight claim, and independent of the map's size: a bigger field does not let
# a man see farther. Settable BEFORE the node enters the tree. Set <= 0 for unset, which
# takes Unit.DEFAULT_SIGHT_SCALE (15 m, a quarter of the 1200 wu short side the field
# had when sight first derived from it). _spawn_unit reads it when it sizes each unit's
# sight_range in _ready.
var sight_scale: float = -1.0
# The sight-scale rule a replay recorded on a custom map before published maps carried
# their sight scale was made with: this fraction of the field's short side. Playback only.
const LEGACY_SIGHT_SCALE_FRACTION: float = 0.25
# Ticks after which a remembered enemy contact counts as stale: the ghost marker has
# fully faded by then (FogGhostLayer.stale_ticks). 10 s of sim time; settable before
# _ready.
var contact_stale_ticks: int = 10 * Replay.PHYSICS_TPS
# How orders get from each general to his units (OrderCarriage): a map's `orders` block, parsed.
# Settable BEFORE the node enters the tree; empty takes the player's setting (Settings.order_carriage).
# Published with the replay's map, so a replay's orders travel as they did.
var order_carriage: Dictionary = {}
# The orders on their way, and what the enemy's unit leaders were last told; null and unused while
# orders arrive at once.
var _dispatch: OrderDispatch = null
var _held_directives := HeldDirectives.new()
## The pleas for help of each side's officers, by team.
var _calls: Array = [CallsForHelp.new(), CallsForHelp.new()]
var _officers_view := OfficersView.new()   # what each enemy officer knows of the foe
# The units the enemy general has sent round the end of the player's line.
var _wings_sent := WingsSent.new()
var _in_reserve := FollowsInReserve.new()   # whom each unit held back follows
var _own_general := OwnGeneral.new()   # the player's, who leads those handed to him
## What the player commands (YourCommand.Part): the whole army, or a part of it under his general.
var your_part: int = Settings.your_part
var your_command := YourCommand.new()
var _who_led := WhoLed.new()           # he or the player, for the campaign's news
var _word := WordToGeneral.new()
# The news that a general has fallen, on its way through his army.
var _news_of_fall := NewsOfHisFall.new()
# What the enemy's general told the officers of his reserve before the battle.
var _standing_instructions := StandingInstructions.new()
const SIGNAL_TO_GO := {"type": StandingInstructions.DIRECTIVE_GO}
var _messengers: Node2D = null
var _signal_orders := SignalOrders.new()
# Whose view the screen shows under fog: the player's team.
var fog_team: int = 0
# The fog team's last-known table (Perception.record_contacts's shape, keyed by enemy
# uid), the enemy uids it saw on the last fog pass, whether that pass hid anything (so a
# switch-off knows to restore every unit), and the ghost-marker layer.
var _fog_contacts: Dictionary = {}
## The same table for each other team: team -> table.
var _others_contacts: Dictionary = {}
var _fog_seen: Dictionary = {}
# Which Engine.get_physics_frames() reading _fog_seen's current content actually scanned
# for -- _ai_perceptible_units(team) reuses it (for team == fog_team) only when a fresh
# reading matches this exactly, so a call outside the physics frame _tick_fog last ran in
# (or after a restore whose snapshot predates a fog-config change) falls back to a fresh
# scan instead of reading a stale one. Deliberately keyed to the GLOBAL physics-frame
# counter rather than Battle's own `_tick`: `_tick` increments partway through this same
# frame (_tick_fog runs, then _tick += 1, then each Unit's own _physics_process --
# including _think()'s own ai_team_perceives calls -- runs against the NEW `_tick` value,
# all still within the frame _tick_fog's scan is valid for). SpatialHash.rebuild
# (called from _physics_process below, keyed the same way) already establishes this exact
# pattern for its own per-frame cache: "Idempotent within a frame, so it is safe to call
# from more than one place" (its own doc comment). -1 (never scanned) never matches a real
# frame reading.
var _fog_seen_frame: int = -1
# Cumulative count of actual Perception.visible_enemy_uids scans this battle has run (never
# reset -- a test reads the delta across whatever window it cares about). Incremented at
# every call site that performs a fresh scan (_tick_fog's own rendering pass, and
# _ai_perceptible_units' fresh-scan fallback), never when a call reuses _fog_seen instead --
# see _ai_perceptible_units' own doc comment for why the fog_team case can reuse it. Exists
# to make the "fog_team scans once per tick even when both rendering and a gate ask" claim a
# deterministic, testable count rather than a timing-dependent one (see SimOps.gd's own doc
# comment for the same "count, don't time" reasoning).
var _fog_scan_calls: int = 0
var _fog_active: bool = false
var _fog_ghosts: Node2D = null
var _sight_path_field: PathField = null
# Replay playback drives fog state from this recorded value
# rather than from the live global Settings.fog_of_war setting.
var _recorded_fog_of_war: bool = false

# Terrain fog-of-war overlay (FogOverlay.gd): darkens ground the fog team has never
# explored and dims ground explored before but not currently visible, independent of
# unit fog (which hides enemy Unit nodes rather than ground). Cell edge length in world
# units: small enough to read as a grid, coarse enough to stay cheap. A tuned
# gameplay-legibility knob like sight_scale, with no physical derivation -- kept as a
# bare wu literal per docs/units-convention.md's "Deliberately NOT metric" section
# rather than dressed in a metres expression. Settable BEFORE the node enters the tree.
const DEFAULT_FOG_CELL: float = 40.0   # tuned in wu: grid legibility vs. per-tick scan cost
var fog_cell: float = DEFAULT_FOG_CELL
# Unexplored fill color (alpha 1.0 hides ground/terrain entirely) and the alpha the same
# color is drawn at over an explored-but-not-currently-visible cell. Caller-configurable,
# like the alphas the design doc's Phase 2 parameter table calls out.
var fog_unexplored_color: Color = Color(0.05, 0.06, 0.05, 1.0)
var fog_explored_dim_alpha: float = 0.45
var _fog_overlay: Node2D = null
var _fog_grid_w: int = 0
var _fog_grid_h: int = 0
# Persistent per-cell explored grid, row-major (cy * _fog_grid_w + cx), one byte (0/1)
# per cell. Owned by the sim (not FogOverlay), so it survives capture_snapshot/
# restore_snapshot like _fog_contacts. Monotonic: once a cell is explored it is never
# un-explored, so _fog_explored_remaining lets _tick_explored() skip re-marking cells
# already known explored once the whole field has been seen (the per-tick visibility
# scan itself still runs every tick -- rendering needs it regardless, to tell currently-
# visible cells from merely-explored ones). Sized once in _ready() from the final `field`
# and `fog_cell`; never resized again this battle. Advances only while fog is active,
# exactly like _fog_contacts -- toggling fog off pauses exploration rather than losing it.
var _fog_explored: PackedByteArray = PackedByteArray()
var _fog_explored_remaining: int = 0


# Custom demo matchup (tooling): a list of unit specs the demo recorder can set from an input
# script's "scenario" field BEFORE the node enters the tree, to stage a specific fight (a weak
# unit that will rout, an enemy placed off a unit's flank, cavalry vs a target). Empty = the
# normal default-loadout spawn, byte-for-byte. See _spawn_scenario and demos/README.md.
var scenario: Array = []

# Which Faction.Type each side fights under this battle, indexed by team number. Purely an
# IDENTITY: nothing in the simulation reads it, and the historical formation/form-up/doctrine
# names it unlocks are display text the HUD renders (see HUD.set_team_factions). Set from
# CustomMatchup's pending choice in _ready when a prebattle matchup armed one AND this is
# still its declared Faction.NONE pair, and settable BEFORE the node enters the tree (like
# drill_mode/scenario above) so a demo/test can stage a specific side -- a value staged that
# way wins over the prebattle choice. Faction.NONE for both by default, which every Faction
# display helper renders as the plain name -- so a battle reached by any other path reads
# exactly as it did before.
var team_factions: Array[int] = [FactionRef.NONE, FactionRef.NONE]

# Simulation-tier trigger distances for THIS battle, in world units (FormationTier's own
# hysteresis pair). Settable BEFORE the node enters the tree (like drill_mode/scenario
# above), because the defaults sit far outside every combat reach -- a formation always
# promotes back to the close tier before anything can strike it, so a scenario that wants
# to SHOW live far-tier combat (FarTierCombat) has to tighten the band. A normal battle
# leaves both at FormationTier's tuned defaults, byte-for-byte.
var promote_range: float = FormationTier.PROMOTE_RANGE
var demote_range: float = FormationTier.DEMOTE_RANGE
# The largest block, by deployed headcount, the tier pass judges by its edge rather than
# its centre (see FormationTier.judged_by_edge). Settable before the node enters the
# tree like the two ranges above.
var tier_edge_gap_max_soldiers: int = FormationTier.EDGE_GAP_MAX_SOLDIERS
# Far-tier formations counted by this tick's tier pass, so _tick_far_tier_combat can skip
# its whole scan when there are none -- the case for every tick of an ordinary battle at the
# shipped band. Recomputed each tick rather than maintained incrementally: the tier pass
# already visits every unit, so counting there is free and cannot drift out of sync.
var _far_tier_count: int = 0

# Derived replay state-snapshot cache: lets a PLAYBACK rewind resume from a
# cached mid-battle moment instead of resimulating from tick 0 -- see
# ReplaySnapshotCache.gd and capture_snapshot/restore_snapshot/seek_to_tick below. Density
# and memory cap are settable BEFORE the node enters the tree (like drill_mode/scenario
# above), so tooling (a dev console, a future scrub UI) can trade finer rewind resolution
# for memory/CPU while debugging a specific window; a normal battle leaves both at
# ReplaySnapshotCache's own coarse defaults.
var replay_snapshot_interval_ticks: int = ReplaySnapshotCache.DEFAULT_INTERVAL_TICKS
var replay_snapshot_max: int = ReplaySnapshotCache.DEFAULT_MAX_SNAPSHOTS
var _snapshot_cache: ReplaySnapshotCache = null

# Battle AI phase 3 (docs/battle-ai-design.md): which doctrine profile (DoctrineRegistry id,
# a filename stem under data/doctrines/) team 1's General uses this battle. Settable BEFORE
# the node enters the tree (like drill_mode/scenario above) so a demo/test can force a
# specific doctrine; the default matches the roster's own default matchup. An unknown id
# resolves to {} from DoctrineRegistry, and General.decide_army falls back to phase 2's own
# single-group/no-reserves/pursue-routers behaviour for an empty doctrine.
var ai_doctrine: String = "aggressive"

# Whether team 1's general has a model make his plan before the battle (ModelGeneral), which then stands
# in place of ai_doctrine. Settable before the node enters the tree, as ai_doctrine is. The player's
# choice counts only where there is a player to see it: not in a headless run, a test's or a tool's.
var model_general: bool = model_is_wanted(Settings.model_general, DisplayServer.get_name())
# A plan already made (ModelPlan.checked's shape), settable the same way: he fights by it and no model is
# asked. Empty for none.
var general_plan: Dictionary = {}
# Who is asked for it; a test puts its own here.
var planner: ModelGeneral = null
var _planned_doctrine: Dictionary = {}


static func model_is_wanted(chosen: bool, display: String) -> bool:
	return chosen and display != "headless"


# Battle AI phase 4 (docs/battle-ai-design.md): which doctrine profile (DoctrineRegistry id)
# flavors a PLAYER-delegated group's subcommander rank title (Unit.subcommander_rank_title,
# written by _apply_order_cmd's ORDER_DELEGATION_ONLY branch -- see PlayerDelegation.
# subcommander_rank_title). Unlike ai_doctrine, this never drives an autonomous army-level
# decision for team 0 (plan selection, reserves) -- the player IS the general for their own
# delegated groups, per the design doc's phase-4 scope ("give group-level directives as the
# general" is satisfied by the player choosing which units to delegate, not by a second AI
# General auto-managing team 0). Settable BEFORE the node enters the tree (like ai_doctrine
# above), so a demo/test can force a specific rank flavor; the default is a normal, playable
# choice like ai_doctrine's own default.
var player_doctrine: String = "aggressive"

# Each side's regiments in a campaign-launched battle, by "attacker" and "defender", to tell
# the campaign what became of them (CampaignRoll). Empty in any other battle.
var _camp_rolls: Dictionary = {}

# uid -> Unit, so recorded orders can resolve their units after a scene reload.
var _by_uid: Dictionary = {}
# Player orders received since the last physics step (live play only). Applied
# and recorded at the next tick so live and replayed orders take identical paths.
var _pending_orders: Array = []
var _next_uid: int = 0

# form_up_group id -> the shared Order.Type.FORM_UP tag for a multi-unit drag-line form-up
# (docs/atomic-order-decomposition-design.md): built once per group, the first time
# _apply_order_cmd sees that id, then reused for every other unit's order in the same
# group so they all point `parent` at the same node (see the per-unit MOVE branch below).
# Keyed by the recorded "form_up_group" id (SelectionManager._issue_form_up's own monotonic
# counter) so live play and playback build the identical grouping from the identical
# recorded field -- never derived from tick/ordering coincidence. Entries are never evicted
# (a handful of small Order objects for the battle's lifetime is not worth the bookkeeping
# to reclaim), and a fresh Battle scene always starts with an empty dict.
var _form_up_groups: Dictionary = {}


func _ready() -> void:
	# Unit mirrors a few OrderMode values as plain ints (it can't reference our
	# enum without a preload cycle). Assert the mirror here — where we already hold
	# UnitRef — so a future enum reorder fails loudly instead of misbehaving.
	assert(UnitRef.ORDER_HOLD == OrderMode.HOLD \
			and UnitRef.ORDER_ATTACK_FLANK == OrderMode.ATTACK_FLANK \
			and UnitRef.ORDER_ATTACK_REAR == OrderMode.ATTACK_REAR \
			and UnitRef.ORDER_SKIRMISH == OrderMode.SKIRMISH \
			and UnitRef.ORDER_SUPPORT == OrderMode.SUPPORT \
			and UnitRef.ORDER_CYCLE_CHARGE == OrderMode.CYCLE_CHARGE \
			and UnitRef.ORDER_SWEEP_ROUTERS == OrderMode.SWEEP_ROUTERS \
			and UnitRef.ORDER_ROLL_THE_LINE == OrderMode.ROLL_THE_LINE \
			and UnitRef.ORDER_PIN_DOWN == OrderMode.PIN_DOWN \
			and UnitRef.ORDER_ALL_OUT_ATTACK == OrderMode.ALL_OUT_ATTACK \
			and UnitRef.ORDER_CHASE == OrderMode.CHASE \
			and UnitRef.ORDER_WEDGE_CHARGE == OrderMode.WEDGE_CHARGE \
			and UnitRef.ORDER_KNOCKBACK_FOCUS == OrderMode.KNOCKBACK_FOCUS \
			and UnitRef.ORDER_GIVE_GROUND == OrderMode.GIVE_GROUND \
			and UnitRef.ORDER_PUSH == OrderMode.PUSH \
			and UnitRef.ORDER_MULTIPLE_ENGAGE == OrderMode.MULTIPLE_ENGAGE \
			and UnitRef.ORDER_MARCH_TO_CONTACT == OrderMode.MARCH_TO_CONTACT \
			and UnitRef.ORDER_BRACE == OrderMode.BRACE \
			and UnitRef.ORDER_FLANKING_MANEUVER == OrderMode.FLANKING_MANEUVER,
			"Unit order-mode mirror constants are out of sync with Battle.OrderMode")
	# Same mirror-and-assert pattern for Unit's NUDGE_* constants (Battle.NudgeDir).
	assert(UnitRef.NUDGE_LEFT == NudgeDir.LEFT \
			and UnitRef.NUDGE_RIGHT == NudgeDir.RIGHT \
			and UnitRef.NUDGE_BACK == NudgeDir.BACK \
			and UnitRef.NUDGE_FORWARD == NudgeDir.FORWARD,
			"Unit nudge-direction mirror constants are out of sync with Battle.NudgeDir")
	# Ghost markers for remembered enemy contacts under fog of war. Always present so the
	# toggle can flip mid-battle; it draws nothing until _tick_fog hands it a contact.
	_fog_ghosts = FogGhostLayerRef.new()
	_fog_ghosts.name = "FogGhosts"
	_fog_ghosts.stale_ticks = contact_stale_ticks
	add_child(_fog_ghosts)

	# Terrain fog overlay. Also always present; its grid (which needs the final `field`)
	# is sized further down once the map/campaign/replay blocks below have settled field.
	_fog_overlay = FogOverlayRef.new()
	_fog_overlay.name = "FogOverlay"
	_fog_overlay.unexplored_color = fog_unexplored_color
	_fog_overlay.explored_dim_alpha = fog_explored_dim_alpha
	add_child(_fog_overlay)

	# Fresh per-battle snapshot cache (never reused across a scene reload -- a stale cache
	# from a previous instance would key snapshots to freed Unit nodes). Built from
	# whatever replay_snapshot_interval_ticks/replay_snapshot_max a caller set above.
	_snapshot_cache = ReplaySnapshotCache.new(replay_snapshot_interval_ticks, replay_snapshot_max)

	# A caller that sets the field directly bypasses both data-boundary parsers. Check it
	# BEFORE the campaign fill below: NAN is neither <= 0 nor > 0 and would silently keep
	# the default map, and -INF is <= 0 and would read as "unset" and be replaced by a
	# clash's own gap. Fail loudly instead, as with_line_gap does for a non-finite gap.
	assert(is_finite(deployment_gap_m),
			"Battle.deployment_gap_m must be a finite number of metres (<= 0 for unset)")
	# A campaign clash may carry its own deployment distance (the defended province's
	# deployment_gap_m), and the player may pick one for a custom battle. It fills the field
	# only when a caller left it unset, so a demo/test that staged its own gap before
	# entering the tree keeps that value.
	var asked_for: Dictionary = CampaignBattle.pending if CampaignBattle.active else CustomMatchup.ground()
	if asked_for.has("deployment_gap_m") and deployment_gap_m <= 0.0:
		deployment_gap_m = float(asked_for["deployment_gap_m"])
	# The country of the defended province, or the one picked, likewise.
	if asked_for.has("country") and country == "":
		country = str(asked_for["country"])
		country_seed = int(asked_for["country_seed"])
	# Re-derive the spawn lines and the field from the gap BEFORE the map is published to
	# the recording below, so the replay header carries the widened map and playback
	# rebuilds it. Playback itself skips this: the recorded map already holds the result.
	# The metres->world conversion happens once here, at the spawn boundary, like the
	# loadout's gait speeds and weapon reaches.
	if deployment_gap_m > 0.0 and Replay.mode != Replay.Mode.PLAYBACK:
		var widened: Dictionary = BattleMapRef.with_line_gap(
				deployment_gap_m * WorldScaleRef.WU_PER_M, field, spawn_line_ys)
		field = widened["field"]
		spawn_line_ys = widened["spawn_lines"]
	if Replay.mode != Replay.Mode.PLAYBACK:
		_find_places()   # before the map is published below, since a large army makes the field grow
		if CampaignBattle.active and CampaignBattle.pending.has("river") and rivers.is_empty():
			rivers.assign(RiverMap.parse([BorderRiver.entry(CampaignBattle.pending["river"],
					int(CampaignBattle.pending["river_seed"]), field, spawn_line_ys)])["rivers"])
			if country == "":
				country = "open"   # the standard battlefield's own rock would lie in the water
			holds_bank = true   # the enemy defends in every battle the campaign sends here
		if country != "":
			var ground: Dictionary = BorderRiver.country_by(rivers, country, country_seed, field, spawn_line_ys)
			terrain = ground["terrain"]
			rises.assign(ground["rises"])

	# The main menu's "All-Teams Control" button requests all-teams control across the scene
	# swap the same way ParadeGround does below. Same replay-playback exclusion for the
	# same reason: a playback's recorded orders assume normal team-0-only control, and letting
	# this re-arm here would relax SelectionManager's team checks against a replay it isn't
	# actually driving (the player never touches the controls during a Watch Replay).
	if AllTeamsControl.pending and Replay.mode != Replay.Mode.PLAYBACK:
		all_teams_control = true

	# Start a fresh recording for every live battle (so any battle can be
	# replayed for debugging). During playback the recorder is already armed by
	# the seed loaded from the file, so we leave it alone.
	if Replay.mode != Replay.Mode.PLAYBACK:
		Replay.start_recording()
		# Publish the live map to the recording when it isn't the default one, so
		# the saved replay can reconstruct the same battlefield on playback. A
		# default-map battle records no map at all — its replay file stays exactly
		# the pre-map shape, and old replays keep playing unchanged.
		var custom_sight: float = -1.0
		if sight_scale > 0.0 and is_finite(sight_scale):
			custom_sight = sight_scale
		var recording_fog: bool = is_fog_active()
		if order_carriage.is_empty():
			order_carriage = OrderCarriage.parse(OrderCarriage.block_of(
					Settings.order_carriage, [Settings.general_stands, Settings.enemy_general_stands]))
		var orders_travel: bool = order_carriage["reading"] != OrderCarriage.Reading.AT_ONCE
		if orders_travel or BattleMapRef.differs_from_default(field, terrain, spawn_line_ys,
				FIELD, TERRAIN, SPAWN_LINE_YS, custom_sight, recording_fog):
			# A published map always carries the sight scale the battle runs at, the
			# default included, so playback never has to derive one: a map block without
			# it is a recording from before sight stopped scaling with the field.
			Replay.map = BattleMapRef.serialize(field, terrain, spawn_line_ys,
					custom_sight if custom_sight > 0.0 else UnitRef.DEFAULT_SIGHT_SCALE,
					recording_fog)
			if orders_travel:
				Replay.map["orders"] = OrderCarriage.serialize(order_carriage)
		if Replay.map.is_empty() and not (rivers.is_empty() and rises.is_empty()):
			Replay.map = BattleMapRef.serialize(field, terrain, spawn_line_ys,
					UnitRef.DEFAULT_SIGHT_SCALE, recording_fog)
		if not rises.is_empty():
			Replay.map["rises"] = Rise.serialize(rises)
		if not rivers.is_empty():
			Replay.map["rivers"] = RiverMap.serialize(rivers)
			if wading_limit != "":
				Replay.map["wading_limit"] = wading_limit
			if holds_bank:
				Replay.map["holds_bank"] = true
		Replay.init_fog(recording_fog)
	else:
		# Playback: restore the recorded map (empty = the default map) BEFORE any
		# of the map consumers below run, so camera bounds, the routing grid, and
		# the spawns all rebuild the battlefield the replay was recorded on.
		if not Replay.map.is_empty():
			var parsed: Dictionary = BattleMapRef.parse(Replay.map)
			if parsed.has("error"):
				push_warning("Replay map block invalid (%s); using the default map." % parsed["error"])
			else:
				field = parsed.get("field", field)
				terrain = parsed.get("terrain", terrain)
				rivers = parsed.get("rivers", rivers)
				rises = parsed.get("rises", rises)
				wading_limit = parsed.get("wading_limit", wading_limit)
				holds_bank = parsed.get("holds_bank", false)
				spawn_line_ys = parsed.get("spawn_lines", spawn_line_ys)
				if parsed.has("sight_scale"):
					sight_scale = float(parsed["sight_scale"])
				else:
					# Recorded before a published map always carried its sight scale, when
					# the default was a quarter of the field's short side: reproduce it, or
					# fog-gated decisions would diverge from the recording.
					sight_scale = LEGACY_SIGHT_SCALE_FRACTION * minf(field.size.x, field.size.y)
				if parsed.has("fog_of_war"):
					_recorded_fog_of_war = bool(parsed["fog_of_war"])
				order_carriage = parsed.get("orders", {})
		if not Replay.map.has("orders"):
			order_carriage = {}   # recorded when every order arrived at once
		_find_places()   # the recorded field has the room already, and does not grow

	# Sight scale takes the fixed default unless explicitly overridden before _ready.
	if sight_scale <= 0.0 or not is_finite(sight_scale):
		sight_scale = UnitRef.DEFAULT_SIGHT_SCALE

	# Terrain fog grid, sized from the now-final field and fog_cell -- never resized again
	# this battle. A non-finite or non-positive fog_cell falls back to the default, the
	# same guard sight_scale applies just above.
	if fog_cell <= 0.0 or not is_finite(fog_cell):
		fog_cell = DEFAULT_FOG_CELL
	_fog_grid_w = maxi(1, int(ceil(field.size.x / fog_cell)))
	_fog_grid_h = maxi(1, int(ceil(field.size.y / fog_cell)))
	_fog_explored = PackedByteArray()
	_fog_explored.resize(_fog_grid_w * _fog_grid_h)
	_fog_explored_remaining = _fog_grid_w * _fog_grid_h
	_fog_overlay.field = field
	_fog_overlay.cell_size = fog_cell
	_fog_overlay.grid_w = _fog_grid_w
	_fog_overlay.grid_h = _fog_grid_h

	_camera.bounds = field
	# A field larger than the default can be seen from as much farther off.
	_camera.zoom_min *= minf(1.0, minf(FIELD.size.x / field.size.x, FIELD.size.y / field.size.y))
	_camera.position = _middle()
	# When the demo recorder replays a presentation track, start already framed on the
	# first keyframe so the smoothing below has nothing to glide in from.
	if Replay.mode == Replay.Mode.PLAYBACK and Replay.drive_camera and Replay.has_camera_track():
		var first: Dictionary = Replay.camera_for_tick(0)
		_camera.position = Vector2(first["x"], first["y"])
		_camera.zoom = Vector2(first["zoom"], first["zoom"])

	# In-flight projectiles (ranged volleys) live here, ticked in _on_soldier_tick; cleared in
	# _exit_tree(). A fresh field per battle so no arrows carry over a restart.
	ProjectileField.active = ProjectileField.new()

	# Register terrain patches as PathField obstacles or speed zones; cleared in _exit_tree().
	PathField.active = PathField.new(field)
	_sight_path_field = PathField.new(field)
	for patch in terrain:
		if patch.get("kind", "block") == "slow":
			assert(patch.has("speed"), "slow terrain patch missing required 'speed' key")
			PathField.active.set_speed_rect(patch["rect"], GroundTypes.pace_on(patch))
		else:
			PathField.active.block_rect(patch["rect"])
		var sight_val: String = patch.get("sight", "block" if patch.get("kind", "block") == "block" else "screen")
		if sight_val == "block":
			_sight_path_field.block_rect(patch["rect"])
	# The ground each spot carries (GroundField), read per man; cleared in _exit_tree().
	GroundField.active = GroundField.from_terrain(terrain)
	GroundField.active.rivers = rivers
	GroundField.active.rises = rises
	RiverCrossing.lay(rivers, terrain, field, wading_limit)
	GroundField.active.standing = StandingBodies.from_terrain(terrain, GroundField.active)

	# Build the procedural ground/terrain art (TerrainArt; render-only, fixed art seed --
	# see the _ground_texture field docs). Built here once; _draw only ever samples them.
	_ground_texture = ImageTexture.create_from_image(
			TerrainArt.field_image(field.size, TerrainArt.ART_SEED, FIELD_COLOR))
	_terrain_textures.clear()
	for patch in terrain:
		var col: Color = TERRAIN_COLOR.get(patch["type"], Color(0.4, 0.4, 0.4))
		var rect: Rect2 = patch["rect"]
		var img: Image
		match patch["type"]:
			"forest":
				img = TerrainArt.forest_image(rect.size, TerrainArt.ART_SEED, col)
			"hill":
				img = TerrainArt.hill_image(rect.size, TerrainArt.ART_SEED, col)
			_:
				img = TerrainArt.field_image(rect.size, TerrainArt.ART_SEED, col)
		_terrain_textures.append(ImageTexture.create_from_image(img))
	_river_textures.assign(rivers.map(func(r: River) -> ImageTexture:
			return ImageTexture.create_from_image(RiverArt.image(r, TerrainArt.ART_SEED))))
	if not rises.is_empty():
		_rise_texture = ImageTexture.create_from_image(RiseArt.image(rises))

	# The main menu's "Parade Ground" button requests drill mode across the scene swap the
	# same way CampaignBattle ferries a clash's config (Godot's change_scene_to_file can't
	# pass constructor args). Left set — not consumed here — so a later "Restart Battle"
	# reload (a fresh Battle instance, script defaults reset) still lands in drill mode.
	# Excluded when reloading into replay PLAYBACK (Load Replay / Watch Replay / Restart
	# Replay all reload_current_scene() too): a playback's own recorded orders reference
	# both teams' unit uids, so forcing drill mode here would silently drop team 1's spawn
	# and desync the replay. Gating on Replay.mode covers every reload path in one place,
	# rather than requiring each HUD reload handler to remember to clear the flag itself.
	if ParadeGround.pending and Replay.mode != Replay.Mode.PLAYBACK:
		drill_mode = true

	# Compute the retreat margin and sync bounds to live units.
	_sync_rout_margin()
	_show_photo_ground()   # after the margin, which it paints too


	# Drill mode is a no-opponent rehearsal; a campaign clash always has a defender. They are
	# mutually exclusive — assert it so a future path that ends a drill battle can't silently
	# report campaign survivors against defenders that were never spawned.
	assert(not (drill_mode and CampaignBattle.active),
			"drill mode is incompatible with a campaign battle")
	# A demo scenario stages a custom matchup instead of the default two lines (tooling only;
	# a normal battle leaves `scenario` empty). It owns both teams' placement, so it replaces
	# the line spawn entirely rather than layering on top.
	if not scenario.is_empty():
		_spawn_scenario(scenario)
	elif CustomMatchup.pending():
		# A custom battle configured via PrebattleScreen replaces the default two-line
		# spawn with the player's own chosen rosters, same as a demo scenario does. The
		# screen's faction choices ride along so the HUD can name each side's historical
		# formations -- but only when nothing has already staged an identity, so a
		# demo/test that set team_factions itself before entering the tree keeps its own
		# value rather than having the prebattle choice stamped over it.
		if _team_factions_are_default():
			team_factions = [CustomMatchup.pending_faction_0, CustomMatchup.pending_faction_1]
		_spawn_scenario(_custom_matchup_scenario(CustomMatchup.pending_team_0, CustomMatchup.pending_team_1))
	elif CampaignBattle.active and not CampaignBattle.pending.is_empty():
		# A campaign clash deploys the very regiments of the two armies, the attacker on top.
		_spawn_campaign_army("attacker", 0, Vector2.DOWN)
		_spawn_campaign_army("defender", 1, Vector2.UP)
		if CampaignBattle.general_leads:
			your_part = YourCommand.Part.ALL   # he has it all from the start, and gives back any
			_hand_over_all.call_deferred()
	else:
		# Player army (team 0) deploys along the top, facing down.
		_spawn_line(0, Vector2.DOWN, float(spawn_line_ys[0]), _default_loadout())
		# Enemy army (team 1) deploys along the bottom, facing up — skipped in drill mode,
		# where the player army rehearses alone. Each line is where that army's front rank
		# stands, 360 wu (18 m) apart front to front: deep enough to hold the terrain band
		# between the armies, and, measured edge to edge as the tier pass does, inside
		# FormationTier.PROMOTE_RANGE, so both armies keep individual-soldier fidelity
		# from the first tick (see FIELD).
		if not drill_mode:
			_spawn_line(1, Vector2.UP, float(spawn_line_ys[1]), _default_loadout())

	if your_part != YourCommand.Part.ALL and not drill_mode:
		_take_your_place.call_deferred()

	var pennants := preload("res://scripts/SignalLayer.gd").new()
	pennants.name = "Pennants"
	pennants.orders = _signal_orders
	pennants.by_uid = _unit_by_uid
	pennants.shows = is_player_commanded
	add_child(pennants)

	if not order_carriage.is_empty() and order_carriage["reading"] != OrderCarriage.Reading.AT_ONCE:
		_dispatch = OrderDispatch.new(order_carriage, terrain)
		for team in [0, 1]:
			GeneralInRanks.seat(_team_units(team), order_carriage["general_stands"][team])
			_dispatch.posts[team] = GeneralPost.now(_team_units(team), GeneralPost.at_deployment(
					_team_units(team), float(order_carriage["general_back"]), field))
		_messengers = preload("res://scripts/MessengerLayer.gd").new()
		_messengers.name = "Messengers"
		add_child(_messengers)

	# Hand the sides' faction identities to the HUD so its formation button, formation menu,
	# form-up menu, and doctrine readout can carry the historical names. Done here (not in
	# HUD._ready) because the choice arrives with the battle, not with the UI; the HUD is an
	# @onready child, so its own _ready has already built the widgets this restamps.
	if _hud != null:
		_hud.set_team_factions(team_factions)
		_hud._sync_setting_toggles()

	# Now that every unit has deployed, stamp (RECORD) or verify (PLAYBACK) the spawn-layout
	# fingerprint, so a replay can fail loudly if a later build's spawn table no longer matches
	# the layout its orders were recorded against (the silent spawn-drift failure mode: a
	# re-spaced spawn line leaves recorded orders pointing at positions no unit occupies now).
	var live_fingerprint: String = SpawnFingerprint.of_tree(get_tree())
	if Replay.mode == Replay.Mode.PLAYBACK:
		# A stamped replay whose fingerprint no longer matches this build's spawn will desync
		# (orders target unit positions this build no longer produces). Surface it loudly; HUD
		# shows the flag, and push_warning puts it in the log for a headless replay run too.
		# Unstamped replays (loaded_spawn_fingerprint == "") skip the check, like pre-map ones.
		if Replay.loaded_spawn_fingerprint != "" and not SpawnFingerprint.matches_tree(Replay.loaded_spawn_fingerprint, get_tree()):
			Replay.last_load_spawn_mismatch = Replay.loaded_spawn_fingerprint
			push_warning("Replay spawn layout mismatch: recorded fingerprint %s, this build spawns %s. Orders may target the wrong units." %
					[Replay.loaded_spawn_fingerprint, live_fingerprint])
	else:
		Replay.spawn_fingerprint = live_fingerprint

	# Drive the parallel individual-soldier layer once per tick. physics_frame
	# fires before any node's _physics_process, so the men step from where the last
	# tick left every unit, and the units of this tick act on men who have stepped. Connected
	# only when the layer is enabled; it's non-authoritative (nothing in the sim
	# reads _sim_soldier_pos). See docs/individual-collision-design.md.
	if UnitRef.INDIVIDUAL_COLLISION:
		get_tree().physics_frame.connect(_on_soldier_tick)
	Settings.changed.connect(_on_settings_changed)
	_give_orders_between_steps.call_deferred(_tick)
	_keep_recorded_pace()
	if Replay.mode == Replay.Mode.PLAYBACK:
		general_plan = Replay.general_plan
	if not general_plan.is_empty():
		_take_up(general_plan)
	elif Replay.mode != Replay.Mode.PLAYBACK and model_general and not (drill_mode or all_teams_control):
		_ask_for_a_plan()


## Hold the battle before its first tick while a model plans for the enemy's general. He is told what
## his army sees as it forms up. Anything that sets the battle going goes on without the plan.
func _ask_for_a_plan() -> void:
	if planner == null:
		planner = ModelGeneral.new()
	_tick_fog()   # or the wait would show the player every foe the fog of war hides
	var screen := PlanningScreen.new()
	screen.skipped.connect(planner.give_up.bind(""))
	var men := MenInWaiting.new()
	planner.planned.connect(_on_planned.bind([screen, men, planner]))
	add_child(screen)
	add_child(men)
	move_child(men, 0)   # over the ground, under the flags
	add_child(planner)
	get_tree().paused = true
	planner.holds_the_battle = true
	planner.ask(ModelPlan.question(GeneralsBrief.written(
			1, _ai_perceptible_units(1), terrain, rivers, rises), ArmyInLines.count(_team_units(1))))


func _take_up(plan: Dictionary) -> void:
	Replay.general_plan = plan
	_planned_doctrine = ModelPlan.doctrine(plan)


## Take the plan up and begin. One that comes after the battle has begun is too late.
func _on_planned(plan: Dictionary, why_not: String, done_with: Array) -> void:
	for node: Node in done_with:
		node.queue_free()
	if _tick == 0 and not plan.is_empty():
		_take_up(plan)
	elif why_not != "" and _hud != null:
		_hud.flash_message("The enemy's general makes his own plan: %s." % why_not)
	get_tree().paused = false


## The most ticks a frame may run, as the engine had it before this battle cut it to one; 0 while it is not cut.
var _uncut_steps: int = 0


## In a replay, set the pace that the coming tick was fought at. It has to be set before that tick
## opens, since a tick is given its length then. The engine reads the pace once a frame, for every
## tick it runs in that frame, so a frame runs one tick at most while a change is near.
func _keep_recorded_pace() -> void:
	if Replay.mode != Replay.Mode.PLAYBACK:
		return
	var recorded_scale: float = Replay.time_scale_for_tick(_tick)
	if recorded_scale > 0.0:
		SimClock.fight_at(recorded_scale)
	var most: int = _uncut_steps if _uncut_steps > 0 else Engine.max_physics_steps_per_frame
	if not Replay.time_scale_changes_between(_tick, _tick + most):
		_give_back_steps()
	elif _uncut_steps == 0:
		_uncut_steps = most
		Engine.max_physics_steps_per_frame = 1


## Let a frame run as many ticks again as it could before this battle cut it to one.
func _give_back_steps() -> void:
	if _uncut_steps > 0:
		Engine.max_physics_steps_per_frame = _uncut_steps
	_uncut_steps = 0


func _exit_tree() -> void:
	_give_back_steps()
	if Settings.changed.is_connected(_on_settings_changed):
		Settings.changed.disconnect(_on_settings_changed)

	# physics_frame lives on the SceneTree, which outlives this node across a
	# reload_current_scene(). Without disconnecting, this freed-but-not-yet-gone
	# Battle gets one more _on_soldier_tick after it leaves the tree, where
	# get_tree() is null — "Invalid access to property 'paused' on a null instance".
	#
	# get_tree() itself can ALSO already be null by the time _exit_tree runs (the node has
	# already left the tree during teardown), so read it into a local ONCE and guard on that,
	# rather than calling get_tree() twice more below — a null-unguarded call there throws and
	# aborts this function early, silently skipping the static releases beneath it.
	var tree := get_tree()
	if tree != null and tree.physics_frame.is_connected(_on_soldier_tick):
		tree.physics_frame.disconnect(_on_soldier_tick)

	# Don't let this battle's pathfinding grid or in-flight projectiles outlive it (e.g. across
	# a scene reload or a future return-to-map flow) — release them unconditionally, regardless
	# of whether the disconnect above ran, so a teardown that hits the null-tree case above
	# still frees these. The next Battle._ready() republishes both.
	PathField.active = null
	PathField.active_mounted = null
	GroundField.active = null
	_sight_path_field = null
	ProjectileField.active = null   # drop any in-flight arrows with the battle

	# The per-tick spatial-hash grids (SpatialHash / SoldierSpatialHash) key their cached
	# _cells on the physics frame they were built for and rebuild from a fresh group scan
	# every tick a battle is running, so they self-heal on the next live battle's first
	# rebuild() regardless. Still reset them here so a freed battle never leaves the LAST
	# built grid pinning freed Unit references between spawns (e.g. across a whole GUT run
	# with no battle currently alive) — cheap, and removes the dangling-reference window.
	SpatialHash.reset()
	SoldierSpatialHash.reset()


func _draw() -> void:
	if _photo_ground != null and _photo_ground.visible:
		_draw_photo_ground_lines()
		return
	# The retreat margin (see field_with_margin) drawn first, under the field, so it reads
	# as a dimmer strip of ground beyond the playable edge — where a routing unit may still
	# be fleeing (and still fightable) before it's gone for good.
	draw_rect(field_with_margin, FIELD_COLOR.darkened(0.3))
	# Textured grass field (seeded procedural art built once in _ready; render-only, so
	# nothing the sim reads changes). The flat-colour rects remain as the fallback for a
	# battle whose textures never built (a test poking _draw without a full _ready).
	if _ground_texture != null:
		draw_texture_rect(_ground_texture, field, false)
	else:
		draw_rect(field, FIELD_COLOR)
	draw_rect(field, Color(0.2, 0.25, 0.16), false, 4.0)
	var mid_y: float = _middle().y
	draw_line(Vector2(field.position.x, mid_y), Vector2(field.end.x, mid_y),
		Color(1, 1, 1, 0.08), 2.0)
	if _rise_texture != null:
		draw_texture_rect(_rise_texture, RiseArt.covers(rises), false)
	for i in range(_river_textures.size()):
		draw_texture_rect(_river_textures[i], rivers[i].rect, false)
	# Terrain patches — drawn over the field, under units (Battle is the parent). Each
	# patch keeps its outline so the boundary (the part the sim actually enforces) stays
	# crisp over the textured fill.
	for i in range(terrain.size()):
		var patch: Dictionary = terrain[i]
		var col: Color = TERRAIN_COLOR.get(patch["type"], Color(0.4, 0.4, 0.4))
		var tex: ImageTexture = _terrain_textures[i] if i < _terrain_textures.size() else null
		if tex != null:
			draw_texture_rect(tex, patch["rect"], false)
		else:
			draw_rect(patch["rect"], col)
		draw_rect(patch["rect"], col.darkened(0.35), false, 2.0)
	if GroundField.active != null and GroundField.active.standing != null:
		StandingArt.draw(self, GroundField.active.standing)


## Lay the photographed ground or the plain colours, whichever Settings.photo_ground asks for.
func _show_photo_ground() -> void:
	if Settings.photo_ground and _photo_ground == null:
		_photo_ground = PhotoGround.under(self, field, field_with_margin, terrain, rivers)
	if _photo_ground != null:
		_photo_ground.visible = Settings.photo_ground
	queue_redraw()


## What is drawn over the photographed ground: its edge, the shading of the hills men can climb, and
## the outline of what nobody can enter.
func _draw_photo_ground_lines() -> void:
	draw_rect(field, Color(0.2, 0.25, 0.16), false, 4.0)
	if _rise_texture != null:
		draw_texture_rect(_rise_texture, RiseArt.covers(rises), false)
	for patch in terrain:
		if patch.get("kind", "block") == "block":
			draw_rect(patch["rect"], Color(0.16, 0.13, 0.08, 0.7), false, 2.0)
	if GroundField.active != null and GroundField.active.standing != null:
		StandingArt.draw(self, GroundField.active.standing)


## Where each team's regiments form up (BattleLines.places), in the order of its army. Empty for an
## army that stands in one line.
var _places: Array = [[], []]


## Finds each army its places, and grows the field to hold them. A staged scenario brings its own.
func _find_places() -> void:
	if not scenario.is_empty():
		return
	var blocks: Array = [[], []]
	for team in [0, 1]:
		if not (team == 1 and drill_mode):
			blocks[team] = _army_of(team).map(_block_of)
			_places[team] = BattleLines.places(blocks[team])
	field = RoomForLines.on(field, spawn_line_ys, _places, blocks)


## The middle of the ground the armies meet on. A field that grew behind one army has its centre
## elsewhere, so an army in several lines goes by the spawn lines.
func _middle() -> Vector2:
	if _places == [[], []]:
		return field.get_center()
	return Vector2(field.get_center().x, (float(spawn_line_ys[0]) + float(spawn_line_ys[1])) * 0.5)


## The loadout entry of each unit that `team` deploys, in the army's order.
func _army_of(team: int) -> Array:
	if CustomMatchup.pending():
		return _matchup_army([CustomMatchup.pending_team_0, CustomMatchup.pending_team_1][team])
	if CampaignBattle.active and not CampaignBattle.pending.is_empty():
		return _campaign_army(["attacker", "defender"][team])
	return _default_loadout()


## A loadout entry as BattleLines reads it.
func _block_of(d: Dictionary) -> Dictionary:
	var half: float = _line_half_width(d)
	var horse: bool = bool(d.get("cav", false))
	var man: float = Unit.CAV_MARK_RADIUS if horse else Unit.MARK_RADIUS
	var density: float = Unit.spacing_scale_for_mode(d.get("formation", Unit.FORMATION_NORMAL))
	var files: int = roundi(2.0 * (half - man) / (float(d.get("file_pitch_m", 0.45)) * WorldScaleRef.WU_PER_M * density)) + 1
	var ranks: int = UnitFormation.ranks_for(d["soldiers"], files)
	return {"half_width": half, "horse": horse, "light": bool(d.get("ranged", false)), "depth": 2.0 * man
			+ maxi(0, ranks - 1) * float(d.get("rank_pitch_m", 0.45)) * WorldScaleRef.WU_PER_M * density}


## The loadout entries of the regiments that the campaign army of `side` deploys, which are its
## first CampaignBattle.MAX_UNITS.
func _campaign_army(side: String) -> Array:
	var loadout := _default_loadout()
	return CampaignBattle.pending[side].slice(0, CampaignBattle.MAX_UNITS).map(func(r: Dictionary) -> Dictionary:
			return _loadout_for_type(loadout, r["type"]).merged(
					{"soldiers": r["count"], "morale": r["morale"], "training": r["training"]}, true))


## Deploys the campaign army of `side`, and keeps its roll.
func _spawn_campaign_army(side: String, team: int, facing: Vector2) -> void:
	var army: Array = CampaignBattle.pending[side]
	var units: Array[Unit] = _spawn_line(team, facing, float(spawn_line_ys[team]), _campaign_army(side))
	_camp_rolls[side] = CampaignRollRef.new(army, units, CampaignBattle.pending.get(
			"learnt_in_a_fight", CampaignRollRef.CampaignArmyRef.LEARNT_IN_A_FIGHT))


## Deploys a unit of each entry of `loadout`, side by side in that order or at the places found for
## them, and returns them.
func _spawn_line(team: int, facing: Vector2, y: float, loadout: Array) -> Array[Unit]:
	# The default loadout: spearmen, infantry, archers, cavalry, cavalry. The archers
	# skirmish from range — softer in melee, but they soften the line before contact.
	#
	# `weapon`/`shield` are interned LoadoutRegistry type ids. The weapon type's
	# reach_m (metres) becomes the unit's attack_range below. Longer-reach weapons
	# strike while a shorter-weapon enemy is still closing the gap, so a spearman
	# lands the first blows of a clash. Infantry's gladius sits at the 1.3 m
	# baseline (= the old flat 26-unit reach); the spear out-reaches it, the
	# cavalry spatha a touch longer than the foot sword, and the archers' sidearm
	# is short (they fight at range, not in the press).
	#
	# `walk_mps`/`jog_mps`/`sprint_mps` are the unit's three gait speeds in metres/second,
	# converted to world units below. Independent per type -- not a fixed fraction of each
	# other -- and scaled to each type's panoply weight: heavier kit costs proportionally
	# more at a run than at a walk (walking pace is fairly load-insensitive; sprint pace
	# collapses faster under weight), so spearmen's walk sits close to the lighter types'
	# but their sprint lags well behind. Cavalry's walk/jog paces map onto the horse's own
	# real walk/trot gaits rather than a rider-weight-scaled fraction, since a rider's kit
	# is a small fraction of what the horse itself carries (tack, barding, and rider
	# together are still well inside a war-horse's load capacity at these speeds). Cavalry's
	# sprint (8.5 m/s / 30.6 km/h) is deliberately toned down from a true historical gallop
	# (40-48 km/h) toward a fast-canter pace -- a full-speed charge would close distance
	# faster than this map/camera scale reads well, and a much faster cavalry would also
	# unbalance relative unit speeds across the roster. See docs/SPEED_VERIFICATION.md
	# for the historical comparison and this rationale.
	# `accel_mps2`/`decel_mps2` are how fast the unit ramps toward/away from a pace, in
	# metres/second^2. Same panoply-weight reasoning as the pace speeds above: heavier
	# kit accelerates slower, and decel > accel for foot troops (stopping needs no
	# propulsive effort; starting does) -- cavalry is symmetric since a galloping
	# horse can't be reined in any faster than it can build up speed. See
	# website/tactics.qmd for the full table.
	#
	# `formation` is the type's default density (still just a starting point --
	# every unit can cycle Tight/Normal/Loose live with the T hotkey). Anti-cavalry
	# spearmen brace tight by default (locked shields against a charge); ranged
	# skirmishers start loose (room to fire, less to lose from spreading out);
	# sword-armed foot and cavalry start at the plain combat-order default.
	#
	# `back_fraction` is the type's backward-walk speed, as a fraction of its own
	# jog_mps (see Unit.back_speed_fraction) -- a soldier backing up during an
	# in-place maneuver moves slower than one stepping forward, and the shortfall
	# scales with kit weight the same way the pace speeds above do: a heavily-kitted
	# spearman shuffles backward at barely a third of his jog pace, while a light
	# skirmisher archer is closer to half. Cavalry back a horse up carefully rather
	# than trotting it backward, so it sits lowest of all. Optional per entry --
	# _spawn_unit falls back to the Unit.gd default (0.5) when a loadout omits it.
	var half_widths: Array[float] = []
	for d: Dictionary in loadout:
		half_widths.append(_line_half_width(d))
	var xs: Array[float] = _line_x_offsets(half_widths, field.size.x)
	var start_x: float = field.position.x + _line_start_x(half_widths, xs, field.size.x)

	var out: Array[Unit] = []
	for i in range(loadout.size()):
		var d: Dictionary = loadout[i]
		var at := Vector2(start_x + xs[i], y)
		if not _places[team].is_empty():
			at = _place_on_field(_places[team][i], facing, y)
		out.append(_spawn_unit(d, team, facing, at, "%s %d" % [d["name"], i + 1]))
		if not _places[team].is_empty():
			out[i].line_index = _places[team][i]["line"]
		_dress_front_on_line(out[i])
	return out


## The point on the field where the front rank of a block at `place` stands, for an army facing
## `facing` with its spawn line at `y`.
func _place_on_field(place: Dictionary, facing: Vector2, y: float) -> Vector2:
	return Vector2(field.get_center().x + place["x"], y - facing.y * place["back"])


## Steps a unit just spawned centred on a point of its spawn line back, against its facing,
## until its front rank stands on the line: an army dresses its front on the line, and each
## block's depth runs back from there. Centring the blocks on the line instead let a deep
## block reach half its depth toward the enemy -- a default cavalry squadron, 960 wu deep,
## reached past the terrain between the lines and into the enemy's own cavalry. The front
## rank is the farthest formation slot along the facing, so a partial rear rank never moves
## the front.
func _dress_front_on_line(u: Unit) -> void:
	var front: float = -INF
	for slot in u.soldier_world_slots(u.soldiers):
		front = maxf(front, (slot - u.position).dot(u.facing))
	if is_finite(front):
		u.position -= u.facing * front


## A loadout entry's own half-width in a spawn line, its outer men's bodies counted: its per-type FILE pitch (metres to wu;
## cavalry files sit ~1 m apart vs the 0.45 m foot floor) scaled by the formation-mode density,
## so a wide cavalry block's spawn gap accounts for the ground its horses actually cover.
## Shared by _spawn_line and a custom matchup's own line-up (_custom_matchup_scenario).
func _line_half_width(d: Dictionary) -> float:
	var d_spacing: float = float(d.get("file_pitch_m", 0.45)) * WorldScaleRef.WU_PER_M \
			* Unit.spacing_scale_for_mode(d.get("formation", Unit.FORMATION_NORMAL))
	var sub_struct: int = _parse_subunit_structure(d.get("subunit_structure", "none"))
	var sub_size: int = int(d.get("subunit_size", 0))
	var is_cav: bool = bool(d.get("cav", false))
	# The grid ends at the middle of the outer men; half of each man's body stands outside it.
	var outer_man: float = Unit.CAV_MARK_RADIUS if is_cav else Unit.MARK_RADIUS
	return UnitFormation.half_width_for_soldiers(d["soldiers"], d_spacing, sub_struct, sub_size, is_cav) \
			+ outer_man


## Given each unit's own half-width (already formation-density-scaled, see _line_half_width)
## in a left-to-right line, returns each unit's x-offset from the first unit's centre (index
## 0 is always 0.0). Tightens the BASE spacing as the line grows so even a max stack stays on
## the field, but never lets it collapse below what keeps a wide neighbour's formation block
## from overlapping the unit next to it -- a flat per-unit spacing assumed a roughly-uniform
## unit width that doesn't hold once soldier counts / formation density vary per type, so each
## adjacent pair's minimum gap is instead the sum of their own half-widths plus a soldier-file's
## worth of daylight (FORMATION_SPACING), so no two blocks so much as touch regardless of
## composition. That no-overlap gap makes no promise about the TOTAL line width, though -- a
## max-size stack cycling several wide LOOSE-order types back to back can need more total width
## than the field has room for, which would push the outer units off the playable field
## entirely. The footprint that must fit is the centre-to-centre span PLUS the two outer
## half-widths (the first block hangs left of the first centre; the last hangs right of the
## last). If that footprint would overflow the playable field, every gap is uniformly
## shrunk until the blocks fit (accepting a little unavoidable overlap only in that
## rare wide/high-count extreme). Pair with _line_start_x, which centres that
## footprint on the field rather than the centres alone. Pure -- no Unit/scene
## access -- so both the default line spawn and a custom matchup (a variable,
## non-cycling roster) share it and it's directly unit-testable.
func _line_x_offsets(half_widths: Array[float], field_width: float, apart: float = 150.0) -> Array[float]:
	var count: int = half_widths.size()
	if count == 0:
		return []
	var base_spacing: float = minf(apart, (field_width - 200.0) / maxf(1.0, count - 1))
	var gaps: Array[float] = []
	var raw_center_span: float = 0.0
	for i in range(count - 1):
		var gap: float = maxf(base_spacing,
				half_widths[i] + half_widths[i + 1] + Unit.FORMATION_SPACING)
		gaps.append(gap)
		raw_center_span += gap
	var outer: float = half_widths[0] + half_widths[count - 1]
	var raw_footprint: float = raw_center_span + outer
	# Fit the full blocks on the playable field. The old centre-span budget of
	# field_width - 200 already spent that margin on the two outer half-widths
	# once Normal/Loose made those blocks wider; keeping both would shrink the
	# standard 5v5 line and overlap neighbours the no-overlap test forbids.
	if raw_footprint > field_width and raw_center_span > 0.0:
		if apart > 0.0:
			return _line_x_offsets(half_widths, field_width, 0.0)   # side by side, before any overlap
		var target_span: float = maxf(0.0, field_width - outer)
		var shrink: float = target_span / raw_center_span
		for i in range(gaps.size()):
			gaps[i] *= shrink
	var xs: Array[float] = [0.0]
	for i in range(count - 1):
		xs.append(xs[i] + gaps[i])
	return xs


## World-x of the first unit's centre so the full formation footprint (outer half-widths
## included) is centred on a field of `field_width`. `xs` is _line_x_offsets' centre-relative
## list. A centre-only midpoint left the first and last blocks hanging off the field once
## Normal/Loose made those blocks wider than the Tight floor.
func _line_start_x(half_widths: Array[float], xs: Array[float], field_width: float) -> float:
	if xs.is_empty() or half_widths.is_empty():
		return field_width * 0.5
	var first_half: float = half_widths[0]
	var last_half: float = half_widths[half_widths.size() - 1]
	return (field_width - xs[xs.size() - 1] - last_half + first_half) * 0.5


## The default battle loadout: spearmen, infantry, archers, cavalry, cavalry. A
## standalone battle deploys it as it stands. A scenario, a custom matchup and a campaign army
## look their types up in it (_loadout_for_type), so all share one stat table.
##
## `weapon`/`shield` are interned LoadoutRegistry type ids — the concrete Weapon/Shield
## type every soldier of the unit carries. The weapon type's reach_m (metres) is converted
## to the unit's attack_range in _spawn_unit, so the registry is the single source of truth
## for reach. Longer-reach weapons strike while a shorter-weapon enemy is still closing the
## gap, so a spearman lands the first blows of a clash. Infantry's gladius sits at the
## 1.3 m baseline; the spear out-reaches it, the cavalry spatha a touch longer than the
## foot sword, and the archers' sidearm is short (they fight at range).
##
## `walk_mps`/`jog_mps`/`sprint_mps` are the unit's three gait speeds in metres/second,
## converted to world units in _spawn_unit. Independent per type -- not a fixed fraction of
## each other -- and scaled to each type's panoply weight: heavier kit costs proportionally
## more at a run than at a walk, so spearmen's walk sits close to the lighter types' but
## their sprint lags well behind. Cavalry's walk/jog map onto the horse's own real
## walk/trot gaits; its sprint is a deliberate fast-canter charge pace, toned down from
## a true historical gallop for playability and roster speed balance (see
## docs/SPEED_VERIFICATION.md). `accel_mps2`/`decel_mps2` follow the same reasoning:
## heavier kit accelerates slower, decel > accel for foot troops, cavalry symmetric. See
## website/tactics.qmd for the full table.
##
## `canter_mps` is a mounted type's canter, the horse's gait between its trot (jog_mps) and
## the charge (sprint_mps): the pace a pursuit-stance regiment rides a routing target down at
## beyond the sprint window (Unit.canter_speed). Cavalry's 6.0 m/s is the middle of the cited
## canter range, 16-27 km/h (4.4-7.5 m/s; docs/SPEED_VERIFICATION.md, "Horse gait" on
## Wikipedia). Optional: foot types have no canter and omit it.
##
## `formation` is the type's default density (every unit can still cycle Tight/Normal/Loose
## live with the T hotkey): anti-cavalry spearmen brace tight, ranged skirmishers start
## loose, sword-armed foot and cavalry at the plain combat-order default.
##
## `back_fraction` is the type's backward-walk speed as a fraction of its own jog_mps (see
## Unit.back_speed_fraction) -- heavier kit backs up proportionally slower, same reasoning
## as the pace speeds above. Optional; _spawn_unit falls back to the Unit.gd default (0.5)
## for a loadout entry that omits it.
##
## `stamina_rest_regen_per_s` / `stamina_walk_regen_per_s` / `stamina_jog_drain_per_s` /
## `stamina_sprint_drain_per_s` are the type's per-gait stamina flow, in stamina points per
## second (Unit.stamina_rest_regen_per_s and siblings; StaminaFlow). All optional; every
## shipped type currently takes the Unit.gd defaults, which are the combat model's posture
## table, so no entry below carries them yet.
##
## `walk_advance_default`/`reform_before_move_default` are this type's starting
## values for the two per-unit settings a player can later toggle from the info panel
## checkbox (Unit.walk_advance/Unit.reform_before_move) -- both optional, defaulting to
## `false`/`true` respectively (the old global settings' own defaults) for a loadout entry
## that omits them. Spearmen default walk_advance ON: holding the shield-wall/phalanx
## presentation matters more than closing speed for a formed pike line. Cavalry defaults
## reform_before_move OFF: a fast, loosely-formed regiment gains more from immediate
## responsiveness than from settling ranks before it steps off.
##
## `file_major_reform_default` is this type's starting value for Unit.file_major_reform_mode --
## optional, defaulting to `true` (Unit.ReformMode.FILE_MAJOR: a soldier keeps its own file
## assignment, so a casualty only shortens that file's rear) for a loadout entry that omits
## it. Also accepts `false` (ROW_MAJOR, the historical whole-block recompute) or the string
## `"auto"` (AUTO: resolves to file-major/row-major from the unit's own `disciplined` flag --
## see Unit.file_major_reform_mode's own doc comment). Every type keeps the FILE_MAJOR default
## today; no entry below overrides it.
##
## `subunit_structure` / `subunit_size` declare the subunit this type's doctrine organises it
## into (docs/subunit-structure-design.md). Read for FILE_GROUP layout by UnitFormation.frontage()
## and Battle._line_half_width; see Unit.subunit_structure for what each kind means and why the primitive
## is a headcount rather than a depth. The structure string is parsed by _parse_subunit_structure
## below; an entry omitting both keys declares nothing, which is what the Archers and Cavalry rows do
## deliberately. Values and their sources:
##   Spearmen -- "file_group", 16   (Asclepiodotus 2.1, 2.8: the lochos, sixteen men)
##   Infantry -- "lateral_halves"    (Polybius 6.24: the maniple's right and left centuries)
##   Cavalry  -- undeclared          (Phase 3 interim: structureless squadron block; drops
##                                    line-infantry file derivation and persistent file
##                                    identity without blocking on the future leader model)
##   Archers  -- undeclared          (the record does not support a number -- saying so is the
##                                    point rather than a gap; see the note's "pattern of
##                                    silences" section)
## Both Cavalry entries below carry the keys. That is load-bearing rather than duplication: this
## array is an ARMY ROSTER deployed entry by entry in a standalone battle, so a key set on only
## the first would apply to only one of its two cavalry regiments -- and _loadout_for_type()'s
## first-match lookup, which campaign armies go through, would hide the omission from any test
## going through it.
func _default_loadout() -> Array:
	return [
		{"name": "Spearmen", "anti_cav": true, "cav": false, "soldiers": 140, "atk": 11, "def": 8, "walk_mps": 1.1, "jog_mps": 1.8, "sprint_mps": 2.8, "accel_mps2": 1.0, "decel_mps2": 2.5, "back_fraction": 0.35, "weapon": LoadoutRegistry.WEAPON_SPEAR, "sidearm": LoadoutRegistry.WEAPON_SIDEARM, "shield": LoadoutRegistry.SHIELD_SCUTUM, "armor": LoadoutRegistry.ARMOR_LINOTHORAX, "mount": LoadoutRegistry.MOUNT_NONE, "training": 0.75, "formation": Unit.FORMATION_TIGHT, "walk_advance_default": true, "subunit_structure": "file_group", "subunit_size": 16},
		{"name": "Infantry", "anti_cav": false, "cav": false, "soldiers": 120, "atk": 13, "def": 6, "walk_mps": 1.3, "jog_mps": 2.5, "sprint_mps": 4.0, "accel_mps2": 1.5, "decel_mps2": 3.0, "back_fraction": 0.45, "weapon": LoadoutRegistry.WEAPON_GLADIUS, "sidearm": LoadoutRegistry.WEAPON_PILUM, "shield": LoadoutRegistry.SHIELD_SCUTUM, "armor": LoadoutRegistry.ARMOR_HAMATA, "mount": LoadoutRegistry.MOUNT_NONE, "training": 0.5, "formation": Unit.FORMATION_NORMAL, "subunit_structure": "lateral_halves", "fights_singly": true},
		{"name": "Archers", "anti_cav": false, "cav": false, "ranged": true, "soldiers": 90, "atk": 10, "def": 4, "walk_mps": 1.5, "jog_mps": 3.0, "sprint_mps": 4.5, "accel_mps2": 2.0, "decel_mps2": 3.5, "back_fraction": 0.55, "weapon": LoadoutRegistry.WEAPON_SIDEARM, "shield": LoadoutRegistry.SHIELD_NONE, "armor": LoadoutRegistry.ARMOR_TUNIC, "mount": LoadoutRegistry.MOUNT_NONE, "training": 0.3, "formation": Unit.FORMATION_LOOSE},
		{"name": "Cavalry", "anti_cav": false, "cav": true, "soldiers": 80, "atk": 16, "def": 5, "walk_mps": 1.7, "jog_mps": 3.5, "canter_mps": 6.0, "sprint_mps": 8.5, "accel_mps2": 2.0, "decel_mps2": 2.0, "back_fraction": 0.3, "weapon": LoadoutRegistry.WEAPON_SPATHA, "sidearm": LoadoutRegistry.WEAPON_LANCE, "shield": LoadoutRegistry.SHIELD_ROUND, "armor": LoadoutRegistry.ARMOR_SQUAMATA, "mount": LoadoutRegistry.MOUNT_WARHORSE, "training": 0.6, "formation": Unit.FORMATION_NORMAL, "file_pitch_m": 1.0, "rank_pitch_m": 3.0, "reform_before_move_default": false, "file_major_reform_default": false},
		{"name": "Cavalry", "anti_cav": false, "cav": true, "soldiers": 80, "atk": 16, "def": 5, "walk_mps": 1.7, "jog_mps": 3.5, "canter_mps": 6.0, "sprint_mps": 8.5, "accel_mps2": 2.0, "decel_mps2": 2.0, "back_fraction": 0.3, "weapon": LoadoutRegistry.WEAPON_SPATHA, "sidearm": LoadoutRegistry.WEAPON_LANCE, "shield": LoadoutRegistry.SHIELD_ROUND, "armor": LoadoutRegistry.ARMOR_SQUAMATA, "mount": LoadoutRegistry.MOUNT_WARHORSE, "training": 0.6, "formation": Unit.FORMATION_NORMAL, "file_pitch_m": 1.0, "rank_pitch_m": 3.0, "reform_before_move_default": false, "file_major_reform_default": false},
	]


## Parses a loadout/scenario "file_major_reform_default" (or scenario spec "file_major_reform")
## value into a Unit.ReformMode ordinal. Accepts a bool (true -> FILE_MAJOR, false -> ROW_MAJOR,
## matching the field's historical on/off shape) or the case-insensitive string "auto" (->
## AUTO); any other value falls back to FILE_MAJOR, matching bool(...)'s own historical
## default. A plain `Variant` parameter (not `bool`) so callers can pass either shape through
## unconverted -- see _spawn_scenario, which no longer force-casts the spec value to bool.
static func _parse_reform_mode(value) -> int:
	if typeof(value) == TYPE_STRING and String(value).to_lower() == "auto":
		return Unit.ReformMode.AUTO
	return Unit.ReformMode.FILE_MAJOR if bool(value) else Unit.ReformMode.ROW_MAJOR


## Every accepted `subunit_structure` spelling -> its Unit.SubunitStructure ordinal. A dictionary
## rather than a match chain so the accepted set is enumerable by a test, which is what keeps a
## later enum member from being addable in Unit.gd while silently unreachable from a loadout or
## a scenario spec.
const SUBUNIT_STRUCTURE_NAMES := {
	"none": Unit.SubunitStructure.NONE,
	"file_group": Unit.SubunitStructure.FILE_GROUP,
	"lateral_halves": Unit.SubunitStructure.LATERAL_HALVES,
	"group": Unit.SubunitStructure.GROUP,
}


## Parses a loadout/scenario "subunit_structure" value into a Unit.SubunitStructure ordinal.
## Accepts a case-insensitive name from SUBUNIT_STRUCTURE_NAMES; anything else (including a
## missing key, which reaches here as the "none" default the callers pass) resolves to NONE --
## the undeclared fallback, which is a valid declaration rather than an error state, so an
## unrecognised spelling degrades to "this type declares nothing" instead of aborting a spawn.
## Warns on an unrecognised non-empty string so a typo in a scenario spec is visible rather than
## silently reading as undeclared.
static func _parse_subunit_structure(value) -> int:
	var key := String(value).to_lower() if typeof(value) == TYPE_STRING else ""
	if SUBUNIT_STRUCTURE_NAMES.has(key):
		return SUBUNIT_STRUCTURE_NAMES[key]
	if key != "":
		push_warning("[battle] unknown subunit_structure '%s'; treating as undeclared." % value)
	return Unit.SubunitStructure.NONE


## Build one unit from a loadout dict `d` at `pos`, facing `facing`, on `team`, register it,
## and add it to the field. Shared by the default line spawn and the scenario spawn. Keys read
## here (these are DICT keys, not scenario-spec fields -- _spawn_scenario maps a spec's `count`
## onto `soldiers` before calling): `soldiers` sets max_soldiers, `morale` the starting morale
## (default 100), `formation` the starting density.
## Whether a unit on `team` should auto-advance onto a merely-detected, out-of-weapon-range
## enemy while it has no order -- the reactive close-the-distance fallback in Unit._think.
## Only the AI-driven enemy army does (team 1 in a normal battle), so battles still start on
## their own. Units the player commands directly -- team 0, or every team under all-teams
## control -- hold formation instead and wait for an explicit order (they read false). A
## player-DELEGATED team-0 group is AI-driven, but its UnitLeader issues an explicit attack
## order that closes the distance itself, so it never relies on this fallback; no special
## case is needed here. Deterministic: a pure function of `team` and all_teams_control, both
## fixed for the whole battle, so a replayed/rewound unit recomputes the same value.
func _unit_auto_advances_on_detect(team: int) -> bool:
	return team != 0 and not all_teams_control


## Where the AI commanders (general, subcommanders, unit leaders) receive the order-outcome
## reports their units send upward -- those of every unit the player is not commanding
## directly (team 1, and any player-delegated group). Read by the decision pipeline; the
## player's own units' reports go to the HUD instead.
var ai_report_inbox := CommandReportInbox.new()


## Whether the player issues `u`'s orders directly: a team-0 unit not delegated to an AI
## subcommander group, or any unit under all-teams control. Everything else takes its
## orders from an AI commander.
func is_player_commanded(u: Unit) -> bool:
	if u.is_delegated():
		return false
	return u.team == 0 or all_teams_control


## A unit amended or refused a move order. Deterministic routing, a pure function of the
## unit's team, delegation and all_teams_control: the player hears it as a HUD toast, an AI
## commander in its inbox. Never recorded -- a replay re-derives it from the same sim state.
## Where orders travel, so does this: the unit sends a rider with it (WordToGeneral), who carries the
## words themselves to the player, whatever becomes of the unit meanwhile. A delegated unit answers to a
## subcommander, who is with it.
func _on_unit_order_outcome(report: OrderOutcomeReport) -> void:
	if _dispatch == null or report.unit.is_delegated():
		_tell_order_outcome(report)
	elif is_player_commanded(report.unit):
		_send_word(report.unit, report.words())
	else:
		_word.send(report.unit.team, report.unit,
				{"report": [report.requested, report.granted, report.reason]})


## Give `report` to whoever commands the unit, as he hears it.
func _tell_order_outcome(report: OrderOutcomeReport) -> void:
	if is_player_commanded(report.unit):
		_hear(report.unit.uid, report.unit.unit_name, report.words())
		return
	ai_report_inbox.receive(report)


## The player hears `what` from unit `uid`, called `who`.
func _hear(uid: int, who: String, what: String) -> void:
	if _hud != null:
		_hud.hear(uid, who, what)


## `unit` sends the player a rider who says `what` for it.
func _send_word(unit: Unit, what: String) -> void:
	_word.send(unit.team, unit, {"say": what, "who": unit.unit_name})


## Tell the player that `unit` does not do the drill he orders, and why (`text`), when he commands it.
## Called where the refusal is decided: Unit.drill_refused (through _on_drill_refused), and
## enqueue_file_double's own refusal. A B order refused there is never queued, so it is not
## recorded and replay playback does not say it. A wheel, a countermarch or a combo step is recorded
## and refused by the unit as playback applies it (_apply_order_cmd), so playback says that refusal
## again. This is meant: playback says what the units did, and a refused B never reached one.
func _say_drill_refusal(text: String, unit: Unit) -> void:
	if is_player_commanded(unit):
		_hear(unit.uid, unit.unit_name, text)


## `unit` itself refused a drill as the order reached it: where orders travel, its rider says so.
func _on_drill_refused(text: String, unit: Unit) -> void:
	if _dispatch != null and is_player_commanded(unit):
		_send_word(unit, text)
	else:
		_say_drill_refusal(text, unit)


func _spawn_unit(d: Dictionary, team: int, facing: Vector2, pos: Vector2, unit_label: String) -> Unit:
	var u := UnitRef.new()
	u.uid = _next_uid
	_next_uid += 1
	_by_uid[u.uid] = u
	u.unit_name = unit_label
	u.team = team
	u.auto_advance_on_detect = _unit_auto_advances_on_detect(team)
	u.is_general = d.get("is_general", false)
	u.anti_cavalry = d["anti_cav"]
	u.is_cavalry = d["cav"]
	u.is_ranged = d.get("ranged", false)
	# Fog-of-war sight, from this battle's scale and the type flags just set above.
	u.sight_range = sight_scale * u.sight_multiplier()
	u.max_soldiers = d["soldiers"]
	u.attack = d["atk"]
	u.defense = d["def"]
	# Per-type formation pitch: real-world metres between files and between ranks ->
	# world units. Foot troops default to the synaspismos floor on both axes; cavalry
	# rows carry a wider file pitch and a much deeper rank pitch (a warhorse stands
	# ~0.7 m wide but ~3 m of ground nose-to-tail).
	u.file_pitch = float(d.get("file_pitch_m", 0.45)) * WORLD_UNITS_PER_METER
	u.rank_pitch = float(d.get("rank_pitch_m", 0.45)) * WORLD_UNITS_PER_METER
	# Real-world m/s -> world units, times the global movement multiplier.
	u.walk_speed = d["walk_mps"] * WORLD_UNITS_PER_METER * SPEED_SCALE
	u.jog_speed = d["jog_mps"] * WORLD_UNITS_PER_METER * SPEED_SCALE
	u.move_speed = d["sprint_mps"] * WORLD_UNITS_PER_METER * SPEED_SCALE
	# A horse's canter (Unit.canter_speed); a type without one (foot) keeps 0: no canter.
	u.canter_speed = float(d.get("canter_mps", 0.0)) * WORLD_UNITS_PER_METER * SPEED_SCALE
	u.accel = d["accel_mps2"] * WORLD_UNITS_PER_METER * SPEED_SCALE
	u.decel = d["decel_mps2"] * WORLD_UNITS_PER_METER * SPEED_SCALE
	# Per-type backward-walk speed, as a fraction of this type's own jog_speed (see
	# Unit.back_speed_fraction). A dict without a "back_fraction" key (a bare test unit)
	# keeps the Unit.gd default (0.5), matching pre-loadout behavior.
	if d.has("back_fraction"):
		u.back_speed_fraction = d["back_fraction"]
	# Per-type stamina flow per gait (see Unit.stamina_rest_regen_per_s and siblings):
	# stamina points per second, so no world-unit conversion. Optional; an entry that
	# omits a key keeps the Unit.gd default for it (the combat model's posture table).
	for key in ["stamina_rest_regen_per_s", "stamina_walk_regen_per_s",
			"stamina_jog_drain_per_s", "stamina_sprint_drain_per_s"]:
		if d.has(key):
			u.set(key, float(d[key]))
	# Loadout types: interned LoadoutRegistry ids. The weapon type is the single
	# source of truth for melee reach — its reach_m (metres) -> world units becomes
	# the unit's attack_range, the same scalar combat read before the registry
	# existed, so outcomes are unchanged. A dict without loadout keys (a bare test
	# unit) keeps the Unit defaults (gladius + scutum, the 26-unit baseline reach).
	if d.has("weapon"):
		u.weapon_type_id = d["weapon"]
		var weapon_type: Weapon = LoadoutRegistry.weapon(u.weapon_type_id)
		if weapon_type != null:
			# reach_wu is reach_m * WORLD_UNITS_PER_METER, converted once when the
			# registry built the type -- the same float, from the same operands, so
			# spawn reach is bit-identical to the pre-registry literal. Reading it here
			# rather than re-converting keeps one source of truth with equip_weapon,
			# which sets the same field on a mid-battle switch.
			u.attack_range = weapon_type.reach_wu
	# The deployed weapon, pinned for the unit's life: a phase-4 switch moves
	# weapon_type_id but never this, so SpawnFingerprint keeps hashing a stable value and
	# the switch toggle keeps somewhere to return to. Read from the live field rather than
	# the dict so a bare test unit (no "weapon" key) pins Unit's own default instead of 0.
	u.spawn_weapon_type_id = u.weapon_type_id
	# The second weapon these soldiers carry, if any (docs/soldier-loadout-design.md phase
	# 4). Infantry carry a pilum beside the gladius they deploy holding, cavalry carry a
	# lance sidearm beside their spatha, and spearmen carry a secondary sidearm blade beside
	# their spear; a row without the key keeps Unit's 0 default, which equip_weapon refuses
	# -- so those units have no switch available.
	if d.has("sidearm"):
		u.sidearm_type_id = d["sidearm"]
	if d.has("shield"):
		u.shield_type_id = d["shield"]
	# Armor and mount types: unit-level interned ids (combat_profile() resolves the
	# armour scalar and contact mass through them). A dict without the keys (a bare
	# test unit) keeps the Unit defaults (mail on foot), matching the weapon/shield
	# fallback above.
	if d.has("armor"):
		u.armor_type_id = d["armor"]
	if d.has("mount"):
		u.mount_type_id = d["mount"]
	# Missile profile: a LoadoutRegistry missile id naming the ranged stats this unit shoots
	# with (range, cadence, damage factor, accuracy falloff, launch angle -- Unit.equip_missile,
	# which also widens detection to the range). A dict without the key keeps the Unit
	# defaults, which are the bow profile's own numbers, so every roster row and bare test
	# unit shoots exactly as it did before profiles existed. An unknown id warns and keeps
	# those defaults rather than aborting the spawn, like an unrecognised subunit_structure.
	if d.has("missile") and not u.equip_missile(int(d["missile"])):
		push_warning("[battle] unknown missile profile id %s; keeping the default profile." % str(d["missile"]))
	u.training = d.get("training", 0.0)
	u.disciplined = d.get("disciplined", true)
	# Per-type starting values for the player-togglable settings; a loadout entry
	# that omits a key keeps that setting's own default (walk_advance off, reform_before_move
	# on, file_major_reform_mode FILE_MAJOR) -- see _default_loadout's own doc comment for
	# which types override them and why.
	u.walk_advance = bool(d.get("walk_advance_default", false))
	u.reform_before_move = bool(d.get("reform_before_move_default", true))
	u.file_major_reform_mode = _parse_reform_mode(d.get("file_major_reform_default", true))
	# Declared subunit structure, threaded exactly like the three settings above and read for
	# FILE_GROUP layout by UnitFormation.frontage() and Battle._line_half_width -- see Unit.subunit_structure and _default_loadout's own doc comment.
	# A dict without the keys (a bare test unit, or the deliberately-undeclared Archers row)
	# keeps the Unit defaults, NONE and 0.
	u.subunit_structure = _parse_subunit_structure(d.get("subunit_structure", "none"))
	u.subunit_size = int(d.get("subunit_size", 0))
	# NONE and LATERAL_HALVES carry no headcount, so pin the size to 0 rather than trusting every
	# caller to omit it. An unrecognised spelling falls back to NONE while leaving whatever size
	# accompanied it, which is the reachable way to land a pairing Unit.subunit_size's own doc
	# comment says cannot occur.
	if u.subunit_structure == Unit.SubunitStructure.NONE \
			or u.subunit_structure == Unit.SubunitStructure.LATERAL_HALVES:
		u.subunit_size = 0
	# Cavalry respond faster — more mobile and battle-conditioned.
	if d["cav"]:
		u.order_response_delay = 0.3
	# Optional drill snappiness override (seconds): how long the regiment holds between a
	# drill command and the men starting the evolution (see Unit.atomic_response_delay).
	# Lets a loadout or scenario give an elite regiment a bonus (lower) or a raw levy a
	# malus (higher); a dict without the key keeps the Unit default.
	if d.has("atomic_response_s"):
		u.atomic_response_delay = float(d["atomic_response_s"])
	# Whether its men can fight each for himself, out of the line (GoesIn).
	u.fights_singly = bool(d.get("fights_singly", false))
	# Relational formation keeping (SoldierKeeping), and the path its guide walks.
	u.relational_keeping = bool(d.get("relational_keeping", true))
	if d.has("guide_path"):
		u.guide_path = PackedVector2Array(d["guide_path"])
	u.guide_wheels = bool(d.get("guide_wheels", true))
	u.facing = facing
	u.position = pos
	u.field_bounds = field   # so a skirmisher kites without backing off the map
	u.retreat_bounds = field_with_margin   # a router may flee this far before it escapes
	u.order_outcome_reported.connect(_on_unit_order_outcome)
	u.drill_refused.connect(_on_drill_refused.bind(u))
	_units.add_child(u)
	# Set after add_child() so _ready() has already established the type's base
	# separation_radius for set_formation() to scale from, and set soldiers from
	# max_soldiers. A scenario's optional morale override lands here too.
	u.set_formation(d.get("formation", Unit.FORMATION_NORMAL))
	if d.has("morale"):
		u.morale = float(d["morale"])
	if d.has("waded"):
		ColdWater.has_waded(u, d["waded"])
	if d.has("ammo"):
		u.missile_ammo = int(d["ammo"])
	if d.has("missile_range"):
		u.missile_range = float(d["missile_range"])
		u.detection_range = maxf(u.detection_range, u.missile_range)
		u.skirmish_kite_distance = u.missile_range * Unit.SKIRMISH_KITE_FRACTION
	if d.has("missile_launch_angle"):
		u.missile_launch_angle = float(d["missile_launch_angle"])
	if d.has("under_fire_morale_floor"):
		u.under_fire_morale_floor = float(d["under_fire_morale_floor"])
	for reading in FLIGHT_READINGS:   # how its men run when it breaks
		if d.has(reading):
			u.set(reading, int(d[reading]))
	if d.has("frontage_override"):
		u.frontage_override = int(d["frontage_override"])
	# Apply a starting state if specified (ROUTING for demo recovery scenarios, etc).
	if d.has("starting_state"):
		_apply_starting_state(u, int(d["starting_state"]))
	return u


## Spawn a custom demo matchup from a scenario list (see demos/README.md, "Scenario
## staging"). Each spec: {team, type, x, y, facing?, count?, morale?, formation?}; x/y is
## the block's centre unless the spec sets front_on_line, which puts its front rank there
## instead (see _dress_front_on_line). Tooling
## only — reached solely when DemoInputRecorder sets `scenario` before the battle enters the
## tree; a normal battle leaves `scenario` empty and never calls this. `type` names one of
## the default-loadout entries (Spearmen / Infantry / Archers / Cavalry).
func _spawn_scenario(specs: Array) -> void:
	var loadout := _default_loadout()
	var count_by_type: Dictionary = {}   # per-type running index, so labels read "Cavalry 1", not "Cavalry 2"
	for spec in specs:
		if typeof(spec) != TYPE_DICTIONARY:
			continue
		var base: Dictionary = _loadout_for_type(loadout, str(spec.get("type", "Infantry")))
		if base.is_empty():
			push_warning("[battle] scenario unit has unknown type '%s'; skipping." % spec.get("type", ""))
			continue
		# Copy the base stats, then layer the spec's optional overrides on top.
		var d: Dictionary = base.duplicate()
		if spec.has("count"):
			d["soldiers"] = int(spec["count"])
		if spec.has("morale"):
			d["morale"] = float(spec["morale"])
		if spec.has("waded"):   # a cold river its men came through before the battle (ColdWater)
			d["waded"] = spec["waded"]
		if spec.has("formation"):
			d["formation"] = int(spec["formation"])
		if spec.has("missile"):
			d["missile"] = int(spec["missile"])
		if spec.has("ammo"):
			d["ammo"] = int(spec["ammo"])
		if spec.has("missile_range"):
			d["missile_range"] = float(spec["missile_range"])
		if spec.has("missile_launch_angle"):
			d["missile_launch_angle"] = float(spec["missile_launch_angle"])
		if spec.has("under_fire_morale_floor"):
			d["under_fire_morale_floor"] = float(spec["under_fire_morale_floor"])
		for reading in FLIGHT_READINGS:
			if spec.has(reading):
				d[reading] = int(spec[reading])
		if spec.has("starting_state"):
			d["starting_state"] = int(spec["starting_state"])
		if spec.has("disciplined"):
			d["disciplined"] = bool(spec["disciplined"])
		if spec.has("atomic_response_s"):
			d["atomic_response_s"] = float(spec["atomic_response_s"])
		if spec.has("training"):
			# Skill, normally a per-type constant. A scenario isolating a
			# skill-dependent mechanic needs two otherwise-identical units that
			# differ only here; contrasting two different TYPES instead would vary
			# attack, defence, weapon and armour at the same time.
			d["training"] = float(spec["training"])
		# Per-unit overrides for the type-defaulted settings (Battle._default_loadout's own
		# "walk_advance_default"/"reform_before_move_default"/"file_major_reform_default"
		# keys) -- a demo/test scenario that specifically needs a NON-default value on one
		# spawned unit (e.g. to isolate a different mechanic than the type's own default is
		# about) can request it here, same shape as "disciplined" above.
		if spec.has("walk_advance"):
			d["walk_advance_default"] = bool(spec["walk_advance"])
		if spec.has("reform_before_move"):
			d["reform_before_move_default"] = bool(spec["reform_before_move"])
		if spec.has("file_major_reform"):
			# Passed through RAW (not force-cast to bool): _parse_reform_mode accepts either a
			# bool (true/false -> FILE_MAJOR/ROW_MAJOR) or the string "auto" (-> AUTO), and a
			# bool cast here would turn "auto" into `true` before it ever reached that parse.
			d["file_major_reform_default"] = spec["file_major_reform"]
		# Per-unit subunit-structure override. Two independent keys rather than one, because a
		# roster override can legitimately change the SIZE while keeping the kind (a Spartan
		# enomotia and a Macedonian file are both file_group at different headcounts) -- so a
		# spec setting only "subunit_size" keeps the type's declared kind. Passed through RAW
		# for the same reason "file_major_reform" is: _parse_subunit_structure reads a string,
		# and a cast here would flatten it before that parse ever saw it.
		if spec.has("subunit_structure"):
			d["subunit_structure"] = spec["subunit_structure"]
		if spec.has("fights_singly"):
			d["fights_singly"] = bool(spec["fights_singly"])
		if spec.has("subunit_size"):
			d["subunit_size"] = int(spec["subunit_size"])
		if spec.has("frontage_override"):
			d["frontage_override"] = int(spec["frontage_override"])
		elif spec.has("frontage"):
			d["frontage_override"] = int(spec["frontage"])
		if spec.has("relational_keeping"):
			d["relational_keeping"] = bool(spec["relational_keeping"])
		if spec.has("guide_wheels"):
			d["guide_wheels"] = bool(spec["guide_wheels"])
		if spec.has("guide_path"):
			var points := PackedVector2Array()
			for p in spec["guide_path"]:
				points.push_back(Vector2(float(p[0]), float(p[1])))
			d["guide_path"] = points
		var team := int(spec.get("team", 0))
		var pos := Vector2(float(spec.get("x", field.get_center().x)), float(spec.get("y", field.get_center().y)))
		# Default facing: toward the enemy half (team 0 faces down, team 1 up), matching the
		# line spawn, unless the spec pins an explicit non-degenerate facing vector [x, y].
		var facing := Vector2.DOWN if team == 0 else Vector2.UP
		if spec.has("facing"):
			var f: Array = spec["facing"]
			if f.size() >= 2 and Vector2(float(f[0]), float(f[1])).length_squared() > 0.00000001:
				facing = Vector2(float(f[0]), float(f[1])).normalized()
			else:
				push_warning("[battle] scenario 'facing' must be a non-zero [x, y]; using the team default.")
		var type_name: String = str(d["name"])
		count_by_type[type_name] = int(count_by_type.get(type_name, 0)) + 1
		var u: Unit = _spawn_unit(d, team, facing, pos, "%s %d" % [type_name, count_by_type[type_name]])
		# A spec lined up on a spawn line (a custom matchup's roster) dresses its front rank
		# on that line like the default line does; any other spec's x/y is the block's centre.
		if bool(spec.get("front_on_line", false)):
			_dress_front_on_line(u)
		u.line_index = int(spec.get("line", u.line_index))


## First default-loadout entry whose "name" matches `type_name` (case-sensitive), or an empty
## dict if none. Lets a scenario spec name a unit type without duplicating its stat block.
func _loadout_for_type(loadout: Array, type_name: String) -> Dictionary:
	for d in loadout:
		if str(d["name"]) == type_name:
			return d
	return {}


## True while no caller has staged a faction identity -- i.e. `team_factions` still holds the
## Faction.NONE pair it is declared with. A prebattle matchup's own faction choice is only
## stamped over an untouched default, so a demo/test that assigned team_factions before the
## node entered the tree keeps whatever it staged.
func _team_factions_are_default() -> bool:
	for team_faction in team_factions:
		if int(team_faction) != FactionRef.NONE:
			return false
	return true


## Builds a `scenario` spec array (see _spawn_scenario) for a custom battle configured via
## PrebattleScreen: each team's roster (a list of Faction.FACTION_ROSTERS historical names,
## e.g. "Spartan Hoplites") resolves through Faction.get_unit_type() to its real spawnable
## loadout type, then lines up along that team's own spawn line using the same half-width-based
## spacing _spawn_line uses -- generalized here since a custom roster isn't a fixed-composition
## cycle. A roster name Faction doesn't recognize (get_unit_type returns "") is skipped with a
## warning rather than spawning something with no known stats.
func _custom_matchup_scenario(team_0_names: Array, team_1_names: Array) -> Array:
	var specs: Array = []
	for team in [0, 1]:
		var names: Array = team_0_names if team == 0 else team_1_names
		var facing := Vector2.DOWN if team == 0 else Vector2.UP
		var y: float = float(spawn_line_ys[team])
		var army: Array = _matchup_army(names)
		var half_widths: Array[float] = []
		half_widths.assign(army.map(_line_half_width))
		var xs: Array[float] = _line_x_offsets(half_widths, field.size.x)
		var start_x: float = field.position.x + _line_start_x(half_widths, xs, field.size.x)
		for i in range(army.size()):
			var at := Vector2(start_x + xs[i], y)
			var spec: Dictionary = {
				"team": team,
				"type": str(army[i]["name"]),
				"facing": [facing.x, facing.y],
				"front_on_line": true,
			}
			if not _places[team].is_empty():
				at = _place_on_field(_places[team][i], facing, y)
				spec["line"] = _places[team][i]["line"]
			spec["x"] = at.x
			spec["y"] = at.y
			# The roster name's own subunit override goes on top. The spec names the loadout TYPE,
			# and a many-to-one roster mapping throws the roster name away.
			spec.merge(army[i]["roster_override"], true)
			specs.append(spec)
	return specs


## The loadout entries of a custom matchup's roster, each with its roster name's own subunit
## override applied, and kept under "roster_override" (Faction.ROSTER_SUBUNIT_OVERRIDES).
func _matchup_army(names: Array) -> Array:
	var loadout := _default_loadout()
	var army: Array = []
	for roster_name in names:
		var d: Dictionary = _loadout_for_type(loadout, FactionRef.get_unit_type(str(roster_name)))
		if d.is_empty():
			push_warning("[battle] custom matchup roster entry '%s' has no known unit type; skipping." % roster_name)
			continue
		var override: Dictionary = FactionRef.get_subunit_override(str(roster_name))
		army.append(d.merged(override, true).merged({"roster_override": override}))
	return army


## Apply a starting state to a unit (ROUTING for demos/tests). For demo tooling only;
## a normal battle never calls this. ROUTING starts the disengagement/rally sequence.
func _apply_starting_state(u: Unit, starting_state: int) -> void:
	match starting_state:
		Unit.State.ROUTING:
			u._rout()
		Unit.State.DEAD:
			# Unlike the real death path (Unit._remove_from_play), this leaves the unit
			# in place (not freed) so a demo can show an already-dead body on the field --
			# but it still shouldn't count as a fightable unit, so leave the "units" group
			# same as a real death does.
			u.state = Unit.State.DEAD
			u.remove_from_group("units")
		_:
			# Match _spawn_scenario's unknown-'type' handling: warn loudly instead of a
			# silent no-op, so a typo'd enum value (e.g. IDLE's 0 meant as ROUTING's 3)
			# surfaces immediately instead of shipping a demo that doesn't show what it claims.
			push_warning("[battle] scenario 'starting_state' %d is not ROUTING or DEAD; leaving the unit IDLE." % starting_state)


# --- Derived replay state snapshots ----------------------------------------
# See ReplaySnapshotCache.gd for the cache's own density/eviction contract and
# Unit.to_snapshot_dict/apply_snapshot_dict for what a per-unit entry carries. Battle owns
# the actual capture/restore because a snapshot is a whole-battle moment (the tick counter,
# Replay's RNG stream position and order-read cursor, and every live unit), not something
# any single Unit can serialize on its own.

## Every live unit ("units" + "routers" -- a unit that has died and left play is in
## neither, so it's correctly excluded, matching how a rewind to before its death
## should look) plus the whole-battle bookkeeping (tick, RNG stream position, the next
## fresh uid, in-flight projectiles in ProjectileField, and the pace the battle is fought at (SimClock) -- a
## global of the engine with no per-unit trace, so it has to ride in the snapshot itself rather
## than being derivable from anything captured above) needed to resume simulating from this
## exact moment. Opaque to callers other than restore_snapshot; never written to the canonical
## .replay file.
## The units are saved in tree order, which restore_snapshot respawns them in: the units act in
## that order each tick (each unit's own tick, and every walk of a group), so a restore that put
## a routed unit after the rest would have its men strike before or after a foe turned, and the
## replay would part from the run it rewinds.
func capture_snapshot() -> Dictionary:
	var live: Array[Node] = []
	for group in ["units", "routers"]:
		for node in get_tree().get_nodes_in_group(group):
			if node is UnitRef:
				live.append(node)
	live.sort_custom(func(a: Node, b: Node) -> bool: return b.is_greater_than(a))
	var units: Array = []
	for u in live:
		units.append((u as UnitRef).to_snapshot_dict())
	var snap: Dictionary = {
		"tick": _tick,
		"given_tick": _given_tick,
		"rng_state": Replay.rng.state,
		"next_uid": _next_uid,
		"units": units,
		"time_scale": SimClock.pace(),
		"fog_contacts": _fog_contacts.duplicate(true),
		"others_contacts": _others_contacts.duplicate(true),
		"fog_seen": _fog_seen.duplicate(true),
		"fog_active": _fog_active,
		"recorded_fog_of_war": _recorded_fog_of_war,
		"fog_explored": _fog_explored.duplicate(),
		"fog_explored_remaining": _fog_explored_remaining,
		"standing_instructions": _standing_instructions.to_snapshot_dict(),
		"wings_sent": _wings_sent.wings.duplicate(true),
		"in_reserve": _in_reserve.told.duplicate(true),
		"own_general": _own_general.to_snapshot_dict(),
		"signal_orders": _signal_orders.held.duplicate(true),
		"calls_for_help": _calls.map(func(c: CallsForHelp) -> Dictionary: return c.to_snapshot_dict()),
	}
	if ProjectileField.active != null:
		snap["projectile_field"] = ProjectileField.active.to_snapshot_dict()
	if _dispatch != null:
		snap["orders_on_the_way"] = _dispatch.to_snapshot_dict()
		snap["held_directives"] = _held_directives.to_snapshot_dict()
		snap["officers_view"] = _officers_view.to_snapshot_dict()
		snap["word_to_general"] = _word.to_snapshot_dict()
		snap["news_of_fall"] = _news_of_fall.to_snapshot_dict()
	return snap


## Rebuilds the battle to exactly the moment `snap` was captured at: frees every current
## unit and respawns fresh ones from the snapshot's per-unit data, rather than mutating a
## live, already-ticking unit in place. A fresh node naturally starts every per-tick /
## frame-keyed cache (spatial hash, engaged-soldier selection, ...) at its normal "just
## spawned" default, self-healing on the first tick exactly like an ordinary spawn already
## does -- see .claude/memories/sparta.md's frame-keyed-cache hazards this sidesteps.
## Restores the tick counter, the RNG stream position (so subsequent combat rolls draw
## exactly where the original run would have), Replay's own order-read cursor, the
## pace the battle was fought at (SimClock; the speed it is watched at stays as it is), and any
## active projectiles in ProjectileField.
func restore_snapshot(snap: Dictionary) -> void:
	for group in ["units", "routers"]:
		for node in get_tree().get_nodes_in_group(group):
			var u := node as UnitRef
			if u != null:
				# Immediate group removal, not just queue_free(): queue_free() defers to end
				# of frame, so a get_nodes_in_group() call later THIS frame (the respawn loop
				# right below, or anything the current physics frame still has to run) would
				# otherwise see both the outgoing and incoming units at once.
				u.remove_from_group("units")
				u.remove_from_group("routers")
				# Nor may an outgoing unit act once more: where the units still have their own
				# tick to run this frame, its men's blows would draw from the restored RNG stream.
				u.set_physics_process(false)
				u.queue_free()

	var by_uid: Dictionary = {}
	for ud in snap["units"]:
		var u := _spawn_from_snapshot(ud)
		by_uid[u.uid] = u
	_by_uid = by_uid
	_next_uid = int(snap.get("next_uid", _next_uid))

	# Second pass: resolve the uid-based references every unit dict carried instead of a
	# live Unit ref -- see Unit.to_snapshot_dict()'s doc.
	for ud in snap["units"]:
		var u: Unit = by_uid.get(int(ud["uid"]))
		if u == null:
			continue
		u.target_enemy = by_uid.get(int(ud.get("target_enemy_uid", -1)))
		u.support_target = by_uid.get(int(ud.get("support_target_uid", -1)))
		u._engage_turn_enemy = by_uid.get(int(ud.get("engage_turn_enemy_uid", -1)))
		_resolve_unit_order_friendly_targets(u, by_uid)

	_tick = int(snap["tick"])
	_given_tick = int(snap.get("given_tick", -1))
	# The battle tick the units run next (Battle._physics_process brings _tick to it before they
	# act): a restore between the soldier tick and the units' own ticks would otherwise have them
	# save their fighting men (SoldierFightingMen.remember) under the tick before the seek.
	SoldierFlight.tick = _tick + 1
	Replay.rng.state = int(snap["rng_state"])
	Replay.rewind_cursor_to_tick(_tick)
	# rewind_cursor_to_tick only repositions the read cursor for changes still ahead of
	# `_tick`; a slow-motion change made before the snapshot was captured has no per-unit
	# trace to fall back on, so the value has to come from the snapshot itself.
	SimClock.fight_at(float(snap.get("time_scale", 1.0)))
	_keep_recorded_pace()
	_recorded_fog_of_war = bool(snap.get("recorded_fog_of_war", snap.get("fog_active", false)))
	_fog_contacts = (snap.get("fog_contacts", {}) as Dictionary).duplicate(true)
	_others_contacts = (snap.get("others_contacts", {}) as Dictionary).duplicate(true)
	_fog_seen = (snap.get("fog_seen", {}) as Dictionary).duplicate(true)
	# Reports name units by reference, and every unit above was freed and respawned; a
	# restored battle starts with none, as a fresh one does.
	ai_report_inbox = CommandReportInbox.new()
	# A restore happens outside normal physics processing (a rewind/replay action), so
	# there is no meaningful "current physics frame" for the restored _fog_seen to already
	# match -- force a fresh scan on the first ask afterward rather than risk reading a
	# value _tick_fog computed for a since-passed frame.
	_fog_seen_frame = -1
	# ai_team_perceives' own cache is keyed by the physics frame, which a restore does not
	# advance -- a restore run inside a frame whose cache is already filled would otherwise
	# reuse the stale, pre-restore UID set against the freshly restored positions/states
	# (UIDs themselves survive the restore, so a stale entry doesn't even fail an existence
	# check -- it just answers wrong). Clear both fields so the first ask after any restore
	# always recomputes.
	_ai_perceives_cache = {}
	_ai_perceives_cache_frame = -1
	_fog_active = bool(snap.get("fog_active", false))
	# A snapshot captured before this feature existed carries no "fog_explored" key --
	# fall back to an all-unexplored grid of the current size rather than an empty array,
	# so FogOverlay's bounds checks (idx < _explored.size()) don't just read every cell
	# as explored by falling through the size guard.
	var restored_explored: PackedByteArray = (snap.get("fog_explored", PackedByteArray()) as PackedByteArray).duplicate()
	# Reconcile against THIS battle's own grid dims rather than trusting the snapshot's
	# size blindly: a mismatch (missing key above, or any future caller handing a
	# snapshot captured against a different fog_cell/field) would otherwise leave
	# _fog_explored sized wrong for _tick_explored's writes, which index by the live
	# _fog_grid_w/_fog_grid_h and have no resize path of their own.
	if restored_explored.size() == _fog_grid_w * _fog_grid_h:
		_fog_explored = restored_explored
		_fog_explored_remaining = int(snap.get("fog_explored_remaining", _fog_grid_w * _fog_grid_h))
	else:
		_fog_explored = PackedByteArray()
		_fog_explored.resize(_fog_grid_w * _fog_grid_h)
		_fog_explored_remaining = _fog_grid_w * _fog_grid_h
	_reapply_fog_after_restore()
	if snap.has("standing_instructions"):
		_standing_instructions.apply_snapshot_dict(snap["standing_instructions"])
	_wings_sent.wings = snap.get("wings_sent", []).duplicate(true)
	_in_reserve.told = snap.get("in_reserve", {}).duplicate(true)
	_own_general.apply_snapshot_dict(snap.get("own_general", {}))
	_signal_orders.held = snap.get("signal_orders", {}).duplicate(true)
	for team in snap.get("calls_for_help", []).size():
		_calls[team].apply_snapshot_dict(snap["calls_for_help"][team])
	if _dispatch != null and snap.has("orders_on_the_way"):
		_dispatch.apply_snapshot_dict(snap["orders_on_the_way"])
		_held_directives.apply_snapshot_dict(snap["held_directives"])
		_officers_view.apply_snapshot_dict(snap["officers_view"])
		_word.apply_snapshot_dict(snap["word_to_general"])
		_news_of_fall.apply_snapshot_dict(snap["news_of_fall"])
	if _hud != null and _hud.has_method("_sync_fog_label"):
		_hud._sync_fog_label()
		_hud._sync_setting_toggles()

	if ProjectileField.active != null:
		if snap.has("projectile_field"):
			ProjectileField.active.apply_snapshot_dict(snap["projectile_field"])
		else:
			ProjectileField.active.clear()

	# A completed replay has _ended set and the tree paused behind the end overlay
	# (_check_victory runs during PLAYBACK too), and both _physics_process and
	# _on_soldier_tick early-return in that state -- so without this, rewinding a
	# finished battle restores the units and then freezes forever. The snapshot was
	# captured mid-battle, where neither held.
	if _ended:
		_ended = false
		if _hud != null:
			_hud.hide_end()


## Re-links friendly_target on each restored order from its captured friendly_target_uid.
func _resolve_unit_order_friendly_targets(u: Unit, by_uid: Dictionary) -> void:
	for o in u.orders:
		_resolve_order_friendly_target_tree(o, by_uid)


func _resolve_order_friendly_target_tree(order: Order, by_uid: Dictionary) -> void:
	if order.friendly_target_uid >= 0:
		order.friendly_target = by_uid.get(order.friendly_target_uid)
	for child in order.children:
		_resolve_order_friendly_target_tree(child, by_uid)


## Reapplies fog visibility to newly respawned units and refreshes the ghost layer
## immediately after restoring a snapshot, preventing units from flashing visible.
func _reapply_fog_after_restore() -> void:
	var on: bool = is_fog_active()
	if not on:
		_fog_active = false
		_fog_seen = {}
		for u in _fog_units_in_play():
			u.visible = true
		if _fog_ghosts != null:
			_fog_ghosts.clear()
		if _fog_overlay != null:
			_fog_overlay.clear()
		return
	_fog_active = true
	var units: Array = _fog_units_in_play()
	for u in units:
		u.visible = u.team == fog_team or _fog_seen.has(u.uid)
	if _fog_ghosts != null:
		_fog_ghosts.update(_fog_contacts, _fog_seen, _tick)
	if _fog_overlay != null:
		# The restored tick's currently-visible set is recomputed for display, exactly
		# like the ghost layer redraw above. _mark_seen_enemy_cells_visible can still
		# write newly-explored bits into _fog_explored here (normally restored verbatim
		# from the snapshot just above): it is idempotent against an already-explored
		# cell, and deterministically reproduces whatever the live tick that produced
		# the snapshot would have written, so it never diverges from a live run.
		var visible_now: Dictionary = PerceptionRef.visible_cells(
				_fog_observers(), field, fog_cell, _fog_grid_w, _fog_grid_h, terrain, _sight_path_field)
		_mark_seen_enemy_cells_visible(visible_now, units)
		_fog_overlay.update(_fog_explored, visible_now)


## Builds one Unit from a captured per-unit dict, mirroring _spawn_unit's own two-phase
## field application: the spawn-time identity fields are set before add_child() so
## Unit._ready() (which derives separation_radius etc. from them) sees the right values,
## then apply_snapshot_dict() overwrites everything -- including what _ready() just set --
## with the exact recorded runtime state.
func _spawn_from_snapshot(ud: Dictionary) -> Unit:
	var u := UnitRef.new()
	u.uid = int(ud["uid"])
	u.team = int(ud["team"])
	# Recompute (not snapshotted) -- a pure function of team + all_teams_control, both fixed
	# for the battle, so a rewound or rearguard-cloned unit gets the same reactive-advance
	# behaviour its live spawn had.
	u.auto_advance_on_detect = _unit_auto_advances_on_detect(u.team)
	u.is_cavalry = bool(ud["is_cavalry"])
	u.facing = ud["facing"]
	u.position = ud["position"]
	u.order_outcome_reported.connect(_on_unit_order_outcome)
	u.drill_refused.connect(_on_drill_refused.bind(u))
	_units.add_child(u)
	u.apply_snapshot_dict(ud)
	if int(ud["state"]) == UnitRef.State.ROUTING:
		u.remove_from_group("units")
		u.add_to_group("routers")
	return u


## Per-soldier body array keys to_snapshot_dict() carries -- shared between
## _spawn_rearguard_detachment (which truncates each to the rearguard's own headcount) and
## anywhere else that needs the full field list without retyping it.
const SIM_SOLDIER_ARRAY_KEYS: Array[String] = [
	"sim_soldier_pos", "sim_body_vel", "sim_steer", "sim_soldier_hp",
	"sim_soldier_weapon_id", "sim_soldier_shield_id", "sim_soldier_shield_hold_angle",
	"sim_prone", "sim_soldier_stamina", "sim_soldier_facing", "sim_soldier_file",
	"sim_soldier_rank", "sim_soldier_square_slot", "sim_soldier_broken", "sim_soldier_role",
	"sim_soldier_fell_back",
]


## Disengage-with-sacrifice's rearguard: a genuine, separate Unit cloned from
## `parent`'s own current type+state (to_snapshot_dict, mirroring _spawn_from_snapshot's
## two-phase apply), holding `soldier_count` of the parent's own soldiers at the parent's
## CURRENT position/facing -- the point of contact, not wherever the parent ends up after
## retreating. Real physics (its own melee/collision/contact resistance) is what should
## slow a pursuer now, not a synthetic speed multiplier. It never chases (ORDER_HOLD, no
## queued orders) and inherits the parent's live combat target, so it keeps fighting
## whoever it was already engaged with. Marked is_rearguard_detachment with a
## `delay_sec` lifetime -- see Unit._physics_process for the countdown-and-timeout-removal
## side of that contract.
func _spawn_rearguard_detachment(parent: Unit, soldier_count: int, delay_sec: float) -> Unit:
	var ud: Dictionary = parent.to_snapshot_dict()
	ud["uid"] = _next_uid
	_next_uid += 1
	ud["unit_name"] = parent.unit_name + " (rearguard)"
	ud["soldiers"] = soldier_count
	ud["max_soldiers"] = soldier_count
	ud["position"] = parent.position
	ud["facing"] = parent.facing
	ud["state"] = UnitRef.State.FIGHTING
	ud["order_mode"] = OrderMode.HOLD   # never chase -- stand and fight where it is
	ud["orders"] = []                   # nothing queued; it isn't going anywhere
	ud["move_target"] = parent.position
	ud["has_move_target"] = false
	ud["requested_move_target"] = parent.position
	ud["has_requested_move_target"] = false
	# The general stays with the main body. A rearguard is left behind to die, and one that
	# inherited the role would report the general killed or routed while the real one lives.
	ud["is_general"] = false
	ud["general_man"] = -1
	# The parent's engaged-target pairing indexes the parent's whole soldier arrays, which
	# the truncation below cuts short; the rearguard pairs afresh on its first step.
	ud["engaged_target_pairing_engaged"] = PackedInt32Array()
	ud["engaged_target_pairing_canonical"] = PackedInt32Array()
	ud["engaged_target_soldier_count"] = -1
	ud["engaged_target_pairing_age_ticks"] = -1
	# The guide and his path stay with the main body: the men left behind stand on their slots.
	ud["relational_keeping"] = false
	ud["guide_path"] = PackedVector2Array()
	ud["keep_guide_file"] = -1
	ud["guide_awaits_right"] = false
	ud["guide_held_route"] = PackedVector2Array()
	ud["guide_held_pace"] = 0.0
	ud["forming_on_new_front"] = false
	ud["kept_on_men"] = false
	# A deal or an explicatio under way is the whole block's: the men left behind form up afresh.
	ud["deal_under_way"] = {}
	ud["explicatio_drill"] = UnitFormation.ExplicatioDrill.NONE
	ud["explicatio_reverse"] = false
	ud["drill_opening"] = false
	ud["opening_then"] = {}   # nor the order the block was opening out for
	ud["exelismos"] = {}
	ud["duplicatio_returning"] = PackedByteArray()
	ud["duplicatio_march"] = DuplicatioMarch.Reading.WALK   # a man still turned turns on to the front
	# Truncate every per-soldier body array to the first `soldier_count` entries -- the
	# front-most, already-engaged soldiers are the ones staying; the rest belong to the
	# retreating main body.
	var parent_men: int = ud["sim_soldier_pos"].size()
	for key in SIM_SOLDIER_ARRAY_KEYS:
		ud[key] = ud[key].slice(0, soldier_count)
	# The rearguard stands and fights: no rider of it rides a runner down, no man of it runs or
	# pulls up from a flight. Of the men its parent's melee picked, it keeps those that stay.
	ud["sim_chase_dir"] = PackedVector2Array()
	ud["sim_flight_dir"] = PackedVector2Array()
	ud["sim_is_cornered"] = PackedByteArray()
	ud["sim_pulling_up"] = PackedByteArray()
	# Its men keep their indices (the slice above), so the front its parent noted this tick is
	# kept the same way, over the men it holds: struck with as the parent's own is, or read afresh
	# where the parent reads its own afresh (Unit.engaged_soldier_indices).
	for key in ["fighting_men", "fighting_men_prev", "front_at_act"]:
		var kept := PackedInt32Array()
		for j in ud[key]:
			if j < soldier_count:
				kept.push_back(j)
		ud[key] = kept
	var front_stands: bool = int(ud["front_count"]) == parent_men
	ud["front_count"] = ud["sim_soldier_pos"].size() if front_stands else -1
	var u := _spawn_from_snapshot(ud)
	_by_uid[u.uid] = u
	u.is_rearguard_detachment = true
	u._rearguard_lifetime_timer = delay_sec
	for roll: CampaignRollRef in _camp_rolls.values():
		roll.split_off(u, parent)
	return u


## Jump playback toward `target_tick` by restoring the nearest cached snapshot at or
## before it, skipping resimulation of every tick before that snapshot. Landing on a
## snapshot still leaves (target_tick - snapshot tick) ticks of real simulation to run to
## actually reach target_tick -- the caller (a dev tool driving physics_frame, or a future
## scrub UI) advances the rest exactly as it already does for ordinary forward playback;
## this only shortens how far back that has to start from. A forward jump (target_tick >=
## the current tick) gets no help here -- there's nothing to derive it from short of
## simulating forward -- and is a no-op, matching the issue's own scope ("this only helps
## rewind/backward-scrub, not fast-forward-skip"). No-op outside PLAYBACK, and when
## nothing is cached early enough (the caller falls back to a full restart from tick 0,
## unchanged from today).
func seek_to_tick(target_tick: int) -> void:
	if Replay.mode != Replay.Mode.PLAYBACK or target_tick >= _tick:
		return
	var snap: Dictionary = _snapshot_cache.nearest_at_or_before(target_tick)
	if snap.is_empty():
		return
	restore_snapshot(snap)


func _physics_process(delta: float) -> void:
	# Runs before the Units' own _physics_process (parent precedes children in
	# tree order), so orders and AI for this tick are applied before units act.
	if _ended:
		return

	# The men step before each tick, as the physics step opens. A battle that joins the tree, or is
	# unpaused, once a step has opened comes too late for that, so its men take their first step here.
	# Without it the battle would play out differently from the same one begun between two steps.
	if UnitRef.INDIVIDUAL_COLLISION and not _men_have_stepped:
		_on_soldier_tick()

	# Cache a derived snapshot of the state we're about to simulate FROM this tick, on the
	# configured density -- captured here, before this tick's own order-
	# application/AI/unit processing runs, so it reproduces exactly what a fresh restore
	# needs as its starting point (equivalent to "the world as the previous tick's units
	# left it"). PLAYBACK only: a live recording is the one true timeline, nothing to
	# rewind to yet.
	if Replay.mode == Replay.Mode.PLAYBACK and _snapshot_cache.should_snapshot(_tick) \
			and not _snapshot_cache.has(_tick):
		_snapshot_cache.store(_tick, capture_snapshot())

	# Rebuild the shared spatial hash once per tick, before the Units process, so
	# every unit's _separate() this frame queries a current grid (O(n) bucketing
	# instead of an O(n^2) all-pairs scan).
	SpatialHash.rebuild(get_tree(), Engine.get_physics_frames())

	# Apply this tick's orders: recorded ones during playback, queued live input
	# (also recorded) otherwise.
	if Replay.mode == Replay.Mode.PLAYBACK:
		for cmd in Replay.orders_for_tick(_tick):
			if _given_tick != _tick or not cmd.get("between_steps", false):
				_give_order(cmd)
		# Re-apply recorded fog of war transitions so the replay's unit visibility matches
		# what was actually seen during recording.
		var recorded_fog: int = Replay.fog_for_tick(_tick)
		if recorded_fog >= 0:
			var next_fog: bool = (recorded_fog == 1)
			if next_fog != _recorded_fog_of_war:
				_recorded_fog_of_war = next_fog
				if _hud != null and _hud.has_method("_sync_fog_label"):
					_hud._sync_fog_label()
					_hud._sync_setting_toggles()
		# Drive the camera from the recorded presentation track so the replay is framed
		# (zoom/pan) as it was played — only when asked (the demo recorder), so in-app
		# Watch Replay keeps free pan/zoom. No track -> static camera, as before.
		if Replay.drive_camera:
			var cam: Dictionary = Replay.camera_for_tick(_tick)
			if not cam.is_empty():
				# Ease toward the recorded framing rather than snapping to it, so jitter in
				# the track (e.g. a recording that followed the shifting melee) is low-passed
				# into a smooth glide.
				var target_pos := Vector2(cam["x"], cam["y"])
				var target_zoom := Vector2(cam["zoom"], cam["zoom"])
				_camera.position = _camera.position.lerp(target_pos, camera_smoothing)
				_camera.zoom = _camera.zoom.lerp(target_zoom, camera_smoothing)
	else:
		# The pace this tick is run at, which the engine set before the tick opened. A change of
		# slow motion made since then is for the next one.
		Replay.record_time_scale_change(_tick, roundf(get_physics_process_delta_time()
				* SimClock.ticks_per_s * 1e6) / 1e6)
		for o in _pending_orders:
			Replay.record_order(_tick, o["units"], Vector2(o["x"], o["y"]), o["target"],
					int(o.get("mode", OrderMode.NORMAL)),
					int(o.get("formation", UnitRef.FORMATION_NORMAL)),
					int(o.get("frontage", 0)),
					float(o.get("face", INF)),
					int(o.get("group_attack", GroupAttackMode.FOCUSED)),
					float(o.get("anchor_offset", 0.0)),
					int(o.get("form_up_group", -1)),
					int(o.get("walk_advance_toggle", UnitSettingToggle.LEAVE)),
					int(o.get("reform_toggle", UnitSettingToggle.LEAVE)),
					int(o.get("file_major_reform_mode_toggle", REFORM_MODE_TOGGLE_LEAVE)),
					int(o.get("line", LINE_INDEX_UNCHANGED)),
					int(o.get("reinforce", ReinforceAxis.NONE)),
					int(o.get("explicatio", UnitFormation.ExplicatioDrill.NONE)),
					int(o.get("explicatio_held", UnitFormation.Anchor.CENTRE)),
					int(o.get("explicatio_side", UnitFormation.ExplicatioSide.OUTWARD)),
					int(o.get("explicatio_ground", UnitFormation.ExplicatioGround.LENGTHEN)),
					int(o.get("duplicatio_march", DuplicatioMarch.Reading.WALK)),
					int(o.get("explicatio_opening", ExplicatioOpening.Reading.TOGETHER)),
					int(o.get("close_order", CloseOrderDrill.Reading.OPEN_FIRST)),
					int(o.get("gait", -1)), bool(o.get("knockback_indefinite", false)),
					bool(o.get("between_steps", false)), bool(o.get("on_signal", false)),
					o.get("abreast", []), int(o.get("press_in_toggle", UnitSettingToggle.LEAVE)))
			# Apply each order EXACTLY ONCE. Live input is applied the instant it's
			# enqueued (zero-latency feedback / paused preview) and tagged; the drain
			# only records it here, it must not apply it a second time. A second apply
			# corrupts any order whose effect is relative to the state the first apply
			# set -- a rear-move about-face (the second apply cancels the conversio
			# mid-turn) or an arrow nudge (target = position + offset, so the goal
			# chases the crept body). An order NOT applied live (a waypoint append,
			# which is tick-authoritative) still drains-applies here, once.
			if not o.get("applied_live", false):
				_give_order(o)
		_pending_orders.clear()
		# Capture the camera each tick so a live recording reproduces what the player saw.
		Replay.record_camera(_tick, _camera.position, _camera.zoom.x)
		# Capture the pointer (cursor / selection / drag-box / armed stance) too, so a demo
		# replay can reproduce what the player did with the mouse, not just the orders.
		if _selection != null:
			var ps: Dictionary = _selection.pointer_state()
			Replay.record_pointer(_tick, ps["cursor"], ps["dragging"], ps["drag_start"],
					ps["selection"], ps["mode"])
			# Capture any gameplay hotkeys pressed since the last tick, so a demo replay
			# can flash the keys on screen alongside the cursor.
			Replay.record_keys(_tick, _selection.take_keys_this_tick())

	_carry_orders(delta)
	for u: Unit in _signal_orders.lapse(_unit_by_uid):
		_on_drill_refused("Whom we were to go for has gone: we no longer wait for the signal", u)

	# Simulation-tier transitions are part of the deterministic sim too: evaluate the
	# distance triggers and promote/demote BEFORE the units act this tick, so both runs
	# of a replay cross the tier boundary on the same tick from the same positions.
	var live_units: Array = _tick_tier_transitions()
	# The orders and tier transitions above can deepen a block (a narrowed frontage, a square
	# re-formed into line, a far block promoted close) after the hash read every block's depth.
	SpatialHash.refresh_query_extension(get_tree())

	# Far-tier combat resolution, immediately after the transitions that decide who is at
	# which tier this tick, reusing the unit array that pass already fetched. Close-tier
	# formations still fight in their own _think.
	_tick_far_tier_combat(live_units, delta)

	# Which men stand in a foe's reach, read off every unit's men as the last tick left them, after
	# the orders and tier switches above and before the AI and any unit acts (the AI's own reads,
	# Unit._refresh_enemy_contact, Unit._can_rally), so no answer hangs on which unit acted first,
	# and the AI reads the same marks the units do.
	var contact_units: Array = get_tree().get_nodes_in_group("units")
	contact_units.append_array(get_tree().get_nodes_in_group("routers"))
	ManContact.mark(contact_units)

	# Enemy AI is part of the deterministic sim (not player input): re-run it on
	# the same cadence during playback so it reaches the same decisions. Skipped entirely
	# under all-teams control -- the player is commanding team 1 directly, so nothing
	# should also be deciding for it. Player delegation (phase 4) is orthogonal to
	# all_teams_control (a team-1-only debug flag) and always runs on the same cadence --
	# a delegated team-0 group is the player's own choice, not something all_teams_control
	# governs.
	if _tick % ai_period == 0:
		if not all_teams_control:
			_run_enemy_ai()
		_run_player_delegated_ai()
		# The AI can form a square or narrow a frontage, deepening a block after the hash
		# read every block's depth above.
		SpatialHash.refresh_query_extension(get_tree())

	# Fog of war is a rendering pass over the finished tick, after every sim step above.
	_tick_fog()
	_check_victory()
	_evaluate_battle_event_signals()
	_tick += 1
	_keep_recorded_pace()
	_give_orders_between_steps.call_deferred(_tick)


## PLAYBACK: give the orders of `tick` that the player gave before the men took that tick's step.
## Deferred from the tick before, so they reach the units where the player's own did: every unit
## has acted, and the men have yet to step. Given at the tick itself, they would find every man
## one step further on.
func _give_orders_between_steps(tick: int) -> void:
	if Replay.mode != Replay.Mode.PLAYBACK or _ended or tick != _tick or not is_inside_tree() \
			or _stepped_tick == _tick or _given_tick == _tick:
		return
	_given_tick = _tick
	for cmd in Replay.orders_between_steps(_tick):
		_apply_order_cmd(cmd)


## Fog of war. With Settings.fog_of_war on, the fog team's units each perceive a
## disc, every enemy outside all of them is hidden by CanvasItem.visible, and each enemy's
## last sighting is kept for the ghost layer. (Disabled under all-teams control.)
## This rendering pass itself affects unit visibility and ghost markers, with the recorded
## replay map value driving playback. It does not affect the retreat margin, group
## membership, or collision.
## Unit-level AI/order targeting is NOT untouched by fog overall, though: it is gated
## separately, at decision time, by ai_team_perceives / Unit._enemy_is_perceived (see that
## function's own doc comment for the currently-gated branches) -- not by this rendering pass.
## Player-side order targeting in SelectionManager filters on visibility so a click in
## empty fog cannot target an unseen enemy. Switching fog off restores every unit
## and clears the markers.
## The contact table itself is kept, so switching back on remembers what was seen before.
func _tick_fog() -> void:
	var on: bool = is_fog_active()
	if not on:
		if _fog_active:
			_fog_active = false
			_fog_seen = {}
			_fog_seen_frame = -1
			for u in _fog_units_in_play():
				u.visible = true
			if _fog_ghosts != null:
				_fog_ghosts.clear()
			if _fog_overlay != null:
				_fog_overlay.clear()
		return
	_fog_active = true
	var units: Array = _fog_units_in_play()
	_fog_seen = PerceptionRef.visible_enemy_uids(fog_team, units, terrain, _sight_path_field)
	_fog_seen_frame = Engine.get_physics_frames()
	_fog_scan_calls += 1
	PerceptionRef.record_contacts(_fog_contacts, units, _fog_seen, _tick)
	LooksForFoes.forget_fallen(_fog_contacts, _tick, units)
	for team in [0, 1]:
		if team != fog_team:
			var table: Dictionary = _others_contacts.get_or_add(team, {})
			PerceptionRef.record_contacts(table, units, _seen_this_frame(team), _tick)
			LooksForFoes.forget_fallen(table, _tick, units)
	for u in units:
		u.visible = u.team == fog_team or _fog_seen.has(u.uid)
	if _fog_ghosts != null:
		_fog_ghosts.update(_fog_contacts, _fog_seen, _tick)
	if _fog_overlay != null:
		# Filters the `units` this call already fetched, rather than calling
		# _fog_observers() below -- that helper re-walks _fog_units_in_play() itself,
		# which would cost a second full group scan every tick for no benefit here.
		var fog_observers: Array = []
		for u in units:
			if u.team == fog_team:
				fog_observers.append(u)
		var visible_now: Dictionary = _tick_explored(fog_observers)
		_mark_seen_enemy_cells_visible(visible_now, units)
		_fog_overlay.update(_fog_explored, visible_now)


## The fog team's own units among `units` -- the observers whose perception both
## _tick_fog's enemy-visibility pass and the terrain-exploration pass below read from.
func _fog_observers() -> Array:
	var out: Array = []
	for u in _fog_units_in_play():
		if u.team == fog_team:
			out.append(u)
	return out


## Battle AI phase 5 (docs/battle-ai-design.md): every unit an AI decision for `team` may
## read this tick -- the perception source _run_enemy_ai and _run_player_delegated_ai hand
## to General.decide_army / Subcommander.decide_group / UnitLeader.decide, and (through
## UnitLeader's own array-scoped nearest-enemy search) the AI's advance/attack fallback too.
## `team`'s own units are always included -- own-command knowledge is exempt from fog, per
## the design doc's perception-interface sketch ("a commander always knows its own units'
## positions and states"). An enemy unit is included only when fog of war is inactive
## (reproducing today's omniscient set exactly, so a fog-off battle's AI is unchanged) or
## when `team` currently perceives it -- Perception.visible_enemy_uids, the SAME test that
## drives the player's own fog rendering (_tick_fog), so the AI plays by the exact rules the
## player does: no omniscient fallback, no cheating (docs/fog-of-war-design.md, "Difficulty
## never comes from perception"). Always includes the "routers" group alongside "units":
## every enemy-facing scan across General/Subcommander/UnitLeader/SkirmisherScreen already
## excludes ROUTING state on its own, so a routing candidate being present is harmless to
## them, and UnitLeader's own routing-pursuit fallback (pursue_routers) needs it present to
## decide anything at all -- see UnitLeader.gd's class doc. A pure function of already-
## serialized sim state (position/team/sight/state), exactly like Perception.gd itself, so
## replay re-derives the identical view -- and therefore the identical AI decisions -- on
## the same tick.
##
## Team-wide, not commander-scoped: every level of team `team`'s chain reads this same set
## this tick, unless orders travel (see the end of this paragraph). That is the
## design doc's own phase-3 sequencing ("team-wide fogged view first; commander-scoped
## narrowing plus report propagation second") stopping at its first half -- this phase's own
## acceptance test (an AI general reacts on the first decision tick after a unit CAN see a
## flanking force) only needs a team ever perceiving the enemy, not which of its own units
## did. Where orders travel, the enemy's general is narrowed further, to the foes he has had word
## of (_known_to_enemy_general); narrowing a subcommander to his own units' view is a follow-up.
##
## Does not surface last-known/stale contacts (Perception.record_contacts' table): the AI
## reasons only about what `team` currently perceives, matching the acceptance test's own
## wording ("cannot react ... until it enters ... perception"). Memory-based reasoning over
## a stale contact is a separate, deferred follow-up.
##
## Performance: for `team == fog_team`, every per-unit gate this physics frame reads a
## PER-FRAME SNAPSHOT of fog_team's perception (_fog_seen) instead of each paying for its
## own observer x target x LOS sweep -- the snapshot is taken once, by _tick_fog, before any
## unit acts this frame, and reused for the rest of it, rather than recomputed per caller.
## Only valid when a fresh Engine.get_physics_frames() reading matches _fog_seen_frame --
## deliberately NOT keyed to Battle's own `_tick`, which increments partway through the SAME
## frame `_tick_fog` and every Unit's own _think() share (Battle._physics_process's own
## comment: "Runs before the Units' own _physics_process ... so orders and AI for this tick
## are applied before units act" -- by the time a unit's _think() asks, `_tick` has already
## moved on to the NEXT value, but it is still the SAME physics frame _tick_fog computed
## _fog_seen in). A call that lands before _tick_fog has run yet this frame (the
## command-level AI decisions -- _run_enemy_ai / _run_player_delegated_ai -- which
## _physics_process runs before its own call to _tick_fog), or right after a snapshot
## restore (see restore_snapshot's own comment), falls back to a fresh scan exactly as
## before this reuse existed -- every per-unit _think() gate, which is the hot-loop cost
## this exists to cut, runs after _tick_fog within the same frame and does get the reuse.
## Every other team pays for its own scan, computed once per team per tick via
## ai_team_perceives' own cache -- unchanged by this.
##
## The snapshot can go stale WITHIN the frame it was taken: Unit._die()/_rout() leave the
## "units"/"routers" groups synchronously, mid-_think(), so a fog_team observer that dies or
## routs partway through this frame is not reflected in _fog_seen for the REST of that same
## frame -- a later unit's gate this frame still sees whatever fog_team could perceive at
## the START of the frame, stale by at most one frame. This is not new: the pre-existing
## _ai_perceives_cache (below) already has the identical one-snapshot-per-(team, tick)
## granularity, so this reuse changes WHEN the snapshot is taken, not whether one is used at
## all. Taking it at _tick_fog specifically, before any unit acts, is a deliberate choice
## over the alternative (each team's first asker that frame implicitly sets it, as
## _ai_perceives_cache's own timing already does): a fixed start-of-frame snapshot gives
## every unit in the frame the SAME perception regardless of tree-processing order, where a
## first-asker-sets-it snapshot would make the result depend on which unit happened to ask
## first -- order-independence and determinism, not merely an incidental side effect of
## reusing _tick_fog's own work.
func _ai_perceptible_units(team: int) -> Array:
	if not is_fog_active():
		var out: Array = get_tree().get_nodes_in_group("units")
		out.append_array(get_tree().get_nodes_in_group("routers"))
		return out
	var candidates: Array = _fog_units_in_play()
	var seen: Dictionary
	if team == fog_team and _fog_seen_frame == Engine.get_physics_frames():
		seen = _fog_seen
	else:
		seen = PerceptionRef.visible_enemy_uids(team, candidates, terrain, _sight_path_field)
		_fog_scan_calls += 1
	var out: Array = []
	for u in candidates:
		if u.team == team or seen.has(u.uid):
			out.append(u)
	return out


## Per-frame cache backing ai_team_perceives: team -> Dictionary(enemy_uid -> true), the
## enemy subset of _ai_perceptible_units(team) for whichever teams asked this physics frame.
## Keyed by the physics-frame counter (Engine.get_physics_frames()), NOT by `_tick`, the
## same way _fog_seen_frame is: `_tick` increments partway through Battle._physics_process,
## before the Unit children process, so one `_tick` value spans the END of one frame (the
## units' own asks) and the START of the next (Battle's pre-unit phase, e.g.
## _tick_far_tier_combat). A `_tick` key let that next frame's pre-unit phase reuse a
## snapshot taken before the units moved; the frame key gives each frame its own. Every unit
## on the same team asking in the same frame still costs one _ai_perceptible_units
## recompute, not one per unit -- see ai_team_perceives' own doc comment for why a per-unit,
## every-physics-tick caller needs this rather than calling _ai_perceptible_units directly. Purely derived from already-serialized state
## (nothing here is itself simulation state), so neither field is itself part of the
## snapshot payload -- but restore_snapshot() must still explicitly clear both
## (_ai_perceives_cache = {}, _ai_perceives_cache_frame = -1): a restore does not advance
## the physics frame, so a cache already filled this frame would otherwise be read as still
## valid, and the stale pre-restore UID set would be reused against the freshly restored
## positions and states rather than recomputed.
##
## One snapshot per (team, frame), same granularity as _fog_seen_frame's own per-frame
## snapshot above (_ai_perceptible_units' own doc comment covers that one's staleness
## window in detail). This cache's own snapshot is taken lazily, by whichever unit on
## `team` happens to ask first that frame, rather than at a fixed point like _tick_fog --
## so a mid-tick death/rout among `team`'s OWN observers can already change what a LATER
## asker on the same team would have computed fresh, and this cache papers over that by
## freezing the FIRST asker's answer for the rest of the frame regardless.
var _ai_perceives_cache: Dictionary = {}
var _ai_perceives_cache_frame: int = -1


## Whether team `team` currently perceives `enemy`: false when `enemy` is null (nothing to
## perceive), true unconditionally when fog of war is inactive (today's omniscient behaviour,
## unchanged), else membership in _ai_perceptible_units(team)'s own enemy subset (see that
## function's own doc comment for the exact rule -- the SAME Perception.visible_enemy_uids
## test either way).
## Most callers guard on `enemy != null` before asking (short-circuited into the same `and`
## as the call itself, or via an enclosing `if enemy != null:`/`if threat != null:` block),
## but not all: Unit._think()'s ORDER_SWEEP_ROUTERS fallback
## (`if _enemy_is_perceived(swept):`, `swept` from UnitTargeting.current_target) CAN pass
## null, since current_target returns null with nothing in detection range. That is safe by
## construction -- null routes straight to the false branch above, so the caller's own `if`
## simply doesn't fire, exactly as if an unperceived enemy had been found -- not a path
## that needs its own guard.
##
## The direct caller is Unit._enemy_is_perceived (scripts/Unit.gd), a thin duck-typed wrapper
## Unit reaches this through since Battle.gd has no class_name (see Unit._owning_battle's own
## doc comment for why Unit.gd cannot preload Battle.gd back). Read that wrapper's own doc
## comment and its OWN call sites for the current, authoritative list of what it gates --
## deliberately not enumerated here, so this comment can't go stale the way it already has
## once: it previously named a single caller (the auto-advance-on-detect fallback) and silently
## went wrong the moment a second one (a ranged-fire branch) was added beside it.
## In general: every per-unit, every-physics-tick decision that would otherwise pick a target
## from an unfogged bare-radius scan (UnitTargeting.nearest_enemy_to or similar, no LOS or fog
## test at all) BEFORE that target is actually in MELEE contact -- closing the same class of
## omniscient backdoor _ai_perceptible_units above closes at the command level
## (General/Subcommander/UnitLeader, decided once per ai_period), but for paths that run
## independently of that cadence. Only melee-contact combat already in progress is exempt:
## a body already fighting in melee stays soldier-level and unfogged, per docs/fog-of-war-
## design.md's own "soldier-level combat stays unfogged" rule. Missile fire at STANDOFF is
## NOT exempt the same way, even against a target already well within the shooter's own
## missile_range -- if that target is not yet in melee contact, firing on it is itself one of
## the gated decisions, exactly like a chase.
##
## Despite the name, `team` is not "the AI's team" -- this takes any team int, including the
## player's own (0), and most of its callers deliberately gate a PLAYER-commanded unit too: a
## unit that could snipe or chase past its own player's fogged screen would itself be a
## fog-breaking exploit, so fog is symmetric here by design. See _enemy_is_perceived's own doc
## comment for exactly which of its gated branches are AI-exclusive versus shared.
func ai_team_perceives(team: int, enemy: UnitRef) -> bool:
	if enemy == null:
		return false
	if not is_fog_active():
		return true
	return _seen_this_frame(team).has(enemy.uid)


## The enemy units (uid -> true) that `team` sees this physics frame, worked out once a frame.
func _seen_this_frame(team: int) -> Dictionary:
	var frame: int = Engine.get_physics_frames()
	if _ai_perceives_cache_frame != frame:
		_ai_perceives_cache = {}
		_ai_perceives_cache_frame = frame
	if not _ai_perceives_cache.has(team):
		var seen: Dictionary = {}
		for u in _ai_perceptible_units(team):
			if u.team != team:
				seen[u.uid] = true
		_ai_perceives_cache[team] = seen
	return _ai_perceives_cache[team]


## Advances the persistent explored grid and returns this tick's currently-visible cell
## set (idx -> true; never persisted) -- both derived from `observers`' Perception
## coverage exactly like _fog_seen is for enemy units: a cell counts as explored/visible
## when some friendly observer's sight (Perception.perceives, via visible_cells) covers
## its center. The visibility SCAN itself runs every tick regardless -- FogOverlay needs
## the currently-visible set every tick to tell it apart from merely-explored ground, so
## nothing here can skip computing it. What _fog_explored_remaining skips is the cheap
## mark-newly-explored loop below: once every cell is already known explored, there is
## nothing left for it to do.
func _tick_explored(observers: Array) -> Dictionary:
	var visible_now: Dictionary = PerceptionRef.visible_cells(
			observers, field, fog_cell, _fog_grid_w, _fog_grid_h, terrain, _sight_path_field)
	if _fog_explored_remaining > 0:
		for idx in visible_now:
			# Bounds-guarded: _fog_explored is untrusted after a restore_snapshot() whose
			# payload predates this battle's own grid dimensions (see restore_snapshot's
			# own size-reconciliation, which is this write's actual defense -- this check
			# is the belt to that belt-and-suspenders pair, in case a future caller hands
			# _tick_explored a grid that has drifted from _fog_explored's real size).
			if idx < _fog_explored.size() and _fog_explored[idx] == 0:
				_fog_explored[idx] = 1
				_fog_explored_remaining -= 1
	return visible_now


## Closes the point-vs-cell-center visibility gap between unit fog and terrain fog:
## Perception.perceives (unit visibility, tested at the target's own
## position) and Perception.visible_cells (terrain visibility, tested at each cell's
## CENTER, up to ~28 wu -- half a 40 wu cell diagonal -- from a unit standing in that
## cell) are two independent evaluations of the same range/occlusion test, taken at
## different points. Near a sight boundary or an occluder edge they can disagree: an
## enemy renders (visible = true) standing on ground FogOverlay would otherwise still
## paint unexplored or dimmed underneath it. Scans `units` for every currently-seen
## enemy (team != fog_team, uid in _fog_seen) and forces that unit's own cell into
## `visible_now` -- and, if not already known, into the persistent _fog_explored grid
## too, since a cell holding a visible enemy is by definition ground the fog team is
## looking at right now. Mutates both in place; `visible_now` is this tick's transient
## display set (the caller's own local), _fog_explored is the persistent battle state.
## A unit whose position falls outside the grid (a routing unit can be up to
## Battle.ROUT_MARGIN, ~190 wu, past the field edge before Unit._escape() removes it) is
## SKIPPED rather than clamped onto the nearest edge cell -- there is no ground cell
## under a position the grid doesn't cover, so clamping would light a cell the unit
## isn't actually standing on.
func _mark_seen_enemy_cells_visible(visible_now: Dictionary, units: Array) -> void:
	if _fog_grid_w <= 0 or _fog_grid_h <= 0 or fog_cell <= 0.0:
		return
	for u in units:
		if u.team == fog_team or not _fog_seen.has(u.uid):
			continue
		var cx: int = int(floor((u.position.x - field.position.x) / fog_cell))
		var cy: int = int(floor((u.position.y - field.position.y) / fog_cell))
		if cx < 0 or cx >= _fog_grid_w or cy < 0 or cy >= _fog_grid_h:
			continue
		var idx: int = cy * _fog_grid_w + cx
		visible_now[idx] = true
		if idx < _fog_explored.size() and _fog_explored[idx] == 0:
			_fog_explored[idx] = 1
			_fog_explored_remaining -= 1


## Every unit fog can hide or observe from: the live "units" plus the fleeing "routers"
## (a router still renders and still, with a penalty, observes -- see
## Perception.observer_range).
func _fog_units_in_play() -> Array:
	var units: Array = []
	for group in ["units", "routers"]:
		for node in get_tree().get_nodes_in_group(group):
			var u := node as UnitRef
			if u != null and is_ancestor_of(u):
				units.append(u)
	return units


## The enemy uids the fog team saw on the last fog pass (empty while fog is off).
func fog_visible_uids() -> Dictionary:
	return _fog_seen


## The fog team's last-known enemy contacts (Perception.record_contacts's shape), kept
## across toggles.
func fog_contacts() -> Dictionary:
	return _fog_contacts


## `team`'s own table of where it last saw each enemy unit (Perception.record_contacts's shape).
func contacts_of(team: int) -> Dictionary:
	return _fog_contacts if team == fog_team else _others_contacts.get_or_add(team, {})


## Where `team` last saw the enemy unit `uid`, or Vector2.INF if it never did.
func last_seen(team: int, uid: int) -> Vector2:
	var table: Dictionary = contacts_of(team)
	return table[uid]["position"] if table.has(uid) else Vector2.INF


## Those of `idle`, units of `team` left with nothing to do, that go and look for a foe their side has lost
## sight of (LooksForFoes) set off. Where orders travel, an officer looks for those his general told him of.
func _look_for_foes(team: int, idle: Array) -> void:
	if not is_fog_active() or idle.is_empty():
		return
	var knows := func(u: UnitRef, foe: int) -> bool:
		return team == 0 or _dispatch == null or _officers_view.told.get(u.uid, {}).has(foe)
	for look: Dictionary in LooksForFoes.sent(idle, contacts_of(team), _seen_this_frame(team), knows, _unit_by_uid):
		var u: UnitRef = look["unit"]
		var to: Vector2 = look["place"]
		_apply_order_cmd({"units": [u.uid], "target": -1, "x": to.x, "y": to.y}, false)
		if u.current_order != null:
			u.current_order.target_uid = look["foe"]


## Whether `u`, whose own officer has just ordered nothing, has `directive` from nobody and stands idle.
static func _has_nothing_to_do(u: UnitRef, directive: Dictionary) -> bool:
	return directive.is_empty() and u.current_order == null and u.state == UnitRef.State.IDLE


## The enemy unit `uid`, if anyone on `team` sees it now; else null.
func seen_by(team: int, uid: int) -> UnitRef:
	var foe: UnitRef = _unit_by_uid(uid)
	return foe if foe != null and ai_team_perceives(team, foe) else null


## Whether fog of war is active in this battle: driven by the recorded fog state
## during replay playback, or by the live Settings.fog_of_war outside playback.
## Always disabled when all_teams_control is on.
func is_fog_active() -> bool:
	if all_teams_control:
		return false
	if Replay.mode == Replay.Mode.PLAYBACK:
		return _recorded_fog_of_war
	return Settings.fog_of_war


## Immediate response to Settings changes so toggling fog while paused updates
## unit visibility and ghost markers without waiting for the next physics frame.
func _on_settings_changed() -> void:
	_show_photo_ground()
	if is_fog_active() != _fog_active:
		_tick_fog()
	# Whether or not the screen shows the fog yet: before the first tick it does not.
	if Replay.mode == Replay.Mode.RECORD:
		Replay.record_fog_change(_tick, is_fog_active())


## Recompute rout_margin and field_with_margin from the live field,
## and sync the updated bounds to all live units and routers.
func _sync_rout_margin() -> void:
	rout_margin = ROUT_MARGIN
	field_with_margin = field.grow(rout_margin)
	queue_redraw()
	if is_inside_tree():
		for group in ["units", "routers"]:
			for node in get_tree().get_nodes_in_group(group):
				var u := node as UnitRef
				if u != null and is_ancestor_of(u):
					u.retreat_bounds = field_with_margin


## Per-tick orchestration of the parallel individual-soldier layer (connected to
## physics_frame in _ready, so it runs after every unit has settled this frame): run the
## global friendly-avoidance steering pass (SoldierSpatialHash keyed by the physics
## frame), then step every regiment's persistent soldier bodies one fixed tick — the
## bodies ease toward formation, hold any knockback displacement, and damp away from a
## crowding friendly, all at velocity (no body teleports). Skipped while ended or paused —
## physics_frame keeps emitting while paused even though node callbacks don't run, so
## without the guard the pass would re-run on frozen state. The engaged soldier positions
## feed the per-soldier melee (who is in reach of whom — see SoldierMelee), so the layer
## is authoritative for melee resolution but not for regiment movement/morale.
func _on_soldier_tick() -> void:
	if _ended or get_tree().paused:
		return
	_men_have_stepped = true
	_stepped_tick = _tick
	# Both groups: a ROUTING unit leaves "units" for "routers" but its soldier bodies must
	# keep stepping/coupling while it flees, or they freeze at wherever they were the
	# instant it broke -- the render then silently diverges further from the regiment's
	# actual (moving) position every tick it stays routing, until some later state change
	# forces a redraw and the bodies visibly snap to catch up.
	var live: Array = get_tree().get_nodes_in_group("units")
	var units: Array = live.duplicate()
	units.append_array(get_tree().get_nodes_in_group("routers"))
	# This step comes before the tick's tier pass (physics_frame fires ahead of _physics_process),
	# so on a battle's first tick the pass has not yet sent anyone to the far tier. The men it is
	# about to send there sit this one out.
	if _tick == 0:
		var stepping: Array = TierGaps.stepping_men(units, live, tier_edge_gap_max_soldiers,
				demote_range)
		_sat_out = units.filter(func(u) -> bool: return not stepping.has(u))
		units = stepping
	# Friendly-avoidance steering (velocity bias) and enemy-contact resolution (a direct
	# _sim_body_vel impulse, the continuous counterpart to combat knockback) both run BEFORE
	# the bodies integrate, so this tick's contact is already "carried velocity" by the time
	# step_all_sim_soldiers ramps toward the arrival/feed-forward target. Then couple slides
	# each regiment center toward its soldiers' centroid (phase 5: both friendly collision
	# and now enemy-contact resistance emerge from the soldier layer via this coupling). See
	# SoldierSteering / SoldierEnemyContact / SoldierBodies.
	var delta: float = get_physics_process_delta_time()
	var frame: int = Engine.get_physics_frames()
	SoldierSteering.accumulate(units, frame)
	# Reach-asymmetric melee standoff: ADDS its bias into _sim_steer, so it must run
	# after SoldierSteering (which clears+rewrites the array with the friendly-avoidance
	# bias -- this composes on top, it doesn't replace it) and before the enemy-contact/step
	# passes below read _sim_steer as this tick's feed-forward. Gathers only the engaged
	# tier into its own SoldierEngagedEnemyProximity grid (see that class's doc comment),
	# distinct from SoldierEnemyProximity's whole-battle-scan grid a SQUARE unit's own
	# engaged_soldier_indices() call may also rebuild elsewhere this tick -- the two never
	# share a cache key, so `frame` here doesn't need to match or offset against that one.
	SoldierMeleeStandoff.accumulate(units, frame)
	# Per-soldier encirclement (breaks a SHIELD_WALL/TESTUDO soldier to individual melee once
	# it's genuinely surrounded): ADDS its own retreat bias into `_sim_steer`, same composition
	# rule as SoldierMeleeStandoff just above -- must run after it and before the enemy-contact/
	# step passes below read `_sim_steer` as this tick's feed-forward. Own dedicated spatial-hash
	# cache (SoldierEncirclementProximity), so `frame` here needs no offset against anything else.
	SoldierEncirclement.accumulate(units, frame)
	# Distinct (always-negative) cache key: SoldierSpatialHash.rebuild is idempotent per key
	# within a tick, and this pass gathers a different position set (cross-team engaged
	# pairs, no friendly-contact-tier expansion) than SoldierSteering's own rebuild above, so
	# it can't share that key without silently reusing the wrong grid.
	SoldierEnemyContact.accumulate(units, -frame - 1)
	# Which foes stand near enough a fighting unit for its idle files to go in on.
	GoesIn.look(units)
	BorneAlong.mark(units)   # a man a horse shoves along steps out of its way
	# Ticks run, this one included: set first, so the press below reads the men who fought on
	# the tick just run, and a seek (which rewinds _tick) rewinds it before anything reads it.
	SoldierFlight.tick = _tick + 1
	# The front each engaged unit's melee strikes with this tick, and saves as fighting.
	SoldierFightingMen.note_fronts(units)
	BodyStep.hold()   # reads of other units through seen_bodies/seen_position hold until step end
	SoldierTouch.mark(units)   # which men's bodies touch a foe, for SoldierPress
	SoldierPress.prepare(units)   # the men who fought last tick, filed before the bodies step
	# A routed man runs from the foes he perceives (SoldierFlight), so perception is bound for
	# this frame before the bodies step, and only while some unit routs: nobody else asks.
	if not get_tree().get_nodes_in_group("routers").is_empty():
		SoldierFlight.prepare(frame, units, terrain, _sight_path_field)
		RunnerAhead.look(units)   # the leaders of blocks that follow a rout pick their runners
	# While the bodies step, a man reads another unit's men where they stood when the step began
	# (Unit.seen_bodies), so no answer hangs on which unit steps first.
	BodyStep.begin(units)
	UnitRef.step_all_sim_soldiers(units, delta)
	BodyStep.end()
	# Body contact across every unit's men, once all have stepped: each man stops short of his
	# comrades, no two bodies overlap, a pressed man pushes back, and each man's compression is
	# noted (SoldierPushBack). Before the couple, so each regiment follows where its men stand.
	var wheelers: Dictionary[Unit, PackedVector2Array] = ClearToWheel.bound(units)
	PushBackUnits.resolve(units, delta)
	ClearToWheel.lost(wheelers)
	UnitRef.couple_all_sim_soldiers(units, delta)
	FriendsGround.take(units)   # the ground each block holds, for the guides of the others
	# Advance in-flight volleys and land any that arrived this tick (resolved in launch order,
	# one seeded shield roll per arrow -- see ProjectileField). After the bodies settle so a
	# landing reads current positions.
	if ProjectileField.active != null:
		ProjectileField.active.step(delta, self)


## Apply a live-input order the instant it's enqueued (zero-latency feedback and
## paused preview) and tag it so the physics tick that drains _pending_orders
## records it but does NOT apply it again. Each order thus takes effect EXACTLY
## once, on the same deterministic _apply_order_cmd path as a replayed order. The
## tag lives only on the in-memory _pending_orders dict; Replay.record_order copies
## explicit fields, so it never reaches the recorded stream (and a PLAYBACK order,
## untagged, still applies once). Whether the men had yet to take the coming tick's step is
## recorded, so a replay gives the order at the same point (_give_orders_between_steps).
##
## An order a messenger has to take is left for the tick, live as on replay, which sends it off.
func _apply_order_live(cmd: Dictionary) -> void:
	if not _taken_from_you(cmd):
		return
	if _dispatch != null and OrderParcel.is_carried(cmd):
		_revoke_delegation(cmd["units"])
		cmd["taken_back"] = true
		return
	_apply_order_cmd(cmd)
	cmd["applied_live"] = true
	cmd["between_steps"] = _stepped_tick != _tick


## Give a player's order at its tick: it sets out from his general, or, where orders arrive at once
## or no word has to go (OrderParcel.is_carried), takes effect here.
func _give_order(cmd: Dictionary) -> void:
	if _dispatch == null or not OrderParcel.is_carried(cmd):
		_apply_order_cmd(cmd)
		return
	# He takes a delegated unit back as he gives the order (_apply_order_live, in live play), so one still
	# on its way when he delegates the unit does not take it back again.
	if not cmd.get("taken_back", false):
		_revoke_delegation(cmd["units"])
	if cmd.get("on_signal", false):
		for told: Dictionary in _told_one_by_one(cmd):
			var of: int = _unit_by_uid(int(told["units"][0])).team
			_dispatch.send({"cmd": told, "to": told["units"]}, of, [], _team_units(of))
		return
	cmd = cmd.duplicate()   # what the general adds to it goes out with the word, and into no record of the order
	var marks: Dictionary = _marks_as_given(cmd) if int(cmd["target"]) == -1 else {}
	var parcels: Array = OrderParcel.split(cmd, _unit_by_uid, marks)
	var heard: Dictionary = {}
	_dispatch.quiet = not get_tree().get_nodes_in_group("units").any(
			func(u: Unit) -> bool: return u.state == UnitRef.State.FIGHTING)
	if not parcels.is_empty() and _dispatch.reading() == OrderCarriage.Reading.TRUMPET_TO_ALL:
		heard = _call_to_all(cmd, _unit_by_uid(int(parcels[0]["to"][0])).team, parcels)
	for parcel in parcels:
		var team: int = _unit_by_uid(int(parcel["to"][0])).team
		var target: Unit = _unit_by_uid(int(cmd["target"])) if int(cmd["target"]) >= 0 else null
		var signals: Array = []
		if heard.is_empty() and OrderParcel.can_signal(cmd, target, team, _unit_by_uid):
			signals = [OrderCarriage.Reading.FLAG]
			# A call speaks to the whole army: it cannot single a unit out.
			# At the signal, only those who wait for one have anything to do.
			var spoken_to: Array = _team_units(team) if int(cmd["target"]) != ORDER_ON_SIGNAL \
					else _team_units(team).filter(waits_for_signal)
			if spoken_to.all(func(u: Unit) -> bool: return _uids_contain(cmd["units"], u.uid)):
				signals.push_front(OrderCarriage.Reading.TRUMPET)
		_dispatch.send(parcel, team, signals, _team_units(team), heard)


## Where a call can say `cmd`, sound it for `team`: who hears it, by uid, and after how long. What it says
## to those who were not picked out is added to `parcels`, and they are taken back from any subcommander.
func _call_to_all(cmd: Dictionary, team: int, parcels: Array) -> Dictionary:
	var target: Unit = _unit_by_uid(int(cmd["target"])) if int(cmd["target"]) >= 0 else null
	if not OrderParcel.can_signal(cmd, target, team, _unit_by_uid):
		return {}
	var own: Array = _team_units(team).filter(
			func(u: Unit) -> bool: return not your_command.answers_to_him(u))
	var heard: Dictionary = _dispatch.hearers(team, own)
	# At the signal, only those who wait for one have anything to do.
	var spoken_to: Array = own if int(cmd["target"]) != ORDER_ON_SIGNAL else own.filter(waits_for_signal)
	var others: Array = CallToAll.parcels(cmd, heard, spoken_to, func(u: Unit) -> Unit:
		return CallToAll.nearest(u, _team_units(1 - team).filter(func(foe: Unit) -> bool:
			return not is_fog_active() or _in_own_sight(u, foe))))
	for parcel in others:
		_revoke_delegation(parcel["to"])
	parcels.append_array(others)
	return heard


## `cmd`, which waits for the signal, as each of its units is told it beforehand: where to stand, or whom
## to go for, settled for them all as the general gives it, since each goes when the signal reaches it.
func _told_one_by_one(cmd: Dictionary) -> Array:
	cmd = cmd.duplicate(true)
	var target: Unit = _unit_by_uid(int(cmd["target"])) if int(cmd["target"]) >= 0 else null
	var marks: Dictionary = _marks_as_given(cmd) if target == null else {}
	var foes: Array = _foes_to_share(cmd, target)
	cmd["group_attack"] = GroupAttackMode.FOCUSED
	cmd["settled"] = true
	var out: Array = []
	for parcel in OrderParcel.split(cmd, _unit_by_uid, marks):
		var told: Dictionary = parcel["cmd"]
		if not foes.is_empty():
			told["target"] = foes[cmd["units"].find(told["units"][0]) % foes.size()].uid
		out.append(told)
	return out


## Whether `u` holds an order until the signal, or was last sent one.
func waits_for_signal(u: Unit) -> bool:
	return _signal_orders.waits(u.uid) or bool(_last_sent(u, "on signal").get("on_signal", false))


## What `u` is to do at the signal, in words, or "".
func signal_words(u: Unit) -> String:
	return _signal_orders.words(u.uid, _unit_by_uid)


## Whether the line `marching` is to keep its front to `dest` (LineFront). Its marks are then read off it.
func _word_on_front(marching: Array[Unit], centre: Vector2, dest: Vector2) -> bool:
	if not LineFront.is_kept(marching, centre, dest):
		return false
	for u in marching:
		if LineFront.goes_aslant(u, dest - centre):
			u.march_front = u.facing
	return true


## Where each unit of a line ordered to march is to stand, by uid. The general settles it for the whole
## line as he gives the order, since the word reaches each unit by itself, at its own time. Each still
## holds the front its last order gave it until the word comes.
func _marks_as_given(cmd: Dictionary) -> Dictionary:
	var marching: Array[Unit] = _marching_of_uids(cmd["units"])
	var fronts: Array = marching.map(
			func(u: Unit) -> Array: return [u.deploy_facing, u.ordered_facing, u.march_front])
	for u in marching:
		u.forget_ordered_front()   # the marks are read off how each will stand on this order
	var centre: Vector2 = _centroid_of_uids(cmd["units"])
	# A mark cut short here is cut by whoever gives the order, as he gives it, so no rider brings it back.
	var dest: Vector2 = GroupMark.given(marching, centre, Vector2(cmd["x"], cmd["y"]), _tell_order_outcome)
	cmd["keeps_front"] = _word_on_front(marching, centre, dest)
	var marks: Dictionary = GroupMarksApart.marks(marching, centre, dest)
	for i in marching.size():
		marching[i].deploy_facing = fronts[i][0]
		marching[i].ordered_facing = fronts[i][1]
		marching[i].march_front = fronts[i][2]
	return marks


## Take the orders on their way a tick further, and carry out those that have reached their men.
func _carry_orders(delta: float) -> void:
	if _dispatch == null:
		return
	for team in _dispatch.posts:
		var army: Array = _team_roster(team)
		var heir: Unit = GeneralInRanks.keep(army, order_carriage["general_stands"][team],
				_dispatch.posts[team])
		if heir != null:
			_news_of_fall.begin(team, _dispatch.posts[team])
			general_killed_or_routed.emit(team, heir, "killed")
			if _hud != null and (team == 0 or all_teams_control):
				_hud.flash_message("Your general has fallen. The officer of %s takes over." % heir.unit_name)
		_news_of_fall.step(team, army, order_carriage, delta)
		_dispatch.posts[team] = GeneralPost.now(army, _dispatch.posts[team])
	for order in _dispatch.step(delta, _unit_by_uid, _team_units):
		var cmd: Dictionary = order["cmd"]
		if cmd.has("directive"):
			if cmd["directive"] == SIGNAL_TO_GO:
				_standing_instructions.heard[int(cmd["units"][0])] = true
			elif cmd["directive"].get("type", "") in CallsForHelp.ANSWERS:
				_calls[int(order["team"])].hear(int(cmd["units"][0]), cmd["directive"]["type"])
			elif int(order["team"]) == 0:
				if _own_general.word.sent.has(int(cmd["units"][0])):   # the player may have taken him back
					_own_general.word.held[int(cmd["units"][0])] = cmd["directive"]
			else:
				_held_directives.held[int(cmd["units"][0])] = cmd["directive"]
				_officers_view.hear(int(cmd["units"][0]), cmd["foes"])
		elif not cmd.has("cancels"):
			var stances: Dictionary = {}
			for uid in order["keep_stance"]:
				var kept: Unit = _unit_by_uid(int(uid))
				stances[kept] = [kept.order_mode, kept.knockback_push_indefinite]
			_apply_order_cmd(cmd, false)
			for kept: Unit in stances:
				kept.order_mode = stances[kept][0]
				kept.knockback_push_indefinite = stances[kept][1]
		else:
			# A replay leaves "frontage" out of a cancellation of the current order, 0.
			cmd["frontage"] = OrderParcel.find_order(_unit_by_uid(int(cmd["units"][0])), cmd["cancels"],
					int(cmd.get("frontage", 0)))
			_apply_order_cmd(cmd, false)
	for news in _word.step(delta, _dispatch.posts, order_carriage):
		var from: Unit = _unit_by_uid(int(news["from"]))
		if news.has("say"):
			_hear(int(news["from"]), news["who"], news["say"])
		elif news.has("ask"):
			_calls[int(news["team"])].pleas.append(int(news["from"]))
		elif from != null:   # the inbox holds each unit's latest answer, and a unit that is gone has none
			ai_report_inbox.receive(OrderOutcomeReport.create(
					from, news["report"][0], news["report"][1], news["report"][2]))
	_messengers.show_orders(_dispatch.carried, _unit_by_uid, fog_team if is_fog_active() else -1,
			_word.riders, _dispatch.posts)
	var generals: Dictionary = {}
	for team: int in _dispatch.posts:
		if (not is_fog_active() or team == fog_team) and not _team_roster(team).is_empty():
			generals[team] = _dispatch.posts[team]
	_messengers.show_generals(generals)


## Of `all_units` (what the enemy's units see), those his general knows of: his own, and the foes he has
## had word of. With no fog, or where orders arrive at once, he knows of them all.
func _known_to_enemy_general(all_units: Array) -> Array:
	if _dispatch == null:
		return all_units
	if not is_fog_active():
		_word.opened = false   # should the fog come on, he starts from what is then in view
		return all_units
	var own: Array = all_units.filter(func(u: Unit) -> bool: return u.team == 1)
	var foes: Array = all_units.filter(func(u: Unit) -> bool: return u.team != 1)
	return own + _word.sight(1, own, foes, _dispatch.posts[1],
			func(from: Vector2, reach: float, at: Vector2) -> bool:
				return PerceptionRef.perceives(from, reach, at, terrain, _sight_path_field))


## What the enemy's unit leaders act on: their general's `directives` themselves where orders arrive
## at once, else what each last had from him, with a messenger sent to every one whose task changed. The
## messenger tells him too of the foes the general knows of (`known`).
func _directives_heard(units: Array, directives: Dictionary, known: Array) -> Dictionary:
	if _dispatch == null:
		return directives
	var moved: float = float(order_carriage["changed_mind"])
	var foes: Array = OfficersView.foes_in(known, 1)
	if not is_fog_active():
		_officers_view.opened = false   # should the fog come on, each starts from what is then in view
	elif not _officers_view.opened:
		_officers_view.opened = true
		for u: Unit in units:
			_officers_view.hear(u.uid, foes)
	var news: Dictionary = _held_directives.changed(units, directives, moved)
	if is_fog_active() and not foes.is_empty():
		for u: Unit in _officers_view.to_be_told(units, _held_directives.held, _held_directives.sent,
				known, _in_own_sight):
			news[u.uid] = {}
	for uid in news:
		_dispatch.send({"cmd": {"units": [uid], "target": -1, "directive": news[uid], "foes": foes},
				"to": [uid]}, 1, [], units)
	return _held_directives.held


## Give the officers `uids` of the enemy's `units` the signal to go as they were told beforehand
## (StandingInstructions). They know what it means, so a trumpet or a flag can say it, and it waits for
## no rider already on his way to them.
func _sound_signal(uids: Array, units: Array) -> void:
	for uid in uids:
		if _dispatch == null:
			_standing_instructions.heard[uid] = true
		else:
			_dispatch.send({"cmd": {"units": [uid], "target": -1, "directive": SIGNAL_TO_GO},
					"to": [uid]}, 1, [OrderCarriage.Reading.FLAG, OrderCarriage.Reading.TRUMPET], units)


## Whether `u` has `other` in its own sight.
func _in_own_sight(u: Unit, other: Unit) -> bool:
	return PerceptionRef.perceives(u.position, PerceptionRef.observer_range(u), other.position,
			terrain, _sight_path_field)


## The formation `u` stands in, or the one it was last ordered into when that word is still on its way.
func ordered_formation(u: Unit) -> int:
	return int(_last_sent(u, "formation").get("formation", u.formation_mode))


## The files `u` stands in, or was last ordered into, as ordered_formation.
func ordered_frontage(u: Unit) -> int:
	return int(_last_sent(u, "frontage").get("frontage", UnitFormation.frontage(u)))


## Whether `u` relieves its ranks, or was last told to, as ordered_formation.
func ordered_rank_relief(u: Unit) -> bool:
	var last: Dictionary = _last_sent(u, "rank relief")
	return u.rank_relief if last.is_empty() else int(last["frontage"]) == RankRelief.ON


## The weapon `u` has in hand, or was last told to take up, as ordered_formation.
func ordered_weapon(u: Unit) -> int:
	return int(_last_sent(u, "weapon").get("mode", u.weapon_type_id))


## The ground a file takes in ordered_formation.
func _ordered_file_pitch(u: Unit) -> float:
	if _last_sent(u, "formation").is_empty():
		return u.file_pitch_wu()
	return u.file_pitch * UnitRef.spacing_scale_for_mode(ordered_formation(u))


func _ordered_anchor_offset(u: Unit) -> float:
	var last: Dictionary = _last_sent(u, "frontage")
	return u.unmirrored_anchor_offset() if last.is_empty() else float(last.get("anchor_offset", 0.0))


func _last_sent(u: Unit, matter: String) -> Dictionary:
	return {} if _dispatch == null else _dispatch.last_sent(u.uid, matter, _pending_orders)


## Called by SelectionManager when the player issues a right-click order. The order
## is queued for the next physics tick (which records it for replay) and applied
## immediately so it takes effect with no input latency and the order overlay
## reflects the new destination right away — including while paused, when the tick
## that drains _pending_orders isn't running. _apply_order_live tags it so the tick
## records it without a second apply, keeping live and replayed orders on one
## deterministic path with exactly-once application.
func enqueue_order(uids: Array, world_pos: Vector2, target_uid: int,
		order_mode: int = OrderMode.NORMAL,
		group_attack: int = GroupAttackMode.FOCUSED,
		gait: int = -1,
		knockback_indefinite: bool = false,
		reinforce: int = ReinforceAxis.NONE, on_signal: bool = false, abreast: Array = []) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	var cmd := {
		"units": uids,
		"x": world_pos.x,
		"y": world_pos.y,
		"target": target_uid,
		"mode": order_mode,
		"group_attack": group_attack,
		"gait": gait,
		"knockback_indefinite": knockback_indefinite,
		"reinforce": reinforce,
		"on_signal": on_signal,
		"abreast": abreast,
	}
	_pending_orders.append(cmd)
	# A waypoint append is tick-authoritative (its point is derived from positions at
	# the tick, matching replay), so leave it untagged and let the tick apply it once.
	# Every other order applies live now and is tagged so the tick won't repeat it. Where a messenger
	# takes the order, a waypoint is only sent for (_apply_order_live), like any other.
	if target_uid != ORDER_APPEND_WAYPOINT or _dispatch != null:
		_apply_order_live(cmd)
	else:
		_taken_from_you(cmd)


## Give the signal to those of `uids` that wait for one. Returns whether any did.
func enqueue_signal(uids: Array) -> bool:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return false
	var waiting: Array = uids.filter(func(uid: int) -> bool:
		var u: Unit = _unit_by_uid(uid)
		return u != null and waits_for_signal(u))
	if waiting.is_empty():
		return false
	var cmd := {"units": waiting, "x": 0.0, "y": 0.0, "target": ORDER_ON_SIGNAL, "mode": OrderMode.NORMAL}
	_pending_orders.append(cmd)
	_apply_order_live(cmd)
	return true


## Change the formation mode for a set of units. Recorded so replays stay exact.
func enqueue_formation(uids: Array, formation: int) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	var cmd := {
		"units": uids,
		"x": 0.0,
		"y": 0.0,
		"target": ORDER_FORMATION_ONLY,
		"mode": OrderMode.NORMAL,
		"formation": formation,
	}
	_pending_orders.append(cmd)
	_apply_order_live(cmd)


## Change the durable stance of a set of units in place -- no movement, no target: the
## order_mode (`stance` >= 0; -1 leaves it unchanged) and/or the intra-unit rank-relief
## mode (`rank_relief`, a RankRelief value; LEAVE keeps each unit's setting). Recorded so
## replays stay exact. No gesture drives this yet -- the stance hotkeys still arm a mode
## for the NEXT move/attack order -- but the order path exists so the mode layer is
## reachable from the same recorded, exactly-once dispatch as every other command.
## `knockback_indefinite` is KNOCKBACK_FOCUS's own per-order push-distance parameter (see
## Unit.knockback_push_indefinite): false pushes a struck body just clear of the battle
## line, true pushes it much further. Ignored for every other stance.
func enqueue_stance(uids: Array, stance: int = -1, rank_relief: int = RankRelief.LEAVE,
		knockback_indefinite: bool = false) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	var cmd := {
		"units": uids,
		"x": 0.0,
		"y": 0.0,
		"target": ORDER_STANCE_ONLY,
		"mode": stance,
		"frontage": rank_relief,
		"knockback_indefinite": knockback_indefinite,
	}
	_pending_orders.append(cmd)
	_apply_order_live(cmd)


## Re-equip a set of units to `weapon_type_id` (a LoadoutRegistry weapon id) mid-battle:
## docs/soldier-loadout-design.md phase 4. Each unit rewrites its per-soldier weapon ids,
## its unit-level type, and its derived reach (Unit.equip_weapon), so strike-time combat
## and the engaged-tier depth follow the new type from the next tick.
##
## One id is issued for the whole selection, and a selection is filtered only by team and
## liveness -- a box-select can hold Infantry beside Cavalry. So the id is refused per-unit
## by equip_weapon, which accepts only a weapon that unit's own soldiers actually carry,
## and a mixed selection switches exactly the units the id is genuinely valid for while
## leaving the rest on what they were holding. Refusing there rather than here keeps that
## invariant true for the replayed order path too, not just this live one.
func enqueue_switch_weapon(uids: Array, weapon_type_id: int) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	var cmd := {
		"units": uids,
		"x": 0.0,
		"y": 0.0,
		"target": ORDER_SWITCH_WEAPON,
		"mode": weapon_type_id,
	}
	_pending_orders.append(cmd)
	_apply_order_live(cmd)


## Widen (delta > 0) or narrow (delta < 0) the frontage of a set of units by
## `delta` files each. Each unit steps from its OWN current frontage to an absolute
## target (so a mixed selection keeps its relative widths), emitting one command per
## unit. The absolute (not relative) target is recorded so replays stay exact and
## keeps the command safe to re-derive from any starting frontage.
##
## `anchor` (UnitFormation.Anchor) picks which flank stays fixed, exactly as on
## enqueue_file_double: CENTRE (default -- the [ / ] keyboard resize) widens/narrows
## symmetrically and RE-CENTRES the block, discarding any earlier anchor shift; LEFT/
## RIGHT hold that edge in place so the whole width change lands on the opposite
## flank (the grip drag-resize anchors the flank opposite the grabbed grip this way,
## so dragging a grip moves only that grip's own edge). A LEFT/RIGHT anchor composes
## anchor_shift on top of the unit's CURRENT offset rather than replacing it, for the
## same reason enqueue_file_double does -- anchor_shift only ever computes one step
## from a centred block, so treating it as absolute across repeated anchored resizes
## would let the held flank drift.
func enqueue_frontage(uids: Array, delta: int,
		anchor: int = UnitFormation.Anchor.CENTRE) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	for uid in uids:
		var u: Unit = _unit_by_uid(int(uid))
		if u == null:
			continue
		var current: int = ordered_frontage(u)
		var files: int = clampi(current + delta, 1, maxi(1, u.max_soldiers))
		var anchor_offset: float = 0.0
		if anchor != UnitFormation.Anchor.CENTRE:
			anchor_offset = _ordered_anchor_offset(u) + UnitFormation.anchor_shift(
					current, files, _ordered_file_pitch(u), anchor)
		var cmd := {
			"units": [uid],
			"x": 0.0,
			"y": 0.0,
			"target": ORDER_FRONTAGE_ONLY,
			"mode": OrderMode.NORMAL,
			"frontage": files,
			"anchor_offset": anchor_offset,
		}
		_pending_orders.append(cmd)
		_apply_order_live(cmd)


## Arrow-key nudge: order each unit a small fixed-distance drill step to its own
## `dir` (LEFT / RIGHT side-step, BACK back-step, or FORWARD forward-step), holding
## facing throughout.
## Recorded (the direction rides the frontage field) so replays reproduce it, and
## applied immediately for zero-latency feedback like every other order.
func enqueue_nudge(uids: Array, dir: int) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	if uids.is_empty():
		return
	var cmd := {
		"units": uids,
		"x": 0.0,
		"y": 0.0,
		"target": ORDER_NUDGE,
		"mode": OrderMode.NORMAL,
		"frontage": dir,
	}
	_pending_orders.append(cmd)
	_apply_order_live(cmd)


## File-doubling maneuvers (duplicatio / explicatio): reshape each unit's frontage by
## a whole factor instead of a single file. `direction` > 0 is EXPLICATIO -- each file
## splits and the rear half steps out laterally, doubling the frontage and halving the
## depth (UnitFormation.widened_files, capped at a single rank). `direction` < 0 is
## DUPLICATIO -- alternate files tuck in behind their neighbours, halving the frontage
## and doubling the depth (UnitFormation.narrowed_files, floored at one column). Each
## reshaped width is resolved per unit from its OWN current frontage and emitted as the
## same absolute ORDER_FRONTAGE_ONLY command the [ / ] resize uses, so the soldier bodies
## ease into the reshaped slots at velocity (no teleport) and the maneuver rides the
## replay stream exactly like a manual resize.
##
## `anchor` (UnitFormation.Anchor) picks which flank stays fixed: CENTRE (default) is
## the plain symmetric widen/narrow above -- and RE-CENTRES the block, discarding any
## earlier anchor shift, exactly like the pre-existing [ / ] resize always has; LEFT/
## RIGHT hold that edge in place and let the whole width change land on the opposite
## flank -- an asymmetric explicatio/duplicatio for when a flank must stay pinned to
## terrain or a neighbour. `anchor_shift` always computes the shift a SINGLE widen from
## a centred block needs, so a LEFT/RIGHT anchor composes it on top of the unit's
## CURRENT offset (unit.frontage_anchor_offset) rather than replacing it -- otherwise a
## second anchored widen on the same unit would recompute the shift as if starting from
## centre and the "held" flank would jump. The resulting absolute offset is carried on
## the same command, so re-applying it on the tick is idempotent and it rides the replay
## stream exactly like the centred maneuver.
##
## A widen is an explicatio drill, `drill` (UnitFormation.ExplicatioDrill): the half-file
## drill unless the caller names another, read as `side` (UnitFormation.ExplicatioSide, the side
## of each file its interval opens on) and `ground` (UnitFormation.ExplicatioGround, whether the
## line keeps its pitch or its ground), outward and lengthening unless the caller names others.
## A narrow of a unit whose files an explicatio dealt, with a `drill` other than NONE, undoes that
## explicatio (Unit.explicatio_undoable): it records the drill the men's roles say was done
## (Unit.explicatio_undo_drill), not `drill`, and ignores `side`, `ground` and the flank: it
## stands on the flank the explicatio held. Any other narrow ignores all three. A widen on the
## same ground is not issued to a unit that has no closer order of spacing to take
## (Unit.denser_formation_mode): it cannot keep its ground. `march` (DuplicatioMarch.Reading) is
## how the men who went up march back when a narrow undoes an explicatio, walking unless the
## caller names the countermarch; every other order ignores it.
func enqueue_file_double(uids: Array, direction: int,
		anchor: int = UnitFormation.Anchor.CENTRE,
		drill: int = UnitFormation.ExplicatioDrill.HALF_FILE,
		side: int = UnitFormation.ExplicatioSide.OUTWARD,
		ground: int = UnitFormation.ExplicatioGround.LENGTHEN,
		march: int = DuplicatioMarch.Reading.WALK,
		opening: int = ExplicatioOpening.Reading.TOGETHER,
		close_order: int = CloseOrderDrill.Reading.OPEN_FIRST) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK or direction == 0:
		return
	for uid in uids:
		var u: Unit = _unit_by_uid(int(uid))
		if u == null:
			continue
		var drilled: bool = drill != UnitFormation.ExplicatioDrill.NONE \
				and (direction > 0 or u.explicatio_undoable())
		var closed: bool = drilled and u.drill_in_close_order(direction)
		if closed and close_order == CloseOrderDrill.Reading.REFUSE:
			_say_drill_refusal(CloseOrderDrill.refusal(
					"explicatio" if direction > 0 else "duplicatio"), u)
			continue   # refused in close order (CloseOrderDrill)
		# A block that opens out first does the drill from open order.
		var start_mode: int = UnitRef.FORMATION_LOOSE if closed else ordered_formation(u)
		var same_ground: bool = direction > 0 and drill != UnitFormation.ExplicatioDrill.NONE \
				and ground == UnitFormation.ExplicatioGround.SAME_GROUND
		if same_ground and UnitRef.denser_formation_mode(start_mode) < 0:
			continue
		var current: int = ordered_frontage(u)
		var files: int
		if direction > 0:
			files = UnitFormation.widened_files(u.soldiers, current)
		else:
			files = UnitFormation.narrowed_files(current)
		files = clampi(files, 1, maxi(1, u.max_soldiers))
		var spacing: float = _ordered_file_pitch(u)
		var anchor_offset: float
		if anchor == UnitFormation.Anchor.CENTRE:
			anchor_offset = 0.0
		else:
			anchor_offset = _ordered_anchor_offset(u) \
				+ UnitFormation.anchor_shift(current, files, spacing, anchor)
		var cmd := {
			"units": [uid],
			"x": 0.0,
			"y": 0.0,
			"target": ORDER_FRONTAGE_ONLY,
			"mode": OrderMode.NORMAL,
			"frontage": files,
			"anchor_offset": anchor_offset,
		}
		# A widen is an explicatio drill (Unit.set_frontage), not a plain resize to that width.
		# It carries the flank it holds (UnitFormation.Anchor), the order's own choice, not one read
		# off the offset, which a held widen before it leaves standing.
		if direction > 0 and drill != UnitFormation.ExplicatioDrill.NONE:
			cmd["explicatio"] = drill
			if anchor != UnitFormation.Anchor.CENTRE:
				cmd["explicatio_held"] = anchor
			if side != UnitFormation.ExplicatioSide.OUTWARD:
				cmd["explicatio_side"] = side
			if ground != UnitFormation.ExplicatioGround.LENGTHEN:
				cmd["explicatio_ground"] = ground
			if opening != ExplicatioOpening.Reading.TOGETHER:
				cmd["explicatio_opening"] = opening
		# A narrowing of a block an explicatio dealt is that explicatio in reverse (Unit.
		# explicatio_undoable), standing on the flank and keeping the ground its explicatio kept;
		# any other narrowing records as it always has.
		elif direction < 0 and drill != UnitFormation.ExplicatioDrill.NONE \
				and u.explicatio_undoable():
			cmd["explicatio"] = u.explicatio_undo_drill()
			if march != DuplicatioMarch.Reading.WALK:
				cmd["duplicatio_march"] = march
		if drilled and close_order != CloseOrderDrill.Reading.OPEN_FIRST:
			cmd["close_order"] = close_order
		_pending_orders.append(cmd)
		_apply_order_live(cmd)


## Wheel (circumductio): each selected unit swings 90° about a fixed flank file (`dir` = -1
## wheel-left / +1 wheel-right). The direction rides in the "x" field. Recorded so replays
## reproduce the arc — a wheel moves the regiment, which the sim reads (see ORDER_WHEEL).
func enqueue_wheel(uids: Array, dir: int) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	var cmd := {
		"units": uids,
		"x": float(dir),
		"y": 0.0,
		"target": ORDER_WHEEL,
		"mode": OrderMode.NORMAL,
	}
	_pending_orders.append(cmd)
	_apply_order_live(cmd)


## Every man of each selected unit turns where he stands, `way` (TurnInPlace). See ORDER_TURN_IN_PLACE.
func enqueue_turn_in_place(uids: Array, way: int) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	var cmd := {
		"units": uids,
		"x": float(way),
		"y": 0.0,
		"target": ORDER_TURN_IN_PLACE,
		"mode": OrderMode.NORMAL,
	}
	_pending_orders.append(cmd)
	_apply_order_live(cmd)


## Countermarch (exelismos): each selected unit reverses which end of its block faces the
## enemy, each file going round on itself, in `variant` (Unit.CountermarchVariant), which
## rides in the "x" field. Recorded so replays reproduce it -- see ORDER_COUNTERMARCH.
## `close_order` (CloseOrderDrill.Reading) is what it does from close order, where the files
## cannot march through each other: open out first (the default), or refuse; omitted from the
## command at the default.
func enqueue_countermarch(uids: Array, variant: int,
		close_order: int = CloseOrderDrill.Reading.OPEN_FIRST) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	var cmd := {
		"units": uids,
		"x": float(variant),
		"y": 0.0,
		"target": ORDER_COUNTERMARCH,
		"mode": OrderMode.NORMAL,
	}
	if close_order != CloseOrderDrill.Reading.OPEN_FIRST:
		cmd["close_order"] = close_order
	_pending_orders.append(cmd)
	_apply_order_live(cmd)


## Quarter-turn -> explicatio combo: each selected unit quarter-turns in place to `dir`'s
## side (-1 left / +1 right, the Q/E drill's own convention, riding in the "x" field) and
## then doubles the frontage it presents after the turn. Recorded so replays reproduce
## the reshape -- see ORDER_TURN_EXPLICATIO. Unit.quarter_turn_explicatio() derives the
## whole chain from each unit's own live state, so no per-unit geometry is computed here.
## `close_order` (CloseOrderDrill.Reading) is what the widen does if the turned block stands in
## close order: open out first (the default), or refuse; omitted from the command at the default.
func enqueue_turn_explicatio(uids: Array, dir: int,
		close_order: int = CloseOrderDrill.Reading.OPEN_FIRST) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK or dir == 0:
		return
	var cmd := {
		"units": uids,
		"x": float(dir),
		"y": 0.0,
		"target": ORDER_TURN_EXPLICATIO,
		"mode": OrderMode.NORMAL,
	}
	if close_order != CloseOrderDrill.Reading.OPEN_FIRST:
		cmd["close_order"] = close_order
	_pending_orders.append(cmd)
	_apply_order_live(cmd)


## Disengage and step back: each selected friendly unit currently in melee
## breaks contact and steps back a short, fixed distance, holding facing. Unlike
## enqueue_wheel/enqueue_countermarch, no per-unit geometry needs computing here --
## Unit.disengage() derives the step entirely from each unit's own live facing, so this
## just names which units to try it on. Recorded (same reasoning as ORDER_WHEEL: it moves
## the regiment, which the sim reads) and applied immediately for zero-latency feedback
## like every other order.
func enqueue_disengage(uids: Array) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	if uids.is_empty():
		return
	var cmd := {
		"units": uids,
		"x": 0.0,
		"y": 0.0,
		"target": ORDER_DISENGAGE,
		"mode": OrderMode.NORMAL,
	}
	_pending_orders.append(cmd)
	_apply_order_live(cmd)


## Disengage with sacrifice: a rearguard detachment stays engaged to delay the enemy
## while the surviving main body retreats.
func enqueue_disengage_with_sacrifice(uids: Array) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	if uids.is_empty():
		return
	var cmd := {
		"units": uids,
		"x": 0.0,
		"y": 0.0,
		"target": ORDER_DISENGAGE_SACRIFICE,
		"mode": OrderMode.NORMAL,
	}
	_pending_orders.append(cmd)
	_apply_order_live(cmd)


## World-space offset for a nudge of `dir` given a unit's `facing`. LEFT / RIGHT
## are perpendicular to facing (a side-step); BACK is straight opposite facing (a
## back-step); FORWARD is straight along facing (a forward step). Each is
## NUDGE_DISTANCE long. Pure/static so it's unit-testable.
static func nudge_offset(facing: Vector2, dir: int) -> Vector2:
	var fwd: Vector2 = facing.normalized() if facing.length_squared() > 0.0001 else Vector2.UP
	var perp := Vector2(-fwd.y, fwd.x)   # unit's right-hand side in world space
	match dir:
		NudgeDir.LEFT:
			return -perp * NUDGE_DISTANCE
		NudgeDir.RIGHT:
			return perp * NUDGE_DISTANCE
		NudgeDir.BACK:
			return -fwd * NUDGE_DISTANCE
		NudgeDir.FORWARD:
			return fwd * NUDGE_DISTANCE
		_:
			return Vector2.ZERO


## Drag-to-form-up: move a single unit to `center` and deploy it there facing
## `face` (radians) with `frontage` files -- the front rank ends up along the
## dragged flank line. A plain move order (target -1) carrying the extra face +
## frontage, recorded so replays reproduce the deploy.
##
## `form_up_group`: the shared id every per-unit order from the SAME multi-unit drag-line
## command carries (SelectionManager._issue_form_up), so _apply_order_cmd can tag each
## resulting order's `parent` at the same FORM_UP group node -- see `_form_up_groups`
## above. -1 (the default) means this deploy isn't part of a group -- a single-unit
## form-up drag, unaffected by any of this and identical to before this field existed.
##
## `line_index`: the persistent line-membership index (Unit.line_index) to record on each
## unit as part of this deploy -- LINE_INDEX_UNCHANGED (-1, the default) leaves each unit's
## existing line_index alone, so a plain drag that doesn't track lines can't silently demote
## a reserve-line unit back to the front line. Pass a real (>= 0) index -- 0 for the front
## line, 1+ for a reserve line -- only when the caller actually means to (re)assign one, e.g.
## the checkerboard/tray-grid deploy slices.
func enqueue_form_up(uids: Array, center: Vector2, face: float, frontage: int,
		order_mode: int = OrderMode.NORMAL, knockback_indefinite: bool = false,
		form_up_group: int = -1, line_index: int = LINE_INDEX_UNCHANGED, on_signal: bool = false,
		abreast: Array = []) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	var cmd := {
		"units": uids,
		"x": center.x,
		"y": center.y,
		"target": -1,
		"mode": order_mode,
		"frontage": frontage,
		"face": face,
		"knockback_indefinite": knockback_indefinite,
		"line": line_index,
		"on_signal": on_signal,
		"abreast": abreast,
	}
	if form_up_group >= 0:
		cmd["form_up_group"] = form_up_group
	_pending_orders.append(cmd)
	_apply_order_live(cmd)


## Set the durable per-unit walk_advance, reform_before_move, file_major_reform_mode, and/or
## line_index fields on a set of units in place -- no movement, no target (mirrors enqueue_stance's
## shape). walk_advance_toggle/reform_toggle are each a UnitSettingToggle (LEAVE keeps each
## unit's current value; ON/OFF write it); file_major_reform_mode_toggle is
## REFORM_MODE_TOGGLE_LEAVE (-1, keeps each unit's current mode) or a Unit.ReformMode ordinal
## (0/1/2) to write -- a plain on/off doesn't fit a 3-value mode, see REFORM_MODE_TOGGLE_LEAVE's
## own doc comment; line_index is LINE_INDEX_UNCHANGED (-1, keeps each unit's current line) or
## a row index (>= 0) to assign; press_in_toggle writes whether they press in among friends who fight
## across their way (ON) or wait behind them (OFF). So a mixed selection's untouched setting is never forced to
## one value. Recorded so replays stay exact: unlike the old order-baked "walk_advance"/"reform"
## cmd fields this replaces, these are genuine persistent unit state a mid-battle change can
## affect, so the setting itself -- not just its downstream effect -- has to ride the replay
## stream, the same way enqueue_stance's rank-relief toggle already does.
func enqueue_unit_settings(uids: Array, walk_advance_toggle: int = UnitSettingToggle.LEAVE,
		reform_toggle: int = UnitSettingToggle.LEAVE,
		file_major_reform_mode_toggle: int = REFORM_MODE_TOGGLE_LEAVE,
		line_index: int = LINE_INDEX_UNCHANGED,
		press_in_toggle: int = UnitSettingToggle.LEAVE) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	if uids.is_empty():
		return
	if walk_advance_toggle == UnitSettingToggle.LEAVE and reform_toggle == UnitSettingToggle.LEAVE \
			and file_major_reform_mode_toggle == REFORM_MODE_TOGGLE_LEAVE \
			and line_index == LINE_INDEX_UNCHANGED and press_in_toggle == UnitSettingToggle.LEAVE:
		return
	var cmd := {
		"units": uids,
		"x": 0.0,
		"y": 0.0,
		"target": ORDER_UNIT_SETTINGS_ONLY,
		"mode": OrderMode.NORMAL,
		"walk_advance_toggle": walk_advance_toggle,
		"reform_toggle": reform_toggle,
		"file_major_reform_mode_toggle": file_major_reform_mode_toggle,
		"line": line_index,
		"press_in_toggle": press_in_toggle,
	}
	_pending_orders.append(cmd)
	_apply_order_live(cmd)


## Battle AI phase 4 (docs/battle-ai-design.md): delegate (group_id >= 0) or revoke
## (Unit.UNDELEGATED) player-controlled units to/from an AI subcommander group. Mirrors
## enqueue_unit_settings's shape -- a durable per-unit toggle, no movement, no target -- and
## reuses the existing "frontage" field to carry the group id, so the replay format is
## unchanged (the same reuse ORDER_STANCE_ONLY/ORDER_NUDGE already make of that field for
## their own, equally unrelated, per-sentinel-type payload). Recorded (like
## enqueue_unit_settings) since delegation is genuine persistent unit state a mid-battle
## toggle changes -- unlike the AI's own resulting orders, which are re-derived on replay and
## never recorded (see Battle._run_player_delegated_ai / _apply_order_cmd's own from_player
## parameter).
##
## Encoded as group_id + 1, NOT the raw group_id: Replay.record_order OMITS "frontage" from
## the recorded entry whenever the value is exactly 0 (its own "old replays stay compact"
## convention -- see its doc comment), and a bare 0 group id is a perfectly legitimate
## delegation target here (Ctrl+Shift+0), not a spare sentinel slot -- the same "0 is a real
## value, not LEAVE" hazard REFORM_MODE_TOGGLE_LEAVE's own comment names for exactly this
## reason. Shifting by 1 makes every real group id (0-9) round-trip through record/replay as
## a nonzero, always-recorded "frontage" (1-10), while UNDELEGATED (-1) shifts to 0 -- which
## is what an omitted key already decodes back to via _apply_order_cmd's own
## `cmd.get("frontage", 0)`, so a revoke needs no explicit recorded entry at all. See
## _apply_order_cmd's ORDER_DELEGATION_ONLY branch for the matching decode.
## `task` is what their officer is to do there (OfficersTask.Task). It rides in "mode", which a delegation has no
## other use for.
func enqueue_delegation(uids: Array, group_id: int, task: int = OfficersTask.Task.AS_HE_SEES_FIT) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	if uids.is_empty():
		return
	var cmd := {
		"units": uids,
		"x": 0.0,
		"y": 0.0,
		"target": ORDER_DELEGATION_ONLY,
		"mode": task,
		"frontage": group_id + 1,
	}
	_pending_orders.append(cmd)
	_apply_order_live(cmd)


## The number of an officer who leads none of the player's units yet, from 1 up, or 0 when all ten do.
func officer_to_spare() -> int:
	var busy: Array = _team_roster(0).map(func(u: Unit) -> int: return u.player_group_id)
	for group in range(1, OwnGeneral.GROUP):
		if not busy.has(group):
			return group
	return 0


## Enqueue an order-cancellation command for the given units. Recorded so replays reproducible
## cancel queued orders or active maneuvers at the exact tick they were issued.
func enqueue_cancel_order(uids: Array, order_index: int) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	if uids.is_empty():
		return
	var cmd := {
		"units": uids,
		"x": 0.0,
		"y": 0.0,
		"target": ORDER_CANCEL_ONLY,
		"mode": OrderMode.NORMAL,
		"frontage": order_index,
	}
	_pending_orders.append(cmd)
	_apply_order_live(cmd)


## Apply one order (move or attack) to its units. Shared by live play and playback so both
## produce identical results. `from_player` distinguishes a genuine player-issued command (the
## default -- every enqueue_* call and every recorded order drained from the replay stream)
## from an AI-issued one (Battle._run_enemy_ai / _run_player_delegated_ai pass false): a
## player order to a delegated unit always overrides its subcommander's directive (the design
## doc's phase-4 "take manual control back at any time" contract), but the AI's OWN orders for
## a unit it was just delegated must not immediately un-delegate it again on the very same
## tick. See Unit.player_group_id's own doc comment.
##
## An order reads no man's reach marks as it is applied (ManContact.applying_order): a live order
## is applied between two physics frames, on the last tick's marks, and one that waits for the tick
## (a waypoint, an older replay's orders) at its top, before this tick's are filled, so the two
## would read different marks. It measures between the regiments instead, as orders did before
## contact was read off the men. A unit takes the men up again from the marks once it acts.
func _apply_order_cmd(cmd: Dictionary, from_player: bool = true) -> void:
	var was_applying: bool = ManContact.applying_order
	ManContact.applying_order = true
	_apply_to_a_line(cmd, from_player)
	ManContact.applying_order = was_applying


## Carry out `cmd`, and tell each unit that takes it as a march whom it marches in line with (MarchInLine).
func _apply_to_a_line(cmd: Dictionary, from_player: bool) -> void:
	var line: Array = cmd.get("abreast", [])
	var had: Dictionary = {}
	if not line.is_empty():
		for uid in cmd["units"]:
			var u: Unit = _unit_by_uid(int(uid))
			if u != null:
				had[u] = u.orders.back() if not u.orders.is_empty() else null
	_apply_order_cmd_unmarked(cmd, from_player)
	for u: Unit in had:
		if not u.orders.is_empty() and u.orders.back() != had[u] and u.orders.back().type == Order.Type.MOVE:
			u.orders.back().abreast = line.duplicate()


## In distributed attack mode, pre-sort all live enemies by proximity to the clicked
## target so each ordered unit gets its own assignment. Ties broken by uid for replay
## determinism. Falls back to focused (all share target_unit) when the list is empty.
func _foes_to_share(cmd: Dictionary, target_unit: Unit) -> Array:
	var attack_targets: Array = []
	if cmd.get("group_attack", GroupAttackMode.FOCUSED) != GroupAttackMode.DISTRIBUTED \
			or target_unit == null:
		return attack_targets
	# The ordering team's own perception gates every candidate here EXCEPT target_unit
	# itself, which is exempt: it was explicitly selected (a player click SelectionManager
	# already filtered to a visible enemy, or an AI decision that resolved its own target
	# through ai_team_perceives), so it is visible by construction. Without this filter, a
	# hidden enemy nearer to the click than target_unit would still take an earlier slot in
	# the proximity sort below and be handed to one of the other ordered units as a fresh,
	# committed ATTACK target -- exactly the fresh-pick-must-be-perceived rule
	# Unit._enemy_is_perceived's own doc comment lists for every other per-unit acquisition
	# site, reached here through the group command layer instead.
	var ordering_team: int = -1
	if not cmd["units"].is_empty():
		var first_ordered: Unit = _unit_by_uid(int(cmd["units"][0]))
		if first_ordered != null:
			ordering_team = first_ordered.team
	# Scan both "units" and "routers" --- a routing (broken or shattered) enemy is
	# still a live, fightable candidate (see UnitTargeting.nearest_enemy's
	# include_routing); it just lives in the other group while fleeing.
	for group in ["units", "routers"]:
		for node in get_tree().get_nodes_in_group(group):
			var candidate: Unit = node as Unit
			if candidate == null or candidate.team != target_unit.team \
					or candidate.state == Unit.State.DEAD:
				continue
			if candidate != target_unit and not ai_team_perceives(ordering_team, candidate):
				continue
			attack_targets.append(candidate)
	var ref_pos: Vector2 = target_unit.position
	attack_targets.sort_custom(func(a: Unit, b: Unit) -> bool:
		var da: float = a.position.distance_squared_to(ref_pos)
		var db: float = b.position.distance_squared_to(ref_pos)
		return da < db if da != db else a.uid < b.uid)
	return attack_targets


## The units whose men sat out the battle's first body step (_on_soldier_tick), bound for the far tier
## unless an order of that tick keeps them close.
var _sat_out: Array = []


## Place the men of any unit `cmd` names that sat out the battle's first body step, each on his slot
## at rest, before the order reads them: a wheel, an about-face or a march to the rear turns the men
## where they stand, and is refused a unit with no men on the field. They take no step this tick. The
## tier pass still takes them off again unless the order keeps the unit close. An order that comes after
## the pass, as the AI's do, finds the unit far and places nobody.
func _place_men_who_sat_out(cmd: Dictionary) -> void:
	for uid in cmd["units"] + [cmd["target"]]:
		var u: Unit = _unit_by_uid(int(uid))
		if u != null and u.tier == FormationTier.CLOSE and _sat_out.has(u):
			_sat_out.erase(u)
			SoldierBodies.seed(u)


## _apply_order_cmd's body, run with the reach marks held off.
func _apply_order_cmd_unmarked(cmd: Dictionary, from_player: bool) -> void:
	if _tick == 0:
		_place_men_who_sat_out(cmd)
	var target_uid: int = int(cmd["target"])
	if from_player and target_uid != ORDER_DELEGATION_ONLY:
		_revoke_delegation(cmd["units"])
	if cmd.get("on_signal", false):
		for told in ([cmd] if cmd.has("settled") else _told_one_by_one(cmd)):
			_signal_orders.hold(told)
		return
	if target_uid == ORDER_ON_SIGNAL:
		for told in _signal_orders.take(cmd["units"]):
			_apply_to_a_line(told, false)
		return
	if target_uid >= -1:   # a fresh march or attack takes the place of what the unit was to do at the signal
		_signal_orders.forget(cmd["units"].filter(
				func(uid) -> bool: return not cmd.get("keep_held", []).has(uid)))
	if target_uid == ORDER_CANCEL_ONLY:
		var idx: int = int(cmd.get("frontage", 0))
		for uid in cmd["units"]:
			var u: Unit = _unit_by_uid(int(uid))
			if u != null and u.state != UnitRef.State.DEAD:
				u.cancel_order_at(idx)
		return
	# Player-delegation-only: write each unit's player_group_id (and, for a fresh delegation,
	# its subcommander_rank_title from the player's own doctrine profile), leaving all
	# movement/formation/stance state untouched. "frontage" is group_id + 1 (see
	# enqueue_delegation's own doc comment for why) -- an omitted key (an old/malformed
	# replay entry) defaults to 0, decoding to UNDELEGATED, the safe fallback.
	if target_uid == ORDER_DELEGATION_ONLY:
		var group_id: int = int(cmd.get("frontage", 0)) - 1
		var doctrine: Dictionary = DoctrineRegistry.doctrine(player_doctrine)
		var rank_title: String = PlayerDelegation.subcommander_rank_title(doctrine)
		for uid in cmd["units"]:
			var u: Unit = _unit_by_uid(int(uid))
			if u == null or u.state == UnitRef.State.DEAD:
				continue
			u.player_group_id = group_id
			if group_id != Unit.UNDELEGATED:
				_signal_orders.forget([u.uid])   # the subcommander gives it its orders now
			u.subcommander_rank_title = rank_title if group_id != Unit.UNDELEGATED else ""
			OfficersTask.tell(u, int(cmd.get("mode", OfficersTask.Task.AS_HE_SEES_FIT)))
		return
	# Formation-change-only: update each unit's formation and separation footprint,
	# leaving all movement and order-mode state untouched.
	if target_uid == ORDER_FORMATION_ONLY:
		var fm: int = int(cmd.get("formation", UnitRef.FORMATION_NORMAL))
		for uid in cmd["units"]:
			var u: Unit = _unit_by_uid(int(uid))
			if u != null:
				u.set_formation(fm)
				u.squared_up_from = int(cmd.get("squared_up_from", Unit.NOT_HIS_SQUARE))
				# Instantaneous mode write: only occupy the queue when the unit is idle.
				# Replacing a live order would interrupt the maneuver/march it drives
				# (phase 2), and the durable mode change is already transcript-visible
				# via the formation field itself.
				if u.current_order == null:
					u.set_current_order(Order.new_formation(fm))
		return
	# Frontage-resize-only: set each unit's file count (and anchor shift, for an
	# asymmetric explicatio/duplicatio or a flank-anchored grip drag -- 0.0 for the
	# plain centred [ / ] resize) to the absolute target, leaving movement and
	# order-mode state untouched. Absolute so re-applying the pending order on the
	# tick is a no-op (idempotent), matching move/formation.
	if target_uid == ORDER_FRONTAGE_ONLY:
		var files: int = int(cmd.get("frontage", 0))
		if files > 0:
			var anchor_offset: float = float(cmd.get("anchor_offset", 0.0))
			var drill: int = int(cmd.get("explicatio", UnitFormation.ExplicatioDrill.NONE))
			var held: int = int(cmd.get("explicatio_held", UnitFormation.Anchor.CENTRE))
			var side: int = int(cmd.get("explicatio_side", UnitFormation.ExplicatioSide.OUTWARD))
			var ground: int = int(cmd.get("explicatio_ground",
					UnitFormation.ExplicatioGround.LENGTHEN))
			var march: int = int(cmd.get("duplicatio_march", DuplicatioMarch.Reading.WALK))
			var opening: int = int(cmd.get("explicatio_opening",
					ExplicatioOpening.Reading.TOGETHER))
			var close_order: int = int(cmd.get("close_order", CloseOrderDrill.Reading.OPEN_FIRST))
			for uid in cmd["units"]:
				var u: Unit = _unit_by_uid(int(uid))
				if u != null:
					u.set_frontage(files, anchor_offset, drill, held, side, ground, march,
							opening, close_order)
					# Same idle-only queue write as the formation branch above.
					if u.current_order == null:
						u.set_current_order(Order.new_frontage(files, anchor_offset))
		return
	# Stance-change-only: write the durable order_mode and/or rank-relief mode on each
	# unit, leaving all movement and formation state untouched. Both are instantaneous
	# mode writes (the write IS the completion), so like the formation branch the queue
	# is only occupied when the unit is idle -- a live order keeps running and the mode
	# change is already transcript-visible via the order_mode / rank_relief fields.
	if target_uid == ORDER_STANCE_ONLY:
		var stance: int = int(cmd.get("mode", -1))
		var rank_toggle: int = int(cmd.get("frontage", RankRelief.LEAVE))
		for uid in cmd["units"]:
			var u: Unit = _unit_by_uid(int(uid))
			if u == null or u.state == UnitRef.State.DEAD:
				continue
			if stance >= 0:
				u.order_mode = stance
				StanceTaken.by(u, stance)
				# KNOCKBACK_FOCUS's own per-order parameter: how far to push a struck body
				# (see Unit.knockback_push_indefinite). Only meaningful for this stance --
				# refreshed every time the stance is (re)issued so the player can pick
				# either variant each time, rather than it being a fixed/global setting.
				if stance == OrderMode.KNOCKBACK_FOCUS:
					u.knockback_push_indefinite = bool(cmd.get("knockback_indefinite", false))
				# A stance carrying no ward is not a guard duty: SUPPORT only arms via a
				# targeted support order, so a bare stance write can't strand the unit in
				# the support tick with no ward (it would revert next think anyway).
				if stance != OrderMode.SUPPORT:
					u.support_target = null
				# Entering cycle-charge drives in first, matching a fresh move/attack order.
				if stance == OrderMode.CYCLE_CHARGE:
					u._forget_cycle_charge()   # the way back is the next run's, noted afresh
			if rank_toggle == RankRelief.ON:
				u.rank_relief = true
			elif rank_toggle == RankRelief.OFF:
				u.rank_relief = false
			if u.current_order == null:
				u.set_current_order(Order.new_stance(stance, rank_toggle))
		return
	# Weapon-switch-only: re-equip each unit to the target weapon type, leaving all
	# movement, formation and stance state untouched. Instantaneous like the stance branch
	# above (the re-equip IS the completion), so the queue is only occupied when the unit
	# is idle -- a live order keeps running and the switch is already transcript-visible
	# through the units' own weapon ids.
	if target_uid == ORDER_SWITCH_WEAPON:
		var weapon_id: int = int(cmd.get("mode", 0))
		for uid in cmd["units"]:
			var u: Unit = _unit_by_uid(int(uid))
			if u == null or u.state == UnitRef.State.DEAD:
				continue
			# Refused for an unregistered id: leave the unit on its current weapon AND
			# leave the queue alone, so a malformed order records as a no-op rather than
			# parking an order that claims a switch which never happened.
			if not u.equip_weapon(weapon_id):
				continue
			if u.current_order == null:
				u.set_current_order(Order.new_switch_weapon(weapon_id))
		return
	# Unit-settings-only: write durable per-unit settings (walk_advance, reform_before_move,
	# file_major_reform_mode, and/or line_index) on each unit, leaving all movement/formation/
	# stance state untouched. Same instantaneous-write shape as the stance branch above, minus
	# any queue/order-tree interaction -- these are unit fields and settings recorded and
	# replayed without an order-tree entry.
	if target_uid == ORDER_UNIT_SETTINGS_ONLY:
		var walk_toggle: int = int(cmd.get("walk_advance_toggle", UnitSettingToggle.LEAVE))
		var reform_toggle: int = int(cmd.get("reform_toggle", UnitSettingToggle.LEAVE))
		var file_major_mode_toggle: int = \
				int(cmd.get("file_major_reform_mode_toggle", REFORM_MODE_TOGGLE_LEAVE))
		var cmd_line: int = int(cmd.get("line", LINE_INDEX_UNCHANGED))
		var press_toggle: int = int(cmd.get("press_in_toggle", UnitSettingToggle.LEAVE))
		for uid in cmd["units"]:
			var u: Unit = _unit_by_uid(int(uid))
			if u == null:
				continue
			if walk_toggle == UnitSettingToggle.ON:
				u.walk_advance = true
			elif walk_toggle == UnitSettingToggle.OFF:
				u.walk_advance = false
			if reform_toggle == UnitSettingToggle.ON:
				u.reform_before_move = true
			elif reform_toggle == UnitSettingToggle.OFF:
				u.reform_before_move = false
			if file_major_mode_toggle != REFORM_MODE_TOGGLE_LEAVE:
				u.file_major_reform_mode = file_major_mode_toggle
			if cmd_line != LINE_INDEX_UNCHANGED:
				u.line_index = cmd_line
			if press_toggle != UnitSettingToggle.LEAVE:
				u.behind_the_fight = BehindTheFight.Way.PRESS_ON if press_toggle == UnitSettingToggle.ON \
						else BehindTheFight.Way.WAIT
		return
	# Arrow-key nudge: each unit steps a small fixed distance to its own side/rear,
	# holding facing (ordered_facing set), leaving stance and formation untouched. A
	# fresh move order, so it clears any queued route. The direction rides "frontage".
	if target_uid == ORDER_NUDGE:
		var dir: int = int(cmd.get("frontage", 0))
		for uid in cmd["units"]:
			var u: Unit = _unit_by_uid(int(uid))
			if u == null or u.state == UnitRef.State.DEAD:
				continue
			# Don't yank a unit out of melee or a rout with a drill step.
			if u.state == UnitRef.State.FIGHTING or u.state == UnitRef.State.ROUTING:
				continue
			var offset: Vector2 = nudge_offset(u.facing, dir)
			if offset == Vector2.ZERO:
				continue
			# Install the order first: set_current_order interrupts any maneuver the old
			# order had in flight (folding a partial in-place turn), and a rear march -- or
			# a queued route, or a REFORM leaf hold -- parked on that order's queue dies with it.
			u.set_current_order(Order.new_nudge(dir))
			u.target_enemy = null
			u.support_target = null
			u.deploy_facing = Vector2.ZERO
			u._reform_on_arrival = false   # a drill step's arrival shouldn't fire a stale reform
			u.ordered_facing = u.facing   # hold facing: side-step / back-step, no pivot
			# Respond (settling the fold) before the write, so the step is validated in
			# the grid the block marches in. A block in contact keeps its fold for now;
			# its re-square, once it is clear, validates the step again
			# (Unit._run_waiting_resquare).
			u.start_order_response()
			u.move_target = u.position + offset
			u.has_move_target = true
		return
	# Wheel: swing each unit 90° about a fixed flank file. The direction rides in "x".
	# Unit.wheel() creates and installs its own WHEEL order (with the swing goal and the
	# captured hinge on it) when the unit stands idle, and no-ops otherwise -- a refused
	# wheel leaves whatever order is running untouched.
	if target_uid == ORDER_WHEEL:
		var wheel_dir: int = int(round(float(cmd["x"])))
		for uid in cmd["units"]:
			var u: Unit = _unit_by_uid(int(uid))
			if u != null:
				MenForADrill.call_out(u, _tick, Replay.seed_value)
				u.wheel(wheel_dir)
		return
	# Every man turns where he stands. Unit.conversio() and quarter_turn() each install their own
	# order when the unit stands idle, and leave a busy one's order alone.
	if target_uid == ORDER_TURN_IN_PLACE:
		var way: int = int(round(float(cmd["x"])))
		for uid in cmd["units"]:
			var u: Unit = _unit_by_uid(int(uid))
			if u == null:
				continue
			MenForADrill.call_out(u, _tick, Replay.seed_value)
			if way == TurnInPlace.ABOUT:
				u.conversio()
			else:
				u.quarter_turn(way)
		return
	# Countermarch: reverse which end of the block faces the enemy via a file countermarch.
	# The variant rides in "x". Unit.countermarch() installs its own order when
	# idle, and no-ops otherwise -- see ORDER_COUNTERMARCH.
	if target_uid == ORDER_COUNTERMARCH:
		var variant: int = int(round(float(cmd["x"])))
		var close_order: int = int(cmd.get("close_order", CloseOrderDrill.Reading.OPEN_FIRST))
		for uid in cmd["units"]:
			var u: Unit = _unit_by_uid(int(uid))
			if u != null:
				MenForADrill.call_out(u, _tick, Replay.seed_value)
				u.countermarch(variant, close_order)
		return
	# Quarter-turn -> explicatio combo: the turn side rides in "x". Unit.
	# quarter_turn_explicatio() builds its own COMBO composite (the turn, then the relative
	# file-double resolved once the turn completes) when idle, and no-ops otherwise -- see
	# ORDER_TURN_EXPLICATIO.
	if target_uid == ORDER_TURN_EXPLICATIO:
		var turn_dir: int = int(round(float(cmd["x"])))
		var turn_close_order: int = int(cmd.get("close_order", CloseOrderDrill.Reading.OPEN_FIRST))
		for uid in cmd["units"]:
			var u: Unit = _unit_by_uid(int(uid))
			if u != null:
				MenForADrill.call_out(u, _tick, Replay.seed_value)
				u.quarter_turn_explicatio(turn_dir, turn_close_order)
		return
	# Disengage and step back: each unit peels off its current fight and steps back a
	# short distance, holding facing. Unit.disengage() creates its own order and no-ops
	# unless the unit is actually FIGHTING right now -- see ORDER_DISENGAGE.
	if target_uid == ORDER_DISENGAGE:
		for uid in cmd["units"]:
			var u: Unit = _unit_by_uid(int(uid))
			if u != null:
				u.disengage()
		return
	if target_uid == ORDER_DISENGAGE_SACRIFICE:
		for uid in cmd["units"]:
			var u: Unit = _unit_by_uid(int(uid))
			if u != null:
				# Unit.disengage_with_sacrifice() only reduces the unit's own headcount and
				# starts its retreat -- it can't spawn the rearguard itself (Battle calls
				# Unit, never the reverse), so Battle does that half here, from the
				# reported sacrifice count and delay.
				var result: Dictionary = u.disengage_with_sacrifice()
				var sacrifice_count: int = int(result["sacrifice_count"])
				if sacrifice_count > 0:
					var rearguard: Unit = _spawn_rearguard_detachment(u, sacrifice_count, float(result["delay_sec"]))
					var foe: Unit = result.get("target_enemy", null) as Unit
					if foe != null:
						rearguard.target_enemy = foe
						if foe.target_enemy == u:
							foe.target_enemy = rearguard
		return
	# Merge: the target is the primary and is itself one of the ordered units
	# (a relief's target is a friendly OUTSIDE the selection — that's the
	# disambiguator). Handle it first, then fall through to attack/relief/move.
	# A reinforcement insertion rides a friendly-target order: the axis picks the branch
	# further down; NONE (the omitted default in older replays) is a relief or support as
	# before. Read here, ahead of the merge branch: a reinforce command whose host is one
	# of its own ordered units is malformed and applies nothing, never a merge.
	var reinforce: int = int(cmd.get("reinforce", ReinforceAxis.NONE))
	if target_uid >= 0 and _uids_contain(cmd["units"], target_uid):
		if reinforce != ReinforceAxis.NONE:
			return
		_apply_merge(cmd["units"], target_uid)
		return
	# A move whose target is the append sentinel queues a waypoint instead of
	# replacing the route; any other order resets the queue first.
	var append: bool = target_uid == ORDER_APPEND_WAYPOINT
	# The order's stance, stamped on each ordered unit below for the smart-
	# order behaviours to consume. Defaults to NORMAL for older replays / merges.
	var mode: int = int(cmd.get("mode", OrderMode.NORMAL))
	# The movement gait (WALK/JOG/RUN/SPRINT) for MOVE orders. Defaults to -1 (AUTO,
	# matching Order.gait's own default) for older replays / merges / programmatic
	# orders where the field is not set, so they keep the old walk/jog/sprint logic
	# instead of being silently forced onto a fixed gait.
	var gait: int = int(cmd.get("gait", -1))
	# The target uid may be an enemy (attack) or a friendly (line relief); a
	# plain move has no target. Resolve it and dispatch per ordered unit by team.
	var target_unit: Unit = _unit_by_uid(target_uid) if target_uid >= 0 else null
	var is_move: bool = target_unit == null
	var dest := Vector2(float(cmd["x"]), float(cmd["y"]))
	# Formation cohesion: a move order translates the regiment as a block. Each
	# unit keeps its offset from the group's current centroid, so the formation
	# holds its shape (line stays a line) instead of collapsing and re-packing
	# into a fresh grid. Computed from live positions, so live play and playback
	# (which reach the same positions at this tick) stay in lockstep.
	var centroid := Vector2.ZERO
	var marks := {}   # by uid, the mark of each unit that marches now
	var keeps_front: bool = cmd.get("keeps_front", false)   # as the general said, whose word this brings
	if is_move:
		centroid = _centroid_of_uids(cmd["units"])
	if is_move and not append:
		var marching: Array[Unit] = _marching_of_uids(cmd["units"])
		for u in marching:
			u.forget_ordered_front()   # the marks are read off how each will stand on this order
		dest = GroupMark.given(marching, centroid, dest, _on_unit_order_outcome)
		keeps_front = keeps_front or _word_on_front(marching, centroid, dest)
		marks = GroupMarksApart.marks(marching, centroid, dest)
	var attack_targets: Array = _foes_to_share(cmd, target_unit)
	# Distributed relief mirrors distributed attack: pre-sort every engaged friendly
	# near the clicked target so each fresh unit can take over a DIFFERENT tired
	# unit's fight -- a whole line passing through gaps in the line behind it
	# (triplex acies), instead of every reliever swapping with the one unit clicked
	# while the rest just pile onto its fight. The clicked target itself is included
	# in the scan, so a single reliever (or a candidate pool of exactly one) still
	# resolves to the plain single-pair swap below. Only engaged (FIGHTING) friendlies
	# are candidates -- relieving an idle or already-routing unit does not fit the
	# maneuver. Gated on mode != SUPPORT so a support ward (which shadows one ally,
	# not a line) is never spread this way.
	#
	# Also gated on the order actually being relief-shaped (target is a FRIENDLY of
	# the ordered units, not an enemy) -- checked via the first ordered unit's team,
	# same way attack_targets above is only ever consumed on the enemy-target branch.
	# Without this, a distributed ENEMY attack paid for this whole group scan and sort
	# every time even though relief_targets is never read on that path.
	var relief_targets: Array = []
	if cmd.get("group_attack", GroupAttackMode.FOCUSED) == GroupAttackMode.DISTRIBUTED \
			and target_unit != null and not is_move and mode != OrderMode.SUPPORT:
		var first_ordered: Unit = _unit_by_uid(int(cmd["units"][0])) if not cmd["units"].is_empty() else null
		if first_ordered != null and first_ordered.team == target_unit.team:
			for node in get_tree().get_nodes_in_group("units"):
				var candidate: Unit = node as Unit
				# A candidate already among this very order's own units is excluded: it's
				# about to receive its own order later in the loop below, and picking it as
				# someone else's tired partner here would have UnitRelief.begin() overwrite
				# whichever of the two writes -- its own order or the retreat it's handed
				# as a target -- runs last, silently clobbering the other.
				if candidate == null or candidate.team != target_unit.team \
						or candidate.state != Unit.State.FIGHTING \
						or _uids_contain(cmd["units"], candidate.uid):
					continue
				relief_targets.append(candidate)
			var relief_ref_pos: Vector2 = target_unit.position
			relief_targets.sort_custom(func(a: Unit, b: Unit) -> bool:
				var da: float = a.position.distance_squared_to(relief_ref_pos)
				var db: float = b.position.distance_squared_to(relief_ref_pos)
				return da < db if da != db else a.uid < b.uid)
	# Which tired unit each reliever takes: the proximity sort above picks WHICH tired units
	# are relieved; the pairing within that set runs flank to flank along the line, so each
	# reliever relieves the unit in front of it (see UnitRelief.pair_by_lateral_order).
	var relief_pairing: Dictionary = {}
	if relief_targets.size() > 1:
		var relievers: Array = []
		for uid in cmd["units"]:
			var reliever: Unit = _unit_by_uid(int(uid))
			if reliever != null and reliever != target_unit:
				relievers.append(reliever)
		relief_pairing = UnitRelief.pair_by_lateral_order(relievers, relief_targets)
	# A refused reinforcement applies nothing at all: the reserve keeps its current
	# order, march and stance (the design's refusal contract). That contract covers the
	# whole selection rather than each unit, so validate every pair before the loop
	# below mutates anything. Checking inside the loop would let the valid reserves
	# reinforce while the refused ones kept their old orders -- a half-applied maneuver,
	# reachable whenever a selection changes between arming and application, and by any
	# hand-edited or replayed command carrying a mixed set. A missing, self or enemy
	# target is refused here too, so a malformed entry cannot fall through to a plain
	# move or attack. UnitReinforce.begin re-checks and halts defensively regardless.
	if reinforce != ReinforceAxis.NONE:
		for uid in cmd["units"]:
			var reserve: Unit = _unit_by_uid(int(uid))
			if reserve == null:
				return
			if target_unit == null or target_unit == reserve \
					or target_unit.team != reserve.team \
					or ReinforceGuard.refusal_reason(reserve, target_unit, reinforce) != "":
				return
	var relieved: bool = false
	var relief_foe: Unit = null
	for uid in cmd["units"]:
		var u: Unit = _unit_by_uid(int(uid))
		if u == null:
			continue
		if cmd.get("goes_on", false) and FollowsInReserve.goes_on(u, dest):
			continue
		var responded: bool = false   # start_order_response() already ran for this unit
		# Every order replaces the guide's old route, the ones that skip start_order_response
		# (a waypoint append, a reinforce, a relief) too.
		u.guide_path = PackedVector2Array()
		# A fresh order (anything but a waypoint append) discards the queued route --
		# each branch below replaces the orders queue, and the route lives there now --
		# and sets the unit's stance; an append continues the current march/stance.
		# Clearing any prior support ward means a plain order drops the guard
		# duty; a SUPPORT order re-sets it in the friendly-target branch below.
		if not append:
			u.order_mode = mode
			# A cmd missing "line" entirely (an older replay, or a non-form-up order) and one
			# carrying the explicit LINE_INDEX_UNCHANGED sentinel (a form-up drag that doesn't
			# assign lines) are the same "leave it alone" case -- see enqueue_form_up's doc
			# comment and LINE_INDEX_UNCHANGED's own comment above.
			var cmd_line: int = int(cmd.get("line", LINE_INDEX_UNCHANGED))
			if cmd_line != LINE_INDEX_UNCHANGED:
				u.line_index = cmd_line
			# Same per-order push-distance parameter as the stance-only branch above,
			# carried on an ordinary move/attack order too (arming KNOCKBACK_FOCUS then
			# issuing a move/attack is the normal way to use it).
			if mode == OrderMode.KNOCKBACK_FOCUS:
				u.knockback_push_indefinite = bool(cmd.get("knockback_indefinite", false))
			# walk_advance is no longer re-injected from the order -- it's the unit's
			# own persistent field, set at spawn / by an explicit player toggle, and simply
			# read here (via _move_to's own `walk_advance` check), not overwritten.
			u.support_target = null
			# A fresh order restarts the cycle-charge loop in its charging phase, so a
			# newly-ordered unit drives in rather than resuming a stale pull-back.
			u._forget_cycle_charge()   # and notes its way back off its own next run
			# Any fresh order drops a deploy facing a prior form-up parked and any side-step
			# hold; the move branch below re-sets them. So attack / support / relief / plain
			# move all clear them, and a unit can't pivot to a stale heading on arrival.
			u.forget_ordered_front()
			# A new order always cancels any in-progress reform from the previous one -- the
			# hold itself (now a REFORM leaf on the old Order's tree) dies when set_current_order
			# below replaces current_order outright; only the deferred on-arrival case
			# (start_order_response squares the grid itself) lives on a bare Unit field and
			# needs clearing explicitly here.
			u._reform_on_arrival = false
		if target_unit != null and target_unit != u and target_unit.team != u.team:
			if attack_targets.is_empty():
				u.target_enemy = target_unit
			else:
				var slot: int = cmd["units"].find(uid)
				u.target_enemy = attack_targets[slot % attack_targets.size()]
			u.has_move_target = false
			u.set_current_order(Order.new_attack(u.target_enemy.uid, mode))
		elif target_unit != null and target_unit != u and target_unit.team == u.team:
			if reinforce != ReinforceAxis.NONE:
				# Reinforcement insertion: the reserve marches up behind the host and its men
				# file into the host's ranks. Install the REINFORCE order first, then arm the
				# approach on it (the order owns the pass-through link, as a relief's does).
				# The host keeps whatever it was doing. The admission guard above already
				# skipped every refused pair (including unsupported axes), so begin's own
				# re-check is defensive: a pair that slips past it arms nothing and is halted,
				# and that no-op order retires next tick.
				var reinforce_order := Order.new_reinforce(target_unit.uid, reinforce)
				u.set_current_order(reinforce_order)
				UnitReinforce.begin(u, target_unit, reinforce_order)
				# Skip the order-response delay: the approach is a held-heading march and
				# the men only file in once the reserve stands at the rendezvous. A delay
				# still counting down from the previous order would freeze the march the
				# same way, so drop it too (set_current_order leaves the timer alone).
				u._order_response_timer = 0.0
				continue
			if mode == OrderMode.SUPPORT:
				# Support: guard the targeted friendly. Every ordered unit shadows
				# the same ward and engages threats near it — no relief swap.
				u.support_target = target_unit
				u.target_enemy = null
				u.has_move_target = false
				u.set_current_order(Order.new_support(target_unit.uid))
			elif relief_targets.size() > 1:
				# Distributed relief: pair this ordered unit with its own tired target
				# (relief_pairing, built above), so a whole fresh line passes through a
				# whole tired line at once -- each reliever swaps with a DIFFERENT unit,
				# the one in front of it, instead of every reliever swapping with the one
				# clicked. When relievers outnumber the tired candidates, the extras double
				# up on their neighbouring tired units.
				var tired: Unit = relief_pairing[u.uid]
				var distributed_relief_order := Order.new_relief(tired.uid)
				u.set_current_order(distributed_relief_order)
				UnitRelief.begin(u, tired, distributed_relief_order)
				# Skip the order-response delay -- every distributed reliever needs to
				# advance immediately or its own tired partner retreats into a gap.
				continue
			elif not relieved:
				# Relief: the first reliever swaps with the tired unit; any others
				# just advance on the same fight so they don't shove the retreating unit.
				# Install the RELIEF order first (interrupting whatever ran before), then
				# arm the swap on it -- the order owns the pass-through link and the
				# tired unit's retreat becomes a queue-visible MOVE order of its own.
				var relief_order := Order.new_relief(target_unit.uid)
				u.set_current_order(relief_order)
				UnitRelief.begin(u, target_unit, relief_order)
				# Capture the foe UnitRelief.begin() resolved (it clears the tired
				# unit's target_enemy, so later relievers can't read it from there).
				relief_foe = u.target_enemy
				relieved = true
				# Skip the order-response delay for the primary reliever — it needs
				# to advance immediately or the tired unit retreats into an uncovered gap.
				continue
			else:
				u.target_enemy = relief_foe
				u.has_move_target = false
				if relief_foe != null:
					u.set_current_order(Order.new_attack(relief_foe.uid, mode))
		else:
			var point: Vector2 = marks.get(u.uid, dest + (u.position - centroid))   # formation move
			u.target_enemy = null
			if append:
				# Queue the leg -- the queued MOVE order IS the waypoint (phase 3). An
				# idle unit starts marching it now (append_order made it current); a
				# busy one continues its current order and the leg commits when it is
				# promoted (retire_current_order -> _start_promoted_move).
				var leg := Order.new_move(point, mode, gait, false)
				# Only a NORMAL-stance plain move gets the disengage-time policy -- see
				# ENGAGED_FRACTION_CANCELS_MOVE's own doc comment.
				if mode == OrderMode.NORMAL:
					leg.with_guard(Order.Guard.ENGAGED_FRACTION_ABOVE, ENGAGED_FRACTION_CANCELS_MOVE)
				u.append_order(leg)
				if u.current_order == leg:
					# Reset the peak tracker only once this leg actually becomes current: an
					# idle unit has nothing running to inherit from, so this is a genuine fresh
					# start for it. A busy unit's leg stays queued behind whatever order is
					# still running -- resetting unconditionally would clobber that OTHER,
					# still-current order's own unconsumed peak (it's tracked per-unit, but
					# logically belongs to whichever order is actually current). A queued leg
					# does NOT get a reset when it's later promoted either: the peak accumulated
					# while it waited legitimately carries over (see
					# _move_order_peak_engaged_fraction's own doc comment and
					# Unit._start_promoted_move's, for why resetting there would silently erase
					# a real fight the disengage decision still needs).
					if mode == OrderMode.NORMAL:
						u._move_order_peak_engaged_fraction = 0.0
					if not u.has_move_target:
						u._settle_front_for(point)   # before the write, which reads the front
						u.move_target = point
						u.has_move_target = true
			else:
				# The drill a plain move goes by (a form-up commands its own facing, so it marches).
				var move_vec: Vector2 = point - u.position
				var drill: UnitManeuver.Drill = UnitManeuver.Drill.MARCH if cmd.has("face") \
						else UnitManeuver.drill_for(u, move_vec)
				if drill == UnitManeuver.Drill.SIDE_STEP or drill == UnitManeuver.Drill.BACK_STEP:
					u.ordered_facing = u.facing
				var moving_wheel_turn: bool = drill == UnitManeuver.Drill.MOVING_WHEEL
				var rear_move: bool = drill == UnitManeuver.Drill.REAR_MOVE
				var lateral_pivot: bool = drill == UnitManeuver.Drill.LATERAL_PIVOT
				var from_flank: bool = drill == UnitManeuver.Drill.FROM_FLANK
				# An oblique rear-sector move -- one where the about-face's own 180°
				# reversal alone would still leave a sizeable misalignment to the
				# destination -- flank-pivots (wheels) the rest of the way onto the
				# destination bearing between the about-face and the march, rather than
				# leaving the march's own gradual centre-pivot to close a large gap while
				# already under way.
				var wheel_turn: bool = rear_move and UnitManeuver.is_wheel_turn(u.facing, move_vec)
				# Drag-to-form-up: apply frontage/facing immediately so soldiers begin
				# adjusting during the reform phase rather than after the march starts. A unit with
				# no room beside it to widen where it stands does so at its mark (WidensAtMark).
				# Also hold the DEPLOYED facing for the whole march (ordered_facing, the same
				# "maneuvering" mechanism a side-step uses) instead of letting _move_to's
				# ordinary centre-pivot re-aim the block at its travel direction: a form-up's
				# final facing is dictated by the drag line, not by which way the unit happens
				# to be walking, so re-aiming at travel direction only to snap back to the
				# commanded facing on arrival is exactly the "reforms while it's still moving"
				# look this is meant to avoid -- see docs/acies-triplex-design.md's own note.
				var reshape_timeout: float = 0.0
				if cmd.has("face"):
					var old_files: int = UnitFormation.frontage(u)
					u.deploy_facing = Vector2.from_angle(float(cmd["face"]))
					u.ordered_facing = u.deploy_facing
					u.front_at_mark = 0
					if cmd.has("frontage"):
						WidensAtMark.order(u, int(cmd["frontage"]), u.deploy_facing)
					reshape_timeout = u._reshape_timeout(old_files)
				# Facing is not snapped here: an orderly move centre-pivots gradually toward
				# its heading in Unit (turning in place during the reform hold and as it
				# marches), so the ranks come onto the new bearing in good order rather
				# than the whole line flipping its facing at order time.
				# Reform timing rides the unit's OWN persistent reform_before_move field
				# (no longer a per-order cmd flag) via the Order's "reform" copy: for a
				# plain move it arms the reform-before-move hold below; for a rear move it
				# times the composite's reform phase (see Unit._finish_order_turn). A lateral
				# pivot never reforms -- it keeps its pre-turn footprint for the whole march
				# by design (the file-march character of the maneuver), so it forces reform
				# off regardless of the unit's own setting. A wheel-turn likewise never
				# reforms between its turn phases and the march -- it reforms on arrival
				# instead (Unit._finish_wheel), same as a plain rear move's own un-checked
				# default. A moving wheel never reforms at all -- there's no about-face to
				# leave a partial rank at the front, and a hold before the wheel even starts
				# would defeat the whole point of a continuous, no-halt maneuver.
				var order := Order.new_move(point, mode, gait, gait >= UnitRef.GAIT_RUN)
				order.cover_uid = int(cmd.get("cover", -1))
				if keeps_front and LineFront.goes_aslant(u, move_vec):
					order.line_front = u.facing
				# Only a NORMAL-stance plain move gets the disengage-time policy -- see
				# ENGAGED_FRACTION_CANCELS_MOVE's own doc comment. Set on the top-level `order`
				# (current_order), not a REFORM/march child leaf split off it below --
				# Unit._resolve_disengage_move_order() only ever reads current_order.guard.
				# Reset the peak tracker here too: a fresh order's own decision must not
				# inherit a stale reading from whatever this unit was doing before this order.
				if mode == OrderMode.NORMAL:
					order.with_guard(Order.Guard.ENGAGED_FRACTION_ABOVE, ENGAGED_FRACTION_CANCELS_MOVE)
					u._move_order_peak_engaged_fraction = 0.0
				order.reform = u.reform_before_move and not lateral_pivot and not wheel_turn \
						and not moving_wheel_turn \
						and not (from_flank and FlankMarch.stays_by_flank(u, move_vec))
				# A multi-unit drag-line form-up: tag this order as one member of the shared
				# group (docs/atomic-order-decomposition-design.md) instead of the standalone
				# order every other move is. The group node itself is built once per id and
				# reused for every sibling unit's order -- see `_form_up_groups` above. Absent
				# for a single-unit form-up (and every non-form-up move), which stays exactly
				# the standalone order it always was.
				if cmd.has("form_up_group"):
					var group_id: int = int(cmd["form_up_group"])
					var group_order: Order = _form_up_groups.get(group_id)
					if group_order == null:
						group_order = Order.new_form_up()
						_form_up_groups[group_id] = group_order
					order.parent = group_order
					group_order.children.append(order)
				# Men who keep on each other on the march are in their ranks already: they walk on till
				# the order reaches them, and their guide takes up the new way with no halt to dress.
				var on_the_march: bool = u.can_keep_relationally() and u.marches_on_guide() and u._kept_on_men \
						and reshape_timeout <= 0.0
				# Install the order first: set_current_order interrupts whatever maneuver
				# the old order had in flight (a standing drill turn folds and settles; a
				# wheel stops mid-swing), so a fresh move always starts from consistent
				# ground -- live play and playback take this same path.
				var turn_armed: bool = false
				if from_flank:
					turn_armed = FlankMarch.give(u, order, move_vec)
					responded = turn_armed
				else:
					u.set_current_order(order)
				if moving_wheel_turn:
					# A single continuous wheel straight from the current facing to the
					# destination bearing, immediately followed by the march -- no about-face,
					# no reform hold. begin_moving_wheel refuses the same way begin_pivot does
					# (fighting, or bodies not seeded yet) -- fall back to a plain march then,
					# same as every other composite above.
					u.has_move_target = false
					var moving_wheel_angle: float = UnitManeuver.moving_wheel_turn_angle(u.facing, move_vec)
					var moving_wheel_dir: int = 1 if moving_wheel_angle >= 0.0 else -1
					turn_armed = u.begin_moving_wheel(order, moving_wheel_dir, moving_wheel_angle)
				elif rear_move:
					# Park the destination on the order and about-face in place; _think
					# starts the march when the turn completes. has_move_target stays false
					# so the turn isn't cancelled. begin_about_face(_with_wheel) refuses
					# before the bodies seed (a spawn-tick order) -- fall back to a plain
					# march then.
					u.has_move_target = false
					if wheel_turn:
						var wheel_dir: int = UnitManeuver.wheel_turn_dir(u.facing, move_vec)
						turn_armed = u.begin_about_face_with_wheel(order, wheel_dir)
					else:
						turn_armed = u.begin_about_face(order)
				elif lateral_pivot:
					# Same handoff as a rear move, but a quarter-turn toward the
					# destination's side instead of a full reversal. begin_pivot refuses
					# the same way begin_about_face does (fighting, or bodies not seeded
					# yet) -- and since order.reform is forced false above (never true) for
					# a lateral pivot, the fallback here is the same plain-march branch a
					# refused rear move takes, not a reform-hold.
					u.has_move_target = false
					var turn_angle: float = PI * 0.5 * UnitManeuver.lateral_pivot_dir(u.facing, move_vec)
					turn_armed = u.begin_pivot(order, turn_angle)
					if turn_armed:
						# Record the return leg now, while turn_angle is still in scope --
						# consumed once by Unit._think's arrival handler, which arms the
						# closing quarter-turn back to this facing and clears the field so
						# it can't re-fire. Left at zero if the turn never armed (the
						# fallback march below never pivoted out, so there's nothing to
						# turn back from).
						order.pivot_return_angle = -turn_angle
				# A plain march either turns to its mark or goes there as it faces: settled here,
				# once, before the reform hold or the march begins to turn the block.
				if not turn_armed:
					u._settle_front_for(point)
				# A rear move or lateral pivot that armed its turn parks its march for
				# _think to commit on completion; every other move commits here
				# (reform-hold or immediate). Fighting units bypass the hold in _think and
				# commit immediately.
				if not turn_armed and order.reform and not on_the_march:
					# Split `order` into a REFORM leaf (the hold) followed by the march leg,
					# same shape a rear-move's own interstitial reform installs (see
					# Unit._finish_order_turn) -- just with no turn child ahead of it here.
					var reform_leaf := Order.new_move(point)
					reform_leaf.phase = Order.Phase.REFORM
					reform_leaf.parent = order
					# A form-up's reshape (a full frontage/file-count change, not just an
					# angle fold) can need much longer than the flat REFORM_DURATION to
					# actually settle -- gate the hold on the bodies genuinely reaching their
					# new slots (reform_until_settled/_reform_bodies_settled, the same
					# mechanism a post-about-face reform already uses), with the reshape-scaled
					# timeout as a safety cap rather than the fixed duration itself. A plain
					# move's short in-place turn keeps the flat duration -- it never reshapes.
					if reshape_timeout > 0.0:
						reform_leaf.reform_timer = reshape_timeout
						reform_leaf.reform_until_settled = true
						reform_leaf.reform_settle_eps = UnitRef.REFORM_SETTLE_EPS_RESHAPE
					else:
						reform_leaf.reform_timer = UnitRef.REFORM_DURATION
					var march_leaf := Order.new_move(point)
					march_leaf.parent = order
					order.children = [reform_leaf, march_leaf]
					order._active_child = 0
					u.has_move_target = false   # stop any prior march while reforming
				elif not turn_armed:
					# A fresh order responds (settling the fold) before the write, so the
					# destination is validated in the grid the block marches in. A block in
					# contact keeps its fold for now; its re-square, once it is clear,
					# validates the destination again (Unit._run_waiting_resquare).
					u.start_order_response()
					responded = true
					u.move_target = point
					u.has_move_target = true
		if not append and not responded:
			u.start_order_response()


## Battle AI phase 4 (docs/battle-ai-design.md): clear player_group_id (and its resolved
## subcommander_rank_title) for each of `uids` that is currently delegated -- the actuation
## behind "a manual player order to a delegated unit always overrides the subcommander's
## directive" (design doc, phase-4 acceptance criteria). Called once, at the top of
## _apply_order_cmd, only when the incoming command is player-issued (from_player) and isn't
## itself the delegation toggle (which sets its own final player_group_id right after, making
## a revoke-then-set here redundant but harmless -- see _apply_order_cmd's own guard).
func _revoke_delegation(uids: Array) -> void:
	for uid in uids:
		var u: Unit = _unit_by_uid(int(uid))
		if u != null and u.is_delegated():
			u.player_group_id = Unit.UNDELEGATED
			u.subcommander_rank_title = ""
			u.officers_task = OfficersTask.Task.AS_HE_SEES_FIT


func _uids_contain(uids: Array, target: int) -> bool:
	for u in uids:
		if int(u) == target:
			return true
	return false


## Merge every other ordered unit into the primary. Same-team only.
func _apply_merge(uids: Array, primary_uid: int) -> void:
	var primary: Unit = _unit_by_uid(primary_uid)
	if primary == null:
		return
	for uid in uids:
		var u: Unit = _unit_by_uid(int(uid))
		if u == null or u == primary or u.team != primary.team:
			continue
		# Don't fold a routing or dead unit into a steady regiment (a unit can rout
		# between selecting it and the merge applying); it's no longer a valid body.
		if u.state == UnitRef.State.ROUTING or u.state == UnitRef.State.DEAD:
			continue
		primary.absorb(u)


## Average of a set of positions — the anchor a formation move translates from,
## so the block keeps its shape. Returns ZERO for an empty set.
static func formation_centroid(positions: Array[Vector2]) -> Vector2:
	if positions.is_empty():
		return Vector2.ZERO
	var sum := Vector2.ZERO
	for p in positions:
		sum += p
	return sum / float(positions.size())


## Formation centroid of the live positions of the given unit uids (the anchor a
## formation move translates from). Shared by _apply_order_cmd and the overlay's
## pending-append preview so both compute the same per-unit offset.
func _centroid_of_uids(uids: Array) -> Vector2:
	var ps: Array[Vector2] = []
	for uid in uids:
		var cu: Unit = _unit_by_uid(int(uid))
		if cu != null:
			ps.append(cu.position)
	return formation_centroid(ps)


## The units of `uids` that can march on an order: a routed one keeps no place in the line.
func _marching_of_uids(uids: Array) -> Array[Unit]:
	var units: Array[Unit] = []
	for uid in uids:
		var u: Unit = _unit_by_uid(int(uid))
		if u != null and u.state != UnitRef.State.ROUTING and u.state != UnitRef.State.DEAD:
			units.append(u)
	return units


## Points for a unit's not-yet-applied waypoint appends, in queue order.
## While the sim is paused _physics_process doesn't drain _pending_orders, so an
## appended leg isn't queued on the unit's orders until the player unpauses; the order
## overlay calls this to preview those queued legs without mutating state. Each
## point is derived exactly as _apply_order_cmd will (same formation centroid),
## and positions are frozen while paused, so the preview matches the eventual leg.
func pending_append_points_for(u: Unit) -> Array[Vector2]:
	var points: Array[Vector2] = []
	for cmd in _pending_orders:
		if int(cmd["target"]) != ORDER_APPEND_WAYPOINT:
			continue
		if not _uids_contain(cmd["units"], u.uid):
			continue
		var dest := Vector2(float(cmd["x"]), float(cmd["y"]))
		points.append(dest + (u.position - _centroid_of_uids(cmd["units"])))
	return points


func _unit_by_uid(uid: int) -> UnitRef:
	var u = _by_uid.get(uid)
	return u if (u != null and is_instance_valid(u)) else null


## The current simulation tick. Used by the demo-pointer overlay to look up the recorded
## cursor/selection state for the frame being drawn.
func current_tick() -> int:
	return _tick


## Public uid -> unit lookup (alive units only, else null). The demo-pointer overlay
## resolves the recorded selection's uids to the units to highlight.
func unit_by_uid(uid: int) -> UnitRef:
	return _unit_by_uid(uid)


## Evaluate the per-formation simulation-tier triggers and perform any transitions
## (docs/large-scale-simulation-design.md, phase 3). Each fightable unit's distance to the
## nearest enemy formation -- for a block of at most tier_edge_gap_max_soldiers men, the
## gap between the two blocks' near edges (FormationTier.edge_gap), so a deep block is
## judged by its front rather than its centre; for a larger block, the centre distance --
## feeds the phase-1 hysteresis predicates: a far-tier unit whose
## nearest enemy closes inside PROMOTE_RANGE reconstructs its per-soldier state
## (TierTransition.promote, seeded off uid/tick/battle seed); a close-tier unit whose
## nearest enemy recedes past DEMOTE_RANGE — and that holds no in-flight per-soldier
## context (TierTransition.can_demote) -- collapses to its aggregate fields. Routers are not
## among the units judged here (a routing unit keeps its own tier until it rallies back into
## "units"), and are not among the enemies measured, with one exception: a unit whose own
## target routs counts the centre distance to that quarry as one more gap, so it promotes and
## stays close as it closes on the runners, and still demotes once they are past DEMOTE_RANGE.
## A horse unit riding the rout down man by man does not demote while it does
## (TierTransition.can_demote): its riders are scattered after their runners. Runs every tick over
## the live units in tree order -- a pure function of already-serialized positions, so both
## runs of a replay transition the same units on the same ticks.
func _tick_tier_transitions() -> Array:
	var all_units: Array = get_tree().get_nodes_in_group("units")
	_far_tier_count = 0
	var reinforce_targets: Dictionary = \
			TierTransition.live_reinforcement_targets(all_units)
	var gaps := TierGaps.new(all_units, tier_edge_gap_max_soldiers)
	for i in all_units.size():
		var u = all_units[i] as UnitRef
		if u == null or u.state == UnitRef.State.DEAD:
			continue
		var nearest_gap: float = 0.0 if FordPassage.needs_its_men(u) else gaps.nearest(i)
		if nearest_gap == INF:
			# No enemy in play: hold the current tier (the victory check ends the battle).
			# Still counted, since it keeps whatever tier it is already on.
			if u.tier == FormationTier.FAR:
				_far_tier_count += 1
			continue
		if u.tier == FormationTier.FAR:
			if FormationTier.gap_promotes(nearest_gap, promote_range):
				TierTransition.promote(u, _tick, Replay.seed_value)
		elif TierTransition.can_demote(u, reinforce_targets.has(u)) \
				and FormationTier.gap_demotes(nearest_gap, demote_range):
			TierTransition.demote(u)
		# Counted AFTER the transition, so the tally is this tick's tiers, not last tick's.
		if u.tier == FormationTier.FAR:
			_far_tier_count += 1
	return all_units


## Resolve one tick of far-tier combat (docs/far-tier-pursuit-contagion-design.md, phase 0).
## Runs immediately after the tier pass, so every formation is already at the tier this
## tick's positions call for before any casualty is booked, and BEFORE the units' own
## _physics_process, so a formation that breaks here spends the same tick fleeing through
## the ordinary Unit._process_rout path. Close-tier formations are untouched: they resolve
## their own strikes in Unit._think as before (UnitCombat.strike/shoot return early for a
## far-tier attacker, so a fight is never billed by both paths).
##
## `units` is the "units" group alone, as the tier pass fetched it -- routers excluded. That
## costs nothing: a routing formation deals no attrition until it rallies
## (FarTierCombat.can_fight), so it could never be an attacker here anyway. It can still be a
## DEFENDER -- the target comes from UnitTargeting, which includes routing enemies -- so a
## far-tier formation still runs a broken one down, matching the close tier's own "fleeing
## does not grant immunity" rule.
##
## Takes the array `_tick_tier_transitions` already fetched rather than re-querying the group
## a second time in the same tick, and returns immediately when that pass counted no far-tier
## formation -- which is every tick of an all-close-tier battle, so those pay one int compare.
func _tick_far_tier_combat(units: Array, delta: float) -> void:
	if _far_tier_count == 0:
		return
	FarTierCombat.tick_all(units, delta)


## Battle AI phases 1-3 (docs/battle-ai-design.md): every AI-controlled (team 1) unit gets
## a unit leader (UnitLeader.decide) that reads the current sim state -- fogged when
## Settings.fog_of_war is on (phase 5, see _ai_perceptible_units), omniscient when it is
## off, exactly reproducing pre-phase-5 behaviour -- and returns at most one order-command
## Dictionary, which is applied through _apply_order_cmd, the SAME single apply site a
## player order goes through. No unit state is written directly here, in UnitLeader, in
## Subcommander, or in General -- closing the backdoor the old direct `u.target_enemy =
## nearest` write left open (see the design doc's "Today's AI is a backdoor" section).
##
## Phase 3 adds the general: General.decide_army reads team 1's doctrine profile, or, where a model
## planned for him before the battle, what that plan settles in its place (ModelPlan.doctrine)
## (ai_doctrine, via DoctrineRegistry) and the foes he knows of (_known_to_enemy_general: all that
## team 1 perceives, or, where orders travel, those he has had word of), and returns a plan, the group in line, a reserve pool, and the
## doctrine's rout-exploitation flag; under "envelop", WingsSent takes from the line those he sends round
## the flank, and makes a group of those of them at blows. Subcommander.decide_group runs once PER GROUP (phase 2
## ran it once for the whole team); what he tells the units held back (FollowsInReserve) is folded in
## alongside them, so a held-back reserve unit gets a directive too, just not a subcommander's. pursue_routers threads down to every
## UnitLeader.decide call, and the doctrine's skirmisher-screen flag threads down to every
## Subcommander.decide_group call (SkirmisherScreen; off for a doctrine that does not ask for
## one). The general reads team 1's whole ROSTER (_team_roster, fightable + routing), not the
## narrower _team_units, so a unit that temporarily routs doesn't shrink the reserve-fraction
## denominator (see _team_roster's own doc comment) -- but only _team_units actually receives
## an AI order below, since a routing unit can't act on one regardless. _team_roster is team
## 1's OWN roster (always fully known -- own-command knowledge is exempt from fog), unlike
## `all_units` below, which is _ai_perceptible_units' fogged-or-omniscient enemy view.
##
## Where he defends and a river parts him from the foe (holds_bank), his line holds the bank (HoldsTheBank).
##
## Phase 5 adds fog of war (docs/battle-ai-design.md's phase-5 requirement, "the AI honors
## fog of war"): `all_units` comes from _ai_perceptible_units(1) instead of an unfiltered
## group query, so every level of the chain -- General, Subcommander, and (through it)
## UnitLeader's own advance/attack fallback -- sees only what team 1 currently perceives.
## Where orders travel, General and Subcommander see only the part of it he has had word of.
## There each officer sees only what he sees himself or his last word told him of (OfficersView).
## An officer told before the battle what to act on (StandingInstructions) puts that over his directive.
## Deterministic: a pure function of already-serialized unit state (including the fogged
## view itself), decided in uid order, so live play and replay reach identical decisions.
func _run_enemy_ai() -> void:
	var all_units: Array = _ai_perceptible_units(1)
	var team1: Array = _team_units(1)
	var team1_roster: Array = _team_roster(1)
	var doctrine: Dictionary = _planned_doctrine
	if doctrine.is_empty():
		doctrine = DoctrineRegistry.doctrine(ai_doctrine)
	var known: Array = _known_to_enemy_general(all_units)
	var decision: Dictionary = General.decide_army(team1_roster, known, doctrine)
	var bank: Dictionary = {}
	if holds_bank:
		bank = HoldsTheBank.directives(decision["active_units"], known, rivers)
	if not bank.is_empty():
		decision["plan"] = General.PLAN_DEFEND   # nobody is sent round a flank over the water
	var plan: String = String(decision.get("plan", General.PLAN_ADVANCE_LINE))
	var round_flank: Dictionary = _wings_sent.directives(decision, known, doctrine, field)
	var directives: Dictionary = _in_reserve.directives(decision["reserve_units"],
			General.followed_by_reserves(decision), General.RESERVE_TRAIL_DISTANCE)
	directives.merge(round_flank)
	var screen: bool = bool(decision.get("skirmisher_screen", false))
	for group in decision["groups"]:
		var group_directives: Dictionary = Subcommander.decide_group(group, known, plan, screen)
		for uid in group_directives:
			directives[uid] = group_directives[uid]
	directives.merge(bank, true)
	_hear_pleas(team1, decision["reserve_units"], float(doctrine.get("reserve_commit_morale_threshold", 0.0)))
	_calls[1].over(directives)
	var pursue_routers: bool = bool(decision.get("pursue_routers", true))
	_standing_instructions.give(decision["reserve_units"], doctrine.get("reserve_instructions", []))
	_sound_signal(_standing_instructions.sound(team1, known, _in_own_sight), team1)
	directives = _directives_heard(team1, directives, known)
	var idle: Array = []
	for u in team1:
		var directive: Dictionary = _standing_instructions.acts_on(
				u, directives.get(u.uid, {}), all_units, _in_own_sight)
		var view: Array = all_units
		if _dispatch != null and is_fog_active():
			view = _officers_view.of(u, all_units, _in_own_sight)
		var cmd: Dictionary = UnitLeader.decide(u, view, directive, pursue_routers)
		if not cmd.is_empty():
			_apply_order_cmd(cmd, false)   # AI-issued: never recorded, never revokes delegation
		elif _has_nothing_to_do(u, directive):
			idle.append(u)
	_look_for_foes(1, idle)


## The enemy's officers in trouble ask their general for help (CallsForHelp), and he answers the pleas that
## have come to him: he sends one of his `reserve` to an officer whose men's morale is below `threshold`.
func _hear_pleas(units: Array, reserve: Array, threshold: float) -> void:
	var calls: CallsForHelp = _calls[1]
	for u: Unit in calls.callers(units, UnitLeader.has_relief_at_hand.bind(units)):
		if _dispatch == null:
			calls.pleas.append(u.uid)
		else:
			_word.send(1, u, {"ask": true})
	for uid in calls.pleas:
		var asker: Unit = _unit_by_uid(uid)
		if asker == null or not units.has(asker):
			continue
		var helper: Unit = calls.helper_for(asker, reserve, threshold)
		if helper != null:
			calls.send(helper, asker, General.RESERVE_TRAIL_DISTANCE)
		_answer(1, uid, CallsForHelp.DIRECTIVE_NO if helper == null else CallsForHelp.DIRECTIVE_COMING, units)
	calls.pleas.clear()


## The general of `team` has the officer of unit `uid` told his `answer`.
func _answer(team: int, uid: int, answer: String, units: Array) -> void:
	if _dispatch == null:
		_calls[team].hear(uid, answer)
	else:
		_dispatch.send({"cmd": {"units": [uid], "target": -1, "directive": {"type": answer}},
				"to": [uid]}, team, [], units)


## The player's own officers in trouble ask him for help. One of a group he has handed over
## calls on the friends at hand first, as the enemy's do. One whom his general leads asks the general.
func _players_officers_ask(units: Array) -> void:
	var helped := func(u: Unit) -> bool:
		return UnitLeader.has_help_on_the_way(u, units) \
				or (u.is_delegated() and UnitLeader.has_relief_at_hand(u, units))
	for u: Unit in _calls[0].callers(units, helped):
		if u.player_group_id == OwnGeneral.GROUP:
			if _dispatch == null:
				_calls[0].pleas.append(u.uid)
			else:
				_word.send(0, u, {"ask": true})
			continue
		_calls[0].hear(u.uid, CallsForHelp.DIRECTIVE_NO)   # nobody comes until he sends somebody
		var words: String = "our men are giving way -- send us help"
		if _dispatch != null:
			_send_word(u, words)
		else:
			_hear(u.uid, u.unit_name, words)
	for uid in _calls[0].pleas:
		var asker: Unit = _unit_by_uid(uid)
		if asker != null and OwnGeneral.led(units).has(asker):
			_answer(0, uid, _own_general.answers(asker, _calls[0], DoctrineRegistry.doctrine(player_doctrine)), units)
	_calls[0].pleas.clear()


## Battle AI phase 4 (docs/battle-ai-design.md): player delegation. Mirrors _run_enemy_ai's own
## shape above, pointed at whichever team-0 units the player has delegated to an AI
## subcommander group (Unit.player_group_id, written only by enqueue_delegation) instead of at
## team 1's whole roster. A non-delegated team-0 unit is invisible to this function entirely
## (PlayerDelegation.delegated_groups only returns delegated units), so it keeps behaving
## exactly as an ordinary player unit always has -- untouched by any AI decision. Every group
## runs through the SAME Subcommander.decide_group/UnitLeader.decide pipeline team 1 uses, so
## a delegated group's resulting orders are structurally indistinguishable from hand-issued
## ones in the transcript (the design doc's own phase-4 acceptance criterion) -- and, like
## team 1's AI, this runs un-recorded (from_player=false into _apply_order_cmd) and is
## re-derived on replay from the same recorded delegation toggles, never itself recorded.
##
## Routers are always pursued here (unlike team 1, which threads it from the doctrine's own
## rout-exploitation flag): the player IS the general for a delegated group, choosing group
## membership directly (see PlayerDelegation's own class doc). The one exception is the units
## he hands to his own general (OwnGeneral.GROUP), who plans for them by the player's doctrine
## as the enemy's general does by his.
##
## Phase 5 (docs/battle-ai-design.md): `all_units` is team 0's own _ai_perceptible_units
## view, exactly like team 1's in _run_enemy_ai -- a delegated group reasons about only what
## the PLAYER's side currently perceives (the same fogged view Settings.fog_of_war gives the
## player's own rendering), never an omniscient one, with fog off reproducing today's
## unfiltered behaviour exactly.
func _run_player_delegated_ai() -> void:
	var all_units: Array = _ai_perceptible_units(0)
	var team0: Array = _team_units(0)
	var generals: Dictionary = {}   # what the player's general tells those he leads
	var led: Array = OwnGeneral.led(_team_roster(0))
	_who_led.note(led.size(), _team_roster(0).size(), float(_tick) / Replay.PHYSICS_TPS)
	if not led.is_empty():
		generals = _own_general.directives(led, all_units, DoctrineRegistry.doctrine(player_doctrine), field)
	_players_officers_ask(team0)
	_calls[0].over(generals)
	if _dispatch != null:
		var news: Dictionary = _own_general.word_for(led, generals, float(order_carriage["changed_mind"]))
		for uid in news:
			_dispatch.send({"cmd": {"units": [uid], "target": -1, "directive": news[uid]}, "to": [uid]}, 0, [], led)
		generals = _own_general.word.held
	var groups: Dictionary = PlayerDelegation.delegated_groups(team0)
	var idle: Array = []
	for group_id in groups:
		var group: Array = groups[group_id]
		var has_general: bool = group_id == OwnGeneral.GROUP
		var group_directives: Dictionary = generals if has_general else Subcommander.decide_group(group, all_units)
		if not has_general:
			group_directives.merge(_go_by_their_tasks(group, all_units), true)
		for u in group:
			if has_general and _dispatch != null and not generals.has(u.uid):
				continue   # he has not heard from his general yet
			var directive: Dictionary = group_directives.get(u.uid, {})
			var cmd: Dictionary = UnitLeader.decide(u, all_units, directive,
					_own_general.pursue_routers if has_general else true)
			if not cmd.is_empty():
				_apply_order_cmd(cmd, false)   # AI-issued: never recorded, never revokes delegation
			elif _has_nothing_to_do(u, directive):
				idle.append(u)
	_look_for_foes(0, idle)


## What the units of `group` do by the tasks the player gave their officer. He is told when they spring an ambush.
func _go_by_their_tasks(group: Array, known: Array) -> Dictionary:
	var in_wait: Callable = func(u: Unit) -> bool: return u.officers_task == OfficersTask.Task.LIE_IN_WAIT
	var hidden: bool = group.any(in_wait)
	var out: Dictionary = OfficersTask.directives(group, known)
	if hidden and not group.any(in_wait) and _hud != null:
		_hud.flash_message("Your men spring from their ambush")
	return out


## The player takes his part of the line, and his general the rest.
func _take_your_place() -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return   # the recording hands the rest over
	var army: Array = _team_units(0)
	var yours: Array = YourCommand.of(army, your_part)
	var his: Array = army.filter(func(u: Unit) -> bool: return not yours.has(u))
	enqueue_delegation(his.map(func(u: Unit) -> int: return u.uid), OwnGeneral.GROUP)
	for u: Unit in his:
		your_command.his[u.uid] = true
	if _hud != null and not his.is_empty():
		_hud.flash_message("You command %s. Your general leads the rest." % YourCommand.LABELS[your_part].to_lower())


## Leave out of the player's order `cmd` those units his general keeps (YourCommand), and drop it if nobody is left.
## Only orders that are carried out are recorded, so a replay asks nobody. Returns whether the order stands.
func _taken_from_you(cmd: Dictionary) -> bool:
	if your_command.his.is_empty() or (int(cmd["target"]) == ORDER_DELEGATION_ONLY and int(cmd["frontage"]) > 0):
		return true
	var asked: Array = cmd["units"].map(func(uid) -> Unit: return _unit_by_uid(int(uid))).filter(
			func(u: Unit) -> bool: return u != null)
	var say: Callable = _hud.flash_message if _hud != null else func(_words: String) -> void: pass
	var granted: Array = your_command.granted(asked, _team_units(0), _own_general.reserve,
			_ai_perceptible_units(0).filter(func(u: Unit) -> bool: return u.team != 0), say)
	cmd["units"] = granted.map(func(u: Unit) -> int: return u.uid)
	if cmd.has("abreast"):
		cmd["abreast"] = cmd["abreast"].filter(func(uid) -> bool: return cmd["units"].has(int(uid)))
	if granted.is_empty():
		_pending_orders.erase(cmd)
	return not granted.is_empty()


## The player's general leads his whole army, as he chose on the campaign map.
func _hand_over_all() -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return   # the recording hands them over
	enqueue_delegation(_team_units(0).map(func(u: Unit) -> int: return u.uid), OwnGeneral.GROUP)
	if _hud != null:
		_hud.flash_message("Your general commands. An order to a unit takes it back.")


func _team_units(team: int) -> Array:
	var out: Array = []
	for node in get_tree().get_nodes_in_group("units"):
		var u = node as UnitRef
		if u != null and u.team == team:
			out.append(u)
	return out


## `team`'s whole roster still on the field -- fightable ("units") AND currently-routing
## ("routers") -- the node-returning twin of _team_in_play's own "units" +
## "routers" union. General.decide_army reads this (not the narrower _team_units) so a unit
## that temporarily routs doesn't shrink the reserve-fraction denominator and silently pull a
## genuine reserve into the active line by pure headcount arithmetic, independent of the
## doctrine's own morale-commit threshold -- see General.gd's own doc comment on why the
## roster stays stable across a routing episode. Downstream (Subcommander, UnitLeader) already
## no-ops for a ROUTING unit regardless of which array it rides in, so including it here is
## safe even though it can't actually receive or act on a directive right now.
func _team_roster(team: int) -> Array:
	var out: Array = []
	for group in ["units", "routers"]:
		for node in get_tree().get_nodes_in_group(group):
			var u = node as UnitRef
			if u != null and u.team == team:
				out.append(u)
	return out


## Whether a team still has any body on the field that could yet fight — a fightable
## unit OR a routing one. A routing unit has left the "units" group for "routers", but
## it is still on the field and may rally back into the fight, so it keeps its team in
## play. Only once a team's last body has truly gone (died, shattered, or left the field)
## does it fall out of play. Used by _check_victory so a team isn't declared defeated
## while its final unit is merely routing and might still recover.
func _team_in_play(team: int) -> bool:
	for group in ["units", "routers"]:
		for node in get_tree().get_nodes_in_group(group):
			var u = node as UnitRef
			if u != null and u.team == team:
				return true
	return false


func _check_victory() -> void:
	# Drill mode has no opponent, so "no enemies" is never a win — the rehearsal runs on.
	if drill_mode:
		return
	# A team is still contesting the battle while it has any body on the field — a
	# fightable unit or a routing one that might rally. Waiting on routers is bounded:
	# each rout resolves (rally or shatter) within its own rout_time (default ROUT_TIME), so a
	# both-sides-only-routers state can't stall the outcome — it just defers the call until
	# the routers settle.
	var p_alive: bool = _team_in_play(0)
	var e_alive: bool = _team_in_play(1)
	if not p_alive and not e_alive:
		_end("Mutual Destruction")
	elif not e_alive:
		_end("Victory!")
	elif not p_alive:
		_end("Defeat")


func _end(text: String) -> void:
	_ended = true
	# Persist the just-played battle so it can be replayed. Playback doesn't
	# re-save (the file already exists).
	if Replay.mode == Replay.Mode.RECORD:
		Replay.save(text, _tick)
	# Report the outcome back to the campaign if this clash was launched from the map,
	# before the HUD's "Return to Campaign" button can act on it.
	if CampaignBattle.active:
		_report_campaign_result(text)
	# Fanfare on a win; the somber sting otherwise. A mutual-destruction draw
	# isn't a win either, so it shares the defeat sound.
	Sfx.play(&"victory" if text == "Victory!" else &"defeat")
	_hud.show_end(text)


## Tell the campaign what each side has left, regiment by regiment. Men still running, and men
## who ran clear of the field, are left (CampaignRoll). If neither side holds the field the
## assault has failed. Replay playback doesn't overwrite a result the live battle already reported.
func _report_campaign_result(text: String) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK or _camp_rolls.is_empty():
		return
	CampaignBattle.result = {
		"attacker_won": text == "Victory!",
		"attacker": _camp_rolls["attacker"].army_now(),
		"defender": _camp_rolls["defender"].army_now(),
		"seconds": float(_tick) / Replay.PHYSICS_TPS,
		"led": _who_led.story(),
	}


## Evaluate and emit battle-significant event signals
func _evaluate_battle_event_signals() -> void:
	if _ended or drill_mode:
		return

	var h0 := 0
	var h1 := 0
	var f0_sum := 0.0
	var f0_cnt := 0
	var f1_sum := 0.0
	var f1_cnt := 0

	var all_units := get_tree().get_nodes_in_group("units")
	for node in all_units:
		var u = node as UnitRef
		if u == null or u.state == UnitRef.State.DEAD:
			continue
		var live: int = u.soldiers
		if u.team == 0:
			h0 += live
			f0_sum += u.fatigue
			f0_cnt += 1
		elif u.team == 1:
			h1 += live
			f1_sum += u.fatigue
			f1_cnt += 1

	if _initial_team_headcount[0] == 0 and _initial_team_headcount[1] == 0:
		_initial_team_headcount[0] = h0
		_initial_team_headcount[1] = h1

	# 1. Tide of battle transition (strongest team changes)
	var stronger := -1
	if h0 > h1:
		stronger = 0
	elif h1 > h0:
		stronger = 1

	if _last_tide_stronger_team == -2:
		_last_tide_stronger_team = stronger
	elif stronger != _last_tide_stronger_team and (h0 > 0 or h1 > 0):
		_last_tide_stronger_team = stronger
		tide_of_battle_changed.emit(stronger)

	# 2. Army half destroyed (headcount <= 50% of starting headcount)
	for team_id in [0, 1]:
		if not _army_half_destroyed_emitted[team_id] and _initial_team_headcount[team_id] > 0:
			var h: int = h0 if team_id == 0 else h1
			if h <= int(_initial_team_headcount[team_id] * 0.5):
				_army_half_destroyed_emitted[team_id] = true
				army_half_destroyed.emit(team_id)

	# 3. Army tired (average unit fatigue >= 50.0)
	var avg_f0: float = f0_sum / float(f0_cnt) if f0_cnt > 0 else 0.0
	var avg_f1: float = f1_sum / float(f1_cnt) if f1_cnt > 0 else 0.0

	if not _army_tired_emitted[0] and f0_cnt > 0 and avg_f0 >= 50.0:
		_army_tired_emitted[0] = true
		army_tired.emit(0)
	if not _army_tired_emitted[1] and f1_cnt > 0 and avg_f1 >= 50.0:
		_army_tired_emitted[1] = true
		army_tired.emit(1)

	# 4. General killed or routed
	var all_routers := get_tree().get_nodes_in_group("routers")
	var active_and_routers: Array = []
	active_and_routers.append_array(all_units)
	active_and_routers.append_array(all_routers)

	for node in active_and_routers:
		var u = node as UnitRef
		if u != null and u.is_general:
			if u.state == UnitRef.State.DEAD and not _general_killed_emitted.has(u.uid):
				_general_killed_emitted[u.uid] = true
				general_killed_or_routed.emit(u.team, u, "killed")
			elif u.state == UnitRef.State.ROUTING and not _general_routed_emitted.has(u.uid):
				_general_routed_emitted[u.uid] = true
				general_killed_or_routed.emit(u.team, u, "routed")

