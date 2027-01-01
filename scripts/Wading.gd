class_name Wading
extends RefCounted
## What water and slopes do to one body, a man on foot or a horse with its rider, from its
## own mass and load (data/wading.json; docs/terrain-design.md, "Wading").
##
## A body spends the same effort a second in the water as at its pace on level ground. Part
## goes on carrying itself, less as the water takes its weight and more uphill, and the rest
## on pushing water aside, which grows with the depth and with the square of its pace. So
## wading slows a run more than a walk. A current pushes on the same surface, and the body leans into it on what grip
## its feet have. Pure and deterministic.

## Minetti et al. 2002: cost of walking one metre at a slope of i, joules per kilogram, as
## coefficients of i^5 down to 1. Measured up to a slope of 0.45 (RiverMap.MAX_GRADE).
const SLOPE_COST := [280.5, -58.7, -76.8, 51.9, 19.6, 2.5]
## Taylor, Heglund and Maloiy 1982: joules to move one kilogram one metre, a * mass^b.
const MOVE_COST_A := 10.7
const MOVE_COST_B := -0.316
## Newton steps solving for the wading pace; it closes from above and is exact long before.
const SOLVER_STEPS := 12
## Halvings when a current runs, or for the depth a body can stand to: to a millionth of the span.
const HALVINGS := 20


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
## `depth` deep while climbing at `grade`. `stream` is the current as the body meets it: x along its way, y across.
static func pace_share(who: Dictionary, depth: float, grade: float, pace: float, stream := Vector2.ZERO) -> float:
	if depth <= 0.0 and grade <= 0.0:
		return 1.0
	# carry * r + drag * r^3 = 1, for the share r.
	var carry: float = grip(who, depth) * climb_cost(grade)
	var drag: float = drag_at(who, depth) * pace * pace
	if stream != Vector2.ZERO:
		# carry * r + drag * r * |water past him| * (the part of it along his way) = 1.
		var past: Vector2 = stream / pace
		var lo: float = 0.0
		var hi: float = 1.0
		for _halving in range(HALVINGS):
			var mid: float = (lo + hi) * 0.5
			if mid * (carry + drag * Vector2(mid - past.x, past.y).length() * (mid - past.x)) < 1.0:
				lo = mid
			else:
				hi = mid
		return hi
	var r: float = 1.0 / carry
	for _step in range(SOLVER_STEPS):
		r -= (carry * r + drag * r * r * r - 1.0) / (carry + 3.0 * drag * r * r)
	return minf(1.0, r)


## The pace on dry level ground that costs the body the effort of going at `speed` in water `depth` deep while
## climbing at `grade`, `stream` running: pace_share the other way round. Never below `speed`.
static func dry_pace(who: Dictionary, depth: float, grade: float, speed: float, stream := Vector2.ZERO) -> float:
	if depth <= 0.0 and grade <= 0.0:
		return speed
	return maxf(speed, speed * (grip(who, depth) * climb_cost(grade) + drag_at(who, depth)
			* Vector2(speed - stream.x, stream.y).length() * (speed - stream.x)))


## The water's resistance `depth` deep on the part of the body under it, over the body's effort, for each unit of
## its speed squared.
static func drag_at(who: Dictionary, depth: float) -> float:
	return float(WadingTable.shipped()["drag"]) * _facing(who, depth) / float(who["effort"])


## The surface the body shows to water `depth` deep, times its drag coefficient.
static func _facing(who: Dictionary, depth: float) -> float:
	var shape: Dictionary = who["shape"]
	var legs: float = minf(depth, shape["trunk_height"])
	return legs * float(shape["leg_width"]) + (depth - legs) * float(shape["trunk_width"])


## The grip a body standing in water `depth` deep that runs at `speed` has to spare, beside the same body on dry
## ground: what its weight gives it (grip), less what holds it against the current. 0 when the water carries it off.
static func footing(who: Dictionary, depth: float, speed: float) -> float:
	if speed == 0.0 or depth <= 0.0:
		return grip(who, depth)
	return maxf(0.0, grip(who, depth) - float(WadingTable.shipped()["push"]) * _facing(who, depth) * speed * speed
			/ (float(who["mass"]) + float(who["load"])))


## The deepest water running at `speed` in which the body keeps its feet, up to `limit`.
static func stands_to(who: Dictionary, speed: float, limit: float) -> float:
	if footing(who, limit, speed) > 0.0:
		return limit
	var lo: float = 0.0
	var hi: float = limit
	for _halving in range(HALVINGS):
		var mid: float = (lo + hi) * 0.5
		if footing(who, mid, speed) > 0.0:
			lo = mid
		else:
			hi = mid
	return lo
