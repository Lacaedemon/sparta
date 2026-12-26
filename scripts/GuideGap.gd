class_name GuideGap
extends RefCounted
## How the guide of a block whose men keep on each other takes it through a gap or over a ford narrower
## than its front (GuideWay). He weighs the way on the front it is on against a shorter one on a narrower
## front, as the guide of any marching block does (NarrowWay), and where he takes the narrower he has the
## outer files fall back as the gap comes near and come up again beyond it (GapPassage). How the men do it
## is theirs (KeepersFallBack).


## The way of `unit` from `from` to its mark on the front worth taking, which it notes (Unit._kept_way):
## its own, as GuideLooks finds it, or a narrower one. He narrows for no mark that friends stand on: he
## halts by them, with no ground to come up on again.
static func look(unit: Unit, from: Vector2) -> PackedVector2Array:
	unit._kept_way = {"points": unit.guide_way}
	var to: Vector2 = MarchRoundFriends.way(unit, unit.move_target, false, false)[0]
	var fronts: PackedInt32Array = NarrowWay.fronts(unit)
	if to == unit.move_target and fronts.size() > 1:
		var found: Dictionary = _best(unit, from, fronts, true)
		if found["points"].is_empty():
			found = _best(unit, from, fronts, false)   # the only way there is
		if found["files"] > 0:
			unit._kept_way = {"files": found["files"]}
			return found["points"]
	return GuideLooks.way(unit, from)


## The way worth taking on one of `fronts` (NarrowWay.best); if `ample`, a narrower one only where it runs
## the block, deeper then, up against nothing at its turns.
static func _best(unit: Unit, from: Vector2, fronts: PackedInt32Array, ample: bool) -> Dictionary:
	var in_way: Array[Unit] = friends(unit)
	return NarrowWay.best(unit, fronts, func(n: int) -> Dictionary:
			var ways: RouteRoundBoxes = WaysPast.lay(unit, in_way, n)[0]
			var points: PackedVector2Array = ways.find(from, unit.move_target)
			if ample and n != fronts[0] and not _clear_ahead(ways, from, points, NarrowWay.extents(unit, n).y):
				points = PackedVector2Array()
			return {"points": points})


## Whether at each turn on the way from `from` through `points` the ground is open as far ahead as the
## front rank of a block `deep` from its centre to its first rank stands when it comes there.
static func _clear_ahead(ways: RouteRoundBoxes, from: Vector2, points: PackedVector2Array, deep: float) -> bool:
	for at in points.slice(0, -1):
		var to: Vector2 = at + from.direction_to(at) * deep
		if ways.boxes.any(func(b: KeepOffBox) -> bool: return b.across(at, to, ways.room_on(at, to))):
			return false
		from = at
	return true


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


## One tick of it on the march: the files of `unit` fall back, or come up, as its way asks. None do while
## the block wheels.
static func tend(unit: Unit) -> void:
	if unit._order_response_timer > 0.0:
		return
	unit._kept_way = {"files": files(unit), "points": unit.guide_way, "aim": GuideWay.mark(unit), "friends": []}
	if GuideWheel.left(unit) == 0.0 and (NarrowWay.passing(unit) or unit._coming_up_from > 0):
		GapPassage.tend(unit, unit.guide_way, GuideWay.ways(unit).boxes)


## The pace of `unit`'s guide, who would walk at `wanted`: he halts before the gap till his files have
## fallen back, and walks while they come up (GapPassage.pace). While others go over a ford before him he
## stands (FordTurn).
static func pace(unit: Unit, wanted: float) -> float:
	if FordTurn.waits_for(unit, unit.move_target) != null:
		return 0.0
	var to: Vector2 = GuideWay.mark(unit)
	return GapPassage.pace(unit, to, KeepBehind.pace(unit, to, unit._formation_local_half_extents(), wanted))
