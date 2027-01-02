extends CanvasLayer
## On-screen UI, built in code (no .tscn needed). Panels sit on the screen margins:
##   - top-left: distance legend
##   - top-right: Menu button (restart the battle plus global options) + tray toggle
##   - center-left: selected-unit info panel (stat sheet, characteristics, order tree)
##   - bottom-left: selected-unit settings (walk advance / reform before move / file-major reform)
##   - bottom-right: unit card tray
##   - victory/defeat overlay with a restart button

const BattleRef = preload("res://scripts/Battle.gd")
const BuildInfoRef = preload("res://scripts/BuildInfo.gd")
const CampaignBattleRef = preload("res://scripts/campaign/CampaignBattle.gd")
const FactionRef = preload("res://scripts/Faction.gd")
const SelectionManagerRef = preload("res://scripts/SelectionManager.gd")
const UnitRef = preload("res://scripts/Unit.gd")

## Slow-motion tick-speed presets, cycled live by F5 (see _cycle_slowmo). Index 0 is
## Engine's own default (1.0 = normal speed). Engine.time_scale is the mechanism rather
## than a purpose-built recorder-only playback rate: verified empirically that it scales
## the *delta* each physics tick receives, not the tick FREQUENCY -- the same number of
## physics ticks still fire per unit of engine-loop progress (a movie-maker frame budget,
## an awaited physics_frame count), so tick numbering, per-tick order dispatch, and any
## RNG draw gated by tick number are unaffected. What changes is how much simulated
## game-time each tick represents, so movement and any accumulated-delta timer (an attack
## cooldown, a reform hold) genuinely take more ticks to cover the same simulated
## duration -- that's the actual mechanism behind the visible slowdown, not a side effect
## to guard against. That is for a battle as it is fought; a replay is watched at these
## speeds by running fewer ticks a second (SimClock), so that it stays the same battle.
const SLOWMO_PRESETS: Array[float] = [1.0, 0.5, 0.25, 0.1]

## Speeds to watch a battle at, cycled by F8. More ticks go by each second, each as long as ever
## (SimClock.watch_at), so the fight is the same one in less time and a replay has nothing to record.
const FAST_PRESETS: Array[float] = [1.0, 2.0, 4.0]

# Stable ids for the Menu popup's items (independent of index / separators). The eight
# MENU_FORMUP_EQUAL_*/_CHECKERBOARD/_ECHELON_*/_COMPANY_COLUMNS ids set the default
# multi-unit form-up distribution (radio-checked); the matching MENU_FORMUP_CYCLE_* ids
# toggle Y-key cycle membership (see _FORMUP_ENTRIES below).
enum { MENU_RESTART, MENU_RESTART_REPLAY, MENU_LOAD, MENU_EDGE_SCROLL, MENU_SFX,
		MENU_FORMUP_EQUAL_DEPTH_SPACE, MENU_FORMUP_EQUAL_DEPTH,
		MENU_FORMUP_EQUAL_WIDTH, MENU_FORMUP_EQUAL_WIDTH_COUNT, MENU_FORMUP_CHECKERBOARD,
		MENU_FORMUP_ECHELON_RIGHT, MENU_FORMUP_ECHELON_LEFT, MENU_FORMUP_COMPANY_COLUMNS,
		MENU_FORMUP_CYCLE_DEPTH_SPACE, MENU_FORMUP_CYCLE_DEPTH,
		MENU_FORMUP_CYCLE_WIDTH, MENU_FORMUP_CYCLE_WIDTH_COUNT, MENU_FORMUP_CYCLE_CHECKERBOARD,
		MENU_FORMUP_CYCLE_ECHELON_RIGHT, MENU_FORMUP_CYCLE_ECHELON_LEFT,
		MENU_FORMUP_CYCLE_COMPANY_COLUMNS,
		MENU_DISTANCE_LEGEND, MENU_ORDER_DISTANCE,
		MENU_UNIT_SPEED, MENU_SOLDIER_IDS, MENU_ENGAGED_HIGHLIGHT, MENU_POSITION_ANCHOR,
		MENU_COMBAT_STATE_RINGS, MENU_PHOTO_GROUND, MENU_SHOW_FPS,
		MENU_PERFORMANCE_GRAPH, MENU_UNIT_CARD_TRAY, MENU_FOG_OF_WAR,
		MENU_FPS_CORNER_TOP_LEFT, MENU_FPS_CORNER_TOP_RIGHT, MENU_FPS_CORNER_BOTTOM_LEFT,
		MENU_FPS_CORNER_BOTTOM_RIGHT, MENU_KEYBINDINGS, MENU_SHORTCUTS,
		MENU_QUIT_TO_MENU }
# The "how orders travel" radios: this id plus the OrderCarriage.Reading.
const MENU_ORDER_CARRIAGE := 200
# The "where he stands" radios of your general and of the enemy's: these ids plus the GeneralInRanks.Stands.
const MENU_GENERAL_STANDS := 250
const MENU_ENEMY_GENERAL_STANDS := 260
const MENU_YOUR_PART := 270
const MENU_MODEL_GENERAL := 300

var _info: Label
# UID of the unit currently shown in the info panel (-1 if none selected).
var _shown_unit_uid: int = -1
# Static unit characteristics (attack/defense/panoply/body mass/weapon/shield/
# mount): their own label under a fold toggle, COLLAPSED by default -- the
# default panel shows only the live state, and the rows that never change
# mid-battle stay one click away. Transient UI state: a fresh battle (a fresh
# HUD instance) folds again; nothing persists to Settings.
var _chars_toggle: Button
var _info_static: Label
var _chars_expanded: bool = false
# Per-unit settings: walk_advance / reform_before_move (plain on/off checkboxes) and
# file_major_reform_mode (a 3-value mode, so a click-to-cycle button instead -- see
# _REFORM_MODE_NAMES below) for the shown unit, changeable live -- see show_unit()/
# clear_unit() and the _on_*_toggled/_on_file_major_reform_pressed handlers.
var _walk_advance_check: CheckBox
var _reform_before_move_check: CheckBox
var _press_in_check: CheckBox
var _file_major_reform_btn: Button
var _officers_task_btn: Button
# Own panel (bottom-left) housing the three controls above -- kept separate from the
# unit info panel (center-left) per the screen-margins layout; see _build_settings_panel.
var _settings_panel: PanelContainer
var _overlay: ColorRect
var _overlay_label: Label
var _menu_button: MenuButton
var _tray_toggle_btn: Button
var _status: Label
var _paused_label: Label
var _order_mode_label: Label
var _flash_label: Label
const SLOWMO_TOP := 128.0         # px: the top of the slow-motion sign, one line of toast above it
const FOG_BELOW_SLOWMO := 24.0    # px from there to the top of the fog sign
var _from_units := WordsFromUnits.new()   # what units have told the player on the toast now up (hear)
var _slowmo_label: Label
var _fog_label: Label   # "FOG OF WAR" indicator, shown while Settings.fog_of_war is on
# Live index into SLOWMO_PRESETS; 0 = normal speed. Transient UI state, not persisted --
# a fresh battle (a fresh HUD instance) always starts at normal speed.
var _slowmo_index: int = 0
var _fast_index: int = 0   # the same into FAST_PRESETS; one of the two is always 0
var _watch_button: Button
var _load_dialog: FileDialog
var _error_dialog: AcceptDialog
var _save_replay_dialog: ConfirmationDialog
# Which exit to actually perform once the save-replay prompt resolves (Save or Discard).
# Set right before popping the dialog; see _confirm_exit_with_unsaved_replay.
var _pending_exit_action: Callable
var _keybindings_dialog: AcceptDialog
var _shortcuts_dialog: AcceptDialog
var _legend_panel: PanelContainer
var _legend_bar: ColorRect
var _legend_label: Label
var _legend_last_zoom: float = -1.0   # forces a first sync; _process re-syncs only on change
var _fps_label: Label
var _perf_graph_overlay: Control
var _unit_card_tray: UnitCardTray
# Live-measured physics tick rate (distinct from Engine.physics_ticks_per_second, the
# configured TARGET): counts physics_frame emissions over a rolling real-time window, so it
# reads below target if the sim can't keep up with a large battle. See _on_physics_tick.
var _tick_count: int = 0
var _tick_rate_window: float = 0.0
var _live_tick_rate: float = SimClock.ticks_per_s   # sane value before the first sample
# Perf graph samples on a fixed real-time cadence (below), independent of render frame rate --
# see _PERF_GRAPH_SAMPLE_SECONDS.
var _perf_graph_sample_window: float = 0.0
# One semantic item per info line keeps the panel narrow, so the minimum width only
# needs to cover the widest single stat (a weapon line), not three stats packed abreast.
# PANEL_MIN also floors the bottom-left settings panel's height; PANEL_BOTTOM_GAP/
# PANEL_TOP_GAP are the two screen-edge clearances the center-anchored info panel budgets
# against (see _info_panel_available_height) and PANEL_BOTTOM_GAP alone anchors the
# settings panel to the bottom edge.
const PANEL_MIN := Vector2(150, 90)
const PANEL_BOTTOM_GAP := 20.0   # clearance between a panel and the screen's bottom edge
const PANEL_TOP_GAP := 8.0       # clearance between the info panel and the viewport's top edge

# Single source of truth for the rebindable stance modes shown in the control-bar
# dropup. Each entry carries the popup item id, the OrderMode it maps to, the
# display label (used both as the menu text and the button caption), and the
# rebind slug. NORMAL is fixed to Esc and has no rebindable slug (empty string).
# Adding an OrderMode here updates the menu, the rebind refresh, and the caption
# in one place. See _stance_key_str() for how the slug becomes a hotkey label.
const _STANCE_ENTRIES := [
	{"id": 0, "mode": BattleRef.OrderMode.NORMAL, "label": "Normal", "slug": ""},
	{"id": 1, "mode": BattleRef.OrderMode.HOLD, "label": "Hold", "slug": "hold"},
	{"id": 2, "mode": BattleRef.OrderMode.ATTACK_FLANK, "label": "Flank", "slug": "attack_flank"},
	{"id": 3, "mode": BattleRef.OrderMode.ATTACK_REAR, "label": "Rear", "slug": "attack_rear"},
	{"id": 4, "mode": BattleRef.OrderMode.SKIRMISH, "label": "Skirmish", "slug": "skirmish"},
	{"id": 5, "mode": BattleRef.OrderMode.SUPPORT, "label": "Support", "slug": "support"},
	{"id": 6, "mode": BattleRef.OrderMode.CYCLE_CHARGE, "label": "Cycle charge", "slug": "cycle_charge"},
	{"id": 7, "mode": BattleRef.OrderMode.SWEEP_ROUTERS, "label": "Sweep routers", "slug": "sweep_routers"},
	{"id": 8, "mode": BattleRef.OrderMode.ROLL_THE_LINE, "label": "Roll the line", "slug": "roll_the_line"},
	{"id": 9, "mode": BattleRef.OrderMode.PIN_DOWN, "label": "Pin down", "slug": "pin_down"},
	{"id": 10, "mode": BattleRef.OrderMode.ALL_OUT_ATTACK, "label": "All-out attack", "slug": "all_out_attack"},
	{"id": 11, "mode": BattleRef.OrderMode.CHASE, "label": "Chase", "slug": "chase"},
	{"id": 12, "mode": BattleRef.OrderMode.WEDGE_CHARGE, "label": "Wedge charge", "slug": "wedge_charge"},
	{"id": 13, "mode": BattleRef.OrderMode.KNOCKBACK_FOCUS, "label": "Knockback focus", "slug": "knockback_focus"},
	{"id": 14, "mode": BattleRef.OrderMode.GIVE_GROUND, "label": "Give ground", "slug": "give_ground"},
	{"id": 15, "mode": BattleRef.OrderMode.PUSH, "label": "Push", "slug": "push"},
	{"id": 16, "mode": BattleRef.OrderMode.MULTIPLE_ENGAGE, "label": "Multiple engage",
		"slug": "multiple_engage"},
	{"id": 17, "mode": BattleRef.OrderMode.MARCH_TO_CONTACT, "label": "March to contact",
		"slug": "march_to_contact"},
	{"id": 18, "mode": BattleRef.OrderMode.BRACE, "label": "Brace", "slug": "brace"},
	{"id": 19, "mode": BattleRef.OrderMode.FLANKING_MANEUVER, "label": "Flanking maneuver", "slug": "flanking_maneuver"},
]

# The multi-unit form-up distribution modes, in menu order (the default, EQUAL_DEPTH_SPACE,
# first). Each entry drives BOTH the "default" radio item and the "Y-key cycles through" check
# item for that mode, sharing one label so the two sections read consistently. Adding a mode
# updates the menu, the sync/dispatch logic, and the labels in one place -- see
# SelectionManager.FormUpDist's own doc comment for what each mode holds equal.
const _FORMUP_ENTRIES := [
	{"mode": SelectionManagerRef.FormUpDist.EQUAL_DEPTH_SPACE, "label": "Equal depth (space)",
		"default_id": MENU_FORMUP_EQUAL_DEPTH_SPACE, "cycle_id": MENU_FORMUP_CYCLE_DEPTH_SPACE},
	{"mode": SelectionManagerRef.FormUpDist.EQUAL_DEPTH, "label": "Equal depth (count)",
		"default_id": MENU_FORMUP_EQUAL_DEPTH, "cycle_id": MENU_FORMUP_CYCLE_DEPTH},
	{"mode": SelectionManagerRef.FormUpDist.EQUAL_WIDTH, "label": "Equal width (space)",
		"default_id": MENU_FORMUP_EQUAL_WIDTH, "cycle_id": MENU_FORMUP_CYCLE_WIDTH},
	{"mode": SelectionManagerRef.FormUpDist.EQUAL_WIDTH_COUNT, "label": "Equal width (count)",
		"default_id": MENU_FORMUP_EQUAL_WIDTH_COUNT, "cycle_id": MENU_FORMUP_CYCLE_WIDTH_COUNT},
	{"mode": SelectionManagerRef.FormUpDist.CHECKERBOARD, "label": "Checkerboard (quincunx)",
		"default_id": MENU_FORMUP_CHECKERBOARD, "cycle_id": MENU_FORMUP_CYCLE_CHECKERBOARD},
	{"mode": SelectionManagerRef.FormUpDist.ECHELON_RIGHT, "label": "Echelon (right leads)",
		"default_id": MENU_FORMUP_ECHELON_RIGHT, "cycle_id": MENU_FORMUP_CYCLE_ECHELON_RIGHT},
	{"mode": SelectionManagerRef.FormUpDist.ECHELON_LEFT, "label": "Echelon (left leads)",
		"default_id": MENU_FORMUP_ECHELON_LEFT, "cycle_id": MENU_FORMUP_CYCLE_ECHELON_LEFT},
	{"mode": SelectionManagerRef.FormUpDist.COMPANY_COLUMNS, "label": "Company columns",
		"default_id": MENU_FORMUP_COMPANY_COLUMNS, "cycle_id": MENU_FORMUP_CYCLE_COMPANY_COLUMNS},
]

# Which screen corner the frame-rate counter can render in, radio-picked from the
# Menu popup. Each entry drives both the menu item and the corner's anchor preset, sharing
# one table so adding a corner (there won't be a fifth, but see _FORMUP_ENTRIES above for
# the same reasoning) updates the menu, sync, dispatch, and layout in one place.
const _FPS_CORNER_ENTRIES := [
	{"corner": Settings.FPS_CORNER_TOP_LEFT, "label": "Top-left",
		"id": MENU_FPS_CORNER_TOP_LEFT, "preset": Control.PRESET_TOP_LEFT},
	{"corner": Settings.FPS_CORNER_TOP_RIGHT, "label": "Top-right",
		"id": MENU_FPS_CORNER_TOP_RIGHT, "preset": Control.PRESET_TOP_RIGHT},
	{"corner": Settings.FPS_CORNER_BOTTOM_LEFT, "label": "Bottom-left",
		"id": MENU_FPS_CORNER_BOTTOM_LEFT, "preset": Control.PRESET_BOTTOM_LEFT},
	{"corner": Settings.FPS_CORNER_BOTTOM_RIGHT, "label": "Bottom-right",
		"id": MENU_FPS_CORNER_BOTTOM_RIGHT, "preset": Control.PRESET_BOTTOM_RIGHT},
]

