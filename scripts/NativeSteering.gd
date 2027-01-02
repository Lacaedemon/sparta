class_name NativeSteering
## Hands the pairs of SoldierSteering.accumulate to the C++ library (native/README.md).

## How the men of two units share a push: not at all, evenly, or all of it by the first's or the second's.
enum Rule { NONE = -1, EVEN, FIRST_YIELDS, SECOND_YIELDS }


## SoldierSteering._steer_pairs, worked out in C++: each man's steer. Empty where the library is not in use.
static func steer_pairs(pos: PackedVector2Array, ids: PackedInt32Array, units: Array[Unit],
		unit_of: PackedInt32Array, radii: PackedFloat32Array, teams: PackedInt32Array) -> PackedVector2Array:
	var native: RefCounted = NativeSim.steering()
	if native == null:
		return PackedVector2Array()
	var out: Dictionary = native.steer_pairs({"pos": pos, "ids": ids, "unit": unit_of, "teams": teams,
			"radii": radii, "units": units.size(), "strength": SoldierSteering.STEER_STRENGTH,
			"band": SoldierSteering.SQRT_SKIP_BAND, "cell": SoldierSpatialHash.CELL_SIZE,
			"push": SoldierSteering._pair_push, "rule": _rule.bind(units)})
	if out.is_empty():
		return PackedVector2Array()
	SimOps.add(SimOps.GRID_CANDIDATE, out["candidates"])
	SimOps.add(SimOps.STEER_PAIR, out["pairs"])
	SimOps.add(SimOps.SQRT_EVAL, out["roots"])
	return out["steer"]


## How the men of units `a` and `b` of `units` share a push. It hangs on the two units alone, so it is
## asked once for the two and not for each two men.
static func _rule(a: int, b: int, units: Array[Unit]) -> Rule:
	if units[a]._separation_exempt(units[b]):
		return Rule.NONE
	var shares: Vector2 = SoldierSteering._friendly_shares(units[a], units[b])
	if shares.x == shares.y:
		return Rule.EVEN
	return Rule.FIRST_YIELDS if shares.x > shares.y else Rule.SECOND_YIELDS
