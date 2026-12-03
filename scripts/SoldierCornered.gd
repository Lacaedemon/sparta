class_name SoldierCornered
extends RefCounted
## A routed man with no way to run turns and fights. He is cornered when the way he wants to
## run, and the ways to either side of it, are each shut within his weapon's reach: by
## impassable ground, or by an enemy body, with a foe in reach. What he then does, cut his way out
## or stand and fight, is SoldierBreakOut's; he runs freely again once he looks round and finds a
## way open (SoldierLookRound).

## Half the width of a direction's sector, in radians: ahead, left and right each cover a
## quarter-turn, so the three cover everything but the way he came.
const SECTOR_HALF_ANGLE: float = PI / 4.0

static var _spread_key: Vector2i = Vector2i(-1, -1)
static var _spreads: Dictionary = {}   # foe unit -> [body count, spread] for _spread_key


## Whether man `i` of `unit`, who wants to run along `own`, is cornered: ahead, left and right of
## `own` are each shut within his reach (Unit.soldier_reach) by `grown` (impassable rects grown by
## a body radius) lying across the way, or by a body of an enemy unit he sees (no rock between
## them), and a foe stands within his reach. `seen` is what he perceives
## (SoldierFlight.perceived); with no foe in reach he is not, however rock shuts him.
static func is_cornered(unit: Unit, i: int, own: Vector2, seen: Dictionary,
		grown: Array[Rect2]) -> bool:
	var pos: Vector2 = unit._sim_soldier_pos[i]
	var reach: float = unit.soldier_reach()
	var dirs: Array[Vector2] = [own, own.orthogonal(), -own.orthogonal()]
	var shut: Array[bool] = [false, false, false]
	for k in range(3):
		shut[k] = SoldierLookRound.rock_between(pos, pos + dirs[k] * reach, grown)
	if seen["nearest_unit"] == null or float(seen["nearest_distance"]) > reach:
		return false
	var cos_half: float = cos(SECTOR_HALF_ANGLE)
	for foe in foes_near(unit, pos, reach):
		for p in foe.seen_bodies():
			var to: Vector2 = p - pos
			var d: float = to.length()
			if d > reach or d <= 0.0 or SoldierLookRound.rock_between(pos, p, grown):
				continue
			for k in range(3):
				if to.dot(dirs[k]) >= cos_half * d:
					shut[k] = true
	return shut[0] and shut[1] and shut[2]


## Enemy units of `unit` with a body that could lie within `reach` of `pos`: alive, with bodies,
## and their position (as seen, Unit.seen_position) no farther than `reach` plus their farthest body
## from it (_spread).
static func foes_near(unit: Unit, pos: Vector2, reach: float) -> Array[Unit]:
	var out: Array[Unit] = []
	if not unit.is_inside_tree():
		return out
	for group in ["units", "routers"]:
		for o in unit.get_tree().get_nodes_in_group(group):
			var foe: Unit = o as Unit
			if foe == null or foe.team == unit.team or foe.state == Unit.State.DEAD \
					or foe.seen_bodies().is_empty():
				continue
			var bound: float = reach + _spread(foe)
			if foe.seen_position().distance_squared_to(pos) <= bound * bound:
				out.append(foe)
	return out


## How far a body of `foe` stands from its position, both as seen (Unit.seen_bodies,
## Unit.seen_position), exactly. Within the soldier tick's still stretch (BodyStep.still: nothing
## moves them before the step, and during it they are read where they stood when it began) it is
## read once per unit, body count and stretch (BodyStep.epoch); at any other time a unit's tick,
## the couple or a wheel may have moved them since, so it is read afresh.
static func _spread(foe: Unit) -> float:
	var bodies: PackedVector2Array = foe.seen_bodies()
	if not BodyStep.still:
		return _farthest(foe, bodies)
	var key := Vector2i(Engine.get_physics_frames(), BodyStep.epoch)
	if key != _spread_key:
		_spread_key = key
		_spreads.clear()
	var known: Variant = _spreads.get(foe)
	if known != null and int(known[0]) == bodies.size():
		return float(known[1])
	var spread: float = _farthest(foe, bodies)
	_spreads[foe] = [bodies.size(), spread]
	return spread


## The distance from `foe`'s position (as seen, Unit.seen_position) to the farthest of `bodies`.
static func _farthest(foe: Unit, bodies: PackedVector2Array) -> float:
	var at: Vector2 = foe.seen_position()
	var far_sq: float = 0.0
	for p in bodies:
		far_sq = maxf(far_sq, at.distance_squared_to(p))
	return sqrt(far_sq)
