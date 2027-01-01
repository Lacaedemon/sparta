class_name GuideGap
extends RefCounted
## How the guide of a block whose men keep on each other takes it through a gap or over a ford narrower
## than its front (GuideWay). He weighs the way on the front it is on against a shorter one on a narrower
## front, as the guide of any marching block does (NarrowWay), and where he takes the narrower he has the
## outer files fall back as the gap comes near and come up again beyond it (GapPassage). How the men do it
## is theirs (KeepersFallBack).


## The way of `unit` from `from` to its mark on the front worth taking, which it notes (Unit._kept_way):
## its own, as GuideLooks finds it, or a narrower one. He narrows for no mark that friends stand on: he
## halts by them, with no ground to come up on again. Where no front fits at its end he halts short of that
## (FrontThatFits).
static func look(unit: Unit, from: Vector2) -> PackedVector2Array:
	unit._kept_way = {"points": unit.guide_way}
	var fronts: PackedInt32Array = NarrowWay.fronts(unit)
	var on_it: bool = WaysPast.lay(unit, friends(unit), 0)[1].any(func(b: KeepOffBox) -> bool: return b.holds(unit.move_target))
	if not on_it and fronts.size() > 1:
		var found: Dictionary = _best(unit, from, fronts, true)
		if found["points"].is_empty():
			found = _best(unit, from, fronts, false)   # the only way there is
		if found.get("close", false) and found["files"] == 0:
			return found["points"]
		if found["files"] > 0:
			unit._kept_way = {"files": found["files"]}
			return found["points"]
	var ways: RouteRoundBoxes = GuideWay.ways(unit)
	var way: PackedVector2Array = FrontThatFits.up_to_there(unit, from, GuideLooks.way(unit, from), ways, 0)
	if KeptWay.is_open(ways, from, way) and (NarrowWay.passing(unit) or not _clears_the_ground(unit, from, way)):
		return _shorter(unit, ways, from, way)
	return way


## `way` with its turns where the block has room for them (GapTurns.with_room), or straight on to its end, where it
## can go so and the turns would take it much farther round (Unit.guide_ample_way).
static func _shorter(unit: Unit, ways: RouteRoundBoxes, from: Vector2, way: PackedVector2Array) -> PackedVector2Array:
	var files_now: int = unit.formation_files(unit.soldiers)
	var out: PackedVector2Array = GapTurns.with_room(unit, ways, from, way, files_now)
	if way.size() > 1 and KeptWay.is_open(ways, from, way.slice(-1)):
		var straight: PackedVector2Array = GapTurns.with_room(unit, ways, from, way.slice(-1), files_now, true)
		if not straight.is_empty() \
				and GuideLooks.length(from, out) > unit.guide_ample_way * GuideLooks.length(from, straight):
			return straight
	return out


## Whether `unit` gets along `way` as it lies clear of rock and deep water. Past friends its men go by the flank.
static func _clears_the_ground(unit: Unit, from: Vector2, way: PackedVector2Array) -> bool:
	var no_friends: Array[Unit] = []
	return GapTurns.fits(unit, WaysPast.lay(unit, no_friends, files(unit))[0], from, way)


## The way worth taking on one of `fronts` (NarrowWay.best); if `ample`, a narrower one only where it runs
## the block, deeper then, up against nothing at its turns.
static func _best(unit: Unit, from: Vector2, fronts: PackedInt32Array, ample: bool) -> Dictionary:
	var in_way: Array[Unit] = friends(unit)
	return NarrowWay.best(unit, fronts, func(n: int) -> Dictionary:
			var ways: RouteRoundBoxes = WaysPast.lay(unit, in_way, n)[0]
			var points: PackedVector2Array = ways.find(from, unit.move_target)
			if n == fronts[0] and points.size() != 1:
				# Straight on, he leads them between friends who leave each flank less than a man's breadth too little.
				ways = WaysPast.lay(unit, in_way, n)[0]
				ways.clearance -= unit.soldier_body_radius()
				var straight: PackedVector2Array = ways.find(from, unit.move_target)
				if straight.size() == 1 and _goes_straight_on(unit, ways, from):
					return {"points": straight, "close": true}
			if n != fronts[0]:
				if ample and FrontThatFits.up_to_there(unit, from, points, ways, n) != points:
					return {"points": PackedVector2Array()}   # the deeper block could not stand at the end of it
				points = GapTurns.with_room(unit, ways, from, points, n, ample)
			return {"points": points})