# Menu order for every formation mode. Captions are live metric slot-center
# intervals from Unit.formation_label_for_mode (so cavalry's 1 x 3 m preset
# labels as metres of horse-width and horse-length, not the infantry 0.45 m floor).
# Wide enough for "0.45 m Shield Wall" and anisotropic "4 x 12 m" without clipping.
const _FORMATION_BTN_MIN_SIZE := Vector2(180, 28)
const _FORMATION_MENU_ORDER := [
	UnitRef.FORMATION_NORMAL,
	UnitRef.FORMATION_TIGHT,
	UnitRef.FORMATION_LOOSE,
	UnitRef.FORMATION_SQUARE,
	UnitRef.FORMATION_SCHILTRON,
	UnitRef.FORMATION_SHIELD_WALL,
	UnitRef.FORMATION_TESTUDO,
]

# Display names for every file-major-reform mode, shared by the info panel's cycle button
# label so the button text and Unit.ReformMode never drift apart.
const _REFORM_MODE_NAMES := {
	UnitRef.ReformMode.FILE_MAJOR: "File-major",
	UnitRef.ReformMode.ROW_MAJOR: "Row-major",
	UnitRef.ReformMode.AUTO: "Auto",
}

# Which Faction.Type each team fights under, indexed by team number -- handed over by
# Battle._ready (Battle.team_factions). Empty, or a team with no entry, means Faction.NONE:
# every caption keeps the plain name, which is what a HUD built standalone (a test, a replay
# with no prebattle choice behind it) sees. Display only; nothing here changes the simulation.
var team_factions: Array = []
# Whose doctrine the GLOBAL captions speak for -- the Menu's form-up section and, by default,
# any readout not tied to one selected unit. Team 0 is the player's army in every battle mode
# today; a caller staging something else (a spectated replay of the other side) can repoint it.
var player_team: int = 0

var _ctrl_bar: PanelContainer
var _ctrl_formation_btn: MenuButton
var _ctrl_stance_btn: MenuButton
var _ctrl_reform_btn: Button
var _ctrl_group_attack_btn: Button
var _ctrl_explicatio_btn: Button
var _ctrl_duplicatio_btn: Button
var _sel_mgr = null
var _info_panel: PanelContainer
# The panel's content column sits inside a ScrollContainer so its height can be
# clamped to the viewport (see _clamp_info_panel); with everything visible the
# scroll sizes itself to the content exactly and the scrollbar stays hidden.
var _info_scroll: ScrollContainer
var _info_col: VBoxContainer
var _info_margin: MarginContainer
var _order_tree_box: VBoxContainer
# Expand/collapse state for the order-tree rows below the info label, keyed by
# "<unit instance id>:<path>" where `path` is a dot-joined chain of child indices from the
# root order ("0", "0.1", "0.1.0", ...) -- see _order_tree_rows. A path missing from this
# dict defaults to expanded, so a freshly-decomposed composite order (a rear-move that just
# armed its turn+march children) shows its active leaf immediately, with no click needed.
# Keying by unit instance id keeps one selected unit's collapsed nodes from leaking onto a
# different unit whose tree happens to share the same shape (e.g. every rear-move composite
# has the same two-child path layout).
var _order_tree_expanded: Dictionary = {}
# Signature of the rows _rebuild_order_tree last actually rendered (see
# _order_tree_row_signature) -- null means "nothing built yet" (the initial state, which
# always triggers a real rebuild since a rendered tree's signature is never null). Lets
# _rebuild_order_tree skip tearing down/recreating the row Controls when nothing changed
# since the last call; see that function's doc comment for why that matters.
var _order_tree_last_signature = null
const _ORDER_TREE_INDENT := 14.0
const _ORDER_TREE_TOGGLE_WIDTH := 18.0
# Matches _order_mode_label's amber -- both mark "the order currently in effect".
const _ORDER_TREE_ACTIVE_COLOR := Color(1.0, 0.78, 0.35)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # stays responsive when paused
	add_to_group("hud")

	# Recording / replay status (top-center).
	_status = Label.new()
	_status.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_status.position = Vector2(-90, 30)
	_status.custom_minimum_size = Vector2(180, 0)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.add_theme_font_size_override("font_size", 15)
	if Replay.mode == Replay.Mode.PLAYBACK:
		_status.text = "▶ REPLAY"
		_status.add_theme_color_override("font_color", Color(0.6, 0.85, 1.0))
	else:
		_status.text = "● REC"
		_status.add_theme_color_override("font_color", Color(1.0, 0.5, 0.45))
	add_child(_status)

	# Active-pause indicator (top-center, below the REC/REPLAY status). Hidden
	# until the player toggles pause with Space.
	_paused_label = Label.new()
	_paused_label.text = "⏸ PAUSED"
	_paused_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_paused_label.position = Vector2(-90, 54)
	_paused_label.custom_minimum_size = Vector2(180, 0)
	_paused_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_paused_label.add_theme_font_size_override("font_size", 18)
	_paused_label.add_theme_color_override("font_color", Color(0.95, 0.9, 0.35))
	_paused_label.visible = false
	add_child(_paused_label)

	# Armed order-mode indicator, top-center below the pause banner. Hidden
	# for the default stance; SelectionManager calls set_order_mode() to update it.
	_order_mode_label = Label.new()
	_order_mode_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_order_mode_label.position = Vector2(-120, 80)
	_order_mode_label.custom_minimum_size = Vector2(240, 0)
	_order_mode_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_order_mode_label.add_theme_font_size_override("font_size", 16)
	_order_mode_label.add_theme_color_override("font_color", Color(1.0, 0.78, 0.35))
	_order_mode_label.visible = false
	add_child(_order_mode_label)

	# Transient toast just below the order-mode indicator, for brief one-off feedback
	# (e.g. the form-up distribution cycle hotkey). Auto-hides after a moment; see flash_message().
	_flash_label = Label.new()
	_flash_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_flash_label.position = Vector2(-120, 104)
	_flash_label.custom_minimum_size = Vector2(240, 0)
	_flash_label.grow_horizontal = Control.GROW_DIRECTION_BOTH   # long words stay in the middle
	_flash_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_flash_label.add_theme_font_size_override("font_size", 15)
	_flash_label.add_theme_color_override("font_color", Color(0.55, 0.95, 0.65))
	_flash_label.visible = false
	add_child(_flash_label)

	# Persistent slow-motion indicator, below the flash toast. Hidden at normal speed;
	# F5 cycles SLOWMO_PRESETS, F8 FAST_PRESETS, and each shows/updates this so a reviewer always knows the
	# current tick speed at a glance, not just at the moment of the keypress.
	_slowmo_label = Label.new()
	_slowmo_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_slowmo_label.position = Vector2(-90, SLOWMO_TOP)
	_slowmo_label.custom_minimum_size = Vector2(180, 0)
	_slowmo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_slowmo_label.add_theme_font_size_override("font_size", 16)
	_slowmo_label.add_theme_color_override("font_color", Color(0.55, 0.85, 1.0))
	_slowmo_label.visible = false
	add_child(_slowmo_label)

	# Persistent fog-of-war indicator, below the slow-motion one: fog hides units, so the
	# player needs a standing reminder that an empty-looking field may not be empty.
	# Placed 24 px below _slowmo_label (font size 16 plus 8 px layout gap).
	# Shown/hidden by _sync_fog_label from Settings.changed.
	_fog_label = Label.new()
	_fog_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_fog_label.position = Vector2(-90, _slowmo_label.position.y + FOG_BELOW_SLOWMO)
	_fog_label.custom_minimum_size = Vector2(180, 0)
	_fog_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_fog_label.add_theme_font_size_override("font_size", 16)
	_fog_label.add_theme_color_override("font_color", Color(0.85, 0.85, 0.7))
	_fog_label.text = "FOG OF WAR"
	_fog_label.visible = false
	add_child(_fog_label)

	# Menu button (top-right) gathering the global options that used to be
	# scattered across the HUD — restart, replay loading, and the edge-scroll
	# toggle. Its popup is PROCESS_MODE_ALWAYS so it stays usable while the
	# simulation is paused. Give the button an explicit width so its placement is
	# derived from that, not a font-metric-tuned magic offset.
	_menu_button = MenuButton.new()
	_menu_button.text = "☰ Menu"
	var menu_width := 120.0
	_menu_button.custom_minimum_size = Vector2(menu_width, 0)
	_menu_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_menu_button.position = Vector2(-menu_width - 6.0, 6)
	add_child(_menu_button)

	# Persistent tray toggle, beside the Menu button -- the unit card tray was previously
	# only reachable by digging into the ☰ menu's "Unit card tray" check item (still there,
	# and stays in sync with this button), with nothing on screen hinting it exists.
	_tray_toggle_btn = Button.new()
	_tray_toggle_btn.text = "Tray"
	_tray_toggle_btn.toggle_mode = true
	var tray_btn_width := 70.0
	_tray_toggle_btn.custom_minimum_size = Vector2(tray_btn_width, 0)
	_tray_toggle_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_tray_toggle_btn.position = Vector2(-menu_width - tray_btn_width - 12.0, 6)
	_tray_toggle_btn.tooltip_text = "Show/hide the unit card tray"
	_tray_toggle_btn.toggled.connect(func(pressed: bool):
		Settings.show_unit_card_tray = pressed)
	add_child(_tray_toggle_btn)

	var popup := _menu_button.get_popup()
	popup.process_mode = Node.PROCESS_MODE_ALWAYS   # usable while paused
	# "Restart Battle" works mid-fight, not just from the end-of-battle overlay;
	# it always starts a fresh LIVE battle (matching the overlay's "Fight Again").
	# "Restart Replay" instead rewinds the current playback to tick 0, so it's
	# only meaningful while watching a replay — disabled (greyed) in a live battle.
	popup.add_item("Restart Battle", MENU_RESTART)
	popup.add_item("Restart Replay", MENU_RESTART_REPLAY)
	popup.set_item_disabled(popup.get_item_index(MENU_RESTART_REPLAY),
			Replay.mode != Replay.Mode.PLAYBACK)
	popup.add_item("Load Replay…", MENU_LOAD)
	popup.add_separator()
	popup.add_check_item("Mouse-edge scroll", MENU_EDGE_SCROLL)
	popup.add_check_item("Sound effects", MENU_SFX)
	# Default split for a multi-unit drag-to-form-up (radio: pick one). The live mode can
	# also be cycled mid-battle with the form-up distribution hotkey.
	popup.add_separator("Form-up: split a line by…")
	for entry in _FORMUP_ENTRIES:
		popup.add_radio_check_item(entry["label"], entry["default_id"])
	# Which modes the Y-key cycles through (check to include, uncheck to skip).
	popup.add_separator("Form-up: Y-key cycles through…")
	for entry in _FORMUP_ENTRIES:
		popup.add_check_item(entry["label"], entry["cycle_id"])
	popup.add_separator()
	popup.add_check_item("Distance legend (map scale)", MENU_DISTANCE_LEGEND)
	popup.add_check_item("Order distance labels", MENU_ORDER_DISTANCE)
	popup.add_check_item("Unit speed labels", MENU_UNIT_SPEED)
	popup.add_check_item("Soldier IDs (selected unit, zoom in)", MENU_SOLDIER_IDS)
	popup.add_check_item("Engaged-soldier highlight", MENU_ENGAGED_HIGHLIGHT)
	popup.add_check_item("Position-anchor marker", MENU_POSITION_ANCHOR)
	popup.add_check_item("Combat state rings", MENU_COMBAT_STATE_RINGS)
	popup.add_check_item("Photo ground", MENU_PHOTO_GROUND)
	popup.add_check_item("Show frame rate", MENU_SHOW_FPS)
	popup.add_check_item("Performance graph overlay", MENU_PERFORMANCE_GRAPH)
	popup.add_check_item("Unit card tray", MENU_UNIT_CARD_TRAY)
	popup.add_check_item("Fog of war", MENU_FOG_OF_WAR)
	popup.add_separator("Frame rate corner…")
	for entry in _FPS_CORNER_ENTRIES:
		popup.add_radio_check_item(entry["label"], entry["id"])
	popup.add_separator("Orders, from the next battle on…")
	for reading in OrderCarriage.LABELS:
		popup.add_radio_check_item(OrderCarriage.LABELS[reading], MENU_ORDER_CARRIAGE + reading)
	popup.add_separator("You command, from the next battle on:")
	for part in YourCommand.LABELS:
		popup.add_radio_check_item(YourCommand.LABELS[part], MENU_YOUR_PART + part)
	popup.add_separator("Your general, next battle, if orders travel…")
	for stands in GeneralInRanks.LABELS:
		popup.add_radio_check_item(GeneralInRanks.LABELS[stands], MENU_GENERAL_STANDS + stands)
	popup.add_separator("Enemy general, next battle, if orders travel…")
	for stands in GeneralInRanks.LABELS:
		popup.add_radio_check_item(GeneralInRanks.LABELS[stands], MENU_ENEMY_GENERAL_STANDS + stands)
	popup.add_separator("Enemy general, from the next battle on…")
	popup.add_check_item("Claude plans his battle (your Claude Code)", MENU_MODEL_GENERAL)
	popup.add_item("Keybindings…", MENU_KEYBINDINGS)
	popup.add_item("Shortcuts… (?)", MENU_SHORTCUTS)
	popup.add_separator()
	# The only way back to the main menu from a battle that never auto-ends (drill mode
	# has no enemy to win against) — also handy as a plain "give up" from any other battle.
	popup.add_item("Quit to Main Menu", MENU_QUIT_TO_MENU)
	_sync_setting_toggles()
	# Battle._ready applies all_teams_control and parses Replay.map AFTER child
	# HUD._ready has run.
	# Re-sync setting toggles and the fog indicator one idle frame later once the parent
	# has finalized whether fog is active.
	_sync_setting_toggles.call_deferred()
	# Re-stamp the form-up labels now that the popup exists, in case set_team_factions()
	# was already called before _ready() ran (Battle hands factions over in its own _ready,
	# and node ready order isn't guaranteed). A no-op when team_factions is still empty.
	_refresh_form_up_menu_labels()
	popup.id_pressed.connect(_on_menu_id)
	# Keep the check items in sync if a setting changes elsewhere. Use a named
	# method (not a lambda) so the connection is tied to this node's lifetime and
	# torn down in _exit_tree() — otherwise it would dangle on the persistent
	# Settings autoload after reload_current_scene() frees this HUD.
	Settings.changed.connect(_sync_setting_toggles)
	# Keep the stance dropup labels in sync after a rebind (see _ctrl_bar_refresh_stance_popup).
	Settings.changed.connect(_ctrl_bar_refresh_stance_popup)
	# Counts physics steps for the frame-rate counter's tick-rate readout. A tree-level
	# signal, not tied to any one node's process mode, so it keeps counting even while paused
	# and needs no reference to the live Battle node.
	get_tree().physics_frame.connect(_on_physics_tick)

	# File picker for choosing a saved replay, plus an error popup for bad files.
	# Both stay responsive while the tree is paused (end-of-battle overlay).
	_load_dialog = FileDialog.new()
	_load_dialog.process_mode = Node.PROCESS_MODE_ALWAYS
	_load_dialog.access = FileDialog.ACCESS_USERDATA
	_load_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_load_dialog.filters = PackedStringArray(["*.json ; Replay files"])
	_load_dialog.title = "Load Replay"
	_load_dialog.size = Vector2i(640, 480)
	_load_dialog.file_selected.connect(_on_replay_chosen)
	add_child(_load_dialog)

	_error_dialog = AcceptDialog.new()
	_error_dialog.process_mode = Node.PROCESS_MODE_ALWAYS
	# Neutral default; each caller sets a context-specific title before popping it.
	_error_dialog.title = "Replay"
	add_child(_error_dialog)

	# A commit-mismatch warning survives reload_current_scene() (Replay is an autoload), so
	# it's shown here rather than at the call site that triggered playback -- covers every
	# entry point (Load Replay, Restart Replay, a main-menu picker) in one place, right after
	# the scene that will actually run the mismatched replay has loaded. One-shot: clear it
	# immediately so a later restart of the *same* file re-warns (still relevant), but this
	# particular _ready() doesn't loop back and show it again.
	if Replay.mode == Replay.Mode.PLAYBACK and Replay.last_load_sha_mismatch != "":
		var mismatched_sha := Replay.last_load_sha_mismatch
		Replay.last_load_sha_mismatch = ""
		_error_dialog.title = "Replay"
		_error_dialog.dialog_text = ("This replay was recorded on commit %s; this build is %s. " +
				"It should still play, but a game-logic change between them could cause a desync.") \
				% [mismatched_sha, BuildInfoRef.COMMIT_SHA]
		_error_dialog.popup_centered()

	# The spawn-layout mismatch (Replay.last_load_spawn_mismatch) is set by Battle._ready AFTER
	# it spawns -- which runs after this HUD._ready, since HUD is a child of Battle -- so it
	# isn't set yet here. Defer the check one idle frame, once Battle._ready has finished.
	if Replay.mode == Replay.Mode.PLAYBACK:
		_warn_spawn_layout_mismatch.call_deferred()

	# Offered on every exit that would otherwise silently discard an unsaved recording
	# (Quit to Main Menu, Return to Campaign) -- see _confirm_exit_with_unsaved_replay.
	_save_replay_dialog = ConfirmationDialog.new()
	_save_replay_dialog.process_mode = Node.PROCESS_MODE_ALWAYS
	_save_replay_dialog.title = "Save Replay?"
	_save_replay_dialog.dialog_text = "This battle hasn't been saved as a replay yet. Save it before leaving?"
	_save_replay_dialog.ok_button_text = "Save"
	_save_replay_dialog.add_button("Discard", true, "discard")
	_save_replay_dialog.confirmed.connect(_on_save_replay_confirmed)
	_save_replay_dialog.custom_action.connect(_on_save_replay_custom_action)
	add_child(_save_replay_dialog)

	# Rebindable order-mode hotkeys. Its own PROCESS_MODE_ALWAYS dialog so it's
	# usable while paused, like the other menu dialogs.
	_keybindings_dialog = preload("res://scripts/KeybindingsDialog.gd").new()
	add_child(_keybindings_dialog)

	# Read-only "every shortcut" reference, opened by ? or ☰ Menu → Shortcuts.
	_shortcuts_dialog = preload("res://scripts/ShortcutsOverlay.gd").new()
	add_child(_shortcuts_dialog)

	# Selected-unit info panel, centered on the left margin. The offsets are
	# derived from the panel's own min-height (not a hand-tuned magic number), and
	# grow_vertical = BOTH lets it expand symmetrically up and down as content grows
	# -- so it never clips past either screen edge. offset_left/offset_top/offset_bottom
	# are set directly (not via `position`) since this Control is anchored center-left
	# (anchor_top == anchor_bottom == 0.5): offset_top/offset_bottom are the true pixel
	# distances from that anchor line, while `position` resolves anchors against
	# whatever the parent size happens to be AT THE MOMENT it's set -- see
	# _clamp_info_panel()'s doc comment for how that bit every later per-frame
	# reposition. offset_top/offset_bottom are set once here to their at-rest values;
	# _clamp_info_panel() recomputes both together (via _info_panel_recenter) so the
	# panel stays centered on the same point as it grows or shrinks with content.
	_info_panel = PanelContainer.new()
	_info_panel.custom_minimum_size = PANEL_MIN
	_info_panel.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	_info_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_info_panel.offset_left = 14.0
	_info_panel.offset_top = -PANEL_MIN.y * 0.5
	_info_panel.offset_bottom = PANEL_MIN.y * 0.5
	add_child(_info_panel)

	_info_margin = MarginContainer.new()
	_info_margin.add_theme_constant_override("margin_left", 10)
	_info_margin.add_theme_constant_override("margin_right", 10)
	_info_margin.add_theme_constant_override("margin_top", 8)
	_info_margin.add_theme_constant_override("margin_bottom", 8)
	_info_panel.add_child(_info_margin)

	# The scroll layer between the margin and the content column is the panel's
	# height guard: _clamp_info_panel sizes it to the content while the content
	# fits, and pins it to the available viewport height (scrollbar shown) when
	# a tall stat sheet -- expanded characteristics plus a deep order tree on a
	# short window -- would otherwise grow the panel off either edge of the screen.
	_info_scroll = ScrollContainer.new()
	_info_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_info_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_info_margin.add_child(_info_scroll)

	_info_col = VBoxContainer.new()
	_info_col.add_theme_constant_override("separation", 2)
	_info_scroll.add_child(_info_col)

	_info = Label.new()
	_info.text = "No unit selected"
	_info_col.add_child(_info)

	_build_settings_panel()

	# The static-characteristics fold: a triangle toggle row (the order tree's own
	# expand/collapse idiom, same glyphs) over the static stat lines, collapsed by
	# default. Hidden entirely while no unit is shown.
	_chars_toggle = Button.new()
	_chars_toggle.flat = true
	_chars_toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_chars_toggle.add_theme_font_size_override("font_size", 13)
	_chars_toggle.text = "▸ Characteristics"
	_chars_toggle.visible = false
	_chars_toggle.pressed.connect(_on_chars_toggle)
	_info_col.add_child(_chars_toggle)

	_info_static = Label.new()
	_info_static.visible = false
	_info_col.add_child(_info_static)

	# Order-tree rows (see _rebuild_order_tree): rebuilt fresh each show_unit() call, right
	# below the stats block. Empty/hidden until a unit with a current_order is shown.
	_order_tree_box = VBoxContainer.new()
	_order_tree_box.add_theme_constant_override("separation", 1)
	_order_tree_box.visible = false
	_info_col.add_child(_order_tree_box)

	_sel_mgr = get_node_or_null("../SelectionManager")
	_build_ctrl_bar()
	_build_distance_legend()
	_build_fps_label()
	_build_performance_graph()
	_build_unit_card_tray()
	_clamp_info_panel()

	# End-of-battle overlay.
	_overlay = ColorRect.new()
	_overlay.color = Color(0, 0, 0, 0.6)
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.visible = false
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_overlay)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(center)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 18)
	center.add_child(box)

	_overlay_label = Label.new()
	_overlay_label.text = "Battle Over"
	_overlay_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay_label.add_theme_font_size_override("font_size", 48)
	box.add_child(_overlay_label)

	# A campaign-launched battle returns its result to the map instead of
	# restarting; "Fight Again"/"Load Replay" (which replace this battle) would strand
	# the campaign, so only offer Return + Watch Replay there. Safe to decide at _ready
	# (rather than in show_end): `active` is set before the battle scene loads and stays
	# fixed for the battle's whole lifetime — nothing toggles it mid-battle.
	if CampaignBattleRef.active:
		var ret := Button.new()
		ret.text = "⮐ Return to Campaign"
		ret.custom_minimum_size = Vector2(220, 44)
		ret.pressed.connect(_on_return_to_campaign)
		box.add_child(ret)
	else:
		var restart := Button.new()
		restart.text = "Fight Again"
		restart.custom_minimum_size = Vector2(180, 44)
		restart.pressed.connect(_on_restart)
		box.add_child(restart)

	# Replay the battle that just finished (re-runs the saved log).
	_watch_button = Button.new()
	_watch_button.text = "Watch Again" if Replay.mode == Replay.Mode.PLAYBACK else "Watch Replay"
	_watch_button.custom_minimum_size = Vector2(180, 44)
	_watch_button.pressed.connect(_on_watch_replay)
	box.add_child(_watch_button)

	# Open an older saved replay (not just the one that just finished). Hidden for a
	# campaign battle, whose only forward path is back to the map.
	if not CampaignBattleRef.active:
		var load_saved := Button.new()
		load_saved.text = "Load Replay…"
		load_saved.custom_minimum_size = Vector2(180, 44)
		load_saved.pressed.connect(_open_load_dialog)
		box.add_child(load_saved)


