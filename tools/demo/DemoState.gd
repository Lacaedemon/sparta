class_name DemoState
## Serialization for the demo state-dump path (see demos/README.md, "Verifying a demo by
## state (AI verification)"). Turns authoritative game state into a compact, readable
## JSON-ready Dictionary at a chosen tick, so an AI reviewer (or a test) can assert on exact
## values — a unit's state, morale, position — instead of interpreting a rendered frame. It
## is the machine-readable companion to the PNG frame capture (DemoFrames).
##
## The name/summary helpers up top are deterministic functions of their arguments — no node
## lookups, no engine globals — so they are directly unit-testable like DemoFrames /
## CameraKeyframes. The snapshot builders at the bottom (unit_record/build_snapshot) do read
## live Unit nodes, but stay deterministic readers shared by both dump paths: the
## scripted-input recorder (DemoInputRecorder) and the replay-playback sink (DemoStateSink).

const WorldScaleRef = preload("res://scripts/WorldScale.gd")
# soldiers_at_block_terrain_edge's tolerance beyond a man's body radius, so a man the terrain
# backstop holds on the margin still counts after another pass nudges him within the tick.
const TERRAIN_EDGE_BAND: float = 1.0   # tuned in wu

## Unit.State int -> readable name. Mirrors `enum State { IDLE, MOVING, FIGHTING, ROUTING, DEAD }`
## on Unit.gd. Kept as an explicit table (not a reflected enum) so the dump names stay stable
## even if the enum gains members, and an out-of-range int reads as "UNKNOWN(<n>)" rather than
## silently dropping.
const STATE_NAMES := {
	0: "IDLE",
	1: "MOVING",
	2: "FIGHTING",
	3: "ROUTING",
	4: "DEAD",
}

## Unit.formation_mode int -> readable name. Must carry an entry for every int-valued
## FORMATION_* const on Unit.gd; a mode with no entry serializes as the FORMATION(<n>)
## fallback token instead of its name. Deliberately not restated here -- a second copy
## of the list is what left this table's own docstring a mode behind. test_demo_state
## derives the const set and fails if this table falls behind it.
const FORMATION_NAMES := {
	0: "NORMAL",
	1: "TIGHT",
	2: "LOOSE",
	3: "SQUARE",
	4: "SHIELD_WALL",
	5: "TESTUDO",
	6: "SCHILTRON",
}

## Unit.current_maneuver() int -> readable name. Mirrors `enum Maneuver { IDLE, MARCHING,
## FIGHTING, CONVERSIO, QUARTER_TURN, WHEELING, FILE_DOUBLE_DEEPEN, FILE_DOUBLE_WIDEN,
## NUDGE_SIDESTEP, NUDGE_BACKSTEP, NUDGE_FORWARD_STEP, CYCLE_CHARGE, COUNTERMARCH,
## REINFORCING }` on Unit.gd.
const MANEUVER_NAMES := {
	0: "IDLE",
	1: "MARCHING",
	2: "FIGHTING",
	3: "CONVERSIO",
	4: "QUARTER_TURN",
	5: "WHEELING",
	6: "FILE_DOUBLE_DEEPEN",
	7: "FILE_DOUBLE_WIDEN",
	8: "NUDGE_SIDESTEP",
	9: "NUDGE_BACKSTEP",
	10: "NUDGE_FORWARD_STEP",
	11: "CYCLE_CHARGE",
	12: "COUNTERMARCH",
	13: "REINFORCING",
}

## Unit.countermarch_variant() int -> readable name. Mirrors `enum CountermarchVariant {
## MACEDONIAN, LACONIAN, CHORAL }` on Unit.gd.
const COUNTERMARCH_VARIANT_NAMES := {
	0: "MACEDONIAN",
	1: "LACONIAN",
	2: "CHORAL",
}

## The node groups that together hold every combat unit still on the field. A unit lives in
## exactly one at a time: "units" while fightable, "routers" while ROUTING (Unit._rout()
## moves it over; _rally() moves it back). A snapshot must walk BOTH — walking "units" alone
## makes a unit vanish from the transcript mid-rout, hiding exactly the arc (state ROUTING,
## morale recovering, position fleeing) the dump exists to expose. Same union
## Battle._team_in_play() scans when deciding whether a team is still in play.
const COMBAT_GROUPS := ["units", "routers"]

## Mirrors `enum SubunitStructure { NONE, FILE_GROUP, LATERAL_HALVES, GROUP }` on Unit.gd, the
## same way STATE_NAMES and FORMATION_NAMES above mirror theirs -- kept as a local table so this
## helper stays readable from tooling that never loads the gameplay scripts.
const SUBUNIT_STRUCTURE_NAMES := {
	0: "NONE",
	1: "FILE_GROUP",
	2: "LATERAL_HALVES",
	3: "GROUP",
}


## Map an int to a name via a table, falling back to "UNKNOWN(<n>)" for an unmapped value so a
## new enum member surfaces as a visible, greppable token instead of a missing field.
static func name_from(table: Dictionary, value: int, fallback_prefix: String) -> String:
	return table.get(value, "%s(%d)" % [fallback_prefix, value])


static func state_name(value: int) -> String:
	return name_from(STATE_NAMES, value, "STATE")


