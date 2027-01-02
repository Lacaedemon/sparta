extends Node
## Reproducible battle replays (autoload singleton: "Replay").
##
## Approach: *deterministic simulation + input log* — the same model many
## strategy games use. We do NOT record the state of every unit each frame. Instead we record
## just two things:
##   1. the RNG seed, and
##   2. the player's orders, each stamped with the physics tick it took effect.
## Replaying re-runs the *actual* battle simulation from the seed and re-injects
## the recorded orders on the same ticks, so the battle unfolds identically.
##
## This keeps logs tiny and — because it re-runs the real game logic — makes it
## genuinely useful for debugging (a bug that showed up in a battle reproduces
## exactly on replay).
##
## Determinism requirements (already satisfied by this project, noted so they
## stay true as the game grows):
##   - All gameplay randomness goes through `Replay.rng` (one seeded stream),
##     drawn in a stable order. Today that's the single `randf_range` in
##     Unit._strike, drawn once per striking unit in tree order each tick.
##   - The simulation advances on the fixed-rate physics tick (60 Hz), never on
##     a wall-clock / variable-framerate timer.
##   - Note: floating-point results are reproducible on the *same build and
##     platform*; bit-exact cross-platform replay is out of scope.

const BuildInfoRef = preload("res://scripts/BuildInfo.gd")
const ReplayCameraTrackRef = preload("res://scripts/ReplayCameraTrack.gd")
const ReplayPointerTrackRef = preload("res://scripts/ReplayPointerTrack.gd")
const ReplayKeyTrackRef = preload("res://scripts/ReplayKeyTrack.gd")
const ReplayTimeScaleTrackRef = preload("res://scripts/ReplayTimeScaleTrack.gd")
const ReplayFogTrackRef = preload("res://scripts/ReplayFogTrack.gd")
const ReplayStorageRef = preload("res://scripts/ReplayStorage.gd")
const ReplayCodecRef = preload("res://scripts/ReplayCodec.gd")
const ReplayDecoderRef = preload("res://scripts/ReplayDecoder.gd")
const ReplayOrdersRef = preload("res://scripts/ReplayOrders.gd")
const ReplayOrderEntryRef = preload("res://scripts/ReplayOrderEntry.gd")


enum Mode { IDLE, RECORD, PLAYBACK }

const DIR := ReplayStorageRef.DIR
const FORMAT_VERSION := ReplayCodecRef.FORMAT_VERSION
# The per-order "mode" field (smart orders) is additive and back-compatible:
# old replays omit it and load with mode 0 (OrderMode.NORMAL = current behaviour),
# so no version bump is needed and existing v1 replays still play.
const PHYSICS_TPS := ReplayCodecRef.PHYSICS_TPS

# IDLE before a battle is set up; RECORD while capturing a live battle;
# PLAYBACK while re-running a saved one.
var mode: int = Mode.IDLE

# The one seeded RNG the whole simulation draws from. Its seed is set once per
# battle by start_recording()/start_playback(); never call .randomize() or set
# .seed on it elsewhere, or replays will silently desync.
var rng := RandomNumberGenerator.new()
var seed_value: int = 0

# When >= 0, start_recording() uses this exact seed instead of a random one. The scripted-
# input demo recorder (tools/demo/DemoInputRecorder.gd) sets it so a live recording is
# reproducible. Never set in normal play (a fresh battle stays randomly seeded).
var forced_seed: int = -1