## Warn once, after Battle._ready has spawned, when a loaded replay's stamped spawn layout no
## longer matches this build's -- a genuine desync (orders target unit positions this build no
## longer produces), the harder counterpart to the commit_sha heads-up above. Deferred from
## _ready because Battle sets the flag after this HUD's own _ready (HUD is a child of Battle).
## One-shot: clear the flag so a restart of the same replay re-warns.
func _warn_spawn_layout_mismatch() -> void:
	if Replay.last_load_spawn_mismatch == "":
		return
	Replay.last_load_spawn_mismatch = ""
	_error_dialog.title = "Replay"
	_error_dialog.dialog_text = ("This replay was recorded against a different spawn layout " +
			"than this build produces (unit types or positions changed since it was recorded). " +
			"Its orders may target the wrong units, so the battle can desync.")
	_error_dialog.popup_centered()


func _exit_tree() -> void:
	# The engine's pace and tick rate are global, not scoped to this battle -- reset them
	# unconditionally so a battle freed mid-slow-mo (Quit to Main Menu, reload_current_scene(),
	# or a GUT test tearing down a live Battle) can't leak a slowed-down tick rate into the
	# next battle, the main menu, or a later test in the same headless process.
	SimClock.reset()

	# Settings is a persistent autoload; drop our connection so it doesn't
	# outlive this HUD (e.g. across reload_current_scene()).
	if Settings.changed.is_connected(_sync_setting_toggles):
		Settings.changed.disconnect(_sync_setting_toggles)
	if Settings.changed.is_connected(_ctrl_bar_refresh_stance_popup):
		Settings.changed.disconnect(_ctrl_bar_refresh_stance_popup)
	if get_tree() != null and get_tree().physics_frame.is_connected(_on_physics_tick):
		get_tree().physics_frame.disconnect(_on_physics_tick)


func _sync_setting_toggles() -> void:
	var popup := _menu_button.get_popup()
	popup.set_item_checked(popup.get_item_index(MENU_EDGE_SCROLL), Settings.edge_scroll)
	popup.set_item_checked(popup.get_item_index(MENU_SFX), Settings.sfx_enabled)
	# Radio-check the chosen default form-up distribution. Compare each item to the setting
	# directly (not e.g. `not depth`), so a table with any number of modes can't leave more
	# or fewer than exactly one item checked.
	for entry in _FORMUP_ENTRIES:
		popup.set_item_checked(popup.get_item_index(entry["default_id"]),
				Settings.form_up_dist_default == entry["mode"])
		popup.set_item_checked(popup.get_item_index(entry["cycle_id"]),
				Settings.form_up_dist_cycle.has(entry["mode"]))
		# Disable the cycle checkbox for whichever mode is the current battle default:
		# unchecking it would leave the default unreachable by the Y-key cycle, with no
		# feedback that it happened. Disabling it (rather than warning after the fact) makes
		# the inconsistency impossible instead of just visible.
		popup.set_item_disabled(popup.get_item_index(entry["cycle_id"]),
				Settings.form_up_dist_default == entry["mode"])
	# The default can also become excluded the other way: the player narrows the cycle to one
	# OTHER mode, then later switches the default radio to the excluded one. Guarantee the
	# current default is always in the cycle, and re-check its (now-disabled) box directly —
	# not via the Settings.changed signal this setter emits, since the very first call here
	# (from _ready, before the signal is connected) must also self-correct synchronously.
	if not Settings.form_up_dist_cycle.has(Settings.form_up_dist_default):
		var cycle: Array = Settings.form_up_dist_cycle.duplicate()
		cycle.append(Settings.form_up_dist_default)
		Settings.form_up_dist_cycle = SelectionManagerRef.FORM_UP_DIST_CYCLE.filter(
				func(m) -> bool: return cycle.has(m))
		for entry in _FORMUP_ENTRIES:
			popup.set_item_checked(popup.get_item_index(entry["cycle_id"]),
					Settings.form_up_dist_cycle.has(entry["mode"]))
	popup.set_item_checked(popup.get_item_index(MENU_DISTANCE_LEGEND),
			Settings.show_distance_legend)
	popup.set_item_checked(popup.get_item_index(MENU_ORDER_DISTANCE),
			Settings.show_order_distance)
	popup.set_item_checked(popup.get_item_index(MENU_UNIT_SPEED),
			Settings.show_unit_speed)
	popup.set_item_checked(popup.get_item_index(MENU_SOLDIER_IDS),
			Settings.show_soldier_ids)
	popup.set_item_checked(popup.get_item_index(MENU_ENGAGED_HIGHLIGHT),
			Settings.show_engaged_highlight)
	popup.set_item_checked(popup.get_item_index(MENU_POSITION_ANCHOR),
			Settings.show_position_anchor)
	popup.set_item_checked(popup.get_item_index(MENU_COMBAT_STATE_RINGS),
			Settings.show_combat_state_rings)
	popup.set_item_checked(popup.get_item_index(MENU_PHOTO_GROUND), Settings.photo_ground)
	for reading in OrderCarriage.LABELS:
		popup.set_item_checked(popup.get_item_index(MENU_ORDER_CARRIAGE + reading),
				Settings.order_carriage == reading)
	for part in YourCommand.LABELS:
		popup.set_item_checked(popup.get_item_index(MENU_YOUR_PART + part), Settings.your_part == part)
	for stands in GeneralInRanks.LABELS:
		popup.set_item_checked(popup.get_item_index(MENU_GENERAL_STANDS + stands),
				Settings.general_stands == stands)
		popup.set_item_checked(popup.get_item_index(MENU_ENEMY_GENERAL_STANDS + stands),
				Settings.enemy_general_stands == stands)
	popup.set_item_checked(popup.get_item_index(MENU_MODEL_GENERAL), Settings.model_general)
	popup.set_item_checked(popup.get_item_index(MENU_SHOW_FPS), Settings.show_fps)
	popup.set_item_checked(popup.get_item_index(MENU_PERFORMANCE_GRAPH), Settings.show_performance_graph)
	popup.set_item_checked(popup.get_item_index(MENU_UNIT_CARD_TRAY), Settings.show_unit_card_tray)
	var fog_checked: bool = Settings.fog_of_war
	var battle = get_parent()
	if battle != null and battle.has_method("is_fog_active"):
		fog_checked = battle.is_fog_active()
	popup.set_item_checked(popup.get_item_index(MENU_FOG_OF_WAR), fog_checked)
	_sync_fog_label()
	_tray_toggle_btn.set_pressed_no_signal(Settings.show_unit_card_tray)
	for entry in _FPS_CORNER_ENTRIES:
		popup.set_item_checked(popup.get_item_index(entry["id"]),
				Settings.fps_corner == entry["corner"])
	_sync_distance_legend_visibility()
	_sync_fps_label()
	_sync_performance_graph()
	_sync_unit_card_tray_visibility()