static func formation_name(value: int) -> String:
	return name_from(FORMATION_NAMES, value, "FORMATION")


static func maneuver_name(value: int) -> String:
	return name_from(MANEUVER_NAMES, value, "MANEUVER")


## A weapon type id as the registry's own display name. Unlike the enum-name helpers around
## it there is no parallel name table to keep in step: the interned Weapon already carries the
## display name every other surface shows, so the transcript reads the same word the HUD does.
static func weapon_name(type_id: int) -> String:
	var w: Weapon = LoadoutRegistry.weapon(type_id)
	return w.display_name if w != null else "WEAPON_%d" % type_id


static func subunit_structure_name(value: int) -> String:
	return name_from(SUBUNIT_STRUCTURE_NAMES, value, "SUBUNIT_STRUCTURE")


static func countermarch_variant_name(value: int) -> String:
	return name_from(COUNTERMARCH_VARIANT_NAMES, value, "COUNTERMARCH_VARIANT")


## How many of `u`'s men are still following in the explicatio or duplicatio drill under way,
## null when none is under way (the unit record's explicatio_following).
static func explicatio_following(u: Node):
	if not u.explicatio_drill_active():
		return null
	var n: int = 0
	for flag in u._explicatio_following:
		n += flag
	return n


## How many of `u`'s men wait in their unopened old files, files first, as the last battle tick
## kept it (Unit._explicatio_waited), null when no drill is under way (the unit record's
## explicatio_waiting). Reads the kept flags, never the plan, so this read writes nothing.
static func explicatio_waiting(u: Node):
	if not u.explicatio_drill_active():
		return null
	return u._explicatio_waited.count(1)


## An order_mode int -> its readable name using Battle.ORDER_MODE_NAMES (passed in so this
## stays node-free and testable). Falls back to "MODE(<n>)" for an unmapped value.
static func order_mode_name(order_mode_names: Dictionary, value: int) -> String:
	return name_from(order_mode_names, value, "MODE")


## Order two unit records by uid, for sort_custom.
static func _uid_less(a: Dictionary, b: Dictionary) -> bool:
	return a["uid"] < b["uid"]


## Sort unit records by uid, in place, returning the array. Group enumeration order shifts
## when a unit changes groups — a router leaves "units" for "routers", and a rallied unit
## re-enters "units" at the END of the group — so raw group order reshuffles the transcript
## between ticks. A fixed uid order keeps tick-to-tick records aligned for diffing.
static func sort_records_by_uid(records: Array) -> Array:
	records.sort_custom(_uid_less)
	return records


## Number of decimal places when dumping spatial coordinates (positions, slots, facings).
const POSITION_DECIMAL_PLACES := 2


## Round a float to `places` decimals for compact, readable JSON — raw sim floats carry a long
## fractional tail that adds noise without helping a reviewer assert on a value.
static func round_to(value: float, places: int = POSITION_DECIMAL_PLACES) -> float:
	var factor: float = pow(10.0, places)
	return round(value * factor) / factor


## A rounded [x, y] pair for a Vector2, for JSON. Keeps positions/facings readable.
static func vec2_pair(v: Vector2, places: int = POSITION_DECIMAL_PLACES) -> Array:
	return [round_to(v.x, places), round_to(v.y, places)]


## Summarize a regiment's per-soldier bodies without dumping the full 44-byte/soldier arrays.
## Given the world-space soldier positions, the prone timers (index-aligned; prone > 0 means
## down), and optionally the encirclement-broken flags (index-aligned; 1 means the soldier has
## individually broken from a SHIELD_WALL/TESTUDO stance -- see Unit._sim_soldier_broken /
## SoldierEncirclement), returns {count, centroid:[x,y], bbox:[w,h], prone_count, broken_count}.
## `broken` defaults to an empty array (every pre-existing 2-argument call site keeps reading
## broken_count as 0, matching a formation that never breaks). An empty body list yields a
## zeroed summary (centroid [0,0], bbox [0,0], counts 0) so a routed/empty unit still serializes.
## Pure: reads only its array arguments.
static func soldier_summary(positions: PackedVector2Array, prone: PackedFloat32Array,
		broken: PackedByteArray = PackedByteArray()) -> Dictionary:
	var count: int = positions.size()
	if count == 0:
		return {"count": 0, "centroid": [0.0, 0.0], "bbox": [0.0, 0.0], "prone_count": 0, "broken_count": 0}
	var sum: Vector2 = Vector2.ZERO
	var min_p: Vector2 = positions[0]
	var max_p: Vector2 = positions[0]
	for p in positions:
		sum += p
		min_p.x = minf(min_p.x, p.x)
		min_p.y = minf(min_p.y, p.y)
		max_p.x = maxf(max_p.x, p.x)
		max_p.y = maxf(max_p.y, p.y)
	var centroid: Vector2 = sum / float(count)
	var prone_count: int = 0
	var prone_n: int = prone.size()
	for i in range(count):
		if i < prone_n and prone[i] > 0.0:
			prone_count += 1
	var broken_count: int = 0
	var broken_n: int = broken.size()
	for i in range(count):
		if i < broken_n and broken[i] == 1:
			broken_count += 1
	return {
		"count": count,
		"centroid": vec2_pair(centroid),
		"bbox": [round_to(max_p.x - min_p.x), round_to(max_p.y - min_p.y)],
		"prone_count": prone_count,
		"broken_count": broken_count,
	}


