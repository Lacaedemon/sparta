extends Node2D
class_name SelectionManager
## Mouse control for the player's army (team 0) -- or every army, under Battle.
## all_teams_control (the debug/testing mode from AllTeamsControl.gd, see _is_own_team):
##   Left click        — select one friendly unit (its block or its raised flag)
##   Left click + drag — box-select friendly units
##   Right click       — move there, or attack the enemy unit clicked (block or flag)
##   Drag a flank grip — resize a single selected unit's frontage (line width);
##                       the far flank stays anchored, so only the dragged edge moves
##   [ / ]             — narrow / widen the selected units by one file

const UnitRef = preload("res://scripts/Unit.gd")  # avoid global-class-cache dependency
const CompanyColumnsRef = preload("res://scripts/CompanyColumns.gd")
const BattleRef = preload("res://scripts/Battle.gd")  # for the waypoint-append sentinel

const CLICK_THRESHOLD: float = 6.0
const DOUBLE_CLICK_MS: int = 350
const CURSOR_SIZE: int = 24   # generated order-mode cursor
# How far past a unit's RADIUS a click still lands on its block (world px). The body-pick
# radius is RADIUS + this; a flag click only resolves outside that range (see _unit_at).
const BODY_PICK_PAD: float = 6.0
# Sentinel _unit_at team argument: "whichever team(s) the player currently controls" (see
# _is_own_team) rather than one specific team -- used for plain left-click/box selection,
# which under all-teams control should hit any team's unit, not just team 0.
const TEAM_ANY_OWN: int = -1
# Click tolerance (world px) grown around a unit's raised standard so the flag and its thin
# pole are comfortably clickable, not just their exact drawn pixels.
const FLAG_HIT_PAD: float = 4.0

# Frontage resize grips: small squares on a singly-selected unit's flanks. Drag one
# to widen/narrow the line; the bracket keys do the same in single-file steps.
const RESIZE_HANDLE_GAP: float = 10.0     # px the grip sits past the flank soldier's body
const RESIZE_HANDLE_SIZE: float = 6.0     # grip half-size (px)
const RESIZE_HANDLE_HIT: float = 13.0     # cursor radius that grabs a grip (px)
const RESIZE_HANDLE_COLOR: Color = Color(0.95, 0.95, 0.3, 0.9)   # match selection yellow

# Drag-to-form-up: a right-drag at least this wide (world px) deploys the selection along
# the dragged line; shorter drags fall back to a plain move order. A single unit fills the
# whole line; several units split it into contiguous slices (see _form_up_slices).
const FORM_UP_MIN_WIDTH: float = 24.0
const FORM_UP_COLOR: Color = Color(0.45, 0.95, 0.55, 0.95)   # match the move-order green
# The least gap (world px) left between adjacent units' slices in a multi-unit line, so each regiment
# reads as distinct and their flanks don't jostle at the seams (_seams).
const MULTI_FORM_UP_GAP: float = 12.0
# A max_soldiers cap large enough that files_for_halfwidth's own [1, max_soldiers] clamp never
# binds when computing a SHARED file count (before the real per-unit clamp is applied
# separately) -- see _equal_count_width_files. Far above any loadout's actual max_soldiers.
const UNBOUNDED_FILES: int = 1000000

# How a multi-unit form-up splits the dragged line among the selected units, along two
# independent axes: which DIMENSION is held equal (depth = ranks, front-to-back; width =
# files, the dragged frontage), and which BASIS it's held equal in (space = physical world
# units, accounting for each unit's own spacing_scale; count = a plain integer rank/file
# count, blind to spacing differences). EQUAL_DEPTH_SPACE is the default: every unit forms up
# to the same PHYSICAL depth (a TIGHT unit packs more ranks into that depth than a LOOSE one).
# EQUAL_DEPTH is the count basis -- every unit gets the same RANK COUNT regardless of spacing,
# so a LOOSE unit ends up physically deeper than a TIGHT one at the same rank count.
# EQUAL_WIDTH is the space basis for width -- every unit gets the same PHYSICAL frontage.
# EQUAL_WIDTH_COUNT is the count basis for width -- every unit gets the same FILE count. The
# two bases coincide (produce identical results) whenever every unit in the drag shares the
# same spacing_scale (the common same-formation-mode case); they diverge only for a mixed
# TIGHT/LOOSE/NORMAL group. The int values mirror Settings.form_up_dist_default (persisted)
# and are append-only -- EQUAL_DEPTH/EQUAL_WIDTH keep their original values so an existing
# player's persisted choice doesn't silently change meaning; new modes are added after them.
#
# CHECKERBOARD is a different axis entirely (which of the historical acies-triplex layouts
# to use, not which dimension/basis a single line holds equal) -- see docs/acies-triplex-
# design.md. It reuses this same enum/cycle/menu machinery rather than a parallel toggle
# system, since "how a multi-unit form-up splits the dragged line" is exactly what it does
# too, just across two offset rows instead of one.
#
# ECHELON_RIGHT/ECHELON_LEFT are a third axis again: stagger the line into a diagonal instead
# of one straight rank (the four EQUAL_* modes) or an alternate row layout (CHECKERBOARD).
# Historical precedent: Caesar's oblique deployments (Gallic War) and Frederick the Great's
# refined oblique order (Leuthen) -- weight or refuse one flank instead of engaging the whole
# line at once. RIGHT/LEFT name which flank LEADS (advances furthest along the facing
# direction, toward where the line is deployed to fight); the other flank trails, offset back
# from it -- an offensive concentration on the leading flank, or equivalently a refused
# (withheld) trailing flank, depending which end of the same diagonal you read it from. See
# _echelon_slices for the geometry.
#
# COMPANY_COLUMNS draws every unit up deep and narrow with open ground between them, spread
# over the whole drag (Xenophon against the Colchians). See CompanyColumns.
#
# Tray-grid deploy (Settings.tray_row_order_placement plus a 2D tray layout) is a
# separate path entirely -- it does not add a FormUpDist value. Empty tray cells are
# the gaps, not CHECKERBOARD's alternating-index split. See _tray_grid_slices.
enum FormUpDist { EQUAL_DEPTH, EQUAL_WIDTH, EQUAL_DEPTH_SPACE, EQUAL_WIDTH_COUNT, CHECKERBOARD,
		ECHELON_RIGHT, ECHELON_LEFT, COMPANY_COLUMNS }
const FORM_UP_DIST_NAMES := {
	FormUpDist.EQUAL_DEPTH: "Equal depth (count)",
	FormUpDist.EQUAL_WIDTH: "Equal width (space)",
	FormUpDist.EQUAL_DEPTH_SPACE: "Equal depth (space)",
	FormUpDist.EQUAL_WIDTH_COUNT: "Equal width (count)",
	FormUpDist.CHECKERBOARD: "Checkerboard (quincunx)",
	FormUpDist.ECHELON_RIGHT: "Echelon (right leads)",
	FormUpDist.ECHELON_LEFT: "Echelon (left leads)",
	FormUpDist.COMPANY_COLUMNS: "Company columns",
}
# Canonical mode list — every mode that EXISTS, in preferred order (the default first). This
# is the full reference set: the fallback when Settings.form_up_dist_cycle is empty (all
# modes disabled), the enabled-subset filter's iteration order (_cycle_from_settings), and
# what the "keep the default reachable" self-correction (HUD._sync_setting_toggles) draws
# from -- so every mode a player can ever select as the default MUST appear here, or that
# self-correction can never re-add it to Settings.form_up_dist_cycle. CHECKERBOARD, the two
# ECHELON modes and COMPANY_COLUMNS are included here (they're real, selectable modes) but left OUT of
# Settings.form_up_dist_cycle's own persisted DEFAULT VALUE below -- the two lists serve
# different purposes: this one is "what's possible", that one is "what's enabled out of the box".
const FORM_UP_DIST_CYCLE := [FormUpDist.EQUAL_DEPTH_SPACE, FormUpDist.EQUAL_DEPTH,
		FormUpDist.EQUAL_WIDTH, FormUpDist.EQUAL_WIDTH_COUNT, FormUpDist.CHECKERBOARD,
		FormUpDist.ECHELON_RIGHT, FormUpDist.ECHELON_LEFT, FormUpDist.COMPANY_COLUMNS]
const FORM_UP_DIST_CYCLE_KEY := KEY_Y   # cycles the live distribution mode
# Checkerboard geometry (docs/acies-triplex-design.md): the front row's inter-unit gap is
# scaled UP from the normal MULTI_FORM_UP_GAP to roughly that unit's own frontage width (the
# quincunx "gap ≈ own frontage" rule), and the rear row sits this many world units BEHIND the
# front row (away from the facing direction) so the two rows read as visually and physically
# distinct lines. Chosen as a few ranks' worth of FORMATION_SPACING -- deep enough that the
# rows don't visually merge at typical camera zoom, shallow enough the rear row still reads
# as "close support" rather than a separate, disconnected battle line.
const CHECKERBOARD_GAP_SCALE: float = 1.0
const CHECKERBOARD_LINE_GAP: float = 6.0 * UnitRef.FORMATION_SPACING
# Echelon stagger: the physical depth offset (world units, along the facing direction) between
# two adjacent units' slices. A smaller step than CHECKERBOARD_LINE_GAP -- echelon staggers
# progressively across the WHOLE line rather than folding it into two discrete rows, so a
# shallower per-unit step still reads as a clear diagonal once it accumulates across several
# units, without any one pair looking like a disconnected second line.
const ECHELON_STEP: float = 3.0 * UnitRef.FORMATION_SPACING
const DEMO_FORMUP_WINDOW: int = 90   # ticks a replayed deploy line lingers (spans the march)

# Group order distribution: when multiple units issue an attack order, Focused sends
# every unit at the same target; Distributed spreads them across nearby enemies. The
# same toggle governs a multi-unit line-relief order on an engaged friendly line:
# Focused swaps every reliever with the one friendly clicked; Distributed pairs each
# reliever with its own nearby engaged friendly (passage of lines / triplex acies).
# The enum lives in Battle (so the cmd dict uses the same ints) and is aliased here.
const GROUP_ATTACK_MODE_CYCLE := [BattleRef.GroupAttackMode.FOCUSED, BattleRef.GroupAttackMode.DISTRIBUTED]
const GROUP_ATTACK_CYCLE_KEY := KEY_X   # cycles the live group-order distribution mode

# Order-overlay colours (common RTS convention: green = move, red = attack). Teal marks
# a SUPPORT link — same hue as the SUPPORT order cursor (_order_mode_color).
const ORDER_MOVE_COLOR: Color = Color(0.45, 0.95, 0.55, 0.9)
const ORDER_ATTACK_COLOR: Color = Color(0.96, 0.40, 0.32, 0.95)
const ORDER_SUPPORT_COLOR: Color = Color(0.4, 0.95, 0.7, 0.9)

# Demo-pointer overlay (#247): a replay reproduces what the player did with the mouse.
const DEMO_CURSOR_COLOR: Color = Color(1.0, 1.0, 1.0, 0.95)
const DEMO_PULSE_WINDOW: int = 30        # ticks an order's click-pulse lingers (~0.5 s at 60 Hz)
const DEMO_PULSE_BASE_R: float = 6.0     # pulse ring's starting radius (px)
const DEMO_PULSE_GROWTH: float = 0.9     # px the pulse ring expands per tick of age
const DEMO_KEY_WINDOW: int = 42          # ticks a pressed-key chip lingers (~0.7 s at 60 Hz)
const DEMO_KEY_COLOR: Color = Color(1.0, 1.0, 1.0, 0.95)   # key-chip text/border

var _cursor_canvas: CanvasLayer
var _cursor_sprite: Sprite2D
var _cursor_textures: Dictionary = {}   # mode int -> ImageTexture; cached to avoid redundant image allocs

var _dragging: bool = false
var _drag_start: Vector2 = Vector2.ZERO
var _drag_cur: Vector2 = Vector2.ZERO
# Frontage drag-resize: active while a flank grip of a single selected unit is held.
# _resize_files is the live target file count (drives the preview and the commit).
# _resize_anchor is the flank held FIXED through the drag (UnitFormation.Anchor.LEFT/
# RIGHT): the side opposite the grabbed grip, so the drag moves only the grabbed
# flank's edge -- like resizing a window by its edge. CENTRE while no drag is live;
# the keyboard [ / ] resize stays centre-anchored and never sets it.
var _resizing: bool = false
var _resize_unit = null
var _resize_files: int = 0
var _resize_anchor: int = UnitFormation.Anchor.CENTRE
# How far past the dragged flank's outermost slot the press landed, along the drag. The
# grip sits a body radius and a gap beyond that slot, so measuring the width straight to
# the cursor would start the drag that much wide; subtracting this keeps the frontage
# unchanged until the cursor has moved half a pitch from where it grabbed.
var _resize_grab_offset: float = 0.0
# Snapshot of the grip geometry's inputs as of the last redraw request, so _process
# can spot the selected unit moving out from under its grips (see _track_grip_motion).
var _grip_state: Array = []
# Right-mouse drag: a press-hold-drag-release that deploys a single selected unit
# along the dragged line (left flank -> right flank); a short press is a plain order.
var _rmb_down: bool = false
var _rmb_dragging: bool = false
var _rmb_start: Vector2 = Vector2.ZERO
var _replay_highlighted: Array = []   # uids edged by _highlight_replay_selection
var _rmb_shift: bool = false   # Shift state captured at right-button press
# Live multi-unit form-up distribution mode (a FormUpDist value). Starts at the persisted
# default and is cycled on the fly by FORM_UP_DIST_CYCLE_KEY; _form_up_dist_default tracks
# the persisted default so a menu change to it snaps the live mode over (see _on_settings_changed).
var _form_up_dist: int = FormUpDist.EQUAL_DEPTH_SPACE
var _form_up_dist_default: int = FormUpDist.EQUAL_DEPTH_SPACE
# The explicatio the B key and its held-flank forms deal (UnitFormation.ExplicatioDrill) and its
# readings: the side each file's interval opens on (UnitFormation.ExplicatioSide) and whether the
# line keeps its pitch or its ground (UnitFormation.ExplicatioGround). The half-file drill, outward
# and lengthening, until something chooses another; a scripted demo sets them
# (tools/demo/DemoExplicatio.gd). Alt+B, Alt+Shift+B and Alt+Ctrl+B step them (ExplicatioChoice).
var explicatio_drill: int = UnitFormation.ExplicatioDrill.HALF_FILE
var explicatio_side: int = UnitFormation.ExplicatioSide.OUTWARD
var explicatio_ground: int = UnitFormation.ExplicatioGround.LENGTHEN
# Whether the files open before the men step in (ExplicatioOpening.Reading); Alt+Ctrl+Shift+B.
var explicatio_opening: int = ExplicatioOpening.Reading.TOGETHER
# How the men an explicatio sent up the intervals march back when N undoes it
# (DuplicatioMarch.Reading): the walk until Alt+N steps it.
var duplicatio_march: int = DuplicatioMarch.Reading.WALK
# What the explicatio, the duplicatio and the countermarch do when ordered to a block standing
# closer than open order (CloseOrderDrill.Reading): open out first until Alt+Shift+N steps it.
var close_order: int = CloseOrderDrill.Reading.OPEN_FIRST
# Live cycle list: the enabled subset of modes the Y-key steps through, in canonical order.
# Derived from Settings.form_up_dist_cycle; rebuilt whenever that setting changes.
var _form_up_dist_cycle: Array = FORM_UP_DIST_CYCLE.duplicate()
# Monotonic id for a multi-unit drag-line form-up's shared FORM_UP group tag (see
# Battle._form_up_groups / docs/atomic-order-decomposition-design.md) -- an instance field
# (not a static), so a fresh test fixture always starts at 0 with no global-state
# test-isolation hazard. Bumped once per multi-unit _issue_form_up call, never for a
# single-unit deploy (which stays ungrouped, exactly as before this field existed).
var _next_form_up_group_id: int = 0
var _group_attack_mode: int = BattleRef.GroupAttackMode.FOCUSED
# Gameplay-hotkey labels pressed since the last sim tick; Battle drains this each tick
# (take_keys_this_tick) into the replay's keystroke track for the demo overlay.
var _keys_this_tick: Array = []
var _selected: Array = []
# Tracks whether the order overlay was visible last frame (Space held to survey
# all orders), so it's redrawn one final time after Space is released — wiping
# the last frame's order lines.
var _was_showing_orders: bool = false

# Double-click type-select: the last clicked unit and when (ms).
var _last_click_unit = null
var _last_click_ms: int = -100000
# Multi-click for movement gait: track consecutive right-clicks on ground positions.
# Used to determine gait (walk/jog/run/sprint) for disciplined units.
var _last_right_click_pos: Vector2 = Vector2.ZERO
var _last_right_click_ms: int = -100000
var _click_count: int = 0
# Maximum milliseconds between consecutive right-clicks to count as a multi-click combo.
var _click_combo_window_ms: int = 500
# Control groups: number-key digit -> bound Array of units.
var _groups: Dictionary = {}
# Composite (nested) control groups: number-key digit -> Array of OTHER group numbers
# whose current members compose it -- see _bind_group()/_group_union_match(). A group is
# either a flat leaf (present in _groups, absent here) or a composite (present here; any
# stale _groups entry for the same digit is cleared and never read again).
var _group_children: Dictionary = {}
# Armed order mode: the next right-click issues an order in this stance.
# Selected by hotkey (rebindable via ☰ Menu → Keybindings) and shown by the
# cursor + a HUD indicator. Stays armed (sticky) until changed or cleared (Esc).
var _armed_mode: int = BattleRef.OrderMode.NORMAL
# KNOCKBACK_FOCUS's own per-order push-distance parameter, captured from Shift at the
# moment the stance is (re)armed or (re)issued -- a genuine per-order setting (not a
# global Settings toggle): plain hotkey = push just clear of the battle line (false, the
# common case), Shift+hotkey = push much further (true). Meaningless for any other mode;
# rides along on the same enqueue_order/enqueue_stance/enqueue_form_up call that carries
# _armed_mode, so Battle._apply_order_cmd only reads it when mode == KNOCKBACK_FOCUS.
var _armed_knockback_indefinite: bool = false
## One-shot reinforcement-insertion arm (Shift+M): the next right-click on a live friendly
## outside the selection orders the selection to file into it along this Battle.ReinforceAxis.
## NONE when idle; clears on issue and on Esc, like the stance arms.
var _armed_reinforce: int = BattleRef.ReinforceAxis.NONE
# The next march, attack or dragged line waits for the signal (SignalOrders); a further leg leaves it armed.
var _armed_on_signal: bool = false
# Units ordered to march together keep level with each other (MarchInLine), until the player takes it back.
var _in_line: bool = false

# Deterministic cursor injection. Normally null (the cursor follows the live OS mouse). A
# demo-recording tool or a test sets a world position here so the selection/order logic and
# the recorded pointer track use that exact cursor instead of the hardware mouse -- which
# can't be driven headlessly (warp_mouse is ignored) without hijacking the shared system
# cursor. Cleared back to null to return to the real mouse. See _cursor_world().
var _cursor_override = null   # Variant: Vector2 when injected, else null

@onready var _hud = get_node_or_null("../HUD")
@onready var _battle = get_parent()


func _ready() -> void:
	z_index = 100   # draw the selection box over the units
	# Stay responsive during active pause: the player can survey, select, and
	# queue orders while the simulation is frozen (orders apply on resume).
	process_mode = Node.PROCESS_MODE_ALWAYS
	_cursor_canvas = CanvasLayer.new()
	_cursor_canvas.layer = 127
	add_child(_cursor_canvas)
	_cursor_sprite = Sprite2D.new()
	_cursor_sprite.centered = true
	_cursor_sprite.visible = false
	_cursor_canvas.add_child(_cursor_sprite)
	# Start the live form-up distribution at the persisted default. A ☰ menu change
	# to the default also snaps the live mode (see _on_settings_changed).
	_form_up_dist = Settings.form_up_dist_default
	_form_up_dist_default = _form_up_dist
	_form_up_dist_cycle = _cycle_from_settings()
	Settings.changed.connect(_on_settings_changed)