## Dispatch a Menu popup selection by its stable item id.
func _on_menu_id(id: int) -> void:
	# Dispatched via a table scan ahead of the match: match's case list is static, so it
	# can't loop over _FORMUP_ENTRIES the way this scan does -- one case per entry would
	# defeat the point of the table.
	for entry in _FORMUP_ENTRIES:
		if id == entry["default_id"]:
			# Settings.changed -> _sync_setting_toggles re-checks the radios.
			Settings.form_up_dist_default = entry["mode"]
			return
		if id == entry["cycle_id"]:
			_toggle_form_up_cycle(entry["mode"])
			return
	for entry in _FPS_CORNER_ENTRIES:
		if id == entry["id"]:
			# Settings.changed -> _sync_setting_toggles re-checks the radios and repositions
			# the label via _sync_fps_label.
			Settings.fps_corner = entry["corner"]
			return
	if OrderCarriage.LABELS.has(id - MENU_ORDER_CARRIAGE):
		Settings.order_carriage = id - MENU_ORDER_CARRIAGE
		return
	if YourCommand.LABELS.has(id - MENU_YOUR_PART):
		Settings.your_part = id - MENU_YOUR_PART
		return
	if GeneralInRanks.LABELS.has(id - MENU_GENERAL_STANDS):
		Settings.general_stands = id - MENU_GENERAL_STANDS
		return
	if GeneralInRanks.LABELS.has(id - MENU_ENEMY_GENERAL_STANDS):
		Settings.enemy_general_stands = id - MENU_ENEMY_GENERAL_STANDS
		return
	match id:
		MENU_MODEL_GENERAL:
			Settings.model_general = not Settings.model_general
		MENU_RESTART:
			_on_restart()
		MENU_RESTART_REPLAY:
			_on_restart_replay()
		MENU_LOAD:
			_open_load_dialog()
		MENU_EDGE_SCROLL:
			# Flip the setting; Settings.changed -> _sync_setting_toggles re-checks it.
			Settings.edge_scroll = not Settings.edge_scroll
		MENU_SFX:
			Settings.sfx_enabled = not Settings.sfx_enabled
		MENU_DISTANCE_LEGEND:
			# Settings.changed -> _sync_setting_toggles -> _sync_distance_legend_visibility,
			# same as every other menu toggle here.
			Settings.show_distance_legend = not Settings.show_distance_legend
		MENU_ORDER_DISTANCE:
			Settings.show_order_distance = not Settings.show_order_distance
		MENU_UNIT_SPEED:
			Settings.show_unit_speed = not Settings.show_unit_speed
		MENU_SOLDIER_IDS:
			Settings.show_soldier_ids = not Settings.show_soldier_ids
		MENU_ENGAGED_HIGHLIGHT:
			Settings.show_engaged_highlight = not Settings.show_engaged_highlight
		MENU_POSITION_ANCHOR:
			Settings.show_position_anchor = not Settings.show_position_anchor
		MENU_COMBAT_STATE_RINGS:
			Settings.show_combat_state_rings = not Settings.show_combat_state_rings
		MENU_PHOTO_GROUND:
			Settings.photo_ground = not Settings.photo_ground
		MENU_SHOW_FPS:
			Settings.show_fps = not Settings.show_fps
		MENU_PERFORMANCE_GRAPH:
			Settings.show_performance_graph = not Settings.show_performance_graph
		MENU_UNIT_CARD_TRAY:
			Settings.show_unit_card_tray = not Settings.show_unit_card_tray
		MENU_FOG_OF_WAR:
			if not _toggle_fog():
				_sync_setting_toggles()
		MENU_KEYBINDINGS:
			_keybindings_dialog.popup_centered()
		MENU_SHORTCUTS:
			_shortcuts_dialog.popup_centered()
		MENU_QUIT_TO_MENU:
			_on_quit_to_menu()


func _toggle_form_up_cycle(mode: int) -> void:
	var enabled: Array = Settings.form_up_dist_cycle.duplicate()
	if enabled.has(mode):
		# The menu item is disabled for the current default (see _sync_setting_toggles), so
		# this normally can't fire for it; guard anyway since it's cheap and keeps the
		# invariant (default stays reachable by Y) true regardless of how this is reached.
		if mode == Settings.form_up_dist_default:
			_sync_setting_toggles()
			return
		enabled.erase(mode)
		# Keep at least one mode so the UI and Y-key behavior stay consistent.
		# (An empty cycle falls back silently to all modes in SelectionManager,
		# which would leave the checkboxes unchecked while Y still cycles both.)
		if enabled.is_empty():
			_sync_setting_toggles()   # Godot already auto-toggled before id_pressed; restore the checkbox
			return
	else:
		enabled.append(mode)
	# Rebuild in canonical order so the Y-key sequence is predictable regardless of
	# the order modes were checked/unchecked.
	Settings.form_up_dist_cycle = SelectionManagerRef.FORM_UP_DIST_CYCLE.filter(
			func(m) -> bool: return enabled.has(m))


const _TICK_RATE_SAMPLE_SECONDS := 1.0
# Fixed real-time cadence for perf-graph samples, decoupled from render frame rate: sampling
# every _process() call would shrink the graph's effective rolling window to
# history_size / fps seconds (e.g. ~0.2s at 300 fps) instead of a consistent multi-second span.
const _PERF_GRAPH_SAMPLE_SECONDS := 0.1


func _process(delta: float) -> void:
	_update_distance_legend()
	_tick_rate_window += delta
	if _tick_rate_window >= _TICK_RATE_SAMPLE_SECONDS:
		_live_tick_rate = _tick_count / _tick_rate_window
		_tick_count = 0
		_tick_rate_window = 0.0
		# Piggyback the tray's live-battle refresh on the same once-a-second cadence: casualties,
		# routs, and reinforcements otherwise only surface when an unrelated Settings toggle fires.
		_sync_unit_card_tray_visibility()
	_update_fps_label()
	_perf_graph_sample_window += delta
	if _perf_graph_sample_window >= _PERF_GRAPH_SAMPLE_SECONDS:
		_perf_graph_sample_window = 0.0
		_sample_performance_graph()


func _on_physics_tick() -> void:
	_tick_count += 1


func _unhandled_input(event: InputEvent) -> void:
	# P toggles active pause: the sim freezes but selection and camera stay
	# live (they run as PROCESS_MODE_ALWAYS), so orders can be queued while paused
	# and apply on resume. Disabled once the end-of-battle overlay is up.
	if _is_pause_keypress(event) and not _overlay.visible:
		_toggle_pause()
	elif _is_shortcuts_keypress(event) and not _overlay.visible:
		_shortcuts_dialog.popup_centered()
		get_viewport().set_input_as_handled()
	elif _is_tray_toggle_keypress(event):
		Settings.show_unit_card_tray = not Settings.show_unit_card_tray
		get_viewport().set_input_as_handled()
	elif _is_slowmo_keypress(event):
		_cycle_slowmo(event.shift_pressed)   # Shift+F5: cycle the other way (parallels Shift+Y)
		get_viewport().set_input_as_handled()
	elif _is_fast_keypress(event):
		_cycle_fast(event.shift_pressed)
		get_viewport().set_input_as_handled()
	elif _is_fog_toggle_keypress(event):
		_toggle_fog()
		get_viewport().set_input_as_handled()


## Shift+/ produces "?" on a standard layout; physical_keycode (the / key) keeps the
## binding layout-independent, like the pause/edge-scroll keys. Same shape as
## _is_pause_keypress -- Shift carries the second meaning of an otherwise-plain key.
func _is_shortcuts_keypress(event: InputEvent) -> bool:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return false
	return event.physical_keycode == KEY_SLASH and event.shift_pressed


## F1 toggles the unit card tray. NOT Tab: Tab is Godot's own built-in ui_focus_next action,
## consumed by GUI input handling on whatever Control currently holds keyboard focus (every
## HUD Button defaults to FOCUS_ALL, so clicking almost any HUD button -- including the Tray
## button itself -- would leave it focused and hijack the next Tab press for UI navigation
## instead of _unhandled_input ever seeing it). Every single letter is already a stance/order
## hotkey or a fixed WASD/arrow camera-pan key (see Settings.gd's own "next unclaimed key"
## notes for that scarcity), and function keys are otherwise unused in this project, so F1
## is both free and immune to Godot's built-in UI action bindings. Uses physical_keycode for
## the same layout-independence as the pause/shortcuts keys above.
func _is_tray_toggle_keypress(event: InputEvent) -> bool:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return false
	return event.physical_keycode == KEY_F1


func _is_pause_keypress(event: InputEvent) -> bool:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return false
	# P toggles pause; Shift+Space does too (plain Space is reserved for the
	# hold-to-show-orders overlay, so it must carry Shift to mean "pause"). Use
	# physical_keycode so the binding is layout-independent and unaffected by the
	# held modifier. Shift+Space is used rather than Ctrl+Space because macOS
	# reserves Ctrl+Space for input-source switching, so it never reaches the app.
	if event.physical_keycode == KEY_P:
		return true
	return event.physical_keycode == KEY_SPACE and event.shift_pressed


func _toggle_pause() -> void:
	var paused: bool = not get_tree().paused
	get_tree().paused = paused
	_paused_label.visible = paused
	get_viewport().set_input_as_handled()


## F5 cycles slow-motion presets forward (100% -> 50% -> 25% -> 10% -> 100%, wrapping);
## Shift+F5 cycles backward (see the shift branch in _unhandled_input). F5 is free: every
## letter and the whole punctuation row are already order/formation hotkeys (see
## Settings.gd's DEFAULT_ORDER_BINDINGS comments on key scarcity), and F1-F4 are already
## claimed (tray toggle, multiple_engage, march_to_contact, brace). Uses physical_keycode
## for the same layout-independence as the pause/shortcuts/tray-toggle keys above.
func _is_slowmo_keypress(event: InputEvent) -> bool:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return false
	return event.physical_keycode == KEY_F5


func _cycle_slowmo(reverse: bool = false) -> void:
	var size: int = SLOWMO_PRESETS.size()
	_slowmo_index = (_slowmo_index - 1 + size) % size if reverse \
		else (_slowmo_index + 1) % size
	var new_scale: float = SLOWMO_PRESETS[_slowmo_index]
	if _fast_index != 0:
		_fast_index = 0
		SimClock.watch_at(1.0)
	_go_slowly(new_scale)
	_update_slowmo_label()
	flash_message("Speed: %d%%" % roundi(new_scale * 100.0))


func _go_slowly(new_scale: float) -> void:
	# The battle records the pace of each tick it runs, so a replay keeps to it
	# (Battle._physics_process), and is watched slowly by running fewer ticks a second.
	if Replay.mode == Replay.Mode.PLAYBACK:
		SimClock.watch_at(new_scale)
	else:
		SimClock.fight_at(new_scale)


## F8 steps through 100%, 200% and 400%; with Shift, the other way.
func _is_fast_keypress(event: InputEvent) -> bool:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return false
	return event.physical_keycode == KEY_F8


func _cycle_fast(reverse: bool = false) -> void:
	if _slowmo_index != 0:
		_slowmo_index = 0
		_go_slowly(1.0)
	_fast_index = posmod(_fast_index + (-1 if reverse else 1), FAST_PRESETS.size())
	SimClock.watch_at(FAST_PRESETS[_fast_index])
	_update_slowmo_label()
	flash_message("Speed: %d%%" % roundi(FAST_PRESETS[_fast_index] * 100.0))


## F7 toggles fog of war. F1-F6 are claimed (tray toggle, multiple_engage, march_to_contact,
## brace, slow motion, flanking_maneuver -- see Settings.gd's DEFAULT_ORDER_BINDINGS notes
## on key scarcity), so F7 is the next free function key; physical_keycode for the same
## layout-independence as the other function-key toggles above.
func _is_fog_toggle_keypress(event: InputEvent) -> bool:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return false
	return event.physical_keycode == KEY_F7


## Flip Settings.fog_of_war (persisted, like the Menu check item). Fog hides
## units, so an unannounced switch would read as units vanishing. Refused wherever
## Battle.is_fog_active() answers from something other than the live setting: during
## playback it answers from the recording, and under all-teams control it forces fog
## off because the tester drives both armies. Flipping the setting in either case
## changes nothing on screen while the toast claims it did, and the flip persists into
## the next ordinary battle.
## Fog now affects AI/order targeting too (Battle.ai_team_perceives), not just rendering, so
## a mid-battle toggle genuinely can change what the sim does next. A replay still stays
## deterministic despite that: Battle._on_settings_changed records every RECORD-mode toggle
## into Replay's own per-tick fog track (Replay.record_fog_change), and playback re-applies
## it at the identical tick (Battle._physics_process reads Replay.fog_for_tick(_tick) and
## writes _recorded_fog_of_war, which is_fog_active() then answers from during playback) --
## so the toggle itself is part of the recorded input, the same way an order is.
## Returns true if applied, false if refused.
func _toggle_fog() -> bool:
	if Replay.mode == Replay.Mode.PLAYBACK:
		flash_message("Fog of war is fixed by the recording during playback")
		return false
	var battle = get_parent()
	if battle != null and battle.get("all_teams_control") == true:
		flash_message("Fog of war stays off while you control both armies")
		return false
	Settings.fog_of_war = not Settings.fog_of_war
	flash_message("Fog of war: %s" % ("on" if Settings.fog_of_war else "off"))
	return true


## Show the standing "FOG OF WAR" indicator exactly while fog is effectively active.
## When all-teams control is on, fog is disabled in Battle._tick_fog, so the indicator
## stays hidden.
func _sync_fog_label() -> void:
	if _fog_label == null:
		return
	var battle = get_parent()
	var all_teams: bool = battle != null and battle.get("all_teams_control") == true
	var fog_on: bool = Settings.fog_of_war
	if battle != null and battle.has_method("is_fog_active"):
		fog_on = battle.is_fog_active()
	_fog_label.visible = fog_on and not all_teams


func _update_slowmo_label() -> void:
	_slowmo_label.visible = _slowmo_index != 0 or _fast_index != 0
	if _fast_index != 0:
		_slowmo_label.text = "⏩ %d%% SPEED" % roundi(FAST_PRESETS[_fast_index] * 100.0)
	elif _slowmo_label.visible:
		_slowmo_label.text = "🐢 %d%% SPEED" % roundi(SLOWMO_PRESETS[_slowmo_index] * 100.0)


