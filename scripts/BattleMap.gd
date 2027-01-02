class_name BattleMap
extends RefCounted
## Per-battle map definition: the battlefield rect, the terrain patch table, and
## the default spawn-line anchors, as plain data a caller configures instead of
## compile-time constants (the caller-configurable-parameters convention -- see
## CLAUDE.md; Battle's own consts remain as the DEFAULT map's values).
##
## Pure statics only: parsing and validation of the `map` block a demo input
## script (or, later, a campaign clash config) supplies, plus the serialization
## a replay records so playback reconstructs the same map. No SceneTree, no
## engine state -- directly unit-testable, like DemoState/DemoFrames.

## Parse a `map` block into {field: Rect2, terrain: Array, spawn_lines: Array,
## sight_scale: float, fog_of_war: bool, orders: Dictionary (OrderCarriage.parse's shape),
## rivers: Array[River], wading_limit: String, rises: Array[Rise], holds_bank: bool}.
## Every key is optional; an absent key means "keep the battle's current
## default" and comes back absent from the result, so a caller merges only what
## the block actually set. Returns {error: String} instead when the block is
## malformed -- map geometry decides WHAT battle runs, so a bad block must fail
## the recording loudly rather than degrade to the wrong battlefield (the same
## strictness the recorder's scenario field gets).
static func parse(block: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	if block.has("field"):
		# [width, height] puts the field's origin at (0, 0); [x, y, width, height] places it
		# anywhere, which a field grown behind team 0's line (a negative top edge) needs.
		var f = block["field"]
		var n: int = (f as Array).size() if f is Array else 0
		var ok: bool = n == 2 or n == 4
		if ok:
			for v in f:
				ok = ok and _num(v)
		if ok and (float(f[n - 2]) <= 0.0 or float(f[n - 1]) <= 0.0):
			ok = false
		if not ok:
			return {"error": "map.field must be [width, height] or [x, y, width, height] with a positive width and height"}
		var origin := Vector2(float(f[0]), float(f[1])) if n == 4 else Vector2.ZERO
		out["field"] = Rect2(origin, Vector2(float(f[n - 2]), float(f[n - 1])))
	if block.has("terrain"):
		var patches = block["terrain"]
		if not (patches is Array):
			return {"error": "map.terrain must be an array of patch objects"}
		var parsed: Array = []
		for p in patches:
			if not (p is Dictionary) or not (p.get("rect") is Array) \
					or (p["rect"] as Array).size() != 4:
				return {"error": "each map.terrain patch needs a rect: [x, y, w, h]"}
			var r: Array = p["rect"]
			for v in r:
				if not _num(v):
					return {"error": "each map.terrain patch needs a rect: [x, y, w, h]"}
			var kind: String = str(p.get("kind", "block"))
			if kind != "block" and kind != "slow":
				return {"error": "map.terrain patch kind must be 'block' or 'slow'"}
			if kind == "slow" and not _num(p.get("speed")):
				return {"error": "a 'slow' map.terrain patch needs a numeric speed scale"}
			var default_sight: String = "block" if kind == "block" else "screen"
			var sight: String = str(p.get("sight", default_sight))
			if sight != "clear" and sight != "screen" and sight != "block":
				return {"error": "map.terrain patch sight must be 'clear', 'screen', or 'block'"}
			var patch: Dictionary = {
				"rect": Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3])),
				"type": str(p.get("type", "hill")),
				"kind": kind,
				"sight": sight,
			}
			if kind == "slow":
				patch["speed"] = float(p["speed"])
			if p.has("ground"):
				# The ground type a man standing in the patch reads (GroundTypes,
				# GroundField). Optional: without it the patch's ground comes from
				# its legacy `type` or the default, so older maps keep loading.
				if not (p["ground"] is String) or not GroundTypes.has_ground(p["ground"]):
					return {"error": "map.terrain patch ground must name a type in data/ground_types.json"}
				patch["ground"] = str(p["ground"])
			if p.has("screen_factor"):
				if not _num(p.get("screen_factor")) or float(p["screen_factor"]) <= 0.0 or float(p["screen_factor"]) > 1.0 or not is_finite(float(p["screen_factor"])):
					return {"error": "map.terrain patch screen_factor must be a finite number in (0.0, 1.0]"}
				patch["screen_factor"] = float(p["screen_factor"])
			parsed.append(patch)
		out["terrain"] = parsed
	if block.has("rivers"):
		var rivers: Dictionary = RiverMap.parse(block["rivers"])
		if rivers.has("error"):
			return rivers
		out["rivers"] = rivers["rivers"]
	if block.has("rises"):
		var rises: Dictionary = Rise.parse(block["rises"])
		if rises.has("error"):
			return rises
		out["rises"] = rises["rises"]
	if block.has("wading_limit"):
		if not (block["wading_limit"] is String) or not WadingTable.shipped()["limits"].has(block["wading_limit"]):
			return {"error": "map.wading_limit must name a limit in data/wading.json"}
		out["wading_limit"] = block["wading_limit"]
	if block.has("holds_bank"):
		if not block["holds_bank"] is bool:
			return {"error": "map.holds_bank must be a boolean"}
		out["holds_bank"] = block["holds_bank"]
	if block.has("spawn_lines"):
		var s = block["spawn_lines"]
		if not (s is Array) or (s as Array).size() != 2 or not _num(s[0]) or not _num(s[1]):
			return {"error": "map.spawn_lines must be a [attacker_y, defender_y] pair"}
		out["spawn_lines"] = [float(s[0]), float(s[1])]
	if block.has("sight_scale"):
		var ss = block["sight_scale"]
		if not _num(ss) or float(ss) <= 0.0 or not is_finite(float(ss)):
			return {"error": "map.sight_scale must be a positive, finite number"}
		out["sight_scale"] = float(ss)
	if block.has("fog_of_war"):
		var fow = block["fog_of_war"]
		if not (fow is bool):
			return {"error": "map.fog_of_war must be a boolean"}
		out["fog_of_war"] = bool(fow)
	if block.has("orders"):
		out["orders"] = OrderCarriage.parse(block["orders"])
		if out["orders"].has("error"):
			return {"error": out["orders"]["error"]}
	return out