## Rebuild the live cycle from Settings; snap the live mode to the new default when
## the default itself changes (a deliberate ☰ menu pick overrides an in-flight Y-cycle).
func _on_settings_changed() -> void:
	var new_cycle: Array = _cycle_from_settings()
	if new_cycle != _form_up_dist_cycle:
		_form_up_dist_cycle = new_cycle
		# If the current mode is no longer in the cycle, snap to the cycle's first entry.
		if not _form_up_dist_cycle.has(_form_up_dist) and not _form_up_dist_cycle.is_empty():
			_form_up_dist = _form_up_dist_cycle[0]
	if Settings.form_up_dist_default != _form_up_dist_default:
		_form_up_dist_default = Settings.form_up_dist_default
		_form_up_dist = Settings.form_up_dist_default


## Return the enabled subset of FORM_UP_DIST_CYCLE in canonical order. Iterating
## the canonical list (rather than the stored array) guarantees order and validity
## regardless of what is in settings.cfg. Falls back to the full canonical cycle
## when no enabled mode matches, so Y never becomes a total no-op by accident.
func _cycle_from_settings() -> Array:
	var result: Array = []
	for v in FORM_UP_DIST_CYCLE:
		if Settings.form_up_dist_cycle.has(v):
			result.append(v)
	return result if not result.is_empty() else FORM_UP_DIST_CYCLE.duplicate()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				# A press on a selected unit's flank grip starts a frontage resize;
				# anywhere else begins the usual box-select drag.
				var grip = _grip_for_press(_cursor_world())
				if grip != null:
					_begin_resize(grip["unit"], int(grip["side"]), _cursor_world())
				else:
					_dragging = true
					_drag_start = _cursor_world()
					_drag_cur = _drag_start
			elif _resizing:
				_finish_resize()
				queue_redraw()
			else:
				_dragging = false
				_finish_selection()
				queue_redraw()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			if event.pressed:
				# Hold to start a possible form-up drag; resolved on release.
				_rmb_down = true
				_rmb_start = _cursor_world()
				_rmb_dragging = false
				_rmb_shift = event.shift_pressed   # capture Shift at press, not release
			else:
				_finish_right_button(_cursor_world(), _rmb_shift)
				queue_redraw()
	elif event is InputEventMouseMotion:
		if _resizing:
			_update_resize(_cursor_world())
			queue_redraw()
		elif _rmb_down:
			# OPTIMIZATION: Use distance_squared_to instead of distance_to to avoid expensive sqrt
			if _rmb_start.distance_squared_to(_cursor_world()) > CLICK_THRESHOLD * CLICK_THRESHOLD:
				_rmb_dragging = true
			queue_redraw()
		elif _dragging:
			_drag_cur = _cursor_world()
			queue_redraw()
	elif event is InputEventKey and event.pressed and not event.echo:
		# Dispatch the hotkey; if it did something, note its label for the demo overlay.
		if _dispatch_key(event):
			_note_key(_key_label(event))


## Whether event matches key by either its translated keycode or its layout-independent physical_keycode.
static func _is_key(event: InputEventKey, key: Key) -> bool:
	return event.keycode == key or event.physical_keycode == key


## Route fixed modifier chords (Shift+key, Ctrl+key, etc.) before rebindable order modes
## so an order mode bound onto a key with fixed chords (e.g. M, I, V, Q, E, T, O, B, X, Y)
## never swallows those chords.
func _dispatch_fixed_chord(event: InputEventKey) -> bool:
	if not (event.shift_pressed or event.ctrl_pressed):
		return false
	if _is_key(event, KEY_M) and event.shift_pressed and event.ctrl_pressed:
		_arm_reinforce(BattleRef.ReinforceAxis.RANKS)   # next RMB on a friendly inserts by ranks
		return true
	elif _is_key(event, KEY_M) and event.shift_pressed:
		_arm_reinforce(BattleRef.ReinforceAxis.FILES)   # next RMB on a friendly inserts by files
		return true
	elif _is_key(event, KEY_I) and event.shift_pressed:
		_toggle_weapon()
		return true
	elif _is_key(event, KEY_V) and event.ctrl_pressed and event.shift_pressed:
		_issue_countermarch(UnitRef.CountermarchVariant.LACONIAN)
		return true
	elif _is_key(event, KEY_V) and event.ctrl_pressed:
		_issue_countermarch(UnitRef.CountermarchVariant.MACEDONIAN)
		return true
	elif _is_key(event, KEY_V) and event.shift_pressed:
		_issue_countermarch(UnitRef.CountermarchVariant.CHORAL)
		return true
	elif _is_key(event, KEY_Q) and event.shift_pressed:
		_issue_turn_explicatio(-1)
		return true
	elif _is_key(event, KEY_E) and event.shift_pressed:
		_issue_turn_explicatio(1)
		return true
	elif _is_key(event, KEY_DOWN) and event.ctrl_pressed:
		if event.shift_pressed:
			_issue_disengage_with_sacrifice()   # Shift+Ctrl+Down: disengage with rearguard sacrifice
		else:
			_issue_disengage()   # Ctrl+Down: disengage and step back -- combat-legal even while FIGHTING
		return true
	elif _is_key(event, KEY_T) and event.shift_pressed:
		_cycle_formation(true)   # Shift+T: cycle the other way (parallels Shift+Tab)
		return true
	elif _is_key(event, KEY_O) and event.shift_pressed:
		_toggle_schiltron()
		return true
	elif _is_key(event, KEY_B):
		if event.shift_pressed:
			_issue_file_double(1, UnitFormation.Anchor.RIGHT)
			return true
		elif event.ctrl_pressed:
			_issue_file_double(1, UnitFormation.Anchor.LEFT)
			return true
	elif _is_key(event, FORM_UP_DIST_CYCLE_KEY) and event.shift_pressed:
		_cycle_form_up_dist(true)   # Shift+Y: cycle the other way (parallels Shift+Tab)
		return true
	elif _is_key(event, GROUP_ATTACK_CYCLE_KEY) and event.shift_pressed:
		_cycle_group_attack_mode(true)   # Shift+X: cycle the other way (parallels Shift+Tab)
		return true

	if _is_key(event, KEY_G) and event.ctrl_pressed and event.shift_pressed:
		_hand_to_general()
		return true

	var delegate_group: int = _digit_for_keycode(event.keycode)
	if delegate_group < 0:
		delegate_group = _digit_for_keycode(event.physical_keycode)
	if delegate_group >= 0:
		if event.ctrl_pressed and event.shift_pressed:
			_toggle_delegation(delegate_group)
			return true
		elif event.ctrl_pressed:
			_bind_group(delegate_group)
			return true

	return false


## Route a gameplay hotkey to its action. Returns true if a known action fired (so the
## caller records the keystroke for the demo overlay), false for an unhandled key.
func _dispatch_key(event: InputEventKey) -> bool:
	if _dispatch_explicatio_choice(event):
		return true
	if event.alt_pressed and _is_key(event, KEY_G):
		if event.shift_pressed:
			_give_signal()
		else:
			_arm_on_signal()
		return true
	if event.alt_pressed and _is_key(event, KEY_I):
		_toggle_press_in()
		return true
	if event.alt_pressed and _is_key(event, KEY_O):
		step_officers_task()
		return true
	if event.alt_pressed and _is_key(event, KEY_L):
		_toggle_in_line()
		return true
	if event.alt_pressed and event.shift_pressed and _is_key(event, KEY_N):
		_step_close_order()
		return true
	if event.alt_pressed and _is_key(event, KEY_N):
		_step_duplicatio_march()
		return true
	if _dispatch_fixed_chord(event):
		return true

	var mode: int = _order_mode_for_keycode(event.physical_keycode)
	if mode >= 0:
		# KNOCKBACK_FOCUS's own per-order push-distance parameter: Shift held at the
		# moment the hotkey fires picks "indefinite" (push much further) over the
		# default "just clear the line" -- captured here so both the immediate
		# (Ctrl+key) and armed (plain key) paths below carry it.
		_armed_knockback_indefinite = mode == BattleRef.OrderMode.KNOCKBACK_FOCUS \
				and event.shift_pressed
		if event.ctrl_pressed:
			# Ctrl+<stance key> writes the stance in place immediately -- no move/attack
			# needed -- instead of arming it for the next order (see enqueue_stance).
			_issue_stance(mode)
		else:
			_set_armed_mode(mode)   # arm a smart-order stance
		return true
	elif _is_key(event, KEY_I):
		_toggle_rank_relief()   # I: toggle the intra-unit rank-relief (discipline) mode
		return true
	elif _is_key(event, KEY_V):
		_issue_turn_in_place(BattleRef.TurnInPlace.ABOUT)   # conversio: every soldier reverses 180 deg in place
		return true
	elif _is_key(event, KEY_Q):
		_issue_turn_in_place(BattleRef.TurnInPlace.LEFT)   # quarter-turn left: every soldier pivots 90 deg CCW
		return true
	elif _is_key(event, KEY_E):
		_issue_turn_in_place(BattleRef.TurnInPlace.RIGHT)   # quarter-turn right: every soldier pivots 90 deg CW
		return true
	elif _is_key(event, KEY_Z):
		_issue_wheel(-1)   # wheel left: swing 90 deg about the left flank file
		return true
	elif _is_key(event, KEY_C):
		_issue_wheel(1)    # wheel right: swing 90 deg about the right flank file
		return true
	elif _is_key(event, KEY_M):
		_issue_merge()   # merge the selected friendly regiments into one
		return true
	elif _is_key(event, KEY_LEFT) and has_selection():
		_issue_nudge(BattleRef.NudgeDir.LEFT)    # side-step left (holds facing)
		return true
	elif _is_key(event, KEY_RIGHT) and has_selection():
		_issue_nudge(BattleRef.NudgeDir.RIGHT)   # side-step right (holds facing)
		return true
	elif _is_key(event, KEY_DOWN) and has_selection():
		_issue_nudge(BattleRef.NudgeDir.BACK)    # back-step (holds facing)
		return true
	elif _is_key(event, KEY_UP) and has_selection():
		_issue_nudge(BattleRef.NudgeDir.FORWARD)   # forward-step (holds facing)
		return true
	elif _is_key(event, KEY_T):
		_cycle_formation()   # cycle normal -> tight -> loose -> square for selected units
		return true
	elif _is_key(event, KEY_O):
		# Jump straight to the anti-cavalry square (O for orbis) -- a fast reaction to
		# a charge, without cycling through Tight/Loose first. Toggles back to Normal
		# so the same key drops the square once the horse is beaten off. (Shift+O
		# reaches the schiltron variant instead -- see above.)
		_toggle_square()
		return true
	elif _is_key(event, KEY_L):
		# Lock the shield wall (L for locked shields) -- a frontal holding stance.
		# Toggles back to Normal so the same key stands the unit down.
		_toggle_shield_wall()
		return true
	elif _is_key(event, KEY_U):
		# Form testudo (U for testUdo) -- all-around overhead arrow cover. Toggles
		# back to Normal so the same key drops the roof once out of the beaten zone.
		_toggle_testudo()
		return true
	elif _is_key(event, KEY_BRACKETRIGHT):
		_resize_frontage(1)    # right bracket widens the line by one file
		return true
	elif _is_key(event, KEY_BRACKETLEFT):
		_resize_frontage(-1)   # left bracket narrows the line by one file
		return true
	elif _is_key(event, KEY_B):
		_issue_file_double(1)    # explicatio: files split, doubling frontage / halving depth
		return true
	elif _is_key(event, KEY_N):
		_issue_file_double(-1)   # duplicatio: files tuck in, halving frontage / doubling depth
		return true
	elif _is_key(event, FORM_UP_DIST_CYCLE_KEY):
		_cycle_form_up_dist()   # switch how a multi-unit form-up splits the line
		return true
	elif _is_key(event, GROUP_ATTACK_CYCLE_KEY):
		_cycle_group_attack_mode()   # switch focused / distributed attack for multi-unit orders
		return true
	return _handle_group_key(event)   # Ctrl+<0-9> bind / <0-9> recall


## Cycle the live multi-unit form-up distribution mode through _form_up_dist_cycle and flash
## the new mode. Affects only how the dragged line is split among units (not the persisted
## default); an open form-up preview redraws to show the new split. Shift+Y reverses the
## direction (reverse: true), parallel to Shift+T and Shift+X.
func _cycle_form_up_dist(reverse: bool = false) -> void:
	var idx: int = _form_up_dist_cycle.find(_form_up_dist)
	var size: int = _form_up_dist_cycle.size()
	if reverse:
		_form_up_dist = _form_up_dist_cycle[(idx - 1 + size) % size] if idx >= 0 \
				else _form_up_dist_cycle[0]
	else:
		_form_up_dist = _form_up_dist_cycle[(idx + 1) % size] if idx >= 0 \
				else _form_up_dist_cycle[0]
	if _hud != null:
		_hud.flash_message("Form-up: " + str(FORM_UP_DIST_NAMES.get(_form_up_dist, "")))
	Sfx.play(&"order")
	queue_redraw()


## Alt+B steps the explicatio's drill, Alt+Shift+B the side its intervals open on, Alt+Ctrl+B
## the ground it keeps and Alt+Ctrl+Shift+B when its files open, each to its next reading
## (ExplicatioChoice). The B, Shift+B and Ctrl+B that deal the explicatio read the choice; Alt
## alone never orders anything. False for any other key.
func _dispatch_explicatio_choice(event: InputEventKey) -> bool:
	if not event.alt_pressed or not _is_key(event, KEY_B):
		return false
	if event.shift_pressed and event.ctrl_pressed:
		explicatio_opening = ExplicatioChoice.next(ExplicatioOpening.READINGS, explicatio_opening)
	elif event.shift_pressed:
		explicatio_side = ExplicatioChoice.next(ExplicatioChoice.SIDES, explicatio_side)
	elif event.ctrl_pressed:
		explicatio_ground = ExplicatioChoice.next(ExplicatioChoice.GROUNDS, explicatio_ground)
	else:
		explicatio_drill = ExplicatioChoice.next(ExplicatioChoice.DRILLS, explicatio_drill)
	_announce_explicatio()
	return true


## The chosen explicatio worded for the HUD and the toast ("half-file, outward, lengthen,
## together").
func get_explicatio_summary() -> String:
	return ExplicatioChoice.summary(explicatio_drill, explicatio_side, explicatio_ground,
			explicatio_opening)


## Step the drill, from the control bar's explicatio button (same as Alt+B).
func toggle_explicatio_drill() -> void:
	explicatio_drill = ExplicatioChoice.next(ExplicatioChoice.DRILLS, explicatio_drill)
	_announce_explicatio()


## Alt+N steps how the men an explicatio sent up the intervals march back when N undoes it
## (DuplicatioMarch.READINGS): the walk, facing about, or two countermarches. It orders nothing; the toast and the
## control bar's duplicatio button name the choice.
func _step_duplicatio_march() -> void:
	duplicatio_march = ExplicatioChoice.next(DuplicatioMarch.READINGS, duplicatio_march)
	if _hud != null:
		_hud.flash_message("Duplicatio: " + str(DuplicatioMarch.NAMES.get(duplicatio_march, "?")))
		_hud.update_duplicatio(duplicatio_march)
	Sfx.play(&"order")


## Alt+Shift+N steps what the explicatio, the duplicatio and the countermarch do when ordered to
## a block standing closer than open order (CloseOrderDrill.READINGS): open out first, or refuse.
## It orders nothing; the toast names the choice.
func _step_close_order() -> void:
	close_order = ExplicatioChoice.next(CloseOrderDrill.READINGS, close_order)
	if _hud != null:
		_hud.flash_message("Close order: " + str(CloseOrderDrill.NAMES.get(close_order, "?")))
	Sfx.play(&"order")


## Step the duplicatio's reading, from the control bar's duplicatio button (same as Alt+N).
func toggle_duplicatio_march() -> void:
	_step_duplicatio_march()


func _announce_explicatio() -> void:
	if _hud != null:
		_hud.flash_message("Explicatio: " + get_explicatio_summary())
		_hud.update_explicatio(get_explicatio_summary())
	Sfx.play(&"order")


## Cycle the live group-attack distribution mode and flash the new name.
## Affects only multi-unit attack orders (single unit or non-attack orders always use focused).
## Shift+X reverses the direction (reverse: true), parallel to Shift+T and Shift+Y.
func _cycle_group_attack_mode(reverse: bool = false) -> void:
	var idx: int = GROUP_ATTACK_MODE_CYCLE.find(_group_attack_mode)
	var size: int = GROUP_ATTACK_MODE_CYCLE.size()
	if reverse:
		_group_attack_mode = GROUP_ATTACK_MODE_CYCLE[(idx - 1 + size) % size] if idx >= 0 \
				else GROUP_ATTACK_MODE_CYCLE[0]
	else:
		_group_attack_mode = GROUP_ATTACK_MODE_CYCLE[(idx + 1) % size] if idx >= 0 \
				else GROUP_ATTACK_MODE_CYCLE[0]
	if _hud != null:
		_hud.flash_message(BattleRef.GROUP_ATTACK_MODE_NAMES.get(_group_attack_mode, ""))
		_hud.update_group_attack_mode(_group_attack_mode)
	Sfx.play(&"order")


func _finish_selection() -> void:
	_clear_selection()
	var rect := Rect2(_drag_start, _drag_cur - _drag_start).abs()

	if rect.size.length_squared() < CLICK_THRESHOLD * CLICK_THRESHOLD:
		_finish_click(_unit_at(_drag_start, TEAM_ANY_OWN))
	else:
		for node in get_tree().get_nodes_in_group("units"):
			var unit = node as UnitRef
			if unit == null or not _is_own_team(unit.team) or unit.state == UnitRef.State.DEAD:
				continue
			if not unit.visible or _leads_it_for_you(unit):
				continue
			if unit.intersects_rect(rect):
				_select(unit)
		_last_click_unit = null   # a box-select breaks any double-click streak

	if not _selected.is_empty():
		Sfx.play(&"select")
	_refresh_hud()


## Resolve a single left-click: a second click on the same unit within the
## double-click window selects every visible friendly of that type; otherwise it
## is an ordinary single select.
func _finish_click(u) -> void:
	var now: int = Time.get_ticks_msec()
	if u != null and u == _last_click_unit and now - _last_click_ms <= DOUBLE_CLICK_MS:
		_select_same_type(u)
		_last_click_unit = null   # consume, so a third click starts a fresh streak
		return
	if u == null:
		_last_click_unit = null   # click on empty space ends any streak
		return
	_select(u)
	_last_click_unit = u
	_last_click_ms = now


## Select every alive controllable unit (team 0, or every team under all-teams control)
## sharing the prototype's type.
func _select_same_type(proto) -> void:
	for node in get_tree().get_nodes_in_group("units"):
		var unit = node as UnitRef
		if unit == null or not _is_own_team(unit.team) or unit.state == UnitRef.State.DEAD:
			continue
		if _same_type(unit, proto) and _leads_it_for_you(unit) == _leads_it_for_you(proto):
			_select(unit)


## Whether the player's general leads `u` while the player commands a wing (YourCommand). A box leaves such a unit
## out, so that an order to the wing asks for nobody else's men. A click still picks it.
func _leads_it_for_you(u: Unit) -> bool:
	return _battle is BattleRef and _battle.your_command.answers_to_him(u)


## Two units are the "same type" when their cavalry/anti-cavalry/ranged roles
## match (Infantry / Spearmen / Cavalry / Archers), regardless of name or stats.
func _same_type(a, b) -> bool:
	return a.is_cavalry == b.is_cavalry and a.anti_cavalry == b.anti_cavalry \
			and a.is_ranged == b.is_ranged