func show_unit(u, group_count: int) -> void:
	if u == null or not is_instance_valid(u):
		clear_unit()
		return
	_shown_unit_uid = u.uid
	var extra: String = "" if group_count <= 1 else "  (+%d more)" % (group_count - 1)
	var kind: String
	if u.is_cavalry:
		kind = "Cavalry"
	elif u.anti_cavalry:
		kind = "Spearmen"
	elif u.is_ranged:
		kind = "Archers"
	else:
		kind = "Infantry"
	# One semantic item per line: the panel reads top-to-bottom as a stat sheet and
	# stays narrow (the point of the split), instead of packing unrelated stats
	# abreast and stretching the panel to the widest packed row.
	var lines: Array = ["%s%s" % [u.unit_name, extra]]
	lines.append("Type: %s" % kind)
	lines.append("Commander: %s" % OfficerRank.title_for(u))
	lines.append("Soldiers: %d / %d" % [u.soldiers, u.max_soldiers])
	lines.append("Morale: %d (%s)" % [int(u.morale), u.morale_ladder_name()])
	if u.combat_status_name() != "not_in_combat":
		lines.append("Combat: %s" % u.combat_status_name().replace("_", " ").capitalize())
	lines.append("Fatigue: %d%%" % int(u.fatigue))
	if u.cohesion < 1.0:
		lines.append("Cohesion: %d%%" % mini(roundi(u.cohesion * 100.0), 99))
	if u.training > 0.0:
		lines.append("Training: %d%%" % clampi(roundi(u.training * 100.0), 1, 100))
	lines.append("Formation: %s" % formation_caption(u, u.formation_mode))
	lines.append("Width: %s" % UnitFormation.files_label_for_unit(u, UnitFormation.frontage(u)))
	lines.append("Order: %s" % u.order_summary())
	var battle: Node = get_parent()
	var at_signal: String = battle.signal_words(u) if battle != null and battle.has_method("signal_words") else ""
	if at_signal != "":
		lines.append("At the signal: %s" % at_signal)
	# The side's faction identity and its named historical doctrine, present only when this
	# battle was told one -- absent entirely otherwise, matching the "Cohesion"/"Training"
	# lines above that only appear when they apply. Faction.get_strategy_name is a display
	# label for the side's doctrine, not a behavioral switch; Battle.ai_doctrine is what
	# actually drives the enemy AI. Below the live-state block deliberately: the panel clamps
	# to the space above the per-unit settings and scrolls past it, so the lines a player
	# reads every few seconds (Formation/Width/Order) stay above the fold, and the two that
	# never change once the battle starts are the ones that fall below it on a short window.
	var faction_id: int = faction_for_team(u.team)
	if faction_id != FactionRef.NONE:
		lines.append("Faction: %s" % FactionRef.get_faction_name(faction_id))
		lines.append("Doctrine: %s" % FactionRef.get_strategy_name(faction_id))
	# Battle AI phase 4 (docs/battle-ai-design.md): a delegated unit's period-flavored
	# subcommander rank, resolved from the player's own doctrine profile at delegation time
	# (Unit.subcommander_rank_title). Absent entirely for a non-delegated unit, matching the
	# "Cohesion"/"Training" lines above that only appear when they apply.
	if u.is_delegated():
		lines.append("Led by your general (%s)" % u.subcommander_rank_title if u.player_group_id == OwnGeneral.GROUP \
				else "Delegated to: %s (Group %d)" % [u.subcommander_rank_title, u.player_group_id])
	lines.append(_dynamic_stats(u))
	_info.text = "\n".join(lines)
	# The static characteristics live behind the fold; the toggle row appears
	# whenever a unit is shown, the block itself only while expanded.
	_info_static.text = _static_stats(u)
	_chars_toggle.visible = true
	_sync_chars_fold()
	# Per-unit settings: reflect the FIRST selected unit's own values (u, per the
	# group_count/"+N more" convention above); a toggle/click applies to every selected unit
	# (see SelectionManager.set_selected_walk_advance/set_selected_reform_before_move/
	# cycle_selected_file_major_reform_mode). set_pressed_no_signal avoids re-firing
	# `toggled` (and issuing a redundant order) just from syncing the display to a
	# newly-shown unit; the cycle button has no such signal to guard since its own label
	# is just resynced text, not a pressed-state that would echo back an order.
	_walk_advance_check.visible = true
	_walk_advance_check.set_pressed_no_signal(u.walk_advance)
	_reform_before_move_check.visible = true
	_reform_before_move_check.set_pressed_no_signal(u.reform_before_move)
	_press_in_check.visible = true
	show_press_in(u.behind_the_fight == BehindTheFight.Way.PRESS_ON)
	show_officers_task(u)
	_file_major_reform_btn.visible = true
	_file_major_reform_btn.text = "Reform: %s" \
			% _REFORM_MODE_NAMES.get(u.file_major_reform_mode, "?")
	_rebuild_order_tree(u)
	if _ctrl_bar != null:
		_ctrl_bar.visible = true
		_settings_panel_raise()
		_tray_raise()
		_ctrl_bar_update_formation(u)
		_ctrl_bar_update_reform(u)
		_ctrl_bar_update_stance(_sel_mgr.get_armed_mode() if _sel_mgr != null else 0)
		update_group_attack_mode(_sel_mgr.get_group_attack_mode() if _sel_mgr != null else 0)
		update_explicatio(_sel_mgr.get_explicatio_summary() if _sel_mgr != null else "")
		update_duplicatio(_sel_mgr.duplicatio_march if _sel_mgr != null
				else DuplicatioMarch.Reading.WALK)
	_clamp_info_panel()


func clear_unit() -> void:
	_shown_unit_uid = -1
	_info.text = "No unit selected"
	_chars_toggle.visible = false
	_info_static.visible = false
	_walk_advance_check.visible = false
	_reform_before_move_check.visible = false
	_press_in_check.visible = false
	_officers_task_btn.visible = false
	_file_major_reform_btn.visible = false
	_rebuild_order_tree(null)
	if _ctrl_bar != null:
		_ctrl_bar.visible = false
		_settings_panel_lower()
		_tray_lower()
	_clamp_info_panel()


## Export the current player-visible HUD readout state for state-dump verification (see DemoState).
func hud_state() -> Dictionary:
	return {
		"shown_unit_uid": _shown_unit_uid if _shown_unit_uid >= 0 else null,
		"info_text": _info.text if _info != null else "",
		"formation_text": _ctrl_formation_btn.text.replace(" ▾", "") if _ctrl_formation_btn != null else "",
		"stance_text": _ctrl_stance_btn.text.replace(" ▾", "") if _ctrl_stance_btn != null else "",
		"order_mode_text": _order_mode_label.text if _order_mode_label != null and _order_mode_label.visible else "",
		"paused": _paused_label.visible if _paused_label != null else false,
		"ctrl_bar_visible": _ctrl_bar.visible if _ctrl_bar != null else false,
	}


## The cold a unit's men have to be in, in degrees of muscle warmth lost, before its panel says so: 1% of their strength.
const COLD_SHOWN_C := 0.2

# Selected-unit acceleration readout: the change per second of the shown unit's mean
# soldier speed, sampled once per physics tick (so the derivative reads in sim time,
# holding its last value while the game is paused). Keyed by unit uid so switching
# the shown unit reseeds instead of differencing across two different regiments.
# Display-only state -- nothing in the simulation reads it.
var _accel_uid: int = -1
var _accel_prev_mps: float = 0.0
var _accel_prev_frame: int = -1
var _accel_mps2: float = 0.0


## The LIVE tail of the stat block: per-soldier hit points (mean, spread, and the
## type's full-health value), the ordered gait with this unit's own pace for it,
## and the block's live mean soldier speed and its acceleration -- the lines that
## change as the unit marches and fights, so they stay visible above the
## characteristics fold. One semantic item per line; speeds render in metric via
## DistanceLegend, per the units convention -- no raw world-unit number reaches
## the player.
func _dynamic_stats(u) -> String:
	var profile: Dictionary = u.combat_profile()
	# Far from every foe a unit has no men of its own to read, and goes at one pace.
	var far: bool = u.tier == FormationTier.FAR
	var hp: Vector2 = TierTransition.far_health(u) if far else UnitStats.mean_sd_positive(u._sim_soldier_hp)
	var mean_mps: float = DistanceLegend.mps_for_world_speed(
			u.current_speed if far else UnitStats.mean_body_speed(u._sim_body_vel, u._sim_soldier_hp),
			BattleRef.WORLD_UNITS_PER_METER, BattleRef.SPEED_SCALE)
	_track_accel(u, mean_mps)
	var gait: int = u.ordered_gait()
	var gait_text: String = "Auto"
	if gait >= 0:
		var gait_mps: float = DistanceLegend.mps_for_world_speed(
				u.gait_pace(gait), BattleRef.WORLD_UNITS_PER_METER, BattleRef.SPEED_SCALE)
		gait_text = "%s (%s)" % [UnitRef.GAIT_NAMES.get(gait, "Auto"),
				DistanceLegend.speed_label_text(gait_mps)]
	# Stamina: the living men's pool (a fallen man's entry is compacted out at the reap),
	# or the far tier's single aggregate scalar with no spread. Zero is a real stamina
	# value, so mean_sd_living reads it while filtering dead bodies awaiting the reap.
	var stamina: Vector2 = Vector2(u.mean_soldier_stamina(), 0.0) \
			if far else UnitStats.mean_sd_living(
					u._sim_soldier_stamina, u._sim_soldier_hp)
	if not far and u._sim_soldier_stamina.is_empty():
		stamina = Vector2(profile["max_stamina"], 0.0)   # bodies not seeded yet
	var cold: float = ColdWater.mean(u)
	var cold_line: Array = [] if cold < COLD_SHOWN_C \
			else ["Cold: %d%% weaker" % roundi(100.0 * (1.0 - ColdWater.strength(cold)))]
	return "\n".join(cold_line + [
		"HP per man: %.0f ±%.0f of %.0f" % [hp.x, hp.y, profile["max_health"]],
		"Stamina per man: %.0f ±%.0f of %.0f" % [stamina.x, stamina.y, profile["max_stamina"]],
		"Gait: %s" % gait_text,
		"Speed: %s" % DistanceLegend.speed_label_text(mean_mps),
		# Snap sub-display-precision values to zero so the readout can't show "-0.0".
		"Accel: %+.1f m/s²" % (0.0 if absf(_accel_mps2) < 0.05 else _accel_mps2),
	])


## The STATIC unit characteristics -- attack/defense, the panoply item, body mass,
## and the weapon/shield/mount rows: fixed for the battle's whole lifetime, so they
## sit behind the collapsed-by-default Characteristics fold. One semantic item per
## line; the weapon/shield/mount rows each stay whole (one ITEM with its
## attributes). All masses report in absolute kilograms, never the sim's relative
## contact scalar -- the units convention applied to mass.
func _static_stats(u) -> String:
	var profile: Dictionary = u.combat_profile()
	var weapon: Weapon = LoadoutRegistry.weapon(u.weapon_type_id)
	var shield: Shield = LoadoutRegistry.shield(u.shield_type_id)
	var armor: Armor = LoadoutRegistry.armor(u.armor_type_id)
	var mount: Mount = LoadoutRegistry.mount(u.mount_type_id)
	# The armor line is the panoply ITEM (name + its stats), like the weapon/shield
	# rows below — the shown percentage is profile["armour"], the value combat
	# actually uses, which the registry type resolves. An unknown armor id falls
	# back to the bare percentage so the effective protection always shows.
	var armor_line: String = "Armour: %d%%" % roundi(profile["armour"] * 100.0)
	if armor != null:
		armor_line = "%s: protection %d%%, %.0f kg" % [armor.display_name,
				roundi(profile["armour"] * 100.0), armor.weight_kg]
	var lines: Array = [
		"Attack: %d" % u.attack,
		"Defense: %d" % u.defense,
		armor_line,
		"Body mass: %.0f kg" % profile["body_mass_kg"],
		"%s: reach %.1f m, lethality %.2f" % [weapon.display_name, weapon.reach_m,
				weapon.lethality],
		"%s: block %d%%, arc %d°" % [shield.display_name,
				roundi(shield.block_value * 100.0), roundi(shield.arc_deg)],
	]
	# The mount is a real interned type even on foot (MOUNT_NONE), shown uniformly
	# like SHIELD_NONE's "Unshielded" row; only an unknown id drops the line. Its
	# mass reports the animal's real kilograms (absolute, like the body-mass line),
	# never the sim's relative contact scalar.
	if mount != null:
		lines.append("%s: %.0f kg, pace %.1f m/s" % [mount.display_name,
				mount.mass_kg, mount.top_speed_mps])
	return "\n".join(lines)


## Flip the characteristics fold and reapply it.
func _on_chars_toggle() -> void:
	_chars_expanded = not _chars_expanded
	_sync_chars_fold()
	_clamp_info_panel()


## Apply the current fold state: the toggle's triangle glyph mirrors the order
## tree's expand/collapse idiom, and the static block shows only while expanded
## AND a unit is on display (the toggle itself is hidden by clear_unit).
func _sync_chars_fold() -> void:
	_chars_toggle.text = "▾ Characteristics" if _chars_expanded else "▸ Characteristics"
	_info_static.visible = _chars_expanded and _chars_toggle.visible


## Info-panel checkbox handler: write walk_advance on the whole current selection.
func _on_walk_advance_toggled(pressed: bool) -> void:
	if _sel_mgr != null:
		_sel_mgr.set_selected_walk_advance(pressed)


## Info-panel checkbox handler: have the whole current selection press in among friends who fight across
## its way, or wait behind them.
func _on_press_in_toggled(pressed: bool) -> void:
	if _sel_mgr != null:
		_sel_mgr.set_selected_press_in(pressed)


## Show in the checkbox whether the shown unit presses in, without ordering it.
func show_press_in(press_in: bool) -> void:
	_press_in_check.set_pressed_no_signal(press_in)


## Info-panel checkbox handler: write reform_before_move on the whole current
## selection, and keep the ctrl bar's own quick-toggle button in sync with it.
func _on_reform_before_move_toggled(pressed: bool) -> void:
	if _sel_mgr != null:
		_sel_mgr.set_selected_reform_before_move(pressed)
	if _ctrl_reform_btn != null:
		_ctrl_reform_btn.set_pressed_no_signal(pressed)


## Info-panel button handler: cycle file_major_reform_mode (File-major -> Row-major -> Auto
## -> File-major) on the whole current selection -- a 3-value mode doesn't fit a checkbox,
## so this button click-to-cycles instead, mirroring the control bar's own quick-toggle
## buttons. The button's own label is resynced from the live unit every frame by show_unit(),
## so there's nothing to update here beyond issuing the order.
func _on_file_major_reform_pressed() -> void:
	if _sel_mgr != null:
		_sel_mgr.cycle_selected_file_major_reform_mode()


## Show what `u`'s officer was told (OfficersTask), where one of the player's officers leads it.
func show_officers_task(u) -> void:
	_officers_task_btn.visible = u.is_delegated() and u.player_group_id != OwnGeneral.GROUP
	_officers_task_btn.text = "Their officer: %s" % OfficersTask.NAMES[u.officers_task]


## Advance the acceleration sample toward this tick's mean speed. Same-tick repeat
## calls (the HUD refreshes every rendered frame, physics ticks come slower) keep
## the last derivative; a different unit reseeds it to zero.
func _track_accel(u, mean_mps: float) -> void:
	var frame: int = Engine.get_physics_frames()
	if u.uid != _accel_uid:
		_accel_uid = u.uid
		_accel_prev_mps = mean_mps
		_accel_prev_frame = frame
		_accel_mps2 = 0.0
		return
	if frame == _accel_prev_frame:
		return
	var dt: float = float(frame - _accel_prev_frame) / float(Replay.PHYSICS_TPS)
	_accel_mps2 = (mean_mps - _accel_prev_mps) / dt
	_accel_prev_mps = mean_mps
	_accel_prev_frame = frame


# --- Order-tree display (docs/atomic-order-decomposition-design.md, "HUD: the tree
# renders naturally") ---------------------------------------------------------------
# The stats panel's plain "Order: <order_summary()>" line above stays exactly as it was --
# it's the human-readable one-liner ("Attacking X", "Wheeling", ...) and doesn't touch Order
# state directly. This section renders the actual order tree underneath it: current_order's
# own describe() as the top row, its children (if any) indented recursively, the leaf
# Unit._think is actually driving highlighted, and a collapse toggle on any composite node.
# A leaf-only current_order (no children -- the common case today) is just that one row, with
# no toggle and no indentation: the tree adds nothing visible beyond the single top row until
# an order actually decomposes.

## Flattens the order tree rooted at `order` into display rows, depth-first pre-order: each
## row is {"order": Order, "depth": int, "path": String, "has_children": bool, "order_index": int}. `path` is a
## dot-joined chain of child indices from the root ("0", "0.1", "0.1.0", ...) -- a stable key
## into `expanded` that survives the per-frame rebuild _rebuild_order_tree does (unlike the
## transient Order/Control instances). A composite node collapsed in `expanded` stops the
## walk there -- its children are omitted from the returned rows entirely, not just hidden.
## Pure and UI-free so it's directly unit-testable against plain Order trees.
func _order_tree_rows(order, expanded: Dictionary, depth: int = 0, path: String = "0", order_index: int = 0) -> Array:
	if order == null:
		return []
	var has_children: bool = not order.children.is_empty()
	var rows: Array = [{"order": order, "depth": depth, "path": path, "has_children": has_children, "order_index": order_index}]
	if has_children and expanded.get(path, true):
		for i in order.children.size():
			rows.append_array(_order_tree_rows(order.children[i], expanded, depth + 1, "%s.%d" % [path, i], order_index))
	return rows