## How many beats a unit's men strike on: of the men still recovering from a blow, the number of
## different waits left in `waits` (Unit._sim_attack_cd), to a hundredth of a second. 1 when all of
## them struck on the same tick, 0 when no man is recovering.
static func blow_beats(waits: PackedFloat32Array) -> int:
	var beats := {}
	for wait in waits:
		if wait > 0.0:
			beats[roundi(wait * 100.0)] = true
	return beats.size()


## How many of `positions` stand inside impassable terrain registered on `field` -- the
## direct reading of "did any man end up inside a hill", so a demo can pin it with a
## plain `expect` entry. 0 when no field is active. Pure: reads only its arguments.
static func soldiers_in_block_terrain(positions: PackedVector2Array, field: PathField) -> int:
	if field == null:
		return 0
	var inside: int = 0
	for p in positions:
		if field.is_blocked(p):
			inside += 1
	return inside


## The largest of `compression` (Unit._sim_compression: the force each man was pressed with on
## the last soldier tick), 0 when it is empty. Pure: reads only its argument.
static func compression_max(compression: PackedFloat32Array) -> float:
	var most: float = 0.0
	for f in compression:
		most = maxf(most, f)
	return most


## How many of `positions` stand at the edge of impassable terrain registered on `field`:
## outside every drawn rect, but within `radius` + `band` of one. The soldier terrain backstop
## (SoldierBodies._keep_out_of_terrain) holds a man running into a hill on exactly that
## margin, its drawn edge grown by his body radius, so this is the direct reading of "how many
## men are pressed against the hill" -- which soldiers_in_block_terrain cannot see, since the
## backstop keeps them outside the drawn rect. `band` absorbs the nudges later passes give a
## held man within the tick. 0 when no field is active. Pure: reads only its arguments.
static func soldiers_at_block_terrain_edge(positions: PackedVector2Array, field: PathField,
		radius: float, band: float = TERRAIN_EDGE_BAND) -> int:
	if field == null:
		return 0
	var drawn: Array[Rect2] = field.block_rects()
	var at_edge: int = 0
	for p in positions:
		if PathField.inside_any_rect(p, drawn):
			continue
		for r in drawn:
			if PathField._distance_to_rect(p, r) <= radius + band:
				at_edge += 1
				break
	return at_edge


## Metric mirrors for the dev-facing dump: every user-facing number already displays in
## metric (DistanceLegend), and these carry the same convention onto the state dump so a
## reviewer reads metres/m-per-s without dividing by the world scale by hand. Additive --
## the wu fields stay exactly as they were, so existing tooling and tests keep reading
## them. Positions round to 3 places (millimetres); conversions reuse DistanceLegend's
## own pure statics rather than re-deriving them.
static func vec2_pair_m(v: Vector2, wu_per_m: float) -> Array:
	return [round_to(DistanceLegend.metres_for_world(v.x, wu_per_m), 3),
			round_to(DistanceLegend.metres_for_world(v.y, wu_per_m), 3)]


## Speed in m/s for a world-units/sec value, rounded for the dump. `speed_scale` mirrors
## the loadout conversion (Battle.SPEED_SCALE) so the figure reads back in the same m/s
## the loadout declared.
static func mps(world_speed: float, wu_per_m: float, speed_scale: float = 1.0) -> float:
	return round_to(DistanceLegend.mps_for_world_speed(world_speed, wu_per_m, speed_scale), 3)


## The metric companion of soldier_summary(): centroid and bbox in metres, derived from
## the SAME positions so the two summaries can never disagree. Count fields aren't
## repeated -- they're unitless and live in the wu summary.
static func soldier_summary_m(positions: PackedVector2Array, wu_per_m: float) -> Dictionary:
	var count: int = positions.size()
	if count == 0:
		return {"centroid_m": [0.0, 0.0], "bbox_m": [0.0, 0.0]}
	var sum: Vector2 = Vector2.ZERO
	var min_p: Vector2 = positions[0]
	var max_p: Vector2 = positions[0]
	for p in positions:
		sum += p
		min_p.x = minf(min_p.x, p.x)
		min_p.y = minf(min_p.y, p.y)
		max_p.x = maxf(max_p.x, p.x)
		max_p.y = maxf(max_p.y, p.y)
	return {
		"centroid_m": vec2_pair_m(sum / float(count), wu_per_m),
		"bbox_m": [round_to(DistanceLegend.metres_for_world(max_p.x - min_p.x, wu_per_m), 3),
				round_to(DistanceLegend.metres_for_world(max_p.y - min_p.y, wu_per_m), 3)],
	}


# --- snapshot builders (shared by DemoInputRecorder and DemoStateSink) ------

