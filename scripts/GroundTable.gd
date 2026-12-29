class_name GroundTable
extends RefCounted
## Reads and validates a ground-type table file (data/ground_types.json; see
## GroundTypes for what each value means). Lengths are authored in metres and
## converted once here, at load, through WorldScale.m_to_wu -- the same
## type-construction boundary LoadoutRegistry uses -- so runtime readers see world
## units only. parse_table() is pure and unit-testable without the filesystem.

const WorldScaleRef = preload("res://scripts/WorldScale.gd")

const NUMBER_KEYS := ["terrain_factor", "water_depth_m", "obstacle_spacing_m",
		"obstacle_diameter_m", "foot_friction"]


## Read and parse the table at `path`. Returns {error: String} on any problem.
static func load_table(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"error": "file not found: %s" % path}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		return {"error": "invalid JSON in %s (line %d): %s"
				% [path, json.get_error_line(), json.get_error_message()]}
	if typeof(json.data) != TYPE_DICTIONARY:
		return {"error": "%s must contain a JSON object" % path}
	return parse_table(json.data)


## Validate an already-parsed table into {default: String, types: {id: Dictionary},
## legacy_patch_types: {patch type: ground id}}, or {error: String} naming the
## first problem. Strict: a missing or negative value is an error, never a silent 0.
static func parse_table(raw: Dictionary) -> Dictionary:
	if not (raw.get("types") is Dictionary) or (raw["types"] as Dictionary).is_empty():
		return {"error": "'types' must be a non-empty object"}
	var types: Dictionary = {}
	for id in raw["types"]:
		var t = raw["types"][id]
		if not (t is Dictionary):
			return {"error": "ground type '%s' must be an object" % id}
		for key in NUMBER_KEYS:
			var v = t.get(key)
			if not (v is float or v is int) or not is_finite(float(v)) or float(v) < 0.0:
				return {"error": "ground type '%s' needs a finite, non-negative '%s'" % [id, key]}
		if float(t["terrain_factor"]) <= 0.0:
			return {"error": "ground type '%s' needs a positive terrain_factor" % id}
		if float(t["obstacle_spacing_m"]) > 0.0 and (float(t["obstacle_diameter_m"]) <= 0.0
				or float(t["obstacle_diameter_m"]) >= float(t["obstacle_spacing_m"])):
			return {"error": "ground type '%s' needs obstacles of some breadth, less than their spacing" % id}
		types[str(id)] = {
			"id": str(id),
			"name": str(t.get("name", id)),
			"terrain_factor": float(t["terrain_factor"]),
			"water_depth": WorldScaleRef.m_to_wu(float(t["water_depth_m"])),
			"obstacle_spacing": WorldScaleRef.m_to_wu(float(t["obstacle_spacing_m"])),
			"obstacle_diameter": WorldScaleRef.m_to_wu(float(t["obstacle_diameter_m"])),
			"foot_friction": float(t["foot_friction"]),
		}
	var default_id: String = str(raw.get("default", ""))
	if not types.has(default_id):
		return {"error": "'default' must name a ground type"}
	var legacy: Dictionary = {}
	var raw_legacy = raw.get("legacy_patch_types", {})
	if not (raw_legacy is Dictionary):
		return {"error": "'legacy_patch_types' must be an object"}
	for patch_type in raw_legacy:
		var target: String = str(raw_legacy[patch_type])
		if not types.has(target):
			return {"error": "legacy patch type '%s' maps to unknown ground '%s'" % [patch_type, target]}
		legacy[str(patch_type)] = target
	return {"default": default_id, "types": types, "legacy_patch_types": legacy}