# Orders for the battle being recorded or played back.
# Each entry: { "tick": int, "units": Array[int] (uids), "x": float, "y": float,
#               "target": int (enemy uid, -1 move, -3 formation-only, -4 frontage-only),
#               "mode": int (Battle.OrderMode; 0 = NORMAL),
#               "formation"?: int (Unit.FORMATION_*; omitted when 0 = NORMAL),
#               "frontage"?: int (absolute file count for a -4 resize or a form-up move),
#               "anchor_offset"?: float (UnitFormation.anchor_shift-derived local-X shift for
#                   an asymmetric (anchored) -4 resize; omitted when 0.0 = the plain centred
#                   resize every other frontage change already uses),
#               "explicatio"?: int (a -4 resize that is an explicatio drill, the B key: the
#                   UnitFormation.ExplicatioDrill Unit.set_frontage deals; on a narrowing, the N
#                   key undoing an explicatio, Unit.explicatio_undoable; omitted when NONE),
#               "explicatio_held"?: int (the flank that drill holds, UnitFormation.Anchor:
#                   -1 left, +1 right; omitted when 0 = CENTRE),
#               "explicatio_side"?: int (the side of each file that drill's intervals open on,
#                   UnitFormation.ExplicatioSide; omitted when 0 = OUTWARD),
#               "explicatio_ground"?: int (whether that drill keeps its pitch or its ground,
#                   UnitFormation.ExplicatioGround; omitted when 0 = LENGTHEN),
#               "duplicatio_march"?: int (how the men march back when a narrowing undoes an
#                   explicatio, DuplicatioMarch.Reading; omitted when 0 = WALK),
#               "explicatio_opening"?: int (whether that drill's files open before its men
#                   step in, ExplicatioOpening.Reading; omitted when 0 = TOGETHER),
#               "close_order"?: int (what a drill, or a countermarch, ordered to a block in close
#                   order does, CloseOrderDrill.Reading; omitted when 0 = OPEN_FIRST),
#               "face"?: float (deploy facing in radians for a drag-to-form-up move),
#               "group_attack"?: int (Battle.GroupAttackMode; omitted when 0 = FOCUSED),
#               "form_up_group"?: int (the shared id every per-unit order from the same
#                   multi-unit drag-line form-up carries, so Battle._apply_order_cmd can
#                   rebuild the same Order.Type.FORM_UP grouping on replay as it did live;
#                   omitted for a single-unit form-up and every other order kind),
#               "walk_advance_toggle"?: int (Battle.UnitSettingToggle; a
#                   Battle.ORDER_UNIT_SETTINGS_ONLY order's walk_advance write, omitted
#                   when 0 = LEAVE -- see enqueue_unit_settings),
#               "reform_toggle"?: int (same shape, for reform_before_move),
#               "press_in_toggle"?: int (same shape, for behind_the_fight: ON presses in,
#                   OFF waits),
#               "file_major_reform_mode_toggle"?: int (a Unit.ReformMode ordinal to write,
#                   omitted when -1 = Battle.REFORM_MODE_TOGGLE_LEAVE -- can't reuse 0 the
#                   way the two toggles above do, since 0 is a legitimate ReformMode value),
#               "line"?: int (the persistent line-membership index Unit.line_index a
#                   checkerboard / tray-grid form-up assigns or a unit-settings order
#                   from a tray row move carries -- 0 for the front line, 1+ for a
#                   reserve line; omitted when -1 = Battle.LINE_INDEX_UNCHANGED, which is also
#                   how a missing key reads, so a plain drag and every pre-line replay leave
#                   each unit's existing line_index alone) }.
var _order_stream := ReplayOrdersRef.new()
var _orders: Array:
	get: return _order_stream.orders
	set(v): _order_stream.orders = v
var _play_index: int:
	get: return _order_stream.play_index
	set(v): _order_stream.play_index = v

# Presentation track (cosmetic): camera keyframes captured during live play so a
# replay reproduces what the player *saw* (zoom/pan), not just the sim. Each entry:
# { "tick": int, "x": float, "y": float, "zoom": float }. Recorded once per tick
# during RECORD, with consecutive-identical samples dropped (a static camera stores
# one keyframe). Never feeds the sim — purely how the recorded battle is framed on
# playback. Additive and back-compatible: replays without a camera track play with
# the default static camera, exactly as before (no version bump, like the per-order
# "mode" field above).
var _camera := ReplayCameraTrackRef.new()
var _camera_track: Array:
	get: return _camera.track
	set(v): _camera.track = v
var _camera_index: int:
	get: return _camera.index
	set(v): _camera.index = v

# Pointer track (cosmetic): the player's live mouse cursor, selection and multi-select
# drag-box captured during live play, so a demo replay reproduces what the player *did*
# with the mouse (not just the orders that resulted). Each entry:
# { "tick": int, "x": float, "y": float (cursor, world space), "drag": bool,
#   "sx": float, "sy": float (drag-box start corner, present only while dragging),
#   "sel": Array[int] (selected unit uids), "mode": int (armed Battle.OrderMode) }.
# Recorded once per tick during RECORD, dropping samples that don't differ from the last
# (cursor within POINTER_EPS, same drag/selection/mode) so a still pointer costs one
# keyframe. Never feeds the sim. Additive and back-compatible: replays without a pointer
# track play with no cursor overlay, exactly as before (no version bump).
var _pointer := ReplayPointerTrackRef.new()
var _pointer_track: Array:
	get: return _pointer.track
	set(v): _pointer.track = v
