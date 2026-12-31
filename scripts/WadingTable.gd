class_name WadingTable
extends RefCounted
## Reads and validates data/wading.json: how a man on foot and a horse with its rider wade (Wading), and
## the named limits to how deep they will, which a map chooses from. Lengths are converted once here, at load.

const WorldScaleRef = preload("res://scripts/WorldScale.gd")
const GRAVITY_MPS2 := 9.81
const TABLE_PATH := "res://data/wading.json"
const BODIES := ["foot", "mounted"]
const BODY_KEYS := ["leg_drag_width_m", "trunk_height_m", "trunk_drag_width_m"]

static var _cache: Dictionary = {}


## The shipped table, parsed once. A broken one must fail loudly, as GroundTypes.table does.
static func shipped() -> Dictionary:
	if _cache.is_empty():
		var parsed: Dictionary = parse_table(JSON.parse_string(FileAccess.get_file_as_string(TABLE_PATH)))
		assert(not parsed.has("error"), "wading.json: %s" % parsed.get("error", ""))
		_cache = parsed
	return _cache


## Validate `raw` into {drag, push, bodies: {foot, mounted}, limits: {id: {foot, mounted}}, default_limit}, or
## {error: String} naming the first problem.
static func parse_table(raw: Dictionary) -> Dictionary:
	for key in ["water_density_kg_m3", "muscle_efficiency", "bottom_hold"]:
		if not _positive(raw.get(key)):
			return {"error": "'%s' must be a positive number" % key}
	var out: Dictionary = {"bodies": {}, "limits": {}, "default_limit": str(raw.get("default_limit", ""))}
	# Half the water's density over the share of a man's effort that reaches it: the effort
	# drag costs per square metre and (m/s)^2, restated for areas and speeds in world units.
	var per_metre: float = WorldScaleRef.M_PER_WU
	out["drag"] = 0.5 * float(raw["water_density_kg_m3"]) / float(raw["muscle_efficiency"]) \
			* per_metre * per_metre * per_metre * per_metre
	# The water's push on a square metre at a metre a second, over the most that a body's feet hold for each
	# kilogram on them, restated the same way (Wading.pushed_at).
	out["push"] = out["drag"] * float(raw["muscle_efficiency"]) \
			/ (float(raw["bottom_hold"]) * GRAVITY_MPS2)
	for id in BODIES:
		var b = raw["bodies"].get(id) if raw.get("bodies") is Dictionary else null
		if not (b is Dictionary) or not BODY_KEYS.all(func(k): return _positive(b.get(k))):
			return {"error": "wading body '%s' needs a positive %s" % [id, ", ".join(BODY_KEYS)]}
		var body: Dictionary = {
			"leg_width": WorldScaleRef.m_to_wu(float(b["leg_drag_width_m"])),
			"trunk_height": WorldScaleRef.m_to_wu(float(b["trunk_height_m"])),
			"trunk_width": WorldScaleRef.m_to_wu(float(b["trunk_drag_width_m"])),
			"feet_depths": PackedFloat64Array(), "feet_shares": PackedFloat64Array(),
		}
		var last: float = -1.0
		for point in b.get("weight_on_feet", []):
			if not (point is Array) or point.size() != 2 or float(point[0]) <= last \
					or not _positive(point[1]) or float(point[1]) > 1.0:
				return {"error": "wading body '%s' needs rising depths, shares in (0, 1]" % id}
			last = float(point[0])
			body["feet_depths"].append(WorldScaleRef.m_to_wu(last))
			body["feet_shares"].append(float(point[1]))
		if body["feet_depths"].is_empty() or body["feet_depths"][0] != 0.0:
			return {"error": "wading body '%s' needs weight_on_feet from depth 0" % id}
		out["bodies"][id] = body
	var limits = raw.get("limits")
	for id in (limits if limits is Dictionary else {}):
		if not (limits[id] is Dictionary) or not _positive(limits[id].get("foot_m")) \
				or not _positive(limits[id].get("mounted_m")):
			return {"error": "wading limit '%s' needs a positive foot_m and mounted_m" % id}
		out["limits"][id] = {"foot": WorldScaleRef.m_to_wu(float(limits[id]["foot_m"])),
				"mounted": WorldScaleRef.m_to_wu(float(limits[id]["mounted_m"]))}
	if not out["limits"].has(out["default_limit"]):
		return {"error": "'default_limit' must name one of the limits"}
	return out


static func _positive(v) -> bool:
	return (v is float or v is int) and is_finite(float(v)) and float(v) > 0.0
