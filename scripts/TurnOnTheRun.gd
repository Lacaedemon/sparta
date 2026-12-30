class_name TurnOnTheRun
extends RefCounted
## How fast a block may close on a foe while its ranks still come round to square. The man on the outer
## end must both keep up and swing round, so the officer holds the block to what that man has left of his
## best pace, and lets it run in as the ranks come square.


## The pace `u` may go at toward a foe, of the `wanted` pace it would take with its ranks square: never less
## than a walk, and less than `wanted` only while its ranks turn (Unit._grid_lag_rate). `extents` are its
## live half-extents where the caller has them (Unit._move_to), so that one tick reads them once.
static func pace(u: Unit, wanted: float, extents: Vector2 = Unit.UNKNOWN_EXTENTS) -> float:
	if u._grid_lag_rate == 0.0:
		return wanted
	var half: Vector2 = extents if extents.x >= 0.0 else u._formation_local_half_extents()
	var swing: float = absf(u._grid_lag_rate) * half.length()
	return minf(wanted, maxf(u.walk_speed, u.move_speed - swing))