var _pointer_index: int:
	get: return _pointer.index
	set(v): _pointer.index = v

# Keystroke track (cosmetic): the gameplay hotkeys the player pressed each tick, so a demo
# replay can flash the keys on screen (the keyboard counterpart to the pointer overlay).
# Each entry: { "tick": int, "labels": Array[String] (e.g. ["]"], ["T"]) }. Recorded only
# on ticks where a recognised hotkey fired. Never feeds the sim. Additive and
# back-compatible: replays without a keys track simply show no key chips (no version bump,
# like the camera/pointer tracks).
var _keys := ReplayKeyTrackRef.new()
var _key_track: Array:
	get: return _keys.track
	set(v): _keys.track = v

# Time-scale track: feeds the simulation directly, unlike every cosmetic track above.
# Every change of Engine.time_scale during a live recording (the slow-motion hotkey), stamped
# with the first tick that ran at the new pace. Engine.time_scale scales the `delta` each
# _physics_process(delta) call receives -- physics still ticks once per physics frame regardless of time_scale, but a
# scaled delta changes how far every velocity*delta integration moves that tick. An
# un-recorded time_scale change would silently desync a "deterministic" replay: the same
# seed and orders would integrate against a different delta sequence and diverge from what
# was actually recorded. Each entry: { "tick": int, "value": float }. Consecutive-identical
# values are not recorded (see record_time_scale_change). Additive and back-compatible:
# replays without this track apply no time_scale changes during playback, exactly as before
# this field existed.
var _time_scale := ReplayTimeScaleTrackRef.new()
var _time_scale_track: Array:
	get: return _time_scale.track
	set(v): _time_scale.track = v
var _time_scale_index: int:
	get: return _time_scale.index
	set(v): _time_scale.index = v

# Fog of war transition track: mid-battle fog toggles (F7 / menu). Each entry:
# { "tick": int, "value": bool }. Consecutive identical states are deduped.
var _fog := ReplayFogTrackRef.new()
var _fog_track: Array:
	get: return _fog.track
	set(v): _fog.track = v
var _fog_index: int:
	get: return _fog.index
	set(v): _fog.index = v

# Cursor moves smaller than this (world px) don't add a keyframe — drops sub-pixel jitter
# while keeping deliberate motion. Larger than the camera track's exact dedup because the
# cursor is a continuous signal, not the camera's occasional pan.
const POINTER_EPS := ReplayPointerTrackRef.POINTER_EPS

# Whether playback should drive the camera from the presentation track. Off by default,
# so in-app "Watch Replay" keeps free pan/zoom for inspection; the demo recorder
# (DemoRunner) turns it on so CI clips reproduce the recorded framing.
var drive_camera: bool = false
# Whether playback should render the order overlay (move/attack/waypoint markers) over
# the units, so a demo clip shows *what was commanded*, not just the resulting moves.
# Off by default — in-app Watch Replay keeps the orders on the Space-held survey only;
# the demo recorder (DemoRunner) turns it on. Cosmetic, never touches the sim.
var show_demo_orders: bool = false

# The battle's MAP block (BattleMap.serialize's shape) when the recorded battle ran on a
# non-default map: Battle publishes it at record time, save() writes it, start_playback()
# loads it, and Battle._ready() applies it before rebuilding the battlefield. Empty ==
# the default map: nothing is written to the file, so default-map replays (and every
# pre-map replay) keep the exact old shape — an additive field, no version bump, the same
# back-compatibility pattern as the camera/pointer/key tracks above.
var map: Dictionary = {}
# The plan made for the enemy's general before this battle (ModelPlan.checked's shape). Playback
# fights by it and asks no model again. Empty when he planned as the built-in general does; a replay
# then says nothing about it, which is also what one from before this field says.
var general_plan: Dictionary = {}
# Bumped per save so two battles finishing in the same wall-clock second don't
# overwrite each other (the timestamp only has second precision).
var _save_counter: int = 0