## Build the snapshot Dictionary for `tick`: battle-level tick plus a per-unit record. Walks
## the "units" + "routers" union (COMBAT_GROUPS) so a ROUTING unit — which has left "units"
## for "routers" and may yet rally — still appears in every snapshot with its state, morale,
## and position; its record is distinguished by `state: "ROUTING"`. Records are sorted by uid
## so the order stays stable while units change groups mid-rout/rally. `order_mode_names` and
## `speed_scale` come from the live Battle node (its ORDER_MODE_NAMES / SPEED_SCALE); `full`
## also embeds the raw per-soldier arrays for deep debugging.
## A dump moves no drill on. The men's slots and the grid's extent read each unit's drill plan
## (Unit._refresh_explicatio_follow), and a unit's grid reads its relief partner's too, so every
## unit's drill fields are taken before any record is read and put back after
## (Unit.explicatio_drill_fields). Which unit's record reads a plan first changes no record: a
## read gives the plan the same tick's men give whoever asks, and the fields a record reads
## directly (the men still following, the men waiting) are ones no plan read writes.
## TODO(#2166): the slot assignment formation_slots may fill on a read is not put back yet.
static func build_snapshot(tree: SceneTree, tick: int, order_mode_names: Dictionary,
		speed_scale: float, full: bool) -> Dictionary:
	var units: Array = []
	for group in COMBAT_GROUPS:
		units.append_array(tree.get_nodes_in_group(group))
	var kept: Array = []
	for u in units:
		kept.append(u.explicatio_drill_fields())
	var units_out: Array = []
	for u in units:
		units_out.append(unit_record(u, order_mode_names, speed_scale, full))
	var snap: Dictionary = {"tick": tick, "units": sort_records_by_uid(units_out)}
	var hud_nodes: Array = tree.get_nodes_in_group("hud")
	if not hud_nodes.is_empty():
		var hud: Node = hud_nodes[0]
		if hud != null and is_instance_valid(hud) and hud.has_method("hud_state"):
			snap["hud"] = hud.hud_state()
	var ghost_nodes: Array = tree.get_nodes_in_group("fog_ghosts")
	if not ghost_nodes.is_empty():
		var gl: Node = ghost_nodes[0]
		if gl != null and is_instance_valid(gl) and gl.has_method("ghost_records"):
			snap["ghosts"] = gl.ghost_records()
	var fog_overlay_nodes: Array = tree.get_nodes_in_group("fog_overlay")
	if not fog_overlay_nodes.is_empty():
		var fo: Node = fog_overlay_nodes[0]
		if fo != null and is_instance_valid(fo) and fo.has_method("terrain_stats"):
			snap["fog_terrain"] = fo.terrain_stats()
	for i in range(units.size()):
		units[i].put_back_explicatio_drill(kept[i])
	return snap