## Whether `unit` gets from `from` onto the straight way to its mark: its front lies on that way already, or it
## can wheel onto it there, or go off with its front kept, clear of every box of `ways`. A block with no room to
## wheel would go aslant, and that takes more room between the friends than its front.
static func _goes_straight_on(unit: Unit, ways: RouteRoundBoxes, from: Vector2) -> bool:
	ways.ends_at = unit.move_target
	return absf(unit.facing.angle_to(unit.move_target - from)) <= unit.guide_wheel_least \
			or GapTurns.goes_off(unit, ways, from, unit.move_target, NarrowWay.extents(unit, 0))


## The front in files `unit`'s guide goes on, 0 for the one it is on.
static func files(unit: Unit) -> int:
	return unit._kept_way.get("files", 0)


## The friends `unit`'s guide goes round: those who stand, but for one who comes over a ford against it.
static func friends(unit: Unit) -> Array[Unit]:
	var out: Array[Unit] = FriendsGround.standing(unit)
	if not FordPassage.water(unit).is_empty():
		var against: Array = FordTurn.coming_against(out, unit, unit.move_target)
		out = out.filter(func(f: Unit) -> bool: return not against.has(f))
	return out


## The uids of the friends who keep `unit`'s guide from its mark as its march ends (Unit.march_seen): those
## he would go round from where the block stands or who stand on the mark, or with no way there, those he
## halts short of.
static func seen(unit: Unit) -> PackedInt32Array:
	var by: Array[Unit] = friends(unit)
	var laid: Array = WaysPast.lay(unit, by, files(unit))
	var to: Vector2 = unit.move_target
	if laid[0].find(unit.position, to).is_empty():
		return HaltShort.short_of(unit, to, by, NarrowWay.extents(unit, files(unit)))[1]
	return PackedInt32Array(range(by.size()).filter(func(i: int) -> bool:
			return laid[0].rounded.has(laid[1][i]) or laid[1][i].holds(to)).map(func(i: int) -> int: return by[i].uid))


## One tick of it on the march: the files of `unit` fall back, or come up, as its way asks. None do while
## the block wheels, or waits its turn at a ford.
static func tend(unit: Unit) -> void:
	if unit._order_response_timer > 0.0 or FordTurn.waits_for(unit, unit.move_target) != null:
		return
	unit._kept_way = {"files": files(unit), "points": unit.guide_way, "aim": GuideWay.mark(unit), "friends": []}
	if GuideWheel.left(unit) == 0.0 and (NarrowWay.passing(unit) or unit._coming_up_from > 0):
		GapPassage.tend(unit, unit.guide_way, GuideWay.ways(unit).boxes)


## The pace of `unit`'s guide, who would walk at `wanted`: he halts before the gap till his files have
## fallen back, and walks while they come up (GapPassage.pace). While others go over a ford before him he
## stands, once he has given them room to come out (FordTurn). He does not go off by the flank while his
## files still fall back or come up: they do so along lanes that he would lead away from under them. Nor does he
## go before they have fallen back where he is to wheel first (GuideWheel.step).
static func pace(unit: Unit, wanted: float) -> float:
	if FordTurn.waits_for(unit, unit.move_target) != null and not FordTurn.on_leg_back(unit):
		return 0.0
	if MarchInLine.stands(unit):
		return 0.0
	if unit.couple_transit_active(unit.soldiers) and (unit.guide_aside != 0.0 \
			or unit._coming_up_from == 0 and GuideWheel.is_due(unit)):
		return 0.0
	var to: Vector2 = GuideWay.mark(unit)
	return GapPassage.pace(unit, to, KeepBehind.pace(unit, to, unit._formation_local_half_extents(), wanted))
