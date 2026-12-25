extends RefCounted
## Per-man threat perception: what one soldier can perceive of the enemy around him.
## Perception.gd answers which enemy UNITS a team sees, from unit centres. This answers it
## one level down, for a single man: which enemy bodies he himself can see (ManScan, from
## his own position under the fog's sight rule, ManSight), how strongly each presses on him
## (ManWeights: nearer and in front weighs more), and which is nearest. The threat vector
## is the weighted sum of the unit directions from him to each foe he perceives, so it points
## TOWARD the threat (a man fleeing it runs the other way). His sight radius is by default his
## unit's base `sight_range`, the fog model's radius for that unit's observers; the cut the
## fog applies while a unit routs is dropped, and nothing replaces it yet.
## Read-only: it reads unit and body state, the SpatialHash grid, and PathField.active.
## Cached per tick: the first query for a man in a frame fixes his answer for that frame,
## unless his own body has moved or turned in place, a foe unit he perceives has died, been
## merged away or changed its body count, or his nearest foe's body has moved. A far-tier
## unit has no bodies.
const Sight = preload("res://scripts/ManSight.gd")
const Weights = preload("res://scripts/ManWeights.gd")
const Foes = preload("res://scripts/ManFoes.gd")
const Scan = preload("res://scripts/ManScan.gd")

## The sight radius every queried man uses, in world units. Zero or negative (the default)
## means each man uses his own unit's `sight_range`. A non-finite value is refused.
var sight_radius: float = -1.0:
	set(value):
		if not is_finite(value):
			push_error("ManPerception: sight_radius %f is not finite" % value)
			return
		sight_radius = value
		_results.clear()
		_routed_results.clear()
## Half-angle of the visual field, radians. Must lie in [0, PI]; else reported and refused.
var visual_field_half_angle: float = Weights.VISUAL_FIELD_HALF_ANGLE:
	set(value):
		if not (value >= 0.0 and value <= PI):
			push_error("ManPerception: visual_field_half_angle %f outside [0, PI]" % value)
			return
		visual_field_half_angle = value
		_results.clear()
		_routed_results.clear()
## Weight of a foe directly behind a man. Must lie in (0, 1]; else reported and refused.
var rear_weight: float = Weights.REAR_WEIGHT:
	set(value):
		if not (value > 0.0 and value <= 1.0):
			push_error("ManPerception: rear_weight %f outside (0, 1]" % value)
			return
		rear_weight = value
		_results.clear()
		_routed_results.clear()

var _frame: int = -1
var _units: Array = []
var _terrain: Array = []
var _path_field: Object = null
var _sight: Dictionary = {}
var _foes := Foes.new()
# unit -> {index -> result}; Scan.still_valid says whether a result still holds.
var _results: Dictionary = {}
# The same, counting only routed foes (perceive's routed_only): only_uid -> unit -> {index -> result}.
var _routed_results: Dictionary = {}


## Bind this frame's inputs: the physics-frame counter SpatialHash is built with, every unit
## in play ("units" and "routers"), and Perception.perceives' sight inputs. A repeat call
## with the same frame and inputs keeps the cache; different inputs re-bind and clear it.
func prepare(frame: int, units: Array, terrain: Array, path_field: Object) -> void:
	if frame == _frame and units == _units and terrain == _terrain and path_field == _path_field:
		return
	_frame = frame
	_units = units.duplicate()
	_terrain = terrain.duplicate(true)
	_path_field = path_field
	_sight = Sight.compile(terrain, path_field)
	_foes.bind(frame, units)
	_results.clear()
	_routed_results.clear()


## What man `index` of `unit` perceives this frame. Returns:
##   threat           Vector2, weighted sum of directions toward perceived foes (ZERO: none)
##   nearest_unit     the unit of the nearest perceived foe, or null
##   nearest_index    that foe's body index in nearest_unit, or -1
##   nearest_distance distance to that foe, world units (INF when none)
##   perceived        how many foe bodies he perceives
## A man with no body (an out-of-range index, or a far-tier unit) perceives nothing.
## `frame` must be the frame prepare() was last called with, else an error is reported and
## nothing is perceived: a missed prepare() would answer from last frame's cache. With
## `routed_only` he counts only the bodies of routed foes, as a rider riding a rout down looks for
## runners; an `only_uid` other than -1 narrows that to the men of the one unit with that uid, as
## a rider ordered after that unit looks past the runners of others.
func perceive(unit: Unit, index: int, frame: int, routed_only: bool = false,
		only_uid: int = -1) -> Dictionary:
	if frame != _frame:
		push_error("ManPerception: perceive() for frame %d, prepared for %d" % [frame, _frame])
		return _public(Scan.none())
	var cache: Dictionary = _results
	if routed_only:
		cache = _routed_results.get_or_add(only_uid, {})
	var by_index: Dictionary = cache.get(unit, {})
	cache[unit] = by_index
	if by_index.has(index) and Scan.still_valid(unit, index, by_index[index]):
		return _public(by_index[index])
	var radius: float = sight_radius if sight_radius > 0.0 else unit.sight_range
	var result: Dictionary = Scan.scan(unit, index, radius, _sight, _foes,
		visual_field_half_angle, rear_weight, routed_only, only_uid)
	by_index[index] = result
	return _public(result)


## Whether man `index` of `unit` can see the point `target` this frame: within his sight and
## along his own line of sight (ManSight), as he sees a foe.
func sees(unit: Unit, index: int, target: Vector2) -> bool:
	return sees_from(sight_near(unit, index), unit, index, target)


## The part of the sight rule that can touch man `index` of `unit`'s sightlines this frame
## (ManSight.near), empty with no rule bound: read once for a man who looks at many points
## (sees_from).
func sight_near(unit: Unit, index: int) -> Dictionary:
	if _sight.is_empty():
		return {}
	return Sight.near(_sight, unit._sim_soldier_pos[index], sight_of(unit))


## sees(), with man `index`'s `near` rule (sight_near) already read.
func sees_from(near: Dictionary, unit: Unit, index: int, target: Vector2) -> bool:
	return not near.is_empty() \
			and Sight.line_of_sight(unit._sim_soldier_pos[index], sight_of(unit), target, near)


## The sight radius a man of `unit` sees by: sight_radius, or with none set the unit's own.
func sight_of(unit: Unit) -> float:
	return sight_radius if sight_radius > 0.0 else unit.sight_range


func _public(r: Dictionary) -> Dictionary:
	return {"threat": r["threat"], "nearest_unit": r["nearest_unit"],
		"nearest_index": r["nearest_index"], "nearest_distance": r["nearest_distance"],
		"perceived": r["perceived"]}
