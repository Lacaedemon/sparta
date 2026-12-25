class_name WadingTable
extends RefCounted
## Reads and validates data/wading.json: the named limits to how deep a man on foot, and a
## horse with its rider, will wade, which a map chooses from. Depths are converted once here,
## at load, as GroundTable does. parse_table() is pure.

const WorldScaleRef = preload("res://scripts/WorldScale.gd")
const TABLE_PATH := "res://data/wading.json"

static var _cache: Dictionary = {}


## The shipped table, parsed once. A broken one must fail loudly, as GroundTypes.table does.
static func shipped() -> Dictionary:
	if _cache.is_empty():
		var parsed: Dictionary = load_table(TABLE_PATH)
		assert(not parsed.has("error"), "wading.json: %s" % parsed.get("error", ""))
		_cache = parsed
	return _cache


## Read and parse the table at `path`. Returns {error: String} on any problem.
static func load_table(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"error": "file not found: %s" % path}
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parse_table(data) if data is Dictionary else {"error": "%s must hold a JSON object" % path}


## Validate `raw` into {limits: {id: {foot, mounted}}, default_limit}, or {error: String}
## naming the first problem.
static func parse_table(raw: Dictionary) -> Dictionary:
	var out: Dictionary = {"limits": {}, "default_limit": str(raw.get("default_limit", ""))}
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