## Snapshot of exactly what a row list would render: for each row, the path (which already
## encodes the owning unit's instance id -- see the root_path built in _rebuild_order_tree --
## so a change of selected unit always changes the signature), whether it shows a toggle vs a
## blank gap, its describe() text, and whether it's highlighted as the active leaf. Two calls
## that produce equal signatures render identically, so _rebuild_order_tree can skip rebuilding
## the Controls entirely on the second call. Deliberately NOT keyed on Order instance identity:
## a leaf order being replaced by a new one that happens to describe() the same (same type,
## phase, guard) still renders identically, so treating that as "unchanged" is correct, not a
## missed update.
func _order_tree_row_signature(rows: Array, leaf) -> Array:
	var sig: Array = []
	for row: Dictionary in rows:
		var order = row["order"]
		sig.append([row["path"], row["has_children"], order.describe(), order == leaf, row.get("order_index", 0)])
	return sig


## Rebuilds the order-tree rows against `u.orders` -- called every time show_unit()/
## clear_unit() runs (SelectionManager._refresh_hud() drives that every frame for the selected
## unit), so the tree always reflects the live _active_child cursor and all queued orders.
## Actually tearing down and recreating the row Controls is skipped whenever the rows would render
## identically to last time (see _order_tree_row_signature): rebuilding on every one of those
## per-frame calls regardless of whether anything changed would queue_free() and recreate the
## expand/collapse toggle Buttons even when nothing about the tree changed. Skipping the rebuild
## when nothing changed keeps the toggle Buttons -- and every other row Control -- alive across
## those frames.
func _rebuild_order_tree(u) -> void:
	if u == null or not is_instance_valid(u) or u.current_order == null or u.orders.is_empty():
		if _order_tree_last_signature == null:
			return   # already empty/hidden from a previous call (or never built) -- nothing to do
		for row_node in _order_tree_box.get_children():
			row_node.queue_free()
		_order_tree_box.visible = false
		_order_tree_last_signature = null
		return
	var leaf = u.active_leaf()
	var rows: Array = []
	for i in u.orders.size():
		var root_path := "%d:%d" % [u.get_instance_id(), i]
		rows.append_array(_order_tree_rows(u.orders[i], _order_tree_expanded, 0, root_path, i))
	var signature := _order_tree_row_signature(rows, leaf)
	if signature == _order_tree_last_signature:
		return   # would render identically to what's already there -- keep the existing Controls
	_order_tree_last_signature = signature
	for row_node in _order_tree_box.get_children():
		# remove_child before queue_free, not queue_free alone: queue_free defers removal to
		# the end of THIS frame, so the old rows would still be in get_children() when the new
		# ones are add_child'ed two lines down -- a VBoxContainer showing both generations at
		# once for one frame (e.g. collapsing 3 rows to 1 would transiently render 4).
		_order_tree_box.remove_child(row_node)
		row_node.queue_free()
	_order_tree_box.visible = true
	for row: Dictionary in rows:
		_order_tree_box.add_child(_build_order_tree_row(row, leaf, u))


## One row: depth-indent spacer, an expand/collapse toggle for a composite node (a same-width
## blank spacer for a leaf, so every row's label lines up in the same column regardless of
## whether its siblings have children), the describe() label -- highlighted in the same
## amber _order_mode_label uses for "the order currently in effect" when `order` is the
## active leaf Unit._think is actually driving -- and a cancel button (✕) to delete the order
## from the queue.
func _build_order_tree_row(row: Dictionary, leaf, u = null) -> Control:
	var order = row["order"]
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 4)
	if row["depth"] > 0:
		var indent := Control.new()
		indent.custom_minimum_size = Vector2(row["depth"] * _ORDER_TREE_INDENT, 0)
		hbox.add_child(indent)
	if row["has_children"]:
		var toggle := Button.new()
		toggle.flat = true
		toggle.custom_minimum_size = Vector2(_ORDER_TREE_TOGGLE_WIDTH, 0)
		toggle.add_theme_font_size_override("font_size", 12)
		var path: String = row["path"]
		toggle.text = "▾" if _order_tree_expanded.get(path, true) else "▸"
		toggle.pressed.connect(_on_order_tree_toggle.bind(path))
		hbox.add_child(toggle)
	else:
		var toggle_gap := Control.new()
		toggle_gap.custom_minimum_size = Vector2(_ORDER_TREE_TOGGLE_WIDTH, 0)
		hbox.add_child(toggle_gap)
	var lbl := Label.new()
	lbl.add_theme_font_size_override("font_size", 13)
	var is_active_leaf: bool = order == leaf
	lbl.text = "▶ %s" % order.describe() if is_active_leaf else order.describe()
	if is_active_leaf:
		lbl.add_theme_color_override("font_color", _ORDER_TREE_ACTIVE_COLOR)
	hbox.add_child(lbl)

	var depth: int = int(row.get("depth", 0))
	if depth == 0:
		var cancel_btn := Button.new()
		cancel_btn.flat = true
		cancel_btn.text = "✕"
		cancel_btn.tooltip_text = "Cancel order"
		cancel_btn.add_theme_font_size_override("font_size", 11)
		cancel_btn.add_theme_color_override("font_color", Color(0.9, 0.4, 0.4))
		var order_idx: int = int(row.get("order_index", 0))
		cancel_btn.pressed.connect(_on_cancel_order_pressed.bind(u, order_idx))
		hbox.add_child(cancel_btn)

	return hbox


func _on_cancel_order_pressed(u, order_index: int) -> void:
	if _sel_mgr != null and _sel_mgr.has_selection():
		_sel_mgr.cancel_selected_order_at(order_index)
	elif u != null and is_instance_valid(u):
		u.cancel_order_at(order_index)
	if u != null and is_instance_valid(u):
		_rebuild_order_tree(u)


func _on_order_tree_toggle(path: String) -> void:
	_order_tree_expanded[path] = not _order_tree_expanded.get(path, true)


## Show the armed order mode. Empty text hides the indicator (default stance).
func set_order_mode(text: String, mode: int = BattleRef.OrderMode.NORMAL) -> void:
	if text == "":
		_order_mode_label.visible = false
	else:
		_order_mode_label.text = "Order: %s" % text
		_order_mode_label.visible = true
	_ctrl_bar_update_stance(mode)


## Briefly show a one-line toast, then auto-hide it. Used for transient feedback like the
## form-up distribution cycle. A fresh call supersedes any toast still showing (the newer
## text wins, so the older timer's hide is a no-op).
const FLASH_SECONDS := 1.3
func flash_message(text: String, seconds: float = FLASH_SECONDS) -> void:
	_flash_label.text = text
	_flash_label.visible = true
	_make_room_below_toast()
	# process_always so it ticks while the sim is paused (orders/cycles work paused too);
	# ignore_time_scale so a toast still hides after FLASH_SECONDS of real time even while
	# slow-motion is active, rather than lingering up to 10x longer at the slowest preset.
	var timer := get_tree().create_timer(seconds, true, false, true)
	timer.timeout.connect(_hide_flash.bind(text))


## Unit `uid`, called `who`, tells the player `what`. While what units have told him is still on the
## screen, the next one's words join it (WordsFromUnits); each line gives him FLASH_SECONDS more to read.
func hear(uid: int, who: String, what: String) -> void:
	var showing: String = _flash_label.text if _flash_label.visible else ""
	if showing == "" or showing != _from_units.text():
		_from_units = WordsFromUnits.new()
		_from_units.beside = showing
	_from_units.add(uid, who, what)
	var words: String = _from_units.text()
	flash_message(words, FLASH_SECONDS * (words.count("\n") + 1))


## Hide the toast unless a newer flash_message() has since replaced its text. Guarded against
## a freed label so a deferred timer can't touch this HUD after a scene reload.
func _hide_flash(text: String) -> void:
	if is_instance_valid(_flash_label) and _flash_label.text == text:
		_flash_label.visible = false
		_make_room_below_toast()


## Move the standing signs under the toast down past its lines after the first, and back once it goes.
func _make_room_below_toast() -> void:
	var more: int = _flash_label.text.count("\n") if _flash_label.visible else 0
	_slowmo_label.position.y = SLOWMO_TOP + more * _flash_label.get_line_height()
	_fog_label.position.y = _slowmo_label.position.y + FOG_BELOW_SLOWMO


## Reflect the current group-order distribution mode on the ctrl bar button --
## spreads a multi-unit attack across nearby enemies, or a multi-unit line-relief
## across nearby engaged friendlies (Focused sends every ordered unit at the one
## target clicked either way).
func update_group_attack_mode(mode: int) -> void:
	if _ctrl_group_attack_btn == null:
		return
	var labels := {
		BattleRef.GroupAttackMode.FOCUSED: "Focused",
		BattleRef.GroupAttackMode.DISTRIBUTED: "Spread",
	}
	_ctrl_group_attack_btn.text = labels.get(mode, "Group mode")


## Reflect the chosen explicatio ("half-file, outward, lengthen") on the ctrl bar button, whose
## press steps the drill like Alt+B. An empty summary shows the defaults' own words.
func update_explicatio(summary: String) -> void:
	if _ctrl_explicatio_btn == null:
		return
	if summary.is_empty():
		summary = ExplicatioChoice.summary(UnitFormation.ExplicatioDrill.HALF_FILE,
				UnitFormation.ExplicatioSide.OUTWARD, UnitFormation.ExplicatioGround.LENGTHEN)
	_ctrl_explicatio_btn.text = "Explicatio: " + summary
	_ctrl_explicatio_btn.tooltip_text = "Alt+B drill, Alt+Shift+B side, Alt+Ctrl+B ground, " \
			+ "Alt+Ctrl+Shift+B opening"


## Reflect how the next N that undoes an explicatio marches the men back (DuplicatioMarch.Reading)
## on the ctrl bar button beside the explicatio's, whose press steps it like Alt+N.
func update_duplicatio(reading: int) -> void:
	if _ctrl_duplicatio_btn == null:
		return
	_ctrl_duplicatio_btn.text = "Duplicatio: " + str(DuplicatioMarch.NAMES.get(reading, "?"))
	_ctrl_duplicatio_btn.tooltip_text = "Alt+N: how N marches the men back to undo an explicatio"


# --- Distance legend (map scale bar, #364) ----------------------------------
# A small semi-translucent panel in the top-left corner showing the battlefield's
# real metre scale at the current camera zoom (DistanceLegend has the pure math).

const _LEGEND_MARGIN := Vector2(14.0, 14.0)
const _LEGEND_BAR_HEIGHT := 6.0
const _LEGEND_PAD := 10.0

func _build_distance_legend() -> void:
	_legend_panel = PanelContainer.new()
	_legend_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_legend_panel.grow_horizontal = Control.GROW_DIRECTION_END
	_legend_panel.grow_vertical = Control.GROW_DIRECTION_END
	_legend_panel.position = _LEGEND_MARGIN   # offset off the corner; grows down-and-right from here
	_legend_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Semi-translucent panel background (distinct from the opaque default panel style),
	# per #364's spec -- the battlefield should stay visible through it.
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.0, 0.0, 0.0, 0.35)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(_LEGEND_PAD)
	_legend_panel.add_theme_stylebox_override("panel", style)
	add_child(_legend_panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	_legend_panel.add_child(col)

	_legend_bar = ColorRect.new()
	_legend_bar.color = Color(1, 1, 1, 0.9)
	_legend_bar.custom_minimum_size = Vector2(DistanceLegend.MIN_PX, _LEGEND_BAR_HEIGHT)
	col.add_child(_legend_bar)

	_legend_label = Label.new()
	_legend_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_legend_label.add_theme_font_size_override("font_size", 13)
	_legend_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.9))
	col.add_child(_legend_label)

	_sync_distance_legend_visibility()


func _sync_distance_legend_visibility() -> void:
	if _legend_panel == null:
		return
	_legend_panel.visible = Settings.show_distance_legend
	if _legend_panel.visible:
		_legend_last_zoom = -1.0   # force an immediate resync; _process only updates on change


## Re-measure the bar against the live camera zoom each frame, but cheaply: skip the work
## entirely when the zoom hasn't moved (the common case while the player isn't scrolling).
func _update_distance_legend() -> void:
	if _legend_panel == null or not _legend_panel.visible:
		return
	var cam := get_viewport().get_camera_2d()
	if cam == null:
		return
	if is_equal_approx(cam.zoom.x, _legend_last_zoom):
		return
	_legend_last_zoom = cam.zoom.x
	var mpp: float = DistanceLegend.metres_per_pixel(cam.zoom.x, BattleRef.WORLD_UNITS_PER_METER)
	var metres: float = DistanceLegend.pick_round_metres(mpp)
	_legend_bar.custom_minimum_size.x = DistanceLegend.bar_width_px(metres, mpp)
	_legend_label.text = DistanceLegend.label_text(metres)


# --- Frame-rate counter -----------------------------------------------------
# A one-line readout of render FPS (Engine.get_frames_per_second()) and the live-measured
# physics tick rate (_live_tick_rate, below -- distinct from the target
# Engine.physics_ticks_per_second, since a large battle can fall behind it), user-placeable
# in any of the four screen corners (Settings.fps_corner / _FPS_CORNER_ENTRIES above).

const _FPS_MARGIN := Vector2(14.0, 10.0)


func _build_fps_label() -> void:
	_fps_label = Label.new()
	_fps_label.add_theme_font_size_override("font_size", 14)
	_fps_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.85))
	_fps_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fps_label)
	_sync_fps_label()


## Show/hide the frame-rate label and (re)anchor it to Settings.fps_corner. Grow direction
## is set opposite the anchored edge on each axis so the label doesn't drift as its digit
## count changes ("9" -> "144") -- same reasoning as the distance legend's grow_horizontal/
## grow_vertical = GROW_DIRECTION_END for its top-left anchor.
func _sync_fps_label() -> void:
	if _fps_label == null:
		return
	_fps_label.visible = Settings.show_fps
	if not _fps_label.visible:
		return
	var corner: int = Settings.fps_corner
	var left: bool = (corner == Settings.FPS_CORNER_TOP_LEFT
			or corner == Settings.FPS_CORNER_BOTTOM_LEFT)
	var top: bool = (corner == Settings.FPS_CORNER_TOP_LEFT
			or corner == Settings.FPS_CORNER_TOP_RIGHT)
	for entry in _FPS_CORNER_ENTRIES:
		if entry["corner"] == corner:
			_fps_label.set_anchors_preset(entry["preset"])
			break
	_fps_label.grow_horizontal = Control.GROW_DIRECTION_END if left else Control.GROW_DIRECTION_BEGIN
	_fps_label.grow_vertical = Control.GROW_DIRECTION_END if top else Control.GROW_DIRECTION_BEGIN
	var top_margin: float = _FPS_MARGIN.y
	if top and not left and _menu_button != null:
		# The top-right corner is shared with the always-on ☰ Menu button, so the
		# label sits just below it instead of inside it. Derived from the button's
		# own rect rather than a tuned clearance constant, so a menu resize can't
		# silently reintroduce the overlap.
		top_margin = _menu_button.position.y \
				+ _menu_button.get_combined_minimum_size().y + 6.0
	elif top and left and _legend_panel != null and _legend_panel.visible:
		# The top-left corner is shared with the distance legend (on by default), so
		# the label sits just below it instead of on top of it -- same reasoning as
		# the top-right/Menu-button case above, derived from the legend's own rect.
		top_margin = _legend_panel.position.y \
				+ _legend_panel.get_combined_minimum_size().y + 6.0
	_fps_label.position = Vector2(
			_FPS_MARGIN.x if left else -_FPS_MARGIN.x,
			top_margin if top else -_FPS_MARGIN.y)
	_update_fps_label()


func _build_performance_graph() -> void:
	_perf_graph_overlay = PerformanceGraphOverlay.new()
	_perf_graph_overlay.name = "PerformanceGraphOverlay"
	_perf_graph_overlay.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_perf_graph_overlay.position = Vector2(14.0, -120.0)
	_perf_graph_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_perf_graph_overlay)
	_sync_performance_graph()


func _sync_performance_graph() -> void:
	if _perf_graph_overlay == null:
		return
	_perf_graph_overlay.visible = Settings.show_performance_graph