## The JSON-ready form of a live map, for the replay header. Inverse of parse():
## parse(serialize(field, terrain, spawn_lines, sight_scale, fog_of_war))
## reproduces the same values, so a replay reconstructs the exact battlefield it
## was recorded on.
static func serialize(field: Rect2, terrain: Array, spawn_lines: Array,
		sight_scale: float = -1.0, fog_of_war: bool = false) -> Dictionary:
	var patches: Array = []
	for p in terrain:
		var r: Rect2 = p["rect"]
		var patch: Dictionary = {
			"rect": [r.position.x, r.position.y, r.size.x, r.size.y],
			"type": str(p.get("type", "hill")),
			"kind": str(p.get("kind", "block")),
		}
		if patch["kind"] == "slow":
			patch["speed"] = float(p.get("speed", 1.0))
		if p.has("ground"):
			patch["ground"] = str(p["ground"])
		var default_sight: String = "block" if patch["kind"] == "block" else "screen"
		var sight: String = str(p.get("sight", default_sight))
		if sight != default_sight:
			patch["sight"] = sight
		if sight == "screen" and p.has("screen_factor"):
			var sf: float = float(p["screen_factor"])
			if not is_equal_approx(sf, Unit.SIGHT_SCREEN_FACTOR):
				patch["screen_factor"] = sf
		patches.append(patch)
	var out: Dictionary = {
		"field": [field.size.x, field.size.y] if field.position == Vector2.ZERO
				else [field.position.x, field.position.y, field.size.x, field.size.y],
		"terrain": patches,
		"spawn_lines": [float(spawn_lines[0]), float(spawn_lines[1])],
	}
	if sight_scale > 0.0:
		out["sight_scale"] = sight_scale
	if fog_of_war:
		out["fog_of_war"] = true
	return out