## Return the Gait for the current multi-click count: WALK (1 click), JOG (2),
## RUN (3), SPRINT (4+). Returns RUN whenever append is true, regardless of click
## count (Shift+click for waypoint append uses run speed to maintain current behavior).
func _gait_from_click_count(click_count: int, append: bool = false) -> int:
	if append:
		return BattleRef.Gait.RUN
	match click_count:
		1: return BattleRef.Gait.WALK
		2: return BattleRef.Gait.JOG
		3: return BattleRef.Gait.RUN
		_: return BattleRef.Gait.SPRINT


func _issue_order(world_pos: Vector2, append: bool = false, gait: int = -1) -> void:
	# Orders are replayed, so the player can't steer a playback.
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	if _selected.is_empty():
		return
	# Gather the selection as stable uids and hand the order to Battle, which
	# records it and applies it on the next physics tick (so live and replayed
	# orders take exactly the same code path). Selection and camera stay live —
	# only the simulation-affecting order is routed through the recorder.
	var enemy = _unit_at(world_pos, _enemy_team(), true)
	var target_uid: int = -1
	# Set when the click resolves to a line-relief target (a friendly, not a SUPPORT
	# ward) -- distinguishes it from a SUPPORT ward below, which always stays focused.
	var relief_click: bool = false
	# The reinforcement axis this click routes: set only by the armed-friendly branch below.
	var reinforce: int = BattleRef.ReinforceAxis.NONE
	if enemy != null:
		target_uid = enemy.uid
	else:
		# Right-clicking a friendly that isn't part of the selection targets it: a
		# line-relief order on an engaged friendly, or — when SUPPORT is armed
		# — a guard order on any friendly, engaged or not. Plain ground stays
		# an ordinary move.
		var supporting: bool = _armed_mode == BattleRef.OrderMode.SUPPORT
		var reinforcing: bool = _armed_reinforce != BattleRef.ReinforceAxis.NONE
		# While an insertion is armed the lookup includes routers too, so a click on a
		# routing friendly reaches the guard (which refuses it by name) instead of
		# resolving to open ground and leaving the arm set.
		var friend: UnitRef = _unit_at(world_pos, _friend_team(), reinforcing)
		if friend != null and not _selected.has(friend) and reinforcing:
			# Reinforcement insertion targets ANY live friendly, idle or engaged. Refuse
			# up front (with the reason on the HUD) rather than issuing an order Battle
			# would drop silently. This click consumes the arm either way, like a stance
			# arm; a click that resolves to anything else (open ground, an enemy, a
			# selected friendly) leaves it armed for the next friendly, as documented.
			var reason: String = _reinforce_refusal(friend, _armed_reinforce)
			reinforce = _armed_reinforce
			_armed_reinforce = BattleRef.ReinforceAxis.NONE
			if reason != "":
				if _hud != null:
					_hud.flash_message(reason)
				return
			target_uid = friend.uid
		elif friend != null and not _selected.has(friend) \
				and (supporting or friend.state == UnitRef.State.FIGHTING):
			target_uid = friend.uid
			relief_click = not supporting
		elif append:
			# Shift on plain ground queues a waypoint; the sentinel rides the
			# target field so Battle appends instead of replacing the route. Append
			# is ignored when the click resolves to an attack or relief target.
			target_uid = BattleRef.ORDER_APPEND_WAYPOINT
	var uids: Array = []
	for unit in _selected:
		if is_instance_valid(unit):
			uids.append(unit.uid)
	if uids.is_empty():
		return
	var on_signal: bool = _armed_on_signal and target_uid != BattleRef.ORDER_APPEND_WAYPOINT
	var bar: String = SignalOrders.refusal(relief_click or reinforce != BattleRef.ReinforceAxis.NONE)
	if on_signal and bar != "":
		if _hud != null:
			_hud.flash_message(bar)
		return
	# Apply group-attack distribution for multi-unit attacks on enemy units, and for
	# multi-unit line-relief orders on an engaged friendly line -- the same toggle
	# spreads a passage-of-lines relief across distinct tired units instead of every
	# reliever swapping with the one clicked (Polybius's triplex acies). A SUPPORT
	# ward and a ground move always stay focused.
	var group_attack: int = BattleRef.GroupAttackMode.FOCUSED
	if uids.size() > 1 and (enemy != null or relief_click):
		group_attack = _group_attack_mode
	_battle.enqueue_order(uids, world_pos, target_uid, _armed_mode, group_attack, gait,
			_armed_knockback_indefinite, reinforce, on_signal, _line_of(uids) if target_uid < 0 else [])
	if on_signal:
		_armed_on_signal = false
	Sfx.play(&"order")


## Whether units ordered off together from now on march in line, or each at its own pace.
func _toggle_in_line() -> void:
	_in_line = not _in_line
	if _hud != null:
		_hud.flash_message("Units sent off together march in line, each waiting for its neighbours" if _in_line
				else "Units sent off together march each at its own pace")


## Send the selected units in among friends who fight across their way, or have them wait behind them
## again: all of them the other way from the first.
func _toggle_press_in() -> void:
	if Replay.mode == Replay.Mode.PLAYBACK or not has_selection():
		return
	var press_in: bool = _selected[0].behind_the_fight != BehindTheFight.Way.PRESS_ON
	set_selected_press_in(press_in)
	if _hud != null:
		_hud.show_press_in(press_in)
		_hud.flash_message("They press in among friends who fight" if press_in
				else "They wait behind friends who fight")


## Those of `uids` who are to keep level with each other on the march they are given: all, or none.
func _line_of(uids: Array) -> Array:
	return uids.duplicate() if _in_line and uids.size() > 1 else []


## The next order waits until the general gives the signal. The same key again takes that back.
func _arm_on_signal() -> void:
	if Replay.mode == Replay.Mode.PLAYBACK or not has_selection():
		return
	_armed_on_signal = not _armed_on_signal
	if _hud != null:
		_hud.flash_message("The next order waits for the signal (Alt+Shift+G gives it)" if _armed_on_signal
				else "The next order goes at once")


## Give the signal to the selected units that wait for one, or to every one that does when none is selected.
func _give_signal() -> void:
	var units: Array = _live_selected_units()
	if units.is_empty():
		units = get_tree().get_nodes_in_group("units").filter(_battle.is_player_commanded)
	if _battle.enqueue_signal(units.map(func(u: Unit) -> int: return u.uid)):
		Sfx.play(&"order")
	elif _hud != null:
		_hud.flash_message("No unit here waits for a signal")


## Arm a one-shot reinforcement insertion along `axis` (FILES or RANKS) for the next right-click
## on a friendly. An unsupported axis flashes the guard's own refusal reason and arms nothing.
func _arm_reinforce(axis: int) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK or not has_selection():
		return
	if axis != BattleRef.ReinforceAxis.FILES and axis != BattleRef.ReinforceAxis.RANKS:
		# Refused whether or not a live unit is found: a selection whose units all died
		# this tick must not arm the axis with the wrong HUD message either.
		if _hud != null:
			_hud.flash_message(ReinforceGuard.refusal_reason(null, null, axis))
		return
	_armed_reinforce = axis
	if _hud != null:
		var msg: String = "Reinforce: right-click the friendly regiment to deepen" \
				if axis == BattleRef.ReinforceAxis.RANKS \
				else "Reinforce: right-click the friendly regiment to file into"
		_hud.flash_message(msg)


## The refusal reason of the first selected unit that may not reinforce `host` along `axis`
## ("" when every live selected unit may) -- the same per-unit check Battle re-runs at its
## apply site (ReinforceGuard.refusal_reason), applied to the whole selection so a mixed one
## is refused up front rather than half of it marching and the rest halting at the apply site.
func _reinforce_refusal(host: UnitRef, axis: int = BattleRef.ReinforceAxis.FILES) -> String:
	var any_live: bool = false
	for unit in _selected:
		if not is_instance_valid(unit) or unit.state == UnitRef.State.DEAD:
			continue   # the same live predicate as _selected_uids: a dead node lingers a frame
		any_live = true
		var reason: String = ReinforceGuard.refusal_reason(unit, host, axis)
		if reason != "":
			return reason
	return "" if any_live else "Nothing selected to reinforce with"


# --- drag-to-form-up (move orders) -----------------------------------------

## Resolve a right-button release: a wide-enough drag on open ground with at least one
## unit selected deploys the selection along the dragged flank line; anything else is the
## ordinary right-click order (move / attack / relief / waypoint).
func _finish_right_button(end_pos: Vector2, append: bool) -> void:
	var was_drag: bool = _rmb_dragging
	var start: Vector2 = _rmb_start
	_rmb_down = false
	_rmb_dragging = false
	if was_drag and _can_form_up(start, end_pos):
		# On a form-up drag, Shift switches the left->right placement from field order
		# (the default) to selection order; it has no append meaning here.
		_issue_form_up(start, end_pos, append)
		# Reset click count on a drag (not a simple click).
		_click_count = 0
	else:
		# Shift+right-click appends a waypoint to the route instead of replacing it,
		# so a march can be plotted as a multi-leg path.
		# Track multi-clicks on ground moves to determine gait (walk/jog/run/sprint).
		var now_ms: int = Time.get_ticks_msec()
		# OPTIMIZATION: Use distance_squared_to instead of distance_to to avoid expensive sqrt
		var click_combo: bool = (now_ms - _last_right_click_ms <= _click_combo_window_ms) and \
			end_pos.distance_squared_to(_last_right_click_pos) < 100.0
		if click_combo:
			_click_count += 1
		else:
			_click_count = 1
		_last_right_click_pos = end_pos
		_last_right_click_ms = now_ms
		var gait: int = _gait_from_click_count(_click_count, append)
		_issue_order(end_pos, append, gait)


## Whether a right-drag from `a` to `b` should deploy a formation line rather than
## issue a plain move: at least one live unit selected, no SUPPORT stance armed, neither
## end on an enemy (that's an attack), and the line is wide enough to be deliberate.
func _can_form_up(a: Vector2, b: Vector2) -> bool:
	# At least one live selected unit, not mid-playback — so a unit that died mid-drag
	# can't be deployed (or drawn from a freed instance).
	var n: int = _live_selected_units().size()
	if n == 0:
		return false
	if _armed_mode == BattleRef.OrderMode.SUPPORT:
		return false
	if _unit_at(a, _enemy_team(), true) != null or _unit_at(b, _enemy_team(), true) != null:
		return false
	# Gaps eat MULTI_FORM_UP_GAP per seam, so require that much extra on top of
	# FORM_UP_MIN_WIDTH -- otherwise a multi-unit drag could leave zero usable width and
	# collapse every unit to a single-file column. Tray-grid deploy counts COLUMNS of the
	# occupied bounding box (empty cells still occupy a slot), not just live unit count.
	# OPTIMIZATION: Use distance_squared_to instead of distance_to to avoid expensive sqrt
	var slots: int = _form_up_front_slots(_live_selected_units())
	var threshold: float = FORM_UP_MIN_WIDTH + MULTI_FORM_UP_GAP * float(maxi(0, slots - 1))
	return a.distance_squared_to(b) >= threshold * threshold


## Deploy the selected units along the dragged flank line: `a` is the left flank, `b` the
## right. The line is split into one contiguous slice per unit (by the live distribution
## mode — equal depth or equal width), all facing perpendicular (so `a` is on their left).
## Each unit is still routed as its own recorded form-up order (a single unit fills the
## whole line exactly as before and a multi-unit deploy replays as the same set of slices),
## but a genuine multi-unit deploy tags every slice's order with the same fresh group id, so
## Battle._apply_order_cmd hangs them all off one shared FORM_UP order in the tree (the
## group-level decomposition docs/atomic-order-decomposition-design.md asks for) instead of
## N unrelated standalone orders. A single-unit deploy carries no group id at all — nothing
## to group — so its order is exactly as before this existed.
func _issue_form_up(a: Vector2, b: Vector2, by_selection_order: bool = false) -> void:
	var units: Array = _order_units_for_line(_live_selected_units(), a, b, by_selection_order)
	if units.is_empty():
		return
	var face: float = _form_up_facing(a, b)
	var slices: Array = _deploy_slices(units, a, b, _form_up_dist)
	var group_id: int = -1
	if slices.size() > 1:
		group_id = _next_form_up_group_id
		_next_form_up_group_id += 1
	var line: Array = _line_of(slices.map(func(s: Dictionary) -> int: return s["unit"].uid))
	for slice in slices:
		_battle.enqueue_form_up([slice["unit"].uid], slice["center"], face, slice["files"],
				_armed_mode, _armed_knockback_indefinite, group_id,
				int(slice.get("line", BattleRef.LINE_INDEX_UNCHANGED)), _armed_on_signal, line)
	_armed_on_signal = false
	Sfx.play(&"order")


## The live (alive, not mid-playback) units in the current selection, in selection order.
## Empty during playback so a form-up can't be issued from a replayed selection.
func _live_selected_units() -> Array:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return []
	var live: Array = []
	for u in _selected:
		if is_instance_valid(u) and u.state != UnitRef.State.DEAD:
			live.append(u)
	return live


## Order the units left->right along the `a`->`b` flank line. By default by current field
## position (each centre projected onto the line), so each marches to the nearest slice
## without crossing a neighbour; with `by_selection_order` the selection order is kept
## (first selected = left flank). A 0/1-unit list needs no ordering.
func _order_units_for_line(units: Array, a: Vector2, b: Vector2, by_selection_order: bool) -> Array:
	if by_selection_order or units.size() < 2:
		return units
	if Settings.tray_row_order_placement:
		var tray = _get_unit_card_tray()
		if tray != null:
			var tray_order: Array = tray.get_units_in_tray_order()
			if not tray_order.is_empty():
				var ordered: Array = units.duplicate()
				var dir_vec: Vector2 = (b - a).normalized()
				ordered.sort_custom(func(p, q):
					var idx_p: int = tray_order.find(p)
					var idx_q: int = tray_order.find(q)
					if idx_p != -1 and idx_q != -1:
						return idx_p < idx_q
					return (p.global_position - a).dot(dir_vec) < (q.global_position - a).dot(dir_vec)
				)
				return ordered
	var dir: Vector2 = (b - a).normalized()
	var ordered: Array = units.duplicate()
	ordered.sort_custom(func(p, q): return (p.global_position - a).dot(dir) < (q.global_position - a).dot(dir))
	return ordered


## The live unit-card tray, or null when HUD is missing / has no tray. Shared by the 1D
## tray-order sort and the 2D tray-grid deploy so both paths agree on the same source.
func _get_unit_card_tray():
	if _hud == null or not _hud.has_method("get_unit_card_tray"):
		return null
	return _hud.get_unit_card_tray()


## True when a form-up drag should place `units` from the tray's 2D grid instead of the
## live FormUpDist mode. Requires the tray-formation toggle, every selected unit to have a
## cell, and a layout that is actually 2D (more than one row, or at least one empty cell
## inside the occupied bounding box). A single filled line keeps today's 1D tray-order
## plus FormUpDist split -- this is only the ranks-and-gaps extension.
func _should_use_tray_grid_layout(units: Array) -> bool:
	if not Settings.tray_row_order_placement or units.is_empty():
		return false
	var tray = _get_unit_card_tray()
	if tray == null or not tray.has_method("cell_of"):
		return false
	var bbox: Dictionary = _tray_occupied_bbox(tray, units)
	if bbox.is_empty():
		return false
	var area: int = int(bbox["rows"]) * int(bbox["cols"])
	return int(bbox["rows"]) > 1 or units.size() < area


## Occupied bounding box of `units` in `tray`: min/max row and column, plus the resulting
## size. Empty when any unit has no cell -- callers treat that as "not a tray layout".
func _tray_occupied_bbox(tray, units: Array) -> Dictionary:
	var min_r: int = 2147483647
	var max_r: int = -1
	var min_c: int = 2147483647
	var max_c: int = -1
	for u in units:
		var cell: Vector2i = tray.cell_of(u)
		if cell.x < 0:
			return {}
		min_r = mini(min_r, cell.x)
		max_r = maxi(max_r, cell.x)
		min_c = mini(min_c, cell.y)
		max_c = maxi(max_c, cell.y)
	return {
		"min_row": min_r,
		"max_row": max_r,
		"min_col": min_c,
		"max_col": max_c,
		"rows": max_r - min_r + 1,
		"cols": max_c - min_c + 1,
	}


## How many front-line slots a form-up of `units` needs. Tray-grid deploy uses the
## bounding-box column count (empty cells still take a slot); every other path uses the
## live unit count, matching the original MULTI_FORM_UP_GAP*(n-1) rule.
func _form_up_front_slots(units: Array) -> int:
	if _should_use_tray_grid_layout(units):
		var tray = _get_unit_card_tray()
		var bbox: Dictionary = _tray_occupied_bbox(tray, units)
		if not bbox.is_empty():
			return int(bbox["cols"])
	return units.size()


## Slice split the live form-up gesture will commit -- tray 2D grid when that mode
## applies, otherwise the FormUpDist split. Preview and commit both read this so they
## cannot disagree.
func _deploy_slices(units: Array, a: Vector2, b: Vector2, mode: int) -> Array:
	if _should_use_tray_grid_layout(units):
		return _tray_grid_slices(units, a, b)
	return _form_up_slices(units, a, b, mode)


## Split the `a`->`b` flank line into one contiguous slice per unit, per the distribution
## `mode`. Returns one {unit, center, files} per unit in the given (left->right) order: the
## slice-centre world point and the file count that fills the slice. The per-unit file counts
## come from the mode (equal depth or equal width); the slices are then laid out left->right
## with a seam between them (_seams) and the whole assembly centred on the drag, so a single
## unit still lands on the line midpoint (collapsing to the old single-unit deploy).
func _form_up_slices(units: Array, a: Vector2, b: Vector2, mode: int) -> Array:
	if mode == FormUpDist.CHECKERBOARD:
		return _checkerboard_slices(units, a, b)
	if mode == FormUpDist.ECHELON_RIGHT or mode == FormUpDist.ECHELON_LEFT:
		return _echelon_slices(units, a, b, mode)
	# A lone unit has no neighbours to leave ground to: it fills the line, as in every mode.
	if mode == FormUpDist.COMPANY_COLUMNS and units.size() > 1:
		return CompanyColumnsRef.slices(units, a, b, _seams(units).max())
	return _line_slices(units, a, b, mode)


## The plain single-line layout shared by the four EQUAL_* modes: one contiguous slice per
## unit along `a`->`b`, per-unit file counts from `mode` (see _files_for_mode), laid out
## left->right with a seam between slices (_seams) and the whole assembly centred on the
## drag. Also the base line _echelon_slices staggers off of.
func _line_slices(units: Array, a: Vector2, b: Vector2, mode: int) -> Array:
	var dir: Vector2 = (b - a).normalized()
	var total: float = a.distance_to(b)
	var seams: Array[float] = _seams(units)
	var span: float = 0.0
	for seam in seams:
		span += seam
	var usable: float = maxf(total - span, 0.0)
	var files_per_unit: Array = _files_for_mode(units, usable, mode)
	# Lay the slices out from a left edge that centres the whole assembly on the drag, so a
	# line that doesn't exactly fill the drag (file rounding) still sits symmetric on it.
	# Each slice's width uses ITS unit's own grid pitch (spacing_scale folded in) -- the
	# density-blind pitch halved a loose unit's slice, so its real block overflowed into the
	# neighbouring slice and the deployed formations physically overlapped.
	for i in range(units.size()):
		span += _slice_width(units[i], int(files_per_unit[i]))
	var out: Array = []
	var cursor: float = (total - span) * 0.5   # distance along the line to the current slice's left edge
	for i in range(units.size()):
		var w: float = _slice_width(units[i], int(files_per_unit[i]))
		var center: Vector2 = a + dir * (cursor + w * 0.5)
		out.append({"unit": units[i], "center": center, "files": int(files_per_unit[i])})
		cursor += w + (seams[i] if i < seams.size() else 0.0)
	return out


