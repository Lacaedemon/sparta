class_name InLineWithGap
extends RefCounted
## Where a block whose men keep on each other goes first, when it cannot go off for a gap from where it stands
## (GapTurns).


## Where the block goes first before it can go off on `points`: straight back, or, with its front kept, before
## the gap and in line with it, to go straight ahead from there, whichever is the shorter way; INF where neither
## helps.
static func first(unit: Unit, ways: RouteRoundBoxes, from: Vector2, points: PackedVector2Array, half: Vector2) -> Vector2:
	var to: Vector2 = points[0]
	var out := Vector2.INF
	var least: float = INF
	for k in range(1, ceili(4.0 * half.length() / GapTurns.STEP) + 1):
		var at: Vector2 = to - unit.facing * k * GapTurns.STEP
		if not GuideFlank.is_open(ways.boxes, at, to, unit.facing, half, unit.soldier_body_radius()):
			break
		if from.distance_to(at) + k * GapTurns.STEP < least and _gets_to(unit, ways, from, at, points, half):
			out = at
			least = from.distance_to(at) + k * GapTurns.STEP
	for k in range(1, ceili(2.0 * half.length() / GapTurns.STEP) + 1):
		var at: Vector2 = from - unit.facing * k * GapTurns.STEP
		if k * GapTurns.STEP + at.distance_to(to) >= least or not KeptWay.is_open(ways, from, PackedVector2Array([at])):
			break
		var on: PackedVector2Array = GapTurns.placed(unit, ways, at, points, half, true)
		if not on.is_empty() and GapTurns.goes_off(unit, ways, at, on[0], half):
			return at
	return out


## Whether the block gets from `from` to `at` with its front kept, or, where it would wheel onto so long a way, has
## room to wheel onto `points` once there.
static func _gets_to(unit: Unit, ways: RouteRoundBoxes, from: Vector2, at: Vector2, points: PackedVector2Array,
		half: Vector2) -> bool:
	if GapTurns.wheels(unit, ways, from, at, unit.facing, half):
		return GapTurns.goes_off(unit, ways, from, at, half) \
				and not GapTurns.placed(unit, ways, from, PackedVector2Array([at]) + points, half, true).is_empty()
	return GuideFlank.is_open(ways.boxes, from, at, unit.facing, half, unit.soldier_body_radius())


## The way `points` from `from`, less its first point if he stands there already.
static func from_here(unit: Unit, from: Vector2, points: PackedVector2Array) -> PackedVector2Array:
	return points.slice(1) if points.size() > 1 and from.distance_to(points[0]) <= unit.guide_reach() else points