# Metadata about the source file, for the HUD.
var loaded_path: String = ""
# Path of the most recent successful save() this session. Preferred over a fresh
# directory scan so a failed save can't silently replay a previous battle.
var last_saved_path: String = ""
# Set by start_playback() when the just-loaded replay's commit_sha differs from this
# build's (BuildInfo.COMMIT_SHA) -- "" when they match or the replay predates this field.
# A player-facing heads-up, not a hard reject like FORMAT_VERSION/PHYSICS_TPS below: most
# commits don't touch anything replay-affecting, so refusing to play would be too strict.
# HUD._ready() shows and clears this once per scene load (see there for why).
var last_load_sha_mismatch: String = ""

# The spawn-layout fingerprint (SpawnFingerprint.of_tree) of the battle this recording ran
# on. Battle publishes it after spawning, exactly like `map` above, so save() can stamp the
# replay with the layout it was recorded against. Empty until Battle sets it (and on a replay
# that predates this field), in which case nothing is written and the load check is skipped.
var spawn_fingerprint: String = ""
# start_playback() loads the recorded replay's stamped fingerprint here; Battle._ready compares
# it against the freshly-spawned layout after re-spawning. Empty = the replay carried no stamp.
var loaded_spawn_fingerprint: String = ""
# Set by Battle._ready (after spawn) when a loaded replay's stamped spawn_fingerprint differs
# from the layout this build actually spawns -- a genuine desync signal (orders were recorded
# against unit positions this build no longer produces), unlike the softer commit_sha heads-up.
# "" when they match or the replay carried no stamp. HUD surfaces and clears it once per load.
var last_load_spawn_mismatch: String = ""


## Begin capturing a fresh live battle. Picks a random seed and clears history.
func start_recording() -> void:
	mode = Mode.RECORD
	if forced_seed >= 0:
		# Deterministic seed for a scripted demo recording (see `forced_seed`).
		seed_value = forced_seed
		forced_seed = -1   # consumed; a later start_recording() randomises normally
	else:
		var picker := RandomNumberGenerator.new()
		picker.randomize()
		seed_value = picker.seed
	rng.seed = seed_value
	_order_stream.reset()
	_camera.reset()
	_pointer.reset()
	_keys.reset()
	_time_scale.reset()
	_fog.reset()
	drive_camera = false
	show_demo_orders = false
	map = {}
	general_plan = {}
	# Cleared for the fresh recording; Battle republishes it after spawning (like `map`).
	spawn_fingerprint = ""
	last_load_spawn_mismatch = ""
	loaded_path = ""
	# Drop the previous battle's save path so a failed save() this battle can't
	# fall back to replaying the wrong one.
	last_saved_path = ""


## Load a saved replay and arm playback. Returns false if the file is unusable.
## The caller is expected to reload the battle scene afterwards; Battle._ready
## will see `mode == PLAYBACK` and re-run from the loaded seed instead of
## starting a new recording.
func start_playback(path: String) -> bool:
	var data := ReplayStorageRef.read_file(path)
	if data.is_empty():
		return false
	if int(data.get("version", 0)) != FORMAT_VERSION:
		push_warning("Replay format mismatch in %s; skipping." % path)
		return false
	# Replays are only valid at the tick rate they were recorded at: orders are
	# stamped with physics ticks, so a different rate would replay them at the
	# wrong wall-clock moments and desync the battle.
	if int(data.get("physics_tps", 0)) != PHYSICS_TPS:
		push_warning("Replay physics tick rate mismatch in %s; skipping." % path)
		return false
	var decoded := ReplayDecoderRef.decode(data)
	# A commit mismatch doesn't necessarily desync (most commits touch nothing replay-
	# affecting), so this is a warning, not a reject -- see last_load_sha_mismatch's doc.
	var recorded_sha: String = str(decoded.get("commit_sha", ""))
	last_load_sha_mismatch = "" if recorded_sha == "" or recorded_sha == BuildInfoRef.COMMIT_SHA \
			else recorded_sha
	if last_load_sha_mismatch != "":
		push_warning("Replay %s was recorded on commit %s; this build is %s." %
				[path, recorded_sha, BuildInfoRef.COMMIT_SHA])

	# ReplayDecoder already parsed the string form into an integer.
	seed_value = decoded.get("seed", 0)
	rng.seed = seed_value
	# The optional map block; absent in pre-map and default-map replays, which
	# then rebuild the default battlefield. Applied by Battle._ready().
	map = decoded.get("map", {})
	general_plan = decoded.get("general_plan", {})
	# The optional spawn-layout stamp (absent in pre-stamp replays, which skip the check).
	# Battle._ready compares it against the freshly-spawned layout and sets
	# last_load_spawn_mismatch on a divergence -- cleared here so a re-load re-checks cleanly.
	loaded_spawn_fingerprint = str(decoded.get("spawn_fingerprint", ""))
	last_load_spawn_mismatch = ""
	_order_stream.orders = decoded.get("orders", [])
	_order_stream.play_index = 0
	# Load the optional presentation (camera) track. Absent in pre-camera replays,
	# which then play with the default static camera.
	_camera.reset()
	_camera.track = decoded.get("camera", [])
	# Load the optional pointer (cursor/selection/drag-box) track. Absent in replays
	# recorded before this track existed, which then play with no cursor overlay.
	_pointer.reset()
	_pointer.track = decoded.get("pointer", [])
	# Load the optional keystroke track. Absent in replays recorded before it existed,
	# which then play with no key chips.
	_keys.reset()
	_keys.track = decoded.get("keys", [])
	# Load the optional time-scale track. Absent in replays recorded before it existed,
	# or when no slow-motion change was ever made -- both then play at a constant 1.0,
	# exactly the pre-existing behaviour.
	_time_scale.reset()
	_time_scale.track = decoded.get("time_scale", [])
	_fog.reset()
	_fog.track = decoded.get("fog_of_war", [])
	loaded_path = path
	mode = Mode.PLAYBACK
	return true


