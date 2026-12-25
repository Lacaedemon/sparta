class_name River
extends RefCounted
## One stretch of river across a battlefield: a channel cut below the ground, with banks,
## shelving edges, a flat bed and any number of fords. A cross-section from one side to the
## other falls `bank_rise` over `bank_run` to the waterline, shelves to full depth over
## `shelf`, runs flat, and climbs out the same way. A ford is a stretch along the river
## where the bed is shallower.
##
## Everything is a pure function of position, so a replay reads the same water. World units.

var rect: Rect2
## The axis the water runs along: 0 for x, 1 for y. Men cross along the other one.
var flow: int
var depth: float
var bank_rise: float
var bank_run: float
var shelf: float
## Each ford: {from, to: along the flow axis, depth}.
var fords: Array[Dictionary] = []
## The map entry it was read from (RiverMap), which is what a replay records.
var source: Dictionary = {}


## The full depth of the channel at `along`, a coordinate on the flow axis: the shallowest
## ford there, else the river's own depth.
func bed_depth(along: float) -> float:
	var out: float = depth
	for f in fords:
		if along >= float(f["from"]) and along < float(f["to"]):
			out = minf(out, float(f["depth"]))
	return out


## How far `pos` is in from the nearer side of the channel.
func _in_from_side(pos: Vector2) -> float:
	var across: int = 1 - flow
	return minf(pos[across] - rect.position[across], rect.end[across] - pos[across])


## The depth of water at `pos`; 0 on the banks and outside the river.
func depth_at(pos: Vector2) -> float:
	if not rect.has_point(pos):
		return 0.0
	var wet: float = _in_from_side(pos) - bank_run
	if wet <= 0.0:
		return 0.0
	var full: float = bed_depth(pos[flow])
	return full if wet >= shelf else full * wet / shelf


## The slope of the ground at `pos`: which way it climbs, as rise over run. Zero on the
## flat bed and outside the river.
func slope_at(pos: Vector2) -> Vector2:
	if not rect.has_point(pos):
		return Vector2.ZERO
	var inward: float = _in_from_side(pos)
	var grade: float = 0.0
	if inward < bank_run:
		grade = bank_rise / bank_run
	elif inward < bank_run + shelf:
		grade = bed_depth(pos[flow]) / shelf
	var across: int = 1 - flow
	var up := Vector2.ZERO
	up[across] = -1.0 if pos[across] - rect.position[across] <= rect.end[across] - pos[across] else 1.0
	return up * grade


## The water too deep for a body that can wade to `limit`, as rects: the channel between the
## two lines where the shelving bed passes `limit`, along every stretch no ford makes
## shallow enough.
func too_deep(limit: float) -> Array[Rect2]:
	var out: Array[Rect2] = []
	var cuts: Array[float] = [rect.position[flow], rect.end[flow]]
	for f in fords:
		for key in ["from", "to"]:
			cuts.append(clampf(float(f[key]), rect.position[flow], rect.end[flow]))
	cuts.sort()
	var across: int = 1 - flow
	for i in range(cuts.size() - 1):
		var full: float = bed_depth((cuts[i] + cuts[i + 1]) * 0.5)
		if cuts[i + 1] <= cuts[i] or full <= limit:
			continue
		var inset: float = bank_run + shelf * limit / full
		var lo := Vector2.ZERO
		var size := Vector2.ZERO
		lo[flow] = cuts[i]
		size[flow] = cuts[i + 1] - cuts[i]
		lo[across] = rect.position[across] + inset
		size[across] = rect.size[across] - 2.0 * inset
		if size[across] > 0.0:
			out.append(Rect2(lo, size))
	return out