## The ground (wu) between the end man of each of `units`, left to right along a line, and the end man of
## the next: half of each one's file, as two files of a block stand. So a rider, who needs more room
## than a man on foot, has it beside his neighbours too, and a unit that comes up last finds its place
## open. Never less than `least`.
func _seams(units: Array, least: float = MULTI_FORM_UP_GAP) -> Array[float]:
	var out: Array[float] = []
	for i in range(units.size() - 1):
		out.append(maxf(least, (units[i].file_pitch_wu() + units[i + 1].file_pitch_wu()) * 0.5))
	return out


## Full width (world units) a regiment's block occupies at `files` files on its own grid
## pitch -- twice _resize_preview_half_width, kept as its own name so slice-layout call
## sites read as geometry, not preview code.
func _slice_width(u, files: int) -> float:
	return _resize_preview_half_width(u, files) * 2.0


## Front-to-back depth (world units) a regiment occupies at `files` files on its own rank
## pitch -- the depth counterpart of _slice_width, so stacked tray ranks cannot overlap.
func _slice_depth(u, files: int) -> float:
	var n: int = u.soldiers if u.soldiers > 0 else u.max_soldiers
	var ranks: int = UnitFormation.ranks_for(n, maxi(1, files))
	return float(maxi(0, ranks - 1)) * u.rank_pitch_wu()


## Tray-grid layout: place each selected unit at its tray cell relative to the dragged
## front line. Row 0 of the occupied bounding box is the front rank (on the drag, matching
## _line_slices putting centres on the line); later rows sit behind, spaced by each rank's
## own formation depth plus MULTI_FORM_UP_GAP. Columns divide the drag equally, and empty
## cells still occupy a column so a tray gap becomes a real spatial gap -- distinct from
## FormUpDist.CHECKERBOARD, which alternates by selection index and ignores the tray.
func _tray_grid_slices(units: Array, a: Vector2, b: Vector2) -> Array:
	var tray = _get_unit_card_tray()
	if tray == null:
		return _line_slices(units, a, b, FormUpDist.EQUAL_WIDTH)
	var bbox: Dictionary = _tray_occupied_bbox(tray, units)
	if bbox.is_empty():
		return _line_slices(units, a, b, FormUpDist.EQUAL_WIDTH)
	var n_rows: int = int(bbox["rows"])
	var n_cols: int = int(bbox["cols"])
	var min_r: int = int(bbox["min_row"])
	var min_c: int = int(bbox["min_col"])
	var occ: Array = []
	for r in n_rows:
		var row: Array = []
		row.resize(n_cols)
		occ.append(row)
	for u in units:
		var cell: Vector2i = tray.cell_of(u)
		occ[cell.x - min_r][cell.y - min_c] = u
	var dir: Vector2 = (b - a).normalized()
	var total: float = a.distance_to(b)
	# Any unit may stand in the next column, so the widest files set the seam for all.
	var seam: float = MULTI_FORM_UP_GAP
	for u in units:
		seam = maxf(seam, u.file_pitch_wu())
	var usable: float = maxf(total - seam * float(n_cols - 1), 0.0)
	var col_width: float = usable / float(n_cols) if n_cols > 0 else 0.0
	var files_of: Dictionary = {}
	var depth_of: Dictionary = {}
	for u in units:
		var files: int = UnitFormation.files_for_halfwidth(
				col_width * 0.5, u.max_soldiers, u.file_pitch_wu())
		files_of[u.get_instance_id()] = files
		depth_of[u.get_instance_id()] = _slice_depth(u, files)
	var row_depth: Array = []
	var occupied_max: float = 0.0
	for r in n_rows:
		var d: float = 0.0
		var any_unit: bool = false
		for c in n_cols:
			var occupant = occ[r][c]
			if occupant != null:
				any_unit = true
				d = maxf(d, float(depth_of[occupant.get_instance_id()]))
		row_depth.append(d)
		if any_unit:
			occupied_max = maxf(occupied_max, d)
	for r in n_rows:
		if float(row_depth[r]) <= 0.0:
			row_depth[r] = occupied_max
	var row_offset: Array = []
	var acc: float = 0.0
	for r in n_rows:
		if r == 0:
			row_offset.append(0.0)
			acc = float(row_depth[0]) * 0.5
		else:
			acc += MULTI_FORM_UP_GAP + float(row_depth[r]) * 0.5
			row_offset.append(acc)
			acc += float(row_depth[r]) * 0.5
	var face: float = _form_up_facing(a, b)
	var back: Vector2 = -Vector2.RIGHT.rotated(face)
	var span: float = col_width * float(n_cols) + seam * float(n_cols - 1)
	var out: Array = []
	for r in n_rows:
		var cursor: float = (total - span) * 0.5
		for c in n_cols:
			var occupant = occ[r][c]
			if occupant != null:
				var center: Vector2 = a + dir * (cursor + col_width * 0.5)
				center += back * float(row_offset[r])
				out.append({
					"unit": occupant,
					"center": center,
					"files": int(files_of[occupant.get_instance_id()]),
					"line": min_r + r,
				})
			cursor += col_width + seam
	return out


## Checkerboard (quincunx) layout, docs/acies-triplex-design.md: alternates the ordered
## `units` into a front row (even ordinal position: 1st, 3rd, ...) and a rear row (odd
## ordinal: 2nd, 4th, ...). The front row lays out along `a`->`b` like the other modes, but
## with each gap scaled to roughly the WIDER of its two neighbouring units' own frontage
## (CHECKERBOARD_GAP_SCALE) instead of the flat MULTI_FORM_UP_GAP -- the historical "gap ≈
## own frontage" rule. Each rear unit sits at the lateral midpoint of one front-row gap,
## offset CHECKERBOARD_LINE_GAP world units BACK (away from the facing direction) so the two
## rows read as distinct lines. Per-unit file counts come from the same EQUAL_DEPTH_SPACE
## basis the default mode uses, computed once across the whole ordered selection so a
## front/rear pair drawn from the same drag gets a comparable frontage -- checkerboard only
## changes ROW/GAP geometry, not per-unit sizing.
func _checkerboard_slices(units: Array, a: Vector2, b: Vector2) -> Array:
	var dir: Vector2 = (b - a).normalized()
	var total: float = a.distance_to(b)
	var front: Array = []
	var rear: Array = []
	for i in range(units.size()):
		if i % 2 == 0:
			front.append(units[i])
		else:
			rear.append(units[i])
	var usable: float = maxf(total - MULTI_FORM_UP_GAP * float(units.size() - 1), 0.0)
	var files_all: Array = _files_for_mode(units, usable, FormUpDist.EQUAL_DEPTH_SPACE)
	var front_widths: Array = []
	var front_files: Array = []
	var rear_widths: Array = []
	var rear_files: Array = []
	for i in range(units.size()):
		var w: float = _slice_width(units[i], int(files_all[i]))
		if i % 2 == 0:
			front_files.append(files_all[i])
			front_widths.append(w)
		else:
			rear_files.append(files_all[i])
			rear_widths.append(w)
	# Front-row gaps: one between each adjacent pair, sized off the wider neighbour so a big
	# unit next to a small one still gets a gap proportional to what it actually needs to clear.
	var front_gaps: Array = []
	for i in range(front.size() - 1):
		front_gaps.append(maxf(front_widths[i], front_widths[i + 1]) * CHECKERBOARD_GAP_SCALE
				+ MULTI_FORM_UP_GAP)
	var front_span: float = 0.0
	for w in front_widths:
		front_span += w
	for g in front_gaps:
		front_span += g
	var out: Array = []
	var front_centers: Array = []
	var cursor: float = (total - front_span) * 0.5
	for i in range(front.size()):
		var center: Vector2 = a + dir * (cursor + front_widths[i] * 0.5)
		front_centers.append(center)
		out.append({"unit": front[i], "center": center, "files": int(front_files[i]), "line": 0})
		cursor += front_widths[i]
		if i < front_gaps.size():
			cursor += front_gaps[i]
	var face: float = _form_up_facing(a, b)
	var back_offset: Vector2 = -Vector2.RIGHT.rotated(face) * CHECKERBOARD_LINE_GAP
	for i in range(rear.size()):
		var lateral: Vector2
		if i < front_centers.size() - 1:
			# The common case: sit in the gap between front unit i and i+1.
			lateral = (front_centers[i] + front_centers[i + 1]) * 0.5
		elif front_centers.size() >= 2:
			# One rear unit more than front has internal gaps (an even-sized selection):
			# extend the same lateral pitch past the last front unit instead of stacking it
			# on an existing slot.
			var pitch: Vector2 = front_centers[front_centers.size() - 1] \
					- front_centers[front_centers.size() - 2]
			lateral = front_centers[front_centers.size() - 1] + pitch * 0.5
		else:
			# Only one front unit (no gap exists at all): the sole rear unit sits directly
			# behind it, laterally centred.
			lateral = front_centers[0] if not front_centers.is_empty() else (a + b) * 0.5
		out.append({"unit": rear[i], "center": lateral + back_offset, "files": int(rear_files[i]), "line": 1})
	return out


## Echelon (oblique order): the same lateral slice centres and per-unit file counts a plain
## line would use (EQUAL_DEPTH_SPACE -- echelon is a stagger axis, independent of the
## width/depth basis toggle, same reasoning as CHECKERBOARD reusing one basis for its rows),
## but each slice is additionally offset along the facing direction by a multiple of
## ECHELON_STEP, one step further per unit as you move toward the leading flank. mode ==
## ECHELON_RIGHT makes the right flank (the `b` end) lead -- its offsets increase left->right;
## ECHELON_LEFT mirrors it, the `a` end leading instead. The per-unit offsets are centred
## around zero (their mean is zero) so the assembly's average depth still sits on the drag
## line, the same "centred on the drag" invariant _line_slices keeps for its lateral layout --
## only the flank-to-flank stagger is new, not a net advance or withdrawal of the whole line.
func _echelon_slices(units: Array, a: Vector2, b: Vector2, mode: int) -> Array:
	var plain: Array = _line_slices(units, a, b, FormUpDist.EQUAL_DEPTH_SPACE)
	var n: int = plain.size()
	if n <= 1:
		return plain
	var face: float = _form_up_facing(a, b)
	var forward: Vector2 = Vector2.RIGHT.rotated(face)
	var lead_is_right: bool = mode == FormUpDist.ECHELON_RIGHT
	var out: Array = []
	for i in range(n):
		var lead_rank: float = float(i) if lead_is_right else float(n - 1 - i)
		var centered_rank: float = lead_rank - float(n - 1) * 0.5
		var slice: Dictionary = plain[i].duplicate()
		slice["center"] = slice["center"] + forward * ECHELON_STEP * centered_rank
		out.append(slice)
	return out


## The per-unit file (frontage) counts for a `usable`-wide span under distribution `mode`,
## left->right matching `units`. See the FormUpDist doc comment for what each of the four
## modes holds equal. Each count is clamped to [1, max_soldiers].
func _files_for_mode(units: Array, usable: float, mode: int) -> Array:
	# A lone unit just fills the drag in every mode (there's nothing to hold equal against),
	# matching the original single-unit deploy's frontage exactly.
	if units.size() == 1:
		var u0: Unit = units[0]
		return [UnitFormation.files_for_halfwidth(usable * 0.5, u0.max_soldiers,
				u0.file_pitch_wu())]
	match mode:
		FormUpDist.EQUAL_WIDTH:
			return _equal_space_width_files(units, usable)
		FormUpDist.EQUAL_WIDTH_COUNT:
			return _equal_count_width_files(units, usable)
		FormUpDist.EQUAL_DEPTH_SPACE:
			return _equal_space_depth_files(units, usable)
		_:   # FormUpDist.EQUAL_DEPTH
			return _equal_count_depth_files(units, usable)


## EQUAL_WIDTH: split the span evenly by PHYSICAL frontage -- every unit gets the same
## usable/N world-unit share, inverted to files via its own spacing (so a TIGHT unit's share
## packs more files than a LOOSE unit's identical share).
func _equal_space_width_files(units: Array, usable: float) -> Array:
	var w: float = usable / float(units.size())
	var out: Array = []
	for u in units:
		out.append(UnitFormation.files_for_halfwidth(w * 0.5, u.max_soldiers,
				u.file_pitch_wu()))
	return out


## EQUAL_WIDTH_COUNT: every unit gets the same FILE count -- the count counterpart to
## _equal_space_width_files, which instead inverts each unit's own per-unit physical share
## through its OWN spacing. Here the shared count is derived the same way (an equal usable/N
## physical share per unit, inverted via files_for_halfwidth's own round-to-nearest formula),
## but through the group's AVERAGE spacing (mirroring _equal_count_depth_files' own
## average-spacing choice) rather than any one unit's -- so for a same-spacing group the two
## bases produce IDENTICAL results (the average equals every unit's own spacing), and only
## diverge for a genuinely mixed group, where physical frontage then differs unit to unit
## (a TIGHT unit's files pack narrower than a LOOSE unit's at the same shared count).
func _equal_count_width_files(units: Array, usable: float) -> Array:
	var effective_spacing: float = _average_file_pitch(units)
	var w: float = usable / float(units.size())
	var shared_files: int = UnitFormation.files_for_halfwidth(
			w * 0.5, UNBOUNDED_FILES, effective_spacing)
	var out: Array = []
	for u in units:
		out.append(clampi(shared_files, 1, maxi(1, u.max_soldiers)))
	return out


## EQUAL_DEPTH: target a total frontage that fills the span (a grid of f files spans (f-1)
## gaps of spacing, so the units together want ~usable/spacing + N files), then share one
## RANK COUNT across the units to hit it (wider units just get more files). Uses the AVERAGE
## spacing_scale across the selected units as the shared pitch for the frontage target --
## exact for the common case (a same-formation group, where every unit's spacing_scale is
## equal and the average equals it), and a deliberate approximation for a genuinely mixed
## group (e.g. TIGHT spears + LOOSE archers): the average treats every selected unit's density
## evenly, rather than letting whichever unit happens to be first in the selection silently
## dictate the shared pitch. The shared quantity itself (the rank count) stays spacing-blind
## by design -- every unit gets the SAME COUNT of ranks regardless of its own density, so a
## LOOSE unit ends up physically deeper than a TIGHT one at that count. See
## _equal_space_depth_files for the mode that instead holds PHYSICAL depth equal.
func _equal_count_depth_files(units: Array, usable: float) -> Array:
	var effective_spacing: float = _average_file_pitch(units)
	var f_target: int = maxi(units.size(), int(round(usable / effective_spacing)) + units.size())
	var depth: int = _equal_depth_for_target(units, f_target)
	var out: Array = []
	for u in units:
		out.append(clampi(int(ceil(float(maxi(1, u.max_soldiers)) / float(depth))), 1, maxi(1, u.max_soldiers)))
	return out


## EQUAL_DEPTH_SPACE: every unit forms up to the same PHYSICAL depth (front-to-back extent),
## the space counterpart to _equal_count_depth_files. The shared quantity searched for is a
## REFERENCE rank count at the group's average spacing (matching _equal_count_depth_files'
## own average-spacing frontage target), then converted to each unit's own rank count via
## that unit's ACTUAL spacing -- so a TIGHT unit packs more ranks into the same physical depth
## than a LOOSE one, instead of both sharing the same raw rank count. For a same-spacing
## group (every unit sharing one formation mode) this produces IDENTICAL results to
## _equal_count_depth_files, since the per-unit conversion is then the identity.
func _equal_space_depth_files(units: Array, usable: float) -> Array:
	# The frontage target runs along the file axis; the shared-depth search and the
	# per-unit conversion run along the rank axis. With anisotropic pitch (cavalry)
	# the two averages genuinely differ, so each leg reads its own axis.
	var file_pitch_avg: float = _average_file_pitch(units)
	var rank_pitch_avg: float = _average_rank_pitch(units)
	var f_target: int = maxi(units.size(), int(round(usable / file_pitch_avg)) + units.size())
	var ref_depth: int = _equal_space_depth_for_target(units, f_target, rank_pitch_avg)
	var out: Array = []
	for u in units:
		var ranks_u: int = _ranks_at_reference_depth(u, ref_depth, rank_pitch_avg)
		out.append(clampi(int(ceil(float(maxi(1, u.max_soldiers)) / float(ranks_u))), 1, maxi(1, u.max_soldiers)))
	return out


## The average file pitch (left-right slot spacing, wu) across `units` -- the shared
## reference spacing the frontage-target math uses (see _equal_count_depth_files' doc
## comment for why an average rather than any one unit's own spacing).
func _average_file_pitch(units: Array) -> float:
	var pitch_sum: float = 0.0
	for u in units:
		pitch_sum += u.file_pitch_wu()
	return pitch_sum / float(units.size())


## The average rank pitch (front-back slot spacing, wu) across `units` -- the shared
## reference the EQUAL_DEPTH_SPACE physical-depth conversion uses, the depth-axis
## counterpart to _average_file_pitch.
func _average_rank_pitch(units: Array) -> float:
	var pitch_sum: float = 0.0
	for u in units:
		pitch_sum += u.rank_pitch_wu()
	return pitch_sum / float(units.size())


## `u`'s own rank count at a shared REFERENCE depth (a rank count expressed at the group's
## average spacing): converts the reference depth's physical front-to-back extent to `u`'s
## own rank count via its own spacing. Reduces to `ref_depth` itself when `u`'s spacing_scale
## equals the group average (the common same-formation-group case).
func _ranks_at_reference_depth(u: Unit, ref_depth: int, effective_spacing: float) -> int:
	var physical_depth: float = float(ref_depth - 1) * effective_spacing
	var pitch_u: float = u.rank_pitch_wu()
	return clampi(int(round(physical_depth / pitch_u)) + 1, 1, maxi(1, u.max_soldiers))


## The shallowest shared rank depth whose total files fit within `f_target` (so the deployed
## line doesn't overrun the drag). Total files shrink as depth grows, so start at the analytic
## estimate (total soldiers / f_target — where one shared rank would land) and step up the few
## times the per-unit ceil() rounding pushes the total back over. Bounded by the largest unit.
func _equal_depth_for_target(units: Array, f_target: int) -> int:
	var total_soldiers: int = 0
	var max_size: int = 1
	for u in units:
		var size: int = maxi(1, u.max_soldiers)
		total_soldiers += size
		max_size = maxi(max_size, size)
	var depth: int = clampi(total_soldiers / maxi(1, f_target), 1, max_size)
	while depth < max_size and _total_files_at_depth(units, depth) > f_target:
		depth += 1
	return depth


## Total files across `units` if every unit forms up `depth` ranks deep: ceil(size / depth) each.
func _total_files_at_depth(units: Array, depth: int) -> int:
	var total: int = 0
	for u in units:
		total += int(ceil(float(maxi(1, u.max_soldiers)) / float(depth)))
	return total


## The shallowest shared REFERENCE depth (a rank count at the group's average spacing) whose
## total files -- each unit's OWN rank count, derived by converting the reference depth's
## physical extent through that unit's own spacing (_ranks_at_reference_depth) -- fit within
## `f_target`. Mirrors _equal_depth_for_target's search shape exactly, substituting the
## spacing-aware per-unit conversion for the plain "every unit gets `depth` ranks" mapping.
func _equal_space_depth_for_target(units: Array, f_target: int, effective_spacing: float) -> int:
	var total_soldiers: int = 0
	var max_size: int = 1
	for u in units:
		var size: int = maxi(1, u.max_soldiers)
		total_soldiers += size
		max_size = maxi(max_size, size)
	var depth: int = clampi(total_soldiers / maxi(1, f_target), 1, max_size)
	while depth < max_size and _total_files_at_reference_depth(units, depth, effective_spacing) > f_target:
		depth += 1
	return depth