## One unit's readable record. Reads Unit fields directly and maps the enum ints to names
## (State/formation here, order_mode via the caller-supplied Battle.ORDER_MODE_NAMES).
## target_enemy is dumped as its uid (or null) so a snapshot references units by the same
## stable id, not a node path.
## Its slots and grid read the unit's drill plan and its relief partner's, which writes their
## drill fields: build_snapshot puts them back, and any other caller must take and put them back
## itself, for the unit and its partner both (Unit.explicatio_drill_fields).
static func unit_record(u: Node, order_mode_names: Dictionary, speed_scale: float,
		full: bool) -> Dictionary:
	var target_uid = u.target_enemy.uid \
			if u.target_enemy != null and is_instance_valid(u.target_enemy) else null
	var rec: Dictionary = {
		"uid": u.uid,
		"name": u.unit_name,
		"team": u.team,
		"visible": u.visible,
		"position": vec2_pair(u.position),
		# Metric mirror of position, per the units convention: dev-facing numbers read in
		# metres like every user-facing surface already does. The wu field above stays.
		"position_m": vec2_pair_m(u.position, WorldScaleRef.WU_PER_M),
		"facing": vec2_pair(u.facing),
		# Where the unit is actually heading, after any order clamp: on a sample taken while it
		# is still marching, a unit heading short of the point it was ordered to reads as a
		# clamp when this sits short of it too. Null while it has no move target, which
		# includes every tick after it has arrived.
		"move_target": vec2_pair(u.move_target) if u.has_move_target else null,
		# The point the latest write to move_target asked for (any source: an order, a
		# promoted leg, a disengage or relief step), before that clamp: one sample shows the
		# request and what the clamp made of it. It keeps the last request after the unit
		# arrives or its order is cancelled, and is null only before the first write.
		"requested_move_target": vec2_pair(u.requested_move_target) \
				if u.has_requested_move_target else null,
		"morale": round_to(u.morale, 1),
		"state": state_name(u.state),
		"formation": formation_name(u.formation_mode),
		# Live slot-center pitches (already density-scaled). Same identity for
		# foot and horse; cavalry is anisotropic (file vs rank). Top-level so a
		# HUD-consistency check can rebuild "1 x 3 m" without a FULL dump.
		"file_pitch": round_to(u.file_pitch_wu(), 4),
		"rank_pitch": round_to(u.rank_pitch_wu(), 4),
		# Player-facing caption the HUD button shows -- dumped so the analyzer
		# can compare without loading Unit (Settings autoload is missing under
		# godot -s).
		"formation_label": u.formation_summary(),
		# Durable frontage (phase 5): the file count a FRONTAGE order last wrote (or the
		# type-derived default when none has). Like formation/order_mode/rank_relief, this is
		# mode-layer state a completed order writes and that then persists as queryable Unit
		# state -- UnitFormation.frontage is the same pure lookup the sim itself uses.
		"frontage": UnitFormation.frontage(u),
		# Physics-frame stamp of the last set_frontage() or reinforcement insertion call.
		"last_reshape_tick": u._last_reshape_tick,
		# Physics-frame stamp of the last near-quarter re-deal an order made
		# (Unit._last_redeal_tick), which DemoDefects judges as a reshape's transit like the stamp
		# above.
		"last_redeal_tick": u._last_redeal_tick,
		# True while a hold_position_anchor window is in effect (e.g. during reinforcement arrival).
		"anchor_held": u.position_anchor_held(),
		# True while a rallied unit's men still shed their flight's speed (Unit.shedding_flight):
		# DemoDefects' speed ceiling then allows them the flee pace they are still running at,
		# as for a router.
		"rally_halting": u.shedding_flight(),
		"soldiers": u.soldiers,
		"current_speed": round_to(u._current_speed, 1),
		"current_speed_mps": mps(u._current_speed, WorldScaleRef.WU_PER_M, speed_scale),
		# Mean per-soldier stamina (the far tier's aggregate scalar once demoted), so a
		# gait's drain is verifiable straight off the transcript without a FULL dump.
		"stamina_mean": round_to(u.mean_soldier_stamina(), 1),
		"order_mode": order_mode_name(order_mode_names, u.order_mode),
		# Intra-unit rank-relief mode (phase 3): whether rear ranks rotate forward to
		# relieve their own fighting line. A durable mode like formation, so a stance
		# order's write is verifiable straight off the transcript.
		"rank_relief": u.rank_relief,
		# The weapon this regiment is HOLDING right now, by display name. Durable mode-layer
		# state in the same sense as rank_relief and formation above: a switch-weapon order
		# rewrites it and it then persists, so the order's write is verifiable straight off
		# the transcript rather than only from the rendered silhouette. Reads the held weapon,
		# not the deployed one -- a regiment that has drawn its second carried weapon reads
		# that weapon here while its spawn fingerprint keeps hashing what it deployed with.
		"weapon": weapon_name(u.weapon_type_id),
		# The subunit this regiment's type (or roster name) declares it is organised into, and
		# that subunit's target headcount. DECLARATION ONLY -- no layout code reads either, so
		# these appear here to make the declaration verifiable straight off the transcript
		# rather than only from the loadout source. See Unit.subunit_structure and
		# docs/subunit-structure-design.md.
		"subunit_structure": subunit_structure_name(u.subunit_structure),
		"subunit_size": u.subunit_size,
		# Battle AI phase 4 (docs/battle-ai-design.md): which AI subcommander group (if any)
		# this unit is currently delegated to, and the rank title resolved from the player's
		# own doctrine profile at delegation time. Both null for a non-delegated (ordinary
		# player-controlled) unit -- see Unit.player_group_id / Unit.subcommander_rank_title.
		"delegated_group_id": u.player_group_id if u.is_delegated() else null,
		"subcommander_rank": u.subcommander_rank_title if u.is_delegated() else null,
		"target_enemy_uid": target_uid,
		"engaged": u.is_engaged(),
		# Pure-proximity contact (Unit._in_enemy_contact) -- distinct from "engaged" (a combat-
		# state decision): a "disengaging" unit (a plain move order with no attack target) can
		# read in_enemy_contact: true, engaged: false simultaneously -- its soldiers physically
		# resist an enemy it's touching without ever deciding to fight it. See
		# Unit.contact_soldier_indices' own doc comment.
		"in_enemy_contact": u._in_enemy_contact,
		"under_fire": u._under_fire,
		"under_fire_can_reply": u._under_fire_can_reply,
		"missile_ammo": u.missile_ammo if u.is_ranged else null,
		# A single readable label for the in-progress drill/maneuver, consolidating
		# current_order/order_phase/order_mode into one field a verifier can read directly --
		# e.g. a conversio and a centre-pivot both otherwise read as current_order: "MOVE"/
		# order_phase: "TURN" or current_order: "QUARTER_TURN" respectively, so this spares a
		# reader from reconstructing the distinction by hand. See Unit.current_maneuver().
		"maneuver": maneuver_name(u.current_maneuver()),
		# Which exelismos variant a "maneuver": "COUNTERMARCH" is running (null otherwise) --
		# maneuver alone can't distinguish Macedonian/Laconian/Choral. See
		# Unit.countermarch_variant().
		"countermarch_variant": countermarch_variant_name(u.countermarch_variant()) \
				if u.countermarch_variant() >= 0 else null,
		# How many men of an explicatio or duplicatio drill under way are still following the
		# man they follow (Unit._advance_explicatio_drill), null when no drill is under way: a
		# drill ends only once no man still follows and every man stands on his place, so a
		# count that never reaches null is a drill some man never finishes (one the rock holds
		# short stays in it until a new order or contact ends it).
		"explicatio_following": explicatio_following(u),
		# How many men wait in their unopened old files, files first, null when no drill is under
		# way: a count that never reaches 0 is a file that never goes.
		"explicatio_waiting": explicatio_waiting(u),
		# The formation's simulation tier (docs/large-scale-simulation-design.md): CLOSE runs
		# the full per-soldier arrays, FAR is the aggregate record with no individual bodies.
		# Serialized as the readable name via FormationTier's own stable table.
		"tier": FormationTier.tier_name(u.tier),
		# Phase 1 of the unified orders-queue design (docs/orders-queue-design.md): the head
		# of the orders queue -- the single, transcript-visible source of truth for "what is
		# this unit doing right now," including its active phase for a phased order (e.g. a
		# move-to-rear about-face vs its march). null when the unit is idle (no current order).
		"current_order": Order.type_name(u.current_order.type) if u.current_order != null else null,
		# effective_phase_name(), not a plain phase_name(phase) read: a rear-move/lateral-
		# pivot composite's TURN/MARCH/RETURN_TURN now lives in which child of the order
		# tree is active (docs/atomic-order-decomposition-design.md), not in `phase`
		# itself, so this bridges back to the same reported vocabulary the transcript has
		# always used.
		"order_phase": u.current_order.effective_phase_name() if u.current_order != null else null,
		# The current order's pending terminal condition, e.g. "Hold: until
		# enemy_in_range" from the design doc becomes order_guard: "ENEMY_IN_RANGE" here --
		# null when the order carries no guard (or there is no current order at all), so a
		# reader can tell "unconditional order" apart from "guard not yet satisfied."
		"order_guard": Order.guard_name(u.current_order.guard) \
				if u.current_order != null and u.current_order.guard != Order.Guard.NONE else null,
		# Phase 5: the not-yet-current queued orders behind current_order, for full
		# plan legibility (the design doc's "optionally the queue tail"). Each entry is just
		# the order's type name -- current_order/order_phase/order_guard already cover the
		# one that's actually executing, so the tail only needs to answer "and then what."
		# Empty (not null) when nothing is queued, so a reader doesn't have to special-case
		# "no current order" (current_order null) vs "current order, nothing queued behind
		# it" (queue_tail []).
		"queue_tail": queue_tail(u),
	}
	# A far-tier formation has no individual bodies, so its record carries NO per-soldier
	# payload at all -- not even a zeroed summary. The explicit `tier` field above is what
	# lets a reader tell "no soldiers to summarize" (FAR) apart from "per-soldier detail not
	# requested" (a close-tier dump without SPARTA_DEMO_STATE_FULL, which still gets the
	# compact soldier_summary but no soldiers_full arrays).
	if u.tier != FormationTier.FAR:
		rec["soldier_summary"] = soldier_summary(u._sim_soldier_pos, u._sim_prone, u._sim_soldier_broken)
		rec["soldier_summary_m"] = soldier_summary_m(u._sim_soldier_pos, WorldScaleRef.WU_PER_M)
		rec["soldiers_in_block_terrain"] = soldiers_in_block_terrain(u._sim_soldier_pos, PathField.for_unit(u))
		rec["soldiers_wading"] = WaterUnderfoot.wading(u._sim_soldier_pos)
		rec["blow_beats"] = blow_beats(u._sim_attack_cd)
		rec["soldiers_at_block_terrain_edge"] = soldiers_at_block_terrain_edge(
				u._sim_soldier_pos, PathField.for_unit(u), u.soldier_body_radius())
		# The deepest any man of this unit stands inside another body's touching distance, any
		# unit's (PushBackOverlap.deepest_overlap), and the most force any of its men is pressed
		# with this tick (Unit._sim_compression), so a demo can pin "no body overlaps" and "the
		# pressed men are compressed" with plain expect entries.
		rec["body_overlap_max"] = round_to(PushBackOverlap.deepest_overlap(u,
				u.get_tree().get_nodes_in_group("units") + u.get_tree().get_nodes_in_group("routers")) \
				if u.is_inside_tree() else 0.0, 3)
		rec["compression_max"] = round_to(compression_max(u._sim_compression), 1) \
				if u._sim_compression.size() == u._sim_soldier_pos.size() else -1.0   # stale: unread
		if full:
			rec["soldiers_full"] = soldier_arrays(u)
			rec["motion_ref"] = motion_ref(u)
	# How cold the unit's men are (ColdWater), only where cold water has chilled them.
	if ColdWater.mean(u) > 0.0:
		rec["cold_mean_c"] = round_to(ColdWater.mean(u), 2)
	return rec


