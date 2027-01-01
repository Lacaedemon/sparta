class_name River
extends RefCounted
## One stretch of river across a battlefield: a channel cut below the ground, with banks, shelving edges, a flat
## bed and any number of fords. A cross-section from one side to the other falls `bank_rise` over `bank_run` to the
## waterline, shelves to full depth over `shelf`, runs flat, and climbs out the same way. A ford is a stretch along
## the river where the bed is shallower.
## Everything is a pure function of position, so a replay reads the same water. World units.

var rect: Rect2
## The axis the water runs along: 0 for x, 1 for y. Men cross along the other one.
var flow: int
var depth: float
var bank_rise: float
var bank_run: float
var shelf: float
## How fast the water runs along the flow axis: up the axis when positive, down it when negative, 0 for still water.
var current: float = 0.0
## How many degrees colder than warm muscle the water is; 0 chills nobody (ColdWater).
var colder: float = 0.0
var fords: Array[Dictionary] = []   # each {from, to: along the flow axis, depth, current}
var source: Dictionary = {}   # the map entry it was read from (RiverMap), which is what a replay records


## The full depth of the channel at `along`, a coordinate on the flow axis: the shallowest
## ford there, else the river's own depth.
func bed_depth(along: float) -> float:
	return _bed(along).x


## The bed at `along`: how deep it lies, and how fast the water runs over it.
func _bed(along: float) -> Vector2:
	var out := Vector2(depth, current)
	for f in fords:
		if along >= float(f["from"]) and along < float(f["to"]) and float(f["depth"]) < out.x:
			out = Vector2(float(f["depth"]), float(f.get("current", current)))
	return out


## How far `pos` is in from the nearer side of the channel.
func _in_from_side(pos: Vector2) -> float:
	var across: int = 1 - flow
	return minf(pos[across] - rect.position[across], rect.end[across] - pos[across])


## The depth of water at `pos`; 0 on the banks and outside the river.
func depth_at(pos: Vector2) -> float:
	var wet: float = _in_from_side(pos) - bank_run
	if not rect.has_point(pos) or wet <= 0.0:
		return 0.0
	var full: float = bed_depth(pos[flow])
	return full if wet >= shelf else full * wet / shelf


## Which way the water at `pos` runs, and how fast. Zero out of the water.
func current_at(pos: Vector2) -> Vector2:
	var out := Vector2.ZERO
	if depth_at(pos) > 0.0:
		out[flow] = _bed(pos[flow]).y
	return out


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


## The water too deep for a body that can wade to `limit`, as rects: the channel between the two lines where the
## shelving bed passes `limit`, along every stretch no ford makes shallow enough. Where the water runs, `who`
## (Wading.body) wades no deeper than he can keep his feet in it.
func too_deep(limit: float, who: Dictionary = {}) -> Array[Rect2]:
	var out: Array[Rect2] = []
	var cuts: Array[float] = [rect.position[flow], rect.end[flow]]
	for f in fords:
		for key in ["from", "to"]:
			cuts.append(clampf(float(f[key]), rect.position[flow], rect.end[flow]))
	cuts.sort()
	var across: int = 1 - flow
	for i in range(cuts.size() - 1):
		var bed: Vector2 = _bed((cuts[i] + cuts[i + 1]) * 0.5)
		var wades: float = Wading.stands_to(who, bed.y, minf(limit, bed.x)) if bed.y != 0.0 and not who.is_empty() else limit
		if cuts[i + 1] <= cuts[i] or bed.x <= wades:
			continue
		var inset: float = bank_run + shelf * wades / bed.x
		var lo := Vector2.ZERO
		var size := Vector2.ZERO
		lo[flow] = cuts[i]
		size[flow] = cuts[i + 1] - cuts[i]
		lo[across] = rect.position[across] + inset
		size[across] = rect.size[across] - 2.0 * inset
		if size[across] > 0.0:
			out.append(Rect2(lo, size))
	return out


## The ways over for a body (`who`) that can wade to `limit`, one for each stretch with deep water on both sides
## of it and none in it: `ford`, the ground between the deep, and the middle of it at either side of the
## river, `near` and `far`.
func crossings(limit: float, who: Dictionary = {}) -> Array[Dictionary]:
	var deep: Array[Rect2] = too_deep(limit, who)
	var out: Array[Dictionary] = []
	for i in range(deep.size() - 1):
		var a: Rect2 = deep[i]
		var b: Rect2 = deep[i + 1]
		if b.position[flow] <= a.end[flow]:
			continue   # two depths of deep water, side by side
		var ford: Rect2 = a.merge(b)
		ford.position[flow] = a.end[flow]
		ford.size[flow] = b.position[flow] - a.end[flow]
		var middle := Vector2.ZERO
		middle[1 - flow] = ford.size[1 - flow] * 0.5
		out.append({"ford": ford, "near": ford.get_center() - middle, "far": ford.get_center() + middle})
	return out