## Total files across `units` at a shared REFERENCE depth: each unit's own rank count via
## _ranks_at_reference_depth, then ceil(size / that unit's ranks).
func _total_files_at_reference_depth(units: Array, ref_depth: int, effective_spacing: float) -> int:
	var total: int = 0
	for u in units:
		var ranks_u: int = _ranks_at_reference_depth(u, ref_depth, effective_spacing)
		total += int(ceil(float(maxi(1, u.max_soldiers)) / float(ranks_u)))
	return total


## Deploy facing (radians) for a left-flank `a` -> right-flank `b` line: perpendicular
## to the line, oriented so `a` sits on the unit's left when it faces forward. Inverts
## the _file_axis mapping (file axis = facing rotated +90 degrees).
func _form_up_facing(a: Vector2, b: Vector2) -> float:
	return (b - a).angle() - PI * 0.5


## Every man of each selected friendly unit turns where he stands, `way` (Battle.TurnInPlace): about
## (the conversio), or a quarter-turn left or right, which swaps the unit's frontage and depth. Goes
## through the recorded order path (Battle.enqueue_turn_in_place). A unit that is not standing idle
## goes on with what it was doing (Unit._can_drill). Blocked during replay playback.
func _issue_turn_in_place(way: int) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	var uids: Array = []
	for unit in _selected:
		if is_instance_valid(unit) and _is_own_team(unit.team):
			uids.append(unit.uid)
	if uids.is_empty():
		return
	_battle.enqueue_turn_in_place(uids, way)
	Sfx.play(&"order")


## Wheel (circumductio): each selected friendly unit swings 90° about a fixed flank file (`dir`
## = -1 left / +1 right). Goes through the recorded order path (Battle.enqueue_wheel).
## Blocked during replay playback; combat-engaged units ignore it in Unit.wheel().
func _issue_wheel(dir: int) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	var uids: Array = []
	for unit in _selected:
		if is_instance_valid(unit) and _is_own_team(unit.team):
			uids.append(unit.uid)
	if uids.is_empty():
		return
	_battle.enqueue_wheel(uids, dir)
	Sfx.play(&"order")


## Countermarch (exelismos): each selected friendly unit reverses which end of its block
## faces the enemy, each file going round on itself (`variant` = Unit.CountermarchVariant).
## Goes through the recorded order path (Battle.enqueue_countermarch), the same as a wheel.
## Blocked during replay playback;
## combat-engaged or already-maneuvering units ignore it in Unit.countermarch() (_can_drill()).
func _issue_countermarch(variant: int) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	var uids: Array = []
	for unit in _selected:
		if is_instance_valid(unit) and _is_own_team(unit.team):
			uids.append(unit.uid)
	if uids.is_empty():
		return
	_battle.enqueue_countermarch(uids, variant, close_order)
	Sfx.play(&"order")


## Quarter-turn -> explicatio combo (Shift+Q / Shift+E): each selected friendly unit
## quarter-turns in place to `dir`'s side (-1 left / +1 right, as the plain Q/E drill) and,
## the moment the turn completes, doubles the frontage it now presents. Goes through the recorded
## order path (Battle.enqueue_turn_explicatio), the same as a file-double or a countermarch. Blocked
## during replay playback; combat-engaged or already-maneuvering units ignore it in
## Unit.quarter_turn_explicatio() (_can_drill()).
func _issue_turn_explicatio(dir: int) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	var uids: Array = []
	for unit in _selected:
		if is_instance_valid(unit) and _is_own_team(unit.team):
			uids.append(unit.uid)
	if uids.is_empty():
		return
	_battle.enqueue_turn_explicatio(uids, dir, close_order)
	_refresh_hud()
	Sfx.play(&"order")


## Disengage and step back: each selected friendly unit currently in melee
## breaks contact and steps back a short, fixed distance, holding facing. Routed through
## Battle so it's recorded and replays exactly, like every other order that moves the
## regiment (Battle.enqueue_disengage). Unit.disengage() itself no-ops for a unit that
## isn't actually fighting right now, so this can safely fire on a mixed selection.
func _issue_disengage() -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	var uids: Array = []
	for unit in _selected:
		if is_instance_valid(unit) and _is_own_team(unit.team):
			uids.append(unit.uid)
	if uids.is_empty():
		return
	_battle.enqueue_disengage(uids)
	Sfx.play(&"order")


## Disengage with sacrifice (rearguard delay): rearguard detachment stays engaged to delay the foe
## while the rest of the unit retreats.
func _issue_disengage_with_sacrifice() -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	var uids: Array = []
	for unit in _selected:
		if is_instance_valid(unit) and _is_own_team(unit.team):
			uids.append(unit.uid)
	if uids.is_empty():
		return
	_battle.enqueue_disengage_with_sacrifice(uids)
	Sfx.play(&"order")


## Merge the selected friendly regiments into the first-selected one. Encoded
## as an order whose target is the primary uid — which IS in `units`, so Battle
## tells it apart from a relief (whose target is a friendly outside the selection).
func _issue_merge() -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	var uids: Array = []
	for unit in _selected:
		if is_instance_valid(unit):
			uids.append(unit.uid)
	if uids.size() < 2:
		return   # need at least two regiments to merge
	_battle.enqueue_order(uids, Vector2.ZERO, uids[0])
	Sfx.play(&"order")


## Arrow-key nudge: order the selected friendly units a small fixed-distance drill
## step to `dir` (LEFT / RIGHT side-step, BACK back-step, or FORWARD forward-step),
## holding facing. Routed through Battle so it's recorded and replays exactly, like
## every other order.
func _issue_nudge(dir: int) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	var uids: Array = _selected_uids()
	if uids.is_empty():
		return
	_battle.enqueue_nudge(uids, dir)
	Sfx.play(&"order")


## Ctrl+<stance key>: write `mode` on every selected friendly unit in place, no
## move/attack needed -- unlike the plain hotkey, which only ARMS the stance for the
## next order. Routed through Battle.enqueue_stance so it's recorded and replays
## exactly (RankRelief.LEAVE: this gesture never touches the rank-relief mode).
func _issue_stance(mode: int) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	var uids: Array = _selected_uids()
	if uids.is_empty():
		return
	_battle.enqueue_stance(uids, mode, BattleRef.RankRelief.LEAVE, _armed_knockback_indefinite)
	if _hud != null:
		_hud.flash_message(str(BattleRef.ORDER_MODE_NAMES.get(mode, "")))
	Sfx.play(&"order")


## I: toggle the intra-unit rank-relief (discipline) mode on every selected friendly
## unit -- the training-driven rank-cycle/morale-recovery knob. A shared
## direct-select toggle like _toggle_formation: flips OFF if the lead unit currently
## has it ON, else ON, so a mixed selection follows the lead unit's setting. Routed
## through Battle.enqueue_stance (stance -1 = leave the order_mode alone) so the
## toggle is recorded and replays exactly.
func _toggle_rank_relief() -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	if _selected.is_empty() or not is_instance_valid(_selected[0]):
		return
	var uids: Array = _selected_uids()
	if uids.is_empty():
		return
	var turning_on: bool = not _battle.ordered_rank_relief(_selected[0])
	var toggle: int = BattleRef.RankRelief.ON if turning_on else BattleRef.RankRelief.OFF
	_battle.enqueue_stance(uids, -1, toggle)
	if _hud != null:
		_hud.flash_message("Rank relief: %s" % ("On" if turning_on else "Off"))
	Sfx.play(&"order")


## Swap the selection between the two weapons its soldiers carry: the held one and the
## sidearm (docs/soldier-loadout-design.md phase 4). The target is derived per press from
## the LEAD unit and issued to the whole selection, matching how _toggle_rank_relief and
## the formation toggles already read one unit's state to pick a direction for all of them
## -- a mixed selection follows the lead unit rather than each unit flipping its own way,
## so repeated presses keep the group in step instead of scattering it.
##
## The return leg reads spawn_weapon_type_id rather than remembering what was held: once
## the sidearm is in hand, "the other weapon" is by definition the deployed one, and a
## field that cannot drift beats a second piece of live state to keep in sync.
##
## No-ops for a selection whose lead unit carries no second weapon (sidearm_type_id 0 --
## every roster type but Infantry, Cavalry, and Spearmen today), with a message saying
## so rather than a silent nothing: an unbound-feeling key is worse than a refusal that explains itself.
func _toggle_weapon() -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	if _selected.is_empty() or not is_instance_valid(_selected[0]):
		return
	var uids: Array = _selected_uids()
	if uids.is_empty():
		return
	var lead: Unit = _selected[0]
	if LoadoutRegistry.weapon(lead.sidearm_type_id) == null:
		if _hud != null:
			_hud.flash_message("%s carries no second weapon" % lead.unit_name)
		return
	var target_id: int = lead.spawn_weapon_type_id \
			if _battle.ordered_weapon(lead) == lead.sidearm_type_id \
			else lead.sidearm_type_id
	var target: Weapon = LoadoutRegistry.weapon(target_id)
	if target == null:
		return
	_battle.enqueue_switch_weapon(uids, target_id)
	if _hud != null:
		_hud.flash_message(_weapon_switch_message(target, target_id))
	Sfx.play(&"order")


## The flash text for a switch order: what the order actually achieved, not what it was
## issued for. Unit.equip_weapon refuses an id a regiment's own soldiers do not carry, and
## that refusal is silent by design -- so a mixed selection following an Infantry lead draws
## the pilum on the Infantry and correctly leaves the Cavalry on its spatha. Reporting a
## flat success there would claim a switch for regiments that never made one.
##
## Named the same way the no-sidearm refusal above is: keyed on the outcome rather than on
## the gesture. The count is omitted when every live regiment took the weapon, so the common
## single-type selection reads exactly as before rather than carrying a "1 of 1" the player
## has no use for.
func _weapon_switch_message(target: Weapon, target_id: int) -> String:
	var drew: int = 0
	var live: int = 0
	for u in _selected:
		if not is_instance_valid(u) or u.state == UnitRef.State.DEAD:
			continue
		live += 1
		if u.can_equip_weapon(target_id):
			drew += 1
	if drew >= live:
		return "Drew: %s" % target.display_name
	return "Drew: %s (%d of %d regiments)" % [target.display_name, drew, live]


## Whether any friendly unit is currently selected. The camera reads this so the
## arrow keys nudge the selection instead of panning while a unit is selected
## (WASD always pans regardless).
func has_selection() -> bool:
	for u in _selected:
		if is_instance_valid(u) and u.state != UnitRef.State.DEAD:
			return true
	return false


## The order the T-key steps through. Kept as an explicit list (not `(mode + 1) % N`)
## so new stances can be slotted in without a magic modulus, and so an unknown current
## mode falls back cleanly to the front of the cycle. The shielded holding stances
## (Shield Wall, Testudo) and the cavalry-specialist square variant (Schiltron) are
## deliberately NOT in this cycle -- they're set from the control-bar menu or their own
## direct hotkeys, so T stays a short density-plus-square toggle rather than a seven-way
## slog. A unit in one of those stances re-enters at Normal.
const FORMATION_CYCLE: Array[int] = [
	Unit.FORMATION_NORMAL, Unit.FORMATION_TIGHT, Unit.FORMATION_LOOSE, Unit.FORMATION_SQUARE,
]


## The formation mode one step past `current` in FORMATION_CYCLE (wrapping at the
## end). An unknown current mode (find returns -1) steps to the front of the cycle.
## Static + pure so the T-cycle order is directly testable.
static func next_formation(current: int) -> int:
	var idx: int = FORMATION_CYCLE.find(current)
	return FORMATION_CYCLE[(idx + 1) % FORMATION_CYCLE.size()]


## The formation mode one step before `current` in FORMATION_CYCLE (wrapping at the
## start) -- Shift+T's reverse of next_formation, mirroring the same wrap-and-fallback
## behaviour. Static + pure so the Shift+T order is directly testable.
static func prev_formation(current: int) -> int:
	var idx: int = FORMATION_CYCLE.find(current)
	var size: int = FORMATION_CYCLE.size()
	return FORMATION_CYCLE[(idx - 1 + size) % size] if idx >= 0 else FORMATION_CYCLE[0]


## Directly set (or unset) the anti-cavalry square on all selected friendly units,
## bypassing the T-cycle so a player can react to a charge with one key. If the lead
## unit is already squared, drop back to Normal -- a toggle -- otherwise form square.
## Routed through set_formation_to, which records/replays the change and re-checks the
## PLAYBACK / empty-selection guards; the empty guard here is only to read the lead unit.
func _toggle_square() -> void:
	_toggle_formation(Unit.FORMATION_SQUARE)


## Directly set (or unset) the schiltron on all selected friendly units -- the cavalry
## specialist among the two hollow-square variants: a harder charge brace than orbis
## at a deeper offence cost. Same toggle semantics as _toggle_square.
func _toggle_schiltron() -> void:
	_toggle_formation(Unit.FORMATION_SCHILTRON)


## Directly toggle the shield wall on the selected units (a frontal holding stance).
func _toggle_shield_wall() -> void:
	_toggle_formation(Unit.FORMATION_SHIELD_WALL)


## Directly toggle the testudo on the selected units (all-around arrow cover).
func _toggle_testudo() -> void:
	_toggle_formation(Unit.FORMATION_TESTUDO)


## Shared direct-select toggle: set every selected unit to `mode`, or drop back to
## Normal if the lead unit is already in it. One key to don a stance and one to doff it,
## bypassing the T-cycle for the menu-only stances. set_formation_to records/replays and
## re-checks the guards; the empty guard here is only to read the lead unit's mode.
func _toggle_formation(mode: int) -> void:
	if _selected.is_empty() or not is_instance_valid(_selected[0]):
		return
	var target: int = Unit.FORMATION_NORMAL if _battle.ordered_formation(_selected[0]) == mode else mode
	set_formation_to(target)


## Cycle the formation of all selected friendly units through FORMATION_CYCLE
## (Normal → Tight → Loose → Square → Normal). Shift+T reverses the direction
## (reverse: true), parallel to how Shift reverses the other mode cycles below.
func _cycle_formation(reverse: bool = false) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	if _selected.is_empty() or not is_instance_valid(_selected[0]):
		return
	var last: int = _battle.ordered_formation(_selected[0])
	var next: int = prev_formation(last) if reverse else next_formation(last)
	var uids: Array = []
	for unit in _selected:
		if is_instance_valid(unit):
			uids.append(unit.uid)
	_battle.enqueue_formation(uids, next)
	_refresh_hud()
	Sfx.play(&"order")


# --- frontage resize -------------------------------------------------------

## Widen (delta > 0) or narrow (delta < 0) every selected unit's frontage by `delta`
## files. Routed through Battle so the resize is recorded and replays exactly. Each
## unit steps from its own current width, so a mixed selection keeps its proportions.
func _resize_frontage(delta: int) -> void:
	# A live grip drag owns the width until release: its grab offset was measured against
	# the frontage at the press, so a width change under it would shift the drag.
	if Replay.mode == Replay.Mode.PLAYBACK or _resizing:
		return
	var uids: Array = _selected_uids()
	if uids.is_empty():
		return
	_battle.enqueue_frontage(uids, delta)
	_refresh_hud()
	Sfx.play(&"order")


## File-doubling maneuver on every selected friendly unit: `direction` > 0 is EXPLICATIO
## (files split, doubling the frontage / halving the depth), `direction` < 0 is DUPLICATIO
## (alternate files tuck in behind, halving the frontage / doubling the depth). `anchor`
## (UnitFormation.Anchor) picks which flank stays fixed for an asymmetric explicatio --
## CENTRE (default) is the plain symmetric maneuver. Routed through Battle so it reshapes
## each unit from its own current width, is recorded, and replays exactly -- the same path
## as the [ / ] single-file resize, one whole factor instead of one file. A widen is the
## explicatio explicatio_drill, read as explicatio_side, explicatio_ground and explicatio_opening;
## a narrow that undoes an explicatio marches its men back as duplicatio_march. Blocked during
## playback, and while a grip drag owns the width (see _resize_frontage).
func _issue_file_double(direction: int, anchor: int = UnitFormation.Anchor.CENTRE) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK or _resizing:
		return
	var uids: Array = _selected_uids()
	if uids.is_empty():
		return
	_battle.enqueue_file_double(uids, direction, anchor, explicatio_drill, explicatio_side,
			explicatio_ground, duplicatio_march, explicatio_opening, close_order)
	_refresh_hud()
	Sfx.play(&"order")


## Begin a drag-resize from a flank grip: seed the live target with the unit's
## current frontage so a click without movement is a no-op. `grab_side` is the
## grabbed grip's own flank (UnitFormation.Anchor.LEFT/RIGHT); the OPPOSITE flank
## becomes the drag's anchor, so only the grabbed edge moves. `grab_pos` is where the
## press landed; the drag measures relative to it (see _resize_grab_offset). Without
## one the drag measures straight from the anchored edge.
func _begin_resize(u, grab_side: int, grab_pos: Variant = null) -> void:
	_resizing = true
	_resize_unit = u
	_resize_files = UnitFormation.frontage(u)
	_resize_anchor = -grab_side   # Anchor.LEFT/RIGHT are -1/+1, so the far flank is the negation
	_resize_grab_offset = 0.0
	if grab_pos != null:
		_resize_grab_offset = _resize_cursor_span(u, _resize_anchor, grab_pos) \
				- 2.0 * _resize_preview_half_width(u, _resize_files)
	queue_redraw()


## Signed distance along `u`'s file axis from its `anchor` flank's fixed edge to
## `world_pos`, positive toward the dragged flank.
func _resize_cursor_span(u, anchor: int, world_pos: Vector2) -> float:
	var cursor_x: float = (world_pos - u.global_position).dot(_file_axis(u))
	return (cursor_x - _resize_anchored_edge_x(u, anchor)) * -float(anchor)


## Update the live resize target as the cursor drags: measure from the ANCHORED
## flank's fixed edge to the cursor along the file axis for the new full width, less
## the grab offset, then map it to a file count (shared helper). Measuring from the
## far edge rather than the centre is what makes the drag one-sided: the anchored edge
## never moves, so the whole width change lands on the dragged flank.
func _update_resize(world_pos: Vector2) -> void:
	if not is_instance_valid(_resize_unit):
		_resizing = false
		return
	# Floored at zero when the cursor crosses behind the anchor (a line can't have
	# negative width).
	var width: float = maxf(0.0,
			_resize_cursor_span(_resize_unit, _resize_anchor, world_pos) - _resize_grab_offset)
	_resize_files = UnitFormation.files_for_halfwidth(width * 0.5, _resize_unit.max_soldiers,
			_resize_unit.file_pitch_wu())


## Commit a drag-resize on release: enqueue the delta from the unit's current
## frontage to the previewed target, sharing the recorded path with the keyboard
## resize -- but anchored on the far flank, so the change extends one-sided toward
## the dragged grip. A zero delta (no real change) issues nothing.
func _finish_resize() -> void:
	var u = _resize_unit
	var anchor: int = _resize_anchor
	_resizing = false
	_resize_unit = null
	_resize_anchor = UnitFormation.Anchor.CENTRE
	_resize_grab_offset = 0.0
	if not is_instance_valid(u) or Replay.mode == Replay.Mode.PLAYBACK:
		return
	var delta: int = _resize_files - _battle.ordered_frontage(u)
	# A grip let go where it was asks for nothing, even with an order for another width on its way.
	if delta != 0 and _resize_files != UnitFormation.frontage(u):
		_battle.enqueue_frontage([u.uid], delta, anchor)
		Sfx.play(&"order")
	_refresh_hud()