## Type names of the queued orders BEHIND u.current_order, in queue order (u.orders[0] is
## current_order itself, already reported separately -- see sort_records_by_uid's sibling
## note on why records stay stable: orders[1:] is a plain array slice, no group reshuffling
## to guard against here). Mirrors Unit.queued_move_points' "everything after the head"
## shape but reports every order kind, not just MOVE legs.
static func queue_tail(u: Node) -> Array:
	var tail: Array = []
	for i in range(1, u.orders.size()):
		tail.append(Order.type_name(u.orders[i].type))
	return tail


## The raw per-soldier arrays for one unit, for --full deep debugging. Positions, facings,
## and ordered slots are world-space Vector2s flattened to [x, y] pairs; hp/prone/stamina
## are index-aligned floats. `slots` is the unit's CANONICAL slot grid
## (Unit.soldier_world_slots) at the same tick -- the ordered shape the bodies chase --
## dumped from the sim's own slot math so an offline analyzer comparing ordered vs actual
## geometry (DemoDefects) never re-derives it and can't drift from the game. The slots read the
## unit's drill plan, and its relief partner's too while the partner opens a corridor through the
## files, which writes their drill fields: build_snapshot puts them back, and any other caller
## must take and put them back itself, for the unit and its partner both
## (Unit.explicatio_drill_fields).
static func soldier_arrays(u: Node) -> Dictionary:
	var positions: Array = []
	for p in u._sim_soldier_pos:
		positions.append(vec2_pair(p))
	var facings: Array = []
	for fdir in u._sim_body_facing:
		facings.append(vec2_pair(fdir))
	var slots: Array = []
	for s in u.soldier_world_slots(u.soldiers):
		slots.append(vec2_pair(s))
	var broken: Array = []
	for b in u._sim_soldier_broken:
		broken.append(int(b))
	# 1 for a rider riding a runner down (SoldierPursuitStep.chasing): off his place by design, so
	# DemoDefects leaves him out of the shape it judges (DemoChasers).
	# So is a rallied man still pulling up from his flight (Unit.pulling_up), and a rider riding
	# back to his place from a chase (SoldierPursuitStep.riding_back).
	var chasing: Array = []
	var pulling_up: Array = []
	var riding_back: Array = []
	for i in range(u._sim_soldier_pos.size()):
		chasing.append(1 if i < u._sim_chase_dir.size() and u._sim_chase_dir[i] != Vector2.ZERO
				else 0)
		pulling_up.append(1 if u.pulling_up(i) else 0)
		riding_back.append(1 if SoldierPursuitStep.riding_back(u, i) else 0)
	return {
		"pos": positions,
		"facing": facings,
		"slots": slots,
		"hp": rounded_floats(u._sim_soldier_hp),
		"prone": rounded_floats(u._sim_prone),
		"stamina": rounded_floats(u._sim_soldier_stamina),
		"compression": rounded_floats(u._sim_compression)
				if u._sim_compression.size() == u._sim_soldier_pos.size() else [],
		"broken": broken,
		"chasing": chasing,
		"pulling_up": pulling_up,
		"riding_back": riding_back,
		"relations": relations(u),
	}


