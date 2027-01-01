class_name ColdTable
extends RefCounted
## Reads and validates data/cold_water.json: how cold water chills a man's muscles and what that costs him
## (ColdWater). Lengths and times are converted once here, at load.

const WorldScaleRef = preload("res://scripts/WorldScale.gd")
const TABLE_PATH := "res://data/cold_water.json"
const BODIES := ["foot", "mounted"]
const NUMBERS := ["warm_muscle_c", "cools_over_min", "warms_over_min", "strength_lost_per_c"]
const SECONDS_PER_MINUTE := 60.0

static var _cache: Dictionary = {}


## The shipped table, parsed once. A broken one must fail loudly, as WadingTable.shipped does.
static func shipped() -> Dictionary:
	if _cache.is_empty():
		var parsed: Dictionary = parse_table(JSON.parse_string(FileAccess.get_file_as_string(TABLE_PATH)))
		assert(not parsed.has("error"), "cold_water.json: %s" % parsed.get("error", ""))
		_cache = parsed
	return _cache


## Validate `raw` into {warm_c, cools_s, warms_s, loss_per_c, bodies: {foot, mounted: {depths, shares}}}, or
## {error: String} naming the first problem.
static func parse_table(raw: Dictionary) -> Dictionary:
	for key in NUMBERS:
		if not _number(raw.get(key)) or float(raw[key]) <= 0.0:
			return {"error": "'%s' must be a positive number" % key}
	var out: Dictionary = {"warm_c": float(raw["warm_muscle_c"]), "loss_per_c": float(raw["strength_lost_per_c"]),
			"cools_s": float(raw["cools_over_min"]) * SECONDS_PER_MINUTE,
			"warms_s": float(raw["warms_over_min"]) * SECONDS_PER_MINUTE, "bodies": {}}
	for id in BODIES:
		var b = raw["bodies"].get(id) if raw.get("bodies") is Dictionary else null
		var points = b.get("under_water") if b is Dictionary else null
		if not (points is Array) or points.is_empty():
			return {"error": "cold water body '%s' needs under_water" % id}
		var body: Dictionary = {"depths": PackedFloat64Array(), "shares": PackedFloat64Array()}
		var last: float = -1.0
		for point in points:
			if not (point is Array) or point.size() != 2 or not point.all(_number) or float(point[0]) <= last \
					or float(point[1]) < 0.0 or float(point[1]) > 1.0:
				return {"error": "cold water body '%s' needs rising depths, shares from 0 to 1" % id}
			last = float(point[0])
			body["depths"].append(WorldScaleRef.m_to_wu(last))
			body["shares"].append(float(point[1]))
		out["bodies"][id] = body
	return out


static func _number(v) -> bool:
	return (v is float or v is int) and is_finite(float(v))