## Whether a live map differs from the default one -- decides if a replay needs
## the map recorded at all (a default-map replay stays byte-identical to the
## pre-map format, so old replays and new default-map replays are the same shape).
static func differs_from_default(field: Rect2, terrain: Array, spawn_lines: Array,
		default_field: Rect2, default_terrain: Array, default_spawn_lines: Array,
		sight_scale: float = -1.0, fog_of_war: bool = false) -> bool:
	if sight_scale > 0.0 or fog_of_war:
		return true
	if field != default_field or spawn_lines != default_spawn_lines:
		return true
	if terrain.size() != default_terrain.size():
		return true
	for i in range(terrain.size()):
		var a: Dictionary = terrain[i]
		var b: Dictionary = default_terrain[i]
		var a_kind: String = str(a.get("kind", "block"))
		var b_kind: String = str(b.get("kind", "block"))
		var a_default_sight: String = "block" if a_kind == "block" else "screen"
		var b_default_sight: String = "block" if b_kind == "block" else "screen"
		if a.get("rect") != b.get("rect") or str(a.get("type", "")) != str(b.get("type", "")) \
				or a_kind != b_kind \
				or float(a.get("speed", 1.0)) != float(b.get("speed", 1.0)) \
				or str(a.get("ground", "")) != str(b.get("ground", "")) \
				or str(a.get("sight", a_default_sight)) != str(b.get("sight", b_default_sight)) \
				or not is_equal_approx(float(a.get("screen_factor", Unit.SIGHT_SCREEN_FACTOR)),
					float(b.get("screen_factor", Unit.SIGHT_SCREEN_FACTOR))):
			return true
	return false


## The map a wider (or narrower) deployment produces from a base map. Team 0's line
## and the field origin stay where they are, team 1's line moves to `gap` world units
## below team 0's, and the field grows (or shrinks) downward by the same amount so
## team 1 keeps the ground it has behind its line on the base map. The base map's own
## gap reproduces the base map exactly, so a caller passing the default gap changes
## nothing. Returns {field: Rect2, spawn_lines: Array}. A non-positive gap would put
## the defender on or above the attacker's line; the callers validate their data
## before reaching here, so it is asserted rather than clamped; the same goes for a
## non-finite gap, which would put the defender nowhere.
static func with_line_gap(gap: float, field: Rect2, spawn_lines: Array) -> Dictionary:
	assert(is_finite(gap) and gap > 0.0, "a deployment gap must be a positive, finite number")
	var attacker_y: float = float(spawn_lines[0])
	var defender_y: float = attacker_y + gap
	var ground_behind: float = field.end.y - float(spawn_lines[1])
	var grown := Rect2(field.position,
			Vector2(field.size.x, defender_y + ground_behind - field.position.y))
	return {"field": grown, "spawn_lines": [attacker_y, defender_y]}


## The deployment gap a data file declares, validated: {"gap_m": float} for a positive,
## finite number (int or float), else {"error": String} naming the first problem. Shared
## by CampaignLoader (a province's deployment_gap_m) and DemoInputRecorder (an input
## script's), so the two data boundaries reject exactly the same values. NAN and INF are
## floats and each slips past a plain sign test (NAN <= 0 is false, INF > 0 is true): the
## first would read as unset in the battle and the second would put the defender's line
## at infinity, so finiteness is checked by name.
static func parse_line_gap_m(raw) -> Dictionary:
	if not _num(raw):
		return {"error": "deployment_gap_m must be a number of metres"}
	var gap_m: float = float(raw)
	if not is_finite(gap_m):
		return {"error": "deployment_gap_m must be a finite number of metres"}
	if gap_m <= 0.0:
		return {"error": "deployment_gap_m must be a positive number of metres"}
	return {"gap_m": gap_m}


static func _num(v) -> bool:
	return v is float or v is int