func _build_unit_card_tray() -> void:
	_unit_card_tray = UnitCardTray.new()
	_unit_card_tray.name = "UnitCardTray"
	_unit_card_tray.custom_minimum_size = Vector2(500.0, 0)
	_unit_card_tray.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_unit_card_tray.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_unit_card_tray.grow_vertical = Control.GROW_DIRECTION_BEGIN
	# offset_left/offset_right, not `position`: with a fixed known width, setting them
	# explicitly (like the settings/info panels do) keeps the right edge pinned 14px off
	# the corner regardless of load order -- `position` derives its offsets from whatever
	# size the Control happened to have at the moment it was set, which for a freshly
	# constructed node is (0, 0), not the 500px custom_minimum_size assigned right after.
	_unit_card_tray.offset_right = -14.0
	_unit_card_tray.offset_left = -(500.0 + 14.0)
	_unit_card_tray.offset_top = -14.0
	_unit_card_tray.offset_bottom = -14.0
	_unit_card_tray.set_selection_manager(_sel_mgr)
	_unit_card_tray.set_battle(get_parent() as BattleRef)
	_unit_card_tray.group_changed.connect(_on_unit_card_tray_group_changed)
	add_child(_unit_card_tray)
	_sync_unit_card_tray_visibility()


func _sync_unit_card_tray_visibility() -> void:
	if _unit_card_tray == null:
		return
	_unit_card_tray.visible = Settings.show_unit_card_tray
	if _unit_card_tray.visible:
		_resync_unit_card_tray()


## The group selector changed -- unlike the periodic/visibility resync above, this discards
## the tray's current line/grid layout, since a different group's units don't belong in the
## previous group's arrangement (see UnitCardTray.reset_and_sync).
func _on_unit_card_tray_group_changed(_n: int) -> void:
	if _unit_card_tray == null:
		return
	_unit_card_tray.reset_and_sync(_tray_source_units())


## Pushes the tray's current source-unit set. sync_units() only prunes dead/freed units --
## it never drops a still-living one that's simply no longer in the list -- so a plain
## sync_units() call here would leave stale, out-of-scope cards on screen if the desired
## set narrowed for a reason OTHER than a group switch (the case _on_unit_card_tray_group_
## changed already handles): binding Ctrl+<n> to a fresh, smaller membership while group
## `n` is already the tray's selected group, for instance. Detect that and fall back to a
## full reset_and_sync(); otherwise take the cheap incremental sync_units() path.
func _resync_unit_card_tray() -> void:
	var desired: Array = _tray_source_units()
	if _tray_shows_a_unit_outside(desired):
		_unit_card_tray.reset_and_sync(desired)
	else:
		_unit_card_tray.sync_units(desired)


func _tray_shows_a_unit_outside(desired: Array) -> bool:
	var desired_ids: Dictionary = {}
	for u in desired:
		desired_ids[u.get_instance_id()] = true
	for u in _unit_card_tray.get_units_in_tray_order():
		if not desired_ids.has(u.get_instance_id()):
			return true
	return false


## Units the tray should currently offer. Scopes to the tray's selected control group
## (Ctrl+0-9, SelectionManager._groups) once that group has ever been bound; falls back to
## every own-team unit -- today's behavior -- for a player who's never used control groups,
## so picking up the tray doesn't go blank by default.
func _tray_source_units() -> Array:
	if (_sel_mgr != null and _unit_card_tray != null
			and _sel_mgr.has_group(_unit_card_tray.current_group)):
		return _sel_mgr.group_members(_unit_card_tray.current_group)
	return _own_team_units()


## Units the tray should ever offer -- the player's own side only, so the tray organizes the
## player's own battle lines rather than the enemy's, respecting all_teams_control the same
## way every other own-team check in the game does (a debug/all-teams session controls both).
func _own_team_units() -> Array:
	var out: Array = []
	if _sel_mgr == null:
		return out
	for node in get_tree().get_nodes_in_group("units"):
		var u := node as UnitRef
		if u != null and _sel_mgr._is_own_team(u.team):
			out.append(u)
	return out


func get_unit_card_tray() -> UnitCardTray:
	return _unit_card_tray


func _update_fps_label() -> void:
	if _fps_label != null and _fps_label.visible:
		_fps_label.text = "%d FPS · %d ticks/s" % [Engine.get_frames_per_second(), roundi(_live_tick_rate)]


func _sample_performance_graph() -> void:
	if _perf_graph_overlay != null and _perf_graph_overlay.visible:
		_perf_graph_overlay.add_sample(float(Engine.get_frames_per_second()), _live_tick_rate)


func _ctrl_bar_refresh_stance_popup() -> void:
	if _ctrl_stance_btn == null:
		return
	var popup := _ctrl_stance_btn.get_popup()
	for entry: Dictionary in _STANCE_ENTRIES:
		var item_id: int = entry["id"]
		popup.set_item_text(popup.get_item_index(item_id), _stance_item_text(entry))


## Adopt the battle's per-team faction identities (Battle.team_factions) and restamp every
## caption they change. Only the form-up menu is restamped eagerly: the formation button and
## its menu are per-unit, and both are rebuilt from scratch by show_unit/_ctrl_bar_update_formation
## the next time a unit is selected -- which is always after this call, since Battle hands the
## factions over in its own _ready, before any input can select anything. If this runs before
## the HUD's own _ready() has built the menu popup, _refresh_form_up_menu_labels() is a no-op
## here; _ready() re-applies the stored team_factions once the popup exists.
func set_team_factions(factions: Array) -> void:
	team_factions = factions.duplicate()
	_refresh_form_up_menu_labels()


## The Faction.Type `team` fights under, or Faction.NONE when this HUD was never told (a
## standalone HUD, a battle reached outside the prebattle path) or the team has no entry.
func faction_for_team(team: int) -> int:
	if team < 0 or team >= team_factions.size():
		return FactionRef.NONE
	return int(team_factions[team])


## The formation caption for `unit` in `mode`: the live interval/stance label, carrying that
## side's historical name when its faction has one for that mode ("0.45 m locked (synaspismos)")
## and the bare label otherwise. The single place the HUD's three formation surfaces -- the
## control-bar button, its drop-up menu, and the info panel's Formation line -- agree on how a
## formation is named, so a faction can never reach one of them and miss the others.
func formation_caption(unit, mode: int) -> String:
	return FactionRef.get_formation_display_name(
			faction_for_team(unit.team), mode, unit.formation_label_for_mode(mode))


## Restamp the Menu's form-up item labels with the PLAYER faction's historical names -- both
## sections (the default radio list and the Y-key cycle checklist) share one label per mode,
## as _FORMUP_ENTRIES intends. Unlike the formation captions this is not per-unit: the form-up
## distribution is a global setting the player picks for their own army, so it reads from
## player_team rather than from whatever happens to be selected.
func _refresh_form_up_menu_labels() -> void:
	if _menu_button == null:
		return
	var popup := _menu_button.get_popup()
	var f_id: int = faction_for_team(player_team)
	for entry in _FORMUP_ENTRIES:
		var label: String = FactionRef.get_form_up_display_name(
				f_id, entry["mode"], str(entry["label"]))
		popup.set_item_text(popup.get_item_index(entry["default_id"]), label)
		popup.set_item_text(popup.get_item_index(entry["cycle_id"]), label)


func _ctrl_bar_update_formation(unit) -> void:
	if _ctrl_formation_btn == null or unit == null or not is_instance_valid(unit):
		return
	_ctrl_formation_btn.text = formation_caption(unit, unit.formation_mode) + " ▾"
	_refresh_formation_menu_labels(unit)


## Reflect the shown unit's OWN reform_before_move (no longer a global setting) on
## the ctrl bar's quick-toggle button, mirroring _ctrl_bar_update_formation above. Uses
## set_pressed_no_signal so re-syncing after a toggle (or a selection change) doesn't
## re-fire `toggled` and issue a redundant order.
func _ctrl_bar_update_reform(unit) -> void:
	if _ctrl_reform_btn == null or unit == null or not is_instance_valid(unit):
		return
	_ctrl_reform_btn.set_pressed_no_signal(unit.reform_before_move)


func _ctrl_bar_update_stance(mode: int) -> void:
	if _ctrl_stance_btn == null:
		return
	_ctrl_stance_btn.text = _stance_label_for_mode(mode) + " ▾"


## The hotkey label shown next to a stance item: "Esc" for the fixed Normal
## entry (no rebindable slug), else the player's current binding for its slug.
func _stance_key_str(entry: Dictionary) -> String:
	var slug: String = entry["slug"]
	if slug == "":
		return "Esc"
	return OS.get_keycode_string(Settings.order_binding(slug))


## Full menu text for a stance entry: "Label  (Key)".
func _stance_item_text(entry: Dictionary) -> String:
	return "%s  (%s)" % [entry["label"], _stance_key_str(entry)]


## The display label for an OrderMode, used as the stance button caption.
## Falls back to "Normal" for an unmapped mode, matching the previous behavior.
func _stance_label_for_mode(mode: int) -> String:
	for entry: Dictionary in _STANCE_ENTRIES:
		if entry["mode"] == mode:
			return entry["label"]
	return "Normal"


## Build the bottom control bar: formation, stance, and per-order options.
func _build_ctrl_bar() -> void:
	_ctrl_bar = PanelContainer.new()
	_ctrl_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_ctrl_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_ctrl_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_ctrl_bar.position = Vector2(0, -10)
	_ctrl_bar.visible = false
	add_child(_ctrl_bar)

	var outer := MarginContainer.new()
	outer.add_theme_constant_override("margin_left", 8)
	outer.add_theme_constant_override("margin_right", 8)
	outer.add_theme_constant_override("margin_top", 6)
	outer.add_theme_constant_override("margin_bottom", 6)
	_ctrl_bar.add_child(outer)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 16)
	outer.add_child(hbox)

	hbox.add_child(_build_ctrl_section("Formation", _build_ctrl_formation_menu()))
	hbox.add_child(VSeparator.new())
	hbox.add_child(_build_ctrl_section("Stance", _build_ctrl_stance_menu()))
	hbox.add_child(VSeparator.new())
	hbox.add_child(_build_ctrl_section("Options", _build_ctrl_option_buttons()))

	update_group_attack_mode(BattleRef.GroupAttackMode.FOCUSED)
	update_explicatio("")
	update_duplicatio(DuplicatioMarch.Reading.WALK)


func _build_ctrl_section(label_text: String, content: Control) -> Control:
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	var lbl := Label.new()
	lbl.text = label_text
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.6))
	vbox.add_child(lbl)
	vbox.add_child(content)
	return vbox


func _build_ctrl_formation_menu() -> Control:
	_ctrl_formation_btn = MenuButton.new()
	_ctrl_formation_btn.text = UnitRef.formation_interval_label(
			UnitRef.FORMATION_NORMAL,
			UnitRef.FORMATION_SPACING * UnitRef.spacing_scale_for_mode(
					UnitRef.FORMATION_NORMAL)) + " ▾"
	_ctrl_formation_btn.custom_minimum_size = _FORMATION_BTN_MIN_SIZE
	_ctrl_formation_btn.add_theme_font_size_override("font_size", 13)
	var popup := _ctrl_formation_btn.get_popup()
	for mode: int in _FORMATION_MENU_ORDER:
		popup.add_item(UnitRef.formation_interval_label(
				mode, UnitRef.FORMATION_SPACING * UnitRef.spacing_scale_for_mode(mode)), mode)
		popup.set_item_metadata(popup.get_item_index(mode), mode)
	popup.about_to_popup.connect(_reposition_dropup.bind(popup, _ctrl_formation_btn))
	popup.id_pressed.connect(_on_formation_popup_id)
	return _ctrl_formation_btn


func _refresh_formation_menu_labels(unit) -> void:
	if _ctrl_formation_btn == null or unit == null or not is_instance_valid(unit):
		return
	var popup := _ctrl_formation_btn.get_popup()
	for mode: int in _FORMATION_MENU_ORDER:
		var idx: int = popup.get_item_index(mode)
		if idx >= 0:
			popup.set_item_text(idx, formation_caption(unit, mode))


func _build_ctrl_stance_menu() -> Control:
	_ctrl_stance_btn = MenuButton.new()
	_ctrl_stance_btn.text = "Normal ▾"
	_ctrl_stance_btn.custom_minimum_size = Vector2(110, 28)
	_ctrl_stance_btn.add_theme_font_size_override("font_size", 13)
	var popup := _ctrl_stance_btn.get_popup()
	# NORMAL (Esc) is fixed and not rebindable; the other entries show their
	# current keybinding. _STANCE_ENTRIES drives all three stance sites.
	for entry: Dictionary in _STANCE_ENTRIES:
		var item_id: int = entry["id"]
		popup.add_item(_stance_item_text(entry), item_id)
		popup.set_item_metadata(popup.get_item_index(item_id), entry["mode"])
	popup.about_to_popup.connect(_reposition_dropup.bind(popup, _ctrl_stance_btn))
	popup.id_pressed.connect(_on_stance_popup_id)
	return _ctrl_stance_btn


func _reposition_dropup(popup: PopupMenu, btn: Control) -> void:
	# Defer so Godot finishes its first layout pass before we read popup.size.
	(func():
		popup.position = Vector2i(
			int(btn.global_position.x),
			int(btn.global_position.y) - popup.size.y
		)).call_deferred()


func _on_formation_popup_id(id: int) -> void:
	if _sel_mgr != null:
		_sel_mgr.set_formation_to(id)
	# Re-read the lead selected unit so a cavalry pick keeps its own 1 x 3 m
	# label instead of flashing the infantry 0.45 m default for one frame.
	if _sel_mgr != null and _sel_mgr.has_selection():
		var live: Array = _sel_mgr._live_selected_units()
		if not live.is_empty():
			_ctrl_bar_update_formation(live[0])
			return
	# No live unit to read a pitch (or a team) off, so fall back to the infantry default
	# interval under the PLAYER's faction -- the same side the ctrl bar commands.
	_ctrl_formation_btn.text = FactionRef.get_formation_display_name(
			faction_for_team(player_team), id,
			UnitRef.formation_interval_label(
					id, UnitRef.FORMATION_SPACING * UnitRef.spacing_scale_for_mode(id))) + " ▾"


func _on_stance_popup_id(id: int) -> void:
	var popup := _ctrl_stance_btn.get_popup()
	var mode: int = popup.get_item_metadata(popup.get_item_index(id))
	if _sel_mgr != null:
		_sel_mgr.arm_order_mode(mode)