## The flank grip under `world_pos` on the selected unit, as {"unit": u, "side":
## UnitFormation.Anchor.LEFT/RIGHT} naming the grabbed grip's own flank in the
## unit's local frame -- or null when no grip is there.
func _resize_handle_at(world_pos: Vector2):
	var u = _single_selected_unit()
	if u == null:
		return null
	var hs: Array = _resize_handle_positions(u)
	for i in range(hs.size()):
		# OPTIMIZATION: Use distance_squared_to instead of distance_to to avoid expensive sqrt
		if world_pos.distance_squared_to(hs[i]) <= RESIZE_HANDLE_HIT * RESIZE_HANDLE_HIT:
			# hs[0] sits out along +file-axis -- the block's local +X flank
			# (Anchor.RIGHT); hs[1] is its mirror (Anchor.LEFT).
			var side: int = UnitFormation.Anchor.RIGHT if i == 0 else UnitFormation.Anchor.LEFT
			return {"unit": u, "side": side}
	return null


## The flank grip a left press at `world_pos` grabs, or null. A grip sits just past its
## block's flank (see _resize_handle_positions), so beside a neighbouring unit drawn up
## close it can lie over that unit's pick box. A press on another own unit's body itself
## -- its formation block or one of its men, without the click padding a pick adds
## around them -- or on its standard is a click on that unit: otherwise the selected
## block's grip swallowed the click, that unit was never selected, and the next order
## went to the block that still was. A press on the grip in the padded margin outside
## any such body still grabs it, so a unit drawn up close beside another keeps a usable
## grip. The grip's own block under the cursor does not stop the grab.
func _grip_for_press(world_pos: Vector2):
	var grip: Variant = _resize_handle_at(world_pos)
	if grip == null:
		return null
	var body = _unit_at(world_pos, TEAM_ANY_OWN, false, 0.0)
	if body != null and body != (grip as Dictionary)["unit"]:
		return null
	return grip


## Local-X (file-axis) coordinate of a flank's edge at the unit's CURRENT committed
## shape: its standing anchor offset plus the signed half-width. This is the edge an
## anchored drag holds fixed -- the dragged width and the preview line both measure
## from it. Pure, so the drag-start "no jump" invariant is directly testable.
func _resize_anchored_edge_x(u, anchor: int) -> float:
	return u.unmirrored_anchor_offset() \
			+ float(anchor) * _resize_preview_half_width(u, UnitFormation.frontage(u))


## The sole live selected unit, or null when the selection isn't exactly one (or a
## replay is playing) -- the precondition for showing and grabbing resize grips.
func _single_selected_unit():
	if Replay.mode == Replay.Mode.PLAYBACK or _selected.size() != 1:
		return null
	var u = _selected[0]
	if not is_instance_valid(u) or u.state == UnitRef.State.DEAD:
		return null
	return u


## World positions of a unit's two flank resize grips: out along its file axis, just
## past the block's flank, on each side -- of the block's actual footprint centre,
## which a standing anchor offset shifts off the regiment point.
func _resize_handle_positions(u) -> Array:
	var right: Vector2 = _file_axis(u)
	var block_centre: Vector2 = u.global_position + u.block_centre_offset()
	var reach: float = _grip_reach(u)
	return [block_centre + right * reach, block_centre - right * reach]


## How far each grip sits from the block's footprint centre along the file axis: the
## live slot grid's reach that way (the half-width and half-depth UnitFormation lays its
## slots out on, turned by the grid's rotation, so a quarter-folded block still reads its
## true width) plus a soldier's body radius and RESIZE_HANDLE_GAP. The block's isotropic
## extent used to stand in for this, which put a deep block's grips hundreds of wu past
## its flanks, out over open ground or the next unit. A unit cut below one full rank
## stands only as wide as the men it has left, so the width counts those, not its
## nominal frontage.
func _grip_reach(u) -> float:
	var files: int = maxi(1, u.formation_files(u.soldiers))
	var ranks: int = UnitFormation.ranks_for(u.soldiers, files)
	var standing_files: int = maxi(1, mini(files, u.soldiers))
	var depth_pitch: float = u.file_pitch_wu() if u.in_square() else u.rank_pitch_wu()
	var half := Vector2(float(standing_files - 1) * 0.5 * u.file_pitch_wu(),
			float(maxi(0, ranks - 1)) * 0.5 * depth_pitch)
	return FormationTier.support_reach(half, u.soldier_block_world_angle(), _file_axis(u)) \
			+ u.soldier_body_radius() + RESIZE_HANDLE_GAP


## Unit vector along a regiment's file (width) axis in world space: its facing turned
## 90 degrees, matching UnitFormation.slots' local-X spread (local forward is -Y).
func _file_axis(u) -> Vector2:
	return Vector2.RIGHT.rotated(u.facing.angle() + PI * 0.5)


## Stable uids of the live (alive) units in the current selection.
func _selected_uids() -> Array:
	var uids: Array = []
	for unit in _selected:
		if is_instance_valid(unit) and unit.state != UnitRef.State.DEAD:
			uids.append(unit.uid)
	return uids


# --- helpers ---------------------------------------------------------------

## Whether Battle.all_teams_control is active. Reads _battle's property dynamically
## (Object.get, which returns null rather than erroring on a missing property) rather than
## `_battle.all_teams_control` directly -- some unit tests parent a bare SelectionManager
## under a stub/test node that isn't a real Battle, and a direct property access would throw
## on those. (`== true` rather than a `bool(...)` cast: GDScript's bool constructor has no
## overload for the `null` Object.get can return, so casting a missing property would itself
## error -- a plain equality check treats null as simply "not true".)
func _all_teams_control_active() -> bool:
	return _battle != null and _battle.get("all_teams_control") == true


## Whether `team` is one the player may directly select/command: normally only team 0
## (the player's own army); every team when Battle.all_teams_control is active (the
## debug/testing mode that hands the player both sides -- see AllTeamsControl.gd).
func _is_own_team(team: int) -> bool:
	return team == 0 or _all_teams_control_active()


## Which team counts as "the enemy" for right-click order-target resolution (attack vs.
## relief/move), relative to the current selection. Outside all-teams control this is
## always team 1, since the player only ever controls team 0. Under all-teams control it's
## whichever team the selection does NOT belong to, so a selected team-1 unit's right-click
## targets team-0 units and vice versa -- the game only ever has two teams (0 and 1), so
## "not this unit's team" is unambiguous. Falls back to team 1 with nothing selected (no
## order can be issued anyway).
func _enemy_team() -> int:
	if not _all_teams_control_active():
		return 1
	for unit in _selected:
		if is_instance_valid(unit):
			return 1 - unit.team
	return 1


## The complementary "friendly" team for order-target resolution -- see _enemy_team().
func _friend_team() -> int:
	return 1 - _enemy_team()


# Node groups to scan for _unit_at's `include_routers` argument. A routing unit has left
# "units" for "routers" (Unit._rout()); scanning both is what lets an attack-order click
# resolve a fleeing enemy, matching COMBAT_GROUPS' role in the demo state-dump path.
const _ATTACKABLE_GROUPS := ["units", "routers"]


func _unit_at(world_pos: Vector2, team: int, include_routers: bool = false,
		body_pad: float = BODY_PICK_PAD) -> UnitRef:
	# `body_pad` is the click margin around each unit's men and block; 0.0 asks only
	# what is actually under the cursor (the flag fallback keeps its own padding).
	# Nearest unit on `team` under the cursor (callers pass whichever team they want — the
	# player's own for selection, the enemy's for attack orders — or TEAM_ANY_OWN for "any
	# team the player currently controls", used by plain click/box selection). `include_routers`
	# also scans routing units (see _ATTACKABLE_GROUPS) -- set by callers resolving an ATTACK
	# click on the enemy team, since routing units are valid combat targets but a plain
	# "units"-only scan can't resolve a click on one at all.
	var best = null
	var best_d_sq: float = INF
	# Fallback: the unit whose raised standard (flag + pole) is under the cursor, so the
	# flag is clickable just like the body. A body hit always wins; the standard only
	# resolves the click when no block is under the cursor. Nearest flag breaks ties.
	var flag_best = null
	var flag_best_d_sq: float = INF
	var groups: Array = _ATTACKABLE_GROUPS if include_routers else ["units"]
	for group in groups:
		for node in get_tree().get_nodes_in_group(group):
			var unit = node as UnitRef
			# A unit that died this frame is still valid and in the group until
			# queue_free() prunes it; skip it so a click on its last position can't
			# select/target a dead node — matching box-select, type-select and the
			# control-group recall guards. (A dead unit also draws no flag.)
			if unit == null or unit.state == UnitRef.State.DEAD:
				continue
			# An unseen enemy hidden by fog cannot be clicked or targeted.
			if not unit.visible:
				continue
			if team == TEAM_ANY_OWN:
				if not _is_own_team(unit.team):
					continue
			elif unit.team != team:
				continue
			var d_sq: float = unit.pick_distance_squared(world_pos, body_pad)
			if d_sq >= 0.0 and d_sq < best_d_sq:
				best_d_sq = d_sq
				best = unit
			var fd_sq: float = _flag_pick_distance_squared(unit, world_pos)
			if fd_sq >= 0.0 and fd_sq < flag_best_d_sq:
				flag_best_d_sq = fd_sq
				flag_best = unit
	return best if best != null else flag_best


## Squared distance from `world_pos` to the centre of `u`'s raised standard when the cursor falls
## within its (padded) bounds, else -1.0 for "not on the flag". Used as the flag-click
## fallback in `_unit_at`; the standard's geometry comes from UnitSprites so the hit region
## tracks what's drawn. The standard is drawn in an unrotated screen frame about the unit
## centre, so the cursor maps in by a plain translation (no facing rotation).
func _flag_pick_distance_squared(u, world_pos: Vector2) -> float:
	var local: Vector2 = world_pos - u.global_position
	var box: Rect2 = UnitSprites.standard_bounds(u.render_block_extent(),
			u.block_centre_offset()).grow(FLAG_HIT_PAD)
	if box.has_point(local):
		# grow() preserves the centre, so this tiebreak distance is independent of FLAG_HIT_PAD.
		# OPTIMIZATION: Use distance_squared_to instead of distance_to to avoid expensive sqrt
		return local.distance_squared_to(box.get_center())
	return -1.0


func _select(u) -> void:
	u.selected = true
	u.queue_redraw()
	_selected.append(u)


func _clear_selection() -> void:
	for u in _selected:
		if is_instance_valid(u):
			u.selected = false
			u.queue_redraw()
	_selected.clear()


func _refresh_hud() -> void:
	if _hud == null:
		return
	# Drop any unit that died or broke: a routed unit obeys nobody (Unit._rout takes its mark away), and
	# one that rallies has to be selected again, so what is marked and what takes orders are the same.
	var live: Array = []
	for u in _selected:
		if is_instance_valid(u) and u.state != UnitRef.State.DEAD and u.state != UnitRef.State.ROUTING:
			live.append(u)
	_selected = live
	if _selected.is_empty():
		_hud.clear_unit()
	else:
		_hud.show_unit(_selected[0], _selected.size())


func _process(_delta: float) -> void:
	# Keep the panel current as the shown unit takes casualties.
	_refresh_hud()
	# Order overlays render while Space is held (see _draw_orders) or, in a demo
	# recording, continuously — so redraw to track marching units, plus one extra
	# frame after it turns off to wipe the last frame's lines. Selection alone
	# draws nothing here.
	var showing_orders := Input.is_key_pressed(KEY_SPACE) or _demo_orders_active()
	if showing_orders or _was_showing_orders:
		queue_redraw()
	_was_showing_orders = showing_orders
	_track_grip_motion()
	if _cursor_sprite.visible:
		_cursor_sprite.position = get_viewport().get_mouse_position()


## Redraw when the selected unit slides out from under its resize grips. The grips are
## drawn by this node but anchored to the unit's live transform, and a unit keeps moving
## with no further input (marching an order, body-coupling drift, a reform, casualties
## shrinking the block) — so watch the inputs the grip geometry reads and redraw whenever
## any of them changed since the last request. Idle units change nothing, so this stays
## a cheap comparison outside the frames where something actually moved.
## Returns whether a redraw was requested, so the motion test can assert on it directly.
func _track_grip_motion() -> bool:
	var now := _current_grip_state()
	if now == _grip_state:
		return false
	_grip_state = now
	queue_redraw()
	return true


## The grip geometry's current inputs: everything _resize_handle_positions reads
## (position, facing, the grips' reach -- which moves with the frontage, the headcount,
## the pitches and a fold -- and the block's centre offset, which moves when an anchored
## drag commits or a standing offset swings with the heading), or empty when no grips
## are showing.
func _current_grip_state() -> Array:
	var u = _single_selected_unit()
	if u == null:
		return []
	return [u.global_position, u.facing, _grip_reach(u), u.block_centre_offset()]


# --- control groups --------------------------------------------------------

## Ctrl+<0-9> binds the current selection to that group; <0-9> alone recalls it.
## Returns true if the key was a control-group digit (handled), false otherwise.
func _handle_group_key(event: InputEventKey) -> bool:
	var n: int = _digit_for_keycode(event.keycode)
	if n < 0:
		return false
	if event.ctrl_pressed:
		_bind_group(n)
	else:
		_recall_group(n)
	return true


## Map the number-row keycodes KEY_0..KEY_9 to 0..9; -1 for anything else.
func _digit_for_keycode(keycode: Key) -> int:
	if keycode >= KEY_0 and keycode <= KEY_9:
		return keycode - KEY_0
	return -1


## Bind the current selection to a control group. If the alive selection is exactly the
## union of one or more OTHER already-bound groups' current members (see
## _group_union_match()), records `n` as a COMPOSITE (nested) group over those children
## instead of a flat snapshot -- so recalling `n` later live-resolves to whatever its
## children currently hold, rather than freezing today's membership. Any other selection
## (a partial overlap with a bound group, extra units, or no match at all) falls back to
## the ordinary flat snapshot bind, unchanged from before composite groups existed.
func _bind_group(n: int) -> void:
	var members: Array = []
	for u in _selected:
		if is_instance_valid(u) and u.state != UnitRef.State.DEAD:
			members.append(u)
	var children: Array = _group_union_match(n, members)
	if not children.is_empty():
		_group_children[n] = children
		_groups.erase(n)   # a stale flat snapshot for n would never be read again
		return
	_group_children.erase(n)   # a re-bind as a flat group overrides any old composite
	_groups[n] = members


## Whether `selection` (already alive-filtered, the pending bind for group `n`) is exactly
## the union of the CURRENT live members of some subset of already-bound groups OTHER than
## `n` -- the "clean union, no partial overlap" precondition _bind_group() uses to decide
## whether to record `n` as a composite group. A group only counts as a candidate child
## when ALL of its current members are in `selection`; a group with only SOME of its
## members selected is a partial overlap, so it's excluded here, which in turn leaves its
## overlapping members uncovered by the final check below -- this is what makes a partial
## overlap fall through to an ordinary flat bind rather than a silent error. Returns the
## matched group numbers (ascending), or `[]` when no clean decomposition exists --
## including when `selection` is empty or matches no bound group at all.
func _group_union_match(n: int, selection: Array) -> Array:
	if selection.is_empty():
		return []
	var children: Array = []
	var covered: Dictionary = {}
	for g in range(10):
		if g == n or not has_group(g):
			continue
		var members: Array = group_members(g)
		if members.is_empty():
			continue
		var fully_contained := true
		for u in members:
			if not selection.has(u):
				fully_contained = false
				break
		if not fully_contained:
			continue
		children.append(g)
		for u in members:
			covered[u] = true
	if children.is_empty():
		return []
	for u in selection:
		if not covered.has(u):
			return []
	return children


## Replace the selection with a control group's still-alive members.
func _recall_group(n: int) -> void:
	if not has_group(n):
		return
	_clear_selection()
	for u in group_members(n):
		_select(u)
	if not _selected.is_empty():
		Sfx.play(&"select")   # parity with click / box / type-select feedback
	_refresh_hud()


## The live (not dead, still valid) members of control group `n`, or `[]` if unbound (or
## if every bound member -- direct or, for a composite, transitive -- has since died).
## Shared with _recall_group() above, which used to duplicate this same live-filtering
## loop. Delegates to _group_members_visited() for the composite-recursion cycle guard.
func group_members(n: int) -> Array:
	return _group_members_visited(n, {})


## group_members()'s recursive worker. `visited` tracks the group numbers already expanded
## earlier in the current call chain, so a composite group that (directly or transitively)
## names itself as one of its own children resolves that branch to `[]` instead of
## recursing forever. _bind_group() only ever records a composite from OTHER groups' state
## at bind time (never `n` itself), but two groups can still end up mutually composite if
## each is (re)bound as a composite of the other in turn -- in that case every affected
## group's members resolve to `[]` rather than looping or erroring.
func _group_members_visited(n: int, visited: Dictionary) -> Array:
	var out: Array = []
	if _group_children.has(n):
		if visited.has(n):
			return out
		var next_visited: Dictionary = visited.duplicate()
		next_visited[n] = true
		var seen: Dictionary = {}
		for child in _group_children[n]:
			for u in _group_members_visited(child, next_visited):
				if not seen.has(u):
					seen[u] = true
					out.append(u)
		return out
	if not _groups.has(n):
		return out
	for u in _groups[n]:
		if is_instance_valid(u) and u.state != UnitRef.State.DEAD:
			out.append(u)
	return out


## Whether control group `n` has ever been bound (Ctrl+0-9) -- either as a flat snapshot or
## as a composite (nested) group over other groups, see _bind_group() -- distinct from
## group_members(n) returning `[]`, which is ambiguous between "never bound" and "bound,
## but every member (or, for a composite, every child) has since died/emptied out." A
## caller that wants to distinguish those two cases (e.g. falling back to "no group
## selected" behavior only for the former) checks this first.
func has_group(n: int) -> bool:
	return _groups.has(n) or (_group_children.has(n) and not _group_children[n].is_empty())


# --- battle AI player delegation (phase 4, docs/battle-ai-design.md) -------

## Ctrl+Shift+<0-9>: delegate the current selection to AI subcommander group `group_id`, or
## revoke (take manual control back) if every selected friendly unit is already delegated to
## that exact group -- the same toggle-back-on-the-same-key convention _toggle_square/
## _toggle_shield_wall/_toggle_testudo already use for a direct-select stance. Routed through
## Battle.enqueue_delegation so the toggle is recorded and replays exactly; the resulting AI
## orders themselves are re-derived (never recorded), like every other AI decision.
func _toggle_delegation(group_id: int) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	var uids: Array = _selected_uids()
	if uids.is_empty():
		return
	var all_already_this_group := true
	for u in _selected:
		if is_instance_valid(u) and u.state != UnitRef.State.DEAD and u.player_group_id != group_id:
			all_already_this_group = false
			break
	var target_group: int = Unit.UNDELEGATED if all_already_this_group else group_id
	_battle.enqueue_delegation(uids, target_group)
	if _hud != null:
		_hud.flash_message("Delegation revoked" if target_group == Unit.UNDELEGATED \
				else "Delegated to subcommander group %d" % group_id)
	Sfx.play(&"order")


## Alt+O, and the info panel's button: tell the officer of the selected units the next of his tasks (OfficersTask).
## Units nobody leads yet are handed to an officer of their own first, and told to hold their ground.
func step_officers_task() -> void:
	var ours: Array = _selected.filter(func(u) -> bool: return is_instance_valid(u) and u.state != UnitRef.State.DEAD)
	if ours.is_empty() or Replay.mode == Replay.Mode.PLAYBACK:
		return
	var led: bool = ours.all(func(u) -> bool: return u.is_delegated() and u.player_group_id != OwnGeneral.GROUP)
	var task: int = (ours[0].officers_task + 1) % OfficersTask.Task.size() if led else OfficersTask.Task.HOLD_GROUND
	var groups: Dictionary = {}
	for u in ours:
		groups.get_or_add(u.player_group_id if led else _battle.officer_to_spare(), []).append(u.uid)
	for group: int in groups:
		_battle.enqueue_delegation(groups[group], group, task)
	if _hud != null:
		_hud.show_officers_task(ours[0])
		_hud.flash_message(OfficersTask.SAID[task])
	Sfx.play(&"order")