## Return to IDLE for a fresh battle (so the next Battle._ready re-records).
## Keeps the state transition in one place instead of having callers poke `mode`.
func reset() -> void:
	mode = Mode.IDLE
	drive_camera = false
	show_demo_orders = false
	_time_scale.reset()
	_fog.reset()


## The folder replays are saved to (created if needed). For a file picker.
func replays_dir() -> String:
	return ReplayStorageRef.replays_dir()


## RECORD: append an order at the current tick. No-op otherwise.
func record_order(tick: int, uids: Array, pos: Vector2, target_uid: int,
		order_mode: int = 0, formation: int = 0, frontage: int = 0, face: float = INF,
		group_attack: int = 0, anchor_offset: float = 0.0,
		form_up_group: int = -1, walk_advance_toggle: int = 0, reform_toggle: int = 0,
		file_major_reform_mode_toggle: int = -1,
		line_index: int = -1, reinforce: int = 0, explicatio: int = 0,
		explicatio_held: int = 0, explicatio_side: int = 0, explicatio_ground: int = 0,
		duplicatio_march: int = 0, explicatio_opening: int = 0, close_order: int = 0,
		gait: int = -1, knockback_indefinite: bool = false, between_steps: bool = false,
		on_signal: bool = false, abreast: Array = [], press_in_toggle: int = 0) -> void:
	if mode != Mode.RECORD:
		return
	_order_stream.append(ReplayOrderEntryRef.build(tick, uids, pos, target_uid,
			order_mode, formation, frontage, face,
			group_attack, anchor_offset,
			form_up_group, walk_advance_toggle, reform_toggle,
			file_major_reform_mode_toggle,
			line_index, reinforce, explicatio, explicatio_held, explicatio_side,
			explicatio_ground, duplicatio_march, explicatio_opening, close_order,
			gait, knockback_indefinite, between_steps, on_signal, abreast,
			press_in_toggle))


## PLAYBACK: reposition the order-read cursor (via ReplayOrders.rewind_cursor_to_tick)
## and the time-scale read cursor (via ReplayTimeScaleTrack.rewind_cursor_to_tick)
## so the next orders_for_tick(tick)/time_scale_for_tick(tick) call returns exactly
## what's due at `tick` onward -- neither replaying entries already consumed
## before a rewind nor skipping ones a fast-forward jumped past. Used when a
## derived state-snapshot restore (Battle.restore_snapshot) jumps the battle to a
## tick other than the one the cursors naturally advanced to. Both tracks are
## tick-sorted (record-time append and start_playback load order preserve it),
## so a linear scan from the front always lands correctly.
## No-op outside playback.
func rewind_cursor_to_tick(tick: int) -> void:
	if mode != Mode.PLAYBACK:
		return
	_order_stream.rewind_cursor_to_tick(tick)
	_time_scale.rewind_cursor_to_tick(tick)
	_fog.rewind_cursor_to_tick(tick)