## Builds the bottom-left settings panel: the walk_advance / reform_before_move
## checkboxes and the file_major_reform_mode cycle button, split out from the
## (now center-left) unit info panel so each sits on its own screen margin. Anchored
## bottom-left with the same "derived at-rest height, grow toward the control bar"
## pattern the info panel used to use when it lived here -- see _settings_panel_raise()
## for why this panel (not the info panel) still needs to clear the control bar.
func _build_settings_panel() -> void:
	_settings_panel = PanelContainer.new()
	_settings_panel.custom_minimum_size = PANEL_MIN
	_settings_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_settings_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_settings_panel.offset_left = 14.0
	_settings_panel.offset_top = -(PANEL_MIN.y + PANEL_BOTTOM_GAP)
	_settings_panel.offset_bottom = -PANEL_BOTTOM_GAP
	add_child(_settings_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	_settings_panel.add_child(margin)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	margin.add_child(col)

	# Per-unit settings checkboxes: walk_advance ("no jog/sprint" -- mandatory for
	# formed stances that break on a jog or sprint) and reform_before_move (hold to settle
	# ranks before marching). Hidden until a unit is shown (show_unit()/clear_unit()), and
	# reflect the FIRST selected unit's own value; toggling applies to every currently
	# selected unit (SelectionManager.set_selected_walk_advance/
	# set_selected_reform_before_move) -- the same "shows the lead unit, writes the whole
	# selection" convention _ctrl_bar_update_formation's quick-toggle buttons already use.
	_walk_advance_check = CheckBox.new()
	_walk_advance_check.text = "Walk advance (no jog/sprint)"
	_walk_advance_check.visible = false
	_walk_advance_check.toggled.connect(_on_walk_advance_toggled)
	col.add_child(_walk_advance_check)

	_reform_before_move_check = CheckBox.new()
	_reform_before_move_check.text = "Reform before move"
	_reform_before_move_check.visible = false
	_reform_before_move_check.toggled.connect(_on_reform_before_move_toggled)
	col.add_child(_reform_before_move_check)

	_press_in_check = CheckBox.new()
	_press_in_check.text = "Press in among friends who fight"
	_press_in_check.visible = false
	_press_in_check.toggled.connect(_on_press_in_toggled)
	col.add_child(_press_in_check)

	# file_major_reform_mode (a casualty only closes up its own file instead of cascading
	# the whole block, or the historical cascade, or Auto -- deferring to the unit's own
	# `disciplined` flag) has THREE values, so it doesn't fit a checkbox: a plain Button
	# that cycles File-major -> Row-major -> Auto -> File-major on each click, mirroring
	# the control bar's Group-mode/Formation quick-toggle buttons' click-to-cycle shape.
	# Same "shows the lead unit, writes the whole selection" convention as the two
	# checkboxes above (SelectionManager.cycle_selected_file_major_reform_mode).
	_officers_task_btn = Button.new()
	_officers_task_btn.visible = false
	_officers_task_btn.tooltip_text = "What the officer you handed these units to is to do (Alt+O)."
	_officers_task_btn.pressed.connect(func() -> void:
		if _sel_mgr != null:
			_sel_mgr.step_officers_task())
	col.add_child(_officers_task_btn)

	_file_major_reform_btn = Button.new()
	_file_major_reform_btn.text = "Reform: File-major"
	_file_major_reform_btn.visible = false
	_file_major_reform_btn.pressed.connect(_on_file_major_reform_pressed)
	col.add_child(_file_major_reform_btn)


## How far above its at-rest position a bottom-anchored panel must sit to clear the
## control bar: its height plus a small gap while the bar is shown, zero otherwise.
## Shared by every bottom panel's raise math (settings panel, unit card tray) so they
## never disagree with each other about where the control bar's top edge is. The
## control bar grows both directions from the screen's horizontal center and can reach
## a fair way toward either side margin, so BOTH the bottom-left settings panel and the
## bottom-right unit card tray need this clearance, not just whichever one happens to
## be closer to center.
func _ctrl_bar_clearance() -> float:
	if _ctrl_bar == null or not _ctrl_bar.visible:
		return 0.0
	return _ctrl_bar.get_combined_minimum_size().y + 8.0


func _settings_panel_raise() -> void:
	if _settings_panel == null or _ctrl_bar == null:
		return
	# offset_top/offset_bottom, not position: _settings_panel is anchored bottom-left
	# (anchor_top == anchor_bottom == 1), so offset_top/offset_bottom ARE the pixel
	# distances from that anchor line -- exactly what this raise/lower math wants
	# ("translate the whole panel N px above the bottom edge"). Control.position, in
	# contrast, resolves anchors against the CURRENT parent size at the moment it's
	# set: called once from _ready() (before the CanvasLayer's viewport size is
	# established, so anchor*parent_size == 0) it happens to equal the offset and
	# "just works" -- but _process()'s per-frame SelectionManager._refresh_hud() ->
	# show_unit()/clear_unit() calls this every frame, by which point the real
	# viewport size (not 0) is baked into the anchor math, so `position=` silently
	# shoves the panel hundreds of pixels off the top of the screen instead of the
	# few pixels intended. offset_top/offset_bottom have no such ambiguity: they're
	# always anchor-relative, keeping the panel on screen at every call site. Both
	# are moved by the same raise_amount here so the panel translates as a rigid
	# rectangle -- clearing the control bar beneath it -- rather than stretching
	# taller with its bottom edge fixed.
	var raise_amount := _ctrl_bar_clearance()
	_settings_panel.set_deferred("offset_top", -(PANEL_MIN.y + PANEL_BOTTOM_GAP + raise_amount))
	_settings_panel.set_deferred("offset_bottom", -(PANEL_BOTTOM_GAP + raise_amount))


func _settings_panel_lower() -> void:
	if _settings_panel == null:
		return
	_settings_panel.set_deferred("offset_top", -(PANEL_MIN.y + PANEL_BOTTOM_GAP))
	_settings_panel.set_deferred("offset_bottom", -PANEL_BOTTOM_GAP)


## The unit card tray (bottom-right) sits close enough to the screen's horizontal
## center, at the default 1280px viewport width, that the control bar's own width can
## reach into it -- confirmed by a direct screenshot while both were visible. Raise it
## clear of the control bar the same way the settings panel already does.
func _tray_raise() -> void:
	if _unit_card_tray == null or _ctrl_bar == null:
		return
	var raise_amount := _ctrl_bar_clearance()
	_unit_card_tray.set_deferred("offset_top", -(14.0 + raise_amount))
	_unit_card_tray.set_deferred("offset_bottom", -(14.0 + raise_amount))


func _tray_lower() -> void:
	if _unit_card_tray == null:
		return
	_unit_card_tray.set_deferred("offset_top", -14.0)
	_unit_card_tray.set_deferred("offset_bottom", -14.0)


## The tallest the (center-left, symmetrically-growing) info panel may grow before
## it reaches either the screen edge OR one of the other panels sharing its left-margin
## column -- the legend above it (top-left) and the settings panel below it
## (bottom-left). No longer depends on the control bar directly -- that clearance is
## folded into the settings panel's own reserved footprint (_ctrl_bar_clearance() is
## what the settings panel itself raises by).
func _info_panel_available_height() -> float:
	var viewport_h: float = _info_panel.get_viewport_rect().size.y
	var top_reserved: float = PANEL_TOP_GAP
	if _legend_panel != null and _legend_panel.visible:
		top_reserved = maxf(top_reserved,
				_legend_panel.position.y + _legend_panel.get_combined_minimum_size().y + PANEL_TOP_GAP)
	var bottom_reserved: float = PANEL_BOTTOM_GAP
	if _settings_panel != null:
		var settings_height: float = maxf(PANEL_MIN.y, _settings_panel.get_combined_minimum_size().y)
		bottom_reserved = maxf(bottom_reserved,
				settings_height + PANEL_BOTTOM_GAP + _ctrl_bar_clearance())
	# The panel grows symmetrically (GROW_DIRECTION_BOTH), so both edges share the
	# larger of the two reservations -- a smaller one on just one side would still let
	# the panel's OTHER half grow that far, reaching whichever panel is closer.
	var edge_gap: float = maxf(top_reserved, bottom_reserved)
	return viewport_h - 2.0 * edge_gap


## Sets offset_top/offset_bottom symmetrically around the panel's anchor line (the
## viewport's vertical center) so a `total_height`-tall panel stays centered as it
## grows or shrinks with content, instead of drifting toward one edge.
func _info_panel_recenter(total_height: float) -> void:
	var half := maxf(total_height, PANEL_MIN.y) * 0.5
	_info_panel.set_deferred("offset_top", -half)
	_info_panel.set_deferred("offset_bottom", half)


## Size the scroll layer so the panel is exactly content-tall while the content
## fits, and pinned to the available height (content scrolls) when it doesn't --
## the guard that keeps a tall stat sheet from growing off either edge of a short
## viewport. Runs on every content change (show_unit/clear_unit each HUD
## refresh, the characteristics toggle), so a viewport resize is picked up by
## the next refresh.
func _clamp_info_panel() -> void:
	if _info_scroll == null or _info_col == null:
		return
	var content: Vector2 = _info_col.get_combined_minimum_size()
	# The panel's fixed vertical overhead around the scroll layer: the panel
	# style's own borders plus the margin container's constants, read live so a
	# margin tweak can't silently desync this clamp.
	var overhead: float = _info_panel.get_theme_stylebox("panel").get_minimum_size().y \
			+ float(_info_margin.get_theme_constant("margin_top")) \
			+ float(_info_margin.get_theme_constant("margin_bottom"))
	var available: float = maxf(_info_panel_available_height() - overhead, 0.0)
	var clamped: bool = content.y > available
	var w: float = content.x
	if clamped:
		# Leave room for the scrollbar so it doesn't overlap the text (horizontal
		# scrolling is disabled, so the column is forced to the inside width).
		w += _info_scroll.get_v_scroll_bar().get_combined_minimum_size().x
	var scroll_h: float = minf(content.y, available)
	_info_scroll.custom_minimum_size = Vector2(w, scroll_h)
	_info_panel_recenter(scroll_h + overhead)


func _build_ctrl_option_buttons() -> Control:
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 6)

	_ctrl_reform_btn = Button.new()
	_ctrl_reform_btn.text = "Reform"
	_ctrl_reform_btn.toggle_mode = true
	_ctrl_reform_btn.custom_minimum_size = Vector2(68, 28)
	_ctrl_reform_btn.add_theme_font_size_override("font_size", 13)
	# reform_before_move is a per-unit setting now, not a global one -- this quick
	# toggle applies to the whole current selection, same as the Formation/Stance buttons
	# beside it (SelectionManager.set_selected_reform_before_move).
	_ctrl_reform_btn.toggled.connect(func(pressed: bool):
		if _sel_mgr != null:
			_sel_mgr.set_selected_reform_before_move(pressed)
		# Keep the settings panel's own checkbox in sync (bidirectional -- either control can
		# drive the same per-unit setting; set_pressed_no_signal avoids a feedback loop).
		if _reform_before_move_check != null:
			_reform_before_move_check.set_pressed_no_signal(pressed))
	hbox.add_child(_ctrl_reform_btn)

	_ctrl_group_attack_btn = Button.new()
	_ctrl_group_attack_btn.custom_minimum_size = Vector2(100, 28)
	_ctrl_group_attack_btn.add_theme_font_size_override("font_size", 13)
	_ctrl_group_attack_btn.pressed.connect(func():
		if _sel_mgr != null:
			_sel_mgr.toggle_group_attack_mode())
	hbox.add_child(_ctrl_group_attack_btn)

	_ctrl_explicatio_btn = Button.new()
	_ctrl_explicatio_btn.custom_minimum_size = Vector2(280, 28)
	_ctrl_explicatio_btn.add_theme_font_size_override("font_size", 13)
	_ctrl_explicatio_btn.pressed.connect(func():
		if _sel_mgr != null:
			_sel_mgr.toggle_explicatio_drill())
	hbox.add_child(_ctrl_explicatio_btn)

	_ctrl_duplicatio_btn = Button.new()
	_ctrl_duplicatio_btn.custom_minimum_size = Vector2(150, 28)
	_ctrl_duplicatio_btn.add_theme_font_size_override("font_size", 13)
	_ctrl_duplicatio_btn.pressed.connect(func():
		if _sel_mgr != null:
			_sel_mgr.toggle_duplicatio_march())
	hbox.add_child(_ctrl_duplicatio_btn)

	return hbox


func show_end(text: String) -> void:
	_paused_label.visible = false   # the end overlay supersedes the pause banner
	_order_mode_label.visible = false   # armed-mode indicator is irrelevant on the end screen
	_overlay_label.text = text
	_overlay.visible = true
	get_tree().paused = true


## Inverse of show_end, for a replay rewind that jumps back before the battle's
## conclusion: the end overlay comes down and the tree resumes ticking.
func hide_end() -> void:
	_overlay.visible = false
	get_tree().paused = false


func _on_restart() -> void:
	# Fresh battle: drop back to IDLE so Battle._ready starts a new recording.
	Replay.reset()
	get_tree().paused = false
	get_tree().reload_current_scene()


func _on_return_to_campaign() -> void:
	# Hand control back to the campaign map; CampaignBattle still holds the
	# result, which CampaignMap applies on load.
	_confirm_exit_with_unsaved_replay(_finish_return_to_campaign)


func _finish_return_to_campaign() -> void:
	Replay.reset()
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/Campaign.tscn")


## Drop the in-progress recording and unpause, same prelude _on_restart/_finish_return_to_campaign
## use before their own transition -- split out here (rather than inlined like theirs) so it's
## directly testable without triggering _on_quit_to_menu's real change_scene_to_file, which
## this codebase deliberately doesn't unit test (see test_main_menu.gd's own note on why).
func _reset_for_quit_to_menu() -> void:
	Replay.reset()
	get_tree().paused = false


func _on_quit_to_menu() -> void:
	# Bail out of the battle entirely — the only way back to the menu from a drill-mode
	# rehearsal, which never auto-ends. MainMenu._ready() clears CampaignBattle/ParadeGround
	# defensively, so no in-flight hand-off is left dangling.
	_confirm_exit_with_unsaved_replay(_finish_quit_to_menu)


func _finish_quit_to_menu() -> void:
	_reset_for_quit_to_menu()
	get_tree().change_scene_to_file("res://scenes/MainMenu.tscn")


## Offers to save the in-progress recording before an exit that would otherwise discard it
## silently. Covers every exit path that doesn't go through Battle._end()'s own auto-save --
## a mid-battle "Quit to Main Menu"/"Return to Campaign", and (since drill-mode/parade-ground
## battles never auto-end) that as the *only* way out of one. A battle that already reached
## its formal end has Replay.last_saved_path already set by that auto-save, so this no-ops
## straight to on_resolved -- nothing to re-save, no redundant prompt on top of one that
## already happened.
func _confirm_exit_with_unsaved_replay(on_resolved: Callable) -> void:
	if Replay.mode != Replay.Mode.RECORD or Replay.last_saved_path != "":
		on_resolved.call()
		return
	_pending_exit_action = on_resolved
	_save_replay_dialog.popup_centered()


func _on_save_replay_confirmed() -> void:
	var battle := get_parent() as BattleRef
	if battle != null:
		Replay.save("Quit (unfinished)", battle.current_tick())
	_pending_exit_action.call()


func _on_save_replay_custom_action(action: StringName) -> void:
	if action == "discard":
		_save_replay_dialog.hide()
		_pending_exit_action.call()


func _on_restart_replay() -> void:
	# Rewind the watched replay to tick 0: start_playback re-reads loaded_path and
	# resets the play index, then the scene reload replays from the start. PLAYBACK
	# only (the menu item is disabled otherwise); guarded in case it's reached anyway.
	if Replay.mode != Replay.Mode.PLAYBACK:
		return
	if not Replay.start_playback(Replay.loaded_path):
		# Loaded fine on entering PLAYBACK, so a failure now means it vanished
		# mid-watch — report it like _on_replay_chosen rather than bailing silently.
		_error_dialog.title = "Restart Replay"
		_error_dialog.dialog_text = "That replay is no longer available."
		_error_dialog.popup_centered()
		return
	get_tree().paused = false
	get_tree().reload_current_scene()


func _open_load_dialog() -> void:
	_load_dialog.current_dir = Replay.replays_dir()
	_load_dialog.popup_centered()


func _on_replay_chosen(path: String) -> void:
	if not Replay.start_playback(path):
		# Bad/incompatible file — report it without clobbering any result label.
		_error_dialog.title = "Load Replay"
		_error_dialog.dialog_text = "That file isn't a compatible replay."
		_error_dialog.popup_centered()
		return
	get_tree().paused = false
	get_tree().reload_current_scene()


func _on_watch_replay() -> void:
	# Re-run the battle just shown. While watching a replay, "Watch Again" must
	# re-run *that* file (loaded_path) — which may be an older one opened via the
	# picker — not the last live battle. After a live battle, replay what we just
	# saved. If neither exists, say so rather than playing the wrong battle.
	var path := Replay.loaded_path if Replay.mode == Replay.Mode.PLAYBACK else Replay.last_saved_path
	if path == "" or not Replay.start_playback(path):
		# Report on the button itself so the battle result label is preserved.
		_watch_button.text = "No replay available"
		_watch_button.disabled = true
		return
	get_tree().paused = false
	get_tree().reload_current_scene()
