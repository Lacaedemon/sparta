class_name Rise
extends RefCounted
## A hill men can climb, unlike the rock of a `hill` terrain patch: an oval of ground that swells from the field to a
## crown `height` up. Each man reads the slope at his own feet (GroundField.slope_at) and pays Minetti's cost for
## climbing it (Wading.climb_cost). Lengths are world units, heights too.
##
## Plain arithmetic and a square root only, so every machine reads the same slope to the last bit.

const WorldScaleRef = preload("res://scripts/WorldScale.gd")

var rect: Rect2            # the oval lies inside it and touches its sides
var height: float = 0.0
var crown: float = 0.0     # the share of the way out from the middle that is level ground on top
var source: Dictionary = {}   # the map entry it was read from, for a replay


## How high the ground at `pos` stands above the field.
func height_at(pos: Vector2) -> float:
	var down: float = _down(_out(pos).length())
	return height * (1.0 - down * down * (3.0 - 2.0 * down))


## Which way the ground at `pos` climbs, as rise over run. Zero on the crown and outside.
func slope_at(pos: Vector2) -> Vector2:
	var out: Vector2 = _out(pos)
	var r: float = out.length()
	var down: float = _down(r)
	if down <= 0.0 or down >= 1.0:
		return Vector2.ZERO
	var half: Vector2 = rect.size * 0.5
	return -Vector2(out.x / half.x, out.y / half.y) / r * height * 6.0 * down * (1.0 - down) / (1.0 - crown)


## The steepest slope anywhere on it: half way down, on the line where the oval is narrowest.
func steepest() -> float:
	return 1.5 * height / ((1.0 - crown) * minf(rect.size.x, rect.size.y) * 0.5)


## `pos` from the middle, each axis as a share of the way to the edge.
func _out(pos: Vector2) -> Vector2:
	return (pos - rect.get_center()) / (rect.size * 0.5)


## How far down the side a spot `r` of the way out is: 0 on the crown, 1 at the foot and beyond.
func _down(r: float) -> float:
	return clampf((r - crown) / (1.0 - crown), 0.0, 1.0)


## Parse a map's `rises` into {rises: Array[Rise]}, or {error: String} naming the first problem. Each has a `rect` in
## world units, a `height_m` in metres and, if its top is level, a `crown`.
static func parse(raw, max_grade: float = RiverMap.MAX_GRADE) -> Dictionary:
	if not (raw is Array):
		return {"error": "map.rises must be an array of rise objects"}
	var rises: Array[Rise] = []
	for r in raw:
		if not (r is Dictionary) or not RiverMap._numbers(r.get("rect"), 4) \
				or float(r["rect"][2]) <= 0.0 or float(r["rect"][3]) <= 0.0:
			return {"error": "each map.rises entry needs a rect: [x, y, w, h]"}
		if not RiverMap._numbers([r.get("height_m"), r.get("crown", 0.0)], 2) or float(r["height_m"]) <= 0.0 \
				or float(r.get("crown", 0.0)) < 0.0 or float(r.get("crown", 0.0)) >= 1.0:
			return {"error": "a rise needs a height_m above 0, and its crown, if it has one, from 0 to under 1"}
		var rise := Rise.new()
		rise.source = r
		rise.rect = Rect2(float(r["rect"][0]), float(r["rect"][1]), float(r["rect"][2]), float(r["rect"][3]))
		rise.height = WorldScaleRef.m_to_wu(float(r["height_m"]))
		rise.crown = float(r.get("crown", 0.0))
		# Where two meet, their slopes add up.
		var steep: float = rise.steepest()
		for other in rises:
			if other.rect.intersects(rise.rect):
				steep += other.steepest()
		if steep > max_grade:
			return {"error": "rises can climb at most %.2f m in a metre, where they meet too" % max_grade}
		rises.append(rise)
	return {"rises": rises}


## `rises` as JSON: the very entries they were parsed from.
static func serialize(rises: Array) -> Array:
	return rises.map(func(r: Rise) -> Dictionary: return r.source.duplicate(true))
