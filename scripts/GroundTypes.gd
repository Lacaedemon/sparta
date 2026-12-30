class_name GroundTypes
extends RefCounted
## The shipped ground-type table (data/ground_types.json): physical values a spot of
## ground carries, read by the man standing on it (docs/terrain-design.md). A ground
## type knows nothing about unit types. Each type is a Dictionary: id, name,
## terrain_factor (Pandolf walking-cost multiplier, 1.0 = firm ground), water_depth
## (world units; 0 = none), obstacle_spacing and obstacle_diameter (world units: how far
## apart and how broad the trunks or boulders are that stand on it, StandingBodies; 0 = none),
## foot_friction (1.0 = today's footing). GroundTable parses and validates the file; this class caches it and
## answers lookups.

const TABLE_PATH := "res://data/ground_types.json"

static var _cache: Dictionary = {}


## The shipped table, parsed once. Asserts it parses: a broken ground table would
## silently change every battle's footing, so it must fail loudly.
static func table() -> Dictionary:
	if _cache.is_empty():
		var parsed: Dictionary = GroundTable.load_table(TABLE_PATH)
		assert(not parsed.has("error"), "ground_types.json: %s" % parsed.get("error", ""))
		_cache = parsed
	return _cache


## The ground type with `id` from the shipped table, or {} if there is none.
static func ground(id: String) -> Dictionary:
	return table()["types"].get(id, {})


## The ground a battle's open field has where no patch says otherwise.
static func default_ground() -> Dictionary:
	var t: Dictionary = table()
	return t["types"][t["default"]]


## Whether `id` names a ground type in the shipped table.
static func has_ground(id: String) -> bool:
	return table()["types"].has(id)


## The ground type a terrain patch stands for: its own `ground` key when it names
## one, else the legacy mapping for its `type` (so maps written before ground
## types existed keep a sensible ground), else the default ground. Returns {} for
## an impassable (block) patch with no `ground` key: no man stands there.
static func for_patch(patch: Dictionary) -> Dictionary:
	if patch.has("ground"):
		return ground(str(patch["ground"]))
	if str(patch.get("kind", "block")) == "block":
		return {}
	var legacy: Dictionary = table()["legacy_patch_types"]
	var patch_type: String = str(patch.get("type", ""))
	if legacy.has(patch_type):
		return ground(str(legacy[patch_type]))
	return default_ground()


## The share of his pace on firm ground a man makes on `ground` for the same effort. By Pandolf's
## equation the power that goes into walking on the level grows with the terrain factor times the
## square of the speed, and what a man spends standing under his load is the same on any ground, so
## at a given power his speed goes as one over the factor's square root, whatever he weighs or carries.
static func pace_share(ground_type: Dictionary) -> float:
	return 1.0 / sqrt(float(ground_type["terrain_factor"]))


## The share of his pace a man makes in the passable terrain patch `patch`: what its ground leaves
## him, or the patch's own `speed` where a map slows him more.
static func pace_on(patch: Dictionary) -> float:
	return minf(float(patch["speed"]), pace_share(for_patch(patch)))
