class_name MarchRoundFriends
extends RefCounted
## A block on an ordered march comes on friendly blocks standing across its way. Bodies are solid, so
## its guide leads it the shortest way past all of them and the closed ground (RouteRoundBoxes), and
## the files follow him: the block's position and route are his, as round a hill (PathField). He reads
## where the friends' men stood at the last tick (FriendsGround), and keeps to his way while they
## stand (KeptWay). Where no way is open, or his mark lies among their men, he halts where he comes up
## on them and the march ends; his way is still the shortest to the mark, since where he halts moves as
## he goes. Where only some of his men's places lie among them the march ends once those men can get
## no nearer (MarchHeld).
##
## This is a guess: no source read so far tells of a march round a standing friendly block. It rests
## on "when in doubt, soldiers should follow their leaders" and on solid bodies.


## Where `unit`'s march to `to` ends, and the point its guide heads for round its friends, or
## Vector2.INF where none of them is in the way: the march is then PathField's. Looked for afresh, or
## with `keeps` as he keeps to it on the march.
static func way(unit: Unit, to: Vector2, keeps: bool = false) -> PackedVector2Array:
	var friends: Array[Unit] = FriendsGround.standing(unit)
	if friends.is_empty():
		if keeps:
			unit._kept_way = {}   # nothing to keep to: one who halts again is looked at afresh
			GapPassage.tend_clear(unit, to)
		return PackedVector2Array([to, Vector2.INF])
	var files: int = unit._kept_way.get("files", 0) if keeps else 0   # the front he goes on
	var laid: Array = WaysPast.lay(unit, friends, files)
	var found: Dictionary = KeptWay.still(unit, to, laid[0], friends) if keeps else {}
	if found.is_empty():
		var by_front: Dictionary = {}
		var fronts: PackedInt32Array = NarrowWay.fronts(unit)
		if laid[1].any(func(b: KeepOffBox) -> bool: return b.holds(to)):
			fronts = fronts.slice(0, 1)   # he halts by those friends, with no ground to come up on again
		found = NarrowWay.best(unit, fronts, func(n: int) -> Dictionary:
				by_front[n] = WaysPast.lay(unit, friends, n)
				return KeptWay.look(unit, to, by_front[n][0], by_front[n][1]))
		files = found["files"]
		laid = by_front[files if files > 0 else unit.formation_files(unit.soldiers)]
		if keeps:
			found = KeptWay.take(unit, to, laid[0], laid[1], friends, found)
	var theirs: Array[KeepOffBox] = laid[1]
	var extents: Vector2 = NarrowWay.extents(unit, files)
	var points: PackedVector2Array = found["points"].duplicate()
	if keeps:
		GapPassage.tend(unit, points, laid[0].boxes)
	if points.is_empty():
		var short: Array = HaltShort.short_of(unit, to, friends, extents)
		if keeps:   # the friends he halts short of, not every one the search weighed
			unit._kept_way = found.merged({"friends": short[1]}, true)
		return PackedVector2Array([short[0], Vector2.INF])
	var turn: Vector2 = points[-2] if points.size() > 1 else unit.position   # the last, or his start
	for i in range(friends.size()):
		if theirs[i].holds(to):
			points[-1] = HaltShort.nearer(turn, points[-1], HaltShort.up_to(unit, friends[i], turn, to, extents))
	points[-1] += ComingOut.off_centre(unit) if points[-1] == to else Vector2.ZERO
	var led: bool = files > 0 or (found["round"] and points.size() > 1)
	var aim: Vector2 = found.get("aim", points[0]) if points.size() > 1 else points[0]
	return PackedVector2Array([points[-1], aim if led else Vector2.INF])