## Ctrl+Shift+G: hand the selected units, or the whole army when none is selected, to the player's own general
## (OwnGeneral). Once he leads them all, the same key takes them back.
func _hand_to_general() -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	var units: Array = (_selected if has_selection() else get_tree().get_nodes_in_group("units").filter(
			func(u: Unit) -> bool: return u.team == 0)).filter(
			func(u) -> bool: return is_instance_valid(u) and u.state != UnitRef.State.DEAD)
	if units.is_empty():
		return
	var back: bool = OwnGeneral.led(units).size() == units.size()
	if _hud != null:   # first, so that his answer about units he keeps (YourCommand) is what stays
		_hud.flash_message("You take command" if back else "Your general takes command")
	_battle.enqueue_delegation(units.map(func(u: Unit) -> int: return u.uid),
			Unit.UNDELEGATED if back else OwnGeneral.GROUP)
	Sfx.play(&"order")


# --- order modes -----------------------------------------------------

## Set all selected units to a specific formation mode (called from the control bar).
func set_formation_to(mode: int) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	var uids: Array = []
	for unit in _selected:
		if is_instance_valid(unit):
			uids.append(unit.uid)
	if uids.is_empty():
		return
	_battle.enqueue_formation(uids, mode)
	_refresh_hud()
	Sfx.play(&"order")


## Arm a specific order-mode stance (called from the control bar). The control bar has no
## Shift-modifier gesture, so KNOCKBACK_FOCUS always arms its default "just clear the line"
## push-distance variant from here; Shift+hotkey is the only way to arm "indefinite".
func arm_order_mode(mode: int) -> void:
	_armed_knockback_indefinite = false
	_set_armed_mode(mode)


## Return the currently armed order mode (used by HUD to sync the ctrl bar on selection).
func get_armed_mode() -> int:
	return _armed_mode


## Return the current group-attack mode (used by HUD to sync the ctrl bar on selection).
func get_group_attack_mode() -> int:
	return _group_attack_mode


## Cycle the group-attack distribution mode (called from the control bar).
func toggle_group_attack_mode() -> void:
	_cycle_group_attack_mode()


# --- per-unit settings (walk_advance / reform_before_move / file_major_reform_mode) ------

## Set walk_advance on every currently selected friendly unit (called from the info panel
## checkbox). Routed through Battle.enqueue_unit_settings so the toggle itself -- not just
## its downstream effect -- is recorded and replays exactly, the same way _issue_stance's
## rank-relief toggle already is.
func set_selected_walk_advance(value: bool) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	var uids: Array = _selected_uids()
	if uids.is_empty():
		return
	var toggle: int = BattleRef.UnitSettingToggle.ON if value else BattleRef.UnitSettingToggle.OFF
	_battle.enqueue_unit_settings(uids, toggle, BattleRef.UnitSettingToggle.LEAVE)
	Sfx.play(&"order")


## Set whether every selected unit presses in among friends who fight across its way, or waits behind them
## (the info panel's checkbox and Alt+I). See set_selected_walk_advance.
func set_selected_press_in(value: bool) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	var uids: Array = _selected_uids()
	if uids.is_empty():
		return
	var leave: int = BattleRef.UnitSettingToggle.LEAVE
	_battle.enqueue_unit_settings(uids, leave, leave, BattleRef.REFORM_MODE_TOGGLE_LEAVE,
			BattleRef.LINE_INDEX_UNCHANGED,
			BattleRef.UnitSettingToggle.ON if value else BattleRef.UnitSettingToggle.OFF)
	Sfx.play(&"order")


## Cancel the order at `index` on the unit whose queue the info panel is actually showing.
##
## Deliberately NOT every selected unit, unlike its siblings in this file. `index` is a row
## position in the order tree the HUD rendered, and that tree is built from a single unit --
## `_hud.show_unit(_selected[0], ...)`. Two selected units generally have differently-shaped
## queues, so the same index means a different order in each; applying it across the selection
## would cancel orders the player never saw. The cancel button is per-row, so its scope is the
## row's own unit.
func cancel_selected_order_at(index: int) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	var shown: Unit = _selected[0] if not _selected.is_empty() else null
	if shown == null or not is_instance_valid(shown):
		return
	if _battle != null and _battle.has_method("enqueue_cancel_order"):
		_battle.enqueue_cancel_order([shown.uid], index)
	else:
		shown.cancel_order_at(index)



## Set reform_before_move on every currently selected friendly unit (called from the info
## panel checkbox and the control bar's Reform quick-toggle). See set_selected_walk_advance.
func set_selected_reform_before_move(value: bool) -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	var uids: Array = _selected_uids()
	if uids.is_empty():
		return
	var toggle: int = BattleRef.UnitSettingToggle.ON if value else BattleRef.UnitSettingToggle.OFF
	_battle.enqueue_unit_settings(uids, BattleRef.UnitSettingToggle.LEAVE, toggle)
	Sfx.play(&"order")


## The order the info panel's file-major-reform button cycles through on each click
## (File-major -> Row-major -> Auto -> File-major). Kept as an explicit list, like
## FORMATION_CYCLE above, so an unrecognized current mode falls back cleanly to the front.
const REFORM_MODE_CYCLE: Array[int] = [
	Unit.ReformMode.FILE_MAJOR, Unit.ReformMode.ROW_MAJOR, Unit.ReformMode.AUTO,
]


## The reform mode one step past `current` in REFORM_MODE_CYCLE (wrapping at the end).
## Static + pure so the cycle order is directly testable, mirroring next_formation above.
static func next_reform_mode(current: int) -> int:
	var idx: int = REFORM_MODE_CYCLE.find(current)
	return REFORM_MODE_CYCLE[(idx + 1) % REFORM_MODE_CYCLE.size()]


## Cycle file_major_reform_mode (File-major -> Row-major -> Auto -> File-major) on every
## currently selected friendly unit -- called from the info panel's cycle button. A 3-value
## mode doesn't fit the ON/OFF checkbox shape set_selected_walk_advance/
## set_selected_reform_before_move use (see set_selected_walk_advance), so this instead reads
## the LEAD selected unit's own current mode and issues the NEXT one in REFORM_MODE_CYCLE for
## the whole selection, mirroring _cycle_formation's lead-unit-drives-the-step shape. Routed
## through Battle.enqueue_unit_settings so the cycle step itself -- not just its downstream
## effect -- rides the replay stream, like the other per-unit settings above.
func cycle_selected_file_major_reform_mode() -> void:
	if Replay.mode == Replay.Mode.PLAYBACK:
		return
	if _selected.is_empty() or not is_instance_valid(_selected[0]):
		return
	var uids: Array = _selected_uids()
	if uids.is_empty():
		return
	var next: int = next_reform_mode(_selected[0].file_major_reform_mode)
	_battle.enqueue_unit_settings(uids, BattleRef.UnitSettingToggle.LEAVE,
			BattleRef.UnitSettingToggle.LEAVE, next)
	Sfx.play(&"order")


func _exit_tree() -> void:
	# Hide the sprite and restore the OS cursor so armed mode doesn't leak
	# across scenes (e.g. after reload_current_scene).
	_cursor_sprite.visible = false
	DisplayServer.mouse_set_mode(DisplayServer.MOUSE_MODE_VISIBLE)
	# Settings is a persistent autoload; drop our connection so it doesn't outlive this node.
	if Settings.changed.is_connected(_on_settings_changed):
		Settings.changed.disconnect(_on_settings_changed)


## Order-mode hotkeys: keyed on the PHYSICAL keycode (layout-independent, like
## the camera/pause keys) and now read from the Settings autoload so they're
## rebindable. Esc -> NORMAL ("clear stance") stays fixed. -1 = not a mode key.
func _order_mode_for_keycode(physical_keycode: Key) -> int:
	if physical_keycode == KEY_ESCAPE:
		return BattleRef.OrderMode.NORMAL
	var slug := Settings.slug_for_keycode(physical_keycode)
	if slug == "":
		return -1
	for entry in BattleRef.ORDER_MODE_HOTKEYS:
		if entry["slug"] == slug:
			return entry["mode"]
	return -1


func _set_armed_mode(mode: int) -> void:
	if mode == BattleRef.OrderMode.NORMAL:
		_armed_reinforce = BattleRef.ReinforceAxis.NONE   # Esc clears the insertion arm too
		_armed_on_signal = false
	if mode == _armed_mode:
		return
	_armed_mode = mode
	_update_order_cursor()
	if _hud != null:
		var label: String = "" if mode == BattleRef.OrderMode.NORMAL \
				else str(BattleRef.ORDER_MODE_NAMES.get(mode, ""))
		_hud.set_order_mode(label, mode)


## Reflect the armed mode in the mouse cursor: a coloured disc (in-scene Sprite2D)
## per smart mode, or the system arrow for NORMAL. Bypasses Input.set_custom_mouse_cursor
## to avoid the macOS imgrep null-conversion crash.
func _update_order_cursor() -> void:
	if _armed_mode == BattleRef.OrderMode.NORMAL:
		_cursor_sprite.visible = false
		DisplayServer.mouse_set_mode(DisplayServer.MOUSE_MODE_VISIBLE)
		return
	if not _cursor_textures.has(_armed_mode):
		_cursor_textures[_armed_mode] = _order_cursor_texture(_order_mode_color(_armed_mode))
	_cursor_sprite.texture = _cursor_textures[_armed_mode]
	_cursor_sprite.visible = true
	DisplayServer.mouse_set_mode(DisplayServer.MOUSE_MODE_HIDDEN)


func _order_mode_color(mode: int) -> Color:
	match mode:
		BattleRef.OrderMode.HOLD: return Color(0.45, 0.6, 1.0)
		BattleRef.OrderMode.ATTACK_FLANK: return Color(1.0, 0.65, 0.2)
		BattleRef.OrderMode.ATTACK_REAR: return Color(1.0, 0.3, 0.25)
		BattleRef.OrderMode.SKIRMISH: return Color(1.0, 0.9, 0.3)
		BattleRef.OrderMode.SUPPORT: return Color(0.4, 0.95, 0.7)
		BattleRef.OrderMode.CYCLE_CHARGE: return Color(0.85, 0.4, 1.0)
		BattleRef.OrderMode.PIN_DOWN: return Color(0.55, 0.45, 0.3)
		BattleRef.OrderMode.ROLL_THE_LINE: return Color(0.61, 0.9, 0.32)
		BattleRef.OrderMode.WEDGE_CHARGE: return Color(0.32, 0.9, 0.36)
		BattleRef.OrderMode.SWEEP_ROUTERS: return Color(0.32, 0.82, 0.9)
		BattleRef.OrderMode.CHASE: return Color(0.55, 0.43, 0.95)
		BattleRef.OrderMode.ALL_OUT_ATTACK: return Color(1.0, 0.25, 0.69)
		BattleRef.OrderMode.KNOCKBACK_FOCUS: return Color(0.95, 0.75, 0.1)
		BattleRef.OrderMode.GIVE_GROUND: return Color(0.65, 0.65, 0.7)
		BattleRef.OrderMode.PUSH: return Color(0.9, 0.45, 0.2)
		BattleRef.OrderMode.MULTIPLE_ENGAGE: return Color(0.75, 0.2, 0.85)
		BattleRef.OrderMode.MARCH_TO_CONTACT: return Color(0.5, 0.75, 0.45)
		BattleRef.OrderMode.BRACE: return Color(0.75, 0.55, 0.25)
		BattleRef.OrderMode.FLANKING_MANEUVER: return Color(0.85, 0.55, 0.15)
		_: return Color.WHITE


## A filled disc in `color` with a white rim, centre-hotspot, for the cursor.
func _order_cursor_texture(color: Color) -> ImageTexture:
	var img := Image.create(CURSOR_SIZE, CURSOR_SIZE, false, Image.FORMAT_RGBA8)
	var c := Vector2(CURSOR_SIZE / 2.0, CURSOR_SIZE / 2.0)
	var r: float = CURSOR_SIZE / 2.0 - 1.0
	var r_sq: float = r * r
	var r_inner: float = r - 3.0
	var r_inner_sq: float = r_inner * r_inner
	for y in CURSOR_SIZE:
		for x in CURSOR_SIZE:
			# OPTIMIZATION: Use distance_squared_to instead of distance_to to avoid expensive sqrt in inner loop
			var d_sq: float = Vector2(x + 0.5, y + 0.5).distance_squared_to(c)
			if d_sq <= r_inner_sq:
				img.set_pixel(x, y, color)
			elif d_sq <= r_sq:
				img.set_pixel(x, y, Color.WHITE)   # rim for contrast on any background
	return ImageTexture.create_from_image(img)


func _draw() -> void:
	_draw_orders()
	# During a demo replay with a recorded pointer track, redraw the player's mouse:
	# the units they had selected, the drag-box, click pulses and the cursor with its stance.
	var showing_pointer: bool = _demo_orders_active() and Replay.has_pointer_track()
	_highlight_replay_selection(Replay.pointer_for_tick(_battle.current_tick()).get("sel", [])
			if showing_pointer else [])
	if showing_pointer:
		_draw_demo_pointer()
	_draw_resize_handles()
	_draw_form_up_preview()
	if not _dragging:
		return
	var rect := Rect2(_drag_start, _drag_cur - _drag_start).abs()
	draw_rect(rect, Color(0.4, 0.9, 0.4, 0.15))
	draw_rect(rect, Color(0.5, 1.0, 0.5, 0.9), false, 1.5)


## While a form-up right-drag is open, preview the deploy: one flank line per unit (each a
## forward-facing arrow over its slice) with the slice's file count. Reads the same slice
## split and ordering the release commits — including Shift (selection vs field order) — so
## the preview matches where the units land. Each slice line is frontage-clamped, so it can't
## extend past where the unit actually deploys when its slice is wider than max_soldiers allows.
func _draw_form_up_preview() -> void:
	if not _rmb_dragging:
		return
	var end_pos: Vector2 = _cursor_world()
	if not _can_form_up(_rmb_start, end_pos):
		return
	var units: Array = _order_units_for_line(_live_selected_units(), _rmb_start, end_pos, _rmb_shift)
	if units.is_empty():
		return
	var face: float = _form_up_facing(_rmb_start, end_pos)
	var font := ThemeDB.fallback_font
	var tray_grid: bool = _should_use_tray_grid_layout(units)
	for slice in _deploy_slices(units, _rmb_start, end_pos, _form_up_dist):
		_draw_form_up_line(slice["center"], face, slice["files"], FORM_UP_COLOR,
				slice["unit"].file_pitch_wu())
		# Centre the file-count label over the slice (width -1 ignores CENTER alignment, so
		# offset by half the text width, as the keystroke overlay does).
		var label: String = UnitFormation.files_label(slice["files"])
		var tw: float = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		draw_string(font, slice["center"] + Vector2(-tw * 0.5, -10.0), label,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 13, FORM_UP_COLOR)
	# Name the active distribution mode by the cursor for a multi-unit deploy, so it's clear
	# which split is in effect and that the cycle key (Y) changed it. One unit fills the line
	# whatever the mode, so the label would just be noise there. Tray-grid deploy names itself
	# instead of the unused FormUpDist, since Y does not change that layout.
	if units.size() > 1:
		var mode_label: String = "Tray formation" if tray_grid else str(
				FORM_UP_DIST_NAMES.get(_form_up_dist, ""))
		draw_string(font, end_pos + Vector2(10.0, 14.0), mode_label,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 12, FORM_UP_COLOR)


## Flank resize grips on a singly-selected unit, plus -- while a grip is held -- a
## preview line across the target width with its file count.
func _draw_resize_handles() -> void:
	var u = _single_selected_unit()
	if u == null:
		return
	for hp in _resize_handle_positions(u):
		var box := Rect2(hp - Vector2.ONE * RESIZE_HANDLE_SIZE, Vector2.ONE * RESIZE_HANDLE_SIZE * 2.0)
		draw_rect(box, RESIZE_HANDLE_COLOR)
		draw_rect(box, Color.BLACK, false, 1.0)   # rim for contrast on any background
	if _resizing and is_instance_valid(_resize_unit):
		_draw_resize_preview(_resize_unit)


## Half-width (world units) of a resize preview line for `files` files on `u`'s own
## grid pitch -- `u.file_pitch_wu()`-aware, matching UnitFormation.files_for_halfwidth's
## inverse mapping (and UnitFormation.slots' actual layout) so a LOOSE unit's preview
## line spans its real formed-up width instead of the plain NORMAL-order spacing. Pure,
## so the drag-start "no jump" invariant (the line spans the committed frontage when
## `files` hasn't changed yet) is directly testable.
func _resize_preview_half_width(u, files: int) -> float:
	return float(files - 1) * 0.5 * u.file_pitch_wu()


## Preview the dragged frontage: a line spanning the target width and the file count
## as text, so the player sees the new line before releasing. The line grows ONE-SIDED
## from the anchored flank's fixed edge -- matching what the commit does -- so the
## player sees exactly which flank will move; the file-count label rides the moving
## (dragged) end.
func _draw_resize_preview(u) -> void:
	var right: Vector2 = _file_axis(u)
	var width: float = _resize_preview_half_width(u, _resize_files) * 2.0
	var a: Vector2 = u.global_position + right * _resize_anchored_edge_x(u, _resize_anchor)
	var b: Vector2 = a + right * width * -float(_resize_anchor)
	draw_line(a, b, RESIZE_HANDLE_COLOR, 2.0)
	draw_string(ThemeDB.fallback_font, b + Vector2(8.0, -6.0), UnitFormation.files_label_for_unit(u, _resize_files),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 13, RESIZE_HANDLE_COLOR)



## The cursor's world position: the injected position when one is set (deterministic
## recording / tests), otherwise the live OS mouse. All selection, order and pointer-capture
## logic reads the cursor through here so an injected cursor behaves exactly like the mouse.
func _cursor_world() -> Vector2:
	return _cursor_override if _cursor_override != null else get_global_mouse_position()


## Inject a cursor world position (deterministic input), or pass null to resume the live
## mouse. Used by the demo recorder and tests; never called in normal play.
func set_cursor_override(world_pos: Variant) -> void:
	_cursor_override = world_pos


## The player's live pointer state, sampled by Battle each tick during a live recording
## (#247): the cursor world position, whether a multi-select drag-box is open and its start
## corner, the selected unit uids, and the armed order stance. Render-only — never read by
## the simulation.
func pointer_state() -> Dictionary:
	var sel: Array = []
	for u in _selected:
		# `selected`, not only the list: a unit that broke is still in the list, unmarked.
		if is_instance_valid(u) and u.selected and u.state != UnitRef.State.DEAD:
			sel.append(u.uid)
	return {
		"cursor": _cursor_world(),
		"dragging": _dragging,
		"drag_start": _drag_start,
		"selection": sel,
		"mode": _armed_mode,
	}


## Drain and return the gameplay-hotkey labels pressed since the previous tick. Battle
## calls this once per tick during a live recording, feeding the replay's keystroke track.
func take_keys_this_tick() -> Array:
	var k: Array = _keys_this_tick
	_keys_this_tick = []
	return k


## Replace active selection with `units`.
func select_units(units: Array) -> void:
	_clear_selection()
	for u in units:
		if u != null and is_instance_valid(u) and _is_own_team(u.team) and u.state != UnitRef.State.DEAD:
			_select(u)
	if not _selected.is_empty():
		Sfx.play(&"select")
	_refresh_hud()


## Return a copy of the currently selected units array.
func get_selected_units() -> Array:
	return _selected.duplicate()


## Buffer a pressed-key label for this tick's keystroke recording.
func _note_key(label: String) -> void:
	if label != "":
		_keys_this_tick.append(label)


