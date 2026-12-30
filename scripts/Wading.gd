class_name Wading
extends RefCounted
## What water and slopes do to one body, a man on foot or a horse with its rider, from its
## own mass and load (data/wading.json; docs/terrain-design.md, "Wading").
##
## A body spends the same effort a second in the water as at its pace on level ground. Part
## goes on carrying itself, less as the water takes its weight and more uphill, and the rest
## on pushing water aside, which grows with the depth and with the square of its pace. So
## wading slows a run more than a walk. Pure and deterministic.

## Minetti et al. 2002: cost of walking one metre at a slope of i, joules per kilogram, as
## coefficients of i^5 down to 1. Measured up to a slope of 0.45 (RiverMap.MAX_GRADE).
const SLOPE_COST := [280.5, -58.7, -76.8, 51.9, 19.6, 2.5]
## Taylor, Heglund and Maloiy 1982: joules to move one kilogram one metre, a * mass^b.
const MOVE_COST_A := 10.7
const MOVE_COST_B := -0.316
## Newton steps solving for the wading pace; it closes from above and is exact long before.
const SOLVER_STEPS := 12


## A wading body: `mass` kg of flesh the water bears up, `load` kg it does not.
static func body(mounted: bool, mass: float, load: float) -> Dictionary:
	var total: float = mass + load
	return {"shape": WadingTable.shipped()["bodies"]["mounted" if mounted else "foot"], "mass": mass, "load": load,
			"effort": MOVE_COST_A * pow(total, MOVE_COST_B) * total}


## The share of the body's whole weight its feet still bear in water `depth` deep, which is
## the grip it has beside the same body on dry ground.
static func grip(who: Dictionary, depth: float) -> float:
	if depth <= 0.0:
		return 1.0
	var depths: PackedFloat64Array = who["shape"]["feet_depths"]
	var shares: PackedFloat64Array = who["shape"]["feet_shares"]
	var share: float = shares[shares.size() - 1]
	for i in range(1, depths.size()):
		if depth < depths[i]:
			share = lerpf(shares[i - 1], shares[i], (depth - depths[i - 1]) / (depths[i] - depths[i - 1]))
			break
	return (share * float(who["mass"]) + float(who["load"])) / (float(who["mass"]) + float(who["load"]))


## The cost of climbing at slope `grade`, beside level ground. Never below 1: a body goes
## down a bank with care, no faster than on the flat.
static func climb_cost(grade: float) -> float:
	var i: float = minf(grade, RiverMap.MAX_GRADE)
	if i <= 0.0:
		return 1.0
	var cost: float = 0.0
	for c in SLOPE_COST:
		cost = cost * i + c
	return maxf(1.0, cost / SLOPE_COST[-1])


## The pace, as a share of `pace` (its pace on level dry ground), the body makes in water
## `depth` deep while climbing at `grade`.
static func pace_share(who: Dictionary, depth: float, grade: float, pace: float) -> float:
	if depth <= 0.0 and grade <= 0.0:
		return 1.0
	# carry * r + drag * r^3 = 1, for the share r.
	var carry: float = grip(who, depth) * climb_cost(grade)
	var drag: float = drag_at(who, depth) * pace * pace
	var r: float = 1.0 / carry
	for _step in range(SOLVER_STEPS):
		r -= (carry * r + drag * r * r * r - 1.0) / (carry + 3.0 * drag * r * r)
	return minf(1.0, r)


## The pace on dry level ground that costs the body the effort of going at `speed` in water `depth` deep while
## climbing at `grade`: pace_share the other way round. Never below `speed`.
static func dry_pace(who: Dictionary, depth: float, grade: float, speed: float) -> float:
	if depth <= 0.0 and grade <= 0.0:
		return speed
	return maxf(speed, speed * (grip(who, depth) * climb_cost(grade) + drag_at(who, depth) * speed * speed))


## The water's resistance `depth` deep on the part of the body under it, over the body's effort, for each unit of
## its speed squared.
static func drag_at(who: Dictionary, depth: float) -> float:
	var shape: Dictionary = who["shape"]
	var legs: float = minf(depth, shape["trunk_height"])
	var facing: float = legs * float(shape["leg_width"]) + (depth - legs) * float(shape["trunk_width"])
	return float(WadingTable.shipped()["drag"]) * facing / float(who["effort"])