## PLAYBACK: return all orders scheduled for `tick` (in record order), advancing
## the read cursor. Returns an empty array when not in playback.
func orders_for_tick(tick: int) -> Array:
	if mode != Mode.PLAYBACK:
		return []
	return _order_stream.orders_for_tick(tick)


## PLAYBACK: the orders of `tick` that were given before the men took that tick's step. Does
## not advance the read cursor. Returns an empty array when not in playback.
func orders_between_steps(tick: int) -> Array:
	return _order_stream.between_steps(tick) if mode == Mode.PLAYBACK else []


## RECORD: capture the camera at `tick`. No-op otherwise. A sample equal to the last
## stored keyframe (same position and zoom) is dropped, so a still camera costs one
## keyframe and only real moves add entries. Cosmetic — never read by the simulation.
func record_camera(tick: int, pos: Vector2, zoom: float) -> void:
	if mode != Mode.RECORD:
		return
	_camera.record_camera(tick, pos, zoom)


## Whether a presentation (camera) track is loaded — true only for replays recorded
## with one. Callers use it to decide whether to drive the camera from the track.
func has_camera_track() -> bool:
	return _camera.has_track()


## PLAYBACK: the camera state to apply at `tick` — the latest keyframe at or before it
## (the camera holds its last framing until the next recorded move; before the first
## keyframe it holds the first). Returns {} when not in playback or no track is loaded.
## Advances an internal cursor, so call it with non-decreasing ticks (as the tick loop
## does); it also tolerates a step back to an earlier tick.
func camera_for_tick(tick: int) -> Dictionary:
	if mode != Mode.PLAYBACK:
		return {}
	return _camera.for_tick(tick)


## RECORD: capture the pointer (cursor world pos, drag-box, selection, armed mode) at
## `tick`. No-op otherwise. A sample that matches the last keyframe — cursor within
## POINTER_EPS, same drag corner, same selection set and mode — is dropped, so a still
## pointer costs one keyframe. Cosmetic — never read by the simulation.
func record_pointer(tick: int, cursor: Vector2, dragging: bool, drag_start: Vector2,
		selection: Array, armed_mode: int) -> void:
	# `mode` here is the Replay member (RECORD/PLAYBACK); the stance is `armed_mode`.
	if mode != Mode.RECORD:
		return
	_pointer.record_pointer(tick, cursor, dragging, drag_start, selection, armed_mode)


## Whether a pointer track is loaded — true only for replays recorded with one.
func has_pointer_track() -> bool:
	return _pointer.has_track()


## PLAYBACK: the pointer state to apply at `tick` — the latest keyframe at or before it
## (holds its last state until the next recorded change), mirroring camera_for_tick.
## Returns {} when not in playback or no track is loaded. Advances an internal cursor, so
## call with non-decreasing ticks; tolerates a step back to an earlier tick.
func pointer_for_tick(tick: int) -> Dictionary:
	if mode != Mode.PLAYBACK:
		return {}
	return _pointer.for_tick(tick)


## PLAYBACK: the cursor position at `tick`, linearly interpolated between the surrounding
## pointer keyframes so the cursor visibly GLIDES between samples instead of snapping --
## the discrete state (selection, drag, stance from pointer_for_tick) still changes at
## keyframe boundaries, only the cursor moves continuously. Holds the first/last position
## outside the track's range. Returns ZERO when not in playback or no track is loaded
## (callers gate on has_pointer_track). Walks the same _pointer_index as pointer_for_tick.
func pointer_cursor_for_tick(tick: int) -> Vector2:
	if mode != Mode.PLAYBACK:
		return Vector2.ZERO
	return _pointer.cursor_for_tick(tick)


## PLAYBACK: positions of orders issued within `window` ticks before `tick`, each with its
## age in ticks, so the overlay can pulse a ring where each order was just commanded. All
## recorded orders are the player's own. Read-only — does not disturb the orders_for_tick
## read cursor. Returns [] outside playback. Orders are tick-sorted, so the scan stops at the
## first future order (no need to walk past `tick`).
func pulses_for_tick(tick: int, window: int) -> Array:
	if mode != Mode.PLAYBACK:
		return []
	return _order_stream.pulses_for_tick(tick, window)