## Who each man follows and dresses on (DemoRelations.plan), read off the unit's grid as laid
## out before a drill or a corridor bends it, so it holds for every layout. How far apart they are
## to stand is read off the grid with its files opened, while a relief partner passes through. A square's
## grid is isotropic at the file pitch. The offsets and the dress offsets dump as (right, behind)
## pairs; the leaders and the dressing men as indices into the same arrays, -1 for none.
static func relations(u: Node) -> Dictionary:
	var local: PackedVector2Array = u.formation_slots(u.soldiers, false, false)
	var rank_pitch: float = u.file_pitch_wu() if u.in_square() else u.rank_pitch_wu()
	var mirror: float = -1.0 if u._formation_mirror_x else 1.0
	var plan: Dictionary = DemoRelations.plan(local, mirror, u.file_pitch_wu(), rank_pitch)
	var apart: Dictionary = DemoRelations.opened_offsets(plan, local,
			u.formation_slots(u.soldiers, true, false), mirror)
	var offsets: Array = []
	for o in apart["offsets"]:
		offsets.append(vec2_pair(o))
	var dress_offsets: Array = []
	for o in apart["dress_offsets"]:
		dress_offsets.append(vec2_pair(o))
	# 1 for each man of an explicatio or duplicatio drill under way who has not yet taken his place
	# (Unit._explicatio_following), empty when no drill is under way: the relations above are
	# the finished grid's, which a man still walking to his place does not yet stand in.
	var following: Array = []
	if u.explicatio_drill_active() and u._explicatio_following.size() == u.soldiers:
		following = Array(u._explicatio_following)
	var out: Dictionary = {
		"leaders": Array(plan["leaders"]),
		"offsets": offsets,
		"dress": Array(plan["dress"]),
		"dress_offsets": dress_offsets,
		"following": following,
	}
	# How far aside the farthest man's place lies while the files are opened for a relief
	# partner to pass through (wu), absent with the files closed.
	if float(apart["aside"]) > 0.0:
		out["opened_aside"] = round_to(apart["aside"], 2)
	# What the drill itself gives each man while it is under way, absent when none is.
	var drill: Dictionary = drill_dealt(u)
	if not drill.is_empty():
		out["drill"] = drill
	return out