## Short on-screen label for a pressed hotkey: a glyph for the brackets, "Esc" for escape,
## the bare letter/digit otherwise -- prefixed "Ctrl+" and/or "Shift+" when chorded, so the
## replay flash tells a Shift+E turn-and-double from a plain E quarter-turn (and a Shift+V
## countermarch from a plain V conversio) the way the player's own hands did.
func _key_label(event: InputEventKey) -> String:
	if event.keycode == KEY_BRACKETLEFT:
		return "["
	if event.keycode == KEY_BRACKETRIGHT:
		return "]"
	if event.keycode == KEY_ESCAPE:
		return "Esc"
	var s: String = OS.get_keycode_string(event.keycode)
	if s.length() != 1:
		return s
	var prefix: String = ""
	if event.alt_pressed:
		prefix += "Alt+"
	if event.ctrl_pressed:
		prefix += "Ctrl+"
	if event.shift_pressed:
		prefix += "Shift+"
	return prefix + s


## Replay-only: edge the men of the units in `uids`, the ones the player had selected, as a
## live selection is, and take the edge off any that have left it.
func _highlight_replay_selection(uids: Array) -> void:
	for uid in _replay_highlighted:
		if not uids.has(uid):
			_set_replay_highlight(int(uid), false)
	# Set on every call, not only on a change: a rewind replaces the unit nodes.
	for uid in uids:
		_set_replay_highlight(int(uid), true)
	_replay_highlighted = uids.duplicate()


func _set_replay_highlight(uid: int, on: bool) -> void:
	var u: UnitRef = _battle.unit_by_uid(uid)
	if u != null:
		u.selected_in_replay = on


## Replay-only: draw the recorded pointer for the current tick -- the multi-select
## drag-box, an expanding pulse at each recently-issued order, and the cursor reticle tinted
## by the armed stance (with a stance label). Reads the pointer track via Replay; touches no simulation state.
func _draw_demo_pointer() -> void:
	var tick: int = _battle.current_tick()
	var p: Dictionary = Replay.pointer_for_tick(tick)
	if p.is_empty():
		return
	# Discrete state (selection, drag, stance) snaps at keyframes via `p`; the cursor itself
	# interpolates between keyframes so it visibly glides rather than teleporting.
	var cursor: Vector2 = Replay.pointer_cursor_for_tick(tick)

	# Drag-box: the marquee from its recorded start corner to the (gliding) cursor.
	if bool(p["drag"]):
		var rect := Rect2(Vector2(p["sx"], p["sy"]), cursor - Vector2(p["sx"], p["sy"])).abs()
		draw_rect(rect, Color(0.4, 0.9, 0.4, 0.15))
		draw_rect(rect, Color(0.5, 1.0, 0.5, 0.9), false, 1.5)

	# Click pulses: an expanding, fading ring where each recent order was issued.
	for pulse in Replay.pulses_for_tick(tick, DEMO_PULSE_WINDOW):
		var age: int = int(pulse["age"])
		var t: float = float(age) / float(DEMO_PULSE_WINDOW)
		var r: float = DEMO_PULSE_BASE_R + float(age) * DEMO_PULSE_GROWTH
		draw_arc(Vector2(pulse["x"], pulse["y"]), r, 0.0, TAU, 24,
				Color(DEMO_CURSOR_COLOR, (1.0 - t) * 0.8), 2.0)

	# Cursor reticle, tinted by the armed stance (NORMAL = white), with a stance label.
	var mode: int = int(p["mode"])
	var cursor_color: Color = DEMO_CURSOR_COLOR if mode == BattleRef.OrderMode.NORMAL \
			else Color(_order_mode_color(mode), 0.95)
	draw_arc(cursor, 5.0, 0.0, TAU, 16, cursor_color, 2.0)
	draw_circle(cursor, 1.5, cursor_color)
	if mode != BattleRef.OrderMode.NORMAL:
		var label: String = str(BattleRef.ORDER_MODE_NAMES.get(mode, ""))
		draw_string(ThemeDB.fallback_font, cursor + Vector2(9.0, -6.0), label,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 12, cursor_color)

	# Form-up drags: replay the dragged flank line + facing arrow, reconstructed from
	# the recorded order, so the clip shows the deploy gesture. The recorded slice's own
	# unit supplies the grid pitch; a unit no longer on the field falls back to the
	# NORMAL-order pitch (chrome only -- nothing downstream reads this line).
	for fu in Replay.form_ups_for_tick(tick, DEMO_FORMUP_WINDOW):
		var fade: float = 1.0 - float(int(fu["age"])) / float(DEMO_FORMUP_WINDOW)
		var fu_unit = _battle.unit_by_uid(int(fu.get("uid", -1)))
		var fu_pitch: float = fu_unit.file_pitch_wu() if fu_unit != null else UnitRef.FORMATION_SPACING
		_draw_form_up_line(Vector2(fu["x"], fu["y"]), float(fu["face"]), int(fu["frontage"]),
				Color(FORM_UP_COLOR, FORM_UP_COLOR.a * fade), fu_pitch)

	# Pressed-key chips, stacked by the cursor so the clip shows which keys drove the action.
	_draw_demo_keys(tick, cursor)


## Draw a form-up's flank line (left dot + line) and forward-facing arrow about its
## centre, used both for the live preview and the demo replay. `face` is the deploy
## facing in radians; the line spans the frontage along the perpendicular file axis, on
## the unit's own file pitch (`file_pitch` = its file_pitch_wu(), in wu) -- a
## density-blind pitch drew a loose unit's line at half its real formed-up width.
func _draw_form_up_line(center: Vector2, face: float, files: int, color: Color,
		file_pitch: float = UnitRef.FORMATION_SPACING) -> void:
	var file_axis: Vector2 = Vector2.from_angle(face + PI * 0.5)   # left -> right along the front
	var half: float = float(files - 1) * 0.5 * file_pitch
	var a: Vector2 = center - file_axis * half
	var b: Vector2 = center + file_axis * half
	draw_line(a, b, color, 2.0)
	draw_circle(a, 3.0, color)   # left-flank marker
	draw_line(center, center + Vector2.from_angle(face) * 22.0, color, 2.0)   # facing arrow


## Replay-only: draw labelled chips for the recently pressed hotkeys, stacked below the
## cursor and fading with age, so a demo clip shows the keystrokes (the keyboard
## counterpart to the cursor/click overlay). Newest sits nearest the cursor; capped to a
## few so a flurry of presses can't tower.
func _draw_demo_keys(tick: int, anchor: Vector2) -> void:
	var keys: Array = Replay.keys_for_tick(tick, DEMO_KEY_WINDOW)
	if keys.is_empty():
		return
	var font := ThemeDB.fallback_font
	var fsize := 15
	var pad := 5.0
	var shown: int = mini(keys.size(), 4)
	for i in range(shown):
		var k: Dictionary = keys[keys.size() - 1 - i]   # newest first
		var fade: float = 1.0 - float(int(k["age"])) / float(DEMO_KEY_WINDOW)
		var label: String = str(k["label"])
		var tw: float = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
		var box := Rect2(anchor + Vector2(12.0, 10.0 + float(i) * (float(fsize) + pad + 4.0)),
				Vector2(tw + pad * 2.0, float(fsize) + pad))
		draw_rect(box, Color(0.0, 0.0, 0.0, 0.55 * fade))
		draw_rect(box, Color(DEMO_KEY_COLOR, 0.9 * fade), false, 1.5)
		draw_string(font, box.position + Vector2(pad, float(fsize)), label,
				HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, Color(DEMO_KEY_COLOR, fade))


## Draw units' current orders on the field (RTS style): a dashed line to
## each unit's destination or to the enemy it's attacking, with a marker at the
## far end. SelectionManager sits at the world origin with no parent transform —
## the same assumption the drag-box selection relies on — so unit world
## positions can be drawn directly in _draw()'s local space.
##
## Orders are a "hold to reveal" survey aid: shown for all of the player's units
## while Space is held (works paused too, since this node is PROCESS_MODE_ALWAYS;
## P or Shift+Space toggles pause). Enemy (team 1) orders are revealed only during
## replay playback — in live play the enemy's intentions stay hidden.
## True while a demo recording is replaying with the order overlay enabled — the
## DemoRunner sets Replay.show_demo_orders, so markers show without a held key.
## In-app Watch Replay leaves the flag off, keeping the Space-held survey behaviour.
func _demo_orders_active() -> bool:
	return Replay.mode == Replay.Mode.PLAYBACK and Replay.show_demo_orders


func _draw_orders() -> void:
	# Normally a hold-Space survey; during a demo recording the order overlay is
	# always on (Replay.show_demo_orders), so the clip reveals what was commanded.
	if not (Input.is_key_pressed(KEY_SPACE) or _demo_orders_active()):
		return
	# The hold-Space survey reveals enemy orders during playback (inspection); the
	# demo overlay shows only the player's own orders — #223 is about surfacing what
	# *you* commanded, and drawing every AI unit's target just clutters the clip.
	var show_enemy: bool = Replay.mode == Replay.Mode.PLAYBACK and not _demo_orders_active()
	for node in get_tree().get_nodes_in_group("units"):
		var u = node as UnitRef
		# A unit that dies mid-march stays valid (and keeps has_move_target) for a
		# frame before queue_free() prunes it; skip it so it doesn't flash a stale
		# order line — consistent with order_summary()'s DEAD skip.
		if u == null or not is_instance_valid(u) or u.state == UnitRef.State.DEAD:
			continue
		if not _is_own_team(u.team) and not show_enemy:
			continue
		var origin: Vector2 = u.global_position
		_draw_unit_speed(u, origin)
		# Only a player-issued attack (stored in target_enemy) draws a red line. A
		# unit auto-fighting its nearest foe has no stored target, so it draws no
		# line — matching order_summary() reporting "Engaged" with no destination.
		var tgt = u.target_enemy
		# Resolve the SUPPORT ward once (only when supporting) so the elif and its body
		# share a single lookup. Binding it before the chain — rather than inside the
		# elif — keeps the move-route else reachable when a SUPPORT unit has no valid
		# ward (e.g. a SUPPORT order on empty ground, which leaves a move target).
		var ward: UnitRef = _support_ward_of(u) if u.order_mode == UnitRef.ORDER_SUPPORT else null
		# A routing target (broken or shattered) still draws the attack overlay --- it's
		# still a live, fightable enemy (see UnitTargeting.nearest_enemy's include_routing).
		if tgt != null and is_instance_valid(tgt) \
				and tgt.state != UnitRef.State.DEAD:
			var tp: Vector2 = _attack_overlay_target_pos(tgt)
			if is_finite(tp.x):
				draw_dashed_line(origin, tp, ORDER_ATTACK_COLOR, 2.0, 9.0)
				_draw_attack_marker(tp, ORDER_ATTACK_COLOR)
				_draw_order_distance(origin, tp, origin.distance_to(tp), ORDER_ATTACK_COLOR)
		elif ward != null:
			# A SUPPORT unit holds no target_enemy/move_target of its own, so draw
			# its guard duty instead: a teal link to the ward it's shadowing.
			var wp: Vector2 = ward.global_position
			draw_dashed_line(origin, wp, ORDER_SUPPORT_COLOR, 2.0, 9.0)
			_draw_support_marker(wp, ORDER_SUPPORT_COLOR)
			_draw_order_distance(origin, wp, origin.distance_to(wp), ORDER_SUPPORT_COLOR)
		else:
			var route := _move_route_for(u)
			if not route.is_empty():
				_draw_move_path(origin, route[0], route.slice(1))
				_draw_formation_preview(route.back(), u)
				# Label the remaining travel: the full polyline length, not the
				# straight line, so a multi-waypoint route reports the real march.
				# Anchor the label to the first (always-drawn) leg so it stays on the
				# route rather than floating across a sharply bent path.
				_draw_order_distance(origin, route[0], _route_length(origin, route), ORDER_MOVE_COLOR)


## The friendly a SUPPORT unit is guarding, if it's still a valid overlay
## target; else null. Extracted so the overlay branch reads cleanly and the guard is
## unit-testable. Fully mirrors the ward checks in UnitTargeting.support_valid — alive, not
## routing, and not the unit itself (the order_mode == SUPPORT test stays at the call site).
func _support_ward_of(u: UnitRef) -> UnitRef:
	var ward = u.support_target
	if ward != null and is_instance_valid(ward) and ward != u \
			and ward.state != UnitRef.State.DEAD and ward.state != UnitRef.State.ROUTING:
		return ward
	return null


## Target position for an attack order overlay.
## Returns the enemy's live position if visible, or its last-known contact
## position from fog memory if hidden under fog. Returns an infinite Vector2
## when the target is hidden without a recorded contact.
func _attack_overlay_target_pos(tgt: UnitRef) -> Vector2:
	if tgt == null or not is_instance_valid(tgt) or tgt.state == UnitRef.State.DEAD:
		return Vector2(INF, INF)
	if tgt.visible:
		return tgt.global_position
	if _battle != null and _battle.has_method("fog_contacts"):
		var contacts: Dictionary = _battle.fog_contacts()
		if contacts.has(tgt.uid):
			var c: Dictionary = contacts[tgt.uid]
			return _battle.to_global(c.get("position", tgt.position))
	return Vector2(INF, INF)


## A unit's full move route for the overlay: its committed destination and the queued
## MOVE legs on its orders queue, plus any waypoint appends still pending in Battle.
## While the sim is paused the physics tick that drains those appends onto the unit's
## queue isn't running, so without this the overlay wouldn't preview a just-queued leg
## until the player unpaused. Returns [] when the unit has no move order and nothing
## pending. The pending points are read-only — no authoritative state is mutated.
func _move_route_for(u: UnitRef) -> Array[Vector2]:
	var route: Array[Vector2] = []
	if u.has_move_target:
		route.append(u.move_target)
		route.append_array(u.queued_move_points())
	route.append_array(_battle.pending_append_points_for(u))
	return route


## Draw a unit's full move route: a dashed line from the unit through its
## current move_target and each queued waypoint, a small dot at every intermediate
## stop, and the destination ring at the final point. With no waypoints this is the
## original single dashed segment to the destination.
func _draw_move_path(origin: Vector2, first: Vector2, waypoints: Array[Vector2]) -> void:
	var prev: Vector2 = origin
	var point: Vector2 = first
	for i in range(waypoints.size() + 1):
		draw_dashed_line(prev, point, ORDER_MOVE_COLOR, 2.0, 9.0)
		if i < waypoints.size():
			draw_circle(point, 3.0, ORDER_MOVE_COLOR)   # intermediate waypoint dot
			prev = point
			point = waypoints[i]
	_draw_move_marker(point, ORDER_MOVE_COLOR)           # final destination ring


## Destination marker: a small ring with a centre dot.
func _draw_move_marker(p: Vector2, color: Color) -> void:
	draw_arc(p, 8.0, 0.0, TAU, 18, color, 2.0)
	draw_circle(p, 2.5, color)


## Ghost formation at the move destination: one small dot per soldier slot, at 35 %
## opacity so it reads as "future" without obscuring the live units. Uses the unit's
## current facing — exact for form-up orders (which update facing immediately on issue)
## and single-destination moves; on multi-waypoint routes the ghost may not match the
## final arrival orientation if the last leg turns significantly from the current one.
## Reads formation_slots() -- the per-formation layout dispatch -- rather than
## the plain wide-line UnitFormation.slots(), so the ghost matches the unit's ACTUAL
## live grid: a real square for SQUARE/SCHILTRON, the tightened SHIELD_WALL/
## TESTUDO spacing, not just the generic line every formation used to share.
func _draw_formation_preview(p: Vector2, u: UnitRef) -> void:
	var slots := u.formation_slots(u.soldiers)
	var ang: float = u.facing.angle() + PI * 0.5
	var col := Color(ORDER_MOVE_COLOR.r, ORDER_MOVE_COLOR.g, ORDER_MOVE_COLOR.b, 0.35)
	for slot in slots:
		draw_circle(p + slot.rotated(ang), 2.0, col)


## Support marker: a double "shielding" ring over the guarded ward, distinct from the
## move ring and the attack crosshair.
func _draw_support_marker(p: Vector2, color: Color) -> void:
	draw_arc(p, 10.0, 0.0, TAU, 20, color, 2.0)
	draw_arc(p, 5.0, 0.0, TAU, 12, color, 1.5)


## Attack marker: a crosshair over the targeted enemy.
func _draw_attack_marker(p: Vector2, color: Color) -> void:
	var r := 11.0
	draw_arc(p, r, 0.0, TAU, 22, color, 2.0)
	draw_line(p + Vector2(-r - 3.0, 0.0), p + Vector2(r + 3.0, 0.0), color, 2.0)
	draw_line(p + Vector2(0.0, -r - 3.0), p + Vector2(0.0, r + 3.0), color, 2.0)


## Total length of the polyline origin -> route[0] -> route[1] -> ... in world units.
## A unit's true remaining march, which a straight origin-to-destination line understates
## once the route has waypoints.
func _route_length(origin: Vector2, route: Array[Vector2]) -> float:
	var total: float = 0.0
	var prev: Vector2 = origin
	for point in route:
		total += prev.distance_to(point)
		prev = point
	return total


## Label an order line with the metric distance to its target, drawn beside the line's
## midpoint (offset perpendicular so it clears the dashes). `world_dist` is the world-space
## distance the label reports; it's converted to metres via Battle.WORLD_UNITS_PER_METER so
## it reads in the same units as the map-scale legend. Opt-out via Settings.show_order_distance.
func _draw_order_distance(a: Vector2, b: Vector2, world_dist: float, color: Color) -> void:
	if not Settings.show_order_distance:
		return
	var metres: float = DistanceLegend.metres_for_world(world_dist, BattleRef.WORLD_UNITS_PER_METER)
	var text: String = DistanceLegend.label_text(metres)
	var font := ThemeDB.fallback_font
	var tw: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	var mid: Vector2 = (a + b) * 0.5
	var seg: Vector2 = b - a
	# Perpendicular to the line, pointing "up-screen" so the label sits clear of the dashes.
	var perp: Vector2 = Vector2(-seg.y, seg.x).normalized() if seg.length_squared() > 0.0001 else Vector2.UP
	if perp.y > 0.0:
		perp = -perp
	draw_string(font, mid + perp * 12.0 + Vector2(-tw * 0.5, 0.0), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 13, color)


## The speed label a unit should show in the overlay, or "" when the toggle is off.
## The unit's `current_speed` is world units/second; it's converted back to the m/s the
## loadout declared via Battle.WORLD_UNITS_PER_METER and Battle.SPEED_SCALE so it reads in
## the same metric units as the distance labels. Opt-in via Settings.show_unit_speed
## (default off). A halted unit reads "0.0 m/s".
##
## `current_speed` tracks only translational march speed (ramped by _move_to); a wheel
## (_advance_wheel) rotates the whole block about a fixed hinge without ever calling
## _move_to, so it never sets current_speed above 0 even while the block visibly swings.
## Rather than compute and expose a separate arc-speed metric, a wheeling unit shows
## "wheeling" instead of a misleading "0.0 m/s" -- the label still tells the player the
## unit isn't idle, without inventing a number for a motion this label was never designed
## to describe.
##
## Pure (no drawing) so it's unit-testable; _draw_unit_speed just positions and renders
## whatever this returns.
func _unit_speed_label(u: UnitRef) -> String:
	if not Settings.show_unit_speed:
		return ""
	if u.is_wheeling():
		return "wheeling"
	var mps: float = DistanceLegend.mps_for_world_speed(
			u.current_speed, BattleRef.WORLD_UNITS_PER_METER, BattleRef.SPEED_SCALE)
	return DistanceLegend.speed_label_text(mps)


## Draw a unit's current-speed label just above its `origin`, when the toggle is on.
func _draw_unit_speed(u: UnitRef, origin: Vector2) -> void:
	var text: String = _unit_speed_label(u)
	if text == "":
		return
	var font := ThemeDB.fallback_font
	var tw: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	# Sit above the unit marker, clear of the order lines fanning out from origin.
	draw_string(font, origin + Vector2(-tw * 0.5, -16.0), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.85, 0.95, 1.0))