## RECORD: capture the gameplay-hotkey labels pressed at `tick`. No-op otherwise or when
## nothing was pressed. Cosmetic — never read by the simulation.
func record_keys(tick: int, labels: Array) -> void:
	if mode != Mode.RECORD:
		return
	_keys.record_keys(tick, labels)


## PLAYBACK: hotkey labels pressed within `window` ticks before `tick`, each with its age in
## ticks, so the overlay can flash a chip for each recent keypress. Read-only; returns []
## outside playback. The track is tick-sorted, so the scan stops at the first future entry.
func keys_for_tick(tick: int, window: int) -> Array:
	if mode != Mode.PLAYBACK:
		return []
	return _keys.for_tick(tick, window)


## RECORD: append a time_scale change at `tick`. No-op outside RECORD, and when `value`
## matches the currently-active scale (the track's last entry, or 1.0 if none recorded
## yet) -- mirrors the camera/pointer tracks' "drop unchanged samples" convention. Unlike
## record_keys, this feeds the simulation on playback (see the track's own doc above); it
## is not cosmetic.
func record_time_scale_change(tick: int, value: float) -> void:
	if mode != Mode.RECORD:
		return
	_time_scale.record_time_scale_change(tick, value)


## PLAYBACK: the new Engine.time_scale to apply at `tick`, or -1.0 if the track has no entry
## due this exact tick (every legitimate time_scale value is positive, so -1.0 is an unused
## sentinel). Advances the read cursor like orders_for_tick -- call once per tick, in tick
## order, before that tick opens. Returns -1.0 outside playback.
func time_scale_for_tick(tick: int) -> float:
	if mode != Mode.PLAYBACK:
		return -1.0
	return _time_scale.for_tick(tick)


## PLAYBACK: whether the pace changes on a tick after `tick` and before `until`.
func time_scale_changes_between(tick: int, until: int) -> bool:
	return mode == Mode.PLAYBACK and _time_scale.changes_between(tick, until)


## RECORD: initialize starting fog state for dedup against the battle's initial map fog.
func init_fog(initial_fog: bool) -> void:
	_fog.init_state(initial_fog)


## RECORD: append a fog transition at `tick`. No-op outside RECORD, and when `value`
## matches the currently-active fog state.
func record_fog_change(tick: int, value: bool) -> void:
	if mode != Mode.RECORD:
		return
	_fog.record_fog_change(tick, value)


## PLAYBACK: 1 if fog enabled at tick, 0 if disabled, or -1 if no change due.
## Advances the read cursor. Returns -1 outside playback.
func fog_for_tick(tick: int) -> int:
	if mode != Mode.PLAYBACK:
		return -1
	return _fog.for_tick(tick)


## PLAYBACK: form-up (drag-deploy) orders issued within `window` ticks before `tick`,
## each as {x, y (centre), face (radians), frontage, age, uid (the slice's unit, -1 when
## the order carried none)}, so the overlay can replay the dragged flank line on that
## unit's own grid pitch. Read-only; [] outside playback. Tick-sorted, so the scan stops
## at the first future order.
func form_ups_for_tick(tick: int, window: int) -> Array:
	if mode != Mode.PLAYBACK:
		return []
	return _order_stream.form_ups_for_tick(tick, window)


## Persist the recorded battle. Returns the file path, or "" if nothing/failed.
func save(result: String, duration_ticks: int) -> String:
	if mode != Mode.RECORD:
		return ""
	if not ReplayStorageRef.ensure_dir():
		return ""
	var path := ReplayStorageRef.timestamped_path(_save_counter)
	_save_counter += 1
	var state := {
		"seed": seed_value,
		"result": result,
		"duration_ticks": duration_ticks,
		"commit_sha": BuildInfoRef.COMMIT_SHA,
		"orders": _orders,
		"map": map,
		"general_plan": general_plan,
		"spawn_fingerprint": spawn_fingerprint,
		"git_dirty_status": BuildInfoRef.git_dirty_status(),
		"camera": _camera_track,
		"pointer": _pointer_track,
		"keys": _key_track,
		"time_scale": _time_scale_track,
		"fog_of_war": _fog_track,
	}
	var payload := ReplayCodecRef.encode(state)
	if not ReplayStorageRef.write_text(path, JSON.stringify(payload, "  ")):
		return ""
	last_saved_path = path
	return path