## What the explicatio or duplicatio drill under way in `u` gives each man, index-aligned with the
## bodies, for DemoDrill to judge him by: `leaders` (SoldierFollow.HOLD for a man who follows nobody and keeps the ground he
## stands on), `offsets` as (right, behind) pairs off his leader, `fronts` (Unit.follow_front) and
## `waiting`, 1 for a man still held in his old file (empty in a drill where nobody is). An empty
## dictionary with no drill under way, or no plan to read.
## Reading a plan writes the unit's drill fields: a caller takes and puts them back
## (build_snapshot).
static func drill_dealt(u: Node) -> Dictionary:
	var n: int = u.soldiers
	if not u.explicatio_drill_active() or u._explicatio_following.size() != n \
			or not u._refresh_explicatio_follow(n):
		return {}
	var offsets: Array = []
	var fronts: Array = []
	for i in range(n):
		var front: Vector2 = u.follow_front(i).normalized()
		var leader: int = u._explicatio_leaders[i]
		var off := Vector2.ZERO
		if leader >= 0:
			off = u._explicatio_places[i] - u._sim_soldier_pos[leader]
		offsets.append(vec2_pair(
				Vector2(off.dot(SoldierFollow.right_of(front)), -off.dot(front))))
		fronts.append(vec2_pair(front))
	return {
		"leaders": Array(u._explicatio_leaders),
		"offsets": offsets,
		"fronts": fronts,
		"waiting": Array(u._explicatio_waiting),
	}


## Per-unit motion/geometry constants a defect analyzer derives its thresholds from --
## dumped alongside the arrays so analysis reads the sim's own tuning instead of
## hardcoding a copy that would silently drift when the game retunes (the same
## no-duplicated-ownership rule the units convention states for source files).
## Its slot grid (slot_grid_footprint) leaves out the places of a drill, so it reads no drill plan itself,
## but while a relief partner opens a corridor through the files it reads the extent of the unit
## and of its partner, which reads their drill plans and writes their drill fields. build_snapshot
## puts them back; any other caller must take and put them back itself, for the unit and its
## partner both (Unit.explicatio_drill_fields).
static func motion_ref(u: Node) -> Dictionary:
	return {
		# The tighter of the two grid pitches: nnd/misslot thresholds derived from it
		# stay conservative for an anisotropic grid (cavalry ranks sit far deeper than
		# its files), and it equals the old single spacing for every isotropic type.
		"formation_spacing": round_to(minf(u.file_pitch_wu(), u.rank_pitch_wu()), 4),
		"file_pitch": round_to(u.file_pitch_wu(), 4),
		"rank_pitch": round_to(u.rank_pitch_wu(), 4),
		# A soldier body's own radius -- the physical size floor the blob/overlap
		# verdicts derive from, distinct from the grid pitch above: pitch is where
		# the formation POSTS its slots, the body radius is how close two men can
		# physically stand. The two coincide for foot (0.45 m pitch, 0.45 m body)
		# but diverge on roomy grids (cavalry ranks), which is why the analyzer
		# must not derive body-contact floors from pitch.
		"soldier_body_radius": round_to(u.soldier_body_radius(), 4),
		"walk_speed": round_to(u.walk_speed, 2),
		"jog_speed": round_to(u.jog_speed, 2),
		"move_speed": round_to(u.move_speed, 2),
		"back_speed_fraction": round_to(u.back_speed_fraction, 2),
		"pivot_radius": round_to(u._pivot_radius(), 2),
		"turn_rate": round_to(u.TURN_RATE, 4),
		"slot_grid": slot_grid_footprint(u),
	}


## The unit's slot grid as laid out before a drill moves a slot, along the grid's own
## file axis: `axis` is the world direction of that axis (the block's angle, which carries the
## formation fold, with the lateral mirror applied), and `lateral_min` / `lateral_max` are the
## grid's extent along it from the unit's position, in world units. Read off the slots the unit
## actually lays out (Unit.formation_slots with a drill's places off), so it holds for every layout: a
## file-major block keeps each file at its own place when it is short of men, a row-major or
## squared one centres its ranks, and a frontage anchor shifts a line sideways. Empty with no men.
## The footprint DemoDefects' slots_beyond_flanks measures slots against. `front` is the world
## direction the men's front rank faces (MeleeFrontGeometry.grid_front: the heading turned by the
## grid's fold, or the start heading while an in-place turn is still in progress), which the
## unit's facing cannot give once a turn is folded into the grid.
static func slot_grid_footprint(u: Node) -> Dictionary:
	var n: int = u.soldiers
	if n <= 0:
		return {}
	var local: PackedVector2Array = u.formation_slots(n, true, false)
	if local.is_empty():
		return {}
	var sign: float = -1.0 if u._formation_mirror_x else 1.0
	var front: Vector2 = MeleeFrontGeometry.grid_front(u as Unit)
	# The grid's lateral axis, square to `front`: outside a turn it is the block angle's x axis
	# (soldier_block_world_angle is the front's angle plus a quarter turn). Unit.soldier_world_slots
	# negates a slot's local x under the mirror, so its offset along `axis` (which carries the same
	# sign) is its local x. During an in-place turn the axis stays square to the men's front.
	var axis: Vector2 = front.orthogonal() * -sign
	var lo: float = INF
	var hi: float = -INF
	for p in local:
		lo = minf(lo, p.x)
		hi = maxf(hi, p.x)
	return {
		"axis": [round_to(axis.x, 4), round_to(axis.y, 4)],
		"front": [round_to(front.x, 4), round_to(front.y, 4)],
		"lateral_min": round_to(lo, 2),
		"lateral_max": round_to(hi, 2),
	}


## A PackedFloat32Array -> a plain Array of rounded floats, for JSON.
static func rounded_floats(arr: PackedFloat32Array) -> Array:
	var out: Array = []
	for v in arr:
		out.append(round_to(v, 2))
	return out
